//! Word-exact rules beside the slots: what a word writes on top of its form.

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
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const rules_zig = @import("rules.zig");
const savesFlag = rules_zig.savesFlag;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const transform_zig = @import("transform.zig");
const hi1748 = transform_zig.hi1748;
const mul1748 = transform_zig.mul1748;
const pair1748 = transform_zig.pair1748;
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
    // 1394 (mk167, mk168): the x04 189dd004 0002a504 0000006a 00180000 00000000 41000000 also
    // writes e8 <- R3 as it stood before the bundle + 0x13BA (R3 0 / 0x100 / 0x3003; Y:[8] and e8
    // do not feed it), beside its R3 write.  Where 0x13BA comes from is OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0x00000000, 0x41000000 })) late.put(.x04_1394, state.r[3]);
    // 1355-1357 (mk128; the cursor counts from a longer program's halts): three words that also
    // read the stream, MSB first, their other slots running as x17 has them.  Only those words.
    // 1355, 1483 (mk317, mk318): 10a6a416 02504501 60002000 reads 6 bits into s2 (getb8 after it
    // 0x8D on 12 34 56 ..; s2 = 0x03 / 0x3C / 0 from 0c40 / f000 / 03c0); 1355's 10 counted
    // three earlier words' 4 (1483).  1356: 40600034 4a000010 reads 1 bit
    // (1389: into p1, inverted; s3 takes 1).  1357: 40000016 00940004 e0100010 (getb with h[31] = 0 and S1[23:20] = 9) reads
    // S2[7:4] + 1 = 2 bits into A<2 * S1[3:0]> = A8 and e<S1[23:20]> = e9.
    if (wordsEq(bundle, &.{ 0x10A6A416, 0x02504501, 0x60002000 })) late.put(.rd1355, streamBits(state, 6) orelse return true);
    // 1813 (kit 616): 18952416 03304501 60002000, the same word for short windows, reads S1[23:20] + 1 = 4
    // bits into s3: max_sfb.  Its e2 is the generic's.
    if (wordsEq(bundle, &.{ 0x18952416, 0x03304501, 0x60002000 })) late.put(.rd1813, streamBits(state, 4) orelse return true);
    if (wordsEq(bundle, &.{ 0x40600034, 0x4A000010 })) late.put(.rd1356, streamBits(state, 1) orelse return true);
    if (wordsEq(bundle, &.{ 0x40000016, 0x00940004, 0xE0100010 })) {
        const v = streamBits(state, 2) orelse return true;
        state.setA(8, v);
        state.e[9] = v;
        return true;
    }
    return false;
}

