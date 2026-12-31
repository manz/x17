//! Low5 0x18.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;
const aguWraps = agu_zig.aguWraps;
const wrapOnce = agu_zig.wrapOnce;
const agu10Eval = agu_zig.agu10Eval;
const agu10bEval = agu_zig.agu10bEval;
const agu3Eval = agu_zig.agu3Eval;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const alu_slot_zig = @import("alu_slot.zig");
const slotAluOn = alu_slot_zig.slotAluOn;
pub const Slot = alu_slot_zig.Slot;
const sReg = alu_slot_zig.sReg;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const flags_zig = @import("flags.zig");
const pReads = flags_zig.pReads;
const ptstRel = flags_zig.ptstRel;
const ptstValue = flags_zig.ptstValue;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const bits = num_zig.bits;
const roundShr = num_zig.roundShr;
const shl7 = num_zig.shl7;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

const x00_zig = @import("x00.zig");
const cond646 = x00_zig.cond646;

const x02_zig = @import("x02.zig");

const mac_zig = @import("mac.zig");
const Mac = mac_zig.Mac;
const mac48 = mac_zig.mac48;

/// Class 001 (fact 199): R slot R<w3[10:7]> <- head[30] = 0:
/// AGU10B[w1[31:28]](x = e<w3[28:25]>, y = R<w3[14:11]>); head[30] = 1:
/// AGU3[w3[24:20]](x = A<w3[19:15]>, y = R<w3[14:11]>).  Y store (w1[19]
/// and w2[11]) of s<head[25:22]> at Y:[e<w3[28:25]>].  Then the multiply.
pub fn execX18C1(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    // 745, 1882 (kit 658): w1[26] = 0 arms the halt deadline, as class 000's w2[18].
    const arms = (w1 >> 26) & 1 == 0;
    if (arms) state.arm_now = true;
    const xe_val: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.r[(w3 >> 11) & 0xF];
    const dest_r: u32 = (w3 >> 7) & 0xF;
    const fn3: u32 = bits(w3, 24, 20);
    // 2175 (kit 754): h[21] makes the e slot a count, and then the address unit is without its third operand (199).
    const counts = bits(h, 21, 21) == 1;
    const from = state.counterE(bits(w2, 7, 4));
    const step = if (counts) agu10bEval(w1 >> 28, xe_val, y) else agu_zig.agu10qEval(w1 >> 28, xe_val, y, from);
    // 1968: the sum wraps by R<w2[27:24]>, as class 010's.
    const r_val: u32 = if ((h >> 30) & 1 == 1)
        wrapped(state, fn3, agu3Eval(fn3, state.readA(bits(w3, 19, 15)), y, 0), bits(w2, 27, 24))
    else
        step;
    // 1968 (kits 672, 687): the ALU slot, a flag, and e<h[29:26]> <- #h[20:5] (1901 read this e as w1[30:27]).
    const slot: Slot = .{
        .code = bits(w1, 25, 20),
        .m = bits(w2, 10, 8),
        .n = bits(w1, 10, 7),
        .s = .{ sReg(state, bits(w1, 2, 0) << 1 | h >> 31), sReg(state, bits(w3, 6, 3)) },
        .p = .{ true, pReads(state, bits(w1, 18, 15)) },
    };
    const alu_dest = bits(w1, 6, 3);
    const p_dest = bits(w1, 14, 11);
    const e_dest = bits(h, 29, 26);
    // 2042, 2175: e<w2[3:0]> takes the count of e<w2[7:4]>, else the address unit's value.
    const count_dest = bits(w2, 3, 0);
    const count = if (counts) (from -% 1) & 0xFFFF else step;
    const alu = try slot.once(state, alu_dest != 0) orelse return;
    const flag: ?bool = if (p_dest == 0) null else try slot.anyFlag(state, alu) orelse return;
    const st_val: u32 = state.s[(h >> 22) & 0xF] & M24;
    try class1Mac(state, bundle); // may refuse, so before the store
    if ((w1 >> 19) & 1 == 1) {
        if ((w2 >> 11) & 1 == 1) {
            state.putY(gpa, xe_val, try yData(state, (h >> 22) & 0xF, st_val)) catch return RunError.OutOfMemory;
        } else _ = state.loadY(xe_val);
    }
    state.setR(dest_r, r_val);
    if (alu_dest != 0) state.setS(alu_dest, alu.?);
    state.setE(e_dest, bits(h, 20, 5));
    state.setE(count_dest, count);
    if (flag) |on| state.p[p_dest] = @intFromBool(on);
}

/// An AGU sum, wrapped by R<by> where the function is one that wraps.
fn wrapped(state: *const State, fn_op: u32, sum: u32, by: u32) u32 {
    return if (by != 0 and aguWraps(fn_op)) wrapOnce(state, sum, by) else sum;
}

/// Class 001's multiply-add (2176, kits 753 to 755): s<w2[15:12]> takes the top of 48 bits, by the mode w2[30:28] and the
/// form w3[2:0], of a = s<w2[19:16]>, b = s<w2[23:20]> and X = s<h[25:22]>.
fn class1Mac(state: *State, bundle: []const u32) RunError!void {
    const w2 = bundle[2];
    const dest = bits(w2, 15, 12);
    if (dest == 0) return;
    const form = bits(bundle[3], 2, 0);
    const mode = bits(w2, 30, 28);
    const t: Terms = .{
        .a = sReg(state, bits(w2, 19, 16)) & M24,
        .b = sReg(state, bits(w2, 23, 20)) & M24,
        .x = sReg(state, bits(bundle[0], 25, 22)) & M24,
    };
    const sum = switch (form) {
        0, 1 => t.first(mode),
        2, 3 => t.second(mode, form == 3),
        else => t.whole(mode, form),
    };
    // The second table's modes that take the X below the pair do not round.
    const rounds = form == 1 or (form == 3 and mode != 0 and mode != 4 and mode != 5);
    const exact = sum + @as(i64, if (rounds) 1 << 23 else 0);
    // An unsigned product fills all 48 bits.
    const held = if (form >= 4) exact else std.math.clamp(exact, -(@as(i64, 1) << 47), (@as(i64, 1) << 47) - 1);
    state.setS(dest, @as(u32, @truncate(@as(u64, @bitCast(held >> 24)))) & M24);
}

/// The sums of class 001's multiply-add: P twice the signed product, Q the pair b : a, X at the top or, unsigned, at the bottom.
const Terms = struct {
    a: u32,
    b: u32,
    x: u32,

    fn high(t: Terms) i64 {
        return @as(i64, sx24(t.x)) << 24;
    }

    fn pair(t: Terms) i64 {
        return @as(i64, sx24(t.b)) << 24 | t.a;
    }

    fn signed(t: Terms) i64 {
        return @as(i64, sx24(t.a)) * sx24(t.b);
    }

    fn first(t: Terms, mode: u32) i64 {
        const p = 2 * t.signed();
        return switch (mode) {
            0 => 0,
            1 => t.high() + t.pair(),
            2 => t.pair() - t.high(),
            3 => t.x,
            4 => p,
            5 => p + t.high(),
            6 => p - t.high(),
            else => t.high() - p,
        };
    }

    /// w3[1].
    fn second(t: Terms, mode: u32, rounds: bool) i64 {
        const p = 2 * t.signed();
        return switch (mode) {
            0 => if (rounds) p - t.x else p,
            1, 2 => t.pair(),
            3 => t.pair() + t.high(),
            4 => t.pair() + t.x,
            5 => t.pair() - t.x,
            else => p + t.high(),
        };
    }

    /// w3[2], the product not doubled: form 4 unsigned with X unsigned (kits 761, 762), 5 signed; 6 and 7 have one operand signed under modes
    /// 4 and 5, b and a, and under 6 and 7 none and both.
    fn whole(t: Terms, mode: u32, form: u32) i64 {
        const unsigned = @as(i64, t.a) * t.b;
        const p = t.signed();
        const x: i64 = sx24(t.x);
        if (form == 4) return switch (mode) {
            0 => (1 << 24) + @as(i64, t.a) - t.x, // 1 where X <= a, else 0
            1 => t.pair() + t.x,
            2 => t.pair() - t.x,
            3 => t.x,
            4 => unsigned,
            5 => unsigned + t.x,
            6 => unsigned - t.x,
            else => t.x - unsigned,
        };
        if (form == 5) return switch (mode) {
            0, 3 => 0,
            1 => t.pair() + x,
            2 => t.pair() - x,
            4 => p,
            5 => p + x,
            6 => p - x,
            else => x - p,
        };
        const mixed: i64 = if (form == 6) @as(i64, t.a) * sx24(t.b) else @as(i64, sx24(t.a)) * t.b;
        return switch (mode) {
            0 => if (form == 6) 2 * (p + t.x) else p + t.x,
            1, 2 => t.pair(),
            3 => t.pair() + if (form == 6) t.x else x,
            4 => mixed,
            5 => mixed + t.x,
            else => if (form == 6) unsigned + t.x else p + x,
        };
    }
};

