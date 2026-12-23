//! Word-exact rules of the block, group and escape routines: what they add to the generic decode.

const std = @import("std");
const testing = std.testing;

const blocks_zig = @import("blocks.zig");
const Pre1708 = blocks_zig.Pre1708;
const Pre1715 = blocks_zig.Pre1715;
const Pre1719 = blocks_zig.Pre1719;
const Pre1722 = blocks_zig.Pre1722;
const Pre1730 = blocks_zig.Pre1730;
const routine444 = blocks_zig.routine444;
const sectionRead = blocks_zig.sectionRead;
const words1719 = blocks_zig.words1719;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const wordsEq = num_zig.wordsEq;

const slots_zig = @import("slots.zig");
const executeSlotsImpl = slots_zig.executeSlotsImpl;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;
const streamVlc = stream_zig.streamVlc;

const transform_zig = @import("transform.zig");
const satShl6_1641 = transform_zig.satShl6_1641;

/// 1650 to 1669 and 1782 to 1789: the output ring's flags, the fill element's length and the escape's stores.
pub fn ringAndEscape(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1650 (ck111, pkt_k1): st.y 20e5d8af 20e98024 also stores its value to Y:0x2EC5, the immediate it loads
    // e1 with (kit 511), beside the generic's Y:[e4] (0x2ED8): 40002829 reads the count back from 0x2EC5 and
    // 59a40287 adds 1, so silicon's second pass has R6 = s6 = s7 = 2 and packet 0 ends with Y:0x2EC5 = Y:0x2ED8
    // = 2.  INFERRED from the route.
    if (wordsEq(bundle, &.{ 0x20E5D8AF, 0x20E98024 })) late.put(.y1650, state.e[4]);
    // 1660 (ck124, ck125; INFERRED placement): c0142430 40172109 (bcc c0142430 40172109) also writes R6 <-
    // its new e2 (0x109C, 0x109D on the second pass), which silicon holds at b0003017 28000580 ...
    if (wordsEq(bundle, &.{ 0xC0142430, 0x40172109 })) late.add(.r1660);
    // 1662 (kits 527, 529): 43e00019 08010000 00001b24 68580000 leaves A1 <- Y:[e4] (0xA04 / 0xD04 in kit
    // 463's frames, whatever A16, A1, A11, R2, s9 or e2 hold), not the AGU value A16; s15 <- A16 and X:[old
    // A1] <- s9 stand.  Only that word.
    if (wordsEq(bundle, &.{ 0x43E00019, 0x08010000, 0x00001B24, 0x68580000 })) late.put(.a1662, state.getY(state.e[4] & 0xFFFF) orelse 0);
    // 1663 (kits 530, 532): (20200010 60449000, A16 <- #0) also clears R2 (0x3002 / 0x1122 in kit 463's
    // frames, p 0 and 1).  Only that word.
    if (wordsEq(bundle, &.{ 0x20200010, 0x60449000 })) late.add(.r1663);
    // 1666 (kit 538, mk108): dc333031 20240305 s6 <- sat24((s6 + s7) << 6), 00000036 16664000 ..'s form, over
    // the generic's unshifted sum; its e1 step is the generic's.  06e00016 00040002 .. 06e00016 00040002
    // 8c000105 also writes e4 <- s6[23:8] beside the generic's s7 <- e8.  Only those words.
    if (wordsEq(bundle, &.{ 0xDC333031, 0x20240305 })) late.put(.s6_1666, satShl6_1641(state.s[6], state.s[7]));
    if (wordsEq(bundle, &.{ 0x06E00016, 0x00040002, 0x8C000105 })) late.put(.e4_1666, (state.s[6] >> 8) & 0xFFFF);
    // 1667 (kit 540, mk108, mk109): 000001c0 b7840008 .. leaves e1 = s7, the value it stores at Y:[e1] (the
    // output ring's ready flag on the route), not the cell's old value; 1ac29494 0a200600 then hands it to
    // X:0x14A4.  00040230 40177000 00040230 40177000 steps e1 by 1.  Only those words.
    if (wordsEq(bundle, &.{ 0x000001C0, 0xB7840008, 0x0000001F, 0x00000001, 0x0010C020, 0x14000030, 0x00000000 })) late.put(.e1_1667, state.s[7] & 0xFFFF);
    if (wordsEq(bundle, &.{ 0x00040230, 0x40177000 })) late.put(.e1_1667, (state.e[1] +% 1) & 0xFFFF);
    // 1668, 1782 (kits 541, 609): 4000000e 03748700 and 4000000e 08748700 4000000e 08748700 read an 8-bit
    // field when p<S[27:24]> is 0: s7 <- the stream's next byte (0x12 under the pattern, 0 with the stream
    // off) and 0 when the flag is set.  The fill element's length escape.  That the read consumes the
    // byte is INFERRED.  Only those words.
    if (wordsEq(bundle, &.{ 0x4000000E, 0x03748700 }) or wordsEq(bundle, &.{ 0x4000000E, 0x08748700 })) {
        state.s[7] = if (state.p[bundle[1] >> 24] != 0) 0 else streamBits(state, 8) orelse return true;
        return true;
    }
    // 1784 (ck164, ck165): 6a000019 000a0215 .. also writes p1 <- (R10 != #{w3[4:0], w2[31]} = 11), so
    // codebook 11 falls through cd41a8d0 800203b4 into the escape loop (silicon has p1 = 0 at 5000d017
    // 28000503 .. there, 1 on the other codebooks' route).  "!=" against "<" is OPEN, as is A10, equal to R10
    // there.  Only that word.
    if (wordsEq(bundle, &.{ 0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005 })) late.put(.p1_1784, @intFromBool(state.r[10] & 0xFFFF != 11));
    // 1785: 1c000016 00f50000 .. also stores the pair's first value, 214's Y:[e<w2[24:21]>] <- s<w2[3:0]>
    // (INFERRED: the escape loop's other store is 00041770 40172000).  Only that word.
    if (wordsEq(bundle, &.{ 0x1C000016, 0x00F50000, 0xE9750002 }))
        try state.putY(gpa, state.e[11], state.s[2] & 0xFFFF);
    // 1789 (packet 4's dump): 00000ff9 00240000 17010993 04000000 also clears Y:[e2], e2 read before the word: its loop empties the
    // scale factors from 0x13CE before a channel's are read, so a band without data keeps 0 (silicon
    // has 0 in all 19).  That the 0 is a constant is INFERRED.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 }))
        try state.putY(gpa, state.e[2], 0);
    // 1669 (kit 541): d8002819 00004502 0003b000 90000000 leaves e5 = R11 + 5 (0x3010 / 0x11C0 in kit 463's
    // frames), not #5: with R11 twice the slot, the output ring's next ready flag (Y:[5 + 2 slot]).  R11 is
    // read before the word.  Only that word.
    if (wordsEq(bundle, &.{ 0xD8002819, 0x00004502, 0x0003B000, 0x90000000 })) late.put(.e5_1669, (state.r[11] +% 5) & 0xFFFF);
    return false;
}

