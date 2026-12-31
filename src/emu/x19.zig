//! Low5 0x19.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const agu10IEval = agu_zig.agu10IEval;
const agu10qEval = agu_zig.agu10qEval;
const agu10qIEval = agu_zig.agu10qIEval;
const agu3Eval = agu_zig.agu3Eval;
const aguFlag = agu_zig.aguFlag;
const aguFlagImm = agu_zig.aguFlagImm;
const aguXrEval = agu_zig.aguXrEval;

const alu_zig = @import("alu.zig");
const pReads = @import("flags.zig").pReads;
const aluWord = alu_zig.aluWord;

const x12_zig = @import("x12.zig");
const tstCond = x12_zig.tstCond;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const alu_slot_zig = @import("alu_slot.zig");
const Slot = alu_slot_zig.Slot;
const sReg = alu_slot_zig.sReg;

const mac_zig = @import("mac.zig");

const num_zig = @import("num.zig");
const bits = num_zig.bits;
const M24 = num_zig.M24;
const quarter1802 = num_zig.quarter1802;
const roundShr = num_zig.roundShr;
const shift23 = num_zig.shift23;
const shl7 = num_zig.shl7;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const run_zig = @import("run.zig");
const runLinear = run_zig.runLinear;
const yAddrE = run_zig.yAddrE;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;

const state_zig = @import("state.zig");
const otherHalf = @import("alu_other.zig").otherHalf;
const y_store = @import("y_store.zig");
const yData = y_store.yData;
const RunError = state_zig.RunError;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const transform_zig = @import("transform.zig");
const add1613 = transform_zig.add1613;
const sub1613 = transform_zig.sub1613;

const x19_loop_zig = @import("x19_loop.zig");
const x19_units_zig = @import("x19_units.zig");
const execX19Units = x19_units_zig.execX19Units;

/// Low5 0x19, four words: w3[31:29] picks what the slots are.
pub fn execX19(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 4) return RunError.UnknownForm;
    if (try x19_loop_zig.execX19MulJump(state, bundle)) return;
    if (isX19SumStore(bundle)) return execX19SumStore(gpa, state, bundle);
    return switch (bits(bundle[3], 31, 29)) {
        0 => execX19Units(gpa, state, bundle),
        1 => execX19Imm(state, bundle),
        2 => execX19Aagu(gpa, state, bundle),
        3 => execX19C3(gpa, state, bundle),
        4 => execX19Alu(gpa, state, bundle),
        5 => execX19Store(gpa, state, bundle),
        6 => execX19Mac(gpa, state, bundle),
        else => execX19C7(gpa, state, bundle),
    };
}

/// An AGU10 value from function w1[10:7]: x = e<w3[28:25]>, y = R<h[30:27]>, i = #h[26:11].
fn aguOfHead(state: *const State, bundle: []const u32) RunError!u32 {
    return agu10IEval(bits(bundle[1], 10, 7), state.e[bits(bundle[3], 28, 25)], state.r[bits(bundle[0], 30, 27)], bits(bundle[0], 26, 11));
}

fn setS(state: *State, k: u32, v: u32) void {
    state.setS(k, v & M24);
}

fn setE(state: *State, k: u32, v: u32) void {
    state.setE(k, v & 0xFFFF);
}

/// The jump of classes 101 and 111, to q + `off` (bits wide, signed) on p<k>.  An offset of 0 is none.
fn jumpBy(state: *State, k: u32, off: u32, comptime width: u5) void {
    const shift = 31 - width + 1;
    if (off != 0 and k != 0 and state.p[k] != 0) state.pending_jmp_offset = @as(i32, @bitCast(off << shift)) >> shift;
}

/// Class 101 (1975; replaces 1120, 1124 and 1245): the Y port at e<w3[28:25]> with w2[18], storing s<w3[6:3]> with w2[26]; s<w2[30:27]>
/// <- #h[26:11], signed, with w3[12:11] = 3; an AGU10 value into e<w1[6:3]> with w2[25:24] = 2; and a jump to q + {w2[1:0],
/// w1[31:18]} on p<{w3[2:0], w2[31]}>.
fn execX19Store(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    // The multiply (1909) and the other loads have no field known.
    if (bits(w1, 17, 11) != 0 or bits(w3, 24, 13) != 0 or bits(w3, 10, 7) != 0 or bits(w2, 17, 2) != 0) return RunError.UnknownForm;
    const s_dest = bits(w2, 30, 27);
    if (s_dest != 0 and bits(w3, 12, 11) != 3) return RunError.UnknownForm;
    const e_val = if (bits(w2, 25, 24) == 2) try aguOfHead(state, bundle) else null;
    if (bits(w2, 18, 18) == 1 and bits(w2, 26, 26) == 1) state.putY(gpa, state.e[bits(w3, 28, 25)], try yData(state, bits(w3, 6, 3), state.s[bits(w3, 6, 3)] & M24)) catch return RunError.OutOfMemory;
    jumpBy(state, bits(w3, 2, 0) << 1 | w2 >> 31, bits(w2, 1, 0) << 14 | w1 >> 18, 16);
    if (e_val) |v| setE(state, bits(w1, 6, 3), v);
    setS(state, s_dest, sx16To24(bits(bundle[0], 26, 11)));
}

