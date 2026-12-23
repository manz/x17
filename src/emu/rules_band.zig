//! Word-exact rules read whole: a band's coefficients, limits, shifts and stores.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const shiftRound = num_zig.shiftRound;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const run_zig = @import("run.zig");
const runFrom = run_zig.runFrom;
const runLinear = run_zig.runLinear;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// 1400 to 1403: a jump on p4 or p9 and the crossed e3 / e4 steps.
pub fn crossedCounts(state: *State, bundle: []const u32) RunError!bool {
    // 1400, 1681 (mk179, kit 557): x03 00000003 06000000 10000000 28200000 00000000 00224000 also jumps to q
    // + 0x180 after two slots when p<w5[17:14]> = p9 is clear, as x03CondJump's rows do; no other p enters.
    // Its load runs as before.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000 })) {
        if (state.p[9] == 0) state.pending_jmp_offset = 0x180;
    }
    // 1401, 1682 (mk180, kit 557): 00e02ff8 48010004 41900001 00000200 writes s7 <- e5 and A8 <- 0x17F
    // (head[13:5]), every other s / e / R / A / p kept, and jumps to q + 0x32 after two slots when p4 is set;
    // no other p enters.
    if (wordsEq(bundle, &.{ 0x00E02FF8, 0x48010004, 0x41900001, 0x00000200 })) {
        state.s[7] = state.e[5];
        state.setA(8, (bundle[0] >> 5) & 0x1FF);
        if (state.p[4] != 0) state.pending_jmp_offset = 0x32;
        return true;
    }
    // 1402, 1679 (mk181, mk182, kits 553, 554): x03 00000003 00300120 78012000 9a000000 00004831 30324000
    // writes s6 <- Y:[e3] sign-extended, e3 <- e4 - 1, e4 <- e3 + 1 (all read first) and p9 <- 1, no jump,
    // whatever p5, p7, p11, p15 hold.  Entered with p9 set it only completes through 1e000019 500d0603 ..
    // (1411).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 })) {
        const e3: u32 = state.e[3];
        const e4: u32 = state.e[4];
        state.w990281e3_bump = if (state.p[9] != 0) 2 else 1;
        state.s[6] = sx16To24(state.getY(e3) orelse 0);
        state.e[3] = (e4 -% 1) & 0xFFFF;
        state.e[4] = (e3 +% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[3]) > 0); // 1747
        return true;
    }
    // 1403 (mk183): x03 190281e3 00180118 18012000 21800000 00004832 30324000, 1402's sibling: s5 <- s6, s6
    // <- Y:[e4] sign-extended (1679, kit 554), e3 <- e4 + 1, e4 <- e3 - 1 (all read first), p9 <- 1, no jump,
    // with p all clear, all set and the program's.  Only that word.
    if (wordsEq(bundle, &.{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 })) {
        const e3: u32 = state.e[3];
        const e4: u32 = state.e[4];
        state.s[5] = state.s[6];
        state.s[6] = sx16To24(state.getY(e4) orelse 0);
        state.e[3] = (e4 +% 1) & 0xFFFF;
        state.e[4] = (e3 -% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0); // 1747
        return true;
    }
    return false;
}

/// 1404 and 1413 to 1416: the coefficient loop and the words around it.
pub fn quantLoops(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1413 (mk196): 9c000016 00850003 feb50007 (00e02ff8 48010004 ..'s second delay bundle) stores Y:[e5] <-
    // s7 and writes e8 <- s15, nothing else in the watched Y written.  1732 (kit 587): A7 <- s15 too.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x9C000016, 0x00850003, 0xFEB50007 })) {
        try state.putY(gpa, state.e[5], state.s[7] & 0xFFFF);
        state.e[8] = state.s[15] & 0xFFFF;
        state.setA(7, state.e[8]);
        return true;
    }
    // 1414 (mk197), 1429 (mk217): a2000010 be07636d (x17 read bcc #0xe, #0x16d) does e11 <- e11 - 1, e13 <-
    // e15 + R1 and p1 <- (new e11 > 0), no jump: e11 2 left p1 1, e11 1 and 0 cleared it.  Signed new e11 > 0
    // against old e11 > 1 is OPEN (they part only at 0x8000). Only that word.
    if (wordsEq(bundle, &.{ 0xA2000010, 0xBE07636D })) {
        state.e[11] = (state.e[11] -% 1) & 0xFFFF;
        state.e[13] = (state.e[15] +% state.r[1]) & 0xFFFF;
        const e11: i16 = @bitCast(@as(u16, @intCast(state.e[11])));
        state.p[1] = @intFromBool(e11 > 0);
        return true;
    }
    // 1416 (mk199, mk200): 70848017 43000140 41fb4644 writes R2 <- -e10 and A9 <- old R2 + A7 (R2 0x3002 /
    // 0x1234 / 0 at e10 0x10A0, A7 0x270; 05380179 00000180 .. negates e7 the same way), and on p2 alone
    // jumps to q - 0x13 after its two slots (ladder: s9 0xB, s3 / s4 set); the other p fall through.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x70848017, 0x43000140, 0x41FB4644 })) {
        state.setA(9, (state.r[2] +% state.readA(7)) & 0xFFFF);
        state.r[2] = (0 -% state.e[10]) & 0xFFFF;
        if (state.p[2] != 0) state.pending_jmp_offset = -0x13;
        return true;
    }
    // 1415 (mk198): x03 078001c3 00000050 01464000 56100001 00004006 80302410 writes R2 <- s1, e10 <- s1, A3
    // <- A1 and p2 <- 1, no jump, with p all clear and the program's (either p6 / p7 order).  Only that word.
    if (wordsEq(bundle, &.{ 0x078001C3, 0x00000050, 0x01464000, 0x56100001, 0x00004006, 0x80302410 })) {
        const s1 = state.s[1];
        // 1741: the exponent goes to Y:[e10] first.  INFERRED: silicon's Y holds one for each
        // coefficient after packet 3, and this is the only word with both registers live.
        try state.putY(gpa, state.e[10], state.s[2] & 0xFFFF);
        // 1742: the table index is |s1|, as 000001c2 00000038 ..'s (kit 597).
        state.r[2] = @abs(sx24(s1)) & 0xFFFF;
        state.e[10] = state.r[2];
        state.setA(3, state.readA(1));
        // 1732 (kit 587): e12 counts down, p2 <- the new e12 > 0 signed.
        state.e[12] = (state.e[12] -% 1) & 0xFFFF;
        state.p[2] = @intFromBool(sx16(state.e[12]) > 0);
        return true;
    }
    // 1408 (mk187): 0c054e17 18069200 80540300 writes A6 <- A12, e3 <- #head[20:5] (0x2A70), e4 <- e4 - 1 and
    // p9 <- 1, with p all clear and the program's.  No ladder was run, so it is taken not to jump (the
    // program falls into 00000003 00300120 ..).  Only that word.
    if (wordsEq(bundle, &.{ 0x0C054E17, 0x18069200, 0x80540300 })) {
        state.setA(6, state.readA(12));
        state.e[3] = (bundle[0] >> 5) & 0xFFFF;
        state.e[4] = (state.e[4] -% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0); // 1747
        return true;
    }
    // 1409 (mk187, mk189): 0000f800 01800018 ..'s seven syllables write s7 <- 0x1F and e3 <- Y:[e3] (0x4321 /
    // 0x5555 from known Y; 0 in kit 187) and jump to q + 0x60 (ladder: two delay bundles run), nothing else
    // moving, with the program's p.  Only that word.
    if (wordsEq(bundle, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C })) {
        state.s[7] = 0x1F;
        state.e[3] = (state.getY(state.e[3]) orelse 0) & 0xFFFF;
        if (state.p[4] != 0) state.pending_jmp_offset = 0x60; // kit 596
        return true;
    }
    // 1404 (mk184, mk185): x03 990281e3 a0000119 180d2000 1a000006 00004832 303e4000 runs steps of s5 <- s6,
    // s6 <- Y:[e3], e3 += 1, e4 -= 1, A6 += 1 (old values read): one step then p9 <- 1 when p9 is clear;
    // max(e4, 1) + 1 steps then p9 <- 0 when p9 is set (e4 0 gave 2, 2 gave 3, 0x1040 / 0x1234 gave e4 + 1).
    // The Y words are sign-extended (1679, kit 554).  Measured with e4 >= 0: a negative e4 is refused.
    if (wordsEq(bundle, &.{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 })) {
        // 1411 (mk188, mk192, mk193): after 00000003 00300120 .. / 190281e3 00180118 .. the loop runs max(E,
        // 1) steps, E the count 00000003 00300120 .. stepped, and one more if 00000003 00300120 .. saw p9
        // set.
        const bump = state.w990281e3_bump;
        state.w990281e3_bump = 0;
        if (bump == 2) state.w990281e3_needs_1e000019 = true;
        const e4 = sx16(state.e[4]);
        const n: u32 = if (bump != 0) @as(u32, @intCast(@max(e4 + 2, 1))) + bump - 1 else if (state.p[9] == 0) 1 else blk: {
            if (e4 < 0) return RunError.UnknownForm;
            break :blk @as(u32, @intCast(@max(e4, 1))) + 1;
        };
        var s5: u32 = state.s[5];
        var s6: u32 = state.s[6];
        var e3: u32 = state.e[3];
        // 1742: each step stores X:[A6++] <- s5, 1e000019 500d0603 .. one more and 4036300a the last: the
        // 1024 coefficients.  INFERRED (the kits show registers only): 84200019 08028838 .. and 1c200016
        // 00e55000 .. read them there.
        for (0..n) |i| {
            try state.putX(gpa, (state.readA(6) +% @as(u32, @intCast(i))) & 0xFFFF, s5);
            s5 = s6;
            s6 = sx16To24(state.getY(e3) orelse 0);
            e3 = (e3 +% 1) & 0xFFFF;
        }
        state.s[5] = s5;
        state.s[6] = s6;
        state.e[3] = e3;
        state.e[4] = (state.e[4] -% n) & 0xFFFF;
        state.setA(6, (state.readA(6) +% n) & 0xFFFF);
        // 1747 (kit 591): 0c054e17 18069200 .., 00000003 00300120 .., 190281e3 00180118 .. and this step set
        // p9 on the stepped count > 0.
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0);
        return true;
    }
    return false;
}