/// 1670 to 1699: registers and flags written beside the generic decode.
pub fn countsBeside(state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1670 (kit 542): 40800236 00046200 e0250034 writes s4 <- #h[20:5] = 0x11 and s2 <- 0, both frames, p 0
    // and 1; whether s2's 0 is a load is OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x40800236, 0x00046200, 0xE0250034 })) {
        state.s[4] = (bundle[0] >> 5) & 0xFFFF;
        state.s[2] = 0;
        return true;
    }
    // 1671 (kit 542): 80000016 17040005 40016000 also steps A11 by 1.  Only that word.
    if (wordsEq(bundle, &.{ 0x80000016, 0x17040005, 0x40016000 })) late.put(.a11_1671, (state.readA(11) +% 1) & 0xFFFF);
    // 1672 (kits 541, 543): 01766800 61cc0088 .. also writes s11 <- R8, read before the word (0x3008, 0x1188
    // and a planted 0x77), p all 0.  With p all 1 it leaves the kit: OPEN. Only that word.
    if (wordsEq(bundle, &.{ 0x01766800, 0x61CC0088, 0x00000000, 0x00000003, 0xC8100000, 0x07000008, 0x0000B004 })) late.put(.s11_1672, state.r[8]);
    // 1677 (kits 550 - 552): 00000419 53304000 81008701 81e78000 also writes p2 <- (A15 != 1), read before
    // the word: A15 is c0000016 00040007 ..'s three stream bits.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000419, 0x53304000, 0x81008701, 0x81E78000 })) late.put(.p2_1677, state.readA(15) & 0xFFFF != 1);
    // 1687 (kit 559): 000001d6 90904000 600021ac also clears p3 (frames A and B, p all 1).
    if (wordsEq(bundle, &.{ 0x000001D6, 0x90904000, 0x600021AC })) late.add(.w000001d6);
    // 1689 (kit 560): 1c0278f4 42000934 also writes A8 <- #head[20:5] = 0x13C7.
    if (wordsEq(bundle, &.{ 0x1C0278F4, 0x42000934 })) late.add(.w1c0278f4);
    // 1691 (kit 560): 00000002 00000048 00006000 04900000 00007019 c0020800 also writes e2 <- e9 - 1, p3 <-
    // (that > 0, signed 16) and e9 <- 0, and its s3 is 0 (x17's X word read 0xE00000 there).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000002, 0x00000048, 0x00006000, 0x04900000, 0x00007019, 0xC0020800 })) late.put(.e9_1691, (state.e[9] -% 1) & 0xFFFF);
    // 1692 (kits 560 - 562): 42000019 00060614 0a6a2000 21d60000 also writes p3 <- (A12 == 0), read before
    // the word: A12 alone zero sets it, every other A zero clears it.
    if (wordsEq(bundle, &.{ 0x42000019, 0x00060614, 0x0A6A2000, 0x21D60000 })) late.put(.p3_1692, @intFromBool(state.readA(12) & 0xFFFF == 0));
    // 1693 (kit 560): 00000003 00400000 1d800000 10082800 278e0000 00a0c100 also writes A10 <- R2 + 0x13C7
    // (w4[31:17]; 0x3002 gave 0x43C9), R2 read before the word.
    if (wordsEq(bundle, &.{ 0x00000003, 0x00400000, 0x1D800000, 0x10082800, 0x278E0000, 0x00A0C100 })) late.put(.a10_1693, (state.r[2] +% 0x13C7) & 0xFFFF);
    // 1694 (kit 560): 28000012 a8551535 also counts e2 <- e2 - 1, p4 <- (new e2 > 0), as 00000010 a0064840
    // does.  Only that word.
    if (wordsEq(bundle, &.{ 0x28000012, 0xA8551535 })) late.put(.e2_1694, (state.e[2] -% 1) & 0xFFFF);
    // 1699 (kit 566): 1c000016 14050400 42020742 also writes p1 <- (R8 >= the group's end), 16-bit signed:
    // clear with R8 = 0 alone, set with every register 0.  INFERRED: the end is A10, as 8050aeac's test (no
    // single zero in s, e or A clears p1).
    if (wordsEq(bundle, &.{ 0x1C000016, 0x14050400, 0x42020742 })) late.put(.p1_1699, @intFromBool(sx16((state.r[8] -% state.readA(10)) & 0xFFFF) >= 0));
    return false;
}

