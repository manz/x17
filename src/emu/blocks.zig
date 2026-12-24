//! Runs of words measured as blocks (facts 1589, 1708, 1710, 1715, 1719, 1722, 1730): what each reads before the
//! generic decode and writes beside it, or in place of it.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const state_zig = @import("state.zig");
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

/// 1710's words: the s register read into, and the bit count (0: s4).
pub fn sectionRead(bundle: []const u32) ?struct { dest: usize, fixed: usize } {
    // 1710 (kit 572): the section data's reads.
    if (wordsEq(bundle, &.{ 0xD0869416, 0x02304507, 0x60002000 })) return .{ .dest = 2, .fixed = 4 };
    if (wordsEq(bundle, &.{ 0x000A2451, 0x34C41B00 })) return .{ .dest = 4, .fixed = 0 };
    if (wordsEq(bundle, &.{ 0xC4000018, 0x00000242, 0x20000010, 0xA022AB80 })) return .{ .dest = 2, .fixed = 0 };
    return null;
}

/// 1708's words; 13 on have no generic.
pub const words1708 = [_][]const u32{
    // 1708 (kits 568, 570): each word whole.
    &.{ 0x00000017, 0x520B0160, 0x41FF6C00 }, // 1
    &.{ 0x000001C2, 0x00000100, 0x00012000, 0x01600000, 0x00001038, 0xE0000024 }, // 2
    &.{ 0x00000237, 0xABA00008, 0x05E28859 }, // 3
    &.{ 0x00041770, 0x40172000 }, // 4
    &.{ 0x00200214, 0xB3600D00 }, // 5
    &.{ 0x004801D6, 0x01402000, 0xA122A100 }, // 6
    &.{ 0x0E000010, 0xA4F7E5EE }, // 7
    &.{ 0x1C000016, 0x00F50000, 0xE9750002 }, // 8
    &.{ 0x50006804, 0x00000503, 0x00140000, 0x30000000, 0x00000828, 0x33040000 }, // 9
    &.{ 0x51149004, 0x00000503, 0x00000000, 0x00500000, 0x00142838, 0x05404000 }, // 10
    &.{ 0x8C000016, 0x00000005, 0x84000044 }, // 11
    &.{ 0xC0000001, 0x00000587, 0x28000000, 0x00050140, 0x2E080000, 0x00000900, 0x00000000 }, // 12
    &.{ 0x00600036, 0xC1046000, 0x4000E580 }, // 13
    &.{ 0x09DA1BB0, 0x84004000 }, // 14
    &.{ 0x2200000E, 0x42750400 }, // 15
};

