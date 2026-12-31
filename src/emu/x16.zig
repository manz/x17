//! Low5 0x16.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;
const agu10Eval = agu_zig.agu10Eval;
const agu10bEval = agu_zig.agu10bEval;
const aguWraps = agu_zig.aguWraps;
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const alu_zig = @import("alu.zig");
const ALU05 = alu_zig.ALU05;
const alu05Eval = alu_zig.alu05Eval;
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const flags_zig = @import("flags.zig");
const plog = flags_zig.plog;
const aluFlag = flags_zig.aluFlag;
const pReads = flags_zig.pReads;

const num_zig = @import("num.zig");
const mac_zig = @import("mac.zig");
const M24 = num_zig.M24;
const bits = num_zig.bits;
const asrRound = num_zig.asrRound;
const in24 = num_zig.in24;
const lsr24 = num_zig.lsr24;
const roundShr = num_zig.roundShr;
const rshRound = num_zig.rshRound;
const satShl = num_zig.satShl;
const shl7 = num_zig.shl7;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const run_zig = @import("run.zig");
const scalar_zig = @import("scalar.zig");
const Jump = scalar_zig.Jump;
const jumpMode = scalar_zig.jumpMode;
const yAddrE = run_zig.yAddrE;

const x02_zig = @import("x02.zig");

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

const slot_zig = @import("alu_slot.zig");
const Slot = slot_zig.Slot;
const sReg = slot_zig.sReg;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const x00_zig = @import("x00.zig");
const cond646 = x00_zig.cond646;
const condAluOn = x00_zig.condAluOn;

pub fn execX16Hd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 3) return RunError.UnknownForm;
    const dest_s: u32 = (bundle[0] >> 15) & 0xF;
    // Full class-05 word with its [25:19] m/s modifiers (fact 210), steered by p<S1[8:5]> (1962, kits 687 and 688).
    const alu = try Slot.ofHead16(state, bundle).once(state, dest_s != 0) orelse return;
    if (dest_s != 0) state.setS(dest_s, alu.?);
}

/// S2 class 001 with an ALU slot in its head: fact 121's multiply (jump, store) runs beside it (1866).  Both read first.
pub fn execX16HdMul(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const before = state.s;
    try execX16Hd(gpa, state, bundle);
    const dest: u32 = (bundle[0] >> 15) & 0xF;
    const sum = state.s[dest];
    state.s[dest] = before[dest];
    state.wrote.s &= ~(@as(u32, 1) << @intCast(dest));
    try execX16Mul2(gpa, state, bundle);
    state.setS(dest, sum);
}

/// 923, 924: x16 with S1[23:21] = 001, S2[31] = 1 and S2[29] = 0 calls the arm's base (928) +
/// S2[21:9] after two delay bundles, linking past them; an open link
/// is replaced (1042).  Class 100's slots run beside it (2160), class 110's are unmeasured.
pub fn x16Call(state: *State, bundle: []const u32) RunError!void {
    if (state.call_pending) return RunError.UnknownForm;
    const target: usize = state.call_base + ((bundle[2] >> 9) & 0x1FFF);
    state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
    state.call_pending = true;
}

pub fn execX16Mul2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest_s: u32 = (((s2) & 0x3) << 2) | ((s1 >> 30) & 0x3);
    const a_s: u32 = (s1 >> 1) & 0xF;
    const b_s: u32 = (s1 >> 26) & 0xF;
    const half: bool = (s1 & 1) == 1;
    // 893: a relative jump to q + sx15(S2[23:9]) after two delay bundles while S1[14:13] = 0
    // (either bit set blocks it; no p condition).  A zero offset is OPEN (it re-ran the
    // store in one frame): no jump.
    // 905: taken only when S1[8:5] = 0 or p<S1[8:5]> = 1.  S1[14] wedges: refused.
    const off: u32 = (s2 >> 9) & 0x7FFF;
    if ((s1 >> 14) & 1 == 1) return RunError.UnknownForm;
    const p_sel: u32 = (s1 >> 5) & 0xF;
    const p_ok = p_sel == 0 or state.p[p_sel] != 0;
    if ((s1 >> 13) & 1 == 0 and p_ok and off != 0) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
    // S2[3:2] = 11: X:[A<S2[8:4]>] <- s<S1[25:22]> (fact 209).
    if ((s2 >> 2) & 3 == 3) {
        try state.putX(gpa, state.readA((s2 >> 4) & 0x1F), state.s[(s1 >> 22) & 0xF] & M24);
    }
    if (dest_s == 0) return;
    // head[28] = 0: the multiply slot writes 0 (fact 121).
    if ((head >> 28) & 1 == 0) {
        state.setS(dest_s, 0);
        return;
    }
    // 24-bit signed operands, 24-bit result (698).
    const av: i64 = if (a_s == 0) 0 else sx24(state.s[a_s]);
    const bv: i64 = if (b_s == 0) 0 else sx24(state.s[b_s]);
    const prod: i64 = av * bv;
    const round_bias: i64 = if ((head >> 30) & 1 == 1) @as(i64, 1) << 22 else 0;
    const shifted: i64 = (prod + round_bias) >> 23;
    const v: i64 = if (half) shifted >> 1 else shifted;
    state.setS(dest_s, @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24);
}