/// Class 111 (1976; replaces 143, 793, 1027, 1028 and 1868): an AGU10 value into e<{w1[2:0], h[31]}> and R<w2[19:16]>; the Y word at
/// e<w3[28:25]> into s<w2[13:10]>, by w3[11:10] signed (1) or << 8 (3); the ALU slot, code h[10:5], m w3[9:7], # w2[9:6], a
/// s<w2[23:20]>, b s<w2[5:2]>, into s<w2[31:28]>; the rounded product of s<w3[24:21]> and s<w3[20:17]> into s<w3[16:13]>; and a
/// jump to q + {w2[0], w1[31:18]} on p<w1[6:3]>, which steers the ALU too (2188, kits 788 and 789).  Every operand is read before the writes.
fn execX19C7(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const alu_dest = bits(w2, 31, 28);
    const slot = Slot{ .code = bits(h, 10, 5), .m = bits(w3, 9, 7), .n = bits(w2, 9, 6), .s = .{ sReg(state, bits(w2, 23, 20)), sReg(state, bits(w2, 5, 2)) }, .p = .{ true, pReads(state, bits(w1, 6, 3)) } };
    const load_dest = bits(w2, 13, 10);
    const v = try aguOfHead(state, bundle);
    const hi_dest = bits(w3, 16, 13);
    const lo_dest = bits(w2, 27, 24);
    // 2196 (kits 800 and 801): the pair is s0 : s<w3[6:3]>.
    const mul = try y_store.multiply(state, &state.s, .of(w1 >> 11), .{ bits(w3, 24, 21), bits(w3, 20, 17), 0, bits(w3, 6, 3) }, hi_dest != 0 or lo_dest != 0);
    const alu = try slot.once(state, alu_dest != 0) orelse return orelse 0;
    const load = try class7Load(state, gpa, bundle, slot);
    // 2196 (kits 797 and 801): the jump on p<w1[6:3]>, p0 always, is off with w2[14]; one of 0 repeats the word.
    if (bits(w2, 14, 14) == 0 and pReads(state, bits(w1, 6, 3))) {
        const off = bits(w2, 0, 0) << 14 | w1 >> 18;
        if (off == 0) return RunError.RunawayProgram;
        state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
    }
    setE(state, bits(w1, 2, 0) << 1 | h >> 31, v);
    state.sendIdleCount();
    state.setR(bits(w2, 19, 16), v & 0xFFFF);
    setS(state, load_dest, load);
    setS(state, hi_dest, mul.hi);
    setS(state, lo_dest, mul.lo);
    setS(state, alu_dest, alu);
}

/// Class 111's Y port at e<w3[28:25]>, by w3[2:1] (2194, kits 796 to 798): 01 reads it, 11 stores s<w3[6:3]> there.
/// s<w2[13:10]> takes the word read, or the last one, by w3[12:10] (kit 800): 1 signed, 2 and 5 as it is, 3 << 8, 4 << 7; 0 is
/// the ALU slot's flag negated, 6 #h[20:5] and 7 the slot's other half.
fn class7Load(state: *State, gpa: std.mem.Allocator, bundle: []const u32, slot: Slot) RunError!u32 {
    const w3 = bundle[3];
    const addr = state.e[bits(w3, 28, 25)];
    const y = switch (bits(w3, 2, 1)) {
        1 => blk: {
            // An st.wr with 0..2 bundles between it and the load stalls it on silicon (804); 3..6 are unmeasured, 7 completes.
            if (state.since_st_wr < 7) return RunError.UnknownForm;
            break :blk state.loadY(addr);
        },
        else => state.yd,
    };
    if (bits(w3, 2, 1) == 3) {
        const from = bits(w3, 6, 3);
        state.putY(gpa, addr, try yData(state, from, sReg(state, from))) catch return RunError.OutOfMemory;
    }
    if (bits(bundle[2], 13, 10) == 0) return 0;
    return switch (@as(u3, @truncate(w3 >> 10))) {
        0 => @intFromBool(!(try slot.anyFlag(state, null) orelse return RunError.UnknownForm)),
        1 => sx16To24(y),
        2, 5 => y,
        3 => (y & 0xFFFF) << 8,
        4 => (y & 0xFFFF) << 7,
        6 => bits(bundle[0], 20, 5),
        7 => try otherHalf(slot, state) orelse RunError.UnknownForm,
    };
}

/// The R condition table (862, 864, 865, 867; x17 rsub too, 878): 16-bit signed tests of y,
/// conds 2 / 3 / 4 on y + 1, y - 1 and -y with 16-bit wrap.
pub fn rCond(cond: u32, y: u32) bool {
    const ys = sx16(y);
    return switch (cond & 0xF) {
        0 => true,
        1, 5 => false,
        2 => sx16((y +% 1) & 0xFFFF) > 0,
        3 => sx16((y -% 1) & 0xFFFF) > 0,
        4 => sx16((0 -% y) & 0xFFFF) > 0,
        6 => ys > 0,
        7, 13 => ys >= 0,
        8 => ys <= 0,
        9, 12 => ys < 0,
        10, 14 => ys != 0,
        else => ys == 0, // 11, 15
    };
}

