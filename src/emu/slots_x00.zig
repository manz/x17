//! The x00 to x04 bundles: the words measured whole, then the slots each word field selects.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguXrEval = agu_zig.aguXrEval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const wordsEq = num_zig.wordsEq;

const slots_zig = @import("slots.zig");
const byForm = slots_zig.byForm;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const transform_zig = @import("transform.zig");
const hi1748 = transform_zig.hi1748;
const mul1748 = transform_zig.mul1748;
const pair1748 = transform_zig.pair1748;
const put1748 = transform_zig.put1748;
const rev1758 = transform_zig.rev1758;
const shift1757 = transform_zig.shift1757;
const y8_1610 = transform_zig.y8_1610;

const x00_zig = @import("x00.zig");
const execX00 = x00_zig.execX00;

const x02_zig = @import("x02.zig");
const execX02Mode = x02_zig.execX02Mode;
const x02Common = x02_zig.x02Common;
const x02YSide = x02_zig.x02YSide;

const x03_zig = @import("x03.zig");
const execX03 = x03_zig.execX03;

const x04_zig = @import("x04.zig");
const execX04Agu = x04_zig.execX04Agu;

/// The x00 and x01 bundles.
pub fn runX00(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    // 1138, 1140: the 7-syllable word below clears s4, s6, s7, A4 and R9, writes e2 <- e3 - 1 and
    // sets p9, on both seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 })) {
        state.e[2] = (state.e[3] -% 1) & 0xFFFF;
        state.s[4] = 0;
        state.s[6] = 0;
        state.s[7] = 0;
        state.setA(4, 0);
        state.r[9] = 0;
        state.p[9] = 1;
        return;
    }
    // 1142, 1143: the x00 bundle below jumps to q + 0x6EF on p3 (relative: W 0x2000 and 0x2100;
    // only p3 of p1..p8 alone takes it; delay slots unmeasured, fact 94's two); clears s1, s4,
    // s6 and e6; s8 <- low 16 bits of s7 * s8 and s7 <- bits 31:24 of it (both seed sets
    // positive); p1 <- 1, p8 <- 0.  1145: R8 and e1 <- Y:[0] (the R slot's index-0 read, 516;
    // 3 and 0x5A5B stored just before were read back).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 })) {
        const y0: u32 = (state.getY(0) orelse 0) & 0xFFFF;
        const a: u64 = state.s[7] & M24;
        const b: u64 = state.s[8] & M24;
        if (a & 0x800000 != 0 or b & 0x800000 != 0) return RunError.UnknownForm;
        const prod: u64 = a * b;
        if (state.p[3] != 0) state.pending_jmp_offset = 0x6EF;
        state.s[1] = 0;
        state.s[4] = 0;
        state.s[6] = 0;
        state.e[6] = 0;
        state.s[8] = @intCast(prod & 0xFFFF);
        state.s[7] = @intCast((prod >> 24) & 0xFF);
        state.e[1] = y0;
        state.r[8] = y0;
        state.p[1] = 1;
        state.p[8] = 0;
        return;
    }
    // 0x01's head[31] is inert and head[30:27] is its R slot's y index (fact 320).
    if (bundle.len == 7) {
        try execX00(gpa, state, bundle);
        // 1223: the x01 words with w3 = 0x000280A0, w4 = 0x00040002 (norm, selneg) also step
        // A5 by 2 (0x7FFE -> 0x8000, no wrap).  Which syllable does it is not isolated.
        if (bundle[0] & 0x1F == 0x01 and bundle[3] == 0x000280A0 and bundle[4] == 0x00040002) state.setA(5, state.readA(5) +% 2);
        return;
    }
    return byForm(gpa, state, bundle);
}