/// 1252 to 1383: immediates, copies and the repeated count.
pub fn immediates(state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1252: 01a2f2b7 020c0000 80500604 (an x17 with an S2 of class 100) writes s<h[24:21]> = s13
    // <- A1 and nothing else; no jump, no stop (flow files).  mk18: 0102f2d7 (h[24:21] = 8,
    // h[8:5] = 6) writes s8 <- A1 the same way.  Only those two heads.
    if (wordsEq(bundle, &.{ 0x01A2F2B7, 0x020C0000, 0x80500604 }) or wordsEq(bundle, &.{ 0x0102F2D7, 0x020C0000, 0x80500604 })) {
        state.s[(bundle[0] >> 21) & 0xF] = state.readA(1);
        return true;
    }
    // 1270, 1273: 1ca01016 00145350 e61a2b00 and 1d201016 00145590 ea1a2b00 also write
    // e<S1[23:20]> = e1 <- #h[20:5] = 0x80 (countdowns from it make 128 passes on
    // silicon); their other slots run as x17 has them.  Only those two words.
    if (wordsEq(bundle, &.{ 0x1CA01016, 0x00145350, 0xE61A2B00 }) or wordsEq(bundle, &.{ 0x1D201016, 0x00145590, 0xEA1A2B00 })) late.add(.e1_imm);
    // 1338 (mk58): 1d201016 00145590 ea1a2b00 (1273: e1 <- 0x80) also writes s5 <- s5 + s9 (old s9).
    // Its s9 is the mux-5 read X:[A<xi = 11>] the bundle already does: mk58's 0 was an unwritten
    // X cell, and in a longer program it loaded X:[0x19EE] = 0x6015 (silicon s9 at the next
    // bundle).  Only that word.
    if (wordsEq(bundle, &.{ 0x1D201016, 0x00145590, 0xEA1A2B00 })) late.put(.w1d201016, (state.s[5] +% state.s[9]) & M24);
    // mk57: 0084fc42 00000008 00000000 00200000 02562848 c0024204 also writes e1 <- the value it
    // writes R4 (0x109F under two seed sets).  mk57, mk59: 20001817 68000501 00140066 and 40041817
    // 68000581 00140066 count e9 down into p10 (e9 0x1090 -> 0x108F set it, as 1046 / 1263's
    // counters; a count reaching 0 is unmeasured).  Their other slots run as x17 has them.  Only
    // those words.
    if (wordsEq(bundle, &.{ 0x0084FC42, 0x00000008, 0x00000000, 0x00200000, 0x02562848, 0xC0024204 })) late.add(.x02_31c);
    // mk60: c40289d6 13004000 8000000c also writes e1 <- the value it writes R8 (0x144E).  Its s9
    // stays as x17 has it: 1327's s9 <- 0x144E was a probe reading e1 through s9 (a later probe
    // that keeps s9 saw 1 -> 0 here).
    if (wordsEq(bundle, &.{ 0xC40289D6, 0x13004000, 0x8000000C })) late.add(.wc40289d6);
    if (wordsEq(bundle, &.{ 0x20001817, 0x68000501, 0x00140066 }) or wordsEq(bundle, &.{ 0x40041817, 0x68000581, 0x00140066 })) late.add(.e9_count);
    // 1320 (mk86, provisional): the x18 00000018 c9800020 000180ee 0c000101 (e6 += 1, e11 -= 1)
    // repeats when directly after k >= 1 bundles that counted e11 down (the agu10r 00400010
    // a0076560, the 004180ee / 002180ee x18s): N = e11 on entry + k passes in all, so e11 ends at -k (k = 1, 2,
    // 3 and e11 0x10 / 0x7B..0x7D measured).  After anything else it runs once.  The mechanism
    // is OPEN.  Only that word.
    // 1383 (mk158): that word leaves p2 <- (e11 > 0, signed) from the e11 its last pass wrote
    // (0xFFFF, 0xFFFD, 0xFFFE gave 0; 2 gave 1), from p all set and all clear.  It is added before
    // the repeat, so it runs after it.  With p all set it also ran one pass more than 1320
    // gives (4 from e11 3 alone, 4 after A + B from e11 1); which p arms that is OPEN.
    if (wordsEq(bundle, &.{ 0x00000018, 0xC9800020, 0x000180EE, 0x0C000101 })) {
        late.add(.x18_rep);
        late.put(.x18_rep_b, sx16(state.e[11]) + state.e11_dec_run);
    }
    return false;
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
    // 1811 (kits 611, 616): 04000019 00044400 00000008 27b00000 writes p2 <- (R2 == 0), R2 read before the
    // word's own load (0, 1, 2, 0x7FFF, 0x8000, 0xFFFF): 1488's form, h[31:25] = 2. 0 is a short-window
    // packet.
    if (wordsEq(bundle, &.{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 })) late.put(.p2_1811, @intFromBool(state.r[2] & 0xFFFF == 0));
    // 1793 (kit 611, ck170): 2c000019 00060c16 .. also writes p6 <- (A8 != 8), 1784's form: 8 is w3[4:0],
    // w2[31], p6 w1[12:9].  A8 alone moved it.  Only that word.
    if (wordsEq(bundle, &.{ 0x2C000019, 0x00060C16, 0x00022000, 0x21E40004 })) late.put(.p6_1793, @intFromBool(state.readA(8) & 0xFFFF != 8));
    // 1323: 1c629618 08010a42 c0030082 06000001 writes p4 <- 1 from all-zero and
    // seeded registers, p all 0 and all 1, p1..p3 untouched; x17's slots changed nothing.  It
    // may be a compare true in every measured frame: OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x1C629618, 0x08010A42, 0xC0030082, 0x06000001 })) late.add(.x18_p4);
    // mk67: 00000018 48800010 000380c4 04000001 (e1 -= 1, e2 += 1) also writes p1 <- (new e1 > 0,
    // signed 16): set from e1 = 2, clear from 1 and 0.  Its other slots run as x17 has them.
    if (wordsEq(bundle, &.{ 0x00000018, 0x48800010, 0x000380C4, 0x04000001 })) late.add(.x18_cnt);
}