/// S2 class 101 (120, 212, 638, 1896, 1962), reads first:
///   s<S1[12:9]> <- mux S1[17:15] (x16Agu2Slot)
///   R<S2[16:13]> and e<S1[25:22]> <- the step of e<S2[24:21]> (x16Agu2Step)
///   s<h[18:15]> <- the class-05 word h of s<h[14:11]> and s<S2[28:25]>, steered by p<S2[12:9]> and p<S1[8:5]>
///   s<{S2[1:0], S1[31:30]}> <- s<S1[4:1]> * s<S2[5:2]> >> 23, 24-bit operands, rounded with h[30], 0 without h[28]
///   p<S2[20:17]> <- the ALU slot's flag (x16Agu2Flag)
pub fn execX16Agu2(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    var slot = Slot.ofHead16(state, bundle);
    slot.p[0] = pReads(state, s2 >> 9);
    const dest_r: u32 = (s2 >> 13) & 0xF;
    const dest_e: u32 = (s1 >> 22) & 0xF;
    const v = if (dest_r | dest_e != 0) try x16Agu2Step(state, bundle) else 0;
    const alu_dest: u32 = (h >> 15) & 0xF;
    const alu = try slot.once(state, alu_dest != 0) orelse return;
    const w = try x16Agu2Slot(state, bundle, if (slot.streams()) (alu orelse 1) == 0 else slot.wholeFlag());
    const mul_dest: u32 = (s2 & 3) << 2 | s1 >> 30;
    if (mul_dest != 0 and (mul_dest == w.dest or mul_dest == alu_dest)) return RunError.UnknownForm;
    const prod = try headMul(state, h, s1, state.s[(s1 >> 1) & 0xF], state.s[(s2 >> 2) & 0xF]);
    x16Agu2Flag(state, slot, (s2 >> 17) & 0xF, alu);
    state.setS(mul_dest, prod);
    state.setS(alu_dest, alu orelse 0);
    state.setS(w.dest, w.val);
    state.setR(dest_r, v);
    state.setE(dest_e, v);
    state.sendIdleCount();
}

/// 0x02's multiplier (2145, kit 744): mode h[28:26], and {S1[0], h[31:30]} for its w1[17:15].
fn headMul(state: *const State, h: u32, s1: u32, a: u32, b: u32) RunError!u32 {
    const signs = (s1 & 1) << 2 | h >> 30;
    return (try x02_zig.multiply(state, signs << 15 | bits(h, 28, 26) << 11, a, b)).hi;
}

/// 1923, 1962 (kits 680, 687): p<S2[20:17]> <- the ALU slot's flag, plog's a = p<S2[12:9]>, b = p<S1[8:5]>, p0 reading 1.
/// Over the stream it is alu, the bits the slot took, being 0 (2001): they are not taken twice.
fn x16Agu2Flag(state: *State, slot: Slot, dest: u32, alu: ?u32) void {
    if (dest == 0) return;
    const flag = if (slot.streams()) (alu orelse return) == 0 else slot.flag() orelse return;
    state.p[dest] = @intFromBool(flag);
}

/// The 120 form's s slot, s<S1[12:9]> <- mux S1[17:15]; also runs beside agumul (638).
fn x16Agu2Slot(state: *State, bundle: []const u32, flag: ?bool) RunError!struct { dest: u32, val: u32 } {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const mux: u32 = (s1 >> 15) & 7;
    if ((s1 >> 13) & 1 == 0) return RunError.UnknownForm;
    const x: u32 = state.e[(s2 >> 21) & 0xF];
    const dest: u32 = (s1 >> 9) & 0xF;
    const v: u32 = switch (mux) {
        // 610, 2016 (kit 696): the complement of the ALU slot's flag, as 0x17's class 111 (1999).
        0 => if (dest == 0) 0 else @intFromBool(!(flag orelse return RunError.UnknownForm)),
        1 => try x16Agu2Step(state, bundle),
        // 638: Y:[x][7:0] << 8; no gate seen (not swept).
        3 => ((state.getY(x) orelse 0) << 8) & M24,
        5 => (state.getY(x) orelse 0) & M24, // 2032 (kit 696)
        else => return RunError.UnknownForm,
    };
    return .{ .dest = dest, .val = v };
}

