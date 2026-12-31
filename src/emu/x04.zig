//! Low5 0x04: 0x03's slots with the head's 16-bit immediate and R index.

const std = @import("std");

const agu_zig = @import("agu.zig");
const agu10IEval = agu_zig.agu10IEval;
const agu10qIEval = agu_zig.agu10qIEval;
const aguFlag = agu_zig.aguFlag;
const aguWraps = agu_zig.aguWraps;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const alu_slot_zig = @import("alu_slot.zig");
const Slot = alu_slot_zig.Slot;
const sReg = alu_slot_zig.sReg;
const other_zig = @import("alu_other.zig");

const flags_zig = @import("flags.zig");
const aluFlag = @import("alu_flag.zig").aluFlag;
const pReads = flags_zig.pReads;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const jumpMode = @import("scalar.zig").jumpMode;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const x00_zig = @import("x00.zig");

const x03_zig = @import("x03.zig");
const SWrite = @import("x03.zig").SWrite;

/// 1856 (kit 643, one bit at a time), every slot reading before any writes:
///   ten = fn w1[10:7] of e<w3[30:27]>, R<h[30:27]> and #h[26:11]: AGU10 with w5[24], else AGU10Q (kit 646), q =
///     e<w3[26:23]> (index INFERRED: it was 0)
///   three = aguXrEval[w2[26:22]](A<w3[4:0]>, R<h[30:27]>), fns 6 to 11 modulo R<w3[18:15]>
///   D by w5[31:30]: 0 Y:[e<w3[30:27]>] with w5[25], else yd; 1 the product's low half; 2 the ALU slot
///   e<{w1[2:0], h[31]}> <- D with w5[17], else ten
///   e<{w4[2:0], w3[31]}> <- the count, e<w3[26:23]> - 1 with w5[24], else ten
///   p<w2[16:13]> <- by w4[15:14]: 0 the ALU slot's flag, 1 the count > 0 (signed); 2 D even and 3 three's compare are 0x03's
///     (1860), INFERRED
///   R<w3[22:19]> <- by w5[27:26]: 0 D, 1 ten, 2 three, 3 ten | three
///   A<w2[21:17]> <- D with w5[18], else three; A<w3[14:10]> <- three + A<w3[9:5]>
///   s<w4[6:3]> <- by w4[13:11]: 1 / 2 the word of w5[29:28] (1 three, 2 ten, 3 D) signed / not, 5 X:[A<w4[21:17]>]
///   s<{w5[1:0], w4[31:30]}> <- the ALU slot; s<w2[12:9]>, s<w4[10:7]> <- 0x03's products, X's low s<w5[12:9]>
///     (1928, as on 0x03)
///   X:[A<w4[21:17]>] <- s<{w2[0], w1[31:29]}> with w5[23:22] = 3
///   Y:[e<w3[30:27]>] <- s<w5[12:9]> with w5[25] and w5[13], as on 0x03 (1914, kit 675)
///   control w2[31:27], 0x00's codes
pub fn execX04Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const y: u32 = state.r[(h >> 27) & 0xF];
    const alu = (try aluSlot(state, bundle)) orelse return;
    const v = Values{
        .ten = tenOf(state, bundle, y),
        .three = three(state, w2, w3, y),
        .d = dValue(state, bundle, alu),
    };
    const c_dest: u32 = ((w4 & 7) << 1) | (w3 >> 31);
    const count = try countOf(state, bundle, c_dest, v);
    const pd: u32 = (w2 >> 13) & 0xF;
    const flag: bool = pd != 0 and switch ((w4 >> 14) & 3) {
        0 => try slotFlag(state, bundle, alu),
        1 => sx16(count) > 0,
        2 => (try v.d) & 1 == 0,
        else => aguFlag(state, (w2 >> 22) & 0x1F, w3 & 0x1F, y),
    };

    const e_dest: u32 = ((w1 & 7) << 1) | (h >> 31);
    const e_val = try sentTo(e_dest, if ((w5 >> 17) & 1 == 1) v.d else v.ten);
    const r_dest: u32 = (w3 >> 19) & 0xF;
    const r_val = try v.or0(r_dest, switch ((w5 >> 26) & 3) {
        0 => v.d,
        1 => v.ten,
        2 => v.three,
        else => (try v.ten) | v.three,
    });
    const a_dest: u32 = (w2 >> 17) & 0x1F;
    const by_d = (w5 >> 18) & 1 == 1;
    const a_val: ?u32 = if (!by_d) v.three else if (a_dest != 0) try v.d else v.d catch null;
    const a2_dest: u32 = (w3 >> 10) & 0x1F;
    const a2_val = (v.three +% state.readA((w3 >> 5) & 0x1F)) & 0xFFFF;
    const s_dest: u32 = (w4 >> 3) & 0xF;
    const s_val: u32 = if (s_dest == 0) 0 else try sValue(state, bundle, v, alu) orelse return;
    // 2145: w5[19] and w5[16] give the high half's slot and the ALU's the X word, as w5[20] does the low half's.
    const hi: ?SWrite = if ((w5 >> 19) & 1 == 1) .{ .dest = (w2 >> 9) & 0xF, .value = xWord(state, bundle) } else try x03_zig.productHigh(state, bundle, (w5 >> 9) & 0xF);
    // 1957: with an X read, w5[20] gives the low half's slot the X word, as on 0x02.
    const lo_x = (w5 >> 20) & 1 == 1 and (w4 >> 7) & 0xF != 0;
    const lo: ?SWrite = if (lo_x)
        .{ .dest = (w4 >> 7) & 0xF, .value = xWord(state, bundle) }
    else
        try x03_zig.productLowSlot(state, bundle, (w5 >> 9) & 0xF);

    const alu_s = if ((w5 >> 16) & 1 == 1 and aluDest(bundle) != 0) xWord(state, bundle) else alu;
    const y_word = state.s[(w5 >> 9) & 0xF] & M24;

    try control(state, bundle);
    if (yStore(w5)) try state.putY(gpa, state.e[(w3 >> 27) & 0xF], try yData(state, (w5 >> 9) & 0xF, y_word));
    if ((w5 >> 22) & 3 == 3)
        try state.putX(gpa, state.xAddr((w4 >> 17) & 0x1F), state.s[((w2 & 1) << 3) | (w1 >> 29)] & M24);
    state.setE(e_dest, e_val);
    state.setE(c_dest, count);
    if (pd != 0) state.p[pd] = @intFromBool(flag);
    state.setR(r_dest, r_val);
    state.sendTwoA(a_dest, a_val, a2_dest, a2_val);
    state.setS(s_dest, s_val);
    if (hi) |w| state.setS(w.dest, w.value);
    if (lo) |w| state.setS(w.dest, w.value);
    state.setS(aluDest(bundle), alu_s);
}