/// Class 011 (1971; replaces 148, 149, 151, 154, 529, 611 to 613, 651, 654, 1841): the A AGU of x = A<w3[19:15]>, y =
/// R<w1[21:18]>, i = {w3[14:0], w2[31]} into A<h[29:25]>, and its sum with i into A<w1[26:22]>; the Y word at e<w3[28:25]>,
/// loaded with w2[9] and stored with w2[1] too; an X word at A<{w1[2:0], h[31:30]}>; and an AGU10 value into R<w1[14:11]>.
/// Every operand is read before the writes.
fn execX19C3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const stores = bits(w2, 9, 9) == 1 and w2 & 2 != 0;
    // Every measured load sets w1[27]; clearing it wedges (559).
    if (!stores and bits(w1, 27, 27) == 0) return RunError.UnknownForm;
    const y = state.r[bits(w1, 21, 18)];
    const i = bits(w3, 14, 0) << 1 | w2 >> 31;
    const fn3 = bits(w3, 24, 20);
    const x = state.readA(bits(w3, 19, 15));
    const agu = agu3Eval(fn3, x, y, i);
    const e_addr = state.e[bits(w3, 28, 25)];
    const y_word: u32 = if (bits(w2, 9, 9) == 1 and !stores) (state.getY(e_addr) orelse 0) & M24 else 0;
    const x_index = bits(w1, 2, 0) << 2 | h >> 30;
    const s_dest = bits(h, 24, 21);
    const s_val = if (s_dest == 0) 0 else try class3Mux(state, bundle, if (bits(w2, 4, 4) == 1) y_word else agu, x_index);
    const r_dest = bits(w1, 14, 11);
    // The R slot's constant is class 001's; w2[10] gives it the A AGU's value instead.
    const r_val = if (r_dest == 0) 0 else if (bits(w2, 10, 10) == 1) agu else try agu10IEval(bits(w1, 10, 7), e_addr, y, bits(w2, 30, 15));
    // 1995 (148, kit 694): beside a store the e slot takes the immediate h[20:5].
    const a_dest = bits(h, 29, 25);
    const step_dest = bits(w1, 26, 22);
    if (step_dest != 0 and (stores or fn3 == 21)) return RunError.UnknownForm;
    const x_store: ?u32 = if (bits(w2, 13, 9) == 0b01101) state.s[bits(w2, 8, 5)] & M24 else null;
    const x_addr = state.readA(x_index);
    if (stores) state.putY(gpa, e_addr, try yData(state, (w2 & 1) << 3 | w1 >> 29, state.s[(w2 & 1) << 3 | w1 >> 29] & M24)) catch return RunError.OutOfMemory;
    if (x_store) |v| state.putX(gpa, x_addr, v) catch return RunError.OutOfMemory;
    if (a_dest != 0) state.setA(a_dest, if (bits(w2, 11, 11) == 1) y_word else agu);
    if (step_dest != 0) state.setA(step_dest, (aguXrEval(fn3, x, y) +% i) & 0xFFFF);
    state.setS(s_dest, s_val);
    const e_dest = bits(w1, 6, 3);
    if (bits(w2, 9, 9) == 1 and !stores) state.yd = y_word;
    if (stores) state.setE(e_dest, bits(h, 20, 5)) else if (bits(w2, 9, 9) == 1) state.setE(e_dest, y_word);
    state.setR(r_dest, r_val);
}

/// s<h[24:21]>'s mux w1[17:15]: 0 and 7 zero, 1 and 2 `value`, 4 and 5 the X word << 7 (16 bits) and as it is.
fn class3Mux(state: *State, bundle: []const u32, value: u32, x_index: u32) RunError!u32 {
    switch (bits(bundle[1], 17, 15)) {
        0, 7 => return 0,
        1 => return sx16To24(value),
        2 => return value,
        4, 5 => |mux| {
            // 649: A0 is not a plain address register.
            if (x_index == 0) return RunError.UnknownForm;
            const d = (state.readX(state.readA(x_index)) orelse 0) & M24;
            return if (mux == 4) shl7(d) else d;
        },
        else => return RunError.UnknownForm,
    }
}

/// Class 100 (1970; replaces 147, 454, 533, 646, 699, 851, 852, 857, 883, 1226, 1229): the ALU slot, code h[10:5], m w1[13:11],
/// # w1[23:20], a = s<w1[19:16]>, b = s<w2[21:18]>, steered by p<w1[6:3]>, into s<w1[27:24]>; the loads of x19Loads; an
/// AGU10 value into e<{w1[2:0], h[31]}>; and a flag into p<w2[17:14]>.  Every operand is read before the writes.
fn execX19Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    // 699, 644: code 0x3F at m 3 gave b + 2 here and b + 1 on 0x18.
    if (bits(w1, 14, 14) == 0 or (bits(h, 10, 5) == 0x3F and bits(w1, 13, 11) == 3)) return RunError.UnknownForm;
    const slot: Slot = .{
        .code = bits(h, 10, 5),
        .m = bits(w1, 13, 11),
        .n = bits(w1, 23, 20),
        .s = .{ sReg(state, bits(w1, 19, 16)), sReg(state, bits(w2, 21, 18)) },
        .p = .{ true, pReads(state, bits(w1, 6, 3)) },
    };
    const dest = bits(w1, 27, 24);
    const e_dest = bits(w1, 2, 0) << 1 | h >> 31;
    const e_val = try sentTo(e_dest, agu10IEval(bits(w1, 10, 7), state.e[bits(bundle[3], 28, 25)], state.r[bits(h, 30, 27)], bits(h, 26, 11)));
    const loads = try x19Loads(state, bundle, dest);
    const flag = x19Compared(state, bundle) orelse try x19YBit(state, bundle);
    const v = try slot.once(state, dest != 0) orelse return orelse 0;
    // 1994 (kit 693): the X port w2[10:9] = 11 stores s<w1[31:28]> at X:[A<w2[26:22]>].
    if (bits(w2, 10, 9) == 3) state.putX(gpa, state.readA(bits(w2, 26, 22)), state.s[w1 >> 28] & M24) catch return RunError.OutOfMemory;
    state.setS(bits(w2, 7, 4), loads.x);
    state.setS(bits(w2, 30, 27), loads.muxed);
    state.setS(dest, v);
    state.setE(e_dest, e_val & 0xFFFF);
    state.sendIdleCount();
    const p_dest = bits(w2, 17, 14);
    if (p_dest != 0) if (flag) |on| {
        state.p[p_dest] = @intFromBool(on);
    };
}

/// 1898 (kits 551, 657): p<w2[17:14]> <- fn w3[24:20] of A<w3[19:15]>, R<h[30:27]> and {w3[14:0], w2[31]}.  Null below 16.
fn x19Compared(state: *const State, bundle: []const u32) ?bool {
    const w3 = bundle[3];
    const fn_op = bits(w3, 24, 20);
    if (fn_op < 16) return null;
    return aguFlagImm(state, fn_op, bits(w3, 19, 15), state.r[bits(bundle[0], 30, 27)], bits(w3, 14, 0) << 1 | bundle[2] >> 31);
}

