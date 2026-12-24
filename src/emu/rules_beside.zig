//! Word-exact rules beside the slots: what a word writes on top of its form.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16To24 = num_zig.sx16To24;
const wordsEq = num_zig.wordsEq;

const rules_zig = @import("rules.zig");
const savesFlag = rules_zig.savesFlag;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const transform_zig = @import("transform.zig");
const mul1748 = transform_zig.mul1748;
const patch1614 = transform_zig.patch1614;
const y8_1610 = transform_zig.y8_1610;

/// 1355 to 1375, 1394 and 1813: counts and stream reads beside the slots.
pub fn countsAndReads(state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1374 (mk150): x02 00000002 00000000 0000a000 9x880000 00004001 00001800 also counts
    // e<2 * w4[2:0] + w3[31]> = e3 <- e<w3[26:23]> - 1 (x03's 349 layout; e3 0x300 -> 0x2FF, e5 0x555
    // -> e3 0x554), its R1 <- Y:[e2] as x17 has it.  That word with w3[26:23] free.
    // 1375: with x03's p rule too (915, 922): p<w2[16:13]> = p5 <- (new count > 0, signed 16)
    // (silicon p5 0 -> 1 with the count 0x30).
    if (bundle.len == 6 and wordsEq(bundle[0..3], &.{ 0x00000002, 0x00000000, 0x0000A000 }) and
        bundle[3] & ~@as(u32, 0x07800000) == 0x90080000 and wordsEq(bundle[4..], &.{ 0x00004001, 0x00001800 }))
        late.put(.cnt1374, (state.e[(bundle[3] >> 23) & 0xF] -% 1) & 0xFFFF);
    // 1356 (mk128): 40600034 4a000010 reads 1 stream bit (1389: into p1, inverted; s3 takes 1).
    // 1848 (kit 635): 00000400 c0a003c8 .. reads 3 bits into s2 beside its jump (1 from 1234 5678 .. after a
    // read of 4).
    if (state.stream_on and wordsEq(bundle, &.{ 0x00000400, 0xC0A003C8, 0x00000083, 0x00000001, 0x08000120, 0x01000008, 0x00003022 }))
        late.put(.rd1355, streamBits(state, 3) orelse return true);
    if (wordsEq(bundle, &.{ 0x40600034, 0x4A000010 })) late.put(.rd1356, streamBits(state, 1) orelse return true);
    return false;
}

/// 1252 to 1383: immediates, copies and the repeated count.
pub fn immediates(bundle: []const u32, late: *Late(true)) void {
    // mk60: c40289d6 13004000 8000000c also writes e1 <- the value it writes R8 (0x144E).  Its s9
    // stays as x17 has it: 1327's s9 <- 0x144E was a probe reading e1 through s9 (a later probe
    // that keeps s9 saw 1 -> 0 here).
    if (wordsEq(bundle, &.{ 0xC40289D6, 0x13004000, 0x8000000C })) late.add(.wc40289d6);
}

/// 1334 to 1352, 1664 to 1678 and 1792 to 1811: the flag saves and tests.
pub fn savedFlags(state: *State, bundle: []const u32, late: *Late(true)) void {
    // 1348 (mk116, mk117): a0200017 60300002 80202004 also writes s1 <- R1 (R1 = 0x100 gave 0x100 after an
    // ldi #3, an ldi #0x40, a nop, and with every other register zeroed), and a following tst of A0 - 2 reads
    // R1 through 649's latch (p9 1 from R1 = 0 / 2, 0 from 3 / 0x11).  1326's + 3, in s1 and in the latch, is
    // void.  Only that word.  1664 (kit 533, mk100 .. mk102): the value is R1 + A16 (1348's A16 was 0), and
    // A16 takes it too (0x3001 + 0x55 = 0x3056): on the route A16 0 and R1 2 give the A16 = 2 that 43e00019
    // 08010000 .. puts in s15.  With p all 1 the words after it did not run (OPEN).
    if (wordsEq(bundle, &.{ 0xA0200017, 0x60300002, 0x80202004 })) late.put(.s1_r1p3, (state.r[1] +% state.readA(16)) & 0xFFFF);
    // 1334, 1352, 1674, 1678, 1792: the saves of a flag.  9c.5dxxx 20.38c00 and its sisters store s<k>
    // at Y:[e1], load e1 with the next cell and write s<k> <- !p<m>, k = h[24:21], m = w1[14:11], p
    // read before the word.  Measured for s4 and s5 (kits 542, 545, 546); s15's five and s2's one
    // from the packet dumps: Y:0x2EAB, 0x2EAA, 0x2EAD, 0x2EAC, 0x2EA9 are !p2, !p4, !p1, !p3, !p5 and
    // Y:0x2E8B !p1 (0 for packets 0 to 2, 1 1 1 1 0 and 1 from packet 3 on).  Only those words.
    if (savesFlag(bundle)) late.put(.not_p, @intFromBool(state.p[(bundle[1] >> 11) & 0xF] == 0));
}