fn yStore(w5: u32) bool {
    return (w5 >> 25) & 1 == 1 and (w5 >> 13) & 1 == 1;
}

/// The words the e, R, A and s slots select from; one that has no value here fails only the slot that takes it.
const Values = struct {
    ten: RunError!u32,
    three: u32,
    d: RunError!u32,

    fn or0(_: Values, dest: u32, v: RunError!u32) RunError!u32 {
        return if (dest == 0) 0 else v;
    }
};

fn tenOf(state: *const State, bundle: []const u32, y: u32) RunError!u32 {
    const w3 = bundle[3];
    const fn_op: u32 = (bundle[1] >> 7) & 0xF;
    const x: u32 = state.e[(w3 >> 27) & 0xF];
    const i: u32 = (bundle[0] >> 11) & 0xFFFF;
    if ((bundle[5] >> 24) & 1 == 1) return agu10IEval(fn_op, x, y, i);
    return agu10qIEval(fn_op, x, y, state.counterE((w3 >> 23) & 0xF), i);
}

/// e<w3[26:23]> - 1 with w5[24], else ten, whose fn 12 gives y - (q - 1) here (1957, kit 687).
fn countOf(state: *const State, bundle: []const u32, dest: u32, v: Values) RunError!u32 {
    if ((bundle[5] >> 24) & 1 == 1) return state.countDown((bundle[3] >> 23) & 0xF);
    const ten = try sentTo(dest, v.ten);
    // 2131: fns 12 to 15 add #h[26:11] here, as on 0x17 (2098) and 0x19.
    return if ((bundle[1] >> 7) & 0xF >= 12) (ten +% (bundle[0] >> 11)) & 0xFFFF else ten;
}