/// (S2[8] ? AGU10 : AGU10B)[S1[29:26]](e<S2[24:21]>, R<S1[21:18]>).
fn x16Agu2Step(state: *const State, bundle: []const u32) RunError!u32 {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 26) & 0xF;
    const x: u32 = state.e[(s2 >> 21) & 0xF];
    const y: u32 = state.r[(s1 >> 18) & 0xF];
    return if ((s2 >> 8) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y);
}

/// S2 class 010 (fact 119, 208): the X16 ALU, plus x18's
/// X slot into s<head[24:21]>: mux S1[14:12] = 101 with S2[12:11] = 10
/// reads Y:[e<S2[24:21]>]; 001 takes #head[20:5].
pub fn execX16Xs(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const wide = (s1 >> 24) & 1 == 1;
    const fn_op: u32 = (s2 >> 6) & 0x1F;
    const y: u32 = state.r[((s2 & 3) << 2) | (s1 >> 30)];
    // S1[24] picks agu_xr for R<S2[16:13]>, wrapped once by R<S2[5:2]> (568).
    const imm: u32 = (h >> 5) & 0xFFFF;
    const x = state.readA((s1 >> 25) & 0x1F);
    const agu = aguXrEval(fn_op, x, y);
    const sum = wrapOnce(state, agu, if (aguWraps(fn_op)) (s2 >> 2) & 0xF else 0);
    const rv: u32 = if (wide) sum else imm;
    const rd: u32 = (s2 >> 13) & 0xF;
    const sv = if ((h >> 21) & 0xF == 0) 0 else try x16XsLoad(state, bundle);
    if (!try x16Alu(state, h, s1, s2)) return;
    state.setS((h >> 21) & 0xF, sv);
    state.setR(rd, rv);
    // 1699, 1852, 1905: p<S2[20:17]> <- the compare the AGU makes beside that sum.
    const p_dest: u32 = (s2 >> 17) & 0xF;
    if (p_dest != 0) state.p[p_dest] = @intFromBool(aguFlag(state, fn_op, (s1 >> 25) & 0x1F, y));
    // 1038, 1852, 1876 (kit 656, every bit flipped): the sum also goes to A<{S1[3:0], h[31]}>, whichever
    // value S1[24] gives R<S2[16:13]>, and #h[20:5] to e<S1[23:20]> (00200016 42046001 40000080: A2 <- A1 + R1;
    // 0101a016 c00c1000 400e6680: s8, R3 <- 0xD00).  It takes the wrapped sum too (1962, kit 687).
    const a_dest = aDest(h, s1);
    if (a_dest != 0) state.setA(a_dest, sum);
    state.setE((s1 >> 20) & 0xF, imm);
}