/// 1405, 1406 and 1433 to 1443: the band's limits.
pub fn bandLimits(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1405 (mk184): 1e000019 500d0603 00cc0000 00030030 does A6 <- A6 + 1, nothing else moving, with p all
    // clear and the program's.  Only that word.
    if (wordsEq(bundle, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 })) {
        try state.putX(gpa, state.readA(6), state.s[5]); // 1742
        state.setA(6, (state.readA(6) +% 1) & 0xFFFF);
        return true;
    }
    // 1406 (mk184, program reads): 86000019 00061214 09e42000 21d38000 writes e4 <- R3 + 0x13C8 (R3 0x3003
    // gave 0x43CB in the kit; R3 0 gave 0x13C8 in the program), nothing else moving, with p all clear and the
    // program's.  Only that word.
    if (wordsEq(bundle, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 })) {
        state.e[4] = (state.r[3] +% 0x13C8) & 0xFFFF;
        return true;
    }
    // 1433 (mk220, mk222, mk223): 84a00013 23ac6102 writes R1 <- e13 + R3 (e13 0x11F, R3 0x30: 0x14F; e5, the
    // old R1 and p do not enter).  R3 is the band index there (00000019 00040000 ..). Only that word.  1520
    // (mk373): it also writes A5 <- A1 (gen.py 0x210, shifted 0x108).
    if (wordsEq(bundle, &.{ 0x84A00013, 0x23AC6102 })) {
        state.r[1] = (state.e[13] +% state.r[3]) & 0xFFFF;
        state.setA(5, state.readA(1));
        return true;
    }
    // 1434 (mk222, mk223): x00 00000d40 001c0140 28010018 80800183 40000231 4f800018 00707062 writes e1 <- e8
    // - 1, e8 <- e1 + 1 (both old), A8 <- A12 and p4 <- (new e1 > 0), and on p4 alone (before its write)
    // jumps to q + {w2[0], w1[31:18]} = q + 7 after two slots. s7 (0x10AA with the seeds, 0 with e zero) is
    // OPEN and not modelled.  Only that word. 1453: the kits' 0x2C0 was A12's seed; the program run gave
    // 0x480 = A12 at 1c007ff6 10870606 ... 1463 (kits 222, 237, 267; mk283: R12 1 and 5 both gave 1): it also
    // writes R12 <- 1, which 80980dac's pcond (R12 == 0) reads.
    if (wordsEq(bundle, &.{ 0x00000D40, 0x001C0140, 0x28010018, 0x80800183, 0x40000231, 0x4F800018, 0x00707062 })) {
        if (state.p[4] != 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm; // a jump in a slot: unmeasured
            const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        const e1 = state.e[1];
        state.e[1] = (state.e[8] -% 1) & 0xFFFF;
        state.e[8] = (e1 +% 1) & 0xFFFF;
        state.setA(8, state.readA(12));
        state.r[12] = 1;
        const ne1: i16 = @bitCast(@as(u16, @intCast(state.e[1])));
        state.p[4] = @intFromBool(ne1 > 0);
        return true;
    }
    // 1437 (mk224): x03 1c833543 00000140 18008000 c0800000 00004838 30310000 writes e1 <- e1 - 1, e8 <- e8 +
    // 1 and p4 <- (new e1 > 0), and on the old p4 jumps to q + {w2[0], w1[31:18]} = q + 0 after two slots: a
    // loop on itself (prog's p: e1 0x1010 -> 0xFFFF, e8 + 0x1011, its two slot markers 0x1011 each).  s6 / s7
    // there are OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x1C833543, 0x00000140, 0x18008000, 0xC0800000, 0x00004838, 0x30310000 })) {
        if (state.p[4] != 0) {
            const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        state.e[1] = (state.e[1] -% 1) & 0xFFFF;
        state.e[8] = (state.e[8] +% 1) & 0xFFFF;
        const ne1: i16 = @bitCast(@as(u16, @intCast(state.e[1])));
        state.p[4] = @intFromBool(ne1 > 0);
        return true;
    }
    // 1438 (mk212, mk219), 1442 (mk227): 40054e0f a25e0961 writes R1 <- 0x2A70 (frame and program alike) and
    // e12 <- e12 + 1 (0x123 -> 0x124; kit 219's 00000017 00028039 .. was that too). Only that word.
    if (wordsEq(bundle, &.{ 0x40054E0F, 0xA25E0961 })) {
        state.r[1] = 0x2A70;
        state.e[12] = (state.e[12] +% 1) & 0xFFFF;
        return true;
    }
    // 1443 (mk220, mk226, mk227): 18176ef0 41860000 writes e7 <- Y[e7] and e12 <- R11 - 1 (R11 0: 0xFFFF; R11
    // 0xB0: 0xAF), no jump: e12 is the band's last line.  Only that word.
    if (wordsEq(bundle, &.{ 0x18176EF0, 0x41860000 })) {
        state.e[7] = state.getY(state.e[7]) orelse return RunError.UnknownForm;
        state.e[12] = (state.r[11] -% 1) & 0xFFFF;
        return true;
    }
    return false;
}