/// 1700 to 1710: the group loop's section data.
pub fn groupLoop(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1710 (kit 572): the group loop's section data.  d0869416 02304507 .. reads s2 <- 4 stream bits (the
    // codebook), 000a2451 34c41b00 s4 <- s4 bits (the length; 5 measured) and c4000018 00000242 .. s2 <- s4
    // bits (the length after an escape; by analogy).  A width over 16, as the kits' frames have, read 0
    // (565).
    if (sectionRead(bundle)) |r| {
        const n: usize = if (r.fixed != 0) r.fixed else state.s[4];
        const v = if (n > 16) 0 else streamBits(state, n) orelse return true;
        try executeSlotsImpl(false, gpa, state, bundle);
        state.s[r.dest] = v;
        return true;
    }
    // 1700 (kit 565): d08691c4 00000505 .. writes e11 <- R10 + 0x10D2, R13 and A2 <- s4.
    if (wordsEq(bundle, &.{ 0xD08691C4, 0x00000505, 0x00040000, 0x00680000, 0x10000000, 0x81040080 })) {
        const v = state.s[4] & 0xFFFF;
        state.e[11] = (state.r[10] +% 0x10D2) & 0xFFFF;
        state.r[13] = v;
        state.setA(2, v);
        return true;
    }
    // 1701 (kits 565, 566, 572): 2fa011d7 00060400 4400000a writes e6 <- s2 and p2 <- (R5 != s4): a section
    // length that is not the escape value.
    if (wordsEq(bundle, &.{ 0x2FA011D7, 0x00060400, 0x4400000A })) {
        state.e[6] = state.s[2] & 0xFFFF;
        state.p[2] = @intFromBool((state.r[5] ^ state.s[4]) & 0xFFFF != 0);
        return true;
    }
    // 1702 (kit 565): 002001d6 0000a440 a0c20300 also writes p1 <- p1 or p2 (0 with p all clear, 1 with all
    // set, 1 on the route with p2 alone).
    if (wordsEq(bundle, &.{ 0x002001D6, 0x0000A440, 0xA0C20300 })) state.p[1] |= state.p[2];
    // 1703 (kits 565, 566, 572): 00000017 320601a0 4004df40 writes e6 and R10 <- e13 + 1 and jumps q +
    // sx11(S2[24:14]) = q + 0x13 on p1 alone.
    if (wordsEq(bundle, &.{ 0x00000017, 0x320601A0, 0x4004DF40 })) {
        const v = (state.e[13] +% 1) & 0xFFFF;
        if (state.p[1] != 0) state.pending_jmp_offset = 0x13;
        state.e[6] = v;
        state.r[10] = v;
        return true;
    }
    // 1704 (kit 565): 00000016 c5040001 4000e0c0 writes A2 beside R7 <- A2 - R3.
    if (wordsEq(bundle, &.{ 0x00000016, 0xC5040001, 0x4000E0C0 })) late.put(.a2_1704, (state.readA(2) -% state.r[3]) & 0xFFFF);
    // 1705 (kits 565, 567): 00000002 00000110 .. also writes e2 <- e2 + 1 and A5 <- A5 + A7 - R6.
    if (wordsEq(bundle, &.{ 0x00000002, 0x00000110, 0x00C00000, 0x106814A7, 0x00000810, 0x05800800 })) late.put(.w0000000200000110, .{
        .e2 = (state.e[2] +% 1) & 0xFFFF,
        .a5 = (state.readA(5) +% state.readA(7) -% state.r[6]) & 0xFFFF,
    });
    // 1706 (kit 565): 05830017 120b00c0 .. writes e11 and R7 <- e6 + 1, A6 <- R13.
    if (wordsEq(bundle, &.{ 0x05830017, 0x120B00C0, 0x400000FA })) {
        const v = (state.e[6] +% 1) & 0xFFFF;
        state.setA(6, state.r[13] & 0xFFFF);
        state.e[11] = v;
        state.r[7] = v;
        return true;
    }
    // 1707 (kit 565): b8869004 00000507 .. writes s2 and R8 <- A5, e15 <- R7 + 0x10D2.
    if (wordsEq(bundle, &.{ 0xB8869004, 0x00000507, 0x01400000, 0x78400005, 0x00000810, 0x1B002400 })) {
        const v = state.readA(5) & 0xFFFF;
        state.e[15] = (state.r[7] +% 0x10D2) & 0xFFFF;
        state.s[2] = v;
        state.r[8] = v;
        return true;
    }
    return false;
}

