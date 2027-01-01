//! Low5 0x03.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const slot_zig = @import("alu_slot.zig");
const headAlu = slot_zig.headAlu;
const Slot = slot_zig.Slot;
const takeStream = slot_zig.takeStream;
const headFlag = slot_zig.headFlag;

const agu_zig = @import("agu.zig");
const agu10IEval = agu_zig.agu10IEval;
const aguFlag = agu_zig.aguFlag;
const aguFlagImm = agu_zig.aguFlagImm;
const agu10qEval = agu_zig.agu10qEval;
const aguWraps = agu_zig.aguWraps;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const mac_zig = @import("mac.zig");
const Pair = mac_zig.Pair;
const sharedMul = @import("y_store.zig").multiply;

const flags_zig = @import("flags.zig");
const aluFlag = @import("alu_flag.zig").aluFlag;
const pReads = flags_zig.pReads;

const num_zig = @import("num.zig");
const bits = num_zig.bits;
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const s_mux = @import("s_mux.zig");
const sMux = s_mux.sMux;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const jumpMode = @import("scalar.zig").jumpMode;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

const x00_zig = @import("x00.zig");

pub const SWrite = struct { dest: u32, value: u32 };

/// 1860 (kit 648, one field at a time), every slot reading before any writes, two slots on one register writing
/// their OR:
///   ten = fn w1[10:7] of e<w3[30:27]>, R<w5[25:22]>: AGU10 with w5[20], else AGU10Q with q = e<w3[26:23]>
///   three = aguXrEval[w2[26:22]](A<w3[4:0]>, R<w5[25:22]>), fns 6 to 11 modulo R<w3[18:15]>, stepped8 with w5[8]
///   Y = Y:[e<w3[30:27]>] with w5[21], else yd; X = X:[A<{w1[2:0], h[31:30]}>] with w5[19:18] = 1, else xd
///   D by w5[31:30]: 0 Y, 1 the product's low half, 2 the ALU slot, 3 #h[20:5]
///   e<w1[6:3]> <- D with w5[4], else ten
///   e<{w4[2:0], w3[31]}> <- the count: e<w3[26:23]> - 1 with w5[20] (another function in fns 12 to 15), else ten
///   p<w2[16:13]> <- by w4[16:14]: 0 the ALU slot's flag (1953), 4 set, 1 / 5 the count > 0 (signed), 2 / 6 D even, 3 three's compare, 7 clear
///   R<w3[22:19]> <- by w5[27:26]: 0 D, 1 ten, 2 three, 3 ten | three
///   A<w2[21:17]> <- D with w5[5], else three; A<w3[14:10]> <- three + (w5[8] ? #{w5[0], w4[31:17]} : A<w3[9:5]>)
///   s<w4[6:3]> <- by w4[13:11]: 0 the ALU slot's flag negated, 7 its value (2145), 1 / 2 the word of w5[29:28] (0 #h[20:5],
///     1 three, 2 ten, 3 Y) signed / not, 3
///     Y << 8, 4 Y << 7, 5 Y, X for Y with w5[1], 6 #h[20:5]
///   s<h[18:15]> <- the ALU slot, or X with w5[3]; s<w2[12:9]> <- the product's high half, or X with w5[6];
///     s<w4[10:7]> <- its low half, or X with w5[7]
///   X:[A<{w1[2:0], h[31:30]}>] <- s<{w2[0], w1[31:29]}> with w5[19:18] = 3; Y:[e<w3[30:27]>] <- s<w5[12:9]> with
///     w5[21] and w5[13] (902)
pub fn execX03(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const dst = Dests.of(bundle);
    // 1206 (inferred): a step from A0 right after a head immediate may read A0 as that immediate (649).
    if (dst.a != 0 and (w5 >> 5) & 1 == 0 and w3 & 0x1F == 0 and state.head_imm_last) return RunError.UnknownForm;
    const y_addr: u32 = state.e[(w3 >> 27) & 0xF];
    const y_store = (w5 >> 21) & 1 == 1 and (w5 >> 13) & 1 == 1;
    const x_addr: u32 = state.xAddr(((w1 & 7) << 2) | (bundle[0] >> 30));
    if (!try takeStream(state, Slot.ofHead(state, bundle[0], w5 >> 14))) return;
    defer state.wide_read = null;
    if ((w5 >> 21) & 1 == 1 and !y_store and hangsRead(y_addr)) {
        state.stop_now = true; // nothing after it is seen, this word's jump least of all
        return;
    }
    var v = try Values.of(state, bundle, y_addr, y_store);
    if ((w5 >> 18) & 3 == 1) v.x = (state.readX(x_addr) orelse 0) & M24;
    if (w5 >> 30 == 2 or (dst.alu != 0 and (w5 >> 3) & 1 == 0)) v.alu = state.wide_read orelse headAlu(state, bundle[0], w5 >> 14);

    const count = countOf(state, bundle, v.ten);
    // 2151 (kit 745): w4[16:14] is the mux; 4 sets the p, 5 and 6 are 1 and 2, and 7 clears it
    // (kits 648, 744).
    const flag: bool = dst.p != 0 and switch ((w4 >> 14) & 3) {
        0 => (w4 >> 16) & 1 == 1 or try slotFlag(state, bundle),
        1 => if ((w5 >> 20) & 1 == 1)
            agu_zig.countFlag((w1 >> 7) & 0xF, state.r[(w5 >> 22) & 0xF], count)
        else
            sx16(count) > 0,
        2 => (try v.d(state, bundle)) & 1 == 0,
        else => (w4 >> 16) & 1 == 0 and try threeFlag(state, bundle),
    };
    const e_val = if ((w5 >> 4) & 1 == 1) try sentTo(dst.e, v.d(state, bundle)) else v.ten;
    const r_val = if (dst.r == 0) 0 else switch ((w5 >> 26) & 3) {
        0 => try v.d(state, bundle),
        1 => v.ten,
        2 => v.three,
        else => v.ten | v.three,
    };
    const a_val: ?u32 = if ((w5 >> 5) & 1 == 0) v.three else if (dst.a != 0) try v.d(state, bundle) else v.d(state, bundle) catch null;
    const a2_val = secondStep(state, bundle, v.three);
    const s_val: u32 = if (dst.s == 0) 0 else try sValue(state, bundle, v) orelse return;
    const alu_val = if ((w5 >> 3) & 1 == 1) v.x else v.alu;
    const xf: u32 = (w5 >> 9) & 0xF;
    const hi: ?SWrite = if ((w5 >> 6) & 1 == 1) .{ .dest = (w2 >> 9) & 0xF, .value = v.x } else try productHigh(state, bundle, xf);
    // 1988 (kit 688): w5[7] gives it the X word, as w5[6] and w5[3] do the other two.
    const lo: ?SWrite = if ((w5 >> 7) & 1 == 1) .{ .dest = (w4 >> 7) & 0xF, .value = v.x } else try productLowSlot(state, bundle, xf);
    const x_word = state.s[((w2 & 1) << 3) | (w1 >> 29)] & M24;
    const y_word = state.s[(w5 >> 9) & 0xF] & M24;

    try control(state, bundle, dst.p);
    if ((w5 >> 18) & 3 == 3) try state.putX(gpa, x_addr, x_word);
    if (y_store) state.putY(gpa, y_addr, try yData(state, (w5 >> 9) & 0xF, y_word)) catch return RunError.OutOfMemory;
    if ((w5 >> 21) & 1 == 1 and !y_store) state.yd = v.y;
    if (dst.p != 0) state.p[dst.p] = @intFromBool(flag);
    state.setE(dst.e, e_val);
    state.setE(dst.count, count);
    state.setR(dst.r, r_val);
    state.sendTwoA(dst.a, a_val, dst.a2, a2_val);
    state.setS(dst.alu, alu_val);
    state.setS(dst.s, s_val);
    if (hi) |w| state.setS(w.dest, w.value);
    if (lo) |w| state.setS(w.dest, w.value);
}