/// R<h[30:27]> + #h[26:11] (1582, 1353).
fn riSum(state: *const State, bundle: []const u32) u32 {
    return (state.r[(bundle[0] >> 27) & 0xF] +% ((bundle[0] >> 11) & 0xFFFF)) & 0xFFFF;
}

/// 1552 to 1587 and 1648: loads and counts of the band loops.
pub fn bandLoads(state: *State, bundle: []const u32, late: *Late(true)) void {
    // mk66: 80000003 20000009 07402000 8a980008 0000c004 041c0100 also writes p1 <- 0, R3 <- e1 and
    // e9 <- e5 - 1, reading the old values (two seed sets, p all 1 and all 0).  Its other slots run
    // as x17 has them.  Only that word.
    if (wordsEq(bundle, &.{ 0x80000003, 0x20000009, 0x07402000, 0x8A980008, 0x0000C004, 0x041C0100 })) late.put(.p1clr, .{ .e1 = state.e[1], .e5 = state.e[5] });
    // 1552 (kits 365, 401, 402, ck32): 0a000019 081c0068 xxxxxxxx 75600000 (w2 0x200, 0x100, 0x600 alike)
    // also loads e13 <- Y:[e10] (not R-indexed; 0x400 on the loop's first exit).  Which fields name e13 / e10
    // (w1[6:3], head[27:24]?) is OPEN; so is its p10 / p13 set (1 in kit 401 from loads of 0 and 0xCC3D, 0 in
    // kit 365 from 0 and in kit 402 from 0x5A0). 1555 (kit 365): 00e268d6 02845006 e10aa400 also writes A12
    // <- #head[20:5] (0x1346, both seed sets) and e8 <- e8 + 1.  Fields OPEN (A<2*S1[2:0] + head[31]>, 1549's
    // e form, and S2[24:21] = 8?); its s7 write reads stale memory.  Only that word.
    if (wordsEq(bundle, &.{ 0x00E268D6, 0x02845006, 0xE10AA400 })) late.add(.eaf);
    // 1556 (kit 404, ck34-ck35): 08856819 00004502 b801f103 89d20001 clears p7 from p all 1 (two seed sets;
    // on the route silicon's p7 is 0 from there on).  Its condition, and its e4 / s7 writes (stale loads in
    // the kits), are OPEN.  Only that word. 1576 (kits 421-427): p7 <- (sx16(A4) < 4), replacing 1556's
    // clear: A4 = 0..3, 0x8000 and 0xFFFF set it, 4..0xF, 0x10, 0x240 and 0x7FFF clear it, from the route
    // frame and from seeds. 1574 (kit 423): it also loads s7 <- Y:[old e4] (sign-extended 16 bits as 1572's
    // loads; 0x123, 0x111 and 0 measured).  p7 does not follow that load (kits 421-423). 1577 (kit 430): x12
    // 10a00012 ae902006 also steps e<S[24:21]> = e4 down by 1 and sets p<S[28:25]> = p7 (0x3FF -> 0x3FE, p7 0
    // -> 1); p7 <- sx16(e4) > 0 as 1572's x15 steps, only the positive case measured.  Only that word.
    if (wordsEq(bundle, &.{ 0x10A00012, 0xAE902006 })) late.add(.c9);
    // 1578 (kits 431, 432): 005001d7 8002a060 c0005401 loads s5 <- X:[A12] and steps neither e4 nor A12
    // (x17's generic x17 read stepped both); its p6 is the generic one.  Only that word. 1582 (kits 437,
    // 438): x17 60a739d7 0d000500 000e0010 and x04 609e4004 0044053a 60180000 20000000 00000000 03040000
    // write e4 <- R<h[30:27]> + #h[26:11] as 1353's x04 (R12 + 0x14E7 = 0x44F3 / 0x26B3, R12 + 0x13C8 =
    // 0x43D4 / 0x2594 under two seed sets).  609e4004 0044053a .. also loads A12 <- Y:[old e4] and leaves e3
    // (x17's generic slot wrote it); 60a739d7 0d000500 .. sets p7 from p all 0 (its condition OPEN; p all 1
    // keeps it).  609e4004 0044053a ..'s jump from p all 0 is OPEN.  Only those words.
    if (wordsEq(bundle, &.{ 0x60A739D7, 0x0D000500, 0x000E0010 })) late.put(.e6w, .{ .e4 = riSum(state, bundle) });
    if (wordsEq(bundle, &.{ 0x609E4004, 0x0044053A, 0x60180000, 0x20000000, 0x00000000, 0x03040000 })) late.put(.e6w, .{
        .e4 = riSum(state, bundle),
        .load = .{ .y = (state.getY(state.e[4]) orelse 0) & 0xFFFF, .e3 = state.e[3], .p7 = state.p[7] },
    });
    // 1584 (kit 439): bcc 61966890 46160000 writes R3 and A12 <- s5 (0x523 / 0x291); x03 00000003 00000000
    // 8694e000 0800000c 0004c000 00200120 loads A10 <- Y:[e1] and sets p7 <- (that value != 0) (kit 474: Y
    // planted at e1 gave A10 = 0x0A01 / 0x0D01 and p7 = 1 under every frame; ck76: the route's Y:[0x14E7] = 0
    // left A10 = 0, p7 = 0; "> 0" OPEN); x16 00021fd6 07000006 00010a00 writes A12 <- #h[20:5] = 0x10FE
    // beside its jump.  Only those words.
    if (wordsEq(bundle, &.{ 0x61966890, 0x46160000 })) late.put(.w46, state.s[5] & 0xFFFF);
    // 1648 (kits 508, 509, ck110): 00000003 00000000 ..'s p7 is (A12 != 0), not the load's: p7 = 1 for every
    // Y:[e1] (0 included) and 0 only with A12 zeroed; the route's 61966890 46160000 zeroes A12, so both
    // passes fall through 00021fd6 07000006 ...  "!= 0" against "> 0" OPEN.
    if (wordsEq(bundle, &.{ 0x00000003, 0x00000000, 0x8694E000, 0x0800000C, 0x0004C000, 0x00200120 })) late.put(.w4a, .{
        .y = (state.getY(state.e[1]) orelse 0) & 0xFFFF,
        .p7 = @intFromBool(state.readA(12) != 0),
    });
    if (wordsEq(bundle, &.{ 0x00021FD6, 0x07000006, 0x00010A00 })) late.add(.w50);
    // 1587 (kits 437, 441): x02 000101c2 00000000 0000e000 00080000 00000808 c0000024 leaves p7 = 0 from p
    // all 0 and all 1 (x17's generic p write set it).  Only that word.
    if (wordsEq(bundle, &.{ 0x000101C2, 0x00000000, 0x0000E000, 0x00080000, 0x00000808, 0xC0000024 })) late.add(.e9w);
}

