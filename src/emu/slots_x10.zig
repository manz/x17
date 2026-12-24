//! The x10, x12, x14 and x15 bundles: the words measured whole, then the slots their classes select.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const slots_zig = @import("slots.zig");
const byForm = slots_zig.byForm;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const transform_zig = @import("transform.zig");
const y8_1610 = transform_zig.y8_1610;

const x10_zig = @import("x10.zig");
const execAgu10r = x10_zig.execAgu10r;
const execBcc = x10_zig.execBcc;
const execEalu = x10_zig.execEalu;
const execLdi2 = x10_zig.execLdi2;
const execPair = x10_zig.execPair;
const execX10Alu = x10_zig.execX10Alu;
const execXld10 = x10_zig.execXld10;
const execYld10 = x10_zig.execYld10;
const execYstm = x10_zig.execYstm;

const x12_zig = @import("x12.zig");
const execTst = x12_zig.execTst;
const execX12Agu = x12_zig.execX12Agu;
const execX12Aset = x12_zig.execX12Aset;
const tstCond = x12_zig.tstCond;
const tstCondOf = x12_zig.tstCondOf;

const x14_zig = @import("x14.zig");
const execPc14 = x14_zig.execPc14;
const execX14A = x14_zig.execX14A;
const execXst = x14_zig.execXst;
const execYagu = x14_zig.execYagu;
const execYpair = x14_zig.execYpair;
const execYrm = x14_zig.execYrm;
const execYtst = x14_zig.execYtst;
const pc14C3PMeasured = x14_zig.pc14C3PMeasured;

const x15_zig = @import("x15.zig");
const execX15Alu = x15_zig.execX15Alu;
const execX15Pt = x15_zig.execX15Pt;

/// The two-syllable x10 bundles, by the second word's class.
pub fn runX10(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return byForm(gpa, state, bundle);
    if (try x10Words(gpa, state, bundle)) return;
    return switch (bundle[1] >> 29) {
        0b000 => execBcc(gpa, state, bundle),
        0b001 => execLdi2(gpa, state, bundle),
        0b010 => execYstm(gpa, state, bundle),
        0b011 => if ((bundle[1] >> 7) & 1 == 1) execXld10(gpa, state, bundle) else execPair(gpa, state, bundle),
        0b100 => execX10Alu(state, bundle),
        0b101 => execAgu10r(gpa, state, bundle),
        0b110 => execEalu(gpa, state, bundle),
        else => execYld10(gpa, state, bundle),
    };
}