/// 1552 to 1587 and 1648: loads and counts of the band loops.
pub fn bandLoads(bundle: []const u32, late: *Late(true)) void {
    // 1584 (kit 439): x16 00021fd6 07000006 00010a00 writes A12 <- #h[20:5] = 0x10FE beside its jump.  Only that
    // word.
    if (wordsEq(bundle, &.{ 0x00021FD6, 0x07000006, 0x00010A00 })) late.add(.w50);
}

/// 1575, 1579, 1595 to 1609 and 1756: a block's peak and the loads the generic decode misses.
pub fn peakAndLoads(state: *State, bundle: []const u32, late: *Late(true)) void {
    // 1575 (kits 404, 419, 424): its e4 is R1 + 0x10AD, not the generic immediate: route R1 = 0
    // 0x10AD, seed A (R1 = 0x3001) 0x40AE, seed B (0x1111) 0x21BE, whatever e4 was.
    if (wordsEq(bundle, &.{ 0x08856819, 0x00004502, 0xB801F103, 0x89D20001 })) late.put(.w08856819, .{
        .y = sx16To24((state.getY(state.e[4]) orelse 0) & 0xFFFF),
        .e4 = (state.r[1] +% 0x10AD) & 0xFFFF,
        .p7 = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.readA(4))))) < 4),
    });
    if (bundle.len == 4 and wordsEq(bundle[0..2], &.{ 0x0A000019, 0x081C0068 }) and bundle[3] == 0x75600000)
        late.put(.w0a000019, (state.getY(state.e[10]) orelse 0) & 0xFFFF);
    // mk61-mk64 and a measured p10 / e9 progression (1283): an x17 with S2[31:24] = 0x61 also jumps to q +
    // sx10(S2[23:14]) on p<S1[6:3]> after two delay slots, the jump 1007-1009 measured on an x17ld row (two
    // loops: -14 and -7 on p10); loops of this shape count e9 into p10 in their bodies, so the jump runs the
    // body until e9 reaches 0.  Its other slots run as x17 has them.
    // 1606 (kit 465): x18 00800018 32243005 00000000 4222b800 and x19 10002019 a4020800 08003000 44528000
    // load s4 <- Y:[e1] << 8 / s1 <- Y:[e2] << 8 at 24 bits (planted 0x0A01 gave 0x0A0100); x17's generic
    // took Y[7:0] << 8 (597 / 685's rule, whose readbacks may have seen only the low 16 bits: OPEN).  Only
    // those words.
    if (wordsEq(bundle, &.{ 0x00800018, 0x32243005, 0x00000000, 0x4222B800 })) late.put(.s4_1606, y8_1610(state, state.e[1]));
    if (wordsEq(bundle, &.{ 0x10002019, 0xA4020800, 0x08003000, 0x44528000 })) late.put(.s1_1606, y8_1610(state, state.e[2]));
}