/// execX16Xs's s slot, by S1[14:12].
fn x16XsLoad(state: *const State, bundle: []const u32) RunError!u32 {
    const s2 = bundle[2];
    return switch ((bundle[1] >> 12) & 7) {
        // 1852 (kit 638): 0 writes 0, 1 the immediate sign-extended; 1038: 6 writes 0.
        0 => 0,
        // 1962 (kit 687): the Y word << 8, on the gate mux 5 has; 1852's 0 was with the gate off.
        3 => switch ((s2 >> 11) & 3) {
            0 => 0,
            2 => ((state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) << 8) & M24,
            else => RunError.UnknownForm,
        },
        7 => 0, // 2147
        6 => (bundle[0] >> 5) & 0xFFFF, // 1896: 1038's 0 was the immediate
        1 => sx16To24((bundle[0] >> 5) & 0xFFFF),
        2 => (bundle[0] >> 5) & 0xFFFF, // 2017 (kit 696): and without its sign
        5 => switch ((s2 >> 11) & 3) {
            0 => 0,
            2 => (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & M24,
            else => RunError.UnknownForm,
        },
        else => RunError.UnknownForm,
    };
}

/// S2 class 110 (118, 203, 213, 538, 639, 1925, 1962, 2043), reads first:
///   s<S2[13:10]> : s<S1[23:20]> <- the 48-bit accumulator (x16Acc)
///   s<h[24:21]> <- #h[20:5] with S1[14:13] 00, 01 or 11; A<{S1[3:0], h[31]}> <- #h[20:5]
///   s<S1[11:8]> <- code h[30:25] of a = s<S1[7:4]>, b = s<S2[28:25]>, m S1[17:15], steered by p<S1[27:24]> (INFERRED)
///   Y:[e<S2[24:21]>] <- s<S1[27:24]> with S1[28] and S2[9]
pub fn execX16Mul(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s1 >> 13) & 3 == 2) return RunError.UnknownForm;
    const store: bool = (s1 >> 28) & 1 == 1 and (s2 >> 9) & 1 == 1;
    const src: u32 = (s1 >> 24) & 0xF;
    // An s0 source stores 0xA400: OPEN.
    if (store and src == 0) return RunError.UnknownForm;
    const op: u32 = (s2 >> 16) & 0x1F;
    const imm: u32 = (h >> 5) & 0xFFFF;
    const mul_dest: u32 = (s2 >> 10) & 0xF;
    const low_dest: u32 = (s1 >> 20) & 0xF;
    const alu_dest: u32 = (s1 >> 8) & 0xF;
    const imm_dest: u32 = (h >> 21) & 0xF;
    if (mul_dest != 0 and mul_dest == imm_dest) return RunError.UnknownForm;
    if (op & 0x10 != 0 and mul_dest != 0) return RunError.UnknownForm;
    const acc: u64 = @bitCast(x16Acc(state, s1, s2));
    const slot: Slot = .{
        .code = (h >> 25) & 0x3F,
        .m = (s1 >> 15) & 7,
        .n = 0,
        .s = .{ sReg(state, (s1 >> 4) & 0xF), sReg(state, (s2 >> 25) & 0xF) },
        .p = .{ true, pReads(state, s1 >> 24) },
    };
    const alu = try slot.once(state, alu_dest != 0) orelse return orelse 0;
    const a_dest = aDest(h, s1);
    if (store) state.putY(gpa, try yAddrE(state, (s2 >> 21) & 0xF), try yData(state, src, state.s[src] & M24)) catch return RunError.OutOfMemory;
    state.setS(mul_dest, @truncate((acc >> 24) & M24));
    state.setS(low_dest, @truncate(acc & M24));
    state.setS(alu_dest, alu);
    state.setS(imm_dest, imm);
    if (a_dest != 0) state.setA(a_dest, imm);
}

/// The accumulator of S2 class 110 (2043, kit 696): X = s<{S2[0], S1[31:29]}> : s<S1[27:24]>, P = 2 * s<S2[4:1]> * s<S2[8:5]>,
/// 24-bit operands; S2[15:14] 0 P, 1 X + P, 2 P - X, 3 X - P.  Op S2[20:16]: bit 0 runs it (else 0), bit 2 rounds the high
/// part, bit 4 leaves the product undoubled (0x15, 0x11: 2022).
fn x16Acc(state: *const State, s1: u32, s2: u32) i64 {
    const op = (s2 >> 16) & 0x1F;
    if (op & 1 == 0) return 0;
    const a = state.s[(s2 >> 1) & 0xF];
    const b = state.s[(s2 >> 5) & 0xF];
    if (op & 0x10 != 0) return @as(i64, sx24(a)) * sx24(b);
    const mode = 4 + ((s2 >> 14) & 3);
    const acc = mac_zig.mac48(mode, state.s[(s2 & 1) << 3 | s1 >> 29], state.s[(s1 >> 24) & 0xF], a, b);
    const top = (@as(i64, 1) << 47) - 1;
    return if (op & 4 != 0) @min(acc + (1 << 23), top) else acc;
}

/// s<S1[11:8]> <- the common slot: code h[30:25], m S1[17:15], a s<S1[7:4]>, b s<S2[28:25]> (2033, kit 696; 116 and 119 were
/// its adding codes).  With S1[18] = 0 it wedges.
fn x16Alu(state: *State, h: u32, s1: u32, s2: u32) RunError!bool {
    if ((s1 >> 18) & 1 == 0) return RunError.UnknownForm;
    const slot: Slot = .{
        .code = (h >> 25) & 0x3F,
        .m = (s1 >> 15) & 7,
        .n = 0,
        .s = .{ sReg(state, s1 >> 4 & 0xF), sReg(state, s2 >> 25 & 0xF) },
        .p = .{ true, true },
    };
    const dest: u32 = (s1 >> 8) & 0xF;
    const v = try slot.once(state, dest != 0) orelse return false;
    if (dest != 0) state.setS(dest, v.?);
    return true;
}