/// The x10 words measured whole; true when the bundle was one.
fn x10Words(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    const head = bundle[0];
    // 1101, 1104: 00000010 a0064240 decrements e2 and writes p1 <- (new e2 > 0, signed
    // 16): 1 -> 0 clears p1, 0 -> 0xFFFF clears it.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000010, 0xA0064240 })) {
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
        return true;
    }
    // 1317 (mk83): 3034c0b0 4ca60008 writes R6 <- 0 and A1 <- 0 and leaves p2 / p3 (the ystm
    // path cleared them and loaded A1 from Y); that Y cell and the old A1 do not feed it.  A Y store beside it is unmeasured.  Only that word.
    // 1372: it also writes its address e<h[8:5]> = e5 <- y + i = R6 + 0x83 (fn h[20:17] = 10,
    // R6 read before its clear; silicon e5 0x13CB -> 0x144E), as 1360's ystm wrote y - i.
    if (wordsEq(bundle[0..2], &.{ 0x3034C0B0, 0x4CA60008 })) {
        state.e[5] = (state.r[6] +% 0x83) & 0xFFFF;
        state.r[6] = 0;
        state.setA(1, 0);
        return true;
    }
    // 1060: 00400010 65660013, any p: e2 <- Y:[e2], s2 <- X:[A12].  Only that word.
    if (wordsEq(bundle[0..2], &.{ 0x00400010, 0x65660013 })) {
        const y: u32 = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        const x: u32 = (state.readX(state.readA(12)) orelse 0) & M24;
        state.e[2] = y;
        state.s[2] = x;
        return true;
    }
    // 1061, 1106: 00144610 401401e0, any p: e3 <- R2 + 0x1E00 (1061's frames
    // seeded R2 = 0x3002, hence 0x4E02 there; e3 itself and R3 do not feed it).  Only that word.
    if (wordsEq(bundle[0..2], &.{ 0x00144610, 0x401401E0 })) {
        state.e[3] = (state.r[2] +% 0x1E00) & 0xFFFF;
        return true;
    }
    // mk65: 42029050 / 42029030 / 42029070 with 60248100 / 60248080 / 60248180 load A<h[29:25]> =
    // A1 <- #h[20:5] (0x1482 / 0x1481 / 0x1483, whatever A1 held) and clear s<S2[8:7]> (s2 / s1 /
    // s3), nothing else.  Only those three words.
    if (wordsEq(bundle[0..2], &.{ 0x42029050, 0x60248100 }) or wordsEq(bundle[0..2], &.{ 0x42029030, 0x60248080 }) or
        wordsEq(bundle[0..2], &.{ 0x42029070, 0x60248180 }))
    {
        state.setA((head >> 25) & 0x1F, (head >> 5) & 0xFFFF);
        state.s[(bundle[1] >> 7) & 3] = 0;
        return true;
    }
    // 1272: two words measured whole, any p: 00200010 60848030 (a class-011 pair) leaves
    // s1 = 0 and e6 = 0; 00000010 a0062220 (class-101 agu10r) leaves e1 = old e1 - 1.
    if (wordsEq(bundle[0..2], &.{ 0x00200010, 0x60848030 })) {
        try execPair(gpa, state, bundle);
        state.s[1] = 0;
        state.e[6] = 0;
        return true;
    }
    // 1320 (mk86): 00400010 a0076560 leaves e11 = old e11 - 1, as
    // 1272's sibling does e1.  Only that word.
    if (wordsEq(bundle[0..2], &.{ 0x00400010, 0xA0076560 })) {
        const e11: u32 = (state.e[11] -% 1) & 0xFFFF;
        try execAgu10r(gpa, state, bundle);
        state.e[11] = e11;
        return true;
    }
    if (wordsEq(bundle[0..2], &.{ 0x00000010, 0xA0062220 })) {
        const e1: u32 = (state.e[1] -% 1) & 0xFFFF;
        try execAgu10r(gpa, state, bundle);
        state.e[1] = e1;
        return true;
    }
    // 1396 (mk173): 80000010 30f87c05 (h[31] set, a class-001 second with S[14] = 1, which ldi2 refuses)
    // jumps to q + 4 * sext14(S[13:0]) + 2 = q - 0xFEA after two slots, with x17's p at 80000010 30f87c05
    // (p_prog only; kit 172 had it miss every other pad too). 966's rule without the + 2; whether the + 2
    // holds for 966's words is OPEN.  Any other effect is OPEN.  Only that word.  1505 (mk357): it also
    // stores s7 to Y:[e8], any p, e8 unmoved (Y:0x904 <- 0x723, the s7 seed): the packet-0 Y:0x13BA <- 1.
    if (wordsEq(bundle[0..2], &.{ 0x80000010, 0x30F87C05 })) {
        state.pending_jmp_offset = (@as(i32, @bitCast(bundle[1] << 18)) >> 18) * 4 + 2;
        try state.putY(gpa, state.e[8], state.s[7] & 0xFFFF);
        return true;
    }
    return false;
}