/// 1708, 1716, 1720, 1787 and 1788: the section data's and the escape's stream reads.
pub fn streamReads(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1708 (kits 568, 570): what a run of words write beside, or in place of, the generic.
    if (Pre1708.read(state, bundle)) |pre| {
        if (pre.alone()) {
            pre.apply(state);
            return true;
        }
        late.put(.pre1708, pre);
    }
    // 1716 (kits 575, 577): three more stream reads in the Huffman handlers.  4140002e 0204e000 and 4100002e
    // 0504e000 drop one bit and write s10 / s8 <- 1; 00180410 81004000 is R8 <- 4 bits.
    if (wordsEq(bundle, &.{ 0x00180410, 0x81004000 })) {
        state.r[8] = streamBits(state, 4) orelse return true;
        return true;
    }
    // 1720 (kits 578 to 585): the section data's reads.  b0000417 0c033b06 .. is R7 <- 9 bits and e13 <- e6 +
    // R6; 00982450 80e04000 and 40993c45 are 1727's decode; c0000416 92404384 .. is s2 <- 5 bits beside
    // 1719's.  00280410 81004000 is R8 <- 6 bits.
    if (wordsEq(bundle, &.{ 0xB0000417, 0x0C033B06, 0x60002002 })) {
        const v = streamBits(state, 9) orelse return true;
        state.e[13] = (state.e[6] +% state.r[6]) & 0xFFFF;
        state.r[7] = v;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00982450, 0x80E04000 })) {
        state.r[7] = streamVlc(state, state.s[4]) orelse return true;
        return true;
    }
    // One bit each: 0x883 R3, 0x8CA s4, 0x8D8 R5.
    const bit_1720: u32 = if (wordsEq(bundle, words1719[9])) 1 else if (wordsEq(bundle, &.{ 0xA0955417, 0x68202506, 0x00000033 })) 2 else if (wordsEq(bundle, words1719[15])) 3 else 0;
    if (bit_1720 != 0) late.put(.bit_1720, .{ .to = bit_1720, .bit = streamBits(state, 1) orelse return true });
    if (wordsEq(bundle, &.{ 0xC0000416, 0x92404384, 0x6000201C })) late.put(.s2_1720, streamBits(state, 5) orelse return true);
    // 1722: c0c006e8 is Y:[e7] <- s3 alone.
    if (wordsEq(bundle, &.{0xC0C006E8})) {
        try state.putY(gpa, state.e[7], state.s[3] & 0xFFFF);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00280410, 0x81004000 })) {
        state.r[8] = streamBits(state, 6) orelse return true;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x4140002E, 0x0204E000 }) or wordsEq(bundle, &.{ 0x4100002E, 0x0504E000 })) {
        // 1787: only while p<S1[27:24]> is clear, as the conditional reads before it: the ninth bit of
        // an escape's prefix.  The kits read it with p 0 (INFERRED for p 1, whose rows show no count).
        if (state.p[bundle[1] >> 24] == 0) _ = streamBits(state, 1) orelse return true;
        state.s[if (bundle[0] == 0x4140002E) 10 else 8] = 1;
        return true;
    }
    // 1788 (ck164): the rest of the escape.  43020445 (43020445, 43020445), 43010445 and 43050445 copy the
    // stream's bit position into s<h[18:15]>, 16 bits, so that the difference across the prefix is its
    // length; 40091445 and 400a2445 read s<h[14:11]> bits into s<h[18:15]>.  INFERRED from the standard's
    // escape; the position's width and wrap are OPEN.
    if (bundle.len == 1 and state.stream_on) {
        const d: usize = (bundle[0] >> 15) & 0xF;
        switch (bundle[0]) {
            0x40091445, 0x400A2445 => {
                const n = state.s[(bundle[0] >> 11) & 0xF] & M24;
                state.s[d] = if (n == 0 or n > 16) 0 else streamBits(state, n) orelse return true;
                return true;
            },
            else => {},
        }
    }
    return false;
}