/// 858: ytst's flag, !(Y:[e<w3[28:25]>] & 1), under function 0; w2[0] skips it.  An address with bit 15 set is
/// unmeasured (852).
fn x19YBit(state: *State, bundle: []const u32) RunError!?bool {
    if (bits(bundle[2], 17, 14) == 0 or bundle[2] & 1 == 1 or bits(bundle[3], 23, 20) != 0) return null;
    const addr = state.e[bits(bundle[3], 28, 25)];
    if (addr & 0x8000 != 0) return RunError.UnknownForm;
    return state.loadY(addr) & 1 == 0;
}

/// Class 100's two loads (533): s<w2[7:4]> <- X = X:[A<w2[26:22]>], and s<w2[30:27]> <- mux w2[3:1]: 0 zero, 1 the Y word at
/// e<w3[28:25]> (1970), 4 X[15:0] << 7 (884), 5 X; the others are OPEN.  Two writes to one s are refused.
fn x19Loads(state: *State, bundle: []const u32, alu_dest: u32) RunError!struct { x: u32, muxed: u32 } {
    const w2 = bundle[2];
    const d1 = bits(w2, 7, 4);
    const d2 = bits(w2, 30, 27);
    if ((d1 != 0 and (d1 == d2 or d1 == alu_dest)) or (d2 != 0 and d2 == alu_dest)) return RunError.UnknownForm;
    const x: u32 = if (d1 == 0 and d2 == 0) 0 else state.readX(state.readA(bits(w2, 26, 22))) orelse 0;
    const muxed: u32 = switch (bits(w2, 3, 1)) {
        0 => 0,
        1 => sx16To24(state.loadY(state.e[bits(bundle[3], 28, 25)])),
        4 => (x & 0xFFFF) << 7,
        5 => x,
        else => return RunError.UnknownForm,
    };
    return .{ .x = x, .muxed = muxed };
}

/// Class 001 (1974; replaces 272, 891, 1031, 1532, 1629, 1838 and 1911): an AGU10 value, fn w1[4:1] of x = e<w3[28:25]>, y =
/// R<h[28:25]> and i = #w2[30:15], into e<{w1[0], h[31:29]}> and s<h[24:21]>; the Y word at x, or #h[20:5], into R<w1[16:13]>; an
/// X word into s<w1[23:20]>; a flag of A<w3[19:15]> and y into p<w1[12:9]>; and a jump to q + w1[31:24] on p<w1[8:5]>.
/// Every operand is read before the writes.
fn execX19Imm(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const y_reg = bits(h, 28, 25);
    const x = state.e[bits(w3, 28, 25)] & 0xFFFF;
    const y = if (y_reg == 0) 0 else state.r[y_reg];
    const v = try agu10IEval(bits(w1, 4, 1), x, y, bits(w2, 30, 15));
    const y_word = if (bits(w2, 3, 3) == 1) state.loadY(x) else state.yd & M24;
    if (bits(w2, 4, 4) == 1) return RunError.UnknownForm;
    const r_dest = bits(w1, 16, 13);
    // w2[14:13]: R takes the immediate with [14], else the Y word, without w2[3] the Y latch (INFERRED: 0 in one row, the latch being 0).
    const r_val = if (bits(w2, 14, 14) == 1) bits(h, 20, 5) else y_word;
    const x_dest = bits(w1, 23, 20);
    if (x_dest != 0 and bits(w2, 12, 11) != 2) return RunError.UnknownForm;
    const x_val = if (x_dest == 0) 0 else (state.readX(state.readA(bits(w2, 10, 6))) orelse 0) & M24;
    const flag = x19ImmFlag(state, bundle, y);
    const jump_p = bits(w1, 8, 5);
    if (jump_p != 0 and state.p[jump_p] != 0) state.pending_jmp_offset = @intCast(w1 >> 24);
    const e_dest = bits(w1, 0, 0) << 3 | h >> 29;
    const e_val = if (bits(w2, 5, 5) == 1) y_word else v;
    state.setE(e_dest, e_val);
    state.sendIdleCount();
    state.setS(bits(h, 24, 21), v);
    state.setR(r_dest, r_val);
    state.setS(x_dest, x_val);
    if (bits(w1, 12, 9) != 0) state.p[bits(w1, 12, 9)] = @intFromBool(flag);
}

/// w2[13] = 1 takes the constant {w3[14:0], w2[31]} in, 0 leaves the flag to x and y.
fn x19ImmFlag(state: *const State, bundle: []const u32, y: u32) bool {
    const w3 = bundle[3];
    const fn_op = bits(w3, 24, 20);
    const k = bits(w3, 19, 15);
    if (bits(bundle[2], 13, 13) == 1) return aguFlagImm(state, fn_op, k, y, bits(w3, 14, 0) << 1 | bundle[2] >> 31);
    return aguFlag(state, fn_op, k, y);
}

/// 1839: the sum beside a store; h[25] = 0 is only seen with 1c000019 10048141 and its sister.
fn isX19SumStore(bundle: []const u32) bool {
    return bundle.len == 4 and bundle[0] & 0x7DFFFFFF == 0x1C000019 and bundle[1] & 0x0FFF7000 == 0x00040000 and
        bundle[2] & ~@as(u32, 0x1F << 17) == 0x00C00000 and bundle[3] & ~@as(u32, 0x000F8078) == 0;
}

/// 1839 (kits 630, 631: 52 of 52, twelve register sets): X:[A<w2[21:17]>] <- s<w1[31:28]>; s<w1[11:8]> <-
/// s<w3[6:3]> + s<w1[7:4]>, or minus it with w1[15] = 1, held to 24 bits (1750); A<{w1[3:0], h[31]}> <-
/// A<w3[19:15]> + 1.  Every operand is read before the writes.
fn execX19SumStore(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w3 = bundle[3];
    const a = state.s[(w3 >> 3) & 0xF];
    const b = state.s[(w1 >> 4) & 0xF];
    const sum = if ((w1 >> 15) & 1 == 1) sub1613(a, b) else add1613(a, b);
    const next = (state.readA((w3 >> 15) & 0x1F) +% 1) & 0xFFFF;
    state.putX(gpa, state.readA((bundle[2] >> 17) & 0x1F), state.s[w1 >> 28] & M24) catch return RunError.OutOfMemory;
    state.setS((w1 >> 8) & 0xF, sum);
    state.setA((w1 & 0xF) << 1 | bundle[0] >> 31, next);
}

