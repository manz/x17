//! Word-exact rules read whole: calls, loads, counts and the scale loops.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const wordsEq = num_zig.wordsEq;

const slots_zig = @import("slots.zig");
const executeSlots = slots_zig.executeSlots;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const transform_zig = @import("transform.zig");
const aac1631 = transform_zig.aac1631;
const aac1643 = transform_zig.aac1643;
const aacLoops = transform_zig.aacLoops;
const copyLoop1676 = transform_zig.copyLoop1676;
const shift1749 = transform_zig.shift1749;

const x16_zig = @import("x16.zig");
const x16Call = x16_zig.x16Call;

/// 1588, 1796 to 1826: calls, the short windows' header and the group lengths.
pub fn callsAndWindows(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1588 (ck50, kit 443): x17 00029dd7 37208000 a0355202 (S1[22:20] = 010, read as 457's stop) is a call to
    // the arm's base + S2[21:9] = 40229286, whose first word loads A1 = 0x1494 (silicon's A1 after it; e1 <-
    // #h[20:5] = 0x14EE before).  Delay bundles as 923's call, unmeasured.  Whether other stop-row words call
    // is OPEN.  Only that word.  1599 (ck59, kit 457): it also stores Y:[e1] <- s7 before the e1 write, like
    // the st.wr run around it. 1659 (k526, pkt_k1): 80029e76 01200000 .. call 80029e76 01200000 80332600 also
    // does e1 <- #h[20:5] = 0x14F3, as 00029dd7 37208000 ..'s (without its Y:[e1] <- s7: Y:0 stays 0):
    // 20029e4f 20c38000's st.wr then puts s6 at Y:0x14F3 (silicon 1), not Y:[0].  Only that word. 1796:
    // 00025536 01080002 81fa6400 and 80025516 01080000 .. 80025516 01080000 81fa3800 load e<w1[1:0], h[31]>
    // with #h[20:5] and jump by the signed S2[22:9], their next two words the delay slots: the window's
    // length class goes to Y:0x12A9 and Y:0x12A8 and the call's tail goes on at 50144830 4416022c and
    // 08167808.  INFERRED from the arms beside them and Y:0x12A9 = 2 at packet 4's end.
    if (wordsEq(bundle, &.{ 0x00025536, 0x01080002, 0x81FA6400 }) or wordsEq(bundle, &.{ 0x80025516, 0x01080000, 0x81FA3800 })) {
        state.e[((bundle[1] & 3) << 1) | (bundle[0] >> 31)] = (bundle[0] >> 5) & 0xFFFF;
        const off: u14 = @truncate(bundle[2] >> 9);
        state.pending_jmp_offset = @as(i14, @bitCast(off));
        return true;
    }
    if (wordsEq(bundle, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 }) and state.p[1] != 0) {
        state.pending_jmp_offset = 0x1AF2 - 0x1AC0; // 1805
    }
    // 1812 (kit 616, p1 to p15 one at a time): 00000016 01000040 20008a1c jumps q + S2[21:9] on p2: the short
    // windows' max_sfb and grouping.
    if (state.p[2] != 0 and wordsEq(bundle, &.{ 0x00000016, 0x01000040, 0x20008A1C })) {
        state.pending_jmp_offset = 0x1FC4 - 0x1F7F;
    }
    // 1818 (kit 618): 00018410 00020000 reads 1 stream bit into s3 (ms_used, a band a pass) and jumps to
    // itself while p4 is set, its delay slots 28000012 a8551535's store and a nop: its offset is 0 (1833).
    if (wordsEq(bundle, &.{ 0x00018410, 0x00020000 })) {
        state.s[3] = streamBits(state, 1) orelse return true;
        if (state.p[4] != 0) state.pending_jmp_offset = 0;
        return true;
    }
    // 1825 (kit 620): 21510017 171000c0 40000110: s1 <- e6 - R8, R8 <- A2 (0xFFE058 and 0xFFF738; the next
    // group's first window less this one's).  No generic form.
    if (wordsEq(bundle, &.{ 0x21510017, 0x171000C0, 0x40000110 })) {
        state.s[1] = @truncate(@as(u64, @bitCast(sx16(state.e[6]) - sx16(state.r[8]))) & M24);
        state.r[8] = state.readA(2) & 0xFFFF;
        return true;
    }
    // 1826 (kit 620): 50860004 1fc8052b ..'s e6 <- R10 + 0x10C0, the group lengths' cells; no jump, p all 0
    // or all 1, and nothing else in the 69 slots.
    if (wordsEq(bundle, &.{ 0x50860004, 0x1FC8052B, 0x10000000, 0, 0, 0x01000000 })) {
        state.e[6] = (state.r[10] +% 0x10C0) & 0xFFFF;
        return true;
    }
    // 1821: 00000019 0002a370 42000082 d4000900 is 00000019 0002a370 ..'s word but for w2[30:29], and arms
    // the halt deadline (kit 619's rows stop at their third store).  INFERRED: the same slots.
    if (wordsEq(bundle, &.{ 0x00000019, 0x0002A370, 0x42000082, 0xD4000900 })) {
        try executeSlots(gpa, state, &.{ 0x00000019, 0x0002A370, 0x22000082, 0xD4000900 });
        return true;
    }
    // 1816 (kit 617, p1 to p8 one at a time, a sled after it): 00000817 30004008 .. jumps q + 7 with p1 clear
    // (the window joins the group before it), over 00040450 40174000's store of a new group's first window.
    if (state.p[1] == 0 and wordsEq(bundle, &.{ 0x00000817, 0x30004008, 0x4001C400 })) {
        state.pending_jmp_offset = 7;
    }
    if (wordsEq(bundle, &.{ 0x80029E76, 0x01200000, 0x80332600 })) {
        state.e[1] = (bundle[0] >> 5) & 0xFFFF;
        try x16Call(state, bundle);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00029DD7, 0x37208000, 0xA0355202 })) {
        try state.putY(gpa, state.e[1], state.s[7] & 0xFFFF);
        state.e[1] = (bundle[0] >> 5) & 0xFFFF;
        try x16Call(state, bundle);
        return true;
    }
    return false;
}

