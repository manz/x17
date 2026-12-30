//! The one-bit results of an ALU word: ptst's relation and plog's function.

const std = @import("std");
const testing = std.testing;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

const alu_zig = @import("alu.zig");
const xorM = alu_zig.xorM;

const state_zig = @import("state.zig");
const State = state_zig.State;

/// The value ptst tests (1939): the ALU code under m, here with no shift count.  0x0B and 0x0C (380) are the 0x05 ALU's add, not
/// wrapped; 0x0D the same on unsigned operands (m 1 and 2 measured, the others INFERRED).  null for the codes that compare nothing.
pub fn ptstValue(code: u32, m: u32, a: i32, b: i32) ?i32 {
    return switch (code) {
        0x0B, 0x0C => adds(m, a, b),
        0x0D => adds(m, @intCast(u24Of(a)), @intCast(u24Of(b))),
        // 2099 (kit 727): fact 502's logic, signed for 0x1D and unsigned for 0x1E.
        0x1D => sx24(xorM(@intCast(m), u24Of(a), u24Of(b)) orelse return null),
        0x1E => @intCast(xorM(@intCast(m), u24Of(a), u24Of(b)) orelse return null),
        else => null,
    };
}

fn u24Of(v: i32) u32 {
    return @as(u32, @bitCast(v)) & M24;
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

/// An ALU slot's flag (1953): code 0x0E is plog, a comparing code ptst, both picked by the slot's #, and the others tell
/// whether their result fits.  null where none of these is known.
pub fn aluFlag(code: u32, m: u32, n: u32, s: [2]u32, p: [2]bool) ?bool {
    // 2056, 2099 (kits 696, 727): 0x0F's and 0x1F's are plog too.
    if (code == 0x0E or code == 0x0F or code == 0x1F) return plog(n, p[0], p[1]);
    const v = ptstValue(code, m, sx24(s[0]), sx24(s[1])) orelse return fits(code, m, n, s, p);
    // 2097 (kits 726, 727): relation 13 is the second operand's sign.
    if (n == 13) return sx24(s[1]) >= 0;
    return compare(code, n, v);
}

/// 2096 (kit 727, every # under m 0 and 2): 1 where the result, before it is cut to 24 bits, lies in the signed 24-bit
/// range.  Codes 0x02, 0x05, 0x08, 0x17, 0x19 and 0x1B work on unsigned operands.
fn fits(code: u32, m: u32, n: u32, s: [2]u32, p: [2]bool) ?bool {
    const a = s[0] & M24;
    const b = s[1] & M24;
    return switch (code) {
        0x00, 0x01 => inRange(shiftBy(adds(m, sx24(a), sx24(b)), n)),
        0x02 => inRange(shiftBy(adds(m, @intCast(a), @intCast(b)), n)),
        0x05 => inRange(shiftBy(adds(m, @intCast(a), @intCast(b)), -@as(i32, @intCast(n)))),
        0x06, 0x07 => inRange(shiftBy(adds(m, @intCast(n & 7), sx24(b)), amount(n, a))),
        0x08 => inRange(shiftBy(adds(m, @intCast(n & 7), @intCast(b)), amount(n, a))),
        // 2101 (kit 729): steered (1966), so the sum's where the condition is 0.
        0x10...0x13 => inRange(adds(if (m == 0 and plog(n, p[0], p[1])) 5 else m, sx24(a), sx24(b))),
        0x16 => inRange(shiftBy(sx24(xorM(@intCast(m), a, b) orelse return null), n)),
        0x17 => inRange(shiftBy(xorM(@intCast(m), a, b) orelse return null, n)),
        0x19 => inRange(shiftBy(xorM(@intCast(m), a, b) orelse return null, -@as(i32, @intCast(n)))),
        0x1A => inRange(shiftBy(sx24(xorM(@intCast(m), b, n & 7) orelse return null), amount(n, a))),
        0x1B => inRange(shiftBy(xorM(@intCast(m), b, n & 7) orelse return null, amount(n, a))),
        // 2101: # and b's sign, or # alone, shifted by a.  0x38's is b >= 0 at m 0.
        0x2E => inRange(shiftBy(@as(i64, sx24(b) >> 31) ^ (n & 7), amount(n, a))),
        0x2F => inRange(shiftBy(n & 7, amount(n, a))),
        0x38 => if (m == 0) sx24(b) >= 0 else if (m == 2) true else null,
        0x03, 0x04, 0x09, 0x0A, 0x14, 0x15, 0x18, 0x1C, 0x23, 0x28, 0x29, 0x39...0x3C => true,
        // 2152 (kit 746: one pair of operands, m 0 and 2, # 0, 5 and 12).
        0x24...0x27, 0x2A...0x2D, 0x33...0x37, 0x3D...0x3F => if (m & 5 == 0) true else null,
        0x30...0x32 => if (m & 5 == 0) false else null,
        else => null,
    };
}

/// The shift by a register: left with #[3], and the other way for a negative a.
fn amount(n: u32, a: u32) i32 {
    return if (n & 8 != 0) sx24(a) else -sx24(a);
}

fn shiftBy(v: i64, by: i64) i64 {
    return if (by >= 0) v << @intCast(@min(by, 32)) else v >> @intCast(@min(-by, 63));
}

fn inRange(v: i64) bool {
    return v >= -0x800000 and v <= 0x7FFFFF;
}

/// A comparing code's flag (2044, kits 687 and 696): # 0 to 5 take v whole, 6 to 11 wrapped to 24 bits, so a difference past
/// 2^23 changes its sign.  0x0D's operands are unsigned and its value is not wrapped (743); # 0 to 5 and 12 to 15 take its
/// bit 24 as the sign (2097).
pub fn compare(code: u32, n: u32, v: i32) bool {
    const wraps = n >= 6 and code != 0x0D and code != 0x1E;
    if (wraps) return ptstRel(n, sx24(@as(u32, @bitCast(v)) & M24));
    return ptstRel(n, if (code == 0x0D and (n < 6 or n > 11)) v << 7 >> 7 else v);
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