/// 1612, 1614, 1626 and 1636: products and counts beside the slots.
pub fn productsBeside(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!void {
    // 1612 (kit 468, ck67): words x17's generic mostly gets right, patched after it.  Operands read
    // first; both seed frames, p all 0 / 1.  Only those words.
    //   00000002 00002000 ..: e2 -= 1, p1 <- (new e2 > 0, signed 16; "!= 0" OPEN) (the generic left both); s5:s4 <-
    //           2 * s3 * s7 (1748).
    //   00000003 df802119 ..: s7:s6 <- 2 * s1 * s7 (1748), e3 += 1, A14 += 1, A4 kept (the generic stepped it); its
    //           back-jump to 4035700a on p all 1 is the generic's.
    //   80600018 72343004 ..: s3 <- Y:[e3] << 8 at 24 bits (the generic, 601's MAC, kept Y[7:0]).
    //   10003004 4000ed00 ..: A9 <- A6, s2 <- s2:s4 + 2 * s3 * s7 (1759).  00000002 00000110 ..: e2 += 1.
    //   98f00004 00000501 ..: s2 <- X:[A11], e3 <- R3 + 0x1E00, A14 <- A17 (kit 470), e1 kept (ck68: the generic
    //           also put R3 + 0x1E00 in e1).
    //   30f09064 00000500 ..: s5 <- X:[A2], s8 <- s8 >> 1 (arithmetic), and the generic's e2 value goes to e3
    //           with e2 kept.
    if (wordsEq(bundle, &.{ 0x80600018, 0x72343004, 0x32300006, 0xE60481D6 })) late.put(.w80600018_1612, y8_1610(state, state.e[3]));
    if (try patch1614(gpa, state, bundle)) |v| late.put(.p1614, v);
}

/// 1291 to 1313: stores, copies and shifts, each word whole.
pub fn copiesAndShifts(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // mk55: 840410f6 00f50300 f7428020 writes s3 <- s11 << 2, e15 <- e10 and A1 <- #h[20:5] =
    // 0x2087, under two seed sets and a third state (s3 = 4 from s11 = 1).  (s10 + s12) << 1
    // fits the same three points; s11 << 2 is taken as the simpler.  Only that word.
    if (wordsEq(bundle, &.{ 0x840410F6, 0x00F50300, 0xF7428020 })) {
        const s11 = state.s[11];
        const e10 = state.e[10];
        state.s[3] = (s11 << 2) & M24;
        state.e[15] = e10;
        state.setA(1, (bundle[0] >> 5) & 0xFFFF);
        return true;
    }
    // 1297: 44dfb076 007610b0 e0d60000 writes e7 <- #h[20:5] = 0xFD83 and s6 <- 0, nothing else,
    // under two seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x44DFB076, 0x007610B0, 0xE0D60000 })) {
        state.e[7] = (bundle[0] >> 5) & 0xFFFF;
        state.s[6] = 0;
        return true;
    }
    // mk43, mk45: 9c85d055 20838c00 stores Y:[e1] <- s4 (16 bits), then e1 <- #h[20:5] = 0x2E82
    // and s4 <- !p1 (1678, kit 546).  Only that word.
    if (wordsEq(bundle, &.{ 0x9C85D055, 0x20838C00 })) {
        try state.putY(gpa, state.e[1], state.s[4] & 0xFFFF);
        state.e[1] = (bundle[0] >> 5) & 0xFFFF;
        state.s[4] = @intFromBool(state.p[1] == 0);
        return true;
    }
    // 1292: 80000076 13000004 92000005 writes s9 <- s9 << 8 and e9 <- 3, under two seed sets.
    if (wordsEq(bundle, &.{ 0x80000076, 0x13000004, 0x92000005 })) {
        state.s[9] = (state.s[9] << 8) & M24;
        state.e[9] = 3;
        return true;
    }
    return false;
}