/// 1430 to 1473: the band's width, its minimum and the pass test.
pub fn bandWidth(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1430 (mk220), 1444 (mk227, mk231): 00200014 b2e40f02 (x17 read a yagu) writes e7 <- e7 + 1, R2 <- old
    // e7 + 1 and s1 <- 0 (the kits' R2 carried their marker's + 1: kit 231's marker-free pass gave R2 4 from
    // Y 3, as silicon): Y:0x2869 holds band width - 1, and this makes e7 and R2 the width.  Only that word.
    if (wordsEq(bundle, &.{ 0x00200014, 0xB2E40F02 })) {
        const e7 = state.e[7];
        state.e[7] = (e7 +% 1) & 0xFFFF;
        state.r[2] = (e7 +% 1) & 0xFFFF;
        state.s[1] = 0;
        return true;
    }
    // 1449 (mk237 - mk239): a run of words, whole.  x03 00000003 00340108 78008000 14800000 00004834
    // 30310000 jumps to 1c833543 00000140 .. on p4; 00000d40 001c0140 .. (its first slot) and 1c833543
    // 00000140 .. (its second) jump there too, and 1c833543 00000140 .. loops on itself over d4054e10
    // e01c63b0 (e1 <- #0x2A70) and 0xB23 (e3 <- Y[e1]; the kits' s11 was their own planting value, kit 240).
    // Laid out as in the program the block ends after e9 + 1 rounds with e8 = e2 + e9 + 3 (e9 0x3FD: 0x2E70;
    // 5: 0x2A78), e1 0x2A70, e3 Y[e2], A8 A12 and p4 0; it stores nothing (kit 238) and leaves s6 = the
    // signed minimum of Y[e2 .. e8 - 1] (16-bit lines, 24-bit result: pow2 1, ramp 0x10, -1 .. -10: -8) and
    // s7 = Y[e8 - 1]; silicon's program run gave s6 = s7 = e3 = 0x1F, e8 0x2E70 at 1c007ff6 10870606 ...  How
    // the rounds count past d4054e10 e01c63b0's e1 write is OPEN, so the block is modelled by its end state;
    // with p4 clear it never ended (refused).  00000003 00340108 .. alone (1431, 1432, kits 218 .. 222): e1
    // <- e2 + 1, e8 <- e9 - 1, p4 <- (new e8 > 0), jump 13 on p4.
    if (wordsEq(bundle, &.{ 0x00000003, 0x00340108, 0x78008000, 0x14800000, 0x00004834, 0x30310000 })) {
        if (state.p[4] == 0) return RunError.UnknownForm;
        const base = state.e[2];
        const end = (base +% state.e[9] +% 3) & 0xFFFF;
        var min: i32 = std.math.maxInt(i32);
        var a = base;
        while (a != end) : (a = (a +% 1) & 0xFFFF) {
            const v: i16 = @bitCast(@as(u16, @intCast(state.getY(a) orelse return RunError.UnknownForm)));
            min = @min(min, v);
        }
        state.s[6] = @as(u32, @bitCast(min)) & 0xFFFFFF;
        const last: i16 = @bitCast(@as(u16, @intCast(state.getY((end -% 1) & 0xFFFF) orelse return RunError.UnknownForm)));
        state.s[7] = @as(u32, @bitCast(@as(i32, last))) & 0xFFFFFF;
        state.e[3] = state.getY(base) orelse return RunError.UnknownForm;
        state.e[1] = 0x2A70;
        state.e[8] = end;
        state.setA(8, state.readA(12));
        state.r[12] = 1;
        state.p[4] = 0;
        state.pending_jmp_offset = 0xB24 - 0xB0E;
        state.jump_no_slot = true;
        return true;
    }
    // 1469 (mk275, mk279, mk284 - mk292): 005001c3 00480008 18006000 08000000 00000000 0020c010 writes e1 <-
    // Y[e1] (0, 1, 0xFFFF loaded alike) and p3 <- 1, and on p3 (before its write) jumps to q + 0x12 ({w2[0],
    // w1[31:18]}, 1434's field; 004c0008 gave + 0x13) after two slots.  With p3 clear it falls into 5005dac6
    // .. 0d0999cb (the program's path).  Only that word.
    if (wordsEq(bundle, &.{ 0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010 })) {
        if (state.p[3] != 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm;
            state.pending_jmp_offset = 0x12;
        }
        state.e[1] = (state.getY(state.e[1]) orelse 0) & 0xFFFF;
        state.p[3] = 1;
        return true;
    }
    // 1470 (mk294, mk295): 42e40227 writes e1 <- e1 + 1 and R11 <- the new e1 (e1 5, R11 0x20: 6, 6), nothing
    // else.  Only that word.
    if (wordsEq(bundle, &.{0x42E40227})) {
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.r[11] = state.e[1];
        return true;
    }
    // 1471 (mk294 - mk299): 18c5daf7 c00e0000 8360040a writes e4 <- 0x2ED7 (its [20:5]; MARK 0x2ED0 gave
    // 0x2ED0), s6 <- R11 and A12 <- R11 (R11 5: 5, 5; R6, R7, R10, R12, s8, e1 and Y[0x2ED6] do not enter).
    // Only that word.
    if (wordsEq(bundle, &.{ 0x18C5DAF7, 0xC00E0000, 0x8360040A })) {
        state.e[4] = 0x2ED7;
        state.s[6] = state.r[11];
        state.setA(12, state.r[11]);
        return true;
    }
    // 1473 (mk294 - mk299, mk303): 00c5d899 02142000 25010016 09c63001 stores Y[e4] <- the old s6 (s6 7: 7;
    // after 18c5daf7 c00e0000 .., R11), then writes e1 <- 0x2EC4, s6 <- the old e1 and p4 <- (A12 > R6) (A12
    // 0, 1: 0; 2, 5, 0x2C0: 1 at R6 1; 1773, kit 603: A12 0x2C0 against R6 0x3006, 0x160 against 0x1166: 0;
    // e1, e4, X / Y[A12] do not enter).  Either with bit 15 set is unmeasured (signed or not): refused.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 })) {
        const a12 = state.readA(12);
        if ((a12 | state.r[6]) & 0x8000 != 0) return RunError.UnknownForm;
        try state.putY(gpa, state.e[4], state.s[6] & 0xFFFF);
        state.s[6] = state.e[1];
        state.e[1] = 0x2EC4;
        state.p[4] = @intFromBool(a12 > state.r[6]);
        return true;
    }
    // 1472 (mk294 - mk296, mk300): 1c000015 26c383a0 stores Y[e1] <- s6 (e1 0x2EC4, s6 7: 7; the pass count
    // 005001c3 00480008 .. reloads) and writes p3 <- !p4 (p4 set: 0; p3, p4 clear: 1). Only that word.
    if (wordsEq(bundle, &.{ 0x1C000015, 0x26C383A0 })) {
        try state.putY(gpa, state.e[1], state.s[6] & 0xFFFF);
        state.p[3] = @intFromBool(state.p[4] == 0);
        return true;
    }
    return false;
}

/// 1454 to 1475: the flags and the shifts of a line.
pub fn shiftWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1474 (mk305 - mk307): 618000eb jumps + 7 (two delay bundles) when p8 is clear (p all clear and p8 alone
    // clear of the program's p: taken; p8 alone set: not) and writes nothing.  Which field names p8 is OPEN.
    // Only that word. 1475 (mk305, mk306, mk308): 6040d9eb, the same form with [31:21] 0x302, jumps + 0x6CF
    // on p8 clear too ([20:5]; only_p8 ran on, every other one-p file left the frame).
    if (wordsEq(bundle, &.{0x618000EB}) or wordsEq(bundle, &.{0x6040D9EB})) {
        if (state.p[8] == 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm;
            state.pending_jmp_offset = @intCast((bundle[0] >> 5) & 0xFFFF);
        }
        return true;
    }
    // 1465 (mk276): 0d0999cb writes p3 <- p3 & p8 (p8 clear: p3 1 -> 0; p8 set: no change) and nothing else.
    // Only that word.
    if (wordsEq(bundle, &.{0x0D0999CB})) {
        state.p[3] &= state.p[8];
        return true;
    }
    // 1464 (mk272, mk274, mk292, mk293): 9c05d895 660003c0 writes e1 <- 0x2EC4 and p3 <- !p8 (p3 + p8 alone:
    // 0; the program's p without p3: 0; p3 with p6 / p10 / p12 .. p14: 1). Only that word.
    if (wordsEq(bundle, &.{ 0x9C05D895, 0x660003C0 })) {
        state.e[1] = 0x2EC4;
        state.p[3] = @intFromBool(state.p[8] == 0);
        return true;
    }
    // 1462 (mk271): 300000f6 17065380 6e002034 reads no p and writes s6 <- e8 - R6 (R6 sign-extended: 0x1080
    // - 0 = 0x1080, 9 - -0x1C = 0x25) and s7 <- 0.  1746: read as 1d0330e3 00000018 ..'s shift of the last
    // line, s7 >> s6, which is 0 in those frames.  Only that word.
    if (wordsEq(bundle, &.{ 0x300000F6, 0x17065380, 0x6E002034 })) {
        state.s[7] = shiftRound(state.s[7], sx24(state.s[6]));
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[8]) - sx16(state.r[6]))))) & M24;
        return true;
    }
    // 1460 (mk269, mk270): 00c00019 66041006 02d80000 06543000 reads no p and stores the incoming s6 at
    // X[A12] (old A12: 00000122 00000108 .. after it read the old s6 0x55 back at 0x480), then writes s6 <-
    // e3 + R6 (R6 sign-extended: 0x1F + -0x1C = 3) and A12 <- A8.  Only that word.
    if (wordsEq(bundle, &.{ 0x00C00019, 0x66041006, 0x02D80000, 0x06543000 })) {
        try state.putX(gpa, state.readA(12), state.s[6] & M24);
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[3]) + sx16(state.r[6]))))) & M24;
        state.setA(12, state.readA(8));
        return true;
    }
    // 1461 (mk269, mk270): 00e00018 08428004 0002ac00 02040000 reads no p and writes e1 <- e1 + 1, A8 <- A8 +
    // 1 and s7 <- X[A12] (planted 0x1111 at A12 0x480, 0x3333 at 0x700; after 00c00019 66041006 .. the new
    // A12).  Only that word.
    if (wordsEq(bundle, &.{ 0x00E00018, 0x08428004, 0x0002AC00, 0x02040000 })) {
        const x = state.getX(state.readA(12)) orelse return RunError.UnknownForm;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.setA(8, (state.readA(8) +% 1) & 0xFFFF);
        state.s[7] = x & M24;
        return true;
    }
    // 1457 (mk258 - mk260), 1746 (kit 597): 1d0330e3 00000018 b0008000 8a800000 00004002 00310010 writes e3
    // <- Y[e1], s6 <- s7 >> s6 (arithmetic, rounded to nearest), e5 <- e5 - 1 and p4 <- (old e5 != 0).  With
    // p4 set and e5 not 0 it jumps to itself after the next two bundles (1459, kit 268: they run e5 + 1
    // times), so each round shifts its own line by its own exponent.  A shift below 0 passes s7 (1458, one
    // reading).  Only that word.
    if (wordsEq(bundle, &.{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010 })) {
        state.e[3] = state.getY(state.e[1]) orelse return RunError.UnknownForm;
        state.s[6] = shiftRound(state.s[7], sx24(state.s[6]));
        const more = state.e[5] != 0;
        if (state.p[4] != 0 and more) state.pending_jmp_offset = 0;
        state.p[4] = @intFromBool(more);
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        return true;
    }
    // 1456 (mk258, the 00000122 00000108 .. fingerprint): 1c007ff6 10870606 4c000140 reads no p and writes s6
    // <- -s6 (0x623 -> 0xFFF9DD, 0x1F -> 0xFFFFE1), A12 <- A8 (seed 0x280; 0x480 in the program run) and e8
    // <- 0x3FF.  No jump.  Only that word.
    if (wordsEq(bundle, &.{ 0x1C007FF6, 0x10870606, 0x4C000140 })) {
        state.s[6] = (0 -% state.s[6]) & M24;
        state.setA(12, state.readA(8));
        state.e[8] = 0x3FF;
        return true;
    }
    // 1455 (mk256, mk257): 10c00137 9006a800 8c080839 reads no p and writes e5 <- e8 - 1 (old e8: 0x1080 ->
    // 0x107F, 0x2800 -> 0x27FF), e8 <- 9, A8 <- A8 + 1, s6 <- e3 + R6 (0x1030 + 0x46 = 07600012 26080020; R6
    // sign-extended, kits 261 / 262: 0x1F + -0x1C = 3) and p4 <- 1 (set from clear; a condition true on every
    // input is not ruled out).  No jump.  Only that word.
    if (wordsEq(bundle, &.{ 0x10C00137, 0x9006A800, 0x8C080839 })) {
        state.e[5] = (state.e[8] -% 1) & 0xFFFF;
        state.e[8] = 9;
        state.setA(8, (state.readA(8) +% 1) & 0xFFFF);
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[3]) + sx16(state.r[6]))))) & M24;
        state.p[4] = 1;
        return true;
    }
    // 1454 (mk251 - mk255): 00000122 00000108 40000000 08300000 18182838 80004a0c reads no p and writes e1 <-
    // e1 + 1 (0x1010 -> 0x1011, 0x2A70 -> 0x2A71), R6 <- s6 + 3 (0x623 -> 0x626, 0x1F -> 0x22) and s7 <-
    // X[A12] (planted 0x2208 at A12 0x2C0 and 0x50C; A's, s, e and Y moves else kept it).  No jump.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C })) {
        const x = state.getX(state.readA(12)) orelse return RunError.UnknownForm;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.r[6] = (state.s[6] +% 3) & 0xFFFF;
        state.s[7] = x & M24;
        return true;
    }
    return false;
}