/// The ALU slot's flag, set by a code that makes none.
fn slotFlag(state: *const State, bundle: []const u32) RunError!bool {
    if (state.wide_read) |taken| return taken == 0;
    return try headFlag(state, bundle[0], bundle[5] >> 14) orelse true;
}

const Dests = struct {
    alu: u32,
    e: u32,
    count: u32,
    p: u32,
    r: u32,
    a: u32,
    a2: u32,
    s: u32,

    fn of(bundle: []const u32) Dests {
        return .{
            .alu = (bundle[0] >> 15) & 0xF,
            .e = (bundle[1] >> 3) & 0xF,
            .count = ((bundle[4] & 7) << 1) | (bundle[3] >> 31),
            .p = (bundle[2] >> 13) & 0xF,
            .r = (bundle[3] >> 19) & 0xF,
            .a = (bundle[2] >> 17) & 0x1F,
            .a2 = (bundle[3] >> 10) & 0x1F,
            .s = (bundle[4] >> 3) & 0xF,
        };
    }
};

/// The words the slots select from.
const Values = struct {
    ten: u32,
    three: u32,
    y: u32,
    x: u32,
    alu: u32 = 0,
    y_store: bool,

    fn of(state: *const State, bundle: []const u32, y_addr: u32, y_store: bool) RunError!Values {
        const w3 = bundle[3];
        const w5 = bundle[5];
        const fn_op = bundle[1] >> 7;
        const r = state.r[(w5 >> 22) & 0xF];
        const x = state.e[(w3 >> 27) & 0xF];
        return .{
            .ten = if ((w5 >> 20) & 1 == 1) try agu10IEval(fn_op, x, r, 0) else agu10qEval(fn_op, x, r, state.counterE((w3 >> 23) & 0xF)),
            .three = three(state, bundle, r),
            .y = if ((w5 >> 21) & 1 == 1 and !y_store) (state.getY(y_addr) orelse 0) & M24 else state.yd & M24,
            .x = state.xd & M24,
            .y_store = y_store,
        };
    }

    fn d(v: Values, state: *const State, bundle: []const u32) RunError!u32 {
        return switch (bundle[5] >> 30) {
            // A bundle that stores Y read back 0x1101 (519): OPEN.
            0 => if (v.y_store) RunError.UnknownForm else v.y,
            1 => (try lowHalf(state, bundle, (bundle[5] >> 9) & 0xF)) & 0xFFFF,
            2 => v.alu & 0xFFFF,
            else => headWord(bundle),
        };
    }
};

