//! The transform's words (facts 1610 to 1676, 1748 to 1768, 1802 to 1810), each measured alone, and
//! their fixed-point arithmetic.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const quarter1802 = num_zig.quarter1802;
const sat48 = num_zig.sat48;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// A 16-bit word sign-extended to 24 bits, as ldy loads one (fact 409).
pub fn y8_1610(state: *State, e: u32) u32 {
    return ((state.getY(e) orelse 0) & 0xFFFF) << 8 & M24;
}

fn mul1610(a: u32, b: u32) u32 {
    const p: i64 = @as(i64, sx24(a)) * @as(i64, sx24(b)) * 2;
    return @as(u32, @truncate(@as(u64, @bitCast(p)))) & M24;
}

fn neg1610(a: u32) u32 {
    return (0 -% a) & M24;
}

/// 1748 (kit 598): the transform's products are 48 bits, 2ab, in a pair of s registers hi:lo (lo
/// unsigned); an accumulate adds or subtracts one and keeps the high half rounded to nearest.  The
/// kits before it had seeds so small that each high half read 0.
pub fn mul1748(a: u32, b: u32) i64 {
    return 2 * @as(i64, sx24(a)) * sx24(b);
}

pub fn pair1748(state: *const State, hi: u4, lo: u4) i64 {
    return @as(i64, sx24(state.s[hi])) * (1 << 24) + (state.s[lo] & M24);
}

pub fn put1748(state: *State, hi: u4, lo: u4, v: i64) void {
    const w: u64 = @bitCast(sat48(v));
    state.s[hi] = @truncate((w >> 24) & M24);
    state.s[lo] = @truncate(w & M24);
}

pub fn hi1748(v: i64) u32 {
    return @truncate(@as(u64, @bitCast(sat48(v + (1 << 23)) >> 24)) & M24);
}

/// 1749 (kits 598, 602): b4000017 b802a016 ..'s scale up by the block's headroom: v << count, wrapping at 24
/// bits; a negative count shifts right, arithmetic, cut.
pub fn shift1749(v: u32, count: u32) u32 {
    const n = sx24(count);
    if (n >= 24) return 0;
    if (n >= 0) return (v << @intCast(n)) & M24;
    return @as(u32, @bitCast(sx24(v) >> @intCast(@min(-n, 24)))) & M24;
}

/// 1757 (kits 598, 601, 602): 000000e2 00000110 ..'s scale back down: v >> count rounded to nearest (half
/// up); a negative count shifts left and saturates.
pub fn shift1757(v: u32, count: u32) u32 {
    const n = sx24(count);
    if (n > 24) return 0;
    if (n > 0) return @as(u32, @bitCast((sx24(v) + (@as(i32, 1) << @intCast(n - 1))) >> @intCast(n))) & M24;
    return sat1750(@intCast(std.math.clamp(@as(i64, sx24(v)) << @intCast(@min(-n, 24)), -0x800000, 0x7FFFFF)));
}

/// 1758 (kits 598, 601): a with its low `width` bits reversed.
pub fn rev1758(a: u32, width: u32) u32 {
    const w: u5 = @intCast(@min(width & 0xFFFF, 16));
    if (w == 0) return a;
    const mask = (@as(u32, 1) << w) - 1;
    return (a & ~mask) | (@bitReverse(a & mask) >> @intCast(32 - @as(u6, w)));
}

pub fn aacLoops(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    return try aac1610(gpa, state, bundle) or try aac1611(gpa, state, bundle) or
        try aac1613(gpa, state, bundle) or try aac1616(gpa, state, bundle);
}

/// 1610 (kit 467): 00000019 a000e810 .., 00000002 00002118 .., 1c400018 12373502 .., a4000017 2002a004 .. (=
/// a4000017 2002a004 ..), 00000002 00002000 .., 10000013 a809a131, 00000016 82040000 .., 1c400018 12373307 ..
/// and 80e00019 30043004 .., word-exact; true when the bundle was one of them.
fn aac1610(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    // 1610 (kit 467): each word whole.
    if (wordsEq(bundle, &.{ 0x00000019, 0xA000E810, 0x22100A68, 0xC823A030 })) {
        // 00000019 a000e810 ..: e2 <- e4, A8 <- R4 + A7, s5 <- s5:s6 + 2 * s3 * s4 (1759).
        s[5] = hi1748(pair1748(state, 5, 6) + mul1748(s[3], s[4]));
        const a8 = (state.r[4] +% state.readA(7)) & 0xFFFF;
        state.e[2] = state.e[4];
        state.setA(8, a8);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002118, 0x008C0262, 0x18001CE5, 0x00001B18, 0x00401800 })) {
        // 00000002 00002118 ..: s1:s6 <- 2 * s1 * s3 (1759), s3 <- y8(e3), e3 += 1, A6 <- R1 + A5, A7 <- A7 + R1 + A5.
        const a6 = (state.r[1] +% state.readA(5)) & 0xFFFF;
        const a7 = (state.readA(7) +% a6) & 0xFFFF;
        put1748(state, 1, 6, mul1748(s[1], s[3]));
        s[3] = y8_1610(state, state.e[3]);
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(6, a6);
        state.setA(7, a7);
    } else if (wordsEq(bundle, &.{ 0x1C400018, 0x12373502, 0x24350226, 0xE65301E4 })) {
        // 1c400018 12373502 ..: s2 <- y8(e3), s4 <- 2 * s2 * s4 - s1:s6 (1759), s5 <- -s5, e2 -= 1, e3 += 1, A4 <- A6.
        const s4 = hi1748(mul1748(s[2], s[4]) - pair1748(state, 1, 6));
        const s5 = neg1610(s[5]);
        s[2] = y8_1610(state, state.e[3]);
        s[4] = s4;
        s[5] = s5;
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(4, state.readA(6));
    } else if (wordsEq(bundle, &.{ 0xA4000017, 0x2002A004, 0xC0005C01 })) {
        // a4000017 2002a004 .. / a4000017 2002a004 ..: s7 <- X:[A9], A9 += 1.
        const a9 = state.readA(9);
        s[7] = (state.getX(a9) orelse 0) & M24;
        state.setA(9, (a9 +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x000002E4, 0x00000000, 0x80120280, 0x00010201 })) {
        // 00000002 00002000 ..: s1:s5 <- 2 * s2 * s7, s6 <- X:[A9].
        const m = mul1748(s[2], s[7]);
        s[6] = (state.getX(state.readA(9)) orelse 0) & M24;
        put1748(state, 1, 5, m);
    } else if (wordsEq(bundle, &.{ 0x00000003, 0xA000F000, 0x014008F0, 0x00001405, 0x00040000, 0x00000900 })) {
        // 00000003 a000f000 .. (1758, kit 598): s4 <- 2 * s7 * s8 - s5:s4, A5 += 2.
        s[4] = hi1748(mul1748(s[7], s[8]) - pair1748(state, 5, 4));
        state.setA(5, (state.readA(5) +% 2) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x10000013, 0xA809A131 })) {
        // 10000013 a809a131: s4:s2 <- 2 * s2 * s6, X:[A4] <- the old s4 (1755, kits 600, 602), the round before's 1c400018 52373502 ...
        try state.putX(gpa, state.readA(4), s[4] & M24);
        put1748(state, 4, 2, mul1748(s[2], s[6]));
    } else if (wordsEq(bundle, &.{ 0x00000016, 0x82040000, 0xC00748E6 })) {
        // 00000016 82040000 ..: s2 <- s4:s2 + 2 * s3 * s7.
        s[2] = hi1748(pair1748(state, 4, 2) + mul1748(s[3], s[7]));
    } else if (wordsEq(bundle, &.{ 0x1C400018, 0x12373307, 0x63320005, 0xE60701E6 })) {
        // 1c400018 12373307 ..: s2 <- y8(e3), s3 <- -s2, s6 <- 2 * s3 * s6 - s1:s5, e3 += 1, A14 += 1.
        const s3 = neg1610(s[2]);
        const s6 = hi1748(mul1748(s[3], s[6]) - pair1748(state, 1, 5));
        s[2] = y8_1610(state, state.e[3]);
        s[3] = s3;
        s[6] = s6;
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(14, (state.readA(14) +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x80E00019, 0x30043004, 0x04DC0000, 0x06048000 })) {
        // 80e00019 30043004 ..: s7 <- y8(e3), A9 += 1, X:[A14] <- s3 (1755, kit 600; w1[31:28] as 1753's words).
        try state.putX(gpa, state.readA(14), s[3] & M24);
        s[7] = y8_1610(state, state.e[3]);
        state.setA(9, (state.readA(9) +% 1) & 0xFFFF);
    } else return false;
    return true;
}