/// Class 110 (1973; replaces 145, 312, 384 to 386, 462, 807, 1047, 1561, 1607, 1632, 1753, 1776, 1821 and 1908): the head's ALU
/// slot into s<h[18:15]>, its flag into p<w2[16:13]>; the multiply of s<w2[8:5]> and s<w2[4:1]>, its high half into s<w2[12:9]>;
/// an AGU10 value of e<w3[28:25]> and R<w3[14:11]>; the A AGU of A<w3[19:15]> and the same R into A<w2[21:17]>; an X store; and a
/// jump on p<{w3[2:0], w2[31]}>, which steers the ALU slot too.  Every operand is read before the writes.
fn execX19Mac(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const p_reg = bits(w3, 2, 0) << 1 | w2 >> 31;
    const slot = Slot.ofHead(state, h, p_reg);
    const alu_dest = bits(h, 18, 15);
    const p_dest = bits(w2, 16, 13);
    const alu = try slot.once(state, alu_dest != 0) orelse return;
    const on = if (p_dest == 0) false else try slot.anyFlag(state, alu) orelse return;
    // 2196 (kit 802): the pair is s<{w2[0], w1[31:29]}> : s<w3[6:3]>.
    const mul = try y_store.multiply(state, &state.s, .of(w1 >> 11), .{ bits(w2, 4, 1), bits(w2, 8, 5), (w2 & 1) << 3 | w1 >> 29, bits(w3, 6, 3) }, true);
    const x = state.e[bits(w3, 28, 25)];
    const y = state.r[bits(w3, 14, 11)];
    const e_dest = bits(w1, 6, 3);
    const e_mux = bits(w2, 25, 24);
    // w2[25:24]: 1 and 3 give the e the product, 0 (2196, kit 802) and 2 the AGU's value.
    const e_val: ?u32 = if (e_mux & 1 == 1) mul.lo & 0xFFFF else if (e_mux == 0 and e_dest == 0) null else try sentTo(e_dest, tenOf(w1, w2, x, y));
    const r_dest = bits(w3, 10, 7);
    const r_val = if (r_dest == 0) 0 else if (bits(w2, 28, 28) == 1) try tenOf(w1, w2, x, y) else mul.lo & 0xFFFF;
    const a_val = aguXrEval(bits(w3, 24, 20), state.readA(bits(w3, 19, 15)), y);
    const stores = bits(w2, 23, 22) == 3;
    const taken = p_reg != 0 and state.p[p_reg] != 0;
    if (stores) state.putX(gpa, state.readA(bits(w1, 2, 0) << 2 | h >> 30), state.s[(w2 & 1) << 3 | w1 >> 29] & M24) catch return RunError.OutOfMemory;
    state.setS(bits(w2, 12, 9), mul.hi);
    if (alu_dest != 0) state.setS(alu_dest, alu.?);
    if (e_val) |v| state.setE(e_dest, v);
    state.setR(r_dest, r_val);
    if (bits(w2, 21, 17) != 0) state.setA(bits(w2, 21, 17), a_val);
    if (p_dest != 0) state.p[p_dest] = @intFromBool(on);
    // 1992: w1[28:18], signed; the bits above it name the store's register.
    const off = @as(i32, @bitCast(w1 << 3)) >> 21;
    // An offset of 0 is no jump (kit 687).
    if (taken and off != 0) state.pending_jmp_offset = off;
}

/// Class 110's AGU10 value; with w2[25] = 0 it is AGU10Q's, whose third operand has no field known.
fn tenOf(w1: u32, w2: u32, x: u32, y: u32) RunError!u32 {
    const fn_op = bits(w1, 10, 7);
    if (bits(w2, 25, 25) == 1) return agu10Eval(fn_op, x, y);
    return if (fn_op == 5 or fn_op >= 10) RunError.UnknownForm else agu10qEval(fn_op, x, y, 0);
}

