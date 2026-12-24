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

/// 1710's words: the s register that takes the next s4 stream bits.
pub fn sectionRead(bundle: []const u32) ?usize {
    // 1710 (kit 572): the section data's reads.
    if (wordsEq(bundle, &.{ 0x000A2451, 0x34C41B00 })) return 4;
    if (wordsEq(bundle, &.{ 0xC4000018, 0x00000242, 0x20000010, 0xA022AB80 })) return 2;
    return null;
}

/// 1708's words.
pub const words1708 = [_][]const u32{
    // 1708 (kits 568, 570): each word whole.
    &.{ 0x00041770, 0x40172000 }, // 1
    &.{ 0x00200214, 0xB3600D00 }, // 2
    &.{ 0x1C000016, 0x00F50000, 0xE9750002 }, // 3
    &.{ 0x2200000E, 0x42750400 }, // 4
    &.{ 0x00600036, 0xC1046000, 0x4000E580 }, // 5
    &.{ 0xC0000001, 0x00000587, 0x28000000, 0x00050140, 0x2E080000, 0x00000900, 0x00000000 }, // 6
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
        return pre.k == 4 or pre.k == 5;
    }

    /// A countdown: e<i> - 1, p<j> <- new e > 0, signed 16.
    fn count(pre: Pre1708, state: *State, i: usize, j: usize) void {
        const v = (pre.e[i] -% 1) & 0xFFFF;
        state.e[i] = v;
        state.p[j] = @intFromBool(v != 0 and v < 0x8000);
    }

    pub fn apply(pre: Pre1708, state: *State) void {
        switch (pre.k) {
            6 => {
                state.e[15] = pre.r8;
                state.setA(10, (pre.a10 +% 0x1704) & 0xFFFF);
            },
            1 => state.e[11] = (pre.e[11] +% 1) & 0xFFFF,
            2 => state.e[6] = pre.e[11],
            3 => state.e[15] = pre.s[4] & 0xFFFF,
            5 => {
                state.s[3] = 1;
                state.r[7] = pre.r3;
            },
            4 => if (!pre.p2) {
                state.s[4] = (0 -% pre.s[4]) & M24;
            },
            else => unreachable,
        }
    }
};

/// 1715 (kits 575, 577): the Huffman handlers, 1c000016 00d50005 .. to 20003804 00000500 ..: what they write
/// beside the generic.
pub const words1715 = [_][]const u32{
    &.{ 0x00000018, 0x49400050, 0x800380E6, 0x0A000001 }, // 1
    &.{ 0x00040CD0, 0x40172000 }, // 2
    &.{ 0x09390235, 0xA40EE810 }, // 3
    &.{ 0x20003804, 0x00000500, 0, 0x40200000, 0x00000818, 0x27002600 }, // 4
    &.{ 0x3C0F8123, 0, 0x01000000, 0x6800280A, 0x25880850, 0x20100100 }, // 5
    &.{ 0x3C0F8123, 0, 0x01000000, 0x7800280A, 0x25880840, 0x20100100 }, // 6
    &.{ 0x2200000E, 0x22750200 }, // 7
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

    /// 20003804 00000500 ..: Y:[e8] <- s3.
    pub fn stores(pre: Pre1715) bool {
        return pre.k == 4;
    }

    pub fn alone(pre: Pre1715) bool {
        return pre.k == 7;
    }

    /// A countdown: e<i> - 1, p<j> <- new e > 0, signed 16.
    fn count(pre: Pre1715, state: *State, i: usize, j: usize) void {
        const v = (pre.e[i] -% 1) & 0xFFFF;
        state.e[i] = v;
        state.p[j] = @intFromBool(v != 0 and v < 0x8000);
    }

    pub fn apply(pre: Pre1715, state: *State) void {
        switch (pre.k) {
            5, 6 => { // 0x12C4 - A10: what it counts is OPEN
                state.s[15] = (pre.s[15] +% 1) & M24;
                state.setA(10, (0x12C4 -% pre.a10) & 0xFFFF);
            },
            2 => state.e[6] = (pre.e[6] +% 1) & 0xFFFF,
            3 => {
                state.s[2] = if (pre.p2) pre.s[2] else (0 -% pre.s[2]) & M24;
                pre.count(state, 13, 2);
            },
            1 => pre.count(state, 9, 5),
            4 => {
                state.s[3] = (pre.r[4] +% 7) & 0xFFFF;
                state.r[4] = (pre.r[4] +% 7) & 0xFFFF;
                state.e[7] = pre.e[7];
            },
            7 => if (!pre.p2) {
                state.s[2] = (0 -% pre.s[2]) & M24;
            },
            else => unreachable,
        }
    }
};