/// 1611 (kit 468, ck67): a4000017 2002a004 .., 1c400018 52373502 .., 00000002 00002000 .., 00000002 80002028
/// .., 18f001c4 2000f501 .. and 08600019 081f0011 .., word-exact, operands read first, both seed frames, p
/// all 0 / 1, no jump; 1610's y8 / mul / neg.  True when the bundle was one of them.
fn aac1611(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0xA4000017, 0x2002A004, 0xC0004C01 })) {
        // a4000017 2002a004 ..: s3 <- X:[A9], A9 += 1.
        const a9 = state.readA(9);
        s[3] = (state.getX(a9) orelse 0) & M24;
        state.setA(9, (a9 +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x1C400018, 0x52373502, 0x12360004, 0xE60201E4 })) {
        // 1c400018 52373502 ..: s2 <- y8(e3), s4 <- 2 * s1 * s2 - s5:s4, s5 <- -s6, e3 += 1, A4 += 1.
        const s4 = hi1748(mul1748(s[1], s[2]) - pair1748(state, 5, 4));
        const s5 = neg1610(s[6]);
        s[2] = y8_1610(state, state.e[3]);
        s[4] = s4;
        s[5] = s5;
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(4, (state.readA(4) +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x008002E4, 0x001840A8, 0x40120300, 0x09010201 })) {
        // 00000002 00002000 ..: s5 <- X:[A9], s1:s6 <- 2 * s2 * s7 (1759), R3 <- R4 + A8.
        const m = mul1748(s[2], s[7]);
        const r3 = (state.r[4] +% state.readA(8)) & 0xFFFF;
        s[5] = (state.getX(state.readA(9)) orelse 0) & M24;
        put1748(state, 1, 6, m);
        state.r[3] = r3;
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x80002028, 0x00A204A4, 0x08000006, 0x00080200, 0x00C00E00 })) {
        // 00000002 80002028 ..: X:[A4] <- s4 (1755, INFERRED: 10000013 a809a131's store after the loop; 00000002 00002000 .. has none), s2:s4 <- 2 * s2 *
        // s5 (1759), e5 <- e1, A17 <- R3 + A6 (kit 473, ck72: 0x800 on the route, where 18f001c4 2000f501 ..
        // / 98f00004 00000501 .. read it).
        state.setA(17, (state.r[3] +% state.readA(6)) & 0xFFFF);
        // 1761: A16 <- R3 + A13 (0x600, the radix-8 loop's one pointer no word was seen to set).
        // INFERRED: the word and which A holding 0x480 are OPEN.
        state.setA(16, (state.r[3] +% state.readA(13)) & 0xFFFF);
        try state.putX(gpa, state.readA(4), s[4] & M24);
        put1748(state, 2, 4, mul1748(s[2], s[5]));
        state.e[5] = state.e[1];
    } else if (wordsEq(bundle, &.{ 0x18F001C4, 0x2000F501, 0x005004A6, 0x00000011, 0xC8000000, 0x01000D80 })) {
        // 18f001c4 2000f501 ..: s2 <- 2 * s3 * s5 - s1:s6 (1759), s3 <- -s2, e2 <- R3 + 0x1E00, A8 <- A17 - 1 (kit 470).
        const s2 = hi1748(mul1748(s[3], s[5]) - pair1748(state, 1, 6));
        const s3 = neg1610(s[2]);
        s[2] = s2;
        s[3] = s3;
        state.e[2] = (state.r[3] +% 0x1E00) & 0xFFFF;
        state.setA(8, (state.readA(17) -% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x08600019, 0x081F0011, 0x00001A40, 0x64230000 })) {
        // 08600019 081f0011 ..: X:[A4] <- s2 (1780, INFERRED from ck162: silicon's transform has the middle sample),
        // s3 <- 0, e2 <- Y:[e2], A4 <- R7 + A6.
        try state.putX(gpa, state.readA(4), s[2] & M24);
        const a4 = (state.r[7] +% state.readA(6)) & 0xFFFF;
        s[3] = 0;
        state.e[2] = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        state.setA(4, a4);
    } else return false;
    return true;
}

/// 1750 (kit 598): the transform's sums and differences saturate at 24 bits.
fn sat1750(v: i32) u32 {
    return @as(u32, @bitCast(std.math.clamp(v, -0x800000, 0x7FFFFF))) & M24;
}

pub fn add1613(a: u32, b: u32) u32 {
    return sat1750(sx24(a) + sx24(b));
}

pub fn sub1613(a: u32, b: u32) u32 {
    return sat1750(sx24(a) - sx24(b));
}

fn incA1613(state: *State, k: u5) void {
    state.setA(k, (state.readA(k) +% 1) & 0xFFFF);
}

/// 1613 (kits 469, 471): 080711f7 d802a011 .., 388729f7 c002a007 .., 2017e9f3 a8018000, 9e000019 400404d4 ..,
/// 8480b1f9 9f680002 .. and 1e000019 40040478 .. (no x17 form), word-exact; operands read first, kit 471's
/// one-bit seeds naming each s operand.  True when the bundle was one of them.
fn aac1613(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    // 1753: these x19 words store X:[A] <- s[w1[31:28]] (read first) at the A they step, as the
    // generic's 9e000019 b0048bf1 .., 1e000019 e0048cd3 .. and 1D5F do.  Silicon: 1D57 left s14 at A6 and 1D63 s12 at A10 (kit 598,
    // cells a later row read back); the others INFERRED from the field, kit 600 to read them.
    if (wordsEq(bundle, &.{ 0x080711F7, 0xD802A011, 0xCA055D40 })) {
        // 080711f7 d802a011 ..: s7 <- X:[A6], e5 -= 1, A2 += 1, p1 <- (new e5 > 0, signed 16; "!= 0" OPEN),
        // s14 <- s2 + s5 (1751: s14 is no part of the readouts; 3805a9f5 a1600301's sum gives it).
        s[14] = add1613(s[2], s[5]);
        s[7] = (state.getX(state.readA(6)) orelse 0) & M24;
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[5]) > 0);
        incA1613(state, 2);
    } else if (wordsEq(bundle, &.{ 0x388729F7, 0xC002A007, 0xDC007401 })) {
        // 388729f7 c002a007 ..: s13 <- X:[A14], A14 += 1, s14 <- s14 - s5 (1751: s13 as 2017e9f3 a8018000's and c886e9f5 a1600102's sums give
        // it, s14 INFERRED from the head, whose bit 23 is set in every difference here).
        s[14] = sub1613(s[14], s[5]);
        s[13] = (state.getX(state.readA(14)) orelse 0) & M24;
        incA1613(state, 14);
    } else if (wordsEq(bundle, &.{ 0x2017E9F3, 0xA8018000 })) {
        // 2017e9f3 a8018000: s15 <- s2 + s13.
        s[15] = add1613(s[2], s[13]);
    } else if (wordsEq(bundle, &.{ 0x9E000019, 0x400404D4, 0x00D20000, 0x00048048 })) {
        // 9e000019 400404d4 ..: X:[A9] <- s4, s4 <- s9 + s13, A9 += 1.
        try state.putX(gpa, state.readA(9), s[4] & M24);
        s[4] = add1613(s[9], s[13]);
        incA1613(state, 9);
    } else if (wordsEq(bundle, &.{ 0x8480B1F9, 0x9F680002, 0x80D40001, 0xC0050000 })) {
        // 8480b1f9 9f680002 ..: s1 <- s1 - s6, A10 += 1, and on p1 (inferred: 080711f7 d802a011 ..'s counter; kit 469 jumped with p all 1,
        // not with p all 0) jumps q + sx11(w1[28:18]). X:[A10] <- s12.
        try state.putX(gpa, state.readA(10), s[12] & M24);
        s[1] = sub1613(s[1], s[6]);
        incA1613(state, 10);
        if (state.p[1] != 0) {
            const f: u32 = (bundle[1] >> 18) & 0x7FF;
            state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
        }
    } else if (wordsEq(bundle, &.{ 0x1E000019, 0x40040478, 0x00E00000, 0x00080008 })) {
        // 1e000019 40040478 ..: X:[A16] <- s4, s4 <- s1 + s7, A16 += 1 (the step seen by ac8491f7 0002a005 ..'s next load).
        try state.putX(gpa, state.readA(16), s[4] & M24);
        incA1613(state, 16);
        s[4] = add1613(s[1], s[7]);
    } else if (wordsEq(bundle, &.{ 0x1E000019, 0x40048472, 0x00C80000, 0x00020008 })) {
        // 1e000019 40048472 .. (kit 472): X:[A4] <- s4, s4 <- s1 - s7, A4 += 1.
        try state.putX(gpa, state.readA(4), s[4] & M24);
        s[4] = sub1613(s[1], s[7]);
        incA1613(state, 4);
    } else return false;
    return true;
}

/// 1614 (kits 469, 471): the s / A writes of ac8491f7 0002a005 .. to 9e000019 b00487a3 ..'s words that x17's
/// generic decodes, applied after it (its other writes kept).  Values from the state before the bundle.
pub const Patch1614 = struct {
    s: u5 = 0,
    sv: u32 = 0,
    s2: u5 = 0,
    s2v: u32 = 0,
    s3: u5 = 0,
    s3v: u32 = 0,
    a: u5 = 0,
    av: u32 = 0,
    e: u5 = 0,
    ev: u32 = 0,
    e2: u5 = 0,
    e2v: u32 = 0,
    p: u5 = 0,
    pv: u8 = 0,

    pub fn apply(pt: Patch1614, state: *State) void {
        if (pt.s != 0) state.s[pt.s] = pt.sv;
        if (pt.s2 != 0) state.s[pt.s2] = pt.s2v;
        if (pt.s3 != 0) state.s[pt.s3] = pt.s3v;
        if (pt.a != 0) state.setA(pt.a, pt.av);
        if (pt.e != 0) state.e[pt.e] = pt.ev;
        if (pt.e2 != 0) state.e[pt.e2] = pt.e2v;
        if (pt.p != 0) state.p[pt.p] = pt.pv;
    }
};

pub fn patch1614(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!?Patch1614 {
    if (stageWords(state, bundle)) |pt| return pt;
    if (groupWords(state, bundle)) |pt| return pt;
    if (passWords(state, bundle)) |pt| return pt;
    if (overlapWords(state, bundle)) |pt| return pt;
    if (copyWords(state, bundle)) |pt| return pt;
    if (try butterflyWords(gpa, state, bundle)) |pt| return pt;
    if (try windowWords(gpa, state, bundle)) |pt| return pt;
    return null;
}

fn loadX(state: *State, k: u5) u32 {
    return (state.getX(state.readA(k)) orelse 0) & M24;
}

fn loadY(state: *State, k: u5) u32 {
    return (state.getY(state.e[k]) orelse 0) & 0xFFFF;
}

fn nextA(state: *State, k: u5) u32 {
    return (state.readA(k) +% 1) & 0xFFFF;
}

/// A radix stage's table, its group test, its block shift and the bit-reversed pointer.
fn stageWords(state: *State, bundle: []const u32) ?Patch1614 {
    const s = &state.s;
    if (bundle.len == 4 and (bundle[0] == 0x01200019 or bundle[0] == 0x81400019) and
        std.mem.eql(u32, bundle[1..4], &.{ 0x0A028001, 0x00003000, 0x60518B02 }))
    {
        // 1763 (kit 588): 01200019 0a028001 ..'s A8 <- A3 + 2 * w3[14:0] (0x1604: the bit-reversed cosine table; the
        // sine is 0x100 below, where 1EE5 steps).  81400019 0a028001 ..'s is INFERRED from the same words.
        return .{ .a = 8, .av = (state.readA(3) +% 2 * (bundle[3] & 0x7FFF)) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x00200019, 0x00045000, 0x104E0000, 0x01D62803 }) or
        wordsEq(bundle, &.{ 0x00200019, 0x00045000, 0x10560000, 0x01D61803 }))
    {
        // 1768 (kit 588): 00200019 00045000 .. sets p2 (R5 0x1010, A12 0x2C0 and 0x160): R<w3[14:11]> >= A<w3[19:15]>,
        // signed, the group just begun against the stage's count (kit 603: 40000005 0, 0x2C0 1, 40000005 1,
        // 0x8000 0 against A12 0x2C0; 00200019 00045000 .., R3, the same).
        return .{ .p = 2, .pv = @intFromBool(sx16(state.r[(bundle[3] >> 11) & 0xF]) >= sx16(state.readA((bundle[3] >> 15) & 0x1F))) };
    }
    if (wordsEq(bundle, &.{ 0x00000002, 0x00002310, 0x00000248, 0x10000000, 0x000A2B18, 0x01C04A00 })) {
        // 1759 (kit 601): 00000002 00002310 ..'s s1:s6 <- 2 * s2 * s4.
        const w: u64 = @bitCast(sat48(mul1748(s[2], s[4])));
        // 1804 (ck166): e2 += R7, the passes scaled so far off the block's shift (s3 is 0xF - 2 at 850198f7
        // 00002006 .. after one; R7 was 0 in the kit).  INFERRED: R7 from w5[25:22].
        return .{ .s = 1, .sv = @truncate((w >> 24) & M24), .s2 = 6, .s2v = @truncate(w & M24), .e = 2, .ev = (state.e[2] +% state.r[7]) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x80829DF8, 0x50243007, 0x0600018D, 0x4CC78000 })) {
        // 1758 (kit 601): 80829df8 50243007 ..'s A12 <- A13 + rev(A15 + 1).
        return .{ .a = 12, .av = (state.readA(13) +% rev1758((state.readA(15) +% 1) & 0xFFFF, state.r[6])) & 0xFFFF };
    }
    return null;
}