/// The x12 bundles.
pub fn runX12(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1138, 1140: 40171012 2bad8cd2 copies R8 into s4, e8 and R13 and sets p5.  Both
    // measured R8 were positive; how s takes a negative one is OPEN, so that is refused.
    if (wordsEq(bundle, &.{ 0x40171012, 0x2BAD8CD2 })) {
        const v: u32 = state.r[8] & 0xFFFF;
        if (v & 0x8000 != 0) return RunError.UnknownForm;
        state.s[4] = v;
        state.e[8] = v;
        state.r[13] = v;
        state.p[5] = 1;
        return;
    }
    // 1077: 9ca00012 a0000003 changes no register in any frame; the x12 AGU rule wrote
    // A6 <- 0 for it.  Only that word.
    if (wordsEq(bundle, &.{ 0x9CA00012, 0xA0000003 })) return;
    // 1081: 9c406012 a0000003 A7 <- A7 + R3 (16 bits), not the x12 AGU rule's A6 <- 0.
    // Only that word.
    if (wordsEq(bundle, &.{ 0x9C406012, 0xA0000003 })) {
        state.setA(7, (state.a[7] +% state.r[3]) & 0xFFFF);
        return;
    }
    // 1368: 2bc00012 72080000 (a class-011 second, whose x12 AGU slots all name index 0) runs as
    // tst: it cleared p<S[28:25]> = p9 under cond 30 with A<head[29:26]> = A10 = 0 in a longer
    // program.  618's 2bc000b2 72080001 (same shape) is an AGU: only that word.
    if (wordsEq(bundle, &.{ 0x2BC00012, 0x72080000 })) return execTst(state, bundle);
    if (bundle.len == 2 and bundle[1] & 0xE1F00000 == 0x20000000 and (bundle[1] >> 19) & 1 == 1) {
        return execTst(state, bundle);
    }
    if (bundle.len < 2) return byForm(gpa, state, bundle);
    const s_class: u32 = (bundle[1] >> 29) & 0x7;
    // S class 011 runs as 001 (618).
    if (s_class == 0b001 or s_class == 0b011) {
        // 1521: with S[19] set the bundle is also a tst: p<S[28:25]> <- cond h[25:21] of A<h[29:26]> -
        // S[5:3], A read before the AGU writes (census and kits: 0bcd20b2 23b80068 p1, 0bc000d2 2af80388
        // / 0bc00192 2af80388 / 0bcd20b2 2bb80388 p5, 0bcdb552 36180068 p11, 27c401f2 p1 set under cond
        // 30; 2be00132 24980000 p2, 236c8672 p3, 23a00032 p1 clear under conds 31, 27, 29).
        const tst_p: u32 = if ((bundle[1] >> 19) & 1 == 1) (bundle[1] >> 25) & 0xF else 0;
        const cond = tst_p != 0 and tstCondOf(state, bundle);
        // 1538, 1728: S[20:19] = 10 is a tst too, against R<h[16:13]> in the constant's place, read
        // before the AGU writes.  2ba021f2 24900000 sets p2 = A10 <= R1 (1 in both seed frames, 0 on the
        // first of two sections); 1fa4f332 28100000 p4 = A7 <= R7 (kit 389: 1 for A7 = 0, 1, 5 and 0x8000
        // beside R7 = 0x3007).
        const set_p: u32 = if ((bundle[1] >> 19) & 3 == 2) (bundle[1] >> 25) & 0xF else 0;
        const cond_r = set_p != 0 and tstCond(@intCast((head >> 21) & 0x1F), @truncate(state.readA((head >> 26) & 0xF) -% state.r[(head >> 13) & 0xF]));
        try execX12Agu(gpa, state, bundle);
        if (tst_p != 0) state.p[tst_p] = @intFromBool(cond);
        if (set_p != 0) state.p[set_p] = @intFromBool(cond_r);
        return;
    }
    // S class 111 runs as 101 (fact 551).
    if (s_class == 0b101 or s_class == 0b111) return execX12Aset(gpa, state, bundle);
    return byForm(gpa, state, bundle);
}