/// x19aagu (fact 144, 152, 335, 341, 342), every slot reading before any writes:
///   T = agu_xr[w3[24:20]](x = A<w3[19:15]>, r = R<h[30:27]>), i = 2*w3[14:0] | w2[31];
///   A<w1[7:3]> <- T + i when w1[25] (fn 21: only A0, discarded);
///   A<w1[20:16]> <- T (fn 21: x - i), or s<w2[21:18]> with w1[15];
///   e<{w1[2:0], h[31]}> <- s<w2[21:18]>;
///   X:[A<w2[26:22]>] <- s<w1[24:21]>, all 24 bits (693, 1906), when w1[8] and w1[10];
///   R<w1[14:11]> <- (w2[13] ? AGU10 : table B)[w1[31:28]](x = e<w3[28:25]>, y = R<h[30:27]>,
///     i = h[26:11]);
///   e<w2[3:0]> <- w2[13] = 0: table B, + i on fn 12-15; w2[13] = 1: e<w2[7:4]> - 1 on fn < 12,
///     else E1[fn - 12] (measured with w2[7:4] = 0 only);
///   s<w2[30:27]> <- Y:[e<w3[28:25]>] << 8, all 24 bits (1906), when w2[12:11] = 2 (the other muxes OPEN).
/// w1[27:26] = 10 arms the halt deadline (2029, kit 696), as 0x18's w2[18:17] does; 00 wedges.
fn execX19Aagu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    if ((w1 >> 26) & 3 == 0) return RunError.UnknownForm;
    const fn_a: u32 = (w3 >> 20) & 0x1F;
    const x: u32 = state.readA((w3 >> 15) & 0x1F);
    const ry: u32 = state.r[(h >> 27) & 0xF];
    const i: u32 = ((w3 & 0x7FFF) << 1) | (w2 >> 31);
    const t: u32 = aguXrEval(fn_a, x, ry);
    // 2171 (kit 753): under code h[10:5] = 0 s<w2[23:20]> is added; under others not, INFERRED from the words before it.
    const added: u32 = if (bits(h, 10, 5) == 0) sReg(state, bits(w2, 23, 20)) else 0;
    const s_src: u32 = (sReg(state, bits(w2, 21, 18)) +% added) & M24;

    const main_dest: u32 = if ((w1 >> 25) & 1 == 1) (w1 >> 3) & 0x1F else 0;
    if (fn_a == 21 and main_dest != 0) return RunError.UnknownForm;
    const main_val: u32 = (t +% i) & 0xFFFF;
    const copy_dest: u32 = (w1 >> 16) & 0x1F;
    const copy_val: u32 = if ((w1 >> 15) & 1 == 1) s_src else if (fn_a == 21) (x -% i) & 0xFFFF else t;
    const e2_dest: u32 = ((w1 & 7) << 1) | (h >> 31);

    const st_on = (w1 >> 8) & 1 == 1 and (w1 >> 10) & 1 == 1;
    // One of the two alone changes no register (kit 753); that it stores nothing is INFERRED.
    const st_addr: u32 = state.readA((w2 >> 22) & 0x1F);
    const st_val: u32 = state.s[(w1 >> 21) & 0xF] & M24;

    const fn_r: u32 = w1 >> 28;
    const ex: u32 = state.e[(w3 >> 25) & 0xF];
    const ri: u32 = (h >> 11) & 0xFFFF;
    const use10 = (w2 >> 13) & 1 == 1;
    // 1977 (kit 688): table B's third operand.
    const q = state.counterE((w2 >> 4) & 0xF);
    const r_dest: u32 = (w1 >> 11) & 0xF;
    const r_val: u32 = if (r_dest == 0) 0 else if (use10) try agu10IEval(fn_r, ex, ry, ri) else agu10qIEval(fn_r, ex, ry, q, ri);
    const p_dest = bits(w2, 17, 14);
    // Without a constant in the A slot its flag has none either (one word).
    const flag = if (bits(w1, 25, 25) == 1) aguFlagImm(state, fn_a, bits(w3, 19, 15), ry, i) else aguFlag(state, fn_a, bits(w3, 19, 15), ry);
    const e1_dest: u32 = w2 & 0xF;
    const e1_val: u32 = if (e1_dest == 0) 0 else if (use10) blk: {
        if (fn_r < 12) break :blk state.countDown((w2 >> 4) & 0xF);
        if ((w2 >> 4) & 0xF != 0) return RunError.UnknownForm;
        break :blk switch (fn_r) {
            12 => (ry +% ri) & 0xFFFF,
            13 => (ex +% ry +% ri) & 0xFFFF,
            14 => ((ry >> 1) +% ri) & 0xFFFF,
            else => ry >> 1,
        };
    } else (agu10qIEval(fn_r, ex, ry, q, ri) +% (if (fn_r >= 12) ri else 0)) & 0xFFFF;
    if (e1_dest != 0 and e1_dest == e2_dest) return RunError.UnknownForm;

    const sd: u32 = (w2 >> 27) & 0xF;
    const yv: u32 = if (sd == 0) 0 else (state.getY(try yAddrE(state, (w3 >> 25) & 0xF)) orelse 0) & M24;
    const sv: ?u32 = if (sd == 0) null else switch ((w2 >> 11) & 3) {
        2 => (yv << 8) & M24,
        else => return RunError.UnknownForm,
    };

    if (st_on) state.putX(gpa, st_addr, st_val) catch return RunError.OutOfMemory;
    if (p_dest != 0) state.p[p_dest] = @intFromBool(flag);
    if (main_dest != 0) state.setA(main_dest, main_val);
    if (copy_dest != 0) state.setA(copy_dest, copy_val);
    state.setR(r_dest, r_val);
    state.setE(e2_dest, s_src & 0xFFFF);
    state.setE(e1_dest, e1_val);
    if (sv) |v| {
        state.setS(sd, v);
        state.yd = yv; // 571
    }
}

test "0x19 op 23: a negative count is a rounded right shift; left shifts saturate both ways" {
    try testing.expectEqual(@as(i64, 0x700), shift23(7, 8)); // own-x19alu
    try testing.expectEqual(@as(i64, 0x71), shift23(0x708, -4));
    try testing.expectEqual(@as(i64, -0x70), shift23(-0x708, -4));
    try testing.expectEqual(@as(i64, 0x7FFFFF), shift23(0x400000, 2));
    try testing.expectEqual(@as(i64, -0x800000), shift23(-0x400000, 2));
    try testing.expectEqual(@as(i64, -16), shift23(-1, 4));
    // 515 (own-x19shrfar and its sweep): counts past 23 shift fully out, no wrap mod 32 or 64
    for ([_]i64{ 0x7FFFFF, 0x400000, -0x400000, -1, -0x800000 }) |a| {
        for ([_]i64{ -24, -25, -31, -32, -40, -64 }) |b| try testing.expectEqual(@as(i64, 0), shift23(a, b));
        for ([_]i64{ 24, 40 }) |b| try testing.expectEqual(@as(i64, if (a > 0) 0x7FFFFF else -0x800000), shift23(a, b));
    }
}