/// Class 010's product: signed operands, form 1 rounds >> 23, 0 truncates (as class 010, 684), 5 is >> 24.
/// 747: 4 is unsigned 24 x unsigned 24 >> 24, truncated (class 100's).
fn class2Product(state: *State, dest: u32, a: u32, b: u32, form: u32) void {
    const unsigned = form & 4 != 0 and form & 1 == 0;
    const av: i64 = if (unsigned) a & M24 else sx24(a);
    const bv: i64 = if (unsigned) b & M24 else sx24(b);
    const prod = av * bv;
    const r: i64 = if (form & 4 != 0) prod >> 24 else if (form & 1 == 1) roundShr(prod, 23) else prod >> 23;
    state.setS(dest, @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24);
}

/// Class 110's ALU slot (1968): code h[30:25], m w1[17:15], # w3[28:25], a s<w1[7:4]>, b s<w3[6:3]>, steered by
/// p<w3[17:14]> and p<w2[31:28]>, into s<w1[11:8]>, its flag into p<w2[16:13]>.
pub fn class6Slot(state: *const State, bundle: []const u32) Slot {
    const w1 = bundle[1];
    const w3 = bundle[3];
    return .{
        .code = bits(bundle[0], 30, 25),
        .m = bits(w1, 17, 15),
        .n = bits(w3, 28, 25),
        .s = .{ sReg(state, bits(w1, 7, 4)), sReg(state, bits(w3, 6, 3)) },
        .p = .{ pReads(state, bits(w3, 17, 14)), pReads(state, bits(bundle[2], 31, 28)) },
    };
}

pub fn execX18Mpy(state: *State, bundle: []const u32) RunError!void {
    const w2 = bundle[2];
    const a_s: u32 = (w2 >> 1) & 0xF;
    const b_s: u32 = (w2 >> 5) & 0xF;
    const lo_dest: u32 = (w2 >> 24) & 0xF;
    const hi_dest: u32 = (w2 >> 9) & 0xF;
    const w3 = bundle[3];
    const integer = (w3 >> 24) & 1 == 1;
    // Integer mode (w3[24] = 1): low half is P & 0xFFFF per fact 167;
    // the measured 0x4001 * 0x6003 = 0x18012003 shows low = 0x2003.  High
    // half is P >> 24.
    // w3[24] = 0 doubles the product first (fact 469: 0x123 * 0x123 gave lo 0x9592,
    // hi 0); only a hi of 0 is measured there.
    const prod: u64 = @as(u64, state.s[a_s] & M24) * (state.s[b_s] & M24);
    const pp: u64 = if (integer) prod else prod << 1;
    // The hi output follows the mode w3[20:18] (687, 689) over acc[47:24]: 0 zero, 1 a + X,
    // 2 a - X, 3 ~X (never rounded), 4 P, 5 P + X, 6 P - X, 7 X - P; 16 bits wide.  X is
    // picked by w3[21] and w3[13:10] below (711-714).
    const mode: u32 = (w3 >> 18) & 7;
    const w21 = (w3 >> 21) & 1 == 1;
    const w23 = (w3 >> 23) & 1 == 1;
    // The X terms (711-718).  Index X: s<{w2[0], w1[31:29]}> (599's store index, 715); field
    // X: s<w3[13:10]>.  Either one at 0 is s0, the incoming xd latch << 8 (709, 716, 717).
    // hi takes the index X under w3[21] = 1 and the field X under w3[21] = 0 (711), except
    // mode 3, which takes the index X either way (718; 712's field-blind 0x0001).  lo takes
    // the field X.  hi terms sit at acc[47:24] (a, X) beside P = 2ab; lo terms are 24-bit (b,
    // X) beside P mod 2^24.
    const x_reg: u32 = (w3 >> 10) & 0xF;
    const xs_idx: u32 = ((w2 & 1) << 3) | (bundle[1] >> 29);
    const p_only = mode == 4 and !w23;
    const idle = mode == 0 and !integer and !w21 and !w23;
    const uses_x = (hi_dest != 0 or lo_dest != 0) and !p_only and !idle;
    if (uses_x and (xs_idx == 0 or x_reg == 0) and state.xd > 0xFFFF) return RunError.UnknownForm;
    const m: Mac = .{
        .integer = integer,
        .w21 = w21,
        .w22 = (w3 >> 22) & 1 == 1,
        .w23 = w23,
        .mode = mode,
        .a = state.s[a_s],
        .b = state.s[b_s],
        // 24 bits, unmasked (fact 663, doubled mode: 2P = 0x2AC00 reads 0x02AC00); 167 and 469
        // read [15:0] only. Integer mode taken as P mod 2^24 like x02's (655).
        .p_lo = @truncate(pp & M24),
        .xi = if (xs_idx == 0) (state.xd << 8) & M24 else state.s[xs_idx],
        .xf = if (x_reg == 0) (state.xd << 8) & M24 else state.s[x_reg],
        .field = x_reg != 0,
    };
    if (m.picked(pReads(state, bits(w3, 17, 14)))) |pair| {
        state.setS(lo_dest, pair[1]);
        state.setS(hi_dest, pair[0]);
        return;
    }
    // 2020 (kit 696): with the multiply's fields clear and the X read on, s<w2[27:24]> takes the X word.
    // 2145 (kit 744): with w3[2] the product runs beside it.
    const loads = ((w3 >> 18) & 0x7F == 0 or (w3 >> 2) & 1 == 1) and (w2 >> 22) & 3 == 1;
    const lo: u32 = if (loads) (state.readX(state.readA((w2 >> 17) & 0x1F)) orelse 0) & M24 else if (lo_dest == 0 or p_only) m.p_lo else try m.lo();
    const hi: u32 = if (hi_dest == 0) 0 else if (p_only) try m.product() else (if (integer) try m.hiInteger(try m.product()) else m.hiFraction()) & M24;
    state.setS(lo_dest, lo);
    state.setS(hi_dest, hi);
}

fn execX18Rimm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const e_hi: u32 = w2 & 1;
    const e_lo: u32 = (w1 >> 29) & 0x7;
    const dest_e: u32 = ((e_hi << 3) | e_lo) & 0xF;
    const op: u32 = (w2 >> 25) & 0x7;
    const imm: u32 = (w2 >> 8) & 0xFFFF;
    const r_src: u32 = (w3 >> 11) & 0xF;
    const r_val: u32 = if (r_src == 0) 0 else state.r[r_src];
    const v: u32 = switch (op) {
        0 => imm,
        1 => 0,
        2 => (r_val +% imm) & 0xFFFF,
        3 => (r_val -% imm) & 0xFFFF,
        else => r_val & 0xFFFF,
    };
    // 2059 (kit 696, one word): w2[28] turns the write on; every word measured before has it.
    if (dest_e != 0 and (w2 >> 28) & 1 == 1) state.setE(dest_e, v);
}

pub fn execX18Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w2 = bundle[2];
    const dest_s: u32 = (head >> 21) & 0xF;
    const src_a: u32 = (w2 >> 17) & 0x1F;
    const a_val: u32 = if (src_a == 0) 0 else state.readA(src_a);
    // The X read returns all 24 bits (693, revising 692's 16-bit reading).
    // Without w2[23:22] = 01 it is the last one read (2145).
    const v: u32 = if (bits(w2, 23, 22) == 1) state.readX(a_val) orelse 0 else state.xd;
    state.setS(dest_s, v);
}

/// Class 011 (fact 168, 179, 200, 206, 683): the slot result goes to
/// s<w1[11:8]> and R<w3[10:7]> (#head[20:5] when w3[3] = 1, 688), and p<w2[17:14]> <- cond head[28:25] of it.
/// Conds 0 (true), 11 (v <= 0) and 13 (v == 0) are measured (743); other conds leave p alone.
/// w3[0] = 0 is the branch form (178, 179): the datapath runs alongside, and if p<w2[31:28]>
/// (p0 always), read before this bundle's own p write, control goes to q + sx15({w2[0],
/// w1[31:18]}) after two delay slots.  w3[1] = 1 there wedges.
pub fn execX18C3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    if (w3 & 1 == 0) {
        if ((w3 >> 1) & 1 == 1) return RunError.UnknownForm;
        const c: u32 = w2 >> 28;
        const taken = c == 0 or state.p[c] != 0;
        try x18C3Slots(gpa, state, bundle);
        if (taken) {
            const f15: u32 = ((w2 & 1) << 14) | (w1 >> 18);
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        return;
    }
    return x18C3Slots(gpa, state, bundle);
}