const X16_FN100 = [16]?i8{ 0, null, 1, null, -1, null, 0, 0, null, null, null, null, null, 0, null, null };

/// 1869 (kit 650): x16 class 100's jump goes by S1[21:19], in the plain jmp's order: 0 never, 1 always (whatever
/// S1[6:3] names), 3, 6 and 7 on p<S1[6:3]> set (1551, 1583, 1680, 1819), 2 on it clear (INFERRED from jmp's).
/// 4 with S1[23:22] = 00 is the call, else on it clear (1964, one word); 5 is unmeasured.  With S1[22] set the four bits
/// are the plain jmp's modes 8 to 15 (2111).
fn x16Jump(state: *const State, s1: u32) RunError!Jump {
    const p = state.p[(s1 >> 3) & 0xF] != 0;
    const mode = (s1 >> 19) & 0xF;
    return .{ .taken = switch (mode) {
        0 => false,
        1 => true,
        2, 4 => !p,
        3, 6, 7 => p,
        else => return jumpMode(if (mode == 5) return RunError.UnknownForm else mode, p) orelse RunError.UnknownForm,
    } };
}

/// x16 S2 class 100 (92, 558, 589, 1549, 1583, 1680, 1819, 1896, 1964), reads first:
///   s<S1[28:25]> <- the ALU (x16Agu100Slot)
///   R<S1[14:11]> and e<{S1[2:0], h[31]}> <- #h[20:5] with S1[24], else the ALU's low 16 bits
///   s<h[24:21]> <- fn S1[10:7] of e<S1[18:15]>: x, 0, x + 1, 1, x - 1, -1, x, x, 0 x5, x, 0, 0
///   a jump to q + sx15(S2[23:9]) after two delay bundles, by x16Jump; S1[22:19] = 6 with offset 0 is the END, as
///   0x00's control 6 (1996: 80025036 01300000 80000000 never came back in kit 687, p set or clear)
pub fn execX16Agu100(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const off: u32 = (bundle[2] >> 9) & 0x7FFF;
    const go: Jump = if (off != 0 or (s1 >> 22) & 1 == 1) try x16Jump(state, s1) else .{ .taken = false };
    if (off == 0 and (s1 >> 19) & 0xF == 6) state.end_pending = true;
    if (go.arms) state.arm_now = true;
    if (go.taken) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
    return x16Agu100Slots(state, bundle);
}

/// Class 100's slots, beside its jump or its call (1659, 2160).
pub fn x16Agu100Slots(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const alu_dest: u32 = (s1 >> 25) & 0xF;
    const r_dest: u32 = (s1 >> 11) & 0xF;
    const e_dest: u32 = ((s1 & 7) << 1) | (h >> 31);
    const step_dest: u32 = (h >> 21) & 0xF;
    const picks_imm = (s1 >> 24) & 1 == 1;
    const uses_alu = alu_dest != 0 or (!picks_imm and (r_dest | e_dest) != 0);
    const slot = x16Agu100Slot(state, h, s1, bundle[2]);
    // 581, 591: code 0x22 at # 0 moves a here, where the one-syllable word gives 0 (775).
    const moves = slot.code == 0x22 and slot.n == 0 and (slot.m == 0 or slot.m == 2);
    const alu: u32 = if (moves) slot.s[0] else try slot.once(state, uses_alu) orelse return orelse 0;
    const word: u32 = (if (picks_imm) h >> 5 else alu) & 0xFFFF;
    const step: u32 = switch ((s1 >> 7) & 0xF) {
        3 => 1,
        5 => 0xFFFF,
        else => |f| if (X16_FN100[f]) |d| (state.e[(s1 >> 15) & 0xF] +% @as(u32, @bitCast(@as(i32, d)))) & 0xFFFF else 0,
    };
    state.setS(step_dest, step);
    state.setR(r_dest, word);
    state.setE(e_dest, word);
    state.sendIdleCount();
    state.setS(alu_dest, alu);
}