/// 1498, 1562 and 1563: jumps on one flag with a sum or a load.
pub fn jumpsOnFlags(state: *State, bundle: []const u32) RunError!bool {
    // 1397 (mk174-mk176): 01768800 00580098 .. with its delay bundles (00000017 77018000 .. x17.ms, 81248eac
    // pcond) leaves A8 <- 2 * A10 (A_k = 1 << k gave 0x800; A all 0 gave 0; s / e / R inert). It lands before
    // 81248eac's pcond reads A8: silicon's p9 at 00000016 01181848 .. is 1 (R2 0 >= A8 0). Modelled at the
    // end of 01768800 00580098 ..'s bundle; which of the three words carries it, and A8 when 01768800
    // 00580098 ..'s jump (on p9) is not taken, are OPEN. 1498 (mk340, mk341): 609e1017 00000d32 6001e004
    // never jumps and writes e4 and R1 <- (R12 + 0x13C2) & 0xFFFF (0x13C2 = w0[26:11]; R12 0xFFFF gave
    // 0x13C1; e7 inert), whatever p.  1499 (mk340, mk344): on p6 it also jumps to q + 7: kit 340's dumps fit
    // + 7, + 13 or + 14 only, and mk338's forward frame read 0xFFFF, which + 7 .. + 9 give.
    if (wordsEq(bundle, &.{ 0x609E1017, 0x00000D32, 0x6001E004 })) {
        const v = (state.r[12] +% ((bundle[0] >> 11) & 0xFFFF)) & 0xFFFF;
        state.e[4] = v;
        state.r[1] = v;
        if (state.p[6] != 0) state.pending_jmp_offset = 7;
        return true;
    }
    // 1562 (kits 411, 412): x18 00000018 46a40004 17000a0c a4001004 loads A8 <- Y:[e2] (old e2; 0x520 from
    // Y:[0x200]), writes e2 <- R2 - 0xA (16 bits; R2 0 / 0x100 / 0x3002 / 0x1122) and jumps on p8 (p_k = bit
    // 3 of k alone jumped) to q + w1[29:18] = q + 0x1A9 (the partial frame lands in R2's store), x19's jump
    // field.  Fields of the loads and the - 0xA OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000018, 0x46A40004, 0x17000A0C, 0xA4001004 })) {
        const y = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        state.e[2] = (state.r[2] -% 0xA) & 0xFFFF;
        state.setA(8, y);
        if (state.p[8] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
        return true;
    }
    // 1563 (kits 411, 412): x19 10000019 1b880318 00020000 ec000001 writes R2 <- R2 + e6 (16 bits, two seed
    // sets) and jumps on p3 (p_k = bit 0 / 1 of k jumped, bits 2 / 3 did not) to q + w1[29:18] = q + 0x6E2
    // (000000ef a0201058), 1562's field.  Only that word.
    if (wordsEq(bundle, &.{ 0x10000019, 0x1B880318, 0x00020000, 0xEC000001 })) {
        state.r[2] = (state.r[2] +% state.e[6]) & 0xFFFF;
        if (state.p[3] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
        return true;
    }
    return false;
}

/// 1485 and 1567 to 1572: loads and counts beside the generic decode, and 1500's load.
pub fn loadsBeside(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1567 (kits 411, 412): x19 10000019 082c0010 00000200 64240000 also loads e2 <- Y:[e2] (0x520 from
    // Y:[0x200] with 402's presets, R 0 / 0x100), after the generic handler. Only that word.
    if (wordsEq(bundle, &.{ 0x10000019, 0x082C0010, 0x00000200, 0x64240000 })) late.put(.w10000019_y, (state.getY(state.e[2]) orelse 0) & 0xFFFF);
    // 1568 (kit 414, ck38): x17 00000017 00028039 61915008 also loads e2 <- Y:[e5] (0x550 from Y:[0x500] with
    // 402's presets, R 0 / 0x100; the route's 0x400 at 42ed6047), after the generic handler.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000017, 0x00028039, 0x61915008 })) late.put(.w00000017_y, (state.getY(state.e[5]) orelse 0) & 0xFFFF);
    // 1485 (mk329, mk330), 1570 (kits 415, 416): 00000003 00000000 0798e000 1860000c 0002c000 00200120 writes
    // p7 <- (old A12 != 1): 0 for A12 = 1 alone among 0, 2-5, 7, 8, 0x11, 0x101, 0xC00, 0xC01, 0x880, 0x881,
    // 0x7FFF-0x8001, 0xFFFE, 0xFFFF; X:[A12] and R12 do not move it.  Its A fn w2[26:22] = 30 is x - i on
    // x03.agu (1225), so i = 1 (inferred); no other p moves.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000003, 0, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120 }))
        late.put(.w00000003_p7, @intFromBool(state.readA(12) & 0xFFFF != 1));
    // 1572 (kit 417): a run of words words, each measured alone on two seed sets and with 402's presets, p
    // all 0 and all 1.  Their jumps (00200016 04005000 .., 00200016 03005000 .. at p all 1) are OPEN. x19
    // 00007ff9 00540005 05010001 0c560000: e5 <- #h[20:5] (0x3FF), A10 <- A12. 1769 (ck149): and
    // Y:[e<w3[28:25]>] <- s1 (8014206b found 0x12, the first channel's exponent, at Y:0x13C9 = e6; the source
    // is INFERRED: s1 alone held it).
    if (wordsEq(bundle, &.{ 0x00007FF9, 0x00540005, 0x05010001, 0x0C560000 })) {
        const a12 = state.readA(12);
        try state.putY(gpa, state.e[(bundle[3] >> 25) & 0xF], state.s[1] & 0xFFFF);
        state.e[5] = (bundle[0] >> 5) & 0xFFFF;
        state.setA(10, a12);
        return true;
    }
    // 80000015 a96aa882, 050098f5 a80aa800 and 050098f5 a60aa800: e<S[16:13]> (e5) <- e - 1 and p<S[28:25]>
    // (p4, p4, p3) <- (new e > 0, signed 16; only positive counts measured), after the generic handler (0xC2E
    // / 050098f5 a60aa800's s1 <- 0 is generic); 80000015 a96aa882 also loads s1 <- X:[A10] (0x7A0 from 402's X:[0xA00]).
    if (wordsEq(bundle, &.{ 0x80000015, 0xA96AA882 })) late.put(.x15_step, (state.getX(state.readA(10)) orelse 0) & M24);
    if (wordsEq(bundle, &.{ 0x050098F5, 0xA80AA800 }) or wordsEq(bundle, &.{ 0x050098F5, 0xA60AA800 })) late.put(.x15_step, null);
    // x19 00000019 20040004 1ed10521 0a040000: A8 <- A8 + 1 (0x281 / 0x141 / 0x801), where the generic
    // handler wrote 0.
    if (wordsEq(bundle, &.{ 0x00000019, 0x20040004, 0x1ED10521, 0x0A040000 })) late.put(.w00000019_a8, state.readA(8));
    // 12227916 00545500 e61a2830 also writes e5 <- #h[20:5] (0x13C8), after the generic handler (its s1 <-
    // X:[A8] and s5 <- s3 + 3 x17 already has).
    if (wordsEq(bundle, &.{ 0x12227916, 0x00545500, 0xE61A2830 })) late.add(.w12227916);
    // x16 0e207ff6 00251230 e2560000: s1 <- Y:[e2] (0x520 from 402's Y:[0x200]), s2 <- 0, e2 <- #h[20:5]
    // (0x3FF); no jump at p all 1.
    if (wordsEq(bundle, &.{ 0x0E207FF6, 0x00251230, 0xE2560000 })) {
        state.s[1] = sx16To24((state.getY(state.e[2]) orelse 0) & 0xFFFF);
        state.s[2] = 0;
        state.e[2] = (bundle[0] >> 5) & 0xFFFF;
        return true;
    }
    // 1500 (mk342 - mk344): x03 00000003 07880000 1dc90000 20200000 0000c838 31a18020 loads Y:[e4] into s7
    // (sign-extended), R4 and A4 (16 bits) and sets p8 (only e4 of e1..e15 addressed it; silicon's program
    // read 0x480 from x17's Y:0x14E4 there).  On p6 it jumps to q + 0x1E2 (mk343); A4 and p8 were seen
    // written then too, s7 and R4 are assumed alike.
    if (wordsEq(bundle, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 })) {
        const y = (state.getY(state.e[4]) orelse 0) & 0xFFFF;
        state.s[7] = if (y & 0x8000 != 0) y | 0xFF0000 else y;
        state.r[4] = y;
        state.setA(4, y);
        state.p[8] = 1;
        if (state.p[6] != 0) state.pending_jmp_offset = 0x1E2;
        return true;
    }
    return false;
}

/// 1501 to 1553 and 1766: moves, counted loads and the band tails' steps.
pub fn countsAndMoves(state: *State, bundle: []const u32) RunError!bool {
    // 1501 (mk345): x18 1ca00018 0013e306 80000000 a006002b writes s3 <- s5, s5 <- 0 and A12 <- A12 + 1,
    // whatever p, and never jumps.  A memory access through A12 (its post-increment suggests one) is OPEN:
    // none is modelled.
    if (wordsEq(bundle, &.{ 0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B })) {
        state.s[3] = state.s[5];
        state.s[5] = 0;
        state.setA(12, (state.readA(12) +% 1) & 0xFFFF);
        return true;
    }
    // 1502 (mk346): 5405db10 e00c5a9a writes s3 <- s5 and e4 <- 0x2ED8 (h[20:5], the same from both seed
    // sets), whatever p, and never jumps.  Only that word.
    if (wordsEq(bundle, &.{ 0x5405DB10, 0xE00C5A9A })) {
        state.s[3] = state.s[5];
        state.e[4] = (bundle[0] >> 5) & 0xFFFF;
        return true;
    }
    // 1503 (mk349, mk350): 10946890 4016010b writes A4 <- Y:[e4] (e4 read first; only e4 of e1..e15 addressed
    // it) and e4 <- R3 + 0x10B1, whatever p, no jump.  Only that word.
    if (wordsEq(bundle, &.{ 0x10946890, 0x4016010B })) {
        const y = (state.getY(state.e[4]) orelse 0) & 0xFFFF;
        state.e[4] = (state.r[3] +% 0x10B1) & 0xFFFF;
        state.setA(4, y);
        return true;
    }
    // 1504 (mk349, mk350): 8016310b writes e8 and A12 <- Y:[e8] (only e8 addressed it; the shifted seeds'
    // Y:0x900 0xFE1B landed in both), whatever p, no jump.  Only that word.
    if (wordsEq(bundle, &.{0x8016310B})) {
        const y = (state.getY(state.e[8]) orelse 0) & 0xFFFF;
        state.e[8] = y;
        state.setA(12, y);
        return true;
    }
    // 1508 (mk361, mk362): 82cd2ff2 b2d03002 never jumps and writes e6 <- e6 - 1, A5 <- R9 and e7 <- R9 + e15
    // (16 bits; gen.py and shifted seeds).  1516 (mk368): p9 is the counter test on the new e6, signed 16
    // bits > 0 (e6 2 -> 1 and 0x8000 -> 0x7FFF set it; 1 -> 0, 0 -> 0xFFFF and 0xFFFF -> 0xFFFE clear it),
    // whatever p.
    if (wordsEq(bundle, &.{ 0x82CD2FF2, 0xB2D03002 })) {
        const r9 = state.r[9];
        state.e[7] = (r9 +% state.e[15]) & 0xFFFF;
        state.e[6] = (state.e[6] -% 1) & 0xFFFF;
        state.setA(5, r9);
        state.p[9] = @intFromBool(sx16(state.e[6]) > 0);
        return true;
    }
    // 1509 (mk362): 00000010 ba040200 sets p1 from any p and never jumps (p8 set included).  1550 (kit 399,
    // ck29-ck31): p1 <- (e13 != 0): e13 0 clears it, the loop's exit at pass 47.  e13 vs R13 (equal in the
    // kit) is OPEN.
    if (wordsEq(bundle, &.{ 0x00000010, 0xBA040200 })) {
        state.p[1] = @intFromBool(state.e[13] != 0);
        return true;
    }
    // 1507 (mk361): 002001d6 13402040 a1aba700 writes e13 and R13 <- e13 - 1 (16 bits; gen.py and shifted
    // seeds, p all 0) and nothing else the census frame reads. 1548 (kit 397): its sibling 001801d6 00002160
    // a18aeb00 writes R7 <- e12 and keeps e12 (two seed sets).  Both read e<S2[24:21]> and write
    // R<S2[16:13]>.  1553 (kit 403): 002001d6 08002040 a0e2a700 writes R5 <- e7 + 1 (16 bits, 0xFFFF -> 0)
    // and keeps e7.  So S1[27:24] picks the step (0 copy, 3 -1, 8 +1) and S1[28] the e write-back (002001d6
    // 13402040 .. only). Other S1 values, and whether these fields hold beyond these three words, are OPEN.
    if (wordsEq(bundle, &.{ 0x002001D6, 0x13402040, 0xA1ABA700 }) or
        wordsEq(bundle, &.{ 0x001801D6, 0x00002160, 0xA18AEB00 }) or
        wordsEq(bundle, &.{ 0x002001D6, 0x08002040, 0xA0E2A700 }))
    {
        const ei: u32 = (bundle[2] >> 21) & 0xF;
        const v: u32 = switch ((bundle[1] >> 24) & 0xF) {
            3 => state.e[ei] -% 1,
            8 => state.e[ei] +% 1,
            else => state.e[ei],
        } & 0xFFFF;
        if ((bundle[1] >> 28) & 1 == 1) state.e[ei] = v;
        state.r[(bundle[2] >> 13) & 0xF] = v;
        return true;
    }
    return false;
}

/// 1512, 1766 and 1770: the counts and loads that close the band tails and the reordering loops.
pub fn tailCounts(state: *State, bundle: []const u32) RunError!bool {
    // 1512 (mk363): the x15 words of the band tails step an e down and set a p, from p all clear (gen.py and
    // shifted seeds; their s loads are OPEN): 80000015 a36ee900 80000015 a36ee900 p1, e13; c0000015 a56d5100
    // c0000015 a56d5100 p2, e10; c0000015 a36d5100 c0000015 a36d5100 p1, e10.  Both seed sets left a positive
    // count; p is read as count > 0, the counter rule (OPEN at 0 and below).
    // 1770: they load s2 <- X:[A<{S[2:0], head[31:30]}>], 1766's fields: the first of the mid /
    // side pair (INFERRED: silicon's channels are its sum and difference).
    const t1512 = [_]struct { w: [2]u32, p: u8, e: u8, a: u8 }{
        .{ .w = .{ 0x80000015, 0xA36EE900 }, .p = 1, .e = 13, .a = 2 },
        .{ .w = .{ 0xC0000015, 0xA56D5100 }, .p = 2, .e = 10, .a = 3 },
        .{ .w = .{ 0xC0000015, 0xA36D5100 }, .p = 1, .e = 10, .a = 3 },
    };
    inline for (t1512) |t| if (wordsEq(bundle, &t.w)) {
        state.s[2] = (state.readX(state.readA(t.a)) orelse 0) & M24;
        state.e[t.e] = (state.e[t.e] -% 1) & 0xFFFF;
        state.p[t.p] = @intFromBool(sx16(state.e[t.e]) > 0);
        return true;
    };
    // 1766: 40000015 a36a2181 and c0000015 a36a2403, the same count (e4, p1) of the two loops that put
    // the block in time order (x swapped with x + 0x200, then reversed), load s<S[10:7]> <- X:[A<{S[2:0],
    // head[31:30]}>]: s3 / A5 and s8 / A15.  INFERRED from the fields and the order 42400019 08028000 ..
    // reads.
    const l1766 = [_]struct { w: [2]u32, s: u8, a: u8 }{
        .{ .w = .{ 0x40000015, 0xA36A2181 }, .s = 3, .a = 5 },
        .{ .w = .{ 0xC0000015, 0xA36A2403 }, .s = 8, .a = 15 },
    };
    inline for (l1766) |t| if (wordsEq(bundle, &t.w)) {
        state.s[t.s] = (state.readX(state.readA(t.a)) orelse 0) & M24;
        state.e[4] = (state.e[4] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[4]) > 0);
        return true;
    };
    return false;
}