/// Y addresses that stop the engine when read (2217, kits 850 and 851); the rest of 0xFAF6 to 0xFFF1 are harmless.
fn hangsRead(addr: u32) bool {
    return switch (addr) {
        0xFFC4, 0xFFC7, 0xFFCB, 0xFFCF, 0xFFD0 => true,
        else => false,
    };
}

fn three(state: *const State, bundle: []const u32, r: u32) u32 {
    const w3 = bundle[3];
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const x = state.readA(w3 & 0x1F);
    if ((bundle[5] >> 8) & 1 == 1 and fn_op >= 21) return stepped8(fn_op, x, r, immediate(bundle));
    const sum = aguXrEval(fn_op, x, r);
    return if (aguWraps(fn_op)) wrapOnce(state, sum, (w3 >> 15) & 0xF) else sum;
}

fn threeFlag(state: *const State, bundle: []const u32) RunError!bool {
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const k = bundle[3] & 0x1F;
    const r = state.r[(bundle[5] >> 22) & 0xF];
    if ((bundle[5] >> 8) & 1 == 1) return aguFlagImm(state, fn_op, k, r, immediate(bundle));
    return aguFlag(state, fn_op, k, r);
}

fn immediate(bundle: []const u32) u32 {
    return ((bundle[5] & 1) << 15) | (bundle[4] >> 17);
}