/// The window groups of a short block and the band edges scaled by them.
fn groupWords(state: *State, bundle: []const u32) ?Patch1614 {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x0C224850, 0x44160000 })) {
        // 1814 (kit 616): 0c224850 44160000's A1 and e4 <- Y:[e2], the window count (0x12A5: 8 for short
        // ones).
        const v = loadY(state, 2);
        return .{ .a = 1, .av = v, .e = 4, .ev = v };
    }
    if (wordsEq(bundle, &.{ 0x1F6009D7, 0x00050400, 0x46000006 })) {
        // 1815 (kits 616, 617): 1f6009d7 00050400 ..'s e5 <- s3 (max_sfb), p1 <- R3 >= e4: one window has
        // nothing to group (e4 1, 2, 4, 8 against R3 1; R3 0xE and 0x3003 against 0x1040).  INFERRED: e4, not
        // A1, which holds the same count, and a signed compare.
        return .{ .e = 5, .ev = s[3] & 0xFFFF, .p = 1, .pv = @intFromBool(sx16(state.r[3]) >= sx16(state.e[4])) };
    }
    if (wordsEq(bundle, &.{ 0x00000817, 0x30004008, 0x4001C400 })) {
        // 1816 (kit 617): 00000817 30004008 ..'s e4 <- e4 - 1, p1 <- (new e4 > 0), signed: windows left.
        const left = (state.e[4] -% 1) & 0xFFFF;
        return .{ .e = 4, .ev = left, .p = 1, .pv = @intFromBool(sx16(left) > 0) };
    }
    if (wordsEq(bundle, &.{ 0x00040450, 0x40174000 })) {
        // 1817 (kits 616, 617): 00040450 40174000's store steps e2 by 1: the next group's first window.
        return .{ .e = 2, .ev = (state.e[2] +% 1) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x50A6A004, 0x0002A503, 0x000000C2, 0x00500000, 0x00000000, 0x41000000 })) {
        // 1824 (kit 620): 50a6a004 0002a503 ..'s e6 <- old R10 + 0x14D4, the group's length cell.
        return .{ .e = 6, .ev = (state.r[10] +% 0x14D4) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x00823A96, 0x01050105, 0x80000100 })) {
        // 1820 (kit 619, ck174): 00823a96 01050105 ..'s e10 <- #head[20:5] = 0x11D4, the scaled band edges,
        // beside the generic's s4.
        return .{ .e = 10, .ev = 0x11D4 };
    }
    if (wordsEq(bundle, &.{ 0x00000019, 0x0002A370, 0x22000082, 0xD4000900 })) {
        // 1821 (kit 619): 00000019 0002a370 ..'s e14 <- R1 + e10 (0x40A1, 0x1A51) beside its R2 <- s1 * s4.
        return .{ .e = 14, .ev = (state.r[1] +% state.e[10]) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x00000018, 0x00040180, 0xD8F00774, 0x9C000000 })) {
        // 1822 (kit 619): 00000018 00040180 .. sets p11, 00800016 00b70158 ..'s jump, from p all 0.
        // INFERRED: p11 <- (new e7 > 0), e7 being the band count the word steps down.
        return .{ .p = 11, .pv = @intFromBool(sx16((state.e[7] -% 1) & 0xFFFF) > 0) };
    }
    return null;
}

/// The passes: products, their differences, and the quarter sums of a scaled pass.
fn passWords(state: *State, bundle: []const u32) ?Patch1614 {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x9C000016, 0x00000800, 0x86000004 })) {
        // 1760: 9c000016 00000800 ..'s e1 <- s3 beside its R1 <- s3.  INFERRED: silicon's Y:[0x14ED] holds the block's
        // headroom, which 44200027's s1 <- e1 carries there; kit 437's readout has no e1.
        return .{ .e = 1, .ev = s[3] & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x850198F7, 0x00002006, 0xC4500000 })) {
        // 1759 (kit 601): 850198f7 00002006 ..'s A13 <- A1 (0xD00; A12 held it too: A1 INFERRED, A12 having left it
        // when the route gets here).
        return .{ .a = 13, .av = state.readA(1) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x10000016, 0x9C040022, 0x21FFD601 })) {
        // 1758 (kit 598): 10000016 9c040022 ..'s s6:s1 <- 2 * s1 * s7, its jump the generic's.
        const w: u64 = @bitCast(sat48(mul1748(s[1], s[7])));
        return .{ .s = 6, .sv = @truncate((w >> 24) & M24), .s2 = 1, .s2v = @truncate(w & M24) };
    }
    if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x000C156A, 0x00000006, 0x00142B38, 0x00004200 })) {
        // 1752 (kit 598): 00000002 00002000 ..'s s10:s6 <- 2 * s5 * s11 (1748), s7 <- X:[A10].
        const w: u64 = @bitCast(sat48(mul1748(s[5], s[11])));
        return .{ .s = 10, .sv = @truncate((w >> 24) & M24), .s2 = 6, .s2v = @truncate(w & M24), .s3 = 7, .s3v = loadX(state, 10) };
    }
    if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x00081368, 0x00000004, 0x000E2B38, 0x00004200 })) {
        // 1802 (kit 601): 00000002 00002000 .. to 98154899 40000002 .., the pass scaled by 4, are 00000002
        // 00002000 .. to 9e000019 90040975 .. with other registers and each sum and difference a rounded
        // quarter.  00000002 00002000 ..'s s9:s6 <- 2 * s4 * s11, s7 <- X:[A7].
        const w: u64 = @bitCast(sat48(mul1748(s[4], s[11])));
        return .{ .s = 9, .sv = @truncate((w >> 24) & M24), .s2 = 6, .s2v = @truncate(w & M24), .s3 = 7, .s3v = loadX(state, 7) };
    }
    if (wordsEq(bundle, &.{ 0x80000003, 0x2000F002, 0x0156122B, 0x00000008, 0x00002830, 0x00040C02 })) {
        // 80000003 2000f002 ..'s s9 <- 2 * s1 * s5 - s9:s6, s6 <- X:[A10].
        return .{ .s = 9, .sv = hi1748(mul1748(s[1], s[5]) - pair1748(state, 9, 6)), .s2 = 6, .s2v = loadX(state, 10) };
    }
    if (wordsEq(bundle, &.{ 0x00000082, 0x40002000, 0x000C196B, 0x00000006, 0x9E4C0580, 0x0000064A })) {
        // 00000082 40002000 ..'s s10 <- (s7 - s9) / 4, s12:s11 <- 2 * s5 * s11.
        const w: u64 = @bitCast(sat48(mul1748(s[5], s[11])));
        return .{ .s = 10, .sv = quarter1802(sx24(s[7]) - sx24(s[9])), .s2 = 12, .s2v = @truncate((w >> 24) & M24), .s3 = 11, .s3v = @truncate(w & M24) };
    }
    if (wordsEq(bundle, &.{ 0x98154899, 0x40000002, 0x20D40001, 0xC0050000 })) {
        // 98154899 40000002 ..'s s10 <- (s6 + s9) / 4, A10 += 1.
        return .{ .s = 10, .sv = quarter1802(sx24(s[6]) + sx24(s[9])), .a = 10, .av = nextA(state, 10) };
    }
    if (wordsEq(bundle, &.{ 0x14B20970, 0x84004000 })) {
        // 1801: 14b20970 84004000, s4 <- s5 - s1, sets p2 when no scaling is due (s4 <= 0), so 49e000ab skips
        // the count in R7 (silicon's R7 at packet 4's 850198f7 00002006 .. is -2, one scaled pass; INFERRED).
        return .{ .p = 2, .pv = @intFromBool(sx24(s[5]) - sx24(s[1]) <= 0) };
    }
    if (wordsEq(bundle, &.{ 0xC0000003, 0x4000F002, 0x014E1429, 0x00000008, 0x00002830, 0x00040C02 })) {
        // 1752: c0000003 4000f002 ..'s s10 <- 2 * s1 * s4 - s10:s6, s6 <- X:[A11].
        return .{ .s = 10, .sv = hi1748(mul1748(s[1], s[4]) - pair1748(state, 10, 6)), .s2 = 6, .s2v = loadX(state, 11) };
    }
    if (wordsEq(bundle, &.{ 0x000001E2, 0x20002000, 0x00081969, 0x00000004, 0x5E880580, 0x00000642 })) {
        // 1752: 000001e2 20002000 ..'s s9 <- s7 - s10 (1750), s12:s11 <- 2 * s4 * s11.
        const w: u64 = @bitCast(sat48(mul1748(s[4], s[11])));
        return .{ .s = 9, .sv = sub1613(s[7], s[10]), .s2 = 12, .s2v = @truncate((w >> 24) & M24), .s3 = 11, .s3v = @truncate(w & M24) };
    }
    if (wordsEq(bundle, &.{ 0x9E000019, 0x90040975, 0x00D60000, 0x00058030 })) {
        // 1752: 9e000019 90040975 ..'s s9 <- s6 + s7 (1750), A11 += 1.
        return .{ .s = 9, .sv = add1613(s[6], s[7]), .a = 11, .av = nextA(state, 11) };
    }
    return null;
}