/// The class-100 s ALU (517, 518, 580-591, 1947): the class-05 word, code h[30:25], m S2[3:1], # {S2[0], S1[31:29]},
/// a = s<S2[7:4]>, b = s<S2[28:25]>, the steered codes on p<S1[6:3]>, p0 reading 1.  S2[8] is inert (588).
fn x16Agu100Slot(state: *const State, h: u32, s1: u32, s2: u32) Slot {
    return .{
        .code = (h >> 25) & 0x3F,
        .m = (s2 >> 1) & 7,
        .n = (s2 & 1) << 3 | s1 >> 29,
        .s = .{ sReg(state, (s2 >> 4) & 0xF), sReg(state, (s2 >> 25) & 0xF) },
        .p = .{ true, pReads(state, s1 >> 3) },
    };
}

/// The class-111 ALU (563, 564, 1947): the class-05 word, code h[30:25], m S1[17:15], # S2[7:4], a = s<S1[7:4]>,
/// b = s<S2[28:25]>.  No p is known to steer it: its codes ran unsteered.
pub fn x16PostValue(state: *const State, code: u32, s1: u32, s2: u32) RunError!u32 {
    if ((s1 >> 18) & 1 == 0) return RunError.UnknownForm;
    return postAlu(code, (s1 >> 15) & 7, (s2 >> 4) & 0xF, state.s[(s1 >> 4) & 0xF], state.s[(s2 >> 25) & 0xF]);
}

pub fn postAlu(code: u32, m: u32, n: u32, a_raw: u32, b_raw: u32) RunError!u32 {
    const a = sx24(a_raw);
    const b = sx24(b_raw);
    if (condAluOn(code, m, false, a, b)) |v| return v;
    const spent = code == 0x10 or code == 0x11;
    return (try aluWord(code << 5 | m << 23 | (if (spent) 0 else n << 19), a, b)) orelse RunError.UnknownForm;
}

test "x16 mux 7 code 6 at n 7: s5 <- s3 & 7 (517, 1896)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x3305;
    try executeBundle(testing.allocator, &state, &.{ 0xb80211d6, 0xeb000007, 0x86000006 });
    try testing.expectEqual(@as(u32, 5), state.s[5]);
}

test "x16 mux 0 on s0 clears e1 and A4, A11 untouched (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    state.a[4] = 0x240;
    state.a[11] = 0x2B0;
    try executeBundle(testing.allocator, &state, &.{ 0x40000016, 0x00140002, 0xe0100030 });
    try testing.expectEqual(@as(u32, 0), state.e[1]);
    try testing.expectEqual(@as(u32, 0), state.a[4]);
    try testing.expectEqual(@as(u32, 0x2B0), state.a[11]);
}

test "x16ld head 7 op 5 writes s<S2[28:25]> & 7 (431, 1339, mk104)" {
    for ([_][3]u32{ .{ 0x120000b8, 9, 0x8 }, .{ 0x120000b8, 9, 0x1234 }, .{ 0x0c0000b8, 6, 0xABCDEF } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[6] = 0x623;
        state.s[9] = 0x923;
        state.s[c[1]] = c[2];
        try executeBundle(testing.allocator, &state, &.{ 0xb8631cf6, 0x0075d905, c[0] });
        try testing.expectEqual(c[2] & 7, state.s[9]);
    }
}

test "x16 mux 0 writes e<S1[23:20]> <- #head[20:5] beside the ALU (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x38029d36, 0x00158700, 0xf2370077 });
    try testing.expectEqual(@as(u32, 0x14E9), state.e[1]);
    try testing.expectEqual(@as(u32, 3), state.s[7] & 0xFFFF);
}

test "x16ld head 3 keeps the S1 op (fact 404)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x5505;
    state.s[3] = 0x3303;
    // the word with its X load into s0 (head dest cleared) and no A write (head[31] cleared)
    try executeBundle(testing.allocator, &state, &.{ 0x1c032436, 0x00045335, 0x0a0000b8 });
    try testing.expectEqual(@as(u32, 0x8808), state.s[3]);
}

test "x16 class 100 with an offset jumps on p<S1[6:3]> (facts 1007-1009, 1551)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00007ff6, 0x01180032, 0x80002400 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00007ff6, 0x01180032, 0x80002400 });
    try testing.expectEqual(@as(?i32, 0x12), state.pending_jmp_offset);
}

test "x16.mul's -1 x -1 saturates to 0x7FFFFF (1210)" {
    for ([_][]const u8{ "x16.mul s3, s1, s2, #5", "x16.mul s3, s1, s2, #1" }) |src| {
        const m = try asm_mod.assembleOne(src);
        var st = State{};
        defer st.deinit(testing.allocator);
        st.s[1] = 0x800000;
        st.s[2] = 0x800000;
        try executeBundle(testing.allocator, &st, m.slice());
        try testing.expectEqual(@as(u32, 0x7FFFFF), st.s[3]);
    }
}