test "x19.alu #23 with a negative count register shifts right, rounded" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x708;
    state.s[6] = 0xFFFFFC; // -4
    const b_alu = try asm_mod.assembleOne("x19.alu s7, s3, s6, #23");
    const b_halt = try asm_mod.assembleOne("x17.halt");
    var buf: [16]u32 = undefined;
    @memcpy(buf[0..b_alu.len], b_alu.slice());
    @memcpy(buf[b_alu.len .. b_alu.len + b_halt.len], b_halt.slice());
    _ = try runLinear(testing.allocator, &state, buf[0 .. b_alu.len + b_halt.len]);
    try testing.expectEqual(@as(u32, 0x71), state.s[7]);
}

test "x19 xrd writes A<h[29:25]> <- AGU3 after its read (fact 654)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[4] = 0x45;
    state.a[8] = 0x48;
    state.a[6] = 0x60;
    try state.putX(testing.allocator, 0x48, 0x77);
    try state.putX(testing.allocator, 0x60, 0x222);
    // 08e00019 08028002 80003000 60530554: s7 <- X:[A8], A4 <- A6 (fn 5).
    try executeBundle(testing.allocator, &state, &.{ 0x08e00019, 0x08028002, 0x80003000, 0x60530554 });
    try testing.expectEqual(@as(u32, 0x77), state.s[7]);
    try testing.expectEqual(@as(u32, 0x60), state.a[4]);
}

test "x19k beside its X store loads A with the store pointer + 1 (fact 994)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[10] = 0x2A0;
    try executeBundle(testing.allocator, &state, &.{ 0x800213f9, 0x80140000, 0x01d40000, 0x00050000 });
    try testing.expectEqual(@as(u32, 0x2A1), state.a[1]);
    try testing.expectEqual(@as(u32, 0x2A0), state.a[10]);
    try testing.expectEqual(@as(u32, 0x109F), state.e[1]);
}

test "the getb x19 reads w1[23:20] + 1 stream bits into s<w1[27:24]> (facts 1014, 1015)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.stream.appendSlice(testing.allocator, &.{ 0x11, 0x22 });
    state.stream_on = true;
    state.stream_bit = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00000419, 0x53304000, 0x81008701, 0x81E78000 });
    try testing.expectEqual(@as(u32, 8), state.s[3]);
    state.stream_bit = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00000419, 0x55504000, 0x81008701, 0x81E78000 });
    try testing.expectEqual(@as(u32, 0x22), state.s[5]);
    try testing.expectEqual(@as(usize, 9), state.stream_bit);
}

test "x19 20000019 steps e2 back by R4 (fact 1025)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.r[4] = 0x3004;
    try executeBundle(testing.allocator, &state, &.{ 0x20000019, 0x49E803A9, 0x00000000, 0xE4000001 });
    try testing.expectEqual(@as(u32, 0xE01C), state.e[2]);
}

test "x19 00000019 00100129 loads s1 from Y:[e2] and steps e2 (fact 1027)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1030;
    try state.putY(testing.allocator, 0x1030, 0xE203);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00100129, 0x00000400, 0xE4000403 });
    try testing.expectEqual(@as(u32, 0xFFE203), state.s[1]);
    try testing.expectEqual(@as(u32, 0x1031), state.e[2]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[5] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xFFF00129, 0x00000403, 0xE4000403 });
    try testing.expectEqual(@as(u32, 0x1032), state.e[2]);
    try testing.expectEqual(@as(?i32, -4), state.pending_jmp_offset);
}

test "x19imm fn 11 is y - i, its R load from the old e (fact 1031)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[5] = 0x10;
    state.e[3] = 0x1040;
    try state.putY(testing.allocator, 0x1040, 0xE204);
    try executeBundle(testing.allocator, &state, &.{ 0x6A000019, 0x00070816, 0x00022008, 0x27D38000 });
    try testing.expectEqual(@as(u32, 0x000C), state.e[3]);
    try testing.expectEqual(@as(u32, 0xE204), state.r[8]);
}

test "x19imm sets a flag from an A register against a constant (fact 1838)" {
    // Kit 632: codes A to F at 20, 21, 22 and 0x8000 against 21.
    const want = [6][4]u8{ .{ 0, 1, 1, 0 }, .{ 1, 0, 0, 1 }, .{ 0, 0, 1, 0 }, .{ 1, 1, 0, 1 }, .{ 1, 0, 1, 1 }, .{ 0, 1, 0, 0 } };
    for (want, 0xA..) |row, code| for (row, [_]u32{ 20, 21, 22, 0x8000 }) |w, v| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(5, v);
        state.p[1] = 1 - w;
        try executeBundle(testing.allocator, &state, &.{ 0x2C000019, 0x00060216, 0x80022000, 0x2102800A | @as(u32, @intCast(code)) << 20 });
        try testing.expectEqual(w, state.p[1]);
    };
}

test "x19imm sets a flag from an R register against an A register (fact 1838)" {
    const Case = struct { w: [4]u32, p: u4, r: u4, a: u5 = 0, av: u32 = 0, v: [3]u32, want: [3]u8 };
    const cases = [_]Case{
        .{ .w = .{ 0x06000019, 0x00046200, 0x00000008, 0x37800000 }, .p = 1, .r = 3, .v = .{ 0, 1, 0x8000 }, .want = .{ 1, 0, 1 } },
        .{ .w = .{ 0x18000019, 0x00045000, 0x00000008, 0x27A00000 }, .p = 8, .r = 12, .v = .{ 0, 1, 0x8000 }, .want = .{ 0, 1, 1 } },
        .{ .w = .{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 }, .p = 2, .r = 2, .v = .{ 0, 1, 0x8000 }, .want = .{ 1, 0, 0 } },
        .{ .w = .{ 0x04000019, 0x00058C00, 0x00000008, 0x29D20000 }, .p = 6, .r = 2, .a = 4, .av = 0x400, .v = .{ 0x3FF, 0x400, 0x8000 }, .want = .{ 0, 1, 0 } },
        .{ .w = .{ 0x04000019, 0x00058C00, 0x00000008, 0x29D20000 }, .p = 6, .r = 2, .a = 4, .av = 5, .v = .{ 0x3FF, 0x400, 0x8000 }, .want = .{ 1, 1, 0 } },
    };
    for (cases) |c| for (c.v, c.want) |v, w| {
        var state = State{};
        defer state.deinit(testing.allocator);
        if (c.a != 0) state.setA(c.a, c.av);
        state.r[c.r] = v;
        state.p[c.p] = 1 - w;
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(w, state.p[c.p]);
    };
}