/// The overlap-add's pointers and loop counts.
fn overlapWords(state: *State, bundle: []const u32) ?Patch1614 {
    if (wordsEq(bundle, &.{ 0x0884C804, 0x20000501, 0x00020000, 0x10000000, 0x00020000, 0x03C40000 })) {
        // 1629 (kit 488, ck91): 0884c804 20000501 ..'s R1 + #0x1099 lands in e2 (the generic's e3 kept), and
        // A1 <- Y:[old e2].
        return .{ .e = 3, .ev = state.e[3], .e2 = 2, .e2v = (state.r[1] +% 0x1099) & 0xFFFF, .a = 1, .av = loadY(state, 2) };
    }
    if (wordsEq(bundle, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 })) {
        // 1629: 88a73804 00c80508 ..'s R1 + #0x14E7 lands in e1 (e3 kept), and A2 <- Y:[old e1]. 1805: on p1 it jumps q +
        // w1[28:18], the windowed overlap-add, which returns to 40229086 (kit 488's chain and kit 489's
        // p-all-1 row never reached their dumps; packet 4's samples hold the overlap).
        return .{ .e = 3, .ev = state.e[3], .e2 = 1, .e2v = (state.r[1] +% 0x14E7) & 0xFFFF, .a = 2, .av = loadY(state, 1) };
    }
    if (wordsEq(bundle, &.{ 0x00100002, 0x0000A288, 0x40000224, 0x00100000, 0x00082810, 0xC4824A00 })) {
        // 1810: 00100002 0000a288 ..'s e1 <- #head[20:11], the pass's length (0x200), as the generic does for 00100002 0000a008 ... INFERRED:
        // 040091c3 00000000 .. makes it e3's 0x1FF, the rounds silicon ran (ck173's 1b24).
        return .{ .e = 1, .ev = (bundle[0] >> 11) & 0x3FF };
    }
    if (wordsEq(bundle, &.{ 0x100C4252, 0xA2721D12 }) or wordsEq(bundle, &.{ 0x840C2252, 0xA2709D10 }) or
        wordsEq(bundle, &.{ 0x04AC2252, 0xA2711D11 }))
    {
        // 1810 (kit 615): the overlap-add's loops count in e3: 100c4252 a2721d12, 840c2252 a2709d10, 04ac2252 a2711d11 and 1B91 do e3 -= 1,
        // p1 <- the new e3 != 0 (0x1A00 ran 0x1A00 rounds).
        const n = (state.e[3] -% 1) & 0xFFFF;
        return .{ .e = 3, .ev = n, .p = 1, .pv = @intFromBool(n != 0) };
    }
    if (wordsEq(bundle, &.{ 0x040091D5, 0xA0098800 }) or wordsEq(bundle, &.{ 0x048091D5, 0xA0098800 })) {
        // 1810 (kit 615): 040091d5 a0098800, 040091d5 a0098800 and 1B8F set the count, e3 <- e1 - 1.
        return .{ .e = 3, .ev = (state.e[1] -% 1) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x0CA2A013, 0x20000401 })) {
        return .{ .a = 2, .av = state.readA(3) }; // 1808: 0ca2a013 20000401's A2 <- A3
    }
    if (wordsEq(bundle, &.{ 0x040091C3, 0x00000000, 0x01400000, 0x80800C03, 0x03FE0001, 0x00100100 })) {
        // 1808: 040091c3 00000000 ..'s A3 += w4[31:17]; 1810 (kit 615): e3 <- e1 - 1, the first loop's count.
        return .{ .a = 3, .av = (state.readA(3) +% 0x1FF) & 0xFFFF, .e = 3, .ev = (state.e[1] -% 1) & 0xFFFF };
    }
    return null;
}

/// The output copy loop's loads, counts and exits.
fn copyWords(state: *State, bundle: []const u32) ?Patch1614 {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x30003004, 0x00000502, 0x00180000, 0x0000000C, 0x00082828, 0x01404000 })) {
        // 1653 (kit 513): 1350's R6 + 6 goes to e4, not e1 (e1 kept); s5 <- X:[A4], A12 += 1.
        return .{ .e = 4, .ev = (state.r[6] +% 6) & 0xFFFF, .e2 = 1, .e2v = state.e[1], .s = 5, .sv = loadX(state, 4), .a = 12, .av = nextA(state, 12) };
    }
    if (wordsEq(bundle, &.{ 0x001FF820, 0x00000020, 0x00300194, 0x00400080, 0x0012E080, 0x06000032, 0x0060507A })) {
        // 1653 (kit 513): 1356's s5 <- X:[A12], e4 <- 0x3FF (both frames), A4 += 1.
        return .{ .s = 5, .sv = loadX(state, 12), .e = 4, .ev = 0x3FF, .a = 4, .av = nextA(state, 4) };
    }
    if (wordsEq(bundle, &.{ 0x00000062, 0x00000040, 0x00180000, 0x0200000C, 0x1C08283A, 0x80024AA0 })) {
        // 1653 (kit 513): 00000062 00000040 .. also e4 -= 1 and e8 <- old s7[23:8] (7 / 3 from 0x723 / 0x391).
        return .{ .e = 4, .ev = (state.e[4] -% 1) & 0xFFFF, .e2 = 8, .e2v = (s[7] >> 8) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x08E10010, 0x62460000 })) {
        // 1652 (kit 512): 1339's A4 is Y:[e1] (0xA01 / 0xD01), not the generic's 0x800; s7 0x800 is.
        return .{ .a = 4, .av = loadY(state, 1) };
    }
    if (wordsEq(bundle, &.{ 0x00001000, 0x02C80000, 0x00300000, 0x00C00003, 0x60A20080, 0x00000012, 0x00006502 })) {
        // 1652 (kit 512): 00001000 02c80000 .. also A12 <- Y:[e4] (0xA04 / 0xD04) and s5 <- X:[old A12] (0xE000C).
        return .{ .a = 12, .av = loadY(state, 4), .s = 5, .sv = loadX(state, 12) };
    }
    if (wordsEq(bundle, &.{ 0xB0040004, 0x0002A500, 0x004800CA, 0x00300004, 0x00000000, 0x41000000 })) {
        // 1652 (kit 512): 1347 also e1 <- old R6 + 0x80 (0x3086 / 0x11E6) and A4 -= 1.
        return .{ .e = 1, .ev = (state.r[6] +% 0x80) & 0xFFFF, .a = 4, .av = (state.readA(4) -% 1) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x00E5DB19, 0x01442000, 0x3B000000, 0x01D5B001 })) {
        // 1645 (kits 504..506, 510, ck104), 1651 (ck105, ck111): 1325's p7 <- i16(R6) >= i16(A11):
        // the A frame's A11 = 0x2B0 fits every constant bound the kits found (0x100 -> 0, 0x500 ->
        // 1), the B frame's 0x158 its 0x1166 -> 1, and the route's A11 = 2 gives pass 1 (R6 1) 0
        // and pass 2 (R6 2) 1, where silicon leaves.  The operand is INFERRED (A11 not varied).
        // s7 <- R6, e4 <- 0x2ED8 are the generic's.
        const r6: i16 = @bitCast(@as(u16, @truncate(state.r[6])));
        const a11: i16 = @bitCast(@as(u16, @truncate(state.readA(11))));
        return .{ .p = 7, .pv = @intFromBool(r6 >= a11) };
    }
    if (wordsEq(bundle, &.{ 0x22000019, 0x00064214, 0x884B2008, 0x25E08002 })) {
        // 1629, 1630, 1632: 22000019 00064214 ..'s p1 <- !p1 (kits 488..490 set it from 0 whatever Y:[e2], e2 or
        // e3; the route's p1 1 came out 0 at ck91).  INFERRED; e1 <- R1 + #0x1096 is the generic's.
        return .{ .p = 1, .pv = @intFromBool(state.p[1] == 0) };
    }
    return null;
}

/// The butterflies: sums and differences beside the next loads.
fn butterflyWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!?Patch1614 {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0xAC8491F7, 0x0002A005, 0xCA006802 })) {
        // ac8491f7 0002a005 ..: s9 <- s5 - s2, A11 += 1; 1654 (kits 515, 516, ck114, ck115): s10 <- X:[A16] (A16
        // aimed at a plant reads it back; unset, the loader's A16 gave kits 469 / 514 / 515 their
        // fixed 0xFFBF8F / 0xFFDC0F; the route's reads 0).
        return .{ .s = 9, .sv = sub1613(s[5], s[2]), .s2 = 10, .s2v = loadX(state, 16), .a = 11, .av = nextA(state, 11) };
    }
    if (wordsEq(bundle, &.{ 0x5C02D1F5, 0xA1600082 })) {
        // 5c02d1f5 a1600082: s1 <- X:[A9], s5 <- s7 + s10.
        return .{ .s = 1, .sv = loadX(state, 9), .s2 = 5, .s2v = add1613(s[7], s[10]) };
    }
    if (wordsEq(bundle, &.{ 0x3805A9F5, 0xA1600301 })) {
        // 3805a9f5 a1600301: s6 <- X:[A4], s11 <- s5 + s14.
        return .{ .s = 6, .sv = loadX(state, 4), .s2 = 11, .s2v = add1613(s[5], s[14]) };
    }
    if (wordsEq(bundle, &.{ 0xC40631F5, 0xA1600101 })) {
        // c40631f5 a1600101: s2 <- X:[A7], s12 <- s1 + s6.
        return .{ .s = 2, .sv = loadX(state, 7), .s2 = 12, .s2v = add1613(s[1], s[6]) };
    }
    if (wordsEq(bundle, &.{ 0x200279F7, 0x4002A004, 0xD8005400 })) {
        // 200279f7 4002a004 ..: s4 <- s12 + s15, s5 <- X:[A2], A8 += 1; X:[A8] <- s4 (1753, INFERRED: the
        // round before's 1e000019 40048472 ..).
        try state.putX(gpa, state.readA(8), s[4] & M24);
        return .{ .s = 4, .sv = add1613(s[12], s[15]), .s2 = 5, .s2v = loadX(state, 2), .a = 8, .av = nextA(state, 8) };
    }
    if (wordsEq(bundle, &.{ 0xC886E9F5, 0xA1600102 })) {
        // c886e9f5 a1600102: s2 <- X:[A11], s13 <- s2 - s13 (1751).
        return .{ .s = 2, .sv = loadX(state, 11), .s2 = 13, .s2v = sub1613(s[2], s[13]) };
    }
    if (wordsEq(bundle, &.{ 0x9E000019, 0xB0048BF1, 0x00C60000, 0x00018060 })) {
        // 9e000019 b0048bf1 ..: s11 <- s12 - s15, A3 += 1.
        return .{ .s = 11, .sv = sub1613(s[12], s[15]), .a = 3, .av = nextA(state, 3) };
    }
    if (wordsEq(bundle, &.{ 0x1E000019, 0xE0048CD3, 0x00CC0000, 0x00030048 })) {
        // 1e000019 e0048cd3 ..: s12 <- s9 - s13, A6 += 1.
        return .{ .s = 12, .sv = sub1613(s[9], s[13]), .a = 6, .av = nextA(state, 6) };
    }
    if (wordsEq(bundle, &.{ 0x9E000019, 0xB00487A3, 0x00CE0000, 0x00038038 })) {
        // 9e000019 b00487a3 ..: s7 <- s7 - s10, A7 += 1.
        return .{ .s = 7, .sv = sub1613(s[7], s[10]), .a = 7, .av = nextA(state, 7) };
    }
    return null;
}