fn three(state: *const State, w2: u32, w3: u32, y: u32) u32 {
    const fn_op: u32 = (w2 >> 22) & 0x1F;
    const sum = aguXrEval(fn_op, state.readA(w3 & 0x1F), y);
    return if (aguWraps(fn_op)) wrapOnce(state, sum, (w3 >> 15) & 0xF) else sum;
}

fn dValue(state: *State, bundle: []const u32, alu: u32) RunError!u32 {
    const w5 = bundle[5];
    // 522: beside a mode other than 4, w5[30] left the Y read; on 0x03 (kit 648) mode 0 gives 0.
    const product = w5 >> 30 == 1 and (bundle[1] >> 11) & 7 == 4;
    if (product) return (try x03_zig.lowHalf(state, bundle, (w5 >> 9) & 0xF)) & 0xFFFF;
    return switch (w5 >> 30) {
        0, 1 => yWord(state, bundle),
        2 => alu & 0xFFFF,
        else => RunError.UnknownForm,
    };
}

/// Y:[e<w3[30:27]>] with w5[25], else yd.
fn yWord(state: *State, bundle: []const u32) u32 {
    const w5 = bundle[5];
    if ((w5 >> 25) & 1 == 0 or yStore(w5)) return state.yd & M24;
    return state.loadY(state.e[(bundle[3] >> 27) & 0xF]) & 0xFFFF;
}

/// X:[A<w4[21:17]>] with w5[23:22] = 01, else the last X word read.
fn xWord(state: *State, bundle: []const u32) u32 {
    if ((bundle[5] >> 22) & 3 != 1) return state.xd & M24;
    return (state.readX(state.xAddr((bundle[4] >> 17) & 0x1F)) orelse 0) & M24;
}

fn sValue(state: *State, bundle: []const u32, v: Values, alu: u32) RunError!?u32 {
    const w4 = bundle[4];
    const w5 = bundle[5];
    const mode: u32 = (w4 >> 11) & 7;
    const by_x = (w5 >> 14) & 1 == 1;
    switch (mode) {
        0 => return @intFromBool(!try slotFlag(state, bundle, alu)),
        1, 2 => {
            const word = switch ((w5 >> 28) & 3) {
                1 => v.three,
                2 => try v.ten,
                // 1957: the Y word, whatever D is.
                3 => yWord(state, bundle),
                else => (bundle[0] >> 5) & 0xFFFF, // 2198
            };
            return if (mode == 1) sx16To24(word) else word;
        },
        3 => return ((if (by_x) xWord(state, bundle) else try v.d) << 8) & M24,
        4 => return ((if (by_x) xWord(state, bundle) else try v.d) & 0xFFFF) << 7,
        5 => return if (by_x) xWord(state, bundle) else yWord(state, bundle),
        6 => return (bundle[0] >> 5) & 0xFFFF,
        else => {
            const slot = commonSlot(state, bundle);
            return if (slot.streams()) other_zig.besideStream(slot) else other_zig.otherHalf(slot, state);
        },
    }
}