test "x16's S2 class 010 compares R with 0 in fn 26, not the sum's sign (1905)" {
    for ([_]struct { r: u32, p: u8 }{ .{ .r = 0, .p = 0 }, .{ .r = 1, .p = 1 }, .{ .r = 0x8001, .p = 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = c.r;
        state.p[7] = 1 - c.p;
        try executeBundle(testing.allocator, &state, &.{ 0x0101A016, 0xC00C1000, 0x400E6680 });
        try testing.expectEqual(c.p, state.p[7]);
    }
}

test "x16's S2 class 010 writes its immediate to s, R and e and tests the sum (1852)" {
    const w = [_]u32{ 0x0101A016, 0xC00C1000, 0x400E6680 };
    for ([_]struct { i: usize = 0, flip: u32 = 0, s8: u32 = 0xD00, r3: u32 = 0xD00, e2: u32 = 0x1020, a2: u32 = 0x220, p7: u8 = 1 }{
        .{},
        .{ .flip = 1 << 20, .s8 = 0xFF8D00, .r3 = 0x8D00 },
        .{ .i = 1, .flip = 1 << 0, .a2 = 0x3003 },
        .{ .i = 1, .flip = 1 << 12, .s8 = 0 },
        .{ .i = 1, .flip = 1 << 21, .e2 = 0xD00 },
        .{ .i = 1, .flip = 1 << 24, .r3 = 0x3003 },
        .{ .i = 2, .flip = 1 << 6, .p7 = 0 },
        .{ .i = 2, .flip = 1 << 8 },
        .{ .i = 2, .flip = 1 << 10, .p7 = 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = 0x3003;
        state.e[2] = 0x1020;
        state.setA(2, 0x220);
        state.p[7] = 1 - c.p7;
        var b = w;
        b[c.i] ^= c.flip;
        try executeBundle(testing.allocator, &state, &b);
        try testing.expectEqual([5]u32{ c.s8, c.r3, c.e2, c.a2, c.p7 }, [5]u32{ state.s[8], state.r[3], state.e[2], state.readA(2), state.p[7] });
    }
}

test "an ALU slot in the head runs beside the class-001 multiply (1866)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x200000;
    state.s[5] = 0x600000;
    state.s[6] = 0xCB;
    try executeBundle(testing.allocator, &state, &.{ 0x51430056, 0x4C00200A, 0x2C000001 });
    try testing.expectEqual([2]u32{ 0x180000, 0xCB00 }, [2]u32{ state.s[5], state.s[6] });
}

test "0x16 class 100's jump modes 8, 12 and 15 arm the halt deadline (2111)" {
    // Mode, then per p clear and set: jumps, arms.
    for ([_]struct { m: u32, taken: [2]bool, arms: [2]bool }{
        .{ .m = 8, .taken = .{ false, false }, .arms = .{ true, true } },
        .{ .m = 12, .taken = .{ true, false }, .arms = .{ true, false } },
        .{ .m = 15, .taken = .{ false, true }, .arms = .{ false, true } },
    }) |c| for (0..2) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[1] = @intCast(p);
        try executeBundle(testing.allocator, &state, &.{ 0x0005DB36, 0x01000009 | c.m << 19, 0x80001000 });
        try testing.expectEqual(c.taken[p], state.pending_jmp_offset != null);
        try testing.expectEqual(c.arms[p], state.arm_now);
    };
}

test "x16 class 100 jumps by S1[21:19] (fact 1869)" {
    // Predicate p1, clear then set.
    for ([_]struct { c: u32, clear: bool, set: bool }{
        .{ .c = 0, .clear = false, .set = false },
        .{ .c = 1, .clear = true, .set = true },
        .{ .c = 2, .clear = true, .set = false },
        .{ .c = 3, .clear = false, .set = true },
        .{ .c = 7, .clear = false, .set = true },
    }) |c| for ([_]bool{ c.clear, c.set }, 0..) |want, p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[1] = @intCast(p);
        try executeBundle(testing.allocator, &state, &.{ 0x0005DB36, 0x01000009 | c.c << 19, 0x80001000 });
        try testing.expectEqual(@as(?i32, if (want) 8 else null), state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x2ED9), state.e[2]);
    };
}