/// 1575, 1579, 1595 to 1609 and 1756: a block's peak and the loads the generic decode misses.
pub fn peakAndLoads(state: *State, bundle: []const u32, late: *Late(true)) void {
    // 1579 (kit 433): 3282ad57 9802a076 c6044d01 also loads s3 <- X:[old A12] beside the generic e4 -= 1, A12
    // += 1 (0x111 at X:[0x2C0], 0x5B45 at X:[0x160]).  1756 (kit 599): and s5 <- max(s5, the old s3), signed:
    // a block's running peak.  Only that word.
    if (wordsEq(bundle, &.{ 0x3282AD57, 0x9802A076, 0xC6044D01 })) late.put(.dc, .{
        .x = (state.getX(state.readA(12)) orelse 0) & M24,
        .max = @as(u32, @bitCast(@max(sx24(state.s[5]), sx24(state.s[3])))) & M24,
    });
    // 1578's, from the band loops.
    if (wordsEq(bundle, &.{ 0x005001D7, 0x8002A060, 0xC0005401 })) {
        const a12 = state.readA(12);
        late.put(.cb, .{ .e4 = state.e[4], .a12 = a12, .x = (state.getX(a12) orelse 0) & M24 });
    }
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
    // body until e9 reaches 0.  Its other slots run as x17 has them. 1595 (kit 454): 84a29db3 62240303 also
    // writes A7 <- A1 (x17's generic left A7); 1596: 14402492 a0100001 writes e2 <- e4 (x17's generic wrote
    // another value).  Both on two seed sets, p all 0 / 1.  Only those words.
    if (wordsEq(bundle, &.{ 0x84A29DB3, 0x62240303 })) late.put(.a7_1595, state.readA(1));
    if (wordsEq(bundle, &.{ 0x14402492, 0xA0100001 })) late.put(.e2_1596, state.e[4]);
    // 1605 (kit 465): 8c200012 a0018541 / 8c200012 a0018541 / a0018521 also step A3 <- A3 - 1 (x17's generic
    // left A3), both seed frames, p all 0 / 1.  Only those words.
    if (wordsEq(bundle, &.{ 0x8C200012, 0xA0018541 }) or wordsEq(bundle, &.{ 0x8C200012, 0xA0018521 })) late.put(.a3_1605, (state.readA(3) -% 1) & 0xFFFF);
    // 1606 (kit 465): x18 00800018 32243005 00000000 4222b800 and x19 10002019 a4020800 08003000 44528000
    // load s4 <- Y:[e1] << 8 / s1 <- Y:[e2] << 8 at 24 bits (planted 0x0A01 gave 0x0A0100); x17's generic
    // took Y[7:0] << 8 (597 / 685's rule, whose readbacks may have seen only the low 16 bits: OPEN).  Only
    // those words.
    if (wordsEq(bundle, &.{ 0x00800018, 0x32243005, 0x00000000, 0x4222B800 })) late.put(.s4_1606, y8_1610(state, state.e[1]));
    if (wordsEq(bundle, &.{ 0x10002019, 0xA4020800, 0x08003000, 0x44528000 })) late.put(.s1_1606, y8_1610(state, state.e[2]));
    // 1609 (kit 467, ck62): x03 00000003 00002008 014e0a42 08202407 00040b40 30200130 also writes s5:s6 <- 2
    // * s1 * s2 (1759, kit 601) and A9 <- A7 + 2 (A7 read first) and, beside its R4 / A7 / s8 loads, e1 <-
    // Y:[e1] (ck62: e1 0x1E04 at the bundle, 0x80 = Y:[0x1E04] after).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000003, 0x00002008, 0x014E0A42, 0x08202407, 0x00040B40, 0x30200130 })) late.put(.w00000003_1609, .{
        .a9 = (state.readA(7) +% 2) & 0xFFFF,
        .e1 = (state.getY(state.e[1]) orelse 0) & 0xFFFF,
        .m = mul1748(state.s[1], state.s[2]),
    });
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
    if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x00082A6E, 0x01000004, 0x00126A09, 0x00004A00 })) late.put(.w0000000200002000_1612, .{
        .m = mul1748(state.s[3], state.s[7]),
        .e2 = (state.e[2] -% 1) & 0xFFFF,
    });
    if (wordsEq(bundle, &.{ 0x00000003, 0xDF802119, 0x181C0E2E, 0x1800000E, 0x00000300, 0x001C4000 })) late.put(.w00000003_1612, .{
        .m = mul1748(state.s[1], state.s[7]),
        .e3 = (state.e[3] +% 1) & 0xFFFF,
        .a14 = (state.readA(14) +% 1) & 0xFFFF,
        .a4 = state.readA(4),
    });
    if (wordsEq(bundle, &.{ 0x80600018, 0x72343004, 0x32300006, 0xE60481D6 })) late.put(.w80600018_1612, y8_1610(state, state.e[3]));
    if (wordsEq(bundle, &.{ 0x10003004, 0x4000ED00, 0x015204E6, 0x00180006, 0x00000000, 0x05000800 })) late.put(.w10003004_1612, .{
        .a9 = state.readA(6),
        .s2 = hi1748(pair1748(state, 2, 4) + mul1748(state.s[3], state.s[7])),
    });
    if (wordsEq(bundle, &.{ 0x00000002, 0x00000110, 0x008C0000, 0x10380005, 0x00102820, 0xC1004A00 })) late.put(.w0000000200000110_1612, (state.e[2] +% 1) & 0xFFFF);
    if (wordsEq(bundle, &.{ 0x98F00004, 0x00000501, 0x015C0000, 0x00000011, 0x00162810, 0x01404000 })) late.put(.w98f00004_1612, .{
        .s2 = (state.getX(state.readA(11)) orelse 0) & M24,
        .e3 = (state.r[3] +% 0x1E00) & 0xFFFF,
        .e1 = state.e[1],
        .a14 = state.readA(17),
    });
    if (wordsEq(bundle, &.{ 0x30F09064, 0x00000500, 0x01540000, 0x9830000A, 0x20042829, 0x02404086 })) late.put(.w30f09064_1612, .{
        .s5 = (state.getX(state.readA(2)) orelse 0) & M24,
        .s8 = @as(u32, @bitCast(sx24(state.s[8]) >> 1)) & M24,
        .e2 = state.e[2],
    });
    if (try patch1614(gpa, state, bundle)) |v| late.put(.p1614, v);
    // 1626 (kit 475, 1622's counter rule): 40000003 00000000 ..'s e1 count writes p7 <- (new e1 > 0), signed
    // 16-bit, as 00200019 12543003 ..'s e3 does; the generic left p7 at 1 past zero.  Only that word.
    if (wordsEq(bundle, &.{ 0x40000003, 0x00000000, 0x0140E000, 0x80800401, 0x00046820, 0x00140102 })) late.add(.w40000003);
    // 1636 (ck97): 00000003 00000002 ..'s e8 count likewise (the same x03 counter form, p<w2[16:13]> = p7);
    // the generic left p7 set past zero and the 00000003 00000002 ....10000012 a0020575 loop ran away.
    // INFERRED from 1626.
    if (wordsEq(bundle, &.{ 0x00000003, 0x00000002, 0x0140E000, 0x04002008, 0x0004683C, 0x00140102 })) late.add(.w0000000300000002);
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
    // mk45: 428215af 20838202 writes s4 <- R1 and e2 <- #h[20:5] = 0x10AD, under two seed sets. 1313 (mk77):
    // it first stores Y:[e1] <- s4 (16 bits, the old s4: 0x123 at e1 = 40000005), as 9c85d055 20838c00 does.
    // Only that word.
    if (wordsEq(bundle, &.{ 0x428215AF, 0x20838202 })) {
        try state.putY(gpa, state.e[1], state.s[4] & 0xFFFF);
        state.s[4] = state.r[1];
        state.e[2] = (bundle[0] >> 5) & 0xFFFF;
        return true;
    }
    // 1292: 80000076 13000004 92000005 writes s9 <- s9 << 8 and e9 <- 3, under two seed sets.
    if (wordsEq(bundle, &.{ 0x80000076, 0x13000004, 0x92000005 })) {
        state.s[9] = (state.s[9] << 8) & M24;
        state.e[9] = 3;
        return true;
    }
    // 1291: 2d0001c3 000001c8 0640c000 50000000 0000c820 a1702810 writes s4 <- R5 + 1 and
    // e9 <- s11 (16 bits), under two seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x2D0001C3, 0x000001C8, 0x0640C000, 0x50000000, 0x0000C820, 0xA1702810 })) {
        const r5 = state.r[5];
        const s11 = state.s[11];
        state.s[4] = (r5 +% 1) & M24;
        state.e[9] = s11 & 0xFFFF;
        return true;
    }
    // mk39: 000001d7 2003005b 70045a0a writes e6 <- s8 (16 bits) and nothing else, under two seed
    // sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x000001D7, 0x2003005B, 0x70045A0A })) {
        state.e[6] = state.s[8] & 0xFFFF;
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
    // mk31: 42226ff7 003c001e 8566960a writes s1 <- e6 (old), e6 <- #h[20:5] = 0x137F and
    // A1 <- R8, under two seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x42226FF7, 0x003C001E, 0x8566960A })) {
        const e6 = state.e[6];
        state.s[1] = e6;
        state.e[6] = 0x137F;
        state.setA(1, state.r[8]);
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
    // 1263: ad0101d7 180020a5 c2010040 (an x17 with an S2 of class 110) counts e1 down: s2 <- s1,
    // e1 <- e1 - 1, A11 <- A11 + 1, p10 <- (the new e1, signed 16-bit) > 0 (0x7F7 / 0x7FFF set
    // it, 0 / 0xFFFF clear it).  Only that word.
    if (wordsEq(bundle, &.{ 0xAD0101D7, 0x180020A5, 0xC2010040 })) {
        const e1: u32 = (state.e[1] -% 1) & 0xFFFF;
        state.s[2] = state.s[1];
        state.e[1] = e1;
        state.setA(11, state.readA(11) +% 1);
        state.p[10] = @intFromBool(e1 != 0 and e1 & 0x8000 == 0);
        return true;
    }
    return false;
}