/// The x02 bundles.
pub fn runX02(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 6) return byForm(gpa, state, bundle);
    if (try x02Slots(gpa, state, bundle)) return;
    // 1056: 00000002 40000110 03060000 100309a3 000a1808 00001e00, any p:
    // s1 <- Y:[e2] << 8 and e2 += 1, A3 += 1, A2 <- A13 + rev(the new A3) (1758).  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x00000002, 0x40000110, 0x03060000, 0x100309A3, 0x000A1808, 0x00001E00 })) {
        const e2: u32 = state.e[2];
        const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
        state.s[1] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.setA(2, (rev1758(a3, state.r[6]) +% state.a[13]) & 0xFFFF);
        state.setA(3, a3);
        return;
    }
    // 1055: 000000e2 00000110 04402001 13033da3 88d85843 00001e80, any p:
    // s8 <- Y:[e2] << 8 and e2 += 1, s2 <- s2 >> s3 (1757), e6 <- e6 - 1, A15 <- A13 + rev(A3)
    // (1758: kits 598, 601: A3's low R6 bits reversed, the rest kept), operands
    // read first; p1 <- (new e6 > 0, signed 16 bits) (1063).  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 })) {
        const e2: u32 = state.e[2];
        const a15: u32 = (rev1758(state.readA(3), state.r[6]) +% state.readA(13)) & 0xFFFF;
        state.s[8] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.s[2] = shift1757(state.s[2], state.s[3]);
        const e6: u32 = (state.e[6] -% 1) & 0xFFFF;
        state.e[6] = e6;
        state.setA(15, a15);
        state.p[1] = @intFromBool(sx16(e6) > 0);
        return;
    }
    return byForm(gpa, state, bundle);
}

/// An x02 bundle's common slots and its mode's; true when a mode took it.
fn x02Slots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    const head = bundle[0];
    // The X store and the immediate/yd R source (fact 513) latch before the mode's
    // slots write and land after them.
    const y_side: u32 = x02YSide(state, bundle) & 0xFFFF;
    const common = try x02Common(state, bundle);
    const handled = try execX02Mode(gpa, state, bundle);
    try common.apply(gpa, state);
    // 1527 (census t1): mode 6 with w5[18] also runs the A slot's yd write, A<w2[21:17]> <- the fresh Y
    // word (00001802 00000000 ..: A1 = R2's word).  Mode 6's A slot otherwise is OPEN. 1541 (kit 389):
    // mode 1 too (00000162 00000000 ..: A2 = s2 = Y:[e7], two seeds, two patterns), with the fresh read
    // w5[12] only: 00000002 00000310 ..'s mode-1 00000002 00000310 00040000 10080000 00000808 c1040800
    // (w5[12] = 0) leaves A2 alone (ck22 at 40229a07).
    const mode: u32 = (bundle[4] >> 11) & 7;
    if ((mode == 6 or mode == 1) and (bundle[5] >> 18) & 1 == 1 and (bundle[5] >> 12) & 1 == 1 and (bundle[2] >> 17) & 0x1F != 0)
        state.setA((bundle[2] >> 17) & 0x1F, y_side);
    // 1314 (mk79): 00a75c02 20000110 00000000 03000000 40021028 e0020604 also loads
    // e2 <- #head[26:11], whatever e2 and s5 held (two seed sets).  Which
    // field names e2 is OPEN.  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x00A75C02, 0x20000110, 0x00000000, 0x03000000, 0x40021028, 0xE0020604 })) state.e[2] = (head >> 11) & 0xFFFF;
    // 1318: 01764c02 00000118 00002000 01800000 00001028 e0020000 also sets p1 <- 1 whatever R2 / R12 hold (four rows from p all 0); s5 <- e3 is x17's own.
    // Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000 })) state.p[1] = 1;
    return handled;
}

/// The x03 bundles.
pub fn runX03(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 6) return byForm(gpa, state, bundle);
    return execX03(gpa, state, bundle);
}

/// The x04 bundles.
pub fn runX04(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 6) return byForm(gpa, state, bundle);
    return execX04Agu(gpa, state, bundle);
}

test "x04 a0000004 loads s5 from X:[A8] and steps A3 into R5 (fact 1044)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[8] = 0x280;
    state.a[3] = 0x230;
    state.r[4] = 0x3004;
    try state.putX(testing.allocator, 0x280, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00280003, 0x00102828, 0x09404000 });
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[5]);
    try testing.expectEqual(@as(u32, 0x3004), state.e[5]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x231), state.r[5]);
    try testing.expectEqual(@as(u32, 0x280), state.a[8]);
}

test "00000003 2000f300 negates s1 and copies A1 into A12 and A5 (fact 1053)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.e[2] = 0x1020;
    state.r[2] = 0x3002;
    state.a[1] = 0x210;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x2000F300, 0x01580270, 0x10001401, 0x00020818, 0x20900D00 });
    try testing.expectEqual(@as(u32, 0xFEDD), state.s[1] & 0xFFFF);
    try testing.expectEqual(@as(u32, 0x4022), state.s[3]);
    try testing.expectEqual(@as(u32, 0x210), state.a[12]);
    try testing.expectEqual(@as(u32, 0x211), state.a[5]);
}