/// 1600 to 1608: the scale loops' loads and shifts.
pub fn scaleWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1494 (mk336, mk337): 10808017 20000000 417e4611 jumps on p9 (p9 alone of p1..p15) and otherwise writes
    // A1 <- A1 + R8 and nothing else (gen.py and shifted seeds). 1496 (mk338, mk339): taken it jumps to q -
    // 0x207 (relative: q 0x3E00 and 0x3C00 alike), writing nothing kit 337 read. 1594 (kit 453): x16 80000136
    // 82140000 40004080 writes A1 <- A1 + R2 (old R2) and R2 <- 9, nothing else, on two seed sets, p all 0 /
    // 1 and the route; no jump.  Also e1 <- 9 (kit 453's dump has no e1; ck55 e1 0x12A9 at 80000136 82140000
    // ..'s arrival, ck58 9 at 07c00012 22084000's). 1600 (kits 458-460): x19 06600019 08088d00 00028218
    // 62118000 writes s3 <- sx16(Y:[e1]) (planted Y at e1's seed read back; 458 / 459's values were stale Y),
    // R1 <- R2 + 5 and A3 <- A3 - 1, nothing else seen, no jump, p unread.  Only that word.
    if (wordsEq(bundle, &.{ 0x06600019, 0x08088D00, 0x00028218, 0x62118000 })) {
        const y = (state.getY(state.e[1]) orelse 0) & 0xFFFF;
        const r2 = state.r[2];
        state.s[3] = sx16To24(y);
        state.r[1] = (r2 +% 5) & 0xFFFF;
        state.setA(3, (state.readA(3) -% 1) & 0xFFFF);
        return true;
    }
    // 1601 (kits 461, 462): x17 b4000017 b802a016 c0026081 writes s8 <- X:[A13] (read before the step), A13
    // <- A13 + 1, e2 <- e2 - 1 and p1 <- (new e2 > 0); e2 1 -> 0 gave p1 = 0, 0x8000 -> 0x7FFF gave 1 (> 0
    // against != 0 is OPEN).  No jump.  Only that word.
    if (wordsEq(bundle, &.{ 0xB4000017, 0xB802A016, 0xC0026081 })) {
        const a13 = state.readA(13);
        state.s[8] = (state.getX(a13) orelse 0) & M24;
        state.setA(13, (a13 +% 1) & 0xFFFF);
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
        return true;
    }
    // 1602 (kits 463, 464, ck61): x17 094118d7 4002a001 d0106000 writes s8 <- X:[A2] (read before the step),
    // A2 <- A2 - 1 and s2 <- s8 << s3 (1749).  No jump, p unread.  Only that word.
    if (wordsEq(bundle, &.{ 0x094118D7, 0x4002A001, 0xD0106000 })) {
        const a2 = state.readA(2);
        state.s[2] = shift1749(state.s[8], state.s[3]);
        state.s[8] = (state.getX(a2) orelse 0) & M24;
        state.setA(2, (a2 -% 1) & 0xFFFF);
        return true;
    }
    // 1603 (kit 465): x17 b54418d7 a002a006 d0005001 writes s4 <- X:[A13] (before the step), A13 <- A13 + 1,
    // s8 <- s8 << s3; 094218d7 4002a001 c8105400 writes s5 <- X:[A2] (before the step), A2 <- A2 - 1, s4 <-
    // s4 << s3 (1749; p all 0 / 1; no jump).  Only those words, like 1601 / 1602.
    if (wordsEq(bundle, &.{ 0xB54418D7, 0xA002A006, 0xD0005001 })) {
        const a13 = state.readA(13);
        state.s[4] = (state.getX(a13) orelse 0) & M24;
        state.setA(13, (a13 +% 1) & 0xFFFF);
        state.s[8] = shift1749(state.s[8], state.s[3]);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x094218D7, 0x4002A001, 0xC8105400 })) {
        const a2 = state.readA(2);
        state.s[4] = shift1749(state.s[4], state.s[3]);
        state.s[5] = (state.getX(a2) orelse 0) & M24;
        state.setA(2, (a2 -% 1) & 0xFFFF);
        return true;
    }
    // 1604 (kit 465): x19 c6600019 080a8d01 00011008 60528000 writes s3 <- X:[A7], A3 <- A5 and R1 <- R2 + 2,
    // nothing else seen, no jump.  Only that word.
    if (wordsEq(bundle, &.{ 0xC6600019, 0x080A8D01, 0x00011008, 0x60528000 })) {
        const x7 = (state.getX(state.readA(7)) orelse 0) & M24;
        const a5 = state.readA(5);
        const r2 = state.r[2];
        state.s[3] = x7;
        state.setA(3, a5);
        state.r[1] = (r2 +% 2) & 0xFFFF;
        return true;
    }
    // 1607 (kits 465, 466): x19 154118d9 1fc80003 80d80001 c0060000 writes s2 <- s5 << s3 (1749), X:[A12] <-
    // s8 (INFERRED: 30000012 a0060526, 8c200012 a0018541 and 8c200012 a0018521 store the other three) and A12
    // <- A12 + 1 and, on p1 alone (kit 466: only the p1 row jumped), jumps to q + sx11(w1[28:18]), the loop
    // head counting e2 into p1 (1601).  The taken path's writes are read off the fall-through rows.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x154118D9, 0x1FC80003, 0x80D80001, 0xC0060000 })) {
        const take = state.p[1] != 0;
        try state.putX(gpa, state.readA(12), state.s[8] & M24);
        state.s[2] = shift1749(state.s[5], state.s[3]);
        state.setA(12, (state.readA(12) +% 1) & 0xFFFF);
        if (take) {
            const f: u32 = (bundle[1] >> 18) & 0x7FF;
            state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
        }
        return true;
    }
    // 1608 (kit 467, ck65): x04 88f00004 00000500 01560000 0808000a 00182810 03404000 writes s2 <- X:[A12],
    // R1 <- Y:[e1], A11 <- A10 and e1 <- e1 + 2, operands read first; e3 is left (x17's generic put e1 + 2 in
    // e3 and Y:[e1] in e1 / s2).  Only that word.
    if (wordsEq(bundle, &.{ 0x88F00004, 0x00000500, 0x01560000, 0x0808000A, 0x00182810, 0x03404000 })) {
        const e1 = state.e[1];
        const x12 = (state.getX(state.readA(12)) orelse 0) & M24;
        const y1 = (state.getY(e1) orelse 0) & 0xFFFF;
        const a10 = state.readA(10);
        state.s[2] = x12;
        state.r[1] = y1;
        state.setA(11, a10);
        state.e[1] = (e1 +% 2) & 0xFFFF;
        return true;
    }
    return false;
}