/// The x14 bundles.
pub fn runX14(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1482 (mk316): cea294d4 0a400759, c0a294b4 42000043's form, reads no stream bit (getb8 after it: 0x12);
    // A7 <- #0x14A6 and s5 <- e2, p1 .. p15 kept on streams 00 / ff and p all 0 / 1.  The X:[A7] <- s5 store
    // (sign-extended 24) and p0 write are unread: OPEN.
    if (wordsEq(bundle, &.{ 0xCEA294D4, 0x0A400759 })) {
        try state.putX(gpa, state.readA(7), sx16To24(state.s[5] & 0xFFFF));
        state.s[5] = state.e[2];
        state.setA(7, 0x14A6);
        return;
    }
    // 1107, 1809: 3e240c74 db320d2c loads s8 <- Y:[e3] << 8 and sets e6 <- e3 + 1; fact 105's
    // 0xB600 was this load on other seeds.  1107 read the low 16 bits only; the top byte is the
    // twiddle's, without which packet 4's two middle samples are 0.  Only that word.
    if (wordsEq(bundle, &.{ 0x3E240C74, 0xDB320D2C })) {
        state.s[8] = y8_1610(state, state.e[3]);
        state.e[6] = (state.e[3] +% 1) & 0xFFFF;
        return;
    }
    if (bundle.len >= 2 and (bundle[1] >> 25) & 1 == 1) {
        // ypair class 110 admits head[31:29] 0-3 (616); head[31] = 1 leaves the s write undone
        // and the rest is unmeasured: refused.  Class 111 and yagu keep head[31:29] 0 / 2.
        if (bundle[1] >> 29 == 0b110) {
            if (head >> 31 == 1) return RunError.UnknownForm;
            return execYpair(state, bundle);
        }
        // 891: head class 010 with a class-000 second and S[28:25] = 5 is its own A / s form;
        // ytst keeps the rest.
        if (head >> 29 == 0b010 and bundle[1] >> 29 == 0 and (bundle[1] >> 25) & 0xF == 5) return execX14A(gpa, state, bundle);
        if (head & 0xA0000000 == 0) {
            if (bundle[1] >> 29 == 0b100) return execYagu(state, bundle);
            if (bundle[1] >> 30 == 0b11) return execYpair(state, bundle);
        }
    }
    if (bundle.len < 2) return byForm(gpa, state, bundle);
    const s_class: u32 = (bundle[1] >> 29) & 0x7;
    if (s_class == 0b001) return execXst(gpa, state, bundle);
    if (s_class == 0b000) return execYtst(gpa, state, bundle);
    if (s_class == 0b101) return execYrm(gpa, state, bundle);
    if (s_class == 0b010) return execPc14(gpa, state, bundle);
    // 1251: 26a08694 9203a100 (class-100 second) writes s<h[24:21]> = s5 <- R<S[16:13]> = R13,
    // 16 bits, zero-extended; nothing else.  Only that word.
    if (wordsEq(bundle[0..2], &.{ 0x26A08694, 0x9203A100 })) {
        state.s[5] = state.r[13] & 0xFFFF;
        return;
    }
    // 486: a class-011 second with S[28:27] = 10 writes the immediate unconditionally.
    if (s_class == 0b011 and (bundle[1] >> 27) & 3 == 2 and pc14C3PMeasured(bundle)) return execPc14(gpa, state, bundle);
    return byForm(gpa, state, bundle);
}

/// The x15 bundles.
pub fn runX15(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1801 (1072, ck167): 078081d5 c40aa800 is s1 <- |s1|, e5 <- e5 - 1, p2 <- (new e5 > 0), the scan
    // loop's count one ahead of its loads (silicon leaves with e5 = -1 after 0x400 of them).  1072
    // read it as an endless hardware loop: alone it never comes back (kit 614 too), which this does not
    // explain; run whole, the scan leaves every register as here (kit 614, 1 to 7 words).  Only that word.
    if (wordsEq(bundle, &.{ 0x078081D5, 0xC40AA800 })) {
        state.s[1] = @abs(sx24(state.s[1])) & M24;
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[2] = @intFromBool(sx16(state.e[5]) > 0);
        return;
    }
    // 1116: 9c05d7f5 300003e0, the x15Pt form under lut 3 with S[7] = 1: p8 <- NOT p12
    // (p<S[6:3]>; the other source is p0), whatever p8 held; no other p moves.  The e1 <-
    // #h[20:5] write is 860's.  Only that word.
    if (wordsEq(bundle, &.{ 0x9C05D7F5, 0x300003E0 })) {
        state.e[1] = (head >> 5) & 0xFFFF;
        state.p[8] = 1 - state.p[12];
        return;
    }
    if (bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        if (s_class == 0b101) return execX15Alu(gpa, state, bundle);
        if (s_class == 0b001) return execX15Pt(gpa, state, bundle);
    }
    return byForm(gpa, state, bundle);
}