/// 1708: the registers the block's words read, taken before the generic runs.
pub const Pre1708 = struct {
    k: usize,
    s: [16]u32,
    e: [16]u32,
    r3: u32,
    r8: u32,
    a10: u32,
    p1: bool,
    p2: bool,

    pub fn read(state: *const State, bundle: []const u32) ?Pre1708 {
        const k = inline for (words1708, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        return .{ .k = k, .s = state.s, .e = state.e, .r3 = state.r[3] & 0xFFFF, .r8 = state.r[8] & 0xFFFF, .a10 = state.readA(10) & 0xFFFF, .p1 = state.p[1] != 0, .p2 = state.p[2] != 0 };
    }

    pub fn alone(pre: Pre1708) bool {
        return pre.k >= 13;
    }

    /// A countdown: e<i> - 1, p<j> <- new e > 0, signed 16.
    fn count(pre: Pre1708, state: *State, i: usize, j: usize) void {
        const v = (pre.e[i] -% 1) & 0xFFFF;
        state.e[i] = v;
        state.p[j] = @intFromBool(v != 0 and v < 0x8000);
    }

    pub fn apply(pre: Pre1708, state: *State) void {
        switch (pre.k) {
            6 => { // what could set p1 is OPEN: clear with s, e, R and A all zero too
                state.e[5] = pre.e[9];
                state.r[5] = pre.e[9];
                state.p[1] = 0;
            },
            12 => {
                state.e[15] = pre.r8;
                state.setA(10, (pre.a10 +% 0x1704) & 0xFFFF);
            },
            7 => pre.count(state, 15, 2),
            1, 4 => state.e[11] = (pre.e[11] +% 1) & 0xFFFF,
            10 => { // the generic's e5 goes to e6; s7 is the codebook A10 points at (ck147)
                state.s[7] = (state.getX(pre.a10) orelse 0) & M24;
                state.e[6] = state.e[5];
                state.e[5] = pre.e[5];
            },
            9 => { // the generic's e3 goes to e6, its e6 to A10
                state.setA(10, state.e[6]);
                state.e[6] = state.e[3];
                state.e[3] = pre.e[3];
            },
            // 1738: the section's width over the codebook's dimension, whose log2 is s4 (0 in the kits,
            // whose s4 is past any shift).  s2, e2 and R7 all hold the width; s2 is read (kit 596).
            11 => state.e[11] = (pre.s[2] >> @intCast(@min(pre.s[4], 24))) & 0xFFFF,
            5 => state.e[6] = pre.e[11],
            3 => {
                state.s[4] = if (pre.p1) pre.s[2] else (0 -% pre.s[2]) & M24;
                pre.count(state, 6, 1);
            },
            8 => state.e[15] = pre.s[4] & 0xFFFF,
            2 => state.p[9] = 0, // as 1: never seen set
            13 => {
                state.s[3] = 1;
                state.r[7] = pre.r3;
            },
            14 => {
                state.s[4] = pre.s[2] & pre.s[3];
                state.p[2] = @intFromBool(state.s[4] & M24 == 0);
            },
            15 => if (!pre.p2) {
                state.s[4] = (0 -% pre.s[4]) & M24;
            },
            else => unreachable,
        }
    }
};

/// 1715 (kits 575, 577): the Huffman handlers, 1c000016 00d50005 .. to 20003804 00000500 ..: what they write
/// beside the generic. From 282151d3 a4018000 on the generic does not run.
pub const words1715 = [_][]const u32{
    &.{ 0x00000018, 0x49400050, 0x800380E6, 0x0A000001 }, // 1
    &.{ 0x000001C2, 0x00000068, 0x000E0000, 0x48000000, 0x08000810, 0xA0060880 }, // 2
    &.{ 0x00040CD0, 0x40172000 }, // 3
    &.{ 0x09390235, 0xA40EE810 }, // 4
    &.{ 0x09821BF1, 0x20C01B00 }, // 5
    &.{ 0x09821BF1, 0x34074100 }, // 6
    &.{ 0x1C000016, 0x00650004, 0xE6100000 }, // 7
    &.{ 0x1C000016, 0x00B00016, 0x89FFF404 }, // 8
    &.{ 0x1C000016, 0x00D50005, 0xFE100000 }, // 9
    &.{ 0x1C000016, 0x00F50005, 0xFE100000 }, // 10
    &.{ 0x20003804, 0x00000500, 0, 0x40200000, 0x00000818, 0x27002600 }, // 11
    &.{ 0x3C0F8123, 0, 0x01000000, 0x6800280A, 0x25880850, 0x20100100 }, // 12
    &.{ 0x3C0F8123, 0, 0x01000000, 0x7800280A, 0x25880840, 0x20100100 }, // 13
    &.{ 0x9C000016, 0x00B00013, 0x85FFF204 }, // 14
    &.{ 0x00000017, 0xB7300040, 0x41FEEC0A }, // 15
    &.{ 0x02C07774, 0xC2034000 }, // 16
    &.{ 0x0C9001D7, 0x000C0400, 0x48000154 }, // 17
    &.{ 0x2200000E, 0x22750200 }, // 18
    &.{ 0x282151D3, 0xA4018000 }, // 19
    &.{ 0x285241D3, 0xA8018000 }, // 20
    &.{ 0x80000457, 0xE98B8006, 0x01E2406E }, // 21
    &.{ 0xD00000D7, 0x68128303, 0x05E48077 }, // 22
    &.{ 0xD0000457, 0xF9938303, 0x01E2406E }, // 23
};

/// 1715: the registers those words read, taken before the generic runs.
pub const Pre1715 = struct {
    k: usize,
    s: [16]u32,
    e: [16]u32,
    r: [16]u32,
    a10: u32,
    yd: u32,
    p2: bool,

    pub fn read(state: *const State, bundle: []const u32) ?Pre1715 {
        const k = inline for (words1715, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        return .{ .k = k, .s = state.s, .e = state.e, .r = state.r, .a10 = state.readA(10) & 0xFFFF, .yd = state.yd, .p2 = state.p[2] != 0 };
    }

    pub fn alone(pre: Pre1715) bool {
        return pre.k >= 15;
    }

    /// A countdown: e<i> - 1, p<j> <- new e > 0, signed 16.
    fn count(pre: Pre1715, state: *State, i: usize, j: usize) void {
        const v = (pre.e[i] -% 1) & 0xFFFF;
        state.e[i] = v;
        state.p[j] = @intFromBool(v != 0 and v < 0x8000);
    }

    /// 1737: 80000457 e98b8006 .. and d0000457 f9938303 .. load s1 / s2 with 1727's decode through the table
    /// at s7 (`yd`): kits 575 and 577 have both words read one value, that only the s registers move.  With
    /// the stream off they load the Y latch (INFERRED).
    pub fn apply(pre: Pre1715, state: *State) void {
        switch (pre.k) {
            9 => {
                state.e[13] = pre.s[15] & 0xFFFF;
                state.setA(10, pre.s[15] & 0xFFFF);
            },
            10 => {
                state.e[15] = pre.s[15] & 0xFFFF;
                state.setA(10, pre.s[15] & 0xFFFF);
            },
            7 => {
                state.e[6] = pre.s[3] & 0xFFFF;
                state.setA(8, pre.s[3] & 0xFFFF);
            },
            8 => state.e[12] = pre.s[4] & 0xFFFF,
            14 => state.e[7] = pre.s[2] & 0xFFFF,
            12, 13 => { // 0x12C4 - A10: what it counts is OPEN
                state.s[15] = (pre.s[15] +% 1) & M24;
                state.setA(10, (0x12C4 -% pre.a10) & 0xFFFF);
            },
            3 => state.e[6] = (pre.e[6] +% 1) & 0xFFFF,
            4 => {
                state.s[2] = if (pre.p2) pre.s[2] else (0 -% pre.s[2]) & M24;
                pre.count(state, 13, 2);
            },
            // 1740: the quad codes pack four values in one symbol, low bits first; s3 is the mask.
            // The kits' s3 holds every bit of their s2, so they show a copy.
            5, 6 => state.s[4] = pre.s[2] & pre.s[3],
            2 => {
                state.e[13] = pre.s[2] & 0xFFFF;
                state.setA(7, pre.s[2] & 0xFFFF);
            },
            1 => pre.count(state, 9, 5),
            11 => {
                state.s[3] = (pre.r[4] +% 7) & 0xFFFF;
                state.r[4] = (pre.r[4] +% 7) & 0xFFFF;
                state.e[7] = pre.e[7];
            },
            19 => state.s[2] = (pre.s[10] +% pre.s[4]) & M24,
            20 => state.s[4] = (pre.s[10] +% pre.s[8]) & M24,
            18 => if (!pre.p2) {
                state.s[2] = (0 -% pre.s[2]) & M24;
            },
            16 => state.r[10] = pre.r[3] & 0xFFFF,
            17 => {
                state.e[12] = pre.s[4] & 0xFFFF;
                state.r[10] = (pre.r[10] +% 1) & 0xFFFF;
            },
            15 => { // back 5 while p5 is set
                state.s[3] = (pre.e[2] -% pre.r[5]) & M24;
                if (state.p[5] != 0) state.pending_jmp_offset = -5;
            },
            21 => {
                state.s[1] = pre.yd;
                state.e[13] = pre.e[15];
                pre.count(state, 11, 1);
            },
            23 => {
                state.s[2] = pre.yd;
                state.e[7] = (pre.r[10] +% pre.e[15]) & 0xFFFF;
                pre.count(state, 11, 1);
            },
            22 => {
                // 1740: on to the next value of the symbol.  INFERRED: the shift is s5, the width of
                // one value; in the kits every register is past any shift.
                state.s[2] = (pre.s[2] & M24) >> @intCast(@min(pre.s[5], 24));
                state.e[7] = (pre.r[10] +% pre.e[15]) & 0xFFFF;
                pre.count(state, 13, 2);
            },
            else => unreachable,
        }
    }
};

/// 1719 (kits 578, 581): a run of words: what they write beside, or in place of, the generic. From 18002017
/// a0020592 .. on the generic does not run.
pub const words1719 = [_][]const u32{
    &.{ 0x00000003, 0x0002A068, 0x074160E4, 0x00000007, 0x0000C000, 0x40000110 }, // 1
    &.{ 0x00000019, 0x0002A3B8, 0x330000E2, 0xC4002200 }, // 2
    &.{ 0x0000C002, 0x0002A030, 0x00000024, 0x30180000, 0x00000808, 0x40000800 }, // 3
    &.{ 0x00040EF0, 0x40174000 }, // 4
    &.{ 0x00054E17, 0x00072200, 0x80050500 }, // 5
    &.{ 0x005001D9, 0x0002A048, 0x3300A0EA, 0xD0000180 }, // 6
    &.{ 0x00A00110, 0xA6060001 }, // 7
    &.{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004 }, // 8
    &.{ 0x18001804, 0x01B00528, 0x18000000, 0x00180000, 0x00000810, 0x25000000 }, // 9
    &.{ 0x189CD401, 0x00000501, 0xE8014000, 0x60000100, 0, 0xC4000900, 0 }, // 10
    &.{ 0x1C000016, 0x00B0005F, 0x89FFF604 }, // 11
    &.{ 0x28000457, 0x28D10380, 0x01561073 }, // 12
    &.{ 0x40400070, 0xAC060008 }, // 13
    &.{ 0xA3EE60B2, 0x36780000 }, // 14
    &.{ 0xA8008001, 0x00000583, 0xF802C000, 0x000000E0, 0x000040E0, 0xC0003900, 0 }, // 15
    &.{ 0xA897D417, 0x08002D03, 0x60002002 }, // 16
    &.{ 0xC0000416, 0x92404384, 0x6000201C }, // 17
    &.{ 0xFFFFF9C2, 0x00000107, 0x00006000, 0x02180000, 0x00001038, 0xE0000024 }, // 18
    &.{ 0x000001C2, 0x00000068, 0x00C00000, 0x00280008, 0x10000810, 0x99420080 }, // 19
    &.{ 0x05840017, 0x10390080, 0x40000006 }, // 20
    &.{ 0x18002017, 0xA0020592, 0x6025B800 }, // 21
    &.{ 0x20000019, 0x3FA40088, 0x00050000, 0xE0000001 }, // 22
};

pub const Pre1719 = struct {
    k: usize,
    s: [16]u32,
    e: [16]u32,
    r: [16]u32,
    a7: u32,
    a8: u32,
    a10: u32,

    pub fn read(state: *const State, bundle: []const u32) ?Pre1719 {
        const k = inline for (words1719, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        return .{ .k = k, .s = state.s, .e = state.e, .r = state.r, .a7 = state.readA(7) & 0xFFFF, .a8 = state.readA(8) & 0xFFFF, .a10 = state.readA(10) & 0xFFFF };
    }

    pub fn alone(pre: Pre1719) bool {
        return pre.k >= 19;
    }

    fn signed(v: u32) u32 {
        return @as(u32, @bitCast(@as(i32, @intCast(sx16(v & 0xFFFF))))) & M24;
    }

    pub fn apply(pre: Pre1719, state: *State) void {
        switch (pre.k) {
            7 => state.e[8] = pre.e[3],
            6 => state.p[5] = 1,
            14 => {
                state.s[1] = signed(state.s[1]);
                state.p[11] = @intFromBool(pre.a8 == 0);
            },
            10 => {
                state.e[2] = (pre.r[3] +% 0x139A) & 0xFFFF;
                state.p[5] = @intFromBool(pre.a8 == 0);
            },
            9 => {
                state.s[2] = (pre.r[3] +% 3) & 0xFFFF;
                state.e[5] = pre.e[5];
                if (state.p[5] != 0) state.pending_jmp_offset = 0x6C;
            },
            13 => state.e[2] = (pre.e[6] -% 1) & 0xFFFF,
            3 => state.e[6] = pre.e[6],
            2 => state.r[4] = (pre.e[2] -% pre.r[4]) & 0xFFFF,
            17 => {
                state.s[3] = signed(state.s[3]);
                state.e[9] = state.s[3] & 0xFFFF;
            },
            15 => {
                state.e[7] = (pre.r[5] -% 0x10) & 0xFFFF;
                state.p[11] = @intFromBool(pre.a7 == 0);
            },
            1 => {
                state.e[13] = (pre.s[2] *% pre.s[7]) & 0xFFFF;
                state.p[11] = @intFromBool(sx16(pre.a7) <= 0);
            },
            16 => {
                state.e[6] = pre.e[6];
                state.e[7] = (pre.r[5] +% 0x12FA) & 0xFFFF;
                state.r[5] = 0;
            },
            12 => {
                state.s[4] = signed(state.s[4]);
                // 1736: a TNS coefficient, the next R5 bits (694520c5 and 690220c5 extend its sign).
                state.s[10] = streamBits(state, pre.r[5] & 0x1F) orelse 0;
                state.p[11] = @intFromBool(sx16(state.e[12]) > 0);
            },
            11 => state.e[14] = pre.s[4] & 0xFFFF,
            4 => state.e[7] = (pre.e[7] +% 1) & 0xFFFF,
            18 => state.p[3] = 0,
            8 => {
                state.s[7] = pre.r[12] & 0xFFFF;
                state.setA(8, (pre.a10 << 1) & 0xFFFF);
            },
            5 => {
                state.e[9] &= 0xFFFF;
                state.p[1] = @intFromBool(sx16(state.e[9]) > 0);
            },
            21 => {
                state.e[4] = (pre.r[3] -% 4) & 0xFFFF;
                if (state.p[2] != 0) state.pending_jmp_offset = 0x96;
            },
            20 => {
                state.s[3] = pre.e[4];
                state.e[9] = pre.e[4];
                state.setA(8, pre.r[3] & 0xFFFF);
            },
            22 => {
                state.r[5] = pre.r[4] & 0xFFFF;
                if (state.p[1] != 0) state.pending_jmp_offset = 0xFE9;
            },
            19 => {
                const v = (pre.a8 -% pre.r[5]) & 0xFFFF;
                state.s[2] = signed(v);
                state.e[13] = pre.s[4] & 0xFFFF;
                state.r[5] = v;
            },
            else => unreachable,
        }
    }
};

/// 1730 (kit 586): a run of words: what they write beside the generic, or in its place.
pub const words1730 = [_][]const u32{
    &.{ 0x00000002, 0x0000A0B8, 0x0002042C, 0x00000001, 0x00122808, 0x00404A00 }, // 1
    &.{ 0x00000002, 0xC0000170, 0x0004A000, 0x75000002, 0x00044835, 0x30001E00 }, // 2
    &.{ 0x00000003, 0x00000170, 0x0140A000, 0x57001405, 0x01004835, 0x30300100 }, // 3
    &.{ 0x00000017, 0x36040080, 0x41F18623 }, // 4
    &.{ 0x00000018, 0x21040000, 0x00000066, 0x4031AA80 }, // 5
    &.{ 0x00000162, 0x0000A0B8, 0x0002444C, 0x00000001, 0x04122808, 0x00404A9C }, // 6
    &.{ 0x000001C2, 0x00000038, 0x01460000, 0x03900001, 0x04000006, 0x800209C0 }, // 7
    &.{ 0x00000380, 0xCCC80000, 0x000000CF, 0x00500001, 0x00200000, 0x1C000000, 0x00000000 }, // 8
    &.{ 0x000021C2, 0x00000008, 0x00018000, 0x00000000, 0x00000868, 0xC0020024 }, // 9
    &.{ 0x00004002, 0x00000000, 0x00002000, 0x20000000, 0x00008818, 0x00001000 }, // 10
    &.{ 0x00008002, 0x00000000, 0x00060A00, 0x00000000, 0x00062830, 0xC00C4200 }, // 11
    &.{ 0x00041110, 0x40173000 }, // 12
    &.{ 0x00400018, 0x00042080, 0x01303000, 0x8C622C01 }, // 13
    &.{ 0x00600019, 0x30041003, 0x02C60000, 0x1B600800 }, // 14
    &.{ 0x00BF5802, 0x00000080, 0x00060600, 0x30200000, 0x00121808, 0xC50C1A00 }, // 15
    &.{ 0x040238AF, 0xA00C0048 }, // 16
    &.{ 0x04404014, 0xC2000218 }, // 17
    &.{ 0x05380179, 0x00000180, 0x30124000, 0xCE239100 }, // 18
    &.{ 0x080001D7, 0x130D0400, 0x46000176 }, // 19
    &.{ 0x090001C3, 0x1E040028, 0x18040000, 0x00200000, 0x00000000, 0x80004030 }, // 20
    &.{ 0x0C000019, 0x082C0030, 0x00000200, 0x6B600000 }, // 21
    &.{ 0x0C02FB4F, 0xA00C0210 }, // 22
    &.{ 0x0D118063, 0x00000000, 0x01400000, 0x00001405, 0x2E420000, 0x00000100 }, // 23
    &.{ 0x0D118063, 0x00000000, 0x01400000, 0x00001405, 0x2E4A0000, 0x00000100 }, // 24
    &.{ 0x0D4298D7, 0x00C42700, 0xCA200000 }, // 25
    &.{ 0x14000017, 0x01842205, 0xC0200000 }, // 26
    &.{ 0x14A29412, 0xA5906001 }, // 27
    &.{ 0x1C200016, 0x00E55000, 0xE2182300 }, // 28
    &.{ 0x20000017, 0x224AA500, 0xC0204801 }, // 29
    &.{ 0x20000017, 0x224AA500, 0xC0204801 }, // 30
    &.{ 0x20402014, 0xC2000218 }, // 31
    &.{ 0x22E18137, 0x224AA500, 0xCA204401 }, // 32
    &.{ 0x30000016, 0x80002003, 0x8A000036 }, // 33
    &.{ 0x409DD001, 0x0002A502, 0xE8008000, 0x00000100, 0x00000001, 0xC2000900, 0x17000000 }, // 34
    &.{ 0x4C0A8135, 0xA1600301 }, // 35
    &.{ 0x4F0281D5, 0xA1600301 }, // 36
    &.{ 0x50E30136, 0x5400200C, 0x26000001 }, // 37
    &.{ 0x51430056, 0x4C00200A, 0x2C000001 }, // 38
    &.{ 0x59538017, 0xA8000505, 0x000A007A }, // 39
    &.{ 0x80000018, 0xA1040001, 0x000000E5, 0x40512180 }, // 40
    &.{ 0x80000018, 0xA1040001, 0x00000165, 0x40512280 }, // 41
    &.{ 0x80A00019, 0x02045004, 0x02460000, 0x0C232A82 }, // 42
    &.{ 0x84200019, 0x08028838, 0x00001600, 0x6E028000 }, // 43
    &.{ 0x94000017, 0x01042205, 0xC0200000 }, // 44
    &.{ 0x98001004, 0x00000501, 0x00100000, 0x20000000, 0x0000082A, 0x32060000 }, // 45
    &.{ 0x98421813, 0x2BE0AF02 }, // 46
    &.{ 0x98A54E13, 0x23AC7B02 }, // 47
    &.{ 0x9C000019, 0x23040111, 0x02C60000, 0x00515D98 }, // 48
    &.{ 0x9C00100E, 0x30060301 }, // 49
    &.{ 0xA1538019, 0x37C4050D, 0x00000000, 0xE0000001 }, // 50
    &.{ 0xB8000016, 0x00058002, 0xE6000030 }, // 51
    &.{ 0xCC82A9D5, 0xA1600180 }, // 52
    &.{ 0xD80319D9, 0xBEE00380, 0x12C00000, 0xCC000882 }, // 53
    &.{ 0xFFFC01E0, 0x0000E837, 0x100C0418, 0x003000A0, 0x02126000, 0x16000002, 0x5203506A }, // 54
};

pub const Pre1730 = struct {
    k: usize,
    s1: u32,
    s2: u32,
    s3: u32,
    s5: u32,
    e: [16]u32,
    r: [16]u32,
    a: [10]u32,
    y4: u32,
    y7: u32,
    x: [4]u32,
    x5: u32,
    x9: u32,
    y6: u32,
    y5: u32,

    pub fn read(state: *const State, bundle: []const u32) ?Pre1730 {
        const k = inline for (words1730, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        var a: [10]u32 = undefined;
        for (&a, 0..) |*v, i| v.* = state.readA(@as(u32, @intCast(i))) & 0xFFFF;
        var x: [4]u32 = undefined;
        for (&x, a[0..4]) |*v, at| v.* = (state.getX(at) orelse 0) & M24;
        return .{ .k = k, .s1 = state.s[1], .s2 = state.s[2], .s3 = state.s[3], .s5 = state.s[5], .e = state.e, .r = state.r, .a = a, .x = x, .x5 = (state.getX(a[5]) orelse 0) & M24, .x9 = (state.getX(a[9]) orelse 0) & M24, .y6 = (state.getY(state.e[6]) orelse 0) & 0xFFFF, .y5 = (state.getY(state.e[5]) orelse 0) & 0xFFFF, .y4 = (state.getY(state.e[4]) orelse 0) & 0xFFFF, .y7 = (state.getY(state.e[7]) orelse 0) & 0xFFFF };
    }

    pub fn apply(pre: Pre1730, state: *State) void {
        switch (pre.k) {
            45 => {
                state.e[2] = pre.e[2];
                state.e[3] = pre.y4;
                state.e[4] = (pre.r[3] +% 2) & 0xFFFF;
                state.setA(8, pre.y4);
            },
            34 => {
                state.e[4] = (pre.r[8] +% 0x13BA) & 0xFFFF;
                state.p[2] = 0;
            },
            12 => state.e[8] = (pre.e[8] +% 1) & 0xFFFF,
            47 => state.setA(5, pre.a[6]),
            43 => {
                state.s[1] = pre.x[2];
                state.e[7] = pre.y7;
                state.r[1] = (pre.a[5] +% 1) & 0xFFFF;
            },
            7 => {
                state.e[7] = @abs(sx24(pre.s1)) & 0xFFFF; // 1742
                state.r[2] = state.e[7];
                state.e[12] = (pre.e[7] -% 1) & 0xFFFF;
            },
            18 => {
                state.r[2] = (0 -% pre.e[7]) & 0xFFFF;
                // 1742: the sign 09390231 21ad7520 gives the product, here and in 00000162 0000a0b8 .. (kit
                // 597: 0 counts as positive).
                state.p[2] = @intFromBool(sx24(pre.s1) >= 0);
            },
            29, 30, 32 => state.setA(9, (pre.r[2] +% pre.a[5] +% pre.a[8]) & 0xFFFF),
            1 => state.e[7] = pre.r[1] & 0xFFFF,
            6 => {
                state.e[7] = pre.r[1] & 0xFFFF;
                state.p[2] = @intFromBool(sx24(pre.s1) >= 0);
            },
            48 => {
                // 1741: the coefficient's exponent plus its band's.  In the kits' seeds that sum is
                // also 2 * s2.
                state.s[1] = (pre.s1 +% pre.s3) & M24;
                state.setA(3, pre.a[2]);
            },
            28 => {
                state.s[1] = pre.x[3];
                state.e[14] = pre.s1 & 0xFFFF;
            },
            // Kit 587.  The table at X:0x1725 is indexed by A5.
            24 => {
                state.s[3] = @as(u32, @bitCast(sx24(pre.s3) >> 2)) & M24;
                state.setA(5, (pre.a[5] +% 0x1725) & 0xFFFF);
            },
            36 => {
                state.s[5] = (0 -% pre.s3) & M24;
                state.s[6] = pre.x5;
            },
            // Kits 589, 592: p1 is Y:[e4] even (0, 2, 8 give 1; 1, 3, 9, 0x7FFF, 0xFFFF give 0).
            10 => state.p[1] = @intFromBool(pre.y4 & 1 == 0),
            // Kit 592.  No store or jump of its shows in it.
            19 => {
                state.e[13] = pre.s3 & 0xFFFF;
                state.r[11] = (pre.r[11] +% 1) & 0xFFFF;
            },
            14 => state.setA(6, pre.r[1] & 0xFFFF),
            9 => state.p[12] = 0, // in every row of kit 592; what it tests is not known
            // Kit 588.
            40 => {
                state.r[3] = pre.r[4];
                state.setA(7, (pre.a[5] +% pre.a[2]) & 0xFFFF);
            },
            44 => {
                state.setA(4, (pre.r[1] +% pre.a[5] +% pre.a[2]) & 0xFFFF);
                state.setA(11, (pre.r[1] +% pre.a[5]) & 0xFFFF);
            },
            // 1803: the scaled pass's 21 and 22, by the fields that name A7, A4 and A11 there (w2[9:5];
            // w1[25:22]; w1's 5 with h[31]).  INFERRED.
            41 => {
                state.r[5] = pre.r[4];
                state.setA(11, (pre.a[5] +% pre.a[2]) & 0xFFFF);
            },
            26 => {
                state.setA(6, (pre.r[1] +% pre.a[5] +% pre.a[2]) & 0xFFFF);
                state.setA(10, (pre.r[1] +% pre.a[5]) & 0xFFFF);
            },
            // Kit 593: the dequantiser and what leads to it.
            16 => state.e[9] = pre.e[8],
            22 => state.e[2] = (pre.e[8] -% 1) & 0xFFFF,
            11 => state.setA(3, 0x10),
            5 => {
                state.r[5] = pre.r[5];
                state.setA(3, (pre.a[3] -% pre.r[5] +% pre.a[6]) & 0xFFFF);
            },
            42 => state.setA(9, (pre.r[5] +% pre.a[6]) & 0xFFFF),
            15 => {
                state.s[1] = pre.y6 << 8;
                state.s[3] = pre.x9;
                state.setA(3, 0x17EB);
            },
            13 => {
                state.s[1] = 0;
                state.s[2] = pre.y6 << 8;
                state.s[3] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, sx24(pre.s1)) * sx24(pre.s3) * 2)))) & M24;
            },
            54 => {
                state.s[5] = pre.x[3];
                state.setA(3, (pre.r[2] +% pre.a[5]) & 0xFFFF);
            },
            52 => {
                state.s[3] = pre.x[3];
                state.s[5] = (pre.s3 -% pre.s5) & M24;
            },
            // Kit 593: 0xA88 and 0xA8F also move A3 to R1 + two A registers, not told apart yet.
            38 => state.s[5] = 0,
            37 => state.s[5] = 0,
            49 => {
                state.s[3] = (pre.s3 -% 1) & M24;
                state.setA(3, 0x80);
            },
            53 => {
                state.r[1] = (pre.e[6] -% pre.r[1]) & 0xFFFF;
                if (state.p[4] != 0) state.pending_jmp_offset = -0x48; // kit 596
            },
            51 => state.setA(5, pre.s3 & 3), // 1743: the quarter step, 00827937 40060000 ..'s index
            // Kit 593: as 0d118063 00000000 .. and 4f0281d5 a1600301, with 00827937 40060000 .. and s3 + 1.
            23 => {
                state.s[3] = @as(u32, @bitCast(sx24(pre.s3) >> 2)) & M24;
                state.setA(5, (pre.a[5] +% 0x1721) & 0xFFFF);
            },
            35 => {
                state.s[5] = (pre.s3 +% 1) & M24;
                state.s[6] = pre.x5;
            },
            21 => state.e[6] = pre.y5,
            // Kit 593.
            46 => state.setA(5, (pre.r[5] +% pre.a[6]) & 0xFFFF),
            // Kit 593.  p5 is the stepped count > 0 (its rows with every e 0, 1 and 2).
            27 => {
                state.setA(2, pre.a[5]);
                state.e[12] = (pre.e[12] -% 1) & 0xFFFF;
                state.p[2] = @intFromBool(sx16(state.e[12]) > 0);
            },
            39 => state.p[5] = @intFromBool(sx16((pre.e[10] -% 1) & 0xFFFF) > 0),
            3 => {
                state.e[10] = (pre.e[14] -% 1) & 0xFFFF;
                state.e[14] = (pre.e[10] +% 1) & 0xFFFF;
                state.setA(5, (pre.a[5] +% 0x80) & 0xFFFF);
                state.p[5] = @intFromBool(sx16(state.e[10]) > 0);
            },
            2 => {
                state.e[10] = (pre.e[10] -% 1) & 0xFFFF;
                state.e[14] = (pre.e[14] +% 1) & 0xFFFF;
                state.p[5] = @intFromBool(sx16(state.e[10]) > 0);
            },
            // Kit 593.
            4 => state.e[4] = (pre.e[4] +% pre.r[1]) & 0xFFFF,
            // Kits 588, 593, 594.  a1538019 37c4050d .. jumps on p1, past the ladder: refused.
            50 => state.e[11] = (pre.r[4] +% 0x2A70) & 0xFFFF,
            20 => {
                state.r[4] = pre.s2 & 0xFFFF;
                state.setA(2, pre.s2 & 0xFFFF);
            },
            // Kits 593, 595.
            17 => state.setA(3, (pre.r[2] +% pre.a[1] +% pre.a[2]) & 0xFFFF),
            25 => state.setA(3, (pre.r[1] +% pre.a[3] +% pre.a[7]) & 0xFFFF),
            31 => state.setA(3, (pre.r[1] +% pre.a[2] +% pre.a[8]) & 0xFFFF),
            // 1743.  00000380 ccc80000 .. as b8000016 00058002 .., INFERRED: its kit rows were cut by its
            // jump.  30000016 80002003 ..: kits 593 .. 596.
            8 => state.setA(5, pre.s3 & 3),
            33 => {
                state.e[6] = (pre.s1 >> 4) & 0xFFFF;
                state.r[4] = state.e[6];
            },
            else => unreachable,
        }
    }
};