/// 1494 to 1497, 1594 and transform.zig's words.
pub fn transformWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1610 (kit 467): 00000019 a000e810 .. to 80e00019 30043004 .., each only that word, operands read first;
    // both seed frames, p all 0 / 1, no jump, no p written.  "y8(e)" is Y:[e] << 8 at 24 bits (1606) and
    // "mul(a, b)" the low 24 bits of 2ab (the seeds' products fit; signed operands, and which bits a wide
    // product keeps, are OPEN).  e1 and stores are unseen by the kit.
    try copyLoop1676(gpa, state, bundle);
    if (wordsEq(bundle, &.{ 0x02E00016, 0x02145560, 0xEE2DAC65 })) return true;
    if (try aacLoops(gpa, state, bundle)) return true;
    if (try aac1631(gpa, state, bundle)) return true;
    if (try aac1643(gpa, state, bundle)) return true;
    if (wordsEq(bundle, &.{ 0x80000136, 0x82140000, 0x40004080 })) {
        state.setA(1, (state.readA(1) +% state.r[2]) & 0xFFFF);
        state.r[2] = 9;
        state.e[1] = 9;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x10808017, 0x20000000, 0x417E4611 })) {
        if (state.p[9] != 0) {
            state.pending_jmp_offset = -0x207;
            return true;
        }
        state.setA(1, (state.readA(1) +% state.r[8]) & 0xFFFF);
        return true;
    }
    // 1495 (mk336, mk337): 00000017 96330060 41794408 jumps on !p4 (p4 alone) and otherwise writes e3 and s3
    // <- e3 + R4, nothing else.  1497 (mk338, mk339): taken it jumps to q - 0x21B (relative), writing nothing
    // kit 337 read.
    if (wordsEq(bundle, &.{ 0x00000017, 0x96330060, 0x41794408 })) {
        if (state.p[4] == 0) {
            state.pending_jmp_offset = -0x21B;
            return true;
        }
        const v = (state.e[3] +% state.r[4]) & 0xFFFFFF;
        state.e[3] = v & 0xFFFF;
        state.s[3] = v;
        return true;
    }
    return false;
}