/// 1263 to 1286: ors, shifts and a count, each word whole.
pub fn orsAndCounts(state: *State, bundle: []const u32) RunError!bool {
    // mk40: 3e9fb2d6 17040004 96000144 writes s4 <- e8, s11 <- s11 | s4, e8 <- #h[20:5] = 0xFD96,
    // all reading the old values, under two seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x3E9FB2D6, 0x17040004, 0x96000144 })) {
        const e8 = state.e[8];
        const s4 = state.s[4];
        state.s[4] = e8;
        state.s[11] = (state.s[11] | s4) & M24;
        state.e[8] = 0xFD96;
        return true;
    }
    // 1286: 3e02f230 e02014c3 writes s8 <- s8 | s1 and e6 <- #h[20:5] = 0x1791, under four
    // seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x3E02F230, 0xE02014C3 })) {
        state.s[8] = (state.s[8] | state.s[1]) & M24;
        state.e[6] = 0x1791;
        return true;
    }
    // 1285: 00800036 36006000 00004638 writes s3 <- 0 and s4 <- 1 and nothing else, under two
    // seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x00800036, 0x36006000, 0x00004638 })) {
        state.s[3] = 0;
        state.s[4] = 1;
        return true;
    }
    // 1282: be0411d6 140504a0 d3400200 writes s4 <- s9 | s10 and nothing else (0x423 -> 0xB23,
    // 0xFFED44 -> 0xFFFDFB; s9 = 0, s10 = 4 gave s4 = 4).  Only that word.
    if (wordsEq(bundle, &.{ 0xBE0411D6, 0x140504A0, 0xD3400200 })) {
        state.s[4] = (state.s[9] | state.s[10]) & M24;
        return true;
    }
    // mk20, mk28, mk30, mk31: 30003019 9a205505 48683602 8e000000 writes s10 <- s10 << 2 and
    // e10 <- R6 + 6 under every seed set.  Its s9 result is OPEN (0x1A25 in most kits, -0x81 in
    // one, 0 -> 0 in another run): left unwritten.  Only that word.
    if (wordsEq(bundle, &.{ 0x30003019, 0x9A205505, 0x48683602, 0x8E000000 })) {
        state.s[10] = (state.s[10] << 2) & M24;
        state.e[10] = (state.r[6] +% 6) & 0xFFFF;
        return true;
    }
    return false;
}

/// 1157 to 1158 and 1534: counts and flags over a form's own writes.
pub fn besideForms(bundle: []const u32, late: *Late(true)) void {
    // 1157, 1158: x18.min s5, s5, s0 and x18.min s4, s4, s0 (class 011 code 0x26) also set p1,
    // whatever s5 / s4 and p held.  The field naming p1 is OPEN.  Only those words.
    if (wordsEq(bundle, &.{ 0x4C000018, 0x00010500, 0x00004014, 0x61D53805 }) or
        wordsEq(bundle, &.{ 0x4C000018, 0x00010400, 0x00004010, 0x61D53805 })) late.add(.sets_p1);
}

test "a 7-syllable word counts e5 down into p3, steps A7 and sets s3 (fact 1116)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x3FE, 0x3FD, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.s[3] = 0x323;
        state.a[7] = 0x270;
        try executeBundle(testing.allocator, &state, &.{ 0x00004000, 0x00340000, 0x001CC400, 0x007000EF, 0x30000A0A, 0x4000000E, 0x00003002 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0x271), state.a[7]);
        try testing.expectEqual(@as(u32, 8), state.s[3]);
    }
}

test "the x18 c9800020 trio, 300001d6 and e848e1ac on both seed sets (facts 1132, 1133)" {
    for ([_]bool{ false, true }) |rs| {
        var st = State{};
        defer st.deinit(testing.allocator);
        for (1..16) |k| {
            const kk: u32 = @intCast(k);
            st.e[k] = if (rs) (0x2400 + 0x31 * kk) else (0x1000 + 0x10 * kk);
            st.a[k] = 0x200 + 0x10 * kk;
            st.r[k] = if (rs) (0x500 + 0x23 * kk) else (0x3000 + kk);
        }
        var a = st;
        defer a.deinit(testing.allocator);
        try executeBundle(testing.allocator, &a, &.{ 0x00000018, 0xC9800020, 0x002180EE, 0x0C000101 });
        try testing.expectEqual(st.e[6] + 1, a.e[6]);
        try testing.expectEqual(st.e[11] - 1, a.e[11]);
        try testing.expectEqual(@as(u8, 1), a.p[2]);
        var b = st;
        try executeBundle(testing.allocator, &b, &.{ 0x300001D6, 0x00A04306, 0x60002103 });
        try testing.expectEqual(@as(u32, if (rs) 0x2AF8 else 0x4066), b.e[12]);
        var c = st;
        c.p[2] = 1;
        try executeBundle(testing.allocator, &c, &.{0xE848E1AC});
        try testing.expectEqual(@as(u32, if (rs) 0xFD54 else 0xD2DC), c.r[13]);
        try testing.expectEqual(@as(u8, 0), c.p[2]);
    }
}