/// The window loops and the copies beside them.
fn windowWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!?Patch1614 {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x000009C2, 0x80000028, 0x00040000, 0x00200000, 0x20103040, 0x80060680 })) {
        // 000009c2 80000028 .. (kit 472): e5 <- s8, A2 <- s8, s8 <- 1 (every seed frame; the generic's R4 <- s8 is right).
        return .{ .s = 8, .sv = 1, .a = 2, .av = s[8] & 0xFFFF, .e = 5, .ev = s[8] & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x98A80019, 0x00004500, 0x0840220A, 0x80000000 })) {
        // 1457 (1616, kit 476): e1 <- R3 + 0x1500.
        return .{ .e = 1, .ev = (state.r[3] +% 0x1500) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x8001DFF6, 0x00040003, 0xC0050424 })) {
        // 8001dff6 00040003 .. (1616): A7 <- #head[20:5] (0xEFF).
        return .{ .a = 7, .av = (bundle[0] >> 5) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0x30100019, 0xA6213500, 0x11803000, 0x4B508001 })) {
        // 1466 (1616): s2 <- y8(e5) (the generic kept Y[7:0]).
        return .{ .s = 2, .sv = y8_1610(state, state.e[5]) };
    }
    if (wordsEq(bundle, &.{ 0x00202019, 0x00345003, 0x014E0000, 0x00030002 })) {
        // 00202019 00345003 .. (1616): A6 += 1.
        return .{ .a = 6, .av = nextA(state, 6) };
    }
    if (wordsEq(bundle, &.{ 0x42400019, 0x08028000, 0x00003000, 0x61508001 })) {
        // 42400019 08028000 .. (1616): s2 <- X:[A1] (before its A1 -= 2).
        return .{ .s = 2, .sv = loadX(state, 1) };
    }
    if (wordsEq(bundle, &.{ 0x50000016, 0x8941A202, 0xA0A00148 })) {
        // 1481 (1616): s1 <- y8(e5), e5 += 1; 1754 (kit 598): s2 <- 2 * s1 * s2's high half (cut or
        // rounded OPEN: both products measured end below a half).
        return .{ .s = 1, .sv = y8_1610(state, state.e[5]), .s2 = 2, .s2v = hi1748(mul1748(s[1], s[2])), .e = 5, .ev = (state.e[5] +% 1) & 0xFFFF };
    }
    if (wordsEq(bundle, &.{ 0xC0800019, 0x09C28001, 0x00003000, 0x60538001 })) {
        // c0800019 09c28001 .. (1616): s4 <- X:[A7], A7 += 2.
        return .{ .s = 4, .sv = loadX(state, 7), .a = 7, .av = (state.readA(7) +% 2) & 0xFFFF };
    }
    if (bundle.len == 2 and (bundle[0] == 0x40800010 or bundle[0] == 0x80800010) and bundle[1] & ~@as(u32, 7) == 0x61640000) {
        // 40800010 61640000 (1616): s4 <- X:[A1]; 1770: A<{S[2:0], h[31:30]}>, 1673's A5 and 80800010 61640000's / 80800010 61640000's A2.
        return .{ .s = 4, .sv = loadX(state, @intCast(((bundle[1] & 7) << 2) | (bundle[0] >> 30))) };
    }
    if (wordsEq(bundle, &.{ 0x1C000019, 0x10048141, 0x00C40000, 0x00010010 }) or
        wordsEq(bundle, &.{ 0x9C000019, 0x10048141, 0x00C60000, 0x00018010 }))
    {
        // 1513 (mk363): 1677's A2 += 1, 9c000019 10048141 ..'s and 1743's A3 += 1.  1771 (INFERRED, 9e000019 b0048bf1 ..'s fields): X:[A]
        // <- s1 (w1[31:28], 1753), the pair's sum, and s1 <- s2 - s4, its difference.
        const k: u5 = @intCast((bundle[3] >> 15) & 0x1F);
        try state.putX(gpa, state.readA(k), s[1] & M24);
        return .{ .s = 1, .sv = sub1613(s[2], s[4]), .a = k, .av = nextA(state, k) };
    }
    if (wordsEq(bundle, &.{ 0x18E00019, 0x08028003, 0x00003000, 0x61560001 })) {
        // 18e00019 08028003 .. (1616): s7 <- X:[A12] (before its A12 -= 2).
        return .{ .s = 7, .sv = loadX(state, 12) };
    }
    return null;
}

/// 1616 (kits 475, 476): 0040000f a1008000, 070081c3 00000128 .., 9c01a038 02570103 .., 00200019 12543003 ..,
/// 0x1490, 0x1495 and 0x14AB, word-exact, operands read first, under kit 463's A / B frames and kit 471's
/// one-bit seeds; y8 is 1610's. True when the bundle was one of them. 1643 (kit 501): 02c00058 00046562 .. s5
/// <- sat24((s6 + s7) << 6) (00000036 16664000 ..'s form; fact 491's 0x4340 was its low 16 bits), s6 <- 2, A4
/// += 1, and Y:[e1] <- the old s5 (491).
pub fn aac1643(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    if (!wordsEq(bundle, &.{ 0x02C00058, 0x00046562, 0x00670005, 0xE2023000 })) return false;
    const s5 = state.s[5];
    state.s[5] = satShl6_1641(state.s[6], state.s[7]);
    state.s[6] = 2;
    incA1613(state, 4);
    try state.putY(gpa, state.e[1], s5);
    return true;
}

/// 1676 (kit 548): the output copy loop's stores, Y:[e1] <- s5 then e1 += 1.  02e00016 02185560 .. and
/// 02e00016 02145560 .. also do s5 <- sat24((s6 + s7) << 6) and s7 <- X:[A12], operands read first; dc333031
/// 20240305's other writes are 1666's.
pub fn copyLoop1676(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const both = wordsEq(bundle, &.{ 0x02E00016, 0x02185560, 0xEE28AC60 }) or
        wordsEq(bundle, &.{ 0x02E00016, 0x02145560, 0xEE2DAC65 });
    if (!both and !wordsEq(bundle, &.{ 0xDC333031, 0x20240305 })) return;
    state.putY(gpa, state.e[1], state.s[5] & 0xFFFF) catch return RunError.OutOfMemory;
    if (!both) return;
    state.e[1] = (state.e[1] +% 1) & 0xFFFF;
    state.s[5] = satShl6_1641(state.s[6], state.s[7]);
    state.s[7] = (state.getX(state.readA(12)) orelse 0) & M24;
}

/// 1631, 1794 (pkt_k1, pkt_k4, ck91): 0045d0b9 48010008 .. / 0045d0d9 48010008 .. / 0045d079 48010008 .. /
/// 0045d099 48010008 .. are a chain of saves: Y:[e1] <- s2, s2 <- A<w3[19:15]> (A2 / A3 / A5 / A4), e1 <-
/// #head[20:5] (0x2E85 / 0x2E86 / 0x2E83 / 0x2E84), so each word stores what the one before it loaded.
/// INFERRED from the packets' end states, no kit.
pub fn aac1631(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    if (bundle.len != 4 or bundle[1] != 0x48010008 or bundle[2] != 0x00004202) return false;
    switch (bundle[0]) {
        0x0045D0B9, 0x0045D0D9, 0x0045D079, 0x0045D099 => {},
        else => return false,
    }
    switch (bundle[3]) {
        0x62510000, 0x62518000, 0x62528000, 0x62520000 => {},
        else => return false,
    }
    const k: u5 = @intCast((bundle[3] >> 15) & 0x1F);
    const v = state.readA(k) & 0xFFFF;
    state.putY(gpa, state.e[1], state.s[2] & 0xFFFF) catch return RunError.OutOfMemory;
    state.s[2] = v;
    state.e[1] = (bundle[0] >> 5) & 0xFFFF;
    return true;
}

/// 1641 / 1643: sat24((a + b) << 6), a and b signed 24-bit (the negative clamp INFERRED).
pub fn satShl6_1641(a: u32, b: u32) u32 {
    const sum: i64 = @as(i64, sx24(a)) + sx24(b);
    const v = std.math.clamp(sum * 64, -0x800000, 0x7FFFFF);
    return @intCast(@as(u64, @bitCast(v)) & M24);
}

fn aac1616(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    return copyLoop1616(state, bundle) or
        try window1616(gpa, state, bundle) or
        try overlap1616(gpa, state, bundle);
}