test "40000015 a36a2181 loads s3, counts e4 and sets p1 while it is above 0 (1766)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[5] = 0xF00;
    state.e[4] = 2;
    try state.putX(testing.allocator, 0xF00, 0xFFD6B5);
    for ([_]u8{ 1, 0 }) |p| {
        try executeBundle(testing.allocator, &state, &.{ 0x40000015, 0xA36A2181 });
        try testing.expectEqual(p, state.p[1]);
    }
    try testing.expectEqual(@as(u32, 0xFFD6B5), state.s[3]);
}

test "the mid / side pass turns (M, S) into (M + S, M - S) (1770 - 1772)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x10);
    state.r[3] = 0x400;
    state.r[12] = 0x800;
    state.setA(5, 0x70);
    try executeBundle(testing.allocator, &state, &.{ 0x04406014, 0xC2000518 });
    try executeBundle(testing.allocator, &state, &.{ 0x04418014, 0xC2000510 });
    try testing.expectEqual(@as(u32, 0x480), state.readA(3));
    try testing.expectEqual(@as(u32, 0x880), state.readA(2));
    try state.putX(testing.allocator, 0x480, 0x500);
    try state.putX(testing.allocator, 0x880, 0x700);
    try executeBundle(testing.allocator, &state, &.{ 0xC0000015, 0xA56D5100 });
    try executeBundle(testing.allocator, &state, &.{ 0x80800010, 0x61640000 });
    try testing.expectEqual(@as(u32, 0x500), state.s[2]);
    try testing.expectEqual(@as(u32, 0x700), state.s[4]);
    state.s[1] = 0xC00;
    try executeBundle(testing.allocator, &state, &.{ 0x9C000019, 0x10048141, 0x00C60000, 0x00018010 });
    try testing.expectEqual(@as(?u32, 0xC00), state.getX(0x480));
    try testing.expectEqual(@as(u32, 0xFFFE00), state.s[1]);
    try testing.expectEqual(@as(u32, 0x481), state.readA(3));
}