/// 1106 to 1158 and 1534: counts and flags over a form's own writes.
pub fn besideForms(state: *State, bundle: []const u32, late: *Late(true)) void {
    // 1106: the 6-syllable word below sets e3 <- R1 and s4:s5 <- 2 * s3 * s4 (1759) on top of what its
    // form does.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000002, 0x00002098, 0x00000868, 0x18100000, 0x00000280, 0x00401800 })) late.put(.is_x02_e2, .{
        .m = mul1748(state.s[3], state.s[4]),
        .e3 = state.r[1] & 0xFFFF,
    });
    // 1157, 1158: x18.min s5, s5, s0 and x18.min s4, s4, s0 (class 011 code 0x26) also set p1,
    // whatever s5 / s4 and p held.  The field naming p1 is OPEN.  Only those words.
    if (wordsEq(bundle, &.{ 0x4C000018, 0x00010500, 0x00004014, 0x61D53805 }) or
        wordsEq(bundle, &.{ 0x4C000018, 0x00010400, 0x00004010, 0x61D53805 })) late.add(.sets_p1);
    // 1110, 1112: the 6-syllable word below also counts e5 down, sets p7 <- (new e5 > 0, signed
    // 16), like 922's counter without the jump, and e2 <- R3 + 1 (old e2 and R4 not read).
    // Only that word.
    if (wordsEq(bundle, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 })) late.put(.is_x03_s2, .{
        .e5 = (state.e[5] -% 1) & 0xFFFF,
        .e2 = (state.r[3] +% 1) & 0xFFFF,
    });
    // 1111: the word below walks e9 <- e3 + R3 (operands read first) on top of its form's
    // effects.  Only that word.
    if (wordsEq(bundle, &.{ 0x00200018, 0x1A428000, 0x0002A700, 0x06001800 })) late.put(.is_x18_e9, (state.e[3] +% state.r[3]) & 0xFFFF);
    // 1116: the 7-syllable word below counts e5 down, sets p3 <- (new e5 > 0, signed 16) and steps A7 by
    // one, beside its form's s3 <- 8; the ctl 0x0F transfer still reads the old p3.  Where it
    // goes with p3 set is OPEN (1117: outside a kit's loaded P), so play keeps 987's park.
    // 1534 (ck17, mk383): that ctl 0x0F transfer is 00004000 00340000 ..'s jump to q + w1[28:18] on the old
    // p3 (x03's offset field); with it the route leaves c0000003 20000001 ..'s loop with silicon's A7 = 1 and
    // e5 = 0xFFFD.  The other ctl 0x0F words keep 987's park.
    if (wordsEq(bundle, &.{ 0x00004000, 0x00340000, 0x001CC400, 0x007000EF, 0x30000A0A, 0x4000000E, 0x00003002 })) late.put(.is_x00_7, .{
        .e5 = (state.e[5] -% 1) & 0xFFFF,
        .a7 = (state.readA(7) +% 1) & 0xFFFF,
        .jump = state.p[3] != 0,
    });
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