/// three's fns 21 to 31 with w5[8] (1225, 1842, kit 647).
fn stepped8(fn_op: u32, x: u32, r: u32, i: u32) u32 {
    return switch (fn_op) {
        22 => r,
        23, 24 => x -% r,
        25 => 0,
        else => x -% i,
    } & 0xFFFF;
}

/// A<w3[14:10]>: three plus z or the immediate; fn 16 halves x first, and the fns that already took it add none.
fn secondStep(state: *const State, bundle: []const u32, step: u32) u32 {
    const w3 = bundle[3];
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const imm = (bundle[5] >> 8) & 1 == 1;
    if (fn_op == 21 or (imm and fn_op >= 26)) return step;
    const base = if (fn_op == 16) (state.readA(w3 & 0x1F) & 0xFFFF) >> 1 else step;
    return (base +% if (imm) immediate(bundle) else state.readA((w3 >> 5) & 0x1F)) & 0xFFFF;
}

fn countOf(state: *const State, bundle: []const u32, ten: u32) u32 {
    const w5 = bundle[5];
    if ((w5 >> 20) & 1 == 0) return ten;
    const q = state.counterE((bundle[3] >> 23) & 0xF);
    return agu_zig.countStep((bundle[1] >> 7) & 0xF, q, state.r[(w5 >> 22) & 0xF], ten);
}

/// #h[20:5] (2142).
fn headWord(bundle: []const u32) u32 {
    return (bundle[0] >> 5) & 0xFFFF;
}

/// s<w4[6:3]> by sMux (2198): its half by w5[29:28], its word Y, or X with w5[1].
fn sValue(state: *State, bundle: []const u32, v: Values) RunError!?u32 {
    const w5 = bundle[5];
    const mode: u32 = (bundle[4] >> 11) & 7;
    const by_x = (w5 >> 1) & 1 == 1;
    const takes_y = (mode >= 3 and mode <= 5 and !by_x) or ((mode == 1 or mode == 2) and (w5 >> 28) & 3 == 3);
    if (takes_y and v.y_store) return RunError.UnknownForm;
    if (mode == 0) return @intFromBool(!try slotFlag(state, bundle));
    const half = switch ((w5 >> 28) & 3) {
        1 => v.three,
        2 => v.ten,
        3 => v.y,
        else => headWord(bundle),
    };
    const slot = Slot.ofHead(state, bundle[0], w5 >> 14);
    return sMux(state, mode, slot, state.wide_read, .{ .half = half, .word = if (by_x) v.x else v.y, .imm = headWord(bundle) });
}

/// Jumps to q + sx11(w1[28:18]), two delay slots (329, 394, 679, 680, 682), by w2[31:27], the plain jmp's mode, on
/// p<w5[17:14]>, p0 reading 1 (1337, 1619, 1806, 2126).  p is read before the count writes it, so a loop on its own
/// count sees it one pass late (675).
fn control(state: *State, bundle: []const u32, p_dest: u32) RunError!void {
    const mode = bundle[2] >> 27;
    const k: u32 = (bundle[5] >> 14) & 0xF;
    const go = jumpMode(mode, k == 0 or state.p[k] != 0) orelse return RunError.UnknownForm;
    const always = mode == 1 or mode == 17;
    // 673: a row under mode 12 on p0, which does not jump, hung later beside w4 mode 5: not understood, refused.
    if (mode == 12 and !go.taken and (bundle[4] >> 11) & 7 == 5) return RunError.UnknownForm;
    if (go.arms) state.arm_now = true;
    if (mode & 2 != 0) state.shadow_jr = if (go.taken) .taken else .not_taken;
    if (!go.taken) return;
    const off = @as(i32, @bitCast(((bundle[1] >> 18) & 0x7FF) << 21)) >> 21;
    if (off == 0 and !go.arms and (always or k != p_dest or k == 0)) return RunError.RunawayProgram;
    state.pending_jmp_offset = off;
}