/// Its ALU slot (1968): code h[30:25], m w1[17:15], # w2[9:6], a s<w1[7:4]>, b s<w2[5:2]>, steered by p<w2[26:23]> and
/// p<w2[31:28]>.
fn class3Slot(state: *const State, bundle: []const u32) Slot {
    const w1 = bundle[1];
    const w2 = bundle[2];
    return .{
        .code = bits(bundle[0], 30, 25),
        .m = bits(w1, 17, 15),
        .n = bits(w2, 9, 6),
        .s = .{ sReg(state, bits(w1, 7, 4)), sReg(state, bits(w2, 5, 2)) },
        .p = .{ pReads(state, bits(w2, 26, 23)), pReads(state, bits(w2, 31, 28)) },
    };
}

/// Beside it: s<h[24:21]> by w1[14:12] (0 the complement of the ALU slot's flag, whatever
/// w3[2] gives the p: 2027, kit 696; 1 and 2 the Y word signed and not, 5 the Y word, 6
/// #h[20:5]); R<w3[10:7]> and A<{w1[3:0], h[31]}> take the ALU value, or #h[20:5] with w3[3] (688, 849).
fn x18C3Slots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const slot = class3Slot(state, bundle);
    const imm = bits(h, 20, 5);
    const w3_imm = (w3 >> 3) & 1 == 1;
    const dest_s = bits(w1, 11, 8);
    const dest_r = bits(w3, 10, 7);
    const dest_a = bits(w1, 3, 0) << 1 | h >> 31;
    const used = dest_s != 0 or (!w3_imm and (dest_r | dest_a) != 0);
    const alu = try slot.once(state, used) orelse return;
    const v = alu orelse 0;
    const dest_p = bits(w2, 17, 14);
    const dest_l = bits(h, 24, 21);
    const mux = bits(w1, 14, 12);
    const flag: ?bool = if (dest_p == 0 and (dest_l == 0 or mux != 0)) null else try class3Flag(state, slot, w3, alu) orelse return;
    const loaded: u32 = if (dest_l == 0) 0 else switch (mux) {
        0 => if (try slot.anyFlag(state, alu)) |on| @intFromBool(!on) else 0,
        1, 2, 5 => try yLoad(state, state.e[bits(w3, 28, 25)], mux),
        6 => imm,
        else => return RunError.UnknownForm,
    };
    // 885: with w3[5:4] = 11 and w2[22] = 0, X:[A<w2[21:18]>] <- s<w2[13:10]>, both read before this bundle's writes.
    if (bits(w3, 5, 4) == 3 and (w2 >> 22) & 1 == 0)
        state.putX(gpa, state.readA(bits(w2, 21, 18)), state.s[bits(w2, 13, 10)] & M24) catch return RunError.OutOfMemory;
    state.setS(dest_s, v);
    state.setS(dest_l, loaded);
    state.setR(dest_r, if (w3_imm) imm else v & 0xFFFF);
    state.sendE0(if (w3_imm) imm else v);
    if (dest_a != 0) state.setA(dest_a, if (w3_imm) imm else v & 0xFFFF);
    if (flag) |on| if (dest_p != 0) {
        state.p[dest_p] = @intFromBool(on);
    };
}

/// The Y word at a: signed under mux 1, bare under 2.  Which of the two mux 5 is, is not measured.
fn yLoad(state: *State, a: u32, mux: u32) RunError!u32 {
    const y = state.loadY(a);
    if (mux == 5 and y & 0x8000 != 0) return RunError.UnknownForm;
    return if (mux == 1) sx16To24(y) else y;
}

/// The slot's flag, or with w3[2] the AGU's compare, aguFlag[w3[24:20]](A<w3[19:15]>, R<w3[14:11]>) (1915, 1998).
fn class3Flag(state: *State, slot: Slot, w3: u32, known: ?u32) RunError!?bool {
    if ((w3 >> 2) & 1 == 1) {
        const fn_op = bits(w3, 24, 20);
        return aguFlag(state, fn_op, bits(w3, 19, 15), state.r[bits(w3, 14, 11)]);
    }
    return slot.anyFlag(state, known);
}

/// Class 111 (fact 174, 202, 203, 206).  40-bit MAC: P =
/// s<w2[27:24]> * s<w2[31:28]> << 1 (16-bit signed), X = s<w1[31:28]> in
/// bits 39:24 plus sx16 s<w2[3:0]> as bits 23:0; mode w3[6:4] combines them,
/// hi acc[39:24] -> s<w3[3:0]>, lo acc[15:0] -> s<w2[15:12]>.  ALU slot:
/// s<w1[11:8]> <- code h[30:25], m w1[17:15], # w3[14:11] of a = s<w1[7:4]>, b = s<w2[19:16]> (1968).  Y store
/// (w2[22:21] = 11) of s<w2[3:0]> at Y:[e<w3[28:25]>].  Inputs latch first.
pub fn execX18C7(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const hi_dest: u32 = w3 & 0xF;
    const lo_dest: u32 = (w2 >> 12) & 0xF;
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    const a_val: u32 = if ((w2 >> 23) & 1 == 1) (h >> 5) & 0xFFFF else x18RSlot(state, w3);
    const x_lo_raw: u32 = state.s[w2 & 0xF] & 0xFFFF;
    const st_val: u32 = x_lo_raw;
    const xs_dest: u32 = (h >> 21) & 0xF;
    var yd_new: ?u32 = null;
    const xs_val: u32 = if (xs_dest == 0) 0 else try x18C7X(state, h, w1, w2, w3, &yd_new);
    const mac_on = hi_dest != 0 or lo_dest != 0;
    const mode: u32 = (w3 >> 4) & 7;
    const acc: i64 = if (mac_on) try x18C7Acc(state, w1, w2, mode) else 0;
    // w3[8] rounds the high write half toward +inf on the final sum, every mode (601 and
    // after); the low write is the unrounded acc (665).
    // 1217: on the 48-bit acc the rounding saturates rather than wraps (7FFFFF FFFFFF stays).
    const acc_hi: i64 = if ((w3 >> 8) & 1 == 0) acc else @min(acc + (1 << 23), (@as(i64, 1) << 47) - 1);
    const slot: Slot = .{
        .code = bits(h, 30, 25),
        .m = bits(w1, 17, 15),
        .n = bits(w3, 14, 11),
        .s = .{ sReg(state, bits(w1, 7, 4)), sReg(state, bits(w2, 19, 16)) },
        .p = .{ true, true },
    };
    // Which predicate steers it is not known.
    if (alu_dest != 0 and slot.readsP()) return RunError.UnknownForm;
    const alu_v = try slot.once(state, alu_dest != 0) orelse return orelse 0;
    const acc_u: u64 = @bitCast(acc);
    const hi_u: u64 = @bitCast(acc_hi);
    // The e slot (703): e<w1[23:20]> <- AGU10[w1[27:24]](e<w3[28:25]>); fns 2 (+1) and 4 (-1, 2046, kit 696) measured.
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const from = state.e[bits(w3, 28, 25)];
    const stepped = switch (bits(w1, 27, 24)) {
        2 => from +% 1,
        4 => from -% 1,
        else => if (dest_e != 0) return RunError.UnknownForm else 0,
    } & 0xFFFF;
    // 1968: the other e slot is class 100's, e<w2[11:8]> <- e<w2[7:4]> - 1 with w2[20].  Clear, it is not measured here.
    const dest_e2 = bits(w2, 11, 8);
    if (dest_e2 != 0 and (w2 >> 20) & 1 == 0) return RunError.UnknownForm;
    const other = state.countDown(bits(w2, 7, 4));
    if ((w2 >> 21) & 3 == 3) {
        state.putY(gpa, state.e[(w3 >> 25) & 0xF], st_val) catch return RunError.OutOfMemory;
    }
    state.setS(xs_dest, xs_val);
    if (yd_new) |v| state.yd = v;
    state.setE(dest_e, stepped);
    state.setE(dest_e2, other);
    state.setS(hi_dest, @truncate((hi_u >> 24) & M24));
    state.setS(lo_dest, @truncate(acc_u & M24));
    state.setS(alu_dest, alu_v);
    // 344: A<2*w1[3:0] + head[31]> <- #head[20:5] when w2[23] = 1, else the AGU3 sum.
    if (dest_a != 0) state.setA(dest_a, a_val);
}

