//! The one-bit results of an ALU word: ptst's relation and plog's function.

const std = @import("std");
const testing = std.testing;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

const aluWord = @import("alu.zig").aluWord;

const state_zig = @import("state.zig");
const State = state_zig.State;

/// The value ptst tests (1939): the ALU code under m, here with no shift count.  0x0B and 0x0C (380) are the 0x05 ALU's add, not
/// wrapped; 0x0D the same on unsigned operands (m 1 and 2 measured, the others INFERRED); 0x1D and 0x1E are the and at
/// m 3 (0x1D INFERRED from two words that it fits).  null for the codes that compare nothing.
pub fn ptstValue(code: u32, m: u32, a: i32, b: i32) ?i32 {
    return switch (code) {
        0x0B, 0x0C => adds(m, a, b),
        0x0D => adds(m, @bitCast(@as(u32, @bitCast(a)) & M24), @bitCast(@as(u32, @bitCast(b)) & M24)),
        0x1D, 0x1E => if (m == 3) a & b else null,
        else => null,
    };
}

fn adds(m: u32, a: i32, b: i32) i32 {
    return switch (m) {
        0 => a + b,
        1 => b - a,
        2 => b,
        3 => b + 1,
        4 => b - 1,
        5 => a - b,
        6 => -b,
        else => @intCast(@abs(b)),
    };
}

/// v against 0: 0 to 11 cycle <=, >=, <, >, !=, == (823); 12 is even (824); 13 and 14 are >= and 15 is always (823).
pub fn ptstRel(rel: u32, v: i32) bool {
    if (rel == 15) return true;
    if (rel == 13 or rel == 14) return v >= 0;
    if (rel == 12) return v & 1 == 0;
    return switch (rel % 6) {
        0 => v <= 0,
        1 => v >= 0,
        2 => v < 0,
        3 => v > 0,
        4 => v != 0,
        else => v == 0,
    };
}

/// plog's sixteen functions (220), which every unit's code 0x0E shares (1953; 1899, 1915, 1923).
pub fn plog(n: u32, a: bool, b: bool) bool {
    return switch (n & 0xF) {
        0 => b,
        1 => a == b,
        2 => a != b,
        3 => a and b,
        4 => a or b,
        5 => !(a and b),
        6 => !(a or b),
        7 => !b,
        8 => a,
        9 => false,
        else => true,
    };
}

/// p<k> as an operand: p0 reads as set.
pub fn pReads(state: *const State, k: u32) bool {
    return k & 0xF == 0 or state.p[k & 0xF] != 0;
}

/// An ALU slot's flag (1953): code 0x0E is plog, a comparing code ptst, both picked by the slot's #.  null for the other
/// codes.
pub fn aluFlag(code: u32, m: u32, n: u32, s: [2]u32, p: [2]bool) ?bool {
    // 2056 (kit 696): 0x0F's is plog too.
    if (code == 0x0E or code == 0x0F) return plog(n, p[0], p[1]);
    // 2031 (kit 696, five words): 7, the rounded shift, is its result being 0.
    if (code == 0x07) return (aluWord(code << 5 | m << 23 | n << 19, sx24(s[0]), sx24(s[1])) catch return null orelse return null) == 0;
    return compare(code, n, ptstValue(code, m, sx24(s[0]), sx24(s[1])) orelse return null);
}

/// A comparing code's flag (2044, kits 687 and 696): # 0 to 5 take v whole, 6 to 11 wrapped to 24 bits, so a difference past
/// 2^23 changes its sign.  0x0D's value is unsigned, and is not wrapped (743).
pub fn compare(code: u32, n: u32, v: i32) bool {
    const wraps = n >= 6 and code != 0x0D;
    return ptstRel(n, if (wraps) sx24(@as(u32, @bitCast(v)) & M24) else v);
}

test "an ALU slot's flag is plog's on code 0x0E, ptst's on 0x0B and 0x0D" {
    try testing.expectEqual(@as(?bool, false), aluFlag(0x0E, 0, 7, .{ 0, 0 }, .{ true, true }));
    try testing.expectEqual(@as(?bool, true), aluFlag(0x0E, 0, 8, .{ 0, 0 }, .{ true, false }));
    try testing.expectEqual(@as(?bool, false), aluFlag(0x0B, 2, 11, .{ 0, 0x423 }, .{ true, true }));
    try testing.expectEqual(@as(?bool, true), aluFlag(0x0D, 1, 3, .{ 1, 0x800000 }, .{ true, true }));
    try testing.expectEqual(@as(?bool, null), aluFlag(0x03, 0, 0, .{ 0, 0 }, .{ true, true }));
}