test "00000019 08000a40 .. sets p5 unless A9 is 15 (fact 1838)" {
    for ([_][2]u32{ .{ 15, 0 }, .{ 14, 1 }, .{ 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(9, c[0]);
        state.p[5] = @intCast(1 - c[1]);
        try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x08000A40, 0x80002000, 0x21E48007 });
        try testing.expectEqual(c[1], state.p[5]);
    }
}

test "x19a3 steps a second A register by the constant beside its load (fact 1841)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(9, 0x290);
    state.setA(14, 0x2E0);
    try state.putX(testing.allocator, 0x290, 0x0E0009);
    try executeBundle(testing.allocator, &state, &.{ 0x41000019, 0x0B828002, 0x00003000, 0x60548001 });
    try testing.expectEqual(@as(u32, 0x0E0009), state.s[8]);
    try testing.expectEqual(@as(u32, 0x292), state.readA(14));
    try testing.expectEqual(@as(u32, 0x290), state.readA(9));
}

test "x19 sum beside a store: the store, the sum and the step name their own registers (fact 1839)" {
    // Kit 631's first set: X:[A13] <- s5, s7 <- s3 - s8, A10 <- A5 + 1.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(5, 0x250);
    state.setA(13, 0x2D0);
    state.s[3] = 0x10;
    state.s[5] = 0x123456;
    state.s[8] = 0x30;
    try executeBundle(testing.allocator, &state, &.{ 0x1E000019, 0x50048785, 0x00DA0000, 0x00028018 });
    try testing.expectEqual(@as(?u32, 0x123456), state.getX(0x2D0));
    try testing.expectEqual(@as(u32, 0xFFFFE0), state.s[7]);
    try testing.expectEqual(@as(u32, 0x251), state.readA(10));
    try testing.expectEqual(@as(u32, 0x250), state.readA(5));
}

test "x19imm 6a000019 clears p4 (fact 1036)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(7, 1);
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x6A000019, 0x00070816, 0x00022008, 0x27D38000 });
    try testing.expectEqual(@as(u8, 0), state.p[4]);
}

test "x19 80000019 steps e13 down into R13, and jumps + 0xA33 on p1 (1037, 1484, 1545)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x80000019, 0x28CC020E, 0x000D0000, 0xFA000001 };
    state.e[13] = 0x30;
    state.r[13] = 0xE0;
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0xA33), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x2F), state.e[13]);
    try testing.expectEqual(@as(u32, 0x2F), state.r[13]);
    state.pending_jmp_offset = null;
    state.p[1] = 0;
    state.e[13] = 0x10D0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x10CF), state.e[13]);
    try testing.expectEqual(@as(u32, 0x10CF), state.r[13]);
}

test "x19 9884b9f9 runs s9 <- s6 - s7 and branches back on p3 (facts 1047, 1086)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x9884B9F9, 0x3F9C0002, 0x80D40001, 0xC0050001 };
    state.s[6] = 0x623;
    state.s[7] = 0x723;
    state.a[10] = 0x2A0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0xFFFF00), state.s[9]);
    try testing.expectEqual(@as(u32, 0x2A1), state.a[10]);
    state.p[3] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, -0x19), state.pending_jmp_offset);
}

test "20000019 49e803a9 .. jumps + 0x127A on p5 (facts 1823, 1868)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[5] = p;
        state.e[2] = 0x7F;
        state.r[4] = 0x7F;
        state.r[8] = 0xE;
        try executeBundle(gpa, &state, &.{ 0x20000019, 0x49E803A9, 0x00000000, 0xE4000001 });
        try testing.expectEqual(@as(u32, 0), state.e[2]);
        try testing.expectEqual(@as(u32, 0xE), state.r[8]);
        try testing.expectEqual(@as(?i32, if (p == 1) 0x127A else null), state.pending_jmp_offset);
    }
}

test "x19's jump carries an AGU op to an e and an R register, forward or back (fact 1868)" {
    const gpa = testing.allocator;
    const C = struct { w: [4]u32, e: u32, r: u32, v: u32, p: u32, off: i32 };
    for ([_]C{
        .{ .w = .{ 0xA1538019, 0x37C4050D, 0, 0xE0000001 }, .e = 11, .r = 0, .v = 0x2A74, .p = 1, .off = 0xDF1 },
        .{ .w = .{ 0x20000019, 0x3FA40088, 0x00050000, 0xE0000001 }, .e = 0, .r = 5, .v = 4, .p = 1, .off = 0xFE9 },
        .{ .w = .{ 0x00000019, 0xFFF00010, 0x00000001, 0xE0000001 }, .e = 0, .r = 0, .v = 0, .p = 2, .off = -4 },
    }) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[4] = 4;
        state.p[c.p] = p;
        try executeBundle(gpa, &state, &c.w);
        if (c.e != 0) try testing.expectEqual(c.v, state.e[c.e]);
        if (c.r != 0) try testing.expectEqual(c.v, state.r[c.r]);
        try testing.expectEqual(@as(?i32, if (p != 0) c.off else null), state.pending_jmp_offset);
    };
}

test "0x19's immediate form jumps by w1[31:24] on the old p<w1[8:5]> (1911, kits 583, 609, 615)" {
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[1] = p;
        state.setA(2, 5);
        try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xB1000220, 0x00002000, 0x21A10001 });
        try testing.expectEqual(if (p == 1) @as(?i32, 0xB1) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u8, 1), state.p[1]);
    }
}