/// 1715 to 1730: the runs of words in blocks.zig, read whole.
pub fn blockWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1715: the rest of those handlers.
    if (Pre1715.read(state, bundle)) |read| {
        var pre = read;
        if (state.stream_on and (pre.k == 21 or pre.k == 23)) pre.yd = streamVlc(state, pre.s[7]) orelse return true;
        if (pre.alone()) {
            pre.apply(state);
            return true;
        }
        late.put(.pre1715, pre);
    }
    // 1719: a run of words.
    if (Pre1719.read(state, bundle)) |pre| {
        if (pre.alone()) {
            pre.apply(state);
            return true;
        }
        late.put(.pre1719, pre);
    }
    // 1722: a run of words (whose store is here).
    if (Pre1722.read(state, bundle)) |pre| {
        if (pre.alone()) {
            if (pre.k == 22) try state.putY(gpa, pre.e[5], pre.s[7] & 0xFFFF);
            pre.apply(state);
            return true;
        }
        late.put(.pre1722, pre);
    }
    // 1730: a run of words.
    if (Pre1730.read(state, bundle)) |pre| switch (pre.k) {
        15, 19, 33, 49, 50 => {
            if (pre.k == 50 and state.p[1] != 0) return RunError.UnknownForm;
            pre.apply(state);
            return true;
        },
        else => late.put(.pre1730, pre),
    };
    return false;
}