test "00007ff9 00540005 .. stores the channels' common exponent at e6 (1769)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[6] = 0x13C9;
    state.s[1] = 0x13;
    try executeBundle(testing.allocator, &state, &.{ 0x00007FF9, 0x00540005, 0x05010001, 0x0C560000 });
    try testing.expectEqual(@as(?u32, 0x13), state.getY(0x13C9));
}

test "88a73804 00c80508 .. jumps to the overlap-add on p1 (fact 1805)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[1] = p;
        try executeBundle(gpa, &state, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 });
        try testing.expectEqual(@as(?i32, if (p == 1) 0x32 else null), state.pending_jmp_offset);
    }
}

test "the grouping loop: windows left, the jump over a new group's store (facts 1816, 1817)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 } }) |c| {
        for ([_]u8{ 0, 1 }) |p| {
            var state = State{};
            defer state.deinit(gpa);
            state.e[4] = c[0];
            state.p[1] = p;
            try executeBundle(gpa, &state, &.{ 0x00000817, 0x30004008, 0x4001C400 });
            try testing.expectEqual(c[1], state.e[4]);
            try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
            try testing.expectEqual(@as(?i32, if (p == 0) 7 else null), state.pending_jmp_offset);
        }
    }
    var state = State{};
    defer state.deinit(gpa);
    state.e[2] = 0x14D4;
    state.s[4] = 3;
    try executeBundle(gpa, &state, &.{ 0x00040450, 0x40174000 });
    try testing.expectEqual(@as(u32, 0x14D5), state.e[2]);
    try testing.expectEqual(@as(u32, 3), state.getY(0x14D4).?);
}