/// 1722 (kits 580 to 583): the group loop, a run of words, as 1719.  From 00000017 a600c1e0 .. on the generic
/// does not run.
pub const words1722 = [_][]const u32{
    &.{ 0x00000002, 0x00000310, 0x00040000, 0x10080000, 0x00000808, 0xC1040800 }, // 1
    &.{ 0x00000017, 0x760001A0, 0x400686AB }, // 2
    &.{ 0x00000017, 0x760701A0, 0x41FE2C1D }, // 3
    &.{ 0x00000019, 0x08000A40, 0x80002000, 0x21E48007 }, // 4
    &.{ 0x000001C2, 0x00000100, 0x00008000, 0x06900000, 0x00001018, 0xE0000024 }, // 5
    &.{ 0x000001D6, 0x90904000, 0x6000211E }, // 6
    &.{ 0x00001017, 0xB10FB016, 0x4005061A }, // 7
    &.{ 0x00041990, 0x40172000 }, // 8
    &.{ 0x02448CD4, 0xC2028000 }, // 9
    &.{ 0x0E000010, 0xA0F74542 }, // 10
    &.{ 0x1202E20F, 0xA00E0050 }, // 11
    &.{ 0x14429ED3, 0x2000EE07 }, // 12
    &.{ 0x1C000017, 0x00000940, 0xA0000040 }, // 13
    &.{ 0x1C629614, 0x42000997 }, // 14
    &.{ 0x2461C014, 0xC2000118 }, // 15
    &.{ 0x389E7019, 0x00004506, 0x2240220A, 0x80000000 }, // 16
    &.{ 0x60400050, 0xAA060001 }, // 17
    &.{ 0x00000017, 0xA600C1E0, 0x4003860A }, // 18
    &.{ 0x04D48017, 0x120B00C0, 0x400001B4 }, // 19
    &.{ 0x3091D817, 0x000001E0, 0x400001EA }, // 20
    &.{ 0xC8000016, 0x00000397, 0x61FB2003 }, // 21
    &.{ 0x80000017, 0xE002810A, 0x60003800 }, // 22
    &.{ 0x00000017, 0x8003012B, 0x60003800 }, // 23
    &.{ 0x00000017, 0x360000E0, 0x41F50622 }, // 24
    &.{ 0x00000017, 0x36040080, 0x41F18623 }, // 25
    &.{ 0x00000017, 0x520B0160, 0x41FF6C00 }, // 26
    &.{ 0x00000017, 0x56000180, 0x400598EA }, // 27
    &.{ 0x00000017, 0x76000120, 0x40018467 }, // 28
    &.{ 0x19538016, 0x0000050B, 0x6001A000 }, // 29
    &.{ 0xC0A7A016, 0x00000513, 0x6002A000 }, // 30
};