/// X slot s<head[24:21]>: muxes 1, 2 and 6 the immediate head[20:5] (175); 3, 4 and 5 lanes
/// of Y:[e<w3[28:25]>] (486: Y[7:0] << 8, (Y << 7)[15:0], Y) when w2[22:21] = 01.  Other
/// w2[22:21]: mux 3 takes yd[7:0] << 8 (597), muxes 4 / 5 are OPEN.
/// The muxes 3-5 fresh read sets yd to the raw word (after 597); only yd[7:0] is measured,
/// the rest follows x00.
fn x18C7X(state: *State, h: u32, w1: u32, w2: u32, w3: u32, yd_new: *?u32) RunError!u32 {
    const fresh = (w2 >> 21) & 3 == 1;
    const lane = (w1 >> 12) & 7;
    if (fresh and lane >= 3 and lane <= 5) yd_new.* = (state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0) & M24;
    const y: u32 = if (fresh) (state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0) & M24 else state.yd & M24;
    return switch (lane) {
        1, 2, 6 => (h >> 5) & 0xFFFF,
        3 => (y << 8) & M24,
        4 => if (fresh) shl7(y) else return RunError.UnknownForm,
        5 => if (fresh) y else return RunError.UnknownForm,
        else => return RunError.UnknownForm,
    };
}

/// The accumulator the class-111 MAC writes, by mode w3[6:4].
fn x18C7Acc(state: *const State, w1: u32, w2: u32, mode: u32) RunError!i64 {
    // 1213: s0 as the accumulator's hi or lo input is not 0 on silicon: a macf from s0, s0
    // added W * (2^24 + 1) with W = (b << 8) mod 2^24 (163 of 169 rows; the source of the bus
    // value is open). Refused for every mode that reads the accumulator input. With a register
    // holding 0 for hi, a low from anywhere (ldi + alu included) matches the model (1214; 1208
    // and 1211's offsets were this).
    if (mode != 4 and ((w1 >> 28) & 0xF == 0 or w2 & 0xF == 0)) return RunError.UnknownForm;
    // 701, 1217, 1968: 24-bit operands and the 48-bit pair, under every mode.
    const x = [2]u32{ state.s[bits(w1, 31, 28)], state.s[bits(w2, 3, 0)] };
    return switch (mode) {
        // 1968: X alone, as 203 has it.
        3 => mac48(5, x[0], x[1], 0, 0),
        4, 5, 6, 7 => mac48(mode, x[0], x[1], state.s[bits(w2, 27, 24)], state.s[bits(w2, 31, 28)]),
        else => RunError.UnknownForm,
    };
}

/// The class 010/101 R slot (fact 194, 195):
/// R<w3[10:7]> <- AGU3[w3[24:20]](x = A<w3[19:15]>, y = R<w3[14:11]>).
fn x18RSlot(state: *const State, w3: u32) u32 {
    return agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), state.r[(w3 >> 11) & 0xF], 0);
}