/// The output copy loop: saturating sums, the saved half words, its branch and its end.
fn copyLoop1616(state: *State, bundle: []const u32) bool {
    if (wordsEq(bundle, &.{ 0x1C000015, 0x2CE383B8 })) {
        // 1638 (kit 495), 1646 (kit 506): 132B p6 <- !p7, nothing else (single-p rows: only p7 in
        // gives 0).
        state.p[6] = @intFromBool(state.p[7] == 0);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00000036, 0x16664000, 0x6A00202C })) {
        // 1641 (kits 498, 499): 1363 s6 <- (s6 + s5) << 6, saturating (0x7FFFFF seen; the
        // negative clamp is INFERRED), and s5 <- e8; operands read first.
        state.s[6] = satShl6_1641(state.s[6], state.s[5]);
        state.s[5] = state.e[8];
        return true;
    }
    if (wordsEq(bundle, &.{ 0x06C00056, 0x00856000, 0xEC350085 })) {
        // 1641 (kits 498, 499): 1366 e8 <- old s6[23:8], s6 <- 2.
        state.e[8] = @intCast((state.s[6] >> 8) & 0xFFFF);
        state.s[6] = 2;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x02E00016, 0x02185560, 0xEE28AC60 })) {
        // 1642 (kit 500): 1369 is the same long END as 8021a016 02185000 .. (9 / 8 sled cells at o0 / o1);
        // its other writes are copyLoop1676's.
        state.end_pending = true;
        state.end_long = true;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x06A00016, 0x00040004, 0x8A000105 }) or wordsEq(bundle, &.{ 0x06A00016, 0x00B40034, 0x8BFFF105 })) {
        // 1643 (kit 501): 136C s5 <- e8, e8 <- old s5[23:8] (06c00056 00856000 ..'s form, s5 / e8).  1655,
        // 1656: 1377 does the same writes (kit 501).  1676 (kit 548, ck131; 1665 void): it is the output copy
        // loop's branch, to q - 8 (02c00058 00046562 ..) on p6 after its two slots, and either way it cancels
        // 02e00016 02185560 ..'s long-END stop.
        if (bundle[1] == 0x00B40034) {
            state.shadow_jr = .not_taken;
            if (state.p[6] != 0) state.pending_jmp_offset = -8;
        }
        const s5 = state.s[5];
        state.s[5] = state.e[8];
        state.e[8] = @intCast((s5 >> 8) & 0xFFFF);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00E00018, 0x08428066, 0x0002A451, 0x02060000 })) {
        // 1643 (kit 501): 1373 s7 <- X:[A4], e1 += 1, e4 -= 1, A12 += 1; 1676 (kit 548): p6 <- (new e4 > 0),
        // signed 16-bit as 00200019 12543003 ..'s (kit 501's frames had it true).
        state.s[7] = (state.getX(state.readA(4)) orelse 0) & M24;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.e[4] = (state.e[4] -% 1) & 0xFFFF;
        incA1613(state, 12);
        state.p[6] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[4])))) > 0);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00C00056, 0x08046002, 0x40000000 })) {
        // 1640 (kit 497): 134D s6 <- 2, A4 += 1; p untouched, no jump.
        state.s[6] = 2;
        incA1613(state, 4);
        return true;
    }
    return false;
}

/// The window loops: products with the old value stored, counts, the jumps on p7, and the END they leave by.
fn window1616(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x80000019, 0xFFE80002, 0x80C80000, 0xC0050003 })) {
        // 1632 (kit 490), 1635 (ck97): 14C7 A4 <- A10 + 1, and an x03-style jr on p7 to q + sx11(w1[28:18])
        // (1619's field): the route's e8 loop.  Kit 490's p-all-1 "writes" were that jump re-running the
        // kit's own prefix.  1755 (kit 600): X:[A10] <- s7.
        const a10 = state.readA(10);
        try state.putX(gpa, a10, state.s[7] & M24);
        state.setA(4, (a10 +% 1) & 0xFFFF);
        jump1619(state, bundle, 7);
        return true;
    }
    if (wordsEq(bundle, &.{ 0xC0000010, 0x28B87F8D })) {
        // 1632 (kit 490), 1633 (ck94), 1798: 14D1 leaves whatever p holds, not by a return, for 59e0014b,
        // whose jump on p6 skips 1ae0000c .. 40400688 (packets 0 to 3: ck101, ck102 and mk90 miss them) or
        // runs them (packet 4, p6 = 0: A4, e4 and R3 at b0003017 28000580 .. are theirs, ck167).
        state.pending_jmp_offset = 0x1308 - 0x14D1;
        // 1644 (ck104): s7 is 0 at b0003017 28000580 .. (c0000010 28b87f8d's delay bundles are nops).
        state.s[7] = 0;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x0C000017, 0x4002A002, 0xC0504800 })) {
        // 1630 (kit 489): 1ACB s2 <- X:[A2], A4 <- A3 (frames A / B, p 0 / 1; no jump).
        const a3 = state.readA(3);
        s[2] = (state.getX(state.readA(2)) orelse 0) & M24;
        state.setA(4, a3);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x0040000F, 0xA1008000 })) {
        // 0040000f a1008000: s2 <- y8(e1).
        s[2] = y8_1610(state, state.e[1]);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x070081C3, 0x00000128, 0x014C0000, 0x08001004, 0x04000000, 0x00100100 })) {
        // 1460: s1 <- -s1, e5 <- e1 + 1, A4 <- A4 + 0x200, A6 <- A4.
        const a4 = state.readA(4);
        s[1] = neg1610(s[1]);
        state.e[5] = (state.e[1] +% 1) & 0xFFFF;
        state.setA(4, (a4 +% 0x200) & 0xFFFF);
        state.setA(6, a4);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x9C01A038, 0x02570103, 0x00910330, 0xEA000000 })) {
        // 1475: s1 <- -s1, e3 -= 1, e5 += 1, A7 <- #head[20:5] (0xD01).
        s[1] = neg1610(s[1]);
        state.e[3] = (state.e[3] -% 1) & 0xFFFF;
        state.e[5] = (state.e[5] +% 1) & 0xFFFF;
        state.setA(7, (bundle[0] >> 5) & 0xFFFF);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00200019, 0x12543003, 0x3ECC0330, 0x0A030000 })) {
        // 1479: s1 <- y8(e5), e3 -= 1, e5 += 1, A6 += 1, p7 <- (new e3 > 0), signed 16-bit (1622,
        // kits 481, 482: any Y:[e5] gave p7 1; e3 1 / 0 / 0x8001 gave 0, 0x8000 gave 1).  1755 (kit 600): X:[A6] <- the old s1.
        try state.putX(gpa, state.readA(6), s[1] & M24);
        const y = (state.getY(state.e[5]) orelse 0) & 0xFFFF;
        s[1] = (y << 8) & M24;
        state.e[3] = (state.e[3] -% 1) & 0xFFFF;
        state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[3])))) > 0);
        state.e[5] = (state.e[5] +% 1) & 0xFFFF;
        incA1613(state, 6);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x8040200F, 0xA3708019 })) {
        // 1490: s2 <- y8(e1), e3 <- 0x100; the loop's last product goes to X:[A6] as 1479's do (INFERRED:
        // silicon's X:0x67F / 0xA7F after packet 3 is the product, not the transform's value).
        try state.putX(gpa, state.readA(6), s[1] & M24);
        s[2] = y8_1610(state, state.e[1]);
        state.e[3] = 0x100;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00000003, 0x0000A118, 0x01400224, 0x89801C07, 0x00041810, 0x00300100 })) {
        // 1495: s1 <- 2 * s1 * s2 rounded (1759, kit 601), s2 <- y8(e1), e3 <- e1 + 1, A7 += 2; 1628 (kit
        // 487, ck89): also e1 <- old e3 - 1, the loop count of 40000003 00000000 .. (passes = old e3 - 1
        // whatever e1 was).
        s[1] = hi1748(mul1748(s[1], s[2]));
        s[2] = y8_1610(state, state.e[1]);
        const e1_1495 = state.e[1];
        state.e[1] = (state.e[3] -% 1) & 0xFFFF;
        state.e[3] = (e1_1495 +% 1) & 0xFFFF;
        state.setA(7, (state.readA(7) +% 2) & 0xFFFF);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00000002, 0x2000A118, 0x00080284, 0x18000004, 0x00081810, 0x00001E00 })) {
        // 00000002 2000a118 ..: s1 <- 2 * s2 * s4 rounded (1754, kit 598), s2 <- y8(e3), e3 += 1, A4 += 1, X:[A4] <-
        // the old s1 (1755, kit 600).
        try state.putX(gpa, state.readA(4), s[1] & M24);
        s[1] = hi1748(mul1748(s[2], s[4]));
        s[2] = y8_1610(state, state.e[3]);
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        incA1613(state, 4);
        return true;
    }
    if (wordsEq(bundle, &.{ 0xB0A80001, 0x0000A500, 0xA8000000, 0x005000E8, 0x00040000, 0x00000900, 0x21010000 })) {
        // 1617 (kit 475): b0a80001 0000a500 .. ends the program like 759's END: s1 <- 0, then two more
        // bundles run on and it halts (18 bundles, kit 477, 1618), in every frame and p state.  On the route
        // this is packet 0's hand-back.
        s[1] = 0;
        // 1627 (kit 486, the END cancelled by a not-taken 40000003 1fc80001 ..): e1 <- R6 + 0x1500 and A5 <-
        // A7 - 2 (A / B frames: 0x4506 / 0x2666, 0x26E / 0x136), operands read first.
        const a7 = state.readA(7);
        state.e[1] = (state.r[6] +% 0x1500) & 0xFFFF;
        state.setA(5, (a7 -% 2) & 0xFFFF);
        state.end_pending = true;
        state.end_long = true;
        return true;
    }
    if (wordsEq(bundle, &.{ 0x40000003, 0x1FC80001, 0xB54A0000, 0x00000005, 0x00042810, 0x0005C102 })) {
        // 1619 (kits 475, 478): 40000003 1fc80001 .. writes s2 <- X:[A5], A5 -= 2 (fall-through rows) and, on
        // p7 alone, jumps q + sx11(w1[28:18]) = -14 (00200019 12543003 ..), as 1607's word reads.
        s[2] = (state.getX(state.readA(5)) orelse 0) & M24;
        state.setA(5, (state.readA(5) -% 2) & 0xFFFF);
        jump1619(state, bundle, 7);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00000003, 0x3FE8A119, 0xB0080284, 0x18000004, 0x00001810, 0x003DC000 })) {
        // 1619 (kits 475, 478): 00000003 3fe8a119 .. writes s1 <- 2 * s2 * s4 rounded (1754, kit 598), s2 <-
        // y8(e3), e3 += 1, A4 += 1 and, on p7 alone, jumps q + sx11(w1[28:18]) = -6 (40000003 00000000 ..).
        // The taken path's writes and the target are read off the fall-through rows and the word. 1755 (kit
        // 600): X:[A4] <- the old s1.
        try state.putX(gpa, state.readA(4), s[1] & M24);
        s[1] = hi1748(mul1748(s[2], s[4]));
        s[2] = y8_1610(state, state.e[3]);
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        incA1613(state, 4);
        jump1619(state, bundle, 7);
        return true;
    }
    return false;
}