/// The shared multiplier (2191; 156, 185, 254, 603-605, 663, 701, 1860): a = s<w2[4:1]>, b = s<w2[8:5]>, by w1[17:11], with
/// the pair s<{w2[0], w1[31:29]}> : s<xf>.
fn product(state: *const State, bundle: []const u32, xf: u32) RunError!Pair {
    const w1 = bundle[1];
    const w2 = bundle[2];
    return sharedMul(state, &state.s, .of(w1 >> 11), .{ (w2 >> 1) & 0xF, (w2 >> 5) & 0xF, (w2 & 1) << 3 | w1 >> 29, xf }, true);
}

/// s<w2[12:9]> <- the high half; `xf` is the pair's low register.
pub fn productHigh(state: *const State, bundle: []const u32, xf: u32) RunError!?SWrite {
    const dest: u32 = (bundle[2] >> 9) & 0xF;
    return if (dest == 0) null else .{ .dest = dest, .value = (try product(state, bundle, xf)).hi };
}

/// s<w4[10:7]> <- the low half, all 24 bits (663).
pub fn productLowSlot(state: *const State, bundle: []const u32, xf: u32) RunError!?SWrite {
    const dest: u32 = (bundle[4] >> 7) & 0xF;
    return if (dest == 0) null else .{ .dest = dest, .value = try lowHalf(state, bundle, xf) };
}

pub fn lowHalf(state: *const State, bundle: []const u32, xf: u32) RunError!u32 {
    return (try product(state, bundle, xf)).lo;
}

/// The multiply's low half as an R slot reads it (fact 516, 522): (a * b)[15:0], the
/// product doubled first unless w1[17].
pub fn productLow(a: u32, b: u32, w1: u32) u32 {
    const prod: u64 = @bitCast(@as(i64, sx24(a)) * sx24(b));
    const sh: u6 = if ((w1 >> 17) & 1 == 1) 0 else 1;
    return @truncate((prod << sh) & 0xFFFF);
}

test "x03's Y load beside w5[29:28] = 3 is signed in w4 mode 1, unsigned in mode 2 (fact 1844)" {
    for ([_][3]u32{ .{ 0xFFDA, 0xFFFFDA, 0x00FFDA }, .{ 0x8000, 0xFF8000, 0x008000 }, .{ 0x7FFF, 0x007FFF, 0x007FFF } }) |c| {
        for ([_]u32{ 0x01004835, 0x01005035 }, c[1..3]) |w4, want| {
            var state = State{};
            defer state.deinit(testing.allocator);
            state.e[10] = 0x1700;
            try state.putY(testing.allocator, 0x1700, c[0]);
            try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000170, 0x0140A000, 0x57001405, w4, 0x30300100 });
            try testing.expectEqual(want, state.s[6]);
        }
    }
}

test "x03's tap carries a rounded product, an A step and an e sum (facts 1842, 1843)" {
    // Kit 629: s8 <- round(s11 * s8), A2 <- A1 - 2, e6 <- e2 + R1.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x000823;
    state.s[11] = 0x000B23;
    state.e[2] = 0x1020;
    state.r[1] = 0x3001;
    state.setA(1, 0x210);
    state.setA(3, 0x230);
    try executeBundle(testing.allocator, &state, &.{ 0xC0000003, 0x0000A330, 0x05441116, 0x10000001, 0x00042858, 0x00540102 });
    try testing.expectEqual(@as(u32, 1), state.s[8]);
    try testing.expectEqual(@as(u32, 0x20E), state.readA(2));
    try testing.expectEqual(@as(u32, 0x4021), state.e[6]);
}

test "x03's A steps run beside w4 mode 0 with w5[8] (fact 1842)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(10, 0x2A0);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00200000, 0x19460000, 0x0000140A, 0x00800000, 0x00004100 });
    try testing.expectEqual(@as(u32, 0x2A0), state.readA(3));
    try testing.expectEqual(@as(u32, 0x2E0), state.readA(5));
}