pub const Pre1722 = struct {
    k: usize,
    to: ?i32,
    s: [16]u32,
    e: [16]u32,
    r: [16]u32,
    a: [10]u32,

    pub fn read(state: *const State, bundle: []const u32) ?Pre1722 {
        const k = inline for (words1722, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        var a: [10]u32 = undefined;
        for (&a, 0..) |*v, i| v.* = state.readA(@as(u32, @intCast(i))) & 0xFFFF;
        return .{ .k = k, .to = jump(k, &state.p), .s = state.s, .e = state.e, .r = state.r, .a = a };
    }

    /// Where the word jumps, from the p before it.
    fn jump(k: usize, p: *const [16]u8) ?i32 {
        return switch (k) {
            4 => if (p[2] != 0) 8 else null,
            7 => if (p[5] != 0) 0x14 else null,
            3 => if (p[11] != 0) -8 else null,
            2 => if (p[11] != 0) 0x1A else null,
            18 => if (p[5] != 0) 0x0E else null,
            21 => if (p[2] != 0) -0x14 else null,
            22, 23 => if (p[1 + 4 * (k - 22)] != 0) 0 else null,
            30 => if (p[2] != 0) 0x0A else null,
            // 1735: the p is {w2[0], w1[31:29]}, the offset w2[24:14], as in 14 to 18 above.
            28 => if (p[11] == 0) 6 else null,
            26 => if (p[2] != 0) -3 else null,
            24 => if (p[1] != 0) -0x2C else null,
            25 => if (p[9] != 0) -0x3A else null, // kit 596
            29 => if (p[1] != 0) 6 else null, // past the quads' count (ck147: e15 is 1 for pairs)
            else => null,
        };
    }

    pub fn alone(pre: Pre1722) bool {
        return pre.k >= 18 and pre.k <= 22;
    }

    fn above(v: u32) u8 {
        return @intFromBool(sx16(v & 0xFFFF) > 0);
    }

    pub fn apply(pre: Pre1722, state: *State) void {
        if (pre.to) |q| state.pending_jmp_offset = q;
        switch (pre.k) {
            1 => state.e[2] = (pre.e[2] +% pre.r[4]) & 0xFFFF,
            17 => state.e[11] = pre.e[5],
            12 => state.setA(14, (pre.r[7] +% pre.a[5]) & 0xFFFF),
            9 => {
                state.e[6] = (pre.e[6] +% 1) & 0xFFFF;
                state.r[4] = (pre.r[4] +% 1) & 0xFFFF;
            },
            14 => state.setA(14, 0x14B0),
            5, 13 => state.p[4] = 0,
            4 => state.p[5] = 1,
            6 => state.p[2] = 0,
            11 => state.e[10] = pre.e[12],
            16 => state.e[12] = (pre.r[7] +% 0x13CE) & 0xFFFF,
            10 => {
                state.e[10] = (pre.e[10] -% 1) & 0xFFFF;
                state.p[2] = above(state.e[10]);
            },
            8 => state.e[12] = (pre.e[12] +% 1) & 0xFFFF,
            7 => {
                state.e[11] = (pre.e[11] -% 1) & 0xFFFF;
                state.e[15] = pre.r[13] & 0xFFFF;
                state.p[2] = above(state.e[11]);
            },
            15 => state.setA(3, (pre.a[1] +% pre.a[9] -% pre.r[14]) & 0xFFFF),
            3 => state.e[7] = (pre.e[13] +% pre.r[14]) & 0xFFFF,
            18 => state.e[12] = (pre.e[15] +% pre.r[5]) & 0xFFFF,
            19 => {
                state.e[11] = (pre.e[6] +% 1) & 0xFFFF;
                state.r[13] = (pre.r[10] -% 1) & 0xFFFF;
                state.setA(9, (pre.r[10] -% 1) & 0xFFFF);
            },
            20 => {
                const v = (pre.r[5] +% pre.a[3]) & 0xFFFF;
                state.r[15] = v;
                state.setA(3, v);
                state.p[11] = above(pre.e[15]);
            },
            21 => state.e[15] = (pre.e[6] -% pre.r[9]) & 0xFFFF,
            22 => { // repeats, its two slots with it, while p1 is set
                state.e[5] = (pre.e[5] +% 1) & 0xFFFF;
            },
            // Kits 580, 583, 584: with p2 clear nothing after 00000017 56000180 .. runs, a sled past it included.
            27 => if (state.p[2] == 0) {
                state.stop_now = true;
            },
            else => {},
        }
    }
};

/// 1589's words: 1 = 00000003 00000080 .., 2 = 00000003 00000100 .., 3 = 017469c0 00000008 .., 4 = 017519c0
/// 00000088 ..; 1590's: 5 = 9c600018 00001007 .., 6 = 50144830 4416022c, 7 = 50344890 4016022c; 0 = none.
pub fn routine444(bundle: []const u32) u8 {
    inline for (routine444_words, 1..) |w, i| if (wordsEq(bundle, w)) return @intCast(i);
    return 0;
}

pub const routine444_words = [_][]const u32{
    // 1590 (kits 444, 445): 1589's words and its own, each whole.
    &.{ 0x00000003, 0x00000080, 0x07806000, 0x00000001, 0x0008D078, 0x20D00100 },
    &.{ 0x00000003, 0x00000100, 0x07804000, 0x02800001, 0x000AD078, 0x20000100 },
    &.{ 0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004 },
    &.{ 0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004 },
    &.{ 0x9C600018, 0x00001007, 0x40004000, 0xC6008001 },
    &.{ 0x50144830, 0x4416022C },
    &.{ 0x50344890, 0x4016022C },
};

test "80000018 a1040001 .., 14000017 01842205 .. and a0000004 00000582 .. set a scaled pass up (facts 1802, 1803)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.r[1] = 0x200;
    state.r[4] = 2;
    state.setA(2, 2);
    state.setA(5, 0x880);
    try executeBundle(gpa, &state, &.{ 0x80000018, 0xA1040001, 0x00000165, 0x40512280 });
    try testing.expectEqual(@as(u32, 2), state.r[5]);
    try testing.expectEqual(@as(u32, 0x882), state.readA(11));
    try executeBundle(gpa, &state, &.{ 0x14000017, 0x01842205, 0xC0200000 });
    try testing.expectEqual(@as(u32, 0xA82), state.readA(6));
    try testing.expectEqual(@as(u32, 0xA80), state.readA(10));
    state.setA(8, 0x1504);
    try state.putX(gpa, 0x1504, 0x1234);
    try executeBundle(gpa, &state, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00180003, 0x00102820, 0x09404000 });
    try testing.expectEqual(@as(u32, 0x1234), state.s[4]);
    try testing.expectEqual(@as(u32, 2), state.e[5]);
    try testing.expectEqual(state.readA(3), state.r[3]);
}

test "017469c0 00000008 .. clears p5 unless p1 is set (fact 1797, kit 612)" {
    const gpa = testing.allocator;
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[1] = c[0];
        state.p[5] = c[1];
        try executeBundle(gpa, &state, &.{ 0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004 });
        try testing.expectEqual(c[2], state.p[5]);
    }
}

test "017519c0 00000088 .. keeps p3 only while p5 is set (facts 1592, 1797, kit 612)" {
    const gpa = testing.allocator;
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[3] = c[0];
        state.p[5] = c[1];
        try executeBundle(gpa, &state, &.{ 0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004 });
        try testing.expectEqual(c[2], state.p[3]);
    }
}

test "9c600018 00001007 .. keeps p2 only while p4 is set (facts 1593, 1797, kit 612)" {
    const gpa = testing.allocator;
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[2] = c[0];
        state.p[4] = c[1];
        try executeBundle(gpa, &state, &.{ 0x9C600018, 0x00001007, 0x40004000, 0xC6008001 });
        try testing.expectEqual(c[2], state.p[2]);
    }
}
