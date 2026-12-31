//! The one-bit results of an ALU word: ptst's relation and plog's function.

const std = @import("std");
const testing = std.testing;

const aluFlag = @import("alu_flag.zig").aluFlag;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const State = state_zig.State;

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

test "an ALU slot's flag is plog's on code 0x0E, ptst's on 0x0B and 0x0D" {
    try testing.expectEqual(@as(?bool, false), aluFlag(0x0E, 0, 7, .{ 0, 0 }, .{ true, true }));
    try testing.expectEqual(@as(?bool, true), aluFlag(0x0E, 0, 8, .{ 0, 0 }, .{ true, false }));
    try testing.expectEqual(@as(?bool, false), aluFlag(0x0B, 2, 11, .{ 0, 0x423 }, .{ true, true }));
    try testing.expectEqual(@as(?bool, true), aluFlag(0x0D, 1, 3, .{ 1, 0x800000 }, .{ true, true }));
    try testing.expectEqual(@as(?bool, null), aluFlag(0x21, 0, 0, .{ 0, 0 }, .{ true, true }));
}

test "an ALU slot's flag tells whether the result fits 24 bits signed (2096, kit 727)" {
    const big = [2]u32{ 0x5A3C71, 0xC1E54B }; // the sum is 0x1C21BC, or 0x11C21BC unsigned
    const none = [2]bool{ true, true };
    for ([_]struct { code: u32, m: u32 = 0, first: u32, count: u32, before: bool }{
        .{ .code = 0x00, .first = 3, .count = 12, .before = true },
        .{ .code = 0x01, .m = 2, .first = 2, .count = 13, .before = true },
        .{ .code = 0x05, .first = 2, .count = 13, .before = false },
        .{ .code = 0x05, .m = 2, .first = 1, .count = 14, .before = false },
        .{ .code = 0x07, .first = 8, .count = 7, .before = true },
        .{ .code = 0x16, .first = 1, .count = 14, .before = true },
        .{ .code = 0x19, .first = 1, .count = 14, .before = false },
    }) |c| for (0..c.first + c.count) |n| {
        const want = if (n < c.first) c.before else !c.before;
        try testing.expectEqual(@as(?bool, want), aluFlag(c.code, c.m, @intCast(n), big, none));
    };
    try testing.expectEqual(@as(?bool, false), aluFlag(0x02, 0, 0, big, none));
    // The steered codes add where their condition is 0, and that sum fits (2101, kit 729).
    for (0..16) |n| try testing.expectEqual(@as(?bool, !plog(@intCast(n), true, true)), aluFlag(0x10, 0, @intCast(n), big, none));
    for ([_]struct { code: u32, a: u32, b: u32, n: u32, want: bool }{
        .{ .code = 0x2E, .a = 0x1234, .b = 0x223, .n = 8, .want = true },
        .{ .code = 0x2E, .a = 0x1234, .b = 0x223, .n = 9, .want = false },
        .{ .code = 0x2E, .a = 0x700000, .b = 0x900000, .n = 8, .want = false },
        .{ .code = 0x2E, .a = 0x923456, .b = 0xA00001, .n = 1, .want = false },
        .{ .code = 0x2F, .a = 0x700000, .b = 0x900000, .n = 8, .want = true },
        .{ .code = 0x2F, .a = 0xFFEDCC, .b = 0x223, .n = 1, .want = false },
        .{ .code = 0x38, .a = 0x1234, .b = 0x900000, .n = 3, .want = false },
    }) |c| try testing.expectEqual(@as(?bool, c.want), aluFlag(c.code, 0, c.n, .{ c.a, c.b }, none));
}

test "relation 13 is b's sign, and 0x1E compares the logic of 0x1D as unsigned (2097, 2099, kit 727)" {
    const s = [2]u32{ 0x5A3C71, 0xC1E54B };
    const none = [2]bool{ true, true };
    for ([_]struct { code: u32, n: u32, want: bool }{
        .{ .code = 0x0B, .n = 13, .want = false },
        .{ .code = 0x0B, .n = 14, .want = true },
        .{ .code = 0x0D, .n = 0, .want = true },
        .{ .code = 0x0D, .n = 7, .want = true },
        .{ .code = 0x1D, .n = 1, .want = false },
        .{ .code = 0x1E, .n = 1, .want = true },
        .{ .code = 0x1E, .n = 8, .want = false },
    }) |c| try testing.expectEqual(@as(?bool, c.want), aluFlag(c.code, 0, c.n, s, none));
    try testing.expectEqual(@as(?bool, true), aluFlag(0x0B, 0, 13, .{ 0x800000, 0 }, none));
}