test "x03.acp's A0 base right after a head immediate refuses (1206)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const lde = try asm_mod.assembleOne("lde e6, #0x120");
    const acp = try asm_mod.assembleOne("x03.acp A5, A0, e6, #0");
    const acp_y = try asm_mod.assembleOne("x03.acp A5, A0, e6, #1");
    try executeBundle(testing.allocator, &state, lde.slice());
    try executeBundle(testing.allocator, &state, acp_y.slice());
    try executeBundle(testing.allocator, &state, lde.slice());
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, acp.slice()));
    try executeBundle(testing.allocator, &state, (try asm_mod.assembleOne("alu s0, s0, s0, #0")).slice());
    try executeBundle(testing.allocator, &state, acp.slice());
}

/// Kit 648's frame: e<k> 0x1000 + 0x10 k, R<k> 0x3000 + k, A<k> 0x200 + 0x10 k, s<k> 0x100 k + 0x23, Y:[e<k>] 0xA00 + k.
fn kit648(state: *State) !void {
    for (1..16) |i| {
        const k: u32 = @intCast(i);
        state.e[k] = 0x1000 + 0x10 * k;
        state.r[k] = 0x3000 + k;
        state.setA(k, 0x200 + 0x10 * k);
        state.s[k] = 0x100 * k + 0x23;
        try state.putY(testing.allocator, state.e[k], 0xA00 + k);
    }
}

/// An 0x03 word of kit 648: e3 and R1 <- ten or by `w5`, A7 <- three, e2 the count, p3; x = e4 or A4, y = R6, q = e5.
fn word648(fn_ten: u32, fn_three: u32, p_mode: u32, w5: u32) [6]u32 {
    return .{ 5 << 26 | 7 << 15 | 4 << 11 | 3, fn_ten << 7 | 3 << 3, fn_three << 22 | 7 << 17 | 3 << 13, 4 << 27 | 5 << 23 | 1 << 19 | 9 << 10 | 11 << 5 | 4, p_mode << 14 | 1, w5 | 6 << 22 };
}