test "00018410 00020000 reads a flag a pass and repeats on p4 (fact 1818)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.append(gpa, 0xA0);
    for ([_]u8{ 1, 1, 0 }, [_]u32{ 1, 0, 1 }) |p, bit| {
        state.p[4] = p;
        state.pending_jmp_offset = null;
        try executeBundle(gpa, &state, &.{ 0x00018410, 0x00020000 });
        try testing.expectEqual(bit, state.s[3]);
        try testing.expectEqual(@as(?i32, if (p == 1) 0 else null), state.pending_jmp_offset);
    }
}

test "10808017 20000000 .. adds R8 into A1 or jumps - 0x207 on p9, 00000017 96330060 .. adds R4 or jumps - 0x21B on !p4 (1494-1497)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x210);
    state.r[8] = 0x3008;
    state.e[3] = 0x1030;
    state.r[4] = 0x3004;
    try executeBundle(testing.allocator, &state, &.{ 0x10808017, 0x20000000, 0x417E4611 });
    try testing.expectEqual(@as(u32, 0x3218), state.readA(1));
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x96330060, 0x41794408 });
    try testing.expectEqual(@as(u32, 0x4034), state.e[3]);
    try testing.expectEqual(@as(u32, 0x4034), state.s[3]);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x10808017, 0x20000000, 0x417E4611 });
    try testing.expectEqual(@as(?i32, -0x207), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x3218), state.readA(1));
    state.pending_jmp_offset = null;
    state.p[4] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x96330060, 0x41794408 });
    try testing.expectEqual(@as(?i32, -0x21B), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x4034), state.e[3]);
}