/// 1580, 1589, 1657 and 1673: a flag, a store, a jump and 1589's routine.
pub fn routineWords(state: *State, bundle: []const u32, late: *Late(true)) void {
    // 1673 (kits 542, 544): 00000019 06a00700 81020000 41e78002 sets p8, in both frames and with s, e, R and
    // A all zero.  A constant or a compare true in every measured frame: OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000019, 0x06A00700, 0x81020000, 0x41E78002 })) late.add(.p8_1673);
    // 1657 (kit 520): (41bf928a, no form) stores s15 at X:[A18] (X:0x11C4 on the route and in the kits, A18
    // unseeded there), not the Y:[e4] value the generic stores; its R6 <- Y:[e4] stands.
    if (wordsEq(bundle, &.{0x41BF928A})) late.put(.w41bf928a, .{ state.readA(18) & 0xFFFF, state.s[15] & M24 });
    // 1580 (kits 434-436, ck46): x18 1ca00018 0013e306 80000000 a006002b also jumps on p7 (p_k = bits 0..2 of
    // k jumped, bit 3 not) to q + w1[29:18] = q + 4, 3282ad57 9802a076 .., which then runs twice (its delay
    // slot and its target).  1562 / 1563's predicate field w1[30:27] is 0 here; h[29:26] = 7 when it is 0
    // fits all three, OPEN.  Only that word.
    // Its 1501 s3 / s5 moves do not show when 3282ad57 9802a076 .. follows (kits 435, 436: s5 keeps its seed,
    // or holds the first 3282ad57 9802a076 ..'s load when taken), OPEN.
    if (wordsEq(bundle, &.{ 0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B })) late.add(.d8);
    // 1589 (kit 444): four words of 00029dd7 37208000 ..'s routine, after the generic handler.  Only those words.
    //   00000003 00000080 .. x03 00000003 00000080 07806000 00000001 0008d078 20d00100: s15 <- R3, p3 <- 1
    //   00000003 00000100 .. x03 00000003 00000100 07804000 02800001 000ad078 20000100: p2 <- 1
    //   017469c0 00000008 .. x01 017469c0 ... 5011e020 06800030 0000f004: s15 <- 0x11C3 for both seeds (its
    //          source OPEN: a constant, or a cell no seed reaches)
    //   017519c0 00000088 .. x01 017519c0 ... 5511e020 07000038 0000f004: s15 <- R5 (w4[27:24] = 5 against 017469c0 00000008 ..'s 0)
    const r444 = routine444(bundle);
    if (r444 != 0) late.put(.r444, .{ .k = r444, .r3 = state.r[3], .r5 = state.r[5], .e1 = state.e[1], .p = state.p[0..6].* });
}

test "00000ff9 clears the scale factor Y:[e2] points at before e2 is loaded (fact 1789)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x13CE;
    try state.putY(testing.allocator, 0x13CE, 0x7D);
    try state.putY(testing.allocator, 0x7F, 0x55);
    try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
    try testing.expectEqual(@as(u32, 0), state.getY(0x13CE) orelse 0xBAD);
    try testing.expectEqual(@as(u32, 0x55), state.getY(0x7F) orelse 0xBAD);
}