/// Class 010 (fact 176, 194, 267): X slot s<head[24:21]> by mux
/// w1[14:12] (001 = e<w3[28:25]>, 110 = #head[20:5]); e AGU
/// e<w1[23:20]> <- AGU10[w1[27:24]](e<w3[28:25]>) when w1[29] = 1; R slot;
/// and the multiply when w2[30:28] = 4.  Inputs latch before writes.
pub fn execX18C2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const x_e_val: u32 = state.e[(w3 >> 25) & 0xF];
    const dest_s: u32 = (h >> 21) & 0xF;
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    // Mux 011 (685, 686): w1[28] = 1 reads Y:[e<w3[28:25]>] and sets yd to it; w1[28] = 0 takes
    // yd.  Either way the slot gets [7:0] << 8, class 111's mux-3 rule (597).
    // 2145: not with w2[11].
    const fresh3 = (w1 >> 12) & 7 == 3 and (w1 >> 28) & 1 == 1 and (w2 >> 11) & 1 == 0;
    const y3: u32 = if (fresh3) (state.getY(x_e_val) orelse 0) & M24 else state.yd & M24;
    const y_r_val: u32 = state.r[(w3 >> 11) & 0xF];
    const by_sum = (w2 >> 10) & 1 == 1;
    const mux: u32 = (w1 >> 12) & 7;
    const uses_v = (dest_s != 0 and (mux == 1 or mux == 2)) or (dest_r != 0 and !by_sum);
    const v: u32 = if (uses_v) try agu10Eval((w1 >> 24) & 0xF, x_e_val, y_r_val) else 0;
    const xs_val: u32 = if (dest_s == 0) 0 else switch (mux) {
        // 2145: the ALU slot's flag negated; code 0x0F's was set in the four words measured, its # not being known.
        0 => if (bits(h, 30, 25) == 0x0F) 0 else return RunError.UnknownForm,
        1 => sx16To24(v),
        2 => v & 0xFFFF,
        3 => (y3 << 8) & M24,
        6 => (h >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    // 1540 (kit 389, 1052): w1[30] = 1 moves the e AGU: e<w1[23:20]> <- #head[20:5], R<w3[10:7]> <-
    // AGU10[w1[27:24]](e<w3[28:25]>, R<w3[14:11]>), and A<w2[9:5]> <- A<w2[4:0]> + the AGU3 sum (00028a38
    // 66740000 ..: e7 <- 0x1451, R7 <- e7 + R2, A5 <- A6 + A5 + R2 under two seed sets; 80829df8 50243007
    // 0600018d 4cc78000: e2 <- 0x14EF, A12 <- A13 + A15 + 1).
    // 1887 (kits 586, 658): without w1[30] the AGU takes the same R<w3[14:11]>.  R<w3[10:7]> takes its result with
    // w1[18:16] = 4, the A slot's sum with 0 or 5.
    const imm_e = (w1 >> 30) & 1 == 1;
    const e_val: u32 = if (dest_e == 0) 0 else if (imm_e) (h >> 5) & 0xFFFF else blk: {
        if ((w1 >> 29) & 1 == 0) return RunError.UnknownForm;
        break :blk try agu10Eval((w1 >> 24) & 0xF, x_e_val, y_r_val);
    };
    // 1968: the sum wraps by R<w2[27:24]> (598 saw it as an offset).
    const fn3: u32 = (w3 >> 20) & 0x1F;
    const sum3: u32 = wrapped(state, fn3, x18RSlot(state, w3), (w2 >> 24) & 0xF);
    const r_val: u32 = if (by_sum) sum3 else v;
    const dest_a2: u32 = (w2 >> 5) & 0x1F;
    // 1758, 1968: fns 12 to 15, 17 and 21 (2003) add it bit-reversed over R<w2[27:24]> bits, as 0x02's.
    const step: u32 = agu_zig.reversedStep(state, fn3, sum3, bits(w2, 27, 24));
    const a2_val: u32 = (state.readA(w2 & 0x1F) +% step) & 0xFFFF;
    // 1968 (kits 687, 688): the ALU slot, whose # is not known: codes that read it are refused.
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const alu: u32 = if (alu_dest == 0) 0 else blk: {
        const code: u32 = (h >> 25) & 0x3F;
        if (code == 0) break :blk 0;
        if (code != 0x0E and code != 0x0F) return RunError.UnknownForm;
        break :blk try slotAluOn(code, bits(w1, 17, 15), 0, true, .{ sReg(state, bits(w1, 7, 4)), sReg(state, bits(w3, 6, 3)) });
    };
    if (bits(w2, 30, 28) == 4) class2Product(state, bits(w2, 15, 12), sReg(state, bits(w2, 19, 16)), sReg(state, bits(w2, 23, 20)), bits(w3, 2, 0));
    state.setS(alu_dest, alu);
    state.setS(dest_s, xs_val);
    if (fresh3 and dest_s != 0) state.yd = y3;
    state.setE(dest_e, e_val);
    if ((w1 >> 29) & 1 == 1) state.sendIdleCount();
    state.setR(dest_r, r_val);
    // 353: A<2*w1[3:0] + head[31]> <- #head[20:5] when w1[31] = 1, else the R slot sum.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    if (dest_a != 0) state.setA(dest_a, if (w1 >> 31 == 1) (h >> 5) & 0xFFFF else sum3);
    if (dest_a2 != 0) state.setA(dest_a2, a2_val);
}

/// Class 101 (fact 195): the rimm e slot, class 010's R slot (its sum also lands
/// in A<2*w1[3:0] + head[31]>, fact 955), and an X slot s<head[24:21]> whose mux
/// 001 is the R slot's value.
///
/// Also the ALU word slot (fact 237): s<w1[11:8]> <- ALU05 code
/// head[30:25], m w1[17:15], # w2[7:4] over a = s<w1[7:4]>, b = s<w3[6:3]>;
/// and the branch (201): w2[30:29] = 00 jumps sext(w1[28:18]) words when
/// p<{w3[2:0], w2[31]}> is set.  Other w2[30:29] values are measured only
/// as not branching.
pub fn execX18C5(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const r_val: u32 = x18RSlot(state, w3);
    const dest_s: u32 = (h >> 21) & 0xF;
    // 1897, 1968: w1[14:12] = 6 is #h[20:5], 2 the bare value.
    const s_val: u32 = switch ((w1 >> 12) & 7) {
        1 => sx16To24(r_val),
        2 => r_val & 0xFFFF,
        6 => (h >> 5) & 0xFFFF,
        else => if (dest_s != 0) return RunError.UnknownForm else 0,
    };
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const slot: Slot = .{
        .code = bits(h, 30, 25),
        .m = bits(w1, 17, 15),
        .n = bits(w2, 7, 4),
        .s = .{ sReg(state, bits(w1, 7, 4)), sReg(state, bits(w3, 6, 3)) },
        .p = .{ true, pReads(state, bits(w3, 2, 0) << 1 | w2 >> 31) },
    };
    const alu_val = try slot.once(state, alu_dest != 0) orelse return;
    // 955: A<{w1[3:0], h[31]}> also gets the R slot's sum, or 1562, 1968 the Y word at e<w3[28:25]> with w2[24].
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    const a_val: u32 = if ((w2 >> 24) & 1 == 1) (state.getY(state.e[bits(w3, 28, 25)]) orelse 0) & M24 else r_val;
    try execX18Rimm(gpa, state, bundle);
    const dest_r: u32 = (w3 >> 7) & 0xF;
    state.setR(dest_r, r_val);
    if (dest_a != 0) state.setA(dest_a, a_val);
    state.setS(dest_s, s_val);
    if (alu_dest != 0) state.setS(alu_dest, alu_val orelse return RunError.UnknownForm);
    if ((w2 >> 29) & 3 == 0 and state.p[(((w3 & 7) << 1) | (w2 >> 31)) & 0xF] == 1) {
        const off11: u32 = (w1 >> 18) & 0x7FF;
        state.pending_jmp_offset = if (off11 & 0x400 != 0)
            @as(i32, @bitCast(off11 | 0xFFFFF800))
        else
            @as(i32, @intCast(off11));
    }
}

/// The e AGU of classes 000 and 100 without the count bit, on two e registers (1853, 2076, kit 706).
fn twoE(f: u32, x: u32, y: u32) u32 {
    return switch (f) {
        0, 6, 7 => x,
        2 => y,
        3 => 0 -% x,
        5 => y +% 1,
        14 => 1,
        15 => y -% 1,
        else => 0,
    };
}

/// Class 000 (fact 169, 177, 180, 205, 266), inputs latched before writes:
/// one e AGU, fn w1[29:26], x = e<w3[28:25]>, y = e<{w2[1:0], w1[31:30]}>, w2[15]
/// picking the table; e<w1[25:22]> <- it; s<head[24:21]> and s<w1[21:18]> <- X mux
/// w1[17:15] (0 / - / the AGU / - / - / X:[A<w2[12:8]>] when w2[14:13] = 01, else
/// xd / #head[20:5] / 0); Y store (w2[7], w2[16]) of s<{w3[2:0], w2[31]}> at Y:[x]; second e
/// slot e<w2[5:2]> <- y - 1, and p<w1[7:4]> <- (that > 0, signed); w2[17] = 0
/// is a branch (x18Branch).  A<2*w1[3:0] + head[31]> <- #head[20:5] (w2[30] = 1) or
/// AGU3 over A and R (fact 351, 352, 956).
pub fn execX18C0(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const x: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.counterE(((w2 & 3) << 2) | ((w1 >> 30) & 3));
    const f: u32 = (w1 >> 26) & 0xF;
    // 1539 (census t1): fn 6 on this table is x + R<w3[14:11]>: 00400018 19c28000 0002a500 0e003800 wrote e7
    // <- e7 + R7 under both seed sets (x alone where R reads 0).
    const ry: u32 = state.r[(w3 >> 11) & 0xF];
    const eop: u32 = (if ((w2 >> 15) & 1 == 1) switch (f) {
        6 => x +% ry,
        // 1886 (kit 657): 81000018 dec28032 .. e11 <- e6 - R2.
        7 => x -% ry,
        0, 13 => x,
        2 => x +% 1,
        3 => 1,
        4 => x -% 1,
        5 => 0xFFFF,
        else => 0,
    } else twoE(f, x, y)) & 0xFFFF;
    // 1853 (kits 638 to 640): the count; with w2[15] = 0 the AGU's value (2076, kit 706).
    const count: u32 = if ((w2 >> 15) & 1 == 1) (y -% 1) & 0xFFFF else eop;
    // 2073 (188 measured rows): w2[6] gives p the count's flag, else it is the ALU slot's.
    const dest_s: u32 = (h >> 21) & 0xF;
    const counts = (w2 >> 6) & 1 == 1;
    const mux = bits(w1, 17, 15);
    const slot = class0Slot(state, bundle);
    const alu: ?u32 = if (dest_s != 0 and mux == 7) try class0Alu(state, slot) orelse return else null;
    const uses_slot = !counts or (dest_s != 0 and mux == 0);
    const slot_flag = if (uses_slot) try slot.anyFlag(state, alu) orelse return else false;
    const flag = if (counts) sx16(count) > 0 else slot_flag;
    const dest_e: u32 = (w1 >> 22) & 0xF;
    const dest_s2: u32 = (w1 >> 18) & 0xF;
    // 1968: s<w1[21:18]> takes the X word whatever the mux gives s<h[24:21]>.
    const x_word: u32 = if (bits(w2, 14, 13) == 1) state.readX(state.readA(bits(w2, 12, 8))) orelse 0 else state.xd_pre;
    const src: u32 = if (dest_s == 0) 0 else switch (mux) {
        0 => @intFromBool(!slot_flag), // whatever w2[6] gives the p (2145)
        // 2041 (kit 696): the AGU's value under mux 1 too; signed as in 0x17's classes, INFERRED.
        1 => sx16To24(eop),
        2 => eop,
        7 => alu.? & M24,
        6 => (h >> 5) & 0xFFFF, // 1853 (kit 638): not sign-extended
        4 => shl7(x_word), // 2145
        5 => x_word,
        else => return RunError.UnknownForm,
    };
    const st_val: u32 = state.s[((w3 & 7) << 1) | (w2 >> 31)] & M24;
    const dest_e2: u32 = (w2 >> 2) & 0xF;
    const dest_p: u32 = (w1 >> 4) & 0xF;
    if ((w2 >> 17) & 1 == 0) try x18Branch(state, bundle);
    if ((w2 >> 7) & 1 == 1) {
        if ((w2 >> 16) & 1 == 1) {
            state.putY(gpa, x, try yData(state, (w3 & 7) << 1 | w2 >> 31, st_val)) catch return RunError.OutOfMemory;
        } else state.yd = (state.getY(x) orelse 0) & 0xFFFF; // 2170 (kit 751)
    }
    // 351, 352, 956: A<2*w1[3:0] + head[31]> <- #head[20:5] when w2[30] = 1, else
    // AGU3[w3[24:20]](A<w3[19:15]>, R<w3[14:11]>).  Index 0 unmeasured.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    const a_val: u32 = if ((w2 >> 30) & 1 == 1) (h >> 5) & 0xFFFF else x18RSlot(state, w3) & 0xFFFF;
    state.setE(dest_e, eop);
    state.setS(dest_s, src);
    state.setS(dest_s2, x_word);
    state.setE(dest_e2, count);
    if (dest_p != 0) state.p[dest_p] = @intFromBool(flag);
    if (dest_a != 0) state.setA(dest_a, a_val);
}

/// Class 000's ALU slot, of which only the flag is taken (2073, kits 701 and 702; replaces 1991): code h[30:25],
/// m w1[14:12] (2009), # w1[11:8], a s<w2[23:20]> (kits 704, 705), b s<w3[6:3]>, steered by p<w3[10:7]>.
/// The ALU slot's value under mux 7 (2169, kits 751 to 753): codes 0, 2, 3 and 5 shift the sum by 24 - #: 0 right and signed,
/// 2 right with its carry, 3 and 5 left.  0x3B gives a constant an m, whatever #, a and b.
fn class0Alu(state: *State, slot: Slot) RunError!?u32 {
    if (slot.code == 0x3B) return switch (slot.m) {
        0 => 0x007FC0,
        1 => 0x007F80,
        5 => 0x00007F,
        else => 0,
    };
    const shifts = slot.code == 0 or slot.code == 2 or slot.code == 3 or slot.code == 5;
    if (!shifts) return slot.value(state);
    var whole = slot;
    whole.code = 0;
    whole.n = 0;
    const sum = try whole.value(state) orelse return null;
    const by: u5 = @intCast(24 - slot.n);
    return switch (slot.code) {
        0 => @as(u32, @bitCast(sx24(sum) >> by)) & M24,
        2 => carried(slot, sum) >> by,
        else => @truncate(@as(u64, sum) << by & M24),
    };
}

/// The adder's 25 bits; the m that add nothing keep 24.
fn carried(slot: Slot, sum: u32) u32 {
    const a = slot.s[0] & M24;
    const b = slot.s[1] & M24;
    const whole: u32 = switch (slot.m) {
        0 => a +% b,
        1 => b -% a,
        4 => b -% 1,
        else => sum,
    };
    return whole & 0x1FF_FFFF;
}

fn class0Slot(state: *const State, bundle: []const u32) Slot {
    return .{
        .code = bits(bundle[0], 30, 25),
        .m = bits(bundle[1], 14, 12),
        .n = bits(bundle[1], 11, 8),
        .s = .{ sReg(state, bits(bundle[2], 23, 20)), sReg(state, bits(bundle[3], 6, 3)) },
        .p = .{ true, pReads(state, bits(bundle[3], 10, 7)) },
    };
}

/// 1854 (kits 638 - 642): class 000 with w2[17] = 0.  w2[18] = 0 is a branch, q + sx11(w2[29:19]) on the old p<w3[10:7]>
/// after two slots.  w2[18] = 1 opens a loop on p<w1[7:4]>: the branches that follow run no slots, until one falls through.
fn x18Branch(state: *State, bundle: []const u32) RunError!void {
    const w2 = bundle[2];
    if ((w2 >> 18) & 1 == 1) {
        state.loop_mode = true;
        state.loop_p[1] = state.p;
        return;
    }
    const p: u32 = (bundle[3] >> 7) & 0xF;
    const off = @as(i32, @bitCast((w2 >> 19) << 21)) >> 21;
    // 1862: a branch without slots is decided a bundle early: it does not see what the bundle before it wrote (INFERRED
    // from a loop that a count of n in that bundle runs n + 1 times).
    const flag = if (state.loop_mode) state.loop_p[0][p] else state.p[p];
    if (p != 0 and flag == 0) {
        state.loop_mode = false;
        return;
    }
    // On p0 a word that jumps to itself never ends (485, 487).
    if (p == 0 and off == 0) return RunError.UnknownForm;
    state.pending_jmp_offset = off;
    state.jump_no_slot = state.loop_mode;
}

/// Class 100 (fact 172, 196-198, 204), slots latched then written:
/// e slot e<w2[11:8]> <- e<w2[7:4]> - 1 with w2[20] = 1, else twoE (2076); Y store
/// (w2[22:21] = 11) of s<w2[3:0]> at Y:[e<w3[28:25]>]; R slot
/// R<{w3[2:0], w2[31]}> <- AGU10[w1[10:7]](e<w3[28:25]>, R<w2[26:23]>) with
/// w2[20] = 1, else twoE; multiply s<w3[16:13]> and s<w2[15:12]> <- the
/// halves of s<w3[20:17]> * s<w3[24:21]>, mode w1[13:11] = 4 (0x02's); ALU slot
/// s<w1[27:24]> <- code h[30:25], m w3[9:7], # w1[23:20] of a = s<w3[6:3]>, b = s<w2[19:16]> (1968), steered by
/// p<w1[6:3]> (2075, kits 701 to 704; under code 0x20, the others INFERRED); X slot s<head[24:21]> <- Y:[e<w3[28:25]>] << 8 when
/// w2[22:21] = 01 and w3[12:10] = 011.
pub fn execX18C4(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    // 2130: w1[19:18] = 00 on a set p repeats the bundle for ever, whatever w1[30:20] holds.
    if (bits(w1, 19, 18) == 0 and pReads(state, bits(w1, 6, 3))) return RunError.UnknownForm;
    const xe_val: u32 = state.e[(w3 >> 25) & 0xF];
    const ysel: u32 = (w2 >> 21) & 3;
    const st_val: u32 = state.s[w2 & 0xF] & M24;
    const dest_e: u32 = (w2 >> 8) & 0xF;
    const src_e_val: u32 = state.counterE((w2 >> 4) & 0xF);
    const counts = (w2 >> 20) & 1 == 1;
    // 2076 (kit 706): without the count both e slots and the R take one value of the two e registers.
    const two_e = twoE((w1 >> 7) & 0xF, xe_val, src_e_val) & 0xFFFF;
    const e_val: u32 = if (counts) (src_e_val -% 1) & 0xFFFF else two_e;
    const dest_r: u32 = ((w3 & 7) << 1) | (w2 >> 31);
    // 1888 (kit 658): the R slot's value also goes to e<{w1[2:0], h[31]}>, and the count to p<w2[30:27]>.
    const dest_e2: u32 = ((w1 & 7) << 1) | (h >> 31);
    const dest_p: u32 = (w2 >> 27) & 0xF;
    const r_val: u32 = if (dest_r == 0 and dest_e2 == 0) 0 else if (counts)
        try agu10Eval((w1 >> 7) & 0xF, xe_val, state.r[(w2 >> 23) & 0xF])
    else
        two_e;
    const dest_m: u32 = (w3 >> 13) & 0xF;
    const dest_lo: u32 = (w2 >> 12) & 0xF;
    // 197, 1904 (kit 593): 0x02's multiplier, both halves.
    const pair: x02_zig.Pair = if (dest_m == 0 and dest_lo == 0) .{ .hi = 0, .lo = 0 } else blk: {
        const mode = bits(w1, 13, 11);
        // 1059, 1759: modes 5 to 7 on the pair {s<w1[31:28]>, s<w2[3:0]>}, rounded with w1[15] (mode 5 measured).
        if (mode >= 5 and bits(w1, 31, 28) != 0) {
            const acc = mac48(mode, state.s[bits(w1, 31, 28)], sReg(state, bits(w2, 3, 0)), state.s[bits(w3, 20, 17)], state.s[bits(w3, 24, 21)]);
            const half: i64 = if ((w1 >> 15) & 1 == 1) 1 << 23 else 0;
            const held: u64 = @bitCast(@min(acc + half, (@as(i64, 1) << 47) - 1));
            break :blk .{ .hi = @truncate((held >> 24) & M24), .lo = @truncate(@as(u64, @bitCast(acc)) & M24) };
        }
        // 2054 (kit 696): mode 2 takes X from the pair the two operands make.
        if (mode == 2) {
            const pair = @as(u64, state.s[bits(w3, 24, 21)]) << 24 | state.s[bits(w3, 20, 17)];
            const less = pair -% (@as(u64, state.s[bits(w1, 31, 28)]) << 24 | sReg(state, bits(w2, 3, 0)));
            break :blk .{ .hi = @truncate((less >> 24) & M24), .lo = @truncate(less & M24) };
        }
        if (mode != 4) return RunError.UnknownForm;
        break :blk try x02_zig.multiply(state, w1, state.s[(w3 >> 17) & 0xF], state.s[(w3 >> 21) & 0xF]);
    };
    const dest_sh: u32 = (w1 >> 24) & 0xF;
    const slot: Slot = .{
        .code = bits(h, 30, 25),
        .m = bits(w3, 9, 7),
        .n = bits(w1, 23, 20),
        .s = .{ sReg(state, bits(w3, 6, 3)), sReg(state, bits(w2, 19, 16)) },
        .p = .{ true, pReads(state, bits(w1, 6, 3)) },
    };
    const sh_val = try slot.once(state, dest_sh != 0) orelse return orelse 0;
    const dest_x: u32 = (h >> 21) & 0xF;
    const x_val: u32 = if (dest_x == 0) 0 else blk: {
        // 2055 (kit 696): 6 is #h[20:5], without its sign as class 000's.
        if (bits(w3, 12, 10) == 6) break :blk bits(h, 20, 5);
        if (bits(w3, 12, 10) == 0 or bits(w3, 12, 10) == 7) break :blk 0; // kit 704; 2146
        if (ysel != 1 or ((w3 >> 10) & 7) != 3) return RunError.UnknownForm;
        break :blk ((state.getY(xe_val) orelse 0) << 8) & M24;
    };
    if (ysel == 3) state.putY(gpa, xe_val, try yData(state, w2 & 0xF, st_val)) catch return RunError.OutOfMemory;
    if (ysel == 1) _ = state.loadY(xe_val);
    state.setR(dest_r, r_val);
    state.setE(dest_e2, r_val);
    // On one e both name the count stays (kit 704).
    state.setE(dest_e, e_val);
    if (dest_p != 0) state.p[dest_p] = @intFromBool(sx16(e_val) > 0);
    state.setS(dest_m, pair.hi);
    state.setS(dest_lo, pair.lo);
    // On one s both name the ALU's value stays (kit 704).
    state.setS(dest_x, x_val);
    state.setS(dest_sh, sh_val);
}

test "x18 class 011 branch form: q + sx15({w2[0], w1[31:18]}) on the old p (fact 178, 179)" {
    const b = [_]u32{ 0x01229558, 0xff901002, 0x60000003, 0x7a000048 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &b);
    try testing.expectEqual(@as(?i32, -28), state.pending_jmp_offset);
    var off = State{};
    defer off.deinit(testing.allocator);
    try executeBundle(testing.allocator, &off, &b);
    try testing.expectEqual(@as(?i32, null), off.pending_jmp_offset);
}

test "x18.macf takes an external low with a zeroed hi register as modelled (1214)" {
    const m = try asm_mod.assembleOne("x18.macf s3, #5, s1, s2, s15, s5, s13");
    var st = State{};
    defer st.deinit(testing.allocator);
    st.s[5] = 0x800000;
    try executeBundle(testing.allocator, &st, m.slice());
    try testing.expectEqual(@as(u32, 0), st.s[3]);
    try testing.expectEqual(@as(u32, 0x800000), st.s[13]);
}

test "x18.macf refuses s0 as its hi or lo input (1213)" {
    for ([_][]const u8{ "x18.macf s3, #5, s1, s2, s0, s0, s13", "x18.macf s3, #5, s1, s2, s0, s6, s13", "x18.macf s3, #5, s1, s2, s4, s0, s13" }) |src| {
        const m = try asm_mod.assembleOne(src);
        var st = State{};
        defer st.deinit(testing.allocator);
        st.s[1] = 3;
        st.s[2] = 0x100;
        try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &st, m.slice()));
    }
}