test "00400010 65660013 loads e2 through itself from Y and s2 from X:[A12] (fact 1060)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.a[12] = 0x777;
    try state.putY(testing.allocator, 0x1020, 0x6677);
    try state.putX(testing.allocator, 0x777, 0x31A);
    try executeBundle(testing.allocator, &state, &.{ 0x00400010, 0x65660013 });
    try testing.expectEqual(@as(u32, 0x6677), state.e[2]);
    try testing.expectEqual(@as(u32, 0x31A), state.s[2]);
}

test "00144610 401401e0 sets e3 to R2 + 0x1E00 (facts 1061, 1106)" {
    for ([_][2]u32{ .{ 0x3002, 0x4E02 }, .{ 0, 0x1E00 }, .{ 5, 0x1E05 }, .{ 0x1234, 0x3034 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1E12;
        state.r[2] = c[0];
        state.r[3] = 7;
        try executeBundle(testing.allocator, &state, &.{ 0x00144610, 0x401401E0 });
        try testing.expectEqual(c[1], state.e[3]);
    }
}

test "cea294d4 0a400759 reads no stream bit: A7 <- 0x14A6, s5 <- e2, p kept (1482, mk316)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.stream_on = true;
    try state.queueStream(testing.allocator, &.{0xFF});
    state.e[2] = 0x1020;
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0xCEA294D4, 0x0A400759 });
    try testing.expectEqual(@as(u32, 0x14A6), state.a[7]);
    try testing.expectEqual(@as(u32, 0x1020), state.s[5]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(usize, 0), state.stream_bit);
}

test "9c05d7f5 sets p8 to NOT p12 (fact 1116)" {
    for ([_][3]u8{ .{ 0, 0, 1 }, .{ 0, 1, 1 }, .{ 1, 0, 0 }, .{ 1, 1, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[12] = c[0];
        state.p[8] = c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x9C05D7F5, 0x300003E0 });
        try testing.expectEqual(c[2], state.p[8]);
        try testing.expectEqual(@as(u32, 0x2EBF), state.e[1]);
    }
}

test "the headroom scan keeps the peak, and 449a416d tells which pass scans (facts 1799 - 1801)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[1] = 0xFFFD00;
    state.e[5] = 2;
    try executeBundle(gpa, &state, &.{ 0x078081D5, 0xC40AA800 });
    try testing.expectEqual(@as(u32, 0x300), state.s[1]);
    try testing.expectEqual(@as(u32, 1), state.e[5]);
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    state.s[5] = 0x200;
    state.setA(3, 0x100);
    try state.putX(gpa, 0x100, 0x123);
    try executeBundle(gpa, &state, &.{ 0x8E82AD57, 0x7802A021, 0xC2054540 });
    try testing.expectEqual(@as(u32, 0x300), state.s[5]);
    try testing.expectEqual(@as(u32, 0x123), state.s[1]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
    try executeBundle(gpa, &state, &.{0xC682AD45});
    try testing.expectEqual(@as(u32, 0x300), state.s[5]);
    state.s[8] = 1;
    for ([_]u32{ 0, 1 }) |s3| {
        state.s[3] = s3;
        try executeBundle(gpa, &state, &.{0x449A416D});
        try testing.expectEqual(@as(u8, @intCast(1 - s3)), state.p[1]);
    }
}