/// 1422 to 1451: a band's repeated stores.
pub fn repeatStores(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1424 (mk215, mk216): 00000019 00040000 ae010ee3 15201980 writes R3 <- R3 + 1 (R3 5 -> 6 under its
    // marker) and p5 <- 1, no jump.  Only that word. 1447 (mk234, mk235): it also writes e14 <- e14 - 1 (0x55
    // -> 0x54; 3 -> 2 in sequence). 1450 (mk249, mk250): and stores s3 at Y[e10] (alone: e10 0x2A73, s3 0x55;
    // after 0x1770: 0x1F at 0x2A70), the band's line 0.
    if (wordsEq(bundle, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 })) {
        try state.putY(gpa, state.e[10], state.s[3] & 0xFFFF);
        state.r[3] = (state.r[3] +% 1) & 0xFFFF;
        state.e[14] = (state.e[14] -% 1) & 0xFFFF;
        state.p[5] = 1;
        return true;
    }
    // 1425 (mk215, mk216), 1436 (mk224): 1142a817 b20ce19c 40002c00 writes A5 <- A1 (seeds 0x210 and 0x300),
    // e12 <- e12 + 1 (0x123 -> 0x124, R 0) and p5 <- 1, no jump.  Only that word. 1448 (mk233, mk235): on p5
    // (00000019 00040000 .. sets it) e12 <- e12 + e14 + 1 (sequence: 0 + 2 + 1 = 3; e14 0x10E0: 0x10E1) and
    // e14 <- 0xFFFF; on p5 clear e12 + 1 and e14 <- e14 - 1 (0x55 -> 0x54).  p5 as the selector and the p5
    // e14 write are OPEN (one reading each). 1451 (mk247 - mk249): on p5 the e12 step is a repeat: the two
    // bundles after it run e14 + 1 times (e14 2: 3, 5: 6; e12 no part of it; p5 alone arms it), e12 + 1
    // before each round.  In the program those are 840c3592 a0128510 (e10 <- e12 + R1, A1 + 1) and 40c00748
    // (Y[e10] <- s3), so the rounds store s3 at R1 + e12 + 1 .. R1 + e12 + e14 + 1, the band's lines 1 ..
    // width - 1 (0x2A71 .. 0x2A73 for e14 2; width 6 reached 0x2A75).  Modelled as that body only: all rounds
    // but the last run here, the last through the next two bundles. 1519 (packet 0's route, whole-state
    // readouts): A5 is A1 as the repeat leaves it, so the band ends with A5 = A1 - 1 after 840c3592 a0128510
    // (silicon 0x880 / 0x87F, 0xC80 / 0xC7F), not A1 as it entered.
    if (wordsEq(bundle, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 })) {
        state.setA(5, state.readA(1));
        // 1523 (mk374): each pass steps e14 - 1 and sets p5 <- (new e14 > 0, signed 16 bits); a
        // pass repeats when p5 was set as it began, so the count lags one pass (e14 0 with p5: 2
        // passes, e14 k > 0: k + 1; p5 clear: 1).  All passes but the last run here.
        var passes: u32 = 1;
        var e14: u32 = state.e[14];
        var go = state.p[5] != 0;
        while (true) {
            e14 = (e14 -% 1) & 0xFFFF;
            if (!go) break;
            go = sx16(e14) > 0;
            passes += 1;
        }
        if (passes > 1) {
            var n = passes;
            while (n > 1) : (n -= 1) {
                state.e[12] = (state.e[12] +% 1) & 0xFFFF;
                state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
                state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
                try state.putY(gpa, state.e[10], state.s[3] & 0xFFFF);
            }
            state.setA(5, state.readA(1));
        }
        state.e[12] = (state.e[12] +% 1) & 0xFFFF;
        state.e[14] = e14;
        state.p[5] = @intFromBool(sx16(e14) > 0);
        return true;
    }
    // 1426 (mk215, mk216): 40c00748: nothing visible in the 69 slots, no jump. 1452 (mk244, mk245): it stores
    // s3 at Y[e10] (alone: e10 0x2A73, s3 0x55 -> 0x55).
    if (wordsEq(bundle, &.{0x40C00748})) {
        try state.putY(gpa, state.e[10], state.s[3] & 0xFFFF);
        return true;
    }
    // 1427 (mk216), 1445 (mk232): 000001c0 ccf00318 .. ctl 1 (000001c0 .. 20000001 02000060 00200008
    // 00000000) writes p2 <- 0 (p prog and all 0) and R1 <- e3 (kit 216's "+ 1" was the R1 marker in its
    // slot), with its relative jump to q + sx15({w2[0], w1[31:18]}).  The program's w1 0xCCF00318 also does
    // e3 <- e3 + R2 first (R2 0x20: 0x480 -> 0x4A0, R1 0x4A0; R 0: no step; e7 4 / 9 alike), which f15-edited
    // copies (w1 0x000C0318, 0x00280318) did not: which of w1[31:18] carries it is OPEN.  s6 / s12 kept.
    // Only that x00's w0, w3 .. w6.
    if (bundle.len == 7 and wordsEq(bundle[0..1], &.{0x000001C0}) and
        wordsEq(bundle[3..], &.{ 0x20000001, 0x02000060, 0x00200008, 0x00000000 }))
    {
        if (bundle[1] == 0xCCF00318) state.e[3] = (state.e[3] +% state.r[2]) & 0xFFFF;
        state.r[1] = state.e[3];
        state.p[2] = 0;
        const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
        state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        return true;
    }
    // 1428 (mk215, mk216), 1441 (mk227): 42ed60e7 writes R11 <- R11 + e7 (R11 0xB0, e7 4: 0xB4; the earlier
    // "+ 1" was R11's own marker), no jump.  The band's running offset. Only that word.
    if (wordsEq(bundle, &.{0x42ED60E7})) {
        state.r[11] = (state.r[11] +% state.e[7]) & 0xFFFF;
        return true;
    }
    // 1422 (mk215), 1435 (mk224), 1439 (mk227): 840c3592 a0128510 writes A1 <- A1 + 1 and e10 <- e12 + R1, no
    // jump, as 026003f7 4283ca00 .. (1421) does.  Only that word.
    if (wordsEq(bundle, &.{ 0x840C3592, 0xA0128510 })) {
        state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
        state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
        return true;
    }
    // 1423 (mk215), 1440 (mk227): 02c02012 a0000003 writes A6 <- R1 (0 with R1 0, 0x10 with R1 0x10), no
    // jump.  Only that word.
    if (wordsEq(bundle, &.{ 0x02C02012, 0xA0000003 })) {
        state.setA(6, state.r[1] & 0xFFFF);
        return true;
    }
    return false;
}