/// An A register's step, two syllables.
fn markA(comptime n: u32) [2]u32 {
    return .{ (n & 1) << 31 | n << 26 | 0x12, 0xA0000000 | n >> 1 };
}

test "x18 class 000 branches on the old p, two slots behind it, none in an open loop (1854)" {
    const run_zig = @import("run.zig");
    const end = [_]u32{ 0x40000005, 0x40000005, 0x00000017, 0x31308000, 0xA0000000 };
    const marks = markA(5) ++ markA(6) ++ markA(7) ++ markA(9);
    const back = [_]u32{ 0x20000012, 0xAF1040A4, 0x01400018, 0x00028005, 0x3FF02A00, 0x00050380 };
    const Row = struct { w: []const u32, p7: u8 = 1, e8: u32 = 5, a: [5]u32 };
    for ([_]Row{
        // The passes A10 counts, then the runs of the four markers behind the word (kits 639 - 641).
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00308062, 0x00050380 } ++ marks), .a = .{ 1, 1, 2, 1, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00508062, 0x00050380 } ++ marks), .a = .{ 1, 1, 1, 0, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00508062, 0x00050380 } ++ marks), .p7 = 0, .a = .{ 1, 1, 1, 1, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00528062, 0x00050380 } ++ marks), .a = .{ 1, 1, 1, 1, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00008062, 0x00050380 } ++ marks), .e8 = 4, .a = .{ 5, 5, 5, 1, 1 } },
        .{ .w = &(back ++ marks), .e8 = 4, .a = .{ 4, 4, 4, 1, 1 } },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[7] = c.p7;
        state.e[8] = c.e8;
        for ([_]u32{ 5, 6, 7, 9, 10 }) |k| state.setA(k, 0x100);
        const prog = try std.mem.concat(testing.allocator, u32, &.{ c.w, &end });
        defer testing.allocator.free(prog);
        _ = try run_zig.runFrom(testing.allocator, &state, prog, 0, 200);
        var got: [5]u32 = undefined;
        for (&got, [_]u32{ 10, 5, 6, 7, 9 }) |*g, k| g.* = state.readA(k) - 0x100;
        try testing.expectEqual(c.a, got);
    }
    // Opened by w2[18] the same loop runs no slots, and once more: its branch reads p7 a bundle late.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 4;
    state.loop_mode = true;
    state.p[7] = 1;
    for ([_]u32{ 5, 10 }) |k| state.setA(k, 0x100);
    _ = try run_zig.runFrom(testing.allocator, &state, &(back ++ marks ++ end), 0, 200);
    try testing.expectEqual([3]u32{ 5, 1, 0 }, [3]u32{ state.readA(10) - 0x100, state.readA(5) - 0x100, @intFromBool(state.loop_mode) });
}