/// The overlap-add's pointers, loads and jumps, and the END that loads s1.
fn overlap1616(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x00000019, 0xB1000220, 0x00002000, 0x21A10001 })) {
        // 1807 (kits 609, 615): 00000019 b1000220 ..'s p1 <- A2 > 1, whatever R2.
        state.p[1] = @intFromBool(state.readA(2) > 1);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x80000003, 0x00000308, 0x01480200, 0x10000401, 0x04000000, 0x00940140 })) {
        // 1808 (ck173): 1B02 s1 <- X:[A2], e1 <- R2 + e2 (the window), A4 <- A1, A1 += 0x200.
        const a1 = state.readA(1);
        s[1] = (state.getX(state.readA(2)) orelse 0) & M24;
        state.e[1] = (state.r[2] +% state.e[2]) & 0xFFFF;
        state.setA(4, a1);
        state.setA(1, (a1 +% 0x200) & 0xFFFF);
        return true;
    }
    if (wordsEq(bundle, &.{ 0x00000002, 0x3E540000, 0x08000000, 0x00000000, 0x00020000, 0x00000600 })) {
        // 1808: 1B41 X:[A1] <- s1 and the jump q + sx11(w1[28:18]).  INFERRED.
        try state.putX(gpa, state.readA(1), s[1] & M24);
        state.pending_jmp_offset = 0x1AD6 - 0x1B41;
        return true;
    }
    if (adder1806(bundle)) |w| {
        // 1806 (kit 609): the overlap-add's x02, x03 and x16 words load the window and the overlap.
        const a = state.readA(w.a);
        if (w.y != 0) s[w.y] = y8_1610(state, state.e[1]);
        if (w.x != 0) s[w.x] = (state.getX(a) orelse 0) & M24;
        state.setA(w.a, if (w.down) (a -% 1) & 0xFFFF else (a +% 1) & 0xFFFF);
        if (w.jumps) jump1619(state, bundle, 1);
        if (w.r != 0) {
            state.r[w.r] = (state.r[if (w.from != 0) w.from else w.r] -% 1) & 0xFFFF;
        }
        return true;
    }
    if (wordsEq(bundle, &.{ 0x8021A016, 0x02185000, 0xE02AA700 })) {
        // 1617 (kit 475): 8021a016 02185000 .. likewise: s1 <- X:[A7], then END.
        s[1] = (state.getX(state.readA(7)) orelse 0) & M24;
        // 1627 (kit 486): also e1 += 1 and A1 <- #head[20:5] (0xD00).
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.setA(1, (bundle[0] >> 5) & 0xFFFF);
        state.end_pending = true;
        state.end_long = true;
        return true;
    }
    return false;
}

const Adder1806 = struct { w: []const u32, y: u4 = 0, x: u4 = 0, a: u5, down: bool = false, r: u4 = 0, from: u4 = 0, jumps: bool = false };

/// Fact 1806's words, 00400016 04043001 .. to 00000002 00000280 ..: s<y> <- the window at e1, s<x> <-
/// X:[A<a>], A<a> +/- 1, R<r> -= 1.
const adder_words = [_]Adder1806{
    .{ .w = &.{ 0x00400016, 0x04043001, 0x40201000 }, .y = 2, .a = 2 },
    .{ .w = &.{ 0x80000003, 0x1FF80280, 0xB0040400, 0x08100002, 0x00001808, 0x04B44040 }, .y = 1, .x = 2, .a = 2, .r = 2, .jumps = true },
    .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04881A00 }, .y = 2, .x = 1, .a = 3, .down = true, .r = 1, .from = 2 },
    .{ .w = &.{ 0xC0000003, 0x1FF80280, 0xB0460400, 0x08080003, 0x00001808, 0x04744040 }, .y = 1, .x = 2, .a = 3, .down = true, .r = 1, .jumps = true },
    .{ .w = &.{ 0x80400016, 0x02043000, 0x40201000 }, .y = 2, .a = 1 },
    .{ .w = &.{ 0x00000003, 0x1FF80281, 0xB0080400, 0x08080004, 0x00001808, 0x04744040 }, .y = 1, .x = 2, .a = 4, .r = 1, .jumps = true },
    .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04481A00 }, .y = 2, .x = 1, .a = 3, .down = true, .r = 1 },
};

fn adder1806(bundle: []const u32) ?Adder1806 {
    for (adder_words) |w| if (std.mem.eql(u32, bundle, w.w)) return w;
    return null;
}

/// 1619 (kit 478): 40000003 1fc80001 .. / 00000003 3fe8a119 .. jump q + sx11(w1[28:18]) on p7 alone; 1806's
/// words on p1.
fn jump1619(state: *State, bundle: []const u32, p: u4) void {
    state.shadow_jr = if (state.p[p] == 0) .not_taken else .taken;
    if (state.p[p] == 0) return;
    const f: u32 = (bundle[1] >> 18) & 0x7FF;
    state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
}

test "01200019 0a028001 .., 10800019 08028002 .. and 10200012 a0000002 set a group's twiddles up (1763-1765)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[3] = 2;
    state.a[4] = 0x6C0;
    try state.putX(testing.allocator, 0x1606, 0xA57D86);
    try executeBundle(testing.allocator, &state, &.{ 0x01200019, 0x0A028001, 0x00003000, 0x60518B02 });
    try testing.expectEqual(@as(u32, 0x1606), state.a[8]);
    try executeBundle(testing.allocator, &state, &.{ 0x10800019, 0x08028002, 0x00003000, 0x61540080 });
    try testing.expectEqual(@as(u32, 0xA57D86), state.s[4]);
    try testing.expectEqual(@as(u32, 0x1506), state.a[8]);
    try executeBundle(testing.allocator, &state, &.{ 0x10200012, 0xA0000002 });
    try testing.expectEqual(@as(u32, 0x6BF), state.a[4]);
}

test "00200019 00045000 .. sets p2 at a stage's last group, 08406012 a0000001 jumps back 0x3B before it (1762, 1768)" {
    for ([_]struct { u32, ?i32 }{ .{ 1, -0x3B }, .{ 3, -0x3B }, .{ 4, null } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[5] = c[0];
        state.a[12] = 4;
        state.r[3] = 0x40;
        state.a[6] = 0x6C0;
        try executeBundle(testing.allocator, &state, &.{ 0x00200019, 0x00045000, 0x104E0000, 0x01D62803 });
        try executeBundle(testing.allocator, &state, &.{ 0x60830017, 0x40000000, 0x41F14406 });
        try testing.expectEqual(c[1], state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x700), state.a[6]);
    }
}

test "x18 80829df8 steps A15 into A12 and reads a Y byte (fact 1052)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[13] = 0x2D0;
    state.a[15] = 0x2F0;
    state.e[6] = 0x1060;
    try state.putY(testing.allocator, 0x1060, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x80829DF8, 0x50243007, 0x0600018D, 0x4CC78000 });
    try testing.expectEqual(@as(u32, 0x14EF), state.e[2]);
    try testing.expectEqual(@as(u32, 0x2F1), state.a[15]);
    try testing.expectEqual(@as(u32, 0x5C1), state.a[12]);
    try testing.expectEqual(@as(u32, 0x3C00), state.s[4]);
    try testing.expectEqual(@as(u32, 0x1060), state.e[6]);
}

test "14b20970 84004000 sets p2 when no scaling is due (fact 1801)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 1, 0 }, .{ 2, 1 }, .{ 3, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[5] = 2;
        state.s[1] = c[0];
        try executeBundle(gpa, &state, &.{ 0x14B20970, 0x84004000 });
        try testing.expectEqual((2 -% c[0]) & M24, state.s[4]);
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
    }
}

/// Kit 601's frame for the words of the pass scaled by 4.
fn scaledPassFrame(gpa: std.mem.Allocator, state: *State) !void {
    const s = [_]u32{ 0, 0x538E22, 0xF1A5FC, 0x8FE2BA, 0x2E2F78, 0xCC7BBA, 0x6A94FC, 0x08D032, 0xA71C40, 0x4548B2, 0xE36BFD, 0x81BF39, 0x1FE579 };
    for (s, 0..) |v, i| state.s[i] = v;
    for ([_][3]u32{ .{ 4, 0x6C0, 0x32D9E8 }, .{ 7, 0x4C0, 0xC3F5CE }, .{ 8, 0x77F, 0x3E4532 }, .{ 10, 0x480, 0x3609B2 }, .{ 11, 0x680, 0xA515D3 } }) |a| {
        state.setA(a[0], a[1]);
        try state.putX(gpa, a[1], a[2]);
    }
}