/// 1397, 1407 and 1417 to 1421: a band's starting registers.
pub fn bandStarts(state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1421 (mk214), 1435 (mk224): 026003f7 4283ca00 8c0a0ac0 writes s3 <- 0x1F, A1 <- A1 + 1 and e10 <- e12 +
    // R1 (kit 214's "+ 0x20" was e12's seed 0x10C0 with R1 0; 1439, mk227: e12 0x123, R1 0x10 gave 0x133) and
    // e14 <- old e10 - 1 (1446, mk235: e10 0x10A0 -> e14 0x109F; 4 -> 3 in sequence), no jump (fifteen
    // bundles after it ran once each; e7 1 / 3 / 5 alike). In kit 212 / 213's readout frame, with the readout
    // twelve nops on, it hung whatever s / e / R held: that effect is OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 })) {
        state.s[3] = 0x1F;
        state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
        state.e[14] = (state.e[10] -% 1) & 0xFFFF;
        state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
        return true;
    }
    // 1418 (mk203): 4c2e2107 writes s3 <- e8 - R1 (e8 0x64: R1 0 -> 0x64, R1 1 -> 0x63).  Only that word.
    if (wordsEq(bundle, &.{0x4C2E2107})) {
        state.s[3] = (state.e[8] -% state.r[1]) & M24;
        return true;
    }
    // 1419 (mk203): 9c05d935 24000506 sets p2, no jump (ladder, p all clear and the program's); e13 <-
    // #head[20:5] (0x2EC9) is x17's earlier reading, not in kit 203's slots. Only that word.
    if (wordsEq(bundle, &.{ 0x9C05D935, 0x24000506 })) {
        state.e[13] = (bundle[0] >> 5) & 0xFFFF;
        state.p[2] = 1;
        return true;
    }
    // 1417 (mk201, mk202): b0a07fd3 20001200 writes e9 <- #head[20:5] (0x3FE) and A1, no jump (ladder, p all
    // clear and the program's).  1518 (mk372): A1 <- A12, not the constant 0x2C0 gen.py's A12 gave (shifted
    // seeds: 0x160; packet 0's route: 0x480).
    if (wordsEq(bundle, &.{ 0xB0A07FD3, 0x20001200 })) {
        state.e[9] = (bundle[0] >> 5) & 0xFFFF;
        state.setA(1, state.readA(12));
        return true;
    }
    // 1407 (mk186): 4c054e17 c037281e 81699200 writes A6 <- R3, e2 <- #head[20:5] (0x2A70), e9 <- e9 - 1 and
    // p4 <- 1, no jump, with p all clear and the program's.  Only that word.
    if (wordsEq(bundle, &.{ 0x4C054E17, 0xC037281E, 0x81699200 })) {
        state.setA(6, state.r[3] & 0xFFFF);
        state.e[2] = (bundle[0] >> 5) & 0xFFFF;
        state.e[9] = (state.e[9] -% 1) & 0xFFFF;
        // mk196: p4 <- (new e9 > 0, signed): 0x108F / 0x3FD set it, 0 and 0xFFFF clear it.
        state.p[4] = @intFromBool(sx16(state.e[9]) > 0);
        return true;
    }
    if (state.p[9] != 0 and wordsEq(bundle, &.{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004 }))
        late.put(.a8_1397, (2 * state.readA(10)) & 0xFFFF);
    return false;
}

test "01768800 00580098 ..'s group writes A8 <- 2 * A10 before 81248eac reads it (1397)" {
    const group = [_]u32{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004, 0x00000017, 0x77018000, 0xA0000042, 0x81248EAC };
    for ([_]u32{ 0, 0x123 }) |a10| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(10, a10);
        state.setA(8, 1);
        state.p[9] = 1; // 0x914 jumps on p9 (ctl 3, w4[31:28])
        var prog: [0x18]u32 = @splat(0x40000005);
        @memcpy(prog[0..group.len], &group);
        _ = try runLinear(testing.allocator, &state, &prog);
        try testing.expectEqual(2 * a10, state.readA(8));
        // 0x91E: p9 <- R2 0 >= A8, the new A8 (silicon's p9 1 with A10 0).
        try testing.expectEqual(@as(u8, @intFromBool(a10 == 0)), state.p[9]);
    }
}

test "00000003 06000000 .. jumps q + 0x180 on p9 clear (1400, 1681)" {
    const w = [_]u32{ 0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000 };
    var clear = State{};
    defer clear.deinit(testing.allocator);
    try executeBundle(testing.allocator, &clear, &w);
    try testing.expectEqual(@as(?i32, 0x180), clear.pending_jmp_offset);
    var set = State{};
    defer set.deinit(testing.allocator);
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 9, 10, 12, 13, 14 }) |k| set.p[k] = 1;
    try executeBundle(testing.allocator, &set, &w);
    try testing.expectEqual(@as(?i32, null), set.pending_jmp_offset);
    for (1..16) |k| {
        var one = State{};
        defer one.deinit(testing.allocator);
        one.p[k] = 1;
        try executeBundle(testing.allocator, &one, &w);
        try testing.expectEqual(@as(?i32, if (k == 9) null else 0x180), one.pending_jmp_offset);
    }
}

test "00e02ff8 48010004 ..: s7 <- e5, A8 <- 0x17F, jumps q + 0x32 on p4 set (1401, 1682)" {
    const w = [_]u32{ 0x00E02FF8, 0x48010004, 0x41900001, 0x00000200 };
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 10, 12, 13, 14 }) |k| state.p[k] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1050), state.s[7]);
    try testing.expectEqual(@as(u32, 0x17F), state.readA(8));
    try testing.expectEqual(@as(?i32, 0x32), state.pending_jmp_offset);
    var clear = State{};
    defer clear.deinit(testing.allocator);
    try executeBundle(testing.allocator, &clear, &w);
    try testing.expectEqual(@as(?i32, null), clear.pending_jmp_offset);
    for (1..16) |k| {
        var one = State{};
        defer one.deinit(testing.allocator);
        one.p[k] = 1;
        try executeBundle(testing.allocator, &one, &w);
        try testing.expectEqual(@as(?i32, if (k == 4) 0x32 else null), one.pending_jmp_offset);
    }
}

test "00000003 00300120 .. crosses e3 / e4, clears s6, sets p9 (1402)" {
    const w = [_]u32{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x5000;
    state.e[4] = 0x1234;
    state.s[6] = 0x623;
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 10, 12, 13, 14, 5 }) |k| state.p[k] = 1;
    const p_before = state.p;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1233), state.e[3]);
    try testing.expectEqual(@as(u32, 0x5001), state.e[4]);
    try testing.expectEqual(@as(u32, 0), state.s[6]);
    var want = p_before;
    want[9] = 1;
    try testing.expectEqual(want, state.p);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    for ([_][2]u32{ .{ 0x0A03, 0x0A03 }, .{ 0x8123, 0xFF8123 } }) |c| {
        var all = State{};
        defer all.deinit(testing.allocator);
        all.p = @splat(1);
        all.e[3] = 0x1030;
        all.e[4] = 0x1040;
        try all.putY(testing.allocator, 0x1030, c[0]);
        try all.putY(testing.allocator, 0x1040, 0x0A04);
        try executeBundle(testing.allocator, &all, &w);
        try testing.expectEqual(c[1], all.s[6]);
        try testing.expectEqual(@as([16]u8, @splat(1)), all.p);
    }
}