test "class 011's code 0x1C masks a with #n and jumps (1880, kits 625, 658)" {
    for ([_]struct { w: [4]u32, a: u5, p: u4, off: i32 }{
        .{ .w = .{ 0xB8000018, 0x008D8001, 0x500000C8, 0x60000000 }, .a = 3, .p = 5, .off = 0x23 },
        .{ .w = .{ 0xB8000018, 0x00998004, 0xB00000C8, 0x60000000 }, .a = 9, .p = 11, .off = 0x26 },
    }) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[2] = 0x223;
        state.p[c.p] = p;
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(@as(u32, 3), state.readA(c.a));
        try testing.expectEqual(if (p == 1) @as(?i32, c.off) else null, state.pending_jmp_offset);
    };
}

test "class 001 with w1[26] = 0 multiplies and arms the halt deadline (1882, kit 658)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x04000418, 0x08000000, 0x40B88000, 0x20000001 });
    try testing.expect(state.arm_now);
    try testing.expectEqual(@as(u32, 0x20), state.e[1]); // 1901
}

test "class 100 copies its R value to an e and its count to a p (1888, kit 658)" {
    for ([_]u32{ 1, 2 }) |count| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[1] = 0x1000;
        state.e[2] = count;
        state.r[4] = 0x20;
        state.p[3] = @intFromBool(count == 1);
        // e6 <- e2 - 1, p3 <- e6 > 0, R9 and e5 <- one AGU10 value.
        const w = [4]u32{ 0x80000018, 2 | 4 << 16, @as(u32, 1) << 31 | 3 << 27 | 4 << 23 | 1 << 20 | 2 << 4 | 6, 0x80000004 };
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(state.r[9], state.e[5]);
        try testing.expectEqual(@as(u8, @intFromBool(count == 2)), state.p[3]);
    }
}

test "a refused x18 class 111 stores nothing" {
    // w2[22:21] = 11 stores s<..> at Y:[e1]; the e slot's fn 3 is unmeasured.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1100;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x00000018, 0x03200000, 3 << 21, 0xE2000000 }));
    try testing.expectEqual(@as(?u32, null), state.getY(0x1100));
}

test "class 100's multiply keeps both halves of the 48-bit product (1904)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[6] = 0x1060;
    try state.putY(gpa, 0x1060, 0xCD59);
    state.s[1] = 0xCD6900;
    state.s[3] = 0x200001;
    const p: u64 = @bitCast(2 * @as(i64, @as(i32, 0xCD6900) - 0x1000000) * 0x200001);
    try executeBundle(gpa, &state, &.{ 0x00400018, 0x00042080, 0x01303000, 0x8C622C01 });
    const want = [3]u32{ @truncate((p >> 24) & 0xFFFFFF), 0xCD5900, @truncate(p & 0xFFFFFF) };
    try testing.expectEqual(want, [3]u32{ state.s[1], state.s[2], state.s[3] });
}

test "class 010's multiply is signed, as class 001's (1912)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0xFFF781;
    state.s[2] = 0x75F400;
    try executeBundle(testing.allocator, &state, &.{ 0x00000018, 0x22040003, 0x40212000, 0x44030181 });
    try testing.expectEqual(@as(u32, 0xFFF82C), state.s[2]);
}

test "class 011's code 0x0E with n = 0 sets p to the AGU's compare (1915, kit 674)" {
    for ([_][3]u32{ .{ 7, 14, 0 }, .{ 14, 14, 1 }, .{ 0x3007, 0x2A0, 1 }, .{ 7, 0x2A0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[2] = 0x1F;
        state.r[7] = c[0];
        state.setA(10, c[1]);
        try executeBundle(testing.allocator, &state, &.{ 0x1C000018, 0x00010001, 0x00004008, 0x61D53E85 });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
        try testing.expectEqual([2]u32{ 0x1F, 0x1F }, [2]u32{ state.r[13], state.readA(2) });
    }
}

test "class 011's branch form keeps every slot whatever R it writes (1997, kit 687)" {
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[6] = 4;
        state.r[7] = 0x540;
        state.p[10] = p;
        try executeBundle(testing.allocator, &state, &.{ 0x1CC00018, 0x0010E2A0, 0xA0000008, 0x60000388 });
        try testing.expectEqual([2]u32{ 0, 0 }, [2]u32{ state.s[6], state.r[7] });
        try testing.expectEqual(@as(?i32, if (p == 1) 4 else null), state.pending_jmp_offset);
    }
}

test "class 011 with w3[2] sets p to the AGU's compare whatever its code (1998, kit 688)" {
    for ([_][3]u32{ .{ 0x1D, 0, 0 }, .{ 0, 0, 1 }, .{ 0x230, 0x3002, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(3, c[0]);
        state.r[2] = c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x44A0A818, 0x00011050, 0x000180AC, 0x67D192CD });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[6]);
    }
}