test "2c000017 9802a034 .. to 98154899 40000002 .., a pass scaled by 4 (fact 1802, kit 601)" {
    const gpa = testing.allocator;
    const Out = struct { s: u8, v: u32 };
    const Case = struct { w: []const u32, out: []const Out };
    for ([_]Case{
        .{ .w = &.{ 0x00000002, 0x00002000, 0x00081368, 0x00000004, 0x000E2B38, 0x00004200 }, .out = &.{ .{ .s = 9, .v = 0xD271E6 }, .{ .s = 6, .v = 0x563370 }, .{ .s = 7, .v = 0xC3F5CE } } },
        .{ .w = &.{ 0x00000082, 0x40002000, 0x000C196B, 0x00000006, 0x9E4C0580, 0x0000064A }, .out = &.{ .{ .s = 10, .v = 0xF0E1E0 }, .{ .s = 12, .v = 0x32D047 }, .{ .s = 11, .v = 0x22A4D4 } } },
        .{ .w = &.{ 0x08200018, 0x80005790, 0x00501229, 0xC4742C39 }, .out = &.{ .{ .s = 7, .v = 0x138639 }, .{ .s = 9, .v = 0x3E0B8A }, .{ .s = 1, .v = 0x3E4532 } } },
        .{ .w = &.{ 0x2C000017, 0x9802A034, 0xC0056D40 }, .out = &.{.{ .s = 11, .v = 0x32D9E8 }} },
        .{ .w = &.{ 0x80000003, 0x2000F002, 0x0156122B, 0x00000008, 0x00002830, 0x00040C02 }, .out = &.{ .{ .s = 9, .v = 0x991654 }, .{ .s = 6, .v = 0x3609B2 } } },
        .{ .w = &.{ 0x98154899, 0x40000002, 0x20D40001, 0xC0050000 }, .out = &.{.{ .s = 10, .v = 0x2BF76C }} },
        .{ .w = &.{ 0xD8954899, 0x5F9C0001, 0x80CE0001, 0xC0038001 }, .out = &.{.{ .s = 10, .v = 0x095313 }} },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        try scaledPassFrame(gpa, &state);
        try executeBundle(gpa, &state, c.w);
        for (c.out) |o| try testing.expectEqual(o.v, state.s[o.s]);
    }
}

test "the overlap-add's load words, as kit 609 read them (fact 1806)" {
    const gpa = testing.allocator;
    const Case = struct { w: []const u32, s1: u32, s2: u32, r1: u32, r2: u32, a: u5, av: u32 };
    for ([_]Case{
        .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04481A00 }, .s1 = 0x7E3, .s2 = 0x123400, .r1 = 0x1110, .r2 = 0x1122, .a = 3, .av = 0x117 },
        .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04881A00 }, .s1 = 0x7E3, .s2 = 0x123400, .r1 = 0x1121, .r2 = 0x1122, .a = 3, .av = 0x117 },
        .{ .w = &.{ 0x00000003, 0x1FF80281, 0xB0080400, 0x08080004, 0x00001808, 0x04744040 }, .s1 = 0x123400, .s2 = 0x210D, .r1 = 0x1110, .r2 = 0x1122, .a = 4, .av = 0x121 },
        .{ .w = &.{ 0x00400016, 0x04043001, 0x40201000 }, .s1 = 0x91, .s2 = 0x123400, .r1 = 0x1111, .r2 = 0x1122, .a = 2, .av = 0x111 },
        .{ .w = &.{ 0x80000003, 0x1FF80280, 0xB0040400, 0x08100002, 0x00001808, 0x04B44040 }, .s1 = 0x123400, .s2 = 0xBC5, .r1 = 0x1111, .r2 = 0x1121, .a = 2, .av = 0x111 },
        .{ .w = &.{ 0x80400016, 0x02043000, 0x40201000 }, .s1 = 0x91, .s2 = 0x123400, .r1 = 0x1111, .r2 = 0x1122, .a = 1, .av = 0x109 },
        .{ .w = &.{ 0xC0000003, 0x1FF80280, 0xB0460400, 0x08080003, 0x00001808, 0x04744040 }, .s1 = 0x123400, .s2 = 0x7E3, .r1 = 0x1110, .r2 = 0x1122, .a = 3, .av = 0x117 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[1] = 0x91;
        state.s[2] = 0x111;
        state.r[1] = 0x1111;
        state.r[2] = 0x1122;
        for ([_][2]u32{ .{ 1, 0x108 }, .{ 2, 0x110 }, .{ 3, 0x118 }, .{ 4, 0x120 } }) |a| state.setA(a[0], a[1]);
        for ([_][2]u32{ .{ 0x110, 0xBC5 }, .{ 0x118, 0x7E3 }, .{ 0x120, 0x210D } }) |x| try state.putX(gpa, x[0], x[1]);
        state.e[1] = 0x820;
        try state.putY(gpa, 0x820, 0x1234);
        try executeBundle(gpa, &state, c.w);
        try testing.expectEqual(c.s1, state.s[1]);
        try testing.expectEqual(c.s2, state.s[2]);
        try testing.expectEqual(c.r1, state.r[1]);
        try testing.expectEqual(c.r2, state.r[2]);
        try testing.expectEqual(c.av, state.readA(c.a));
    }
}

test "the overlap-add's loops count in e3 (fact 1810)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0x1A00, 1 }, .{ 2, 1 }, .{ 1, 0 } }) |c| {
        for ([_][]const u32{ &.{ 0x100C4252, 0xA2721D12 }, &.{ 0x840C2252, 0xA2709D10 }, &.{ 0x04AC2252, 0xA2711D11 } }) |w| {
            var state = State{};
            defer state.deinit(gpa);
            state.e[3] = c[0];
            state.p[1] = @intCast(1 - c[1]);
            try executeBundle(gpa, &state, w);
            try testing.expectEqual(c[0] - 1, state.e[3]);
            try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[1]);
        }
    }
    for ([_][]const u32{ &.{ 0x040091D5, 0xA0098800 }, &.{ 0x048091D5, 0xA0098800 }, &.{ 0x040091C3, 0x00000000, 0x01400000, 0x80800C03, 0x03FE0001, 0x00100100 } }) |w| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[1] = 0x14E8;
        state.e[3] = 0x1A00;
        try executeBundle(gpa, &state, w);
        try testing.expectEqual(@as(u32, 0x14E7), state.e[3]);
    }
}

test "00000019 b1000220 .. sets p1 to A2 > 1 (fact 1807)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0, 0, 0 }, .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0x8000, 0, 0 }, .{ 0, 2, 1 }, .{ 0x3002, 5, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[2] = c[0];
        state.setA(2, c[1]);
        try executeBundle(gpa, &state, &.{ 0x00000019, 0xB1000220, 0x00002000, 0x21A10001 });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "00000002 3e540000 .. stores the last sample and leaves for 40229086 (fact 1808)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[1] = 0x123456;
    state.setA(1, 0x87F);
    try executeBundle(gpa, &state, &.{ 0x00000002, 0x3E540000, 0x08000000, 0x00000000, 0x00020000, 0x00000600 });
    try testing.expectEqual(@as(?u32, 0x123456), state.getX(0x87F));
    try testing.expectEqual(@as(?i32, -0x6B), state.pending_jmp_offset);
}

test "00000002 00002310 .. takes the scaled passes off the block's shift (fact 1804)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[2] = 0xF;
    state.r[7] = 0xFFFE;
    try executeBundle(gpa, &state, &.{ 0x00000002, 0x00002310, 0x00000248, 0x10000000, 0x000A2B18, 0x01C04A00 });
    try testing.expectEqual(@as(u32, 0xD), state.e[2]);
}

test "the short-window header: max_sfb, the window count, the grouping test (facts 1813 to 1815)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0xE5, 8, 0 }, .{ 0x35, 1, 1 }, .{ 0xF0, 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.stream_on = true;
        try state.stream.appendSlice(gpa, &.{ @intCast(c[0]), 0 });
        try executeBundle(gpa, &state, &.{ 0x18952416, 0x03304501, 0x60002000 });
        try testing.expectEqual(c[0] >> 4, state.s[3]);
        try testing.expectEqual(@as(usize, 4), state.stream_bit);
        state.e[2] = 0x12A5;
        try state.putY(gpa, 0x12A5, c[1]);
        try executeBundle(gpa, &state, &.{ 0x0C224850, 0x44160000 });
        try testing.expectEqual(c[1], state.e[4]);
        try testing.expectEqual(c[1], state.readA(1));
        state.r[3] = 1;
        try executeBundle(gpa, &state, &.{ 0x1F6009D7, 0x00050400, 0x46000006 });
        try testing.expectEqual(c[0] >> 4, state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "the short-window band edges, 00823a96 01050105 .. to 00000019 0002a370 .. (facts 1819 to 1822)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 1, 0 }, .{ 2, 1 }, .{ 0, 0 }, .{ 0x0D, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[7] = c[0];
        try executeBundle(gpa, &state, &.{ 0x00000018, 0x00040180, 0xD8F00774, 0x9C000000 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[11]);
        state.e[14] = 0x10E0;
        try executeBundle(gpa, &state, &.{ 0x00800016, 0x00B70158, 0x81FFEF00 });
        try testing.expectEqual(@as(u32, 0x10E1), state.s[4]);
        try testing.expectEqual(@as(?i32, if (c[1] == 1) -9 else null), state.pending_jmp_offset);
    }
    var state = State{};
    defer state.deinit(gpa);
    try executeBundle(gpa, &state, &.{ 0x00823A96, 0x01050105, 0x80000100 });
    try testing.expectEqual(@as(u32, 0x11D4), state.e[10]);
    for ([_][4]u32{ .{ 0x00000019, 0x0002A370, 0x42000082, 0xD4000900 }, .{ 0x00000019, 0x0002A370, 0x22000082, 0xD4000900 } }) |w| {
        state.r[1] = 3;
        state.s[1] = 8;
        state.s[4] = 5;
        state.e[14] = 0;
        state.r[2] = 0;
        try executeBundle(gpa, &state, &w);
        try testing.expectEqual(@as(u32, 0x11D7), state.e[14]);
        try testing.expectEqual(@as(u32, 40), state.r[2]);
    }
}

test "the group lengths, 50a6a004 0002a503 .. to 50860004 1fc8052b .. (facts 1824 to 1826)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.r[10] = 2;
    try executeBundle(gpa, &state, &.{ 0x50A6A004, 0x0002A503, 0x000000C2, 0x00500000, 0x00000000, 0x41000000 });
    try testing.expectEqual(@as(u32, 0x14D6), state.e[6]);
    state.r[10] = 2;
    try executeBundle(gpa, &state, &.{ 0x50860004, 0x1FC8052B, 0x10000000, 0, 0, 0x01000000 });
    try testing.expectEqual(@as(u32, 0x10C2), state.e[6]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    for ([_][3]u32{ .{ 8, 3, 5 }, .{ 0x1060, 0x3008, 0xFFE058 } }) |c| {
        state.e[6] = c[0];
        state.r[8] = c[1];
        state.setA(2, 0x220);
        try executeBundle(gpa, &state, &.{ 0x21510017, 0x171000C0, 0x40000110 });
        try testing.expectEqual(c[2], state.s[1]);
        try testing.expectEqual(@as(u32, 0x220), state.r[8]);
    }
}

test "c0000010 28b87f8d goes to 59e0014b (fact 1798)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        @memset(&state.p, p);
        state.r[11] = 0x400;
        state.e[1] = 0x2E8A;
        try executeBundle(gpa, &state, &.{ 0xC0000010, 0x28B87F8D });
        try testing.expectEqual(@as(i32, 0x1308 - 0x14D1), @as(i32, @intCast(state.pending_jmp_offset.?)));
        try testing.expectEqual(@as(u32, 0x400), state.r[11]);
        try testing.expectEqual(@as(u32, 0x2E8A), state.e[1]);
    }
}