test "x03.agu sets p<w2[16:13]>, x18.min sets p1 (fact 1158)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[14] = 0x100;
    state.e[8] = 0x1080;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000002, 0x0140E000, 0x0400180E, 0x00006838, 0x00140102 });
    try testing.expectEqual(@as(u8, 1), state.p[7]);
    try testing.expectEqual(@as(u32, 0x100), state.a[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000002, 0x0140A000, 0x0400180E, 0x00006838, 0x00140102 });
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    state.s[5] = 5;
    try executeBundle(testing.allocator, &state, &.{ 0x4C000018, 0x00010500, 0x00004014, 0x61D53805 });
    try testing.expectEqual(@as(u8, 1), state.p[1]);
    try testing.expectEqual(@as(u32, 0), state.s[5]);
}

test "00200018 1a428000 walks e9 to e3 + R3 (fact 1111)" {
    for ([_][3]u32{ .{ 0x1030, 0x3003, 0x4033 }, .{ 0x2000, 0x3003, 0x5003 }, .{ 0x1030, 0, 0x1030 }, .{ 0x1500, 0x42, 0x1542 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = c[0];
        state.r[3] = c[1];
        state.e[9] = 0x1541;
        try executeBundle(testing.allocator, &state, &.{ 0x00200018, 0x1A428000, 0x0002A700, 0x06001800 });
        try testing.expectEqual(c[2], state.e[9]);
    }
}

test "80000003 40000191 sets e2 to R3 + 1 whatever e2 and R4 held (fact 1112)" {
    for ([_][2]u32{ .{ 0, 1 }, .{ 4, 5 }, .{ 0x100, 0x101 }, .{ 0x42, 0x43 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = c[0];
        state.r[4] = 0x1234;
        state.e[2] = 0x3F;
        state.e[5] = 2;
        try executeBundle(testing.allocator, &state, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 });
        try testing.expectEqual(c[1], state.e[2]);
    }
}

test "80000003 40000191 counts e5 down and sets p7 to the new e5 > 0 (fact 1110)" {
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.p[7] = @intCast(1 - c[2]);
        try executeBundle(testing.allocator, &state, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[7]);
    }
}

test "00000002 00002098 sets e3 to R1 and clears s4 (fact 1106)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    state.r[1] = 0x3001;
    state.s[4] = 0x423;
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x00002098, 0x00000868, 0x18100000, 0x00000280, 0x00401800 });
    try testing.expectEqual(@as(u32, 0x3001), state.e[3]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
}

test "04000019 00044400 .. and 00000016 01000040 .. leave for the short windows' header when R2 is 0 (facts 1811, 1812)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0, 1 }, .{ 1, 0 }, .{ 0x1122, 0 }, .{ 0x3002, 0 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[2] = c[0];
        state.p[2] = @intCast(1 - c[1]);
        try executeBundle(gpa, &state, &.{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
        try executeBundle(gpa, &state, &.{ 0x00000016, 0x01000040, 0x20008A1C });
        try testing.expectEqual(@as(?i32, if (c[1] == 1) 0x45 else null), state.pending_jmp_offset);
    }
}

test "2c000019 00060c16 .. clears p6 only on A8 = 8 (fact 1793, kit 611)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0, 1 }, .{ 3, 1 }, .{ 8, 0 }, .{ 0x280, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.setA(8, c[0]);
        state.p[6] = @intCast(1 - c[1]);
        try executeBundle(gpa, &state, &.{ 0x2C000019, 0x00060C16, 0x00022000, 0x21E40004 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[6]);
    }
}