test "0x16's class-010 sum goes to R and to A<{S1[2:0], h[31]}> (fact 1876)" {
    const Case = struct { w: [3]u32, a: u5, a_want: u32, r_want: u32 };
    for ([_]Case{
        .{ .w = .{ 0x00000016, 0xD5040005, 0x40008080 }, .a = 10, .a_want = 0x32A3, .r_want = 0x32A3 },
        .{ .w = .{ 0x80000016, 0xD5040005, 0x40008080 }, .a = 11, .a_want = 0x32A3, .r_want = 0x32A3 },
        .{ .w = .{ 0x00000016, 0xD504000D, 0x40008080 }, .a = 10, .a_want = 0x2A0, .r_want = 0x32A3 }, // S1[3]
        .{ .w = .{ 0x00000016, 0xD4040005, 0x40008080 }, .a = 10, .a_want = 0x32A3, .r_want = 0 }, // S1[24]
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = 0x3003;
        state.setA(10, 0x2A0);
        try execX16Xs(&state, &c.w);
        try testing.expectEqual(c.a_want, state.readA(c.a));
        try testing.expectEqual(c.r_want, state.r[4]);
    }
}

test "0x16 class 101's p is the flag function h[24:19] of p<S2[12:9]> and p<S1[8:5]> (1923, kit 680)" {
    // p_k is bit k of `before`.  p3 or p2; p5 and p11.
    for ([_]struct { w: [3]u32, before: u16, p5: u8 }{
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0xAAAA, .p5 = 1 },
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0x5554, .p5 = 1 },
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0x3332, .p5 = 0 },
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0xF0F0, .p5 = 0 },
        .{ .w = .{ 0x001801D6, 0x00002160, 0xA18AEB00 }, .before = 0xAAAA, .p5 = 1 },
        .{ .w = .{ 0x001801D6, 0x00002160, 0xA18AEB00 }, .before = 0xF0F0, .p5 = 0 },
        .{ .w = .{ 0x001801D6, 0x00002160, 0xA18AEB00 }, .before = 0x00FE, .p5 = 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| state.p[k] = @intCast((c.before >> @intCast(k)) & 1);
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.p5, state.p[5]);
    }
}

test "0x16's MAC keeps a 48-bit sum of 24-bit operands (1925)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x012345;
    state.s[2] = 0xFEDCBA;
    state.s[4] = 0xF4919D;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x22240000, 0xC0034488 });
    const x: i64 = 0x012345 << 24 | 0xFEDCBA;
    const b: i64 = 0xF4919D - 0x1000000;
    const want: u64 = @intCast(x + 2 * b * b);
    try testing.expectEqual([2]u32{ @truncate(want >> 24), @truncate(want & M24) }, [2]u32{ state.s[1], state.s[2] });
}

test "class 101's ALU slot is steered by p<S2[12:9]> and p<S1[8:5]> (2000)" {
    for ([_][3]u32{ .{ 0, 0, 8 }, .{ 0, 1, 7 }, .{ 1, 0, 7 }, .{ 1, 1, 7 } }) |c| {
        var state = State{};
        state.s[14] = 7;
        state.p[3] = @intCast(c[0]);
        state.p[5] = @intCast(c[1]);
        try execX16Agu2(&state, &.{ 0x01A77476, 0x000020A0, 0xBC000600 });
        try std.testing.expectEqual(c[2], state.s[14]);
    }
}

test "class 101 takes its stream bits once for s and p (2001)" {
    var state = State{ .stream_on = true };
    defer state.deinit(std.testing.allocator);
    try state.stream.appendSlice(std.testing.allocator, &.{ 0x40, 0, 0, 0 });
    try execX16Agu2(&state, &.{ 0x00800416, 0x04102020, 0xA0068100 });
    try std.testing.expectEqual([2]usize{ 1, 1 }, [2]usize{ state.stream_bit, state.p[3] });
}

test "0x16 class 010's s slot gives 0 under S1[14:12] = 7 (2147, kit 672)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x291;
    try executeBundle(testing.allocator, &state, &.{ 0x00B00016, 0x89FFF404, 0x40000005 });
    try testing.expectEqual(0, state.s[5]);
    try testing.expectEqual(0x8000, state.e[15]);
}

test "0x16 class 100's call runs the class's slots (2160, kit 749)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x00200016, 0x00208000, 0x803EDF00 });
    try testing.expect(state.call_pending);
    try testing.expectEqual(0x1010, state.s[1]);
}