test "without the count classes 000 and 100 give both e slots one value of two e registers (2076, kit 706)" {
    for ([_]u32{ 0, 1, 2, 3, 5, 6, 7, 8, 14, 15 }, [_]u32{ 0x1020, 0, 0x1040, 0xEFE0, 0x1041, 0x1020, 0x1020, 0, 1, 0x103F }) |f, want| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[2] = 0x1020;
        state.e[4] = 0x1040;
        try executeBundle(testing.allocator, &state, &.{ 0x40000018, f << 26 | 7 << 22, 0x00020031, 0x04000000 });
        try testing.expectEqual([2]u32{ want, want }, [2]u32{ state.e[7], state.e[12] });
        state.e[2] = 0x1020;
        try executeBundle(testing.allocator, &state, &.{ 0x40000018, 0x00040003 | f << 7, 0x00000740, 0x84000000 });
        try testing.expectEqual([2]u32{ want, want }, [2]u32{ state.e[6], state.e[7] });
    }
}

test "class 000's compare takes m from w1[14:12]: p3 <- s10 == 0 (2009)" {
    for ([_][2]u32{ .{ 0, 1 }, .{ 0x623, 0 }, .{ 0xB2370F, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[6] = 0x623;
        state.s[10] = c[0];
        try executeBundle(testing.allocator, &state, &.{ 0x1A000018, 0x00202635, 0x00022A00, 0x00209050 });
        try testing.expectEqual(c[1], state.p[3]);
    }
}

test "0x18 class 100 with w1[19:18] = 00 runs on while p<w1[6:3]> is clear and is refused while it is set (2130)" {
    const w = [_]u32{ 0x40000018, 0x01F00111, 0x08700331, 0x84000080 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &w);
    state.p = @splat(1);
    state.p[2] = 0;
    try executeBundle(testing.allocator, &state, &w);
    state.p[2] = 1;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &w));
}

test "class 001 under code 0x20 writes flag 1 whatever it reads, but one bit's flag is that bit inverted (2133, kit 742)" {
    for ([_]struct { n: u32, bits: u8, want: u8 }{
        .{ .n = 3, .bits = 0x10, .want = 1 }, .{ .n = 3, .bits = 0x00, .want = 1 },
        .{ .n = 0, .bits = 0x00, .want = 1 }, .{ .n = 0, .bits = 0x80, .want = 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.stream_on = true;
        try state.stream.appendSlice(testing.allocator, &.{ c.bits, 0, 0, 0 });
        const w = [_]u32{ 0x084211D8, 0x06088980 & ~@as(u32, 0xF << 7) | c.n << 7, 0x00000900, 0x25E08800 };
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(c.want, state.p[bits(w[1], 14, 11)]);
    }
}

test "0x18 class 000's mux 7 takes the ALU slot, codes 0, 2, 3 and 5 shifting by 24 - # (2169)" {
    const Case = struct { code: u32, n: u32 = 0, b: u32 = 0, m: u32 = 0, v: u32 };
    var state = State{};
    for ([_]Case{
        .{ .code = 0, .v = 0xFFFFFF },
        .{ .code = 0, .n = 8, .v = 0xFFFFFE },
        .{ .code = 1, .v = 0xFEC000 },
        .{ .code = 2, .v = 0 },
        .{ .code = 2, .b = 0x200000, .v = 1 },
        .{ .code = 2, .n = 4, .b = 0x200000, .v = 0x11 },
        .{ .code = 5, .n = 11, .v = 0 },
        .{ .code = 0x3B, .m = 1, .v = 0x007F80 },
    }) |c| {
        const slot = Slot{ .code = c.code, .m = c.m, .n = c.n, .s = .{ 0xFEC000, c.b }, .p = .{ true, true } };
        try std.testing.expectEqual(c.v, (try class0Alu(&state, slot)).?);
    }
    const left = Slot{ .code = 3, .m = 0, .n = 15, .s = .{ 0x000123, 0 }, .p = .{ true, true } };
    try std.testing.expectEqual(@as(u32, 0x024600), (try class0Alu(&state, left)).?);
}

test "0x18 class 000 loads Y into its latch where it does not store (2170)" {
    const gpa = std.testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[2] = 0x1100;
    try state.putY(gpa, 0x1100, 0x0A07);
    try execX18C0(gpa, &state, &.{ 0x00000018, 0, 0x00060080, 0x04000000 });
    try std.testing.expectEqual(@as(u32, 0x0A07), state.yd);
}

test "0x18 class 001 counts with h[21], and multiplies and adds by w2[30:28] (2175, 2176)" {
    const gpa = std.testing.allocator;
    const Case = struct { counts: u32, mode: u32, form: u32, e: u32, s: u32 };
    for ([_]Case{
        .{ .counts = 1, .mode = 4, .form = 0, .e = 0x00FF, .s = 0x100000 },
        .{ .counts = 0, .mode = 5, .form = 0, .e = 0x1100, .s = 0x100123 },
        .{ .counts = 0, .mode = 1, .form = 1, .e = 0x1100, .s = 0x200123 },
        .{ .counts = 0, .mode = 7, .form = 5, .e = 0x1100, .s = 0xF80000 },
        .{ .counts = 0, .mode = 0, .form = 0, .e = 0x1100, .s = 0 },
    }) |c| {
        var st = State{};
        defer st.deinit(gpa);
        st.e[2] = 0x1100;
        st.e[4] = 0x0100;
        st.s[1] = 0x000123;
        st.s[5] = 0x800000 >> 1;
        st.s[6] = 0x200000;
        try execX18C1(gpa, &st, &.{ 0x00000018 | 1 << 22 | c.counts << 21, 1 << 26, c.mode << 28 | 6 << 20 | 5 << 16 | 7 << 12 | 4 << 4 | 3, 1 << 29 | 2 << 25 | c.form });
        try std.testing.expectEqual([2]u32{ c.e, c.s }, [2]u32{ st.e[3], st.s[7] });
    }
}

test "class 001's form 4 is unsigned, and under mode 0 tells whether X <= a (2176, kits 761, 762)" {
    const Case = struct { a: u32, b: u32, x: u32, want: [8]u32 };
    for ([_]Case{
        .{ .a = 0xB2370F, .b = 0x46E9D3, .x = 0x5A3C71, .want = .{ 1, 0x46E9D4, 0x46E9D3, 0, 0x315DD5, 0x315DD5, 0x315DD4, 0xCEA22B } },
        .{ .a = 0x8F5DA1, .b = 0xC1E54B, .x = 0xE90A37, .want = .{ 0, 0xC1E54C, 0xC1E54A, 0, 0x6C95FF, 0x6C9600, 0x6C95FE, 0x936A01 } },
    }) |c| {
        const terms: Terms = .{ .a = c.a, .b = c.b, .x = c.x };
        for (c.want, 0..) |want, mode| {
            const sum: u64 = @bitCast(terms.whole(@intCast(mode), 4));
            try testing.expectEqual(want, @as(u32, @truncate(sum >> 24)) & M24);
        }
    }
}

test "class 001's forms 6 and 7 take one operand or both unsigned (2176, kit 766)" {
    const Case = struct { a: u32, b: u32, x: u32, six: [8]u32, seven: [8]u32 };
    for ([_]Case{
        .{ .a = 0x2B7D19, .b = 0xE90A37, .x = 0x5A3C71, .six = .{ 0xF832FE, 0xE90A37, 0xE90A37, 0xE90A37, 0xFC197E, 0xFC197F, 0x279698, 0x279698 }, .seven = .{ 0xFC197F, 0xE90A37, 0xE90A37, 0xE90A37, 0x279697, 0x279698, 0xFC197F, 0xFC197F } },
        .{ .a = 0x5A3C71, .b = 0xC1E54B, .x = 0x8F5DA1, .six = .{ 0xD437E6, 0xC1E54B, 0xC1E54B, 0xC1E54B, 0xEA1BF2, 0xEA1BF3, 0x445864, 0x445864 }, .seven = .{ 0xEA1BF3, 0xC1E54B, 0xC1E54B, 0xC1E54A, 0x445863, 0x445864, 0xEA1BF2, 0xEA1BF2 } },
    }) |c| {
        const terms: Terms = .{ .a = c.a, .b = c.b, .x = c.x };
        for ([_][8]u32{ c.six, c.seven }, 6..) |wants, form| for (wants, 0..) |want, mode| {
            const sum: u64 = @bitCast(terms.whole(@intCast(mode), @intCast(form)));
            try testing.expectEqual(want, @as(u32, @truncate(sum >> 24)) & M24);
        };
    }
}