test "000000e2 00000110 reads a Y byte through e2 and sets p1 (fact 1055)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.e[6] = 0x1060;
    state.s[2] = 0x223;
    state.s[3] = 3;
    state.r[6] = 10;
    state.a[3] = 2;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x44), state.s[2]);
    try testing.expectEqual(@as(u32, 0x105F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x3D0), state.a[15]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "000000e2 00000110's p1 is the e6 count-down test (fact 1063)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 }, .{ 0xFFFF, 0xFFFE, 0 }, .{ 0x7FFF, 0x7FFE, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[6] = c[0];
        state.p[1] = @intCast(1 - c[2]);
        try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
        try testing.expectEqual(c[1], state.e[6]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "00000002 40000110 reads a Y byte through e2 and steps A3 into A2 (fact 1056)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.a[3] = 0x230;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x40000110, 0x03060000, 0x100309A3, 0x000A1808, 0x00001E00 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[1]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x501), state.a[2]);
}

test "c0000003 00002003 takes the low word of the doubled product and steps A12 (fact 1058)" {
    for ([_][3]u32{ .{ 0x123, 0x223, 0x4DB92 }, .{ 0x777, 0x223, 0x1FE68A }, .{ 0x123, 0x777, 0x10F88A }, .{ 0x47, 0x87, 0x4AE2 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.s[2] = c[1];
        state.s[5] = 0x523;
        state.a[15] = 0x2F0;
        state.a[12] = 0x2C0;
        try state.putX(testing.allocator, 0x2F0, 0x5A3C);
        try executeBundle(testing.allocator, &state, &.{ 0xC0000003, 0x00002003, 0x01400A42, 0x0000300C, 0x00042A38, 0x00040102 });
        try testing.expectEqual(c[2], state.s[4]);
        try testing.expectEqual(@as(u32, 0x5A3C), state.s[7]);
        try testing.expectEqual(@as(u32, 0), state.s[5]);
        try testing.expectEqual(@as(u32, 0x2C2), state.a[12]);
    }
}

test "23000d00 and 40171012 on both seed sets (facts 1138, 1140)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x2493;
    state.s[4] = 0x423;
    state.r[9] = 0x3009;
    try executeBundle(testing.allocator, &state, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 });
    try testing.expectEqual(@as(u32, 0x2492), state.e[2]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
    try testing.expectEqual(@as(u32, 0), state.r[9]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
    state.r[8] = 0x618;
    try executeBundle(testing.allocator, &state, &.{ 0x40171012, 0x2BAD8CD2 });
    try testing.expectEqual(@as(u32, 0x618), state.s[4]);
    try testing.expectEqual(@as(u32, 0x618), state.e[8]);
    try testing.expectEqual(@as(u32, 0x618), state.r[13]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
}

test "the x00 product word's Y:0 load, clears and p3 jump (facts 1142, 1143, 1145)" {
    const w = [_]u32{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0, 0x5A5B);
    state.s[7] = 0x6889;
    state.s[8] = 0x6778;
    state.p[8] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1F38), state.s[8]);
    try testing.expectEqual(@as(u32, 0x2A), state.s[7]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.r[8]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.e[1]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
    try testing.expectEqual(@as(u8, 0), state.p[8]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[3] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x6EF), state.pending_jmp_offset);
}

test "40008003 jumps back on p7 and walks e9 to e2 + R6 (facts 1110, 1111)" {
    for ([_]u8{ 0, 1 }) |p7| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.pc = 0x155F;
        state.p[7] = p7;
        state.e[2] = 0x2000;
        state.r[6] = 0x3006;
        state.a[6] = 0x260;
        state.s[2] = 0x223;
        try executeBundle(testing.allocator, &state, &.{ 0x40008003, 0x1FD8A348, 0x180C0424, 0x10000006, 0x00000000, 0x0195C008 });
        try testing.expectEqual(if (p7 == 1) @as(?i32, -10) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x5006), state.e[9]);
        try testing.expectEqual(@as(u32, 0x261), state.a[6]);
        try testing.expectEqual(@as(u32, 0), state.s[2]);
    }
}