test "609e1017 00000d32 .. writes e4 and R1 <- R12 + 0x13C2, 16 bits, off p6 (1498)" {
    for ([_][2]u32{ .{ 0, 0x13C2 }, .{ 0x100, 0x14C2 }, .{ 0x7FFF, 0x93C1 }, .{ 0xFFFF, 0x13C1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[12] = c[0];
        try executeBundle(testing.allocator, &state, &.{ 0x609E1017, 0x00000D32, 0x6001E004 });
        try testing.expectEqual(c[1], state.e[4]);
        try testing.expectEqual(c[1], state.r[1]);
    }
}

test "00000003 07880000 .. loads Y:[e4] into s7, R4, A4 and jumps + 0x1E2 on p6; 609e1017 00000d32 .. jumps + 7 on p6 (1499, 1500)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.y_mem.put(testing.allocator, 0x900, 0x8000);
    state.e[4] = 0x900;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 });
    try testing.expectEqual(@as(u32, 0xFF8000), state.s[7]);
    try testing.expectEqual(@as(u32, 0x8000), state.r[4]);
    try testing.expectEqual(@as(u32, 0x8000), state.readA(4));
    try testing.expectEqual(@as(u8, 1), state.p[8]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 });
    try testing.expectEqual(@as(?i32, 0x1E2), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    try executeBundle(testing.allocator, &state, &.{ 0x609E1017, 0x00000D32, 0x6001E004 });
    try testing.expectEqual(@as(?i32, 7), state.pending_jmp_offset);
}

test "5405db10 e00c5a9a moves s5 to s3 and loads e4 <- 0x2ED8 (1502)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    try executeBundle(testing.allocator, &state, &.{ 0x5405DB10, 0xE00C5A9A });
    try testing.expectEqual(@as(u32, 0x523), state.s[3]);
    try testing.expectEqual(@as(u32, 0x2ED8), state.e[4]);
}

test "10946890 4016010b loads A4 <- Y:[e4], e4 <- R3 + 0x10B1; 8016310b loads e8 and A12 <- Y:[e8] (1503, 1504)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.y_mem.put(testing.allocator, 0x900, 0x1234);
    state.e[4] = 0x900;
    state.r[3] = 0x3003;
    try executeBundle(testing.allocator, &state, &.{ 0x10946890, 0x4016010B });
    try testing.expectEqual(@as(u32, 0x1234), state.readA(4));
    try testing.expectEqual(@as(u32, 0x40B4), state.e[4]);
    state.e[8] = 0x900;
    try executeBundle(testing.allocator, &state, &.{0x8016310B});
    try testing.expectEqual(@as(u32, 0x1234), state.e[8]);
    try testing.expectEqual(@as(u32, 0x1234), state.readA(12));
}

test "00025536 01080002 .. and 80025516 01080000 .. load e4 and e1 and jump back (fact 1796)" {
    const gpa = testing.allocator;
    const Case = struct { w: [3]u32, e: usize, v: u32, at: i32, to: i32 };
    for ([_]Case{
        .{ .w = .{ 0x00025536, 0x01080002, 0x81FA6400 }, .e = 4, .v = 0x12A9, .at = 0x1F29, .to = 0x1C5B },
        .{ .w = .{ 0x80025516, 0x01080000, 0x81FA3800 }, .e = 1, .v = 0x12A8, .at = 0x1F3B, .to = 0x1C57 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(c.v, state.e[c.e]);
        try testing.expectEqual(c.to - c.at, @as(i32, @intCast(state.pending_jmp_offset.?)));
    }
}