/// The ALU slot's flag on code 0x0E and the comparing codes (1953; the p operands as 0x03's, INFERRED).
fn slotFlag(state: *const State, bundle: []const u32, alu: ?u32) RunError!bool {
    const w4 = bundle[4];
    const w5 = bundle[5];
    const code = (bundle[0] >> 5) & 0x3F;
    const n = (w5 >> 2) & 0xF;
    if (code == 0x0E and n < 9 and n != 7 and (bundle[1] >> 3) & 0xF != 0) return RunError.UnknownForm;
    const s = [2]u32{ state.s[(w4 >> 22) & 0xF], state.s[(w4 >> 26) & 0xF] };
    if (code == 0x20) return if (alu) |v| v & 1 == 0 else true; // 2172
    return aluFlag(code, (w5 >> 6) & 7, n, s, .{ true, pReads(state, bundle[1] >> 3) }) orelse true;
}

fn aluDest(bundle: []const u32) u32 {
    return ((bundle[5] & 3) << 2) | (bundle[4] >> 30);
}

/// The ALU slot: head[10:5] of a = s<w4[25:22]>, b = s<w4[29:26]>, m = w5[8:6], # = w5[5:2], steered by the
/// jump's p<w1[6:3]> (1957); 0x20 reads # + 1 stream bits (1354).
/// Null waits for the stream.  Only what a slot takes is worked out.
fn aluSlot(state: *State, bundle: []const u32) RunError!?u32 {
    const used = aluDest(bundle) != 0 or bundle[5] >> 30 == 2;
    const taken = try commonSlot(state, bundle).once(state, used) orelse return null;
    return taken orelse 0;
}

fn commonSlot(state: *const State, bundle: []const u32) Slot {
    const w4 = bundle[4];
    const w5 = bundle[5];
    return .{
        .code = (bundle[0] >> 5) & 0x3F,
        .m = (w5 >> 6) & 7,
        .n = (w5 >> 2) & 0xF,
        .s = .{ sReg(state, (w4 >> 22) & 0xF), sReg(state, (w4 >> 26) & 0xF) },
        .p = .{ true, pReads(state, bundle[1] >> 3) },
    };
}

/// w2[31:27], the plain jmp's mode (1534, 2012, 2126), on p<w1[6:3]>: to q + sx11(w1[28:18]), two delay slots.
fn control(state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const k: u32 = (w1 >> 3) & 0xF;
    const set = k == 0 or state.p[k] != 0;
    const go = jumpMode(bundle[2] >> 27, set) orelse return RunError.UnknownForm;
    if (go.arms) state.arm_now = true;
    if (go.taken) state.pending_jmp_offset = @as(i32, @bitCast(((w1 >> 18) & 0x7FF) << 21)) >> 21;
}