test "190281e3 00180118 ..: s5 <- s6, s6 <- 0, e3 <- e4 + 1, e4 <- e3 - 1, p9 (1403)" {
    const w = [_]u32{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x5000;
    state.e[4] = 0x1234;
    state.s[5] = 0x523;
    state.s[6] = 0x623;
    state.p = @splat(1);
    try state.putY(testing.allocator, 0x1234, 0x8456);
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1235), state.e[3]);
    try testing.expectEqual(@as(u32, 0x4FFF), state.e[4]);
    try testing.expectEqual(@as(u32, 0x623), state.s[5]);
    try testing.expectEqual(@as(u32, 0xFF8456), state.s[6]);
    try testing.expectEqual(@as([16]u8, @splat(1)), state.p);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "990281e3 a0000119 .. shifts Y:[e3] through s6 / s5, looping on p9 (1404, mk185)" {
    const w = [_]u32{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 };
    const cases = [_]struct { p9: u8, e4: u32, s5: u32, s6: u32, e3: u32, e4_out: u32, a6: u32, p9_out: u8 }{
        .{ .p9 = 0, .e4 = 2, .s5 = 0x666, .s6 = 0x1110, .e3 = 0x1011, .e4_out = 1, .a6 = 0x261, .p9_out = 1 },
        .{ .p9 = 1, .e4 = 0, .s5 = 0x1110, .s6 = 0x1111, .e3 = 0x1012, .e4_out = 0xFFFE, .a6 = 0x262, .p9_out = 0 },
        .{ .p9 = 1, .e4 = 2, .s5 = 0x1111, .s6 = 0x1112, .e3 = 0x1013, .e4_out = 0xFFFF, .a6 = 0x263, .p9_out = 0 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (0..0x40) |i| try state.putY(testing.allocator, 0x1000 + @as(u32, @intCast(i)), 0x1100 + @as(u32, @intCast(i)));
        state.e[3] = 0x1010;
        state.e[4] = c.e4;
        state.setA(6, 0x260);
        state.s[5] = 0x555;
        state.s[6] = 0x666;
        state.p[9] = c.p9;
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(c.s5, state.s[5]);
        try testing.expectEqual(c.s6, state.s[6]);
        try testing.expectEqual(c.e3, state.e[3]);
        try testing.expectEqual(c.e4_out, state.e[4]);
        try testing.expectEqual(c.a6, state.readA(6));
        try testing.expectEqual(c.p9_out, state.p[9]);
    }
}

test "a2000010 be07636d: e11 - 1, e13 <- e15 + R1, no jump (1414, mk197)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[11] = 0x500;
    state.e[13] = 0x1234;
    state.e[15] = 0x2345;
    state.r[1] = 0x3001;
    try executeBundle(testing.allocator, &state, &.{ 0xA2000010, 0xBE07636D });
    try testing.expectEqual(@as(u32, 0x4FF), state.e[11]);
    try testing.expectEqual(@as(u32, 0x5346), state.e[13]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "18176ef0 41860000: e7 <- Y[e7], e12 <- R11 - 1 (1443, mk227)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x2869, 0x10);
    state.e[7] = 0x2869;
    state.r[11] = 0xB0;
    try executeBundle(testing.allocator, &state, &.{ 0x18176EF0, 0x41860000 });
    try testing.expectEqual(@as(u32, 0x10), state.e[7]);
    try testing.expectEqual(@as(u32, 0xAF), state.e[12]);
}

test "40054e0f a25e0961: R1 <- 0x2A70, e12 + 1 (1438, 1442, mk219, mk227)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x40054E0F, 0xA25E0961 });
    try testing.expectEqual(@as(u32, 0x2A70), state.r[1]);
    try testing.expectEqual(@as(u32, 0x10C1), state.e[12]);
}

test "026003f7 4283ca00 .. / 00000019 00040000 .. / 1142a817 b20ce19c ..: e14 and the band's last line (1446 - 1448, mk233 - mk235)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[10] = 4;
    state.r[1] = 0x2A70;
    try executeBundle(testing.allocator, &state, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 });
    try testing.expectEqual(@as(u32, 3), state.e[14]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 });
    try testing.expectEqual(@as(u32, 2), state.e[14]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    try testing.expectEqual(@as(?u32, 0x1F), state.getY(0x2A70));
    state.setA(1, 0x210);
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 3), state.e[12]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[14]);
    try executeBundle(testing.allocator, &state, &.{ 0x840C3592, 0xA0128510 });
    try executeBundle(testing.allocator, &state, &.{0x40C00748});
    for (0x2A70..0x2A74) |a| try testing.expectEqual(@as(?u32, 0x1F), state.getY(@intCast(a)));
    try testing.expectEqual(@as(?u32, null), state.getY(0x2A74));
    try testing.expectEqual(@as(u32, 0x2A73), state.e[10]);
    try testing.expectEqual(@as(u32, 0x213), state.readA(1));
}

test "1142a817 b20ce19c ..: e12 + 1; 1c833543 00000140 .. loops on itself (1436, 1437, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[12] = 0x123;
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 0x124), state.e[12]);
    const w1c833543 = [_]u32{ 0x1C833543, 0x00000140, 0x18008000, 0xC0800000, 0x00004838, 0x30310000 };
    state.e[1] = 0x1010;
    state.e[8] = 0x1080;
    state.p[4] = 0;
    try executeBundle(testing.allocator, &state, &w1c833543);
    try testing.expectEqual(@as(u32, 0x100F), state.e[1]);
    try testing.expectEqual(@as(u32, 0x1081), state.e[8]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &w1c833543);
    try testing.expectEqual(@as(?i32, 0), state.pending_jmp_offset);
}

test "84a00013 23ac6102: R1 <- e13 + R3; 00000d40 001c0140 .. swaps e1 / e8 (1433, 1434, mk223)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[13] = 0x11F;
    state.r[3] = 0x30;
    try executeBundle(testing.allocator, &state, &.{ 0x84A00013, 0x23AC6102 });
    try testing.expectEqual(@as(u32, 0x14F), state.r[1]);
    const w00000d40 = [_]u32{ 0x00000D40, 0x001C0140, 0x28010018, 0x80800183, 0x40000231, 0x4F800018, 0x00707062 };
    state.e[1] = 0x1010;
    state.e[8] = 0x1080;
    state.setA(12, 0x2C0);
    try executeBundle(testing.allocator, &state, &w00000d40);
    try testing.expectEqual(@as(u32, 0x107F), state.e[1]);
    try testing.expectEqual(@as(u32, 0x1011), state.e[8]);
    try testing.expectEqual(@as(u32, 0x2C0), state.readA(8));
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &w00000d40);
    try testing.expectEqual(@as(?i32, 7), state.pending_jmp_offset);
}

test "kit readout: k << 28 | 01500017 copies R6 <- A_k (1477)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(5, 0x250);
    try executeBundle(testing.allocator, &state, &.{ 0x51500017, 0x40000000, 0x400000C0 });
    try testing.expectEqual(@as(u32, 0x250), state.r[6]);
}

test "005001c3 00480008 ..: e1 <- Y[e1], p3 <- 1, jump + 0x12 on p3 (1469, mk284 - mk292)" {
    for ([_]u8{ 0, 1 }) |p3| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try state.putY(testing.allocator, 0x2EC4, 0x77);
        state.e[1] = 0x2EC4;
        state.p[3] = p3;
        try executeBundle(testing.allocator, &state, &.{ 0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010 });
        try testing.expectEqual(@as(u32, 0x77), state.e[1]);
        try testing.expectEqual(@as(u8, 1), state.p[3]);
        try testing.expectEqual(if (p3 != 0) @as(?i32, 0x12) else null, state.pending_jmp_offset);
    }
}

test "42e40227: e1 += 1, R11 <- e1 (1470, mk295)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 5;
    state.r[11] = 0x20;
    try executeBundle(testing.allocator, &state, &.{0x42E40227});
    try testing.expectEqual(@as(u32, 6), state.e[1]);
    try testing.expectEqual(@as(u32, 6), state.r[11]);
}

test "18c5daf7 c00e0000 .. / 00c5d899 02142000 .. / 1c000015 26c383a0: the pass test (1471 - 1473, mk294 - mk299)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(12, 0x2C0);
    state.r[11] = 5;
    state.r[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x18C5DAF7, 0xC00E0000, 0x8360040A });
    try testing.expectEqual(@as(u32, 0x2ED7), state.e[4]);
    try testing.expectEqual(@as(u32, 5), state.s[6]);
    try testing.expectEqual(@as(u32, 5), state.readA(12));
    for ([_][2]u32{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 1 }, .{ 0x2C0, 1 } }) |c| {
        state.setA(12, c[0]);
        state.e[1] = 3;
        state.s[6] = 7;
        try executeBundle(testing.allocator, &state, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 });
        try testing.expectEqual(@as(?u32, 7), state.getY(0x2ED7));
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[4]);
        try testing.expectEqual(@as(u32, 3), state.s[6]);
        try testing.expectEqual(@as(u32, 0x2EC4), state.e[1]);
    }
    state.r[6] = 0x3006; // 1773
    state.e[1] = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 });
    try testing.expectEqual(@as(u8, 0), state.p[4]);
    for ([_][2]u8{ .{ 1, 0 }, .{ 0, 1 } }) |c| {
        state.p[4] = c[0];
        state.p[3] = 1 - c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x1C000015, 0x26C383A0 });
        try testing.expectEqual(c[1], state.p[3]);
        try testing.expectEqual(@as(?u32, 3), state.getY(0x2EC4));
    }
}

test "0d0999cb: p3 <- p3 & p8 (1465, mk276)" {
    for ([_][3]u8{ .{ 1, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 1, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[3] = c[0];
        state.p[8] = c[1];
        try executeBundle(testing.allocator, &state, &.{0x0D0999CB});
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(c[1], state.p[8]);
    }
}

test "618000eb / 6040d9eb: jump when p8 is clear (1474, 1475, mk305 - mk308)" {
    for ([_]u8{ 0, 1 }) |p8| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[8] = p8;
        try executeBundle(testing.allocator, &state, &.{0x618000EB});
        try testing.expectEqual(if (p8 == 0) @as(?i32, 7) else null, state.pending_jmp_offset);
        state.pending_jmp_offset = null;
        try executeBundle(testing.allocator, &state, &.{0x6040D9EB});
        try testing.expectEqual(if (p8 == 0) @as(?i32, 0x6CF) else null, state.pending_jmp_offset);
    }
}

test "9c05d895 660003c0: e1 <- 0x2EC4, p3 <- !p8 (1464, mk272 - mk293)" {
    for ([_][3]u8{ .{ 1, 1, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 1 }, .{ 0, 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[3] = c[0];
        state.p[8] = c[1];
        state.p[4] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x9C05D895, 0x660003C0 });
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(@as(u32, 0x2EC4), state.e[1]);
    }
}

test "300000f6 17065380 ..: s6 <- e8 - R6, s7 <- s7 >> s6 (1462, 1746, mk271)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 9;
    state.r[6] = 0xFFE4;
    state.s[7] = 0x723;
    state.s[6] = 0x623;
    try executeBundle(testing.allocator, &state, &.{ 0x300000F6, 0x17065380, 0x6E002034 });
    try testing.expectEqual(@as(u32, 0x25), state.s[6]);
    try testing.expectEqual(@as(u32, 0), state.s[7]);
}