test "x03's e, R and count slots: ten, and the stepped count with w5[20] (1860, kit 648)" {
    for ([_][3]u32{ .{ 0, 0, 0x1040 }, .{ 1, 0, 0x3006 }, .{ 2, 0, 0x1050 }, .{ 2, 1, 0x1041 }, .{ 4, 0, 0xCFFA }, .{ 4, 1, 0x103F }, .{ 5, 0, 0x1051 }, .{ 5, 1, 0x3005 }, .{ 6, 0, 0x4046 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit648(&state);
        try executeBundle(testing.allocator, &state, &word648(c[0], 5, 1, 1 << 26 | c[1] << 20));
        const count: u32 = if (c[1] == 1) 0x104F else c[2];
        try testing.expectEqual([4]u32{ c[2], c[2], count, @intFromBool(sx16(count) > 0) }, [4]u32{ state.e[3], state.r[1], state.e[2], state.p[3] });
    }
}

test "x03's A slots: three, and three + A<w3[9:5]> (1860, kit 648)" {
    for ([_][2]u32{ .{ 2, 0x3246 }, .{ 4, 0xFDC0 }, .{ 22, 0x3006 }, .{ 26, 0x3006 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit648(&state);
        try executeBundle(testing.allocator, &state, &word648(0, c[0], 0, 2 << 26));
        try testing.expectEqual([3]u32{ c[1], (c[1] + 0x2B0) & 0xFFFF, c[1] }, [3]u32{ state.readA(7), state.readA(9), state.r[1] });
    }
}

test "x03's D, the ALU slot here, goes where w5[5:4] send it; R takes D, ten, three or both (1860, kit 648)" {
    const Row = struct { mux: u32, r: u32, want: [3]u32 };
    for ([_]Row{
        .{ .mux = 0, .r = 0, .want = .{ 0x4046, 0x946, 0x240 } },
        .{ .mux = 1, .r = 0, .want = .{ 0x946, 0x946, 0x240 } },
        .{ .mux = 2, .r = 0, .want = .{ 0x4046, 0x946, 0x946 } },
        .{ .mux = 3, .r = 0, .want = .{ 0x946, 0x946, 0x946 } },
        .{ .mux = 0, .r = 1, .want = .{ 0x4046, 0x4046, 0x240 } },
        .{ .mux = 0, .r = 2, .want = .{ 0x4046, 0x240, 0x240 } },
        .{ .mux = 0, .r = 3, .want = .{ 0x4046, 0x4246, 0x240 } },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit648(&state);
        try executeBundle(testing.allocator, &state, &word648(6, 5, 0, 2 << 30 | c.r << 26 | c.mux << 4));
        try testing.expectEqual(c.want, [3]u32{ state.e[3], state.r[1], state.readA(7) });
        try testing.expectEqual(@as(u32, 0x946), state.s[7]);
    }
}

test "0x03's immediate is #h[20:5], for D and the s slot (2142, kit 648)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    // R1 <- D
    try executeBundle(testing.allocator, &state, &.{ 0x1403A003, 0x00000318, 0x014E0064, 0x20080004, 0, 0xC1800000 });
    try testing.expectEqual(@as(u32, 0x1D00), state.r[1]);
    // s6 by mode 1 and by mode 6
    for ([_]u32{ 0x0830, 0x3030 }) |w4| {
        state.s[6] = 0;
        try executeBundle(testing.allocator, &state, &.{ 0x1403A003, 0x00000302, 0x00800000, 0x20000004, w4, 0x01A00000 });
        try testing.expectEqual(@as(u32, 0x1D00), state.s[6]);
    }
}

test "w4[16:14] picks p: 4 sets it, 7 clears it, 5 and 6 are 1 and 2 (2151, kits 648 and 745)" {
    // The count of e5 into e2, by 1: 0 is not above 0, 5 is.
    for ([_]struct { e5: u16, mux: u32, want: u8 }{
        .{ .e5 = 1, .mux = 4, .want = 1 },
        .{ .e5 = 1, .mux = 5, .want = 0 },
        .{ .e5 = 6, .mux = 5, .want = 1 },
        .{ .e5 = 6, .mux = 7, .want = 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(std.testing.allocator);
        state.e[5] = c.e5;
        state.p[3] = 1 - c.want;
        try execX03(std.testing.allocator, &state, &.{ 0x00000003, 0, 0x01406000, 0x02800000, c.mux << 14 | 1, 0x00100000 });
        try std.testing.expectEqual(c.want, state.p[3]);
    }
}

test "a Y read of one of five addresses stops the engine for good (2217, kits 848 to 851)" {
    const run = @import("run.zig");
    for ([_]struct { at: u16, stops: bool }{
        .{ .at = 0xFFC2, .stops = false }, .{ .at = 0xFFC3, .stops = false }, .{ .at = 0xFFC8, .stops = false },
        .{ .at = 0xFFC9, .stops = false }, .{ .at = 0xFFCD, .stops = false }, .{ .at = 0xFFCE, .stops = false },
        .{ .at = 0xFFC4, .stops = true },  .{ .at = 0xFFC5, .stops = false }, .{ .at = 0xFFC7, .stops = true },
        .{ .at = 0xFFCB, .stops = true },  .{ .at = 0xFFCC, .stops = false }, .{ .at = 0xFFCF, .stops = true },
        .{ .at = 0xFFD0, .stops = true },  .{ .at = 0xFFD1, .stops = false },
    }) |c| for ([_]u32{ 0x00200000, 0 }) |reads| {
        var state = State{};
        defer state.deinit(std.testing.allocator);
        state.e[1] = c.at;
        const prog = [_]u32{ 0x00000003, 0, 0, 0x08000000, 0, reads, 0x40000005, 0x00000017, 0x31308000, 0xA0000000, 0x40000005, 0x40000005 };
        _ = try run.runFrom(std.testing.allocator, &state, &prog, 0, 100);
        const stops = c.stops and reads != 0;
        try std.testing.expectEqual(stops, state.silent_stop);
        try std.testing.expectEqual(!stops, state.halted);
    };
}