test "x04's slots by field (1856, kit 643)" {
    const testing = std.testing;
    const base = [6]u32{ 0x08080004, 0x00000500, 0x00140001, 0x0008000A, 0x00140850, 0x25C00000 };
    const Reg = enum { s, e, r, a, p };
    const Row = struct { i: usize = 0, bit: u5 = 0, f: Reg, k: u32, v: u32 };
    for ([_]Row{
        .{ .f = .s, .k = 10, .v = 0x3101 },
        .{ .f = .r, .k = 1, .v = 0x3101 },
        .{ .f = .a, .k = 10, .v = 0x2A1 },
        .{ .i = 0, .bit = 26, .f = .s, .k = 10, .v = 0xFFB101 },
        .{ .i = 0, .bit = 28, .f = .r, .k = 1, .v = 0x3103 },
        .{ .i = 1, .bit = 0, .f = .e, .k = 2, .v = 0x3101 },
        .{ .i = 1, .bit = 7, .f = .r, .k = 1, .v = 0x2F01 },
        .{ .i = 2, .bit = 9, .f = .s, .k = 1, .v = 0 },
        .{ .i = 2, .bit = 14, .f = .p, .k = 2, .v = 1 },
        .{ .i = 2, .bit = 22, .f = .a, .k = 10, .v = 0x29F },
        .{ .i = 2, .bit = 23, .f = .a, .k = 10, .v = 0x32A1 },
        .{ .i = 3, .bit = 11, .f = .a, .k = 2, .v = 0x2A1 },
        .{ .i = 4, .bit = 0, .f = .e, .k = 2, .v = 0xFFFF },
        .{ .i = 4, .bit = 31, .f = .s, .k = 2, .v = 0 },
        .{ .i = 5, .bit = 18, .f = .a, .k = 10, .v = 0 },
        .{ .i = 5, .bit = 26, .f = .r, .k = 1, .v = 0 },
        .{ .i = 5, .bit = 27, .f = .r, .k = 1, .v = 0x33A1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| {
            const n: u32 = @intCast(k);
            state.r[k] = 0x3000 + n;
            state.e[k] = 0x1000 + 0x10 * n;
            state.setA(k, 0x200 + 0x10 * n);
            state.s[k] = 0x100 * n + 0x23;
        }
        var w = base;
        if (c.i != 0 or c.bit != 0) w[c.i] ^= @as(u32, 1) << c.bit;
        try execX04Agu(testing.allocator, &state, &w);
        const got: u32 = switch (c.f) {
            .s => state.s[c.k],
            .e => state.e[c.k],
            .r => state.r[c.k],
            .a => state.readA(c.k),
            .p => state.p[c.k],
        };
        try testing.expectEqual(c.v, got);
    }
}

test "x04's count slot adds the immediate under fns 12 to 15 (2131, kits 687, 696)" {
    for ([_]struct { h: u32, w1: u32, want: u32 }{
        .{ .h = 0x08C28004, .w1 = 0x3FD1A780, .want = 0x2960 }, // R1 - 1 + 0x1850
        .{ .h = 0x08000804, .w1 = 0x00000600, .want = 0x1112 }, // R1 + 1
    }) |c| {
        var state = State{};
        defer state.deinit(std.testing.allocator);
        state.r[1] = 0x1111;
        state.e[8] = 0x900;
        try execX04Agu(std.testing.allocator, &state, &.{ c.h, c.w1, 0, 0x40000000, 5, 0 });
        try std.testing.expectEqual(c.want, state.e[10]);
    }
}

test "x04 stores s<w5[12:9]> at Y:[e<w3[30:27]>] (1914, kit 675)" {
    var state = State{};
    defer state.deinit(std.testing.allocator);
    state.e[15] = 0x10F0;
    state.s[2] = 0x20223;
    try execX04Agu(std.testing.allocator, &state, &.{ 0xB8869004, 0x00000507, 0x01400000, 0x78400005, 0x00000810, 0x1B002400 });
    try std.testing.expectEqual(@as(?u32, 0x223), state.getY(0x10F0));
}

test "x04's ten with w5[24] = 0 is AGU10Q (1856, kit 646)" {
    const testing = std.testing;
    for ([16]u32{ 0, 0x3001, 0, 0, 0xCFFF, 1, 0x3001, 0xCFFF, 0x100, 0, 0x3101, 0x2F01, 0x3001, 0xCFFF, 0x3002, 0x3000 }, 0..) |want, op| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[1] = 0x3001;
        try execX04Agu(testing.allocator, &state, &.{ 0x08080004, @as(u32, @intCast(op)) << 7, 0x00140001, 0x0008000A, 0x00140850, 0x24C00000 });
        try testing.expectEqual(want, state.r[1]);
    }
}

test "a product slot adds the pair s2:s4 and rounds, its low half s<w5[12:9]> (1928)" {
    var state = State{};
    defer state.deinit(std.testing.allocator);
    state.s[2] = 0xFE919E;
    state.s[4] = 0xDCC800;
    state.s[3] = 0x5800;
    try execX04Agu(std.testing.allocator, &state, &.{ 0x10003004, 0x4000ED00, 0x015204E6, 0x00180006, 0x00000000, 0x05000800 });
    try std.testing.expectEqual(@as(u32, 0xFE919F), state.s[2]);
}