test "00c00019 66041006 .. / 00e00018 08428004 ..: X[A12] <- s6, A12 <- A8; s7 <- X[A12] (1460, 1461, mk269, mk270)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putX(testing.allocator, 0x480, 0x1111);
    try state.putX(testing.allocator, 0x481, 0x2222);
    state.s[6] = 0x55;
    state.e[3] = 0x1F;
    state.r[6] = 0xFFE4;
    state.setA(12, 0x480);
    state.setA(8, 0x481);
    state.e[1] = 0x2A71;
    try executeBundle(testing.allocator, &state, &.{ 0x00C00019, 0x66041006, 0x02D80000, 0x06543000 });
    try testing.expectEqual(@as(?u32, 0x55), state.getX(0x480));
    try testing.expectEqual(@as(u32, 3), state.s[6]);
    try testing.expectEqual(@as(u32, 0x481), state.readA(12));
    try executeBundle(testing.allocator, &state, &.{ 0x00E00018, 0x08428004, 0x0002AC00, 0x02040000 });
    try testing.expectEqual(@as(u32, 0x2222), state.s[7]);
    try testing.expectEqual(@as(u32, 0x2A72), state.e[1]);
    try testing.expectEqual(@as(u32, 0x482), state.readA(8));
}

test "1d0330e3 00000018 ..: s6 <- s7 >> s6 rounded, e3 <- Y[e1], a jump to itself on p4 (1457, 1746)" {
    const w1d0330e3 = [_]u32{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010 };
    for ([_][3]u32{
        .{ 0x2929DC, 3, 0x05253C }, .{ 0x2929DC, 5, 0x01494F },   .{ 0xF9A680, 1, 0xFCD340 },
        .{ 0xF9A680, 3, 0xFF34D0 }, .{ 0xF9A680, 0xB, 0xFFFF35 }, .{ 0x005175, 1, 0x0028BB },
        .{ 0x005175, 0xA, 0x14 },   .{ 0x000123, 0xA, 0 },        .{ 0x005175, 0, 0x5175 },
        .{ 0x005175, 0x623, 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try state.putY(testing.allocator, 0x1010, 0x6601);
        state.e[1] = 0x1010;
        state.e[5] = 0x1050;
        state.s[7] = c[0];
        state.s[6] = c[1];
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(c[2], state.s[6]);
        try testing.expectEqual(@as(u32, 0x6601), state.e[3]);
        try testing.expectEqual(@as(u32, 0x104F), state.e[5]);
        try testing.expectEqual(@as(u8, 1), state.p[4]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(@as(?i32, 0), state.pending_jmp_offset);
        state.pending_jmp_offset = null;
        state.e[5] = 0;
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(@as(u32, 0xFFFF), state.e[5]);
        try testing.expectEqual(@as(u8, 0), state.p[4]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "1c007ff6 10870606 ..: s6 <- -s6, A12 <- A8, e8 <- 0x3FF (1456, mk258)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[6] = 0x1F;
    state.setA(8, 0x480);
    try executeBundle(testing.allocator, &state, &.{ 0x1C007FF6, 0x10870606, 0x4C000140 });
    try testing.expectEqual(@as(u32, 0xFFFFE1), state.s[6]);
    try testing.expectEqual(@as(u32, 0x480), state.readA(12));
    try testing.expectEqual(@as(u32, 0x3FF), state.e[8]);
}

test "10c00137 9006a800 ..: e5 <- e8 - 1, e8 <- 9, s6 <- e3 + R6 (1455, mk256, mk257)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 0x2800;
    state.e[3] = 0x1030;
    state.r[6] = 0x46;
    state.setA(8, 0x280);
    try executeBundle(testing.allocator, &state, &.{ 0x10C00137, 0x9006A800, 0x8C080839 });
    try testing.expectEqual(@as(u32, 0x27FF), state.e[5]);
    try testing.expectEqual(@as(u32, 9), state.e[8]);
    try testing.expectEqual(@as(u32, 0x281), state.readA(8));
    try testing.expectEqual(@as(u32, 0x1076), state.s[6]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
}

test "00000122 00000108 ..: e1 + 1, R6 <- s6 + 3, s7 <- X[A12] (1454, mk251 - mk255)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x2A70;
    state.s[6] = 0x1F;
    state.setA(12, 0x2C0);
    try state.putX(testing.allocator, 0x2C0, 0x2208);
    try executeBundle(testing.allocator, &state, &.{ 0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C });
    try testing.expectEqual(@as(u32, 0x2A71), state.e[1]);
    try testing.expectEqual(@as(u32, 0x22), state.r[6]);
    try testing.expectEqual(@as(u32, 0x2208), state.s[7]);
}

test "00200014 b2e40f02: e7 + 1, R2 <- e7 + 1 (1430, 1444, mk220, mk231)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[7] = 3;
    state.s[1] = 0x64;
    try executeBundle(testing.allocator, &state, &.{ 0x00200014, 0xB2E40F02 });
    try testing.expectEqual(@as(u32, 4), state.e[7]);
    try testing.expectEqual(@as(u32, 4), state.r[2]);
    try testing.expectEqual(@as(u32, 0), state.s[1]);
}

test "a run of words: a signed minimum over Y[e2 ..] (1449, mk237 - mk239)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (0..10) |i| try state.putY(testing.allocator, @intCast(0x2A70 + i), @intCast((0x10000 - (i + 1)) & 0xFFFF));
    state.e[2] = 0x2A70;
    state.e[9] = 5;
    const w0000000300340108 = [_]u32{ 0x00000003, 0x00340108, 0x78008000, 0x14800000, 0x00004834, 0x30310000 };
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &w0000000300340108));
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &w0000000300340108);
    try testing.expectEqual(@as(u32, 0x2A78), state.e[8]);
    try testing.expectEqual(@as(u32, 0xFFFFF8), state.s[6]);
    try testing.expectEqual(@as(u32, 0xFFFFF8), state.s[7]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[3]);
    try testing.expectEqual(@as(u32, 0x2A70), state.e[1]);
    try testing.expectEqual(@as(u8, 0), state.p[4]);
    try testing.expectEqual(@as(?i32, 0x16), state.pending_jmp_offset);
}

test "a run of words: the 14012808 fall-through (1424 - 1428, mk215, mk216)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[3] = 5;
    state.setA(1, 0x300);
    state.e[3] = 0x2000;
    state.e[7] = 0x20;
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 });
    try testing.expectEqual(@as(u32, 6), state.r[3]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    state.p[5] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 0x300), state.readA(5));
    try testing.expectEqual(@as(u8, 0), state.p[5]); // 1523: e14 0 -> 0xFFFF, not > 0
    try executeBundle(testing.allocator, &state, &.{0x40C00748});
    state.r[2] = 0x20;
    try executeBundle(testing.allocator, &state, &.{ 0x000001C0, 0xCCF00318, 0x00008243, 0x20000001, 0x02000060, 0x00200008, 0x00000000 });
    try testing.expectEqual(@as(u32, 0x2020), state.e[3]);
    try testing.expectEqual(@as(u32, 0x2020), state.r[1]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
    try testing.expectEqual(@as(?i32, -0xCC4), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    state.r[11] = 0xB0;
    state.e[7] = 4;
    try executeBundle(testing.allocator, &state, &.{0x42ED60E7});
    try testing.expectEqual(@as(u32, 0xB4), state.r[11]);
}

test "a2000010 be07636d: p1 <- (new e11 > 0) (1429, mk217)" {
    for ([_][2]u32{ .{ 2, 1 }, .{ 1, 0 }, .{ 0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[11] = c[0];
        state.p[1] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0xA2000010, 0xBE07636D });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[1]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "840c3592 a0128510: A1 + 1, e10 <- e12; 02c02012 a0000003: A6 <- 0 (1422, 1423, 1435, mk215, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x210);
    state.setA(6, 0x260);
    state.e[10] = 0x10A0;
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x840C3592, 0xA0128510 });
    try executeBundle(testing.allocator, &state, &.{ 0x02C02012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x211), state.readA(1));
    try testing.expectEqual(@as(u32, 0x10C0), state.e[10]);
    try testing.expectEqual(@as(u32, 0), state.readA(6));
}