test "00000ff9 counts e9 down into p2 and 402c44c7's rop writes e2 (facts 1136, 1137)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[9] = 0x1090;
    try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
    try testing.expectEqual(@as(u32, 0x7F), state.e[2]);
    try testing.expectEqual(@as(u32, 0x108F), state.e[9]);
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    state.e[6] = 0x1060;
    state.r[2] = 0x3002;
    try executeBundle(testing.allocator, &state, &.{0x402C44C7});
    try testing.expectEqual(@as(u32, 0x4062), state.e[2]);
    for ([_][2]u32{ .{ 1, 0 }, .{ 0, 0xFFFF } }) |c| {
        state.e[9] = c[0];
        state.p[2] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
        try testing.expectEqual(c[1], state.e[9]);
        try testing.expectEqual(@as(u8, 0), state.p[2]);
    }
}

test "the escape: codebook 11 clears p1 at 6a000019 000a0215 .., the pair's stores and loop (1784 to 1786)" {
    const gpa = testing.allocator;
    for ([_]u32{ 10, 11 }) |book| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[10] = book;
        try executeBundle(gpa, &state, &.{ 0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005 });
        try testing.expectEqual(@as(u8, @intFromBool(book != 11)), state.p[1]);
    }
    var state = State{};
    defer state.deinit(gpa);
    state.e[11] = 0x2A70;
    state.s[2] = 0xC;
    try executeBundle(gpa, &state, &.{ 0x1C000016, 0x00F50000, 0xE9750002 });
    try testing.expectEqual(@as(?u32, 0xC), state.getY(0x2A70));
    state.e[15] = 0xFFF4;
    state.p[1] = 1;
    try executeBundle(gpa, &state, &.{ 0x00000016, 0x90000008, 0x61F9E017 });
    try testing.expectEqual(@as(u32, 0xFFFFF4), state.s[2]);
    try testing.expectEqual(@as(?i32, -25), state.pending_jmp_offset);
}

test "the escape: the prefix's length from the stream position, then that many bits (1787, 1788)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.appendSlice(gpa, &.{ 0xA5, 0x3C });
    state.stream_bit = 3;
    try executeBundle(gpa, &state, &.{0x43020445});
    try testing.expectEqual(@as(u32, 3), state.s[4]);
    state.s[2] = 5;
    try executeBundle(gpa, &state, &.{0x40091445});
    try testing.expectEqual(@as(u32, 0x5), state.s[2]);
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
    state.p[2] = 1;
    try executeBundle(gpa, &state, &.{ 0x4140002E, 0x0204E000 });
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
    state.p[2] = 0;
    try executeBundle(gpa, &state, &.{ 0x4140002E, 0x0204E000 });
    try testing.expectEqual(@as(usize, 9), state.stream_bit);
}

test "the fill element: p8 on a count of 15, then an 8-bit read (1782, 1783)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.appendSlice(gpa, &.{ 0x12, 0x34 });
    state.s[6] = 15;
    state.s[7] = 15;
    try executeBundle(gpa, &state, &.{0x60B5396D});
    try testing.expectEqual(@as(u8, 0), state.p[8]);
    try executeBundle(gpa, &state, &.{ 0x4000000E, 0x08748700 });
    try testing.expectEqual(@as(u32, 0x12), state.s[7]);
    state.p[8] = 1;
    try executeBundle(gpa, &state, &.{ 0x4000000E, 0x08748700 });
    try testing.expectEqual(@as(u32, 0), state.s[7]);
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
}

test "1ca00018 0013e306 .. moves s5 to s3, clears s5 and steps A12 (1501)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    state.s[3] = 0x323;
    state.setA(12, 0x2C0);
    try executeBundle(testing.allocator, &state, &.{ 0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B });
    try testing.expectEqual(@as(u32, 0x523), state.s[3]);
    try testing.expectEqual(@as(u32, 0), state.s[5]);
    try testing.expectEqual(@as(u32, 0x2C1), state.readA(12));
}