test "3e240c74 loads s8 from Y:[e3] << 8 and sets e6 to e3 + 1 (facts 1107, 1809)" {
    for ([_][2]u32{ .{ 0x1234, 0x123400 }, .{ 0x4321, 0x432100 }, .{ 0x7FFF, 0x7FFF00 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1E12;
        state.s[8] = 0x823;
        try state.putY(testing.allocator, 0x1E12, c[0]);
        try executeBundle(testing.allocator, &state, &.{ 0x3E240C74, 0xDB320D2C });
        try testing.expectEqual(c[1], state.s[8]);
        try testing.expectEqual(@as(u32, 0x1E13), state.e[6]);
        try testing.expectEqual(@as(u32, 0x1E12), state.e[3]);
    }
}

test "9ca00012 changes no register (fact 1077)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[6] = 0x260;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &.{ 0x9CA00012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x260), state.a[6]);
    try testing.expectEqual(@as(u32, 0x323), state.s[3]);
}

test "9c406012 adds R3 into A7 and 0680000e halves s2 (facts 1081, 1082)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[6] = 0x260;
    state.a[7] = 0x270;
    state.r[3] = 0x3003;
    state.s[2] = 0x223;
    state.s[4] = 0x423;
    try executeBundle(testing.allocator, &state, &.{ 0x9C406012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x3273), state.a[7]);
    try testing.expectEqual(@as(u32, 0x260), state.a[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x0680000E, 0x20156200 });
    try testing.expectEqual(@as(u32, 0x111), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
}

test "00000010 a0064240 decrements e2 and sets p1 to the new e2 > 0 (facts 1101, 1104)" {
    for ([_]struct { e2: u32, p1: u8, e2_new: u32, p1_new: u8 }{
        .{ .e2 = 7, .p1 = 1, .e2_new = 6, .p1_new = 1 },
        .{ .e2 = 7, .p1 = 0, .e2_new = 6, .p1_new = 1 },
        .{ .e2 = 1, .p1 = 1, .e2_new = 0, .p1_new = 0 },
        .{ .e2 = 0, .p1 = 0, .e2_new = 0xFFFF, .p1_new = 0 },
        .{ .e2 = 0x88, .p1 = 0, .e2_new = 0x87, .p1_new = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[2] = c.e2;
        state.p[1] = c.p1;
        state.e[3] = 0x55;
        try executeBundle(testing.allocator, &state, &.{ 0x00000010, 0xA0064240 });
        try testing.expectEqual(c.e2_new, state.e[2]);
        try testing.expectEqual(c.p1_new, state.p[1]);
        try testing.expectEqual(@as(u32, 0x55), state.e[3]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "the flag saves: s<k> goes to Y:[e1] and takes !p<m> (facts 1674, 1678, 1792)" {
    const gpa = testing.allocator;
    const Case = struct { w: [2]u32, s: usize, p: usize };
    for ([_]Case{
        .{ .w = .{ 0x9C45D175, 0x20438C00 }, .s = 2, .p = 1 },
        .{ .w = .{ 0x9C85D7D5, 0x20839400 }, .s = 4, .p = 2 },
        .{ .w = .{ 0x9CA5D6F5, 0x20A38C00 }, .s = 5, .p = 1 },
        .{ .w = .{ 0x9DE5D595, 0x21E39C00 }, .s = 15, .p = 3 },
        .{ .w = .{ 0x9DE5D535, 0x21E3AC00 }, .s = 15, .p = 5 },
    }) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[1] = 0x2A80;
        state.s[c.s] = 0x1234;
        @memset(&state.p, 1 - p);
        state.p[c.p] = p;
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(@as(?u32, 0x1234), state.getY(0x2A80));
        try testing.expectEqual(@as(u32, 1 - p), state.s[c.s]);
    };
}

test "0045d0b9 48010008 .. saves the flag 9c45d175 20438c00 took (fact 1794)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[1] = 0x2E87;
    state.p[1] = 0;
    state.setA(2, 0x1450);
    try executeBundle(gpa, &state, &.{ 0x9C45D175, 0x20438C00 });
    try executeBundle(gpa, &state, &.{ 0x0045D0B9, 0x48010008, 0x00004202, 0x62510000 });
    try testing.expectEqual(@as(?u32, 1), state.getY(0x2E8B));
    try testing.expectEqual(@as(u32, 0x1450), state.s[2]);
    try testing.expectEqual(@as(u32, 0x2E85), state.e[1]);
}