test "026003f7 4283ca00 ..: s3 <- 0x1F, A1 + 1, e10 <- e12 (1421, 1435, mk214, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x1023;
    state.setA(1, 0x210);
    state.e[10] = 0x10A0;
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 });
    try testing.expectEqual(@as(u32, 0x1F), state.s[3]);
    try testing.expectEqual(@as(u32, 0x211), state.readA(1));
    try testing.expectEqual(@as(u32, 0x10C0), state.e[10]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "4c2e2107: s3 <- e8 - R1 (1418, mk203)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 0x64;
    state.r[1] = 1;
    try executeBundle(testing.allocator, &state, &.{0x4C2E2107});
    try testing.expectEqual(@as(u32, 0x63), state.s[3]);
}

test "9c05d935 24000506: p2 <- 1, e13 <- 0x2EC9 (1419, mk203)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x9C05D935, 0x24000506 });
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    try testing.expectEqual(@as(u32, 0x2EC9), state.e[13]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "b0a07fd3 20001200: e9 <- 0x3FE, A1 <- A12 (1417, 1518)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[9] = 0x2ED3;
    state.setA(1, 0x500);
    state.setA(12, 0x160);
    try executeBundle(testing.allocator, &state, &.{ 0xB0A07FD3, 0x20001200 });
    try testing.expectEqual(@as(u32, 0x3FE), state.e[9]);
    try testing.expectEqual(@as(u32, 0x160), state.readA(1));
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "70848017 43000140 ..: R2 <- -e10, A9 <- R2 + A7, jump back on p2 (1416, mk200)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[2] = 0x1234;
    state.e[10] = 0x10A0;
    state.setA(7, 0x270);
    try executeBundle(testing.allocator, &state, &.{ 0x70848017, 0x43000140, 0x41FB4644 });
    try testing.expectEqual(@as(u32, 0xEF60), state.r[2]);
    try testing.expectEqual(@as(u32, 0x14A4), state.readA(9));
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x70848017, 0x43000140, 0x41FB4644 });
    try testing.expectEqual(@as(u32, 0xF1D0), state.readA(9));
    try testing.expectEqual(@as(?i32, -0x13), state.pending_jmp_offset);
}

test "078001c3 00000050 ..: R2 <- s1, e10 <- s1, A3 <- A1, p2 (1415, mk198)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.setA(1, 0x210);
    state.e[12] = 2;
    try executeBundle(testing.allocator, &state, &.{ 0x078001C3, 0x00000050, 0x01464000, 0x56100001, 0x00004006, 0x80302410 });
    try testing.expectEqual(@as(u32, 0x123), state.r[2]);
    try testing.expectEqual(@as(u32, 0x123), state.e[10]);
    try testing.expectEqual(@as(u32, 0x210), state.readA(3));
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "9c000016 00850003 .. stores Y:[e5] <- s7, e8 <- s15 (1413, mk196)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[5] = 0x2ECC;
    state.e[8] = 0x2EC9;
    state.s[7] = 0x723;
    state.s[15] = 0xF23;
    try executeBundle(testing.allocator, &state, &.{ 0x9C000016, 0x00850003, 0xFEB50007 });
    try testing.expectEqual(@as(?u32, 0x723), state.getY(0x2ECC));
    try testing.expectEqual(@as(u32, 0xF23), state.e[8]);
    try testing.expectEqual(@as(u32, 0x2ECC), state.e[5]);
}

test "4c054e17 c037281e ..'s p4 is the decremented e9 > 0 (1407, mk196)" {
    for ([_][2]u32{ .{ 0x3FE, 1 }, .{ 1, 0 }, .{ 0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[9] = c[0];
        state.p[4] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x4C054E17, 0xC037281E, 0x81699200 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[4]);
    }
}

test "0c054e17 18069200 ..: A6 <- A12, e3 <- 0x2A70, e4 - 1, p9 (1408, mk187)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(12, 0x2C0);
    state.setA(6, 0x260);
    state.e[3] = 0x1030;
    state.e[4] = 0x1040;
    try executeBundle(testing.allocator, &state, &.{ 0x0C054E17, 0x18069200, 0x80540300 });
    try testing.expectEqual(@as(u32, 0x2C0), state.readA(6));
    try testing.expectEqual(@as(u32, 0x2A70), state.e[3]);
    try testing.expectEqual(@as(u32, 0x103F), state.e[4]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "0000f800 01800018 ..: s7 <- 0x1F, e3 <- Y:[e3], jumps to q + 0x60 on p4 (1409, mk189, kit 596)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x2EC7;
    try state.putY(testing.allocator, 0x2EC7, 0x4321);
    state.r[3] = 0x3003;
    state.e[5] = 0x2ECC;
    try executeBundle(testing.allocator, &state, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C });
    try testing.expectEqual(@as(u32, 0x1F), state.s[7]);
    try testing.expectEqual(@as(u32, 0x4321), state.e[3]);
    try testing.expectEqual(@as(u32, 0x3003), state.r[3]);
    try testing.expectEqual(@as(u32, 0x2ECC), state.e[5]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C });
    try testing.expectEqual(@as(?i32, 0x60), state.pending_jmp_offset);
}

test "4c054e17 c037281e ..: A6 <- R3, e2 <- 0x2A70, e9 - 1, p4 (1407, mk186)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[3] = 0x3003;
    state.e[9] = 0x1090;
    try executeBundle(testing.allocator, &state, &.{ 0x4C054E17, 0xC037281E, 0x81699200 });
    try testing.expectEqual(@as(u32, 0x3003), state.readA(6));
    try testing.expectEqual(@as(u32, 0x2A70), state.e[2]);
    try testing.expectEqual(@as(u32, 0x108F), state.e[9]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "a run of words: the loop runs E + p9-at-0xA16 steps (1411, mk192, mk193)" {
    const a16 = [_]u32{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 };
    const w190281e3 = [_]u32{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 };
    const a22 = [_]u32{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 };
    const a28 = [_]u32{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 };
    const cases = [_]struct { p9: u8, e: u32, e3: u32, a6: u32 }{
        .{ .p9 = 0, .e = 0x20, .e3 = 0x2A92, .a6 = 0x4A1 },
        .{ .p9 = 1, .e = 0x20, .e3 = 0x2A93, .a6 = 0x4A2 },
        .{ .p9 = 1, .e = 5, .e3 = 0x2A78, .a6 = 0x487 },
        .{ .p9 = 1, .e = 1, .e3 = 0x2A74, .a6 = 0x483 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (0..0x40) |i| try state.putY(testing.allocator, 0x2A70 + @as(u32, @intCast(i)), 0x1100 + @as(u32, @intCast(i)));
        state.e[3] = 0x2A70;
        state.e[4] = c.e;
        state.setA(6, 0x480);
        state.p[9] = c.p9;
        for ([_][]const u32{ &a16, &w190281e3, &a22, &a28 }) |b| try executeBundle(testing.allocator, &state, b);
        try testing.expectEqual(c.e3, state.e[3]);
        try testing.expectEqual(c.a6, state.readA(6));
        try testing.expectEqual(c.e3 - 0x1971, state.s[6]);
        try testing.expectEqual(@as(u8, 0), state.p[9]);
    }
    var dead = State{};
    defer dead.deinit(testing.allocator);
    dead.e[3] = 0x2A70;
    dead.e[4] = 0x20;
    dead.p[9] = 1;
    for ([_][]const u32{ &a16, &w190281e3, &a22 }) |b| try executeBundle(testing.allocator, &dead, b);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &dead, &.{0x40000005}));
}

test "1e000019 500d0603 .. steps A6, 86000019 00061214 .. loads e4 <- R3 + 0x13C8 (1405, 1406)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(6, 0x260);
    state.e[3] = 0x1030;
    state.e[4] = 0x1040;
    try executeBundle(testing.allocator, &state, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 });
    try testing.expectEqual(@as(u32, 0x261), state.readA(6));
    try testing.expectEqual(@as(u32, 0x1040), state.e[4]);
    state.r[3] = 0x3003;
    try executeBundle(testing.allocator, &state, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 });
    try testing.expectEqual(@as(u32, 0x43CB), state.e[4]);
    state.r[3] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 });
    try testing.expectEqual(@as(u32, 0x13C8), state.e[4]);
    try testing.expectEqual(@as(u32, 0x1030), state.e[3]);
    try testing.expectEqual(@as(u32, 0x261), state.readA(6));
}

test "1d0330e3 00000018 .. on p4 runs the next two bundles e5 + 1 times (1459, kit 268)" {
    const inc1: u32 = 0x40000007 | 1 << 22 | 14 << 17 | 1 << 13;
    const inc2: u32 = 0x40000007 | 2 << 22 | 14 << 17 | 2 << 13;
    const inc3: u32 = 0x40000007 | 3 << 22 | 14 << 17 | 3 << 13;
    const prog = [_]u32{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010, inc1, inc2, inc3 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0, 0);
    state.p[4] = 1;
    state.e[5] = 2;
    _ = try runFrom(testing.allocator, &state, &prog, 0, 200);
    try testing.expectEqual(@as(u32, 3), state.r[1]);
    try testing.expectEqual(@as(u32, 3), state.r[2]);
    try testing.expectEqual(@as(u32, 1), state.r[3]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[5]);
}