/// 1719 (kits 578, 581): a run of words: what they write beside, or in place of, the generic.
pub const words1719 = [_][]const u32{
    &.{ 0x00000019, 0x0002A3B8, 0x330000E2, 0xC4002200 }, // 1
    &.{ 0x00040EF0, 0x40174000 }, // 2
    &.{ 0x005001D9, 0x0002A048, 0x3300A0EA, 0xD0000180 }, // 3
    &.{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004 }, // 4
    &.{ 0x18001804, 0x01B00528, 0x18000000, 0x00180000, 0x00000810, 0x25000000 }, // 5
    &.{ 0x189CD401, 0x00000501, 0xE8014000, 0x60000100, 0, 0xC4000900, 0 }, // 6
    &.{ 0xA3EE60B2, 0x36780000 }, // 7
    &.{ 0xA8008001, 0x00000583, 0xF802C000, 0x000000E0, 0x000040E0, 0xC0003900, 0 }, // 8
    &.{ 0x000001C2, 0x00000068, 0x00C00000, 0x00280008, 0x10000810, 0x99420080 }, // 9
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
        return pre.k == 9;
    }

    fn signed(v: u32) u32 {
        return @as(u32, @bitCast(@as(i32, @intCast(sx16(v & 0xFFFF))))) & M24;
    }

    pub fn apply(pre: Pre1719, state: *State) void {
        switch (pre.k) {
            3 => state.p[5] = 1,
            7 => {
                state.s[1] = signed(state.s[1]);
                state.p[11] = @intFromBool(pre.a8 == 0);
            },
            6 => {
                state.e[2] = (pre.r[3] +% 0x139A) & 0xFFFF;
                state.p[5] = @intFromBool(pre.a8 == 0);
            },
            5 => {
                state.s[2] = (pre.r[3] +% 3) & 0xFFFF;
                state.e[5] = pre.e[5];
                if (state.p[5] != 0) state.pending_jmp_offset = 0x6C;
            },
            1 => state.r[4] = (pre.e[2] -% pre.r[4]) & 0xFFFF,
            8 => {
                state.e[7] = (pre.r[5] -% 0x10) & 0xFFFF;
                state.p[11] = @intFromBool(pre.a7 == 0);
            },
            2 => state.e[7] = (pre.e[7] +% 1) & 0xFFFF,
            4 => {
                state.s[7] = pre.r[12] & 0xFFFF;
                state.setA(8, (pre.a10 << 1) & 0xFFFF);
            },
            9 => {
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
    &.{ 0x98A54E13, 0x23AC7B02 }, // 1
    &.{ 0x00000018, 0x21040000, 0x00000066, 0x4031AA80 }, // 2
    &.{ 0x00000162, 0x0000A0B8, 0x0002444C, 0x00000001, 0x04122808, 0x00404A9C }, // 3
    &.{ 0xFFFC01E0, 0x0000E837, 0x100C0418, 0x003000A0, 0x02126000, 0x16000002, 0x5203506A }, // 4
    &.{ 0x00041110, 0x40173000 }, // 5
    &.{ 0x040238AF, 0xA00C0048 }, // 6
    &.{ 0xCC82A9D5, 0xA1600180 }, // 7
    &.{ 0x05380179, 0x00000180, 0x30124000, 0xCE239100 }, // 8
    &.{ 0xD80319D9, 0xBEE00380, 0x12C00000, 0xCC000882 }, // 9
    &.{ 0x0C000019, 0x082C0030, 0x00000200, 0x6B600000 }, // 10
    &.{ 0x0C02FB4F, 0xA00C0210 }, // 11
    &.{ 0x9C00100E, 0x30060301 }, // 12
    &.{ 0x80000018, 0xA1040001, 0x00000165, 0x40512280 }, // 13
    &.{ 0x14A29412, 0xA5906001 }, // 14
    &.{ 0x30000016, 0x80002003, 0x8A000036 }, // 15
    &.{ 0x409DD001, 0x0002A502, 0xE8008000, 0x00000100, 0x00000001, 0xC2000900, 0x17000000 }, // 16
    &.{ 0x4C0A8135, 0xA1600301 }, // 17
    &.{ 0x4F0281D5, 0xA1600301 }, // 18
    &.{ 0x98421813, 0x2BE0AF02 }, // 19
    &.{ 0x84200019, 0x08028838, 0x00001600, 0x6E028000 }, // 20
    &.{ 0x80000018, 0xA1040001, 0x000000E5, 0x40512180 }, // 21
};

pub const Pre1730 = struct {
    k: usize,
    s1: u32,
    s3: u32,
    s5: u32,
    e: [16]u32,
    r: [16]u32,
    a: [10]u32,
    y7: u32,
    x: [4]u32,
    x5: u32,
    y5: u32,

    pub fn read(state: *const State, bundle: []const u32) ?Pre1730 {
        const k = inline for (words1730, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        var a: [10]u32 = undefined;
        for (&a, 0..) |*v, i| v.* = state.readA(@as(u32, @intCast(i))) & 0xFFFF;
        var x: [4]u32 = undefined;
        for (&x, a[0..4]) |*v, at| v.* = (state.getX(at) orelse 0) & M24;
        return .{ .k = k, .s1 = state.s[1], .s3 = state.s[3], .s5 = state.s[5], .e = state.e, .r = state.r, .a = a, .x = x, .x5 = (state.getX(a[5]) orelse 0) & M24, .y5 = (state.getY(state.e[5]) orelse 0) & 0xFFFF, .y7 = (state.getY(state.e[7]) orelse 0) & 0xFFFF };
    }

    pub fn alone(pre: Pre1730) bool {
        return pre.k == 12 or pre.k == 15;
    }

    pub fn apply(pre: Pre1730, state: *State) void {
        switch (pre.k) {
            16 => {
                state.e[4] = (pre.r[8] +% 0x13BA) & 0xFFFF;
                state.p[2] = 0;
            },
            5 => state.e[8] = (pre.e[8] +% 1) & 0xFFFF,
            1 => state.setA(5, pre.a[6]),
            20 => {
                state.s[1] = pre.x[2];
                state.e[7] = pre.y7;
                state.r[1] = (pre.a[5] +% 1) & 0xFFFF;
            },
            8 => {
                state.r[2] = (0 -% pre.e[7]) & 0xFFFF;
                // 1742: the sign 09390231 21ad7520 gives the product, here and in 00000162 0000a0b8 .. (kit
                // 597: 0 counts as positive).
                state.p[2] = @intFromBool(sx24(pre.s1) >= 0);
            },
            3 => {
                state.e[7] = pre.r[1] & 0xFFFF;
                state.p[2] = @intFromBool(sx24(pre.s1) >= 0);
            },
            // Kit 587.  The table at X:0x1725 is indexed by A5.
            18 => {
                state.s[5] = (0 -% pre.s3) & M24;
                state.s[6] = pre.x5;
            },
            // Kit 588.
            21 => {
                state.r[3] = pre.r[4];
                state.setA(7, (pre.a[5] +% pre.a[2]) & 0xFFFF);
            },
            // 1803: the scaled pass's 21 and 22, by the fields that name A7, A4 and A11 there (w2[9:5];
            // w1[25:22]; w1's 5 with h[31]).  INFERRED.
            13 => {
                state.r[5] = pre.r[4];
                state.setA(11, (pre.a[5] +% pre.a[2]) & 0xFFFF);
            },
            // Kit 593: the dequantiser and what leads to it.
            6 => state.e[9] = pre.e[8],
            11 => state.e[2] = (pre.e[8] -% 1) & 0xFFFF,
            2 => {
                state.r[5] = pre.r[5];
                state.setA(3, (pre.a[3] -% pre.r[5] +% pre.a[6]) & 0xFFFF);
            },
            4 => state.s[5] = pre.x[3],
            7 => {
                state.s[3] = pre.x[3];
                state.s[5] = (pre.s3 -% pre.s5) & M24;
            },
            // Kit 593: 0xA88 and 0xA8F also move A3 to R1 + two A registers, not told apart yet.
            12 => {
                state.s[3] = (pre.s3 -% 1) & M24;
                state.setA(3, 0x80);
            },
            9 => {
                state.r[1] = (pre.e[6] -% pre.r[1]) & 0xFFFF;
                if (state.p[4] != 0) state.pending_jmp_offset = -0x48; // kit 596
            },
            // Kit 593: as 0d118063 00000000 .. and 4f0281d5 a1600301, with 00827937 40060000 .. and s3 + 1.
            17 => {
                state.s[5] = (pre.s3 +% 1) & M24;
                state.s[6] = pre.x5;
            },
            10 => state.e[6] = pre.y5,
            // Kit 593.
            19 => state.setA(5, (pre.r[5] +% pre.a[6]) & 0xFFFF),
            // Kit 593.  p5 is the stepped count > 0 (its rows with every e 0, 1 and 2).
            14 => {
                state.setA(2, pre.a[5]);
                state.e[12] = (pre.e[12] -% 1) & 0xFFFF;
                state.p[2] = @intFromBool(sx16(state.e[12]) > 0);
            },
            // Kits 588, 593, 594.  a1538019 37c4050d .. jumps on p1, past the ladder: refused.
            // Kits 593, 595.
            // 1743 (kits 593 .. 596), 1866: s1 was s3 & s5 in both frames, so they did not tell the two apart.  INFERRED:
            // the masked value, as |q|^(4/3) needs it.
            15 => {
                state.e[6] = ((pre.s3 & pre.s5) >> 4) & 0xFFFF;
                state.r[4] = state.e[6];
            },
            else => unreachable,
        }
    }
};

/// 1722 (kits 580 to 583): the group loop, a run of words, as 1719.
pub const words1722 = [_][]const u32{
    &.{ 0x00000019, 0x08000A40, 0x80002000, 0x21E48007 }, // 1
    &.{ 0x00041990, 0x40172000 }, // 2
    &.{ 0x1202E20F, 0xA00E0050 }, // 3
    &.{ 0x14429ED3, 0x2000EE07 }, // 4
    &.{ 0x1C629614, 0x42000997 }, // 5
    &.{ 0x389E7019, 0x00004506, 0x2240220A, 0x80000000 }, // 6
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

    /// Where the word jumps, from the p before it, past what its fields say (1873).
    fn jump(k: usize, p: *const [16]u8) ?i32 {
        return switch (k) {
            1 => if (p[2] != 0) 8 else null,
            else => null,
        };
    }

    fn above(v: u32) u8 {
        return @intFromBool(sx16(v & 0xFFFF) > 0);
    }

    pub fn apply(pre: Pre1722, state: *State) void {
        if (pre.to) |q| state.pending_jmp_offset = q;
        switch (pre.k) {
            4 => state.setA(14, (pre.r[7] +% pre.a[5]) & 0xFFFF),
            5 => state.setA(14, 0x14B0),
            3 => state.e[10] = pre.e[12],
            6 => state.e[12] = (pre.r[7] +% 0x13CE) & 0xFFFF,
            2 => state.e[12] = (pre.e[12] +% 1) & 0xFFFF,
            else => {},
        }
    }
};

/// 1589's words: 1 = 017469c0 00000008 .., 2 = 017519c0 00000088 ..; 1590's: 3 = 9c600018 00001007 ..; 0 =
/// none.
pub fn routine444(bundle: []const u32) u8 {
    inline for (routine444_words, 1..) |w, i| if (wordsEq(bundle, w)) return @intCast(i);
    return 0;
}

pub const routine444_words = [_][]const u32{
    // 1590 (kits 444, 445): 1589's words and its own, each whole.
    &.{ 0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004 },
    &.{ 0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004 },
    &.{ 0x9C600018, 0x00001007, 0x40004000, 0xC6008001 },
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
