//! 0x00's modes 3 to 7, and 0x01's under w1[17:16] = 01, as 48-bit sums (2154, 2156).
const std = @import("std");
const testing = std.testing;
const executeBundle = @import("bundle.zig").executeBundle;
const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;
const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// What a sum takes beside a, b or the product, at 48 bits: s<w2[13:10]>, or the last X word read, xd << 8 in both halves,
/// for field 0 and where w1 picks it (2151, 2154).  2156 (kit 748): h[10] of 0x00 makes that X 0.
pub fn addend(state: *const State, bundle: []const u32, named: bool) i64 {
    const k = (bundle[2] >> 10) & 0xF;
    if (named and k != 0) return @as(i64, sx24(state.s[k])) << 24;
    if (bundle[0] & 0x1F == 0 and (bundle[0] >> 10) & 1 == 1) return 0;
    const x = (state.xd << 8) & M24;
    return @as(i64, sx24(x)) << 24 | x;
}

pub fn cut24(v: i64) u32 {
    return @truncate(@as(u64, @bitCast(v)) & M24);
}

/// A sum's word, and whether it fits: what w6[0] writes to the p (2154).
pub const Sum = struct { word: u32, fits: bool };

/// 0x00's modes 3 to 7, and 0x01's 4 to 7 under w1[17:16] = 01, as one 48-bit sum (2154, 2156: kits 745, 747, 748).  X is s<w2[13:10]>
/// with w1[14], else the last X word read; P the product doubled.
///   w1[16] = 0: 3 |s|, 4 P, 5 P + X, 6 P - X, 7 X - P
///   w1[16] = 1: 3 {b, a} + X, 4 b + s, 5 b - s, 6 and 7 P + X; with w1[14] a is b's low half in 4 and 5 too
/// It is rounded with w1[15], cut without, and saturates at 24 bits.  Under w1[17:15] = 010, modes 4 and 5 wrap.
/// With w1[17] the product is not doubled and never rounded (2047).  null: another rule's.
pub fn sumOf(state: *const State, bundle: []const u32) RunError!?Sum {
    const w1 = bundle[1];
    const mode = (w1 >> 11) & 7;
    const by_b = (w1 >> 16) & 3 == 1;
    const x01 = bundle[0] & 0x1F == 1;
    if (mode < 3 or (x01 and (!by_b or mode == 3))) return null;
    const wide = (w1 >> 17) & 1 == 1;
    const named = (w1 >> 14) & 1 == 1;
    if (wide and !named and mode != 4) return RunError.UnknownForm;
    const a = sx24(state.s[(bundle[6] >> 24) & 0xF]);
    const b = sx24(state.s[(bundle[6] >> 28) & 0xF]);
    const product = @as(i64, a) * b * @as(i64, if (wide) 1 else 2);
    const x: i64 = if (named and (bundle[2] >> 10) & 0xF == 0) @as(i64, sx24(state.s[0])) << 24 else addend(state, bundle, named);
    const low: i64 = @as(u32, @bitCast(a)) & M24;
    const sum = if (by_b) switch (mode) {
        3 => (@as(i64, b) << 24 | low) + x,
        4, 5 => return bSum(state, bundle, @as(i64, b) << 24 | if (named) low else 0),
        else => product + x,
    } else switch (mode) {
        3 => try magnitude(state, bundle),
        4 => product,
        5 => product + x,
        6 => product - x,
        else => x - product,
    };
    return saturated(sum, !wide and (w1 >> 15) & 1 == 1);
}

/// Modes 4 and 5 under w1[17:16] = 01: b + s, b - s.
fn bSum(state: *const State, bundle: []const u32, b: i64) Sum {
    const w1 = bundle[1];
    const x = addend(state, bundle, true);
    const minus = (w1 >> 11) & 7 == 5;
    const sum = if (minus) b - x else b + x;
    if ((w1 >> 15) & 1 == 1) return saturated(sum, true);
    // Unsigned with w1[14]: a carry or a borrow clears the p.  Without it the p is b's sign, clear (12 values of b and s).
    const mask = (1 << 48) - 1;
    const ub = b & mask;
    const ux = x & mask;
    const no_carry = if (minus) ub >= ux else ub + ux <= mask;
    return .{ .word = cut24(sum >> 24), .fits = if ((w1 >> 14) & 1 == 1) no_carry else b >= 0 };
}

/// |s<w2[13:10]>|, its low half the MAC row's (755).
fn magnitude(state: *const State, bundle: []const u32) RunError!i64 {
    const w2 = bundle[2];
    const xl = (bundle[4] >> 13) & 0xF;
    const low: u32 = if (xl == 0) (state.xd << 8) & M24 else state.s[xl] & M24;
    const v = @as(i64, sx24(state.s[(w2 >> 10) & 0xF])) << 24 | low;
    return if (v < 0) -v else v;
}

pub fn saturated(sum: i64, rounds: bool) Sum {
    const v = (sum + if (rounds) @as(i64, 1 << 23) else 0) >> 24;
    const held = std.math.clamp(v, -0x800000, 0x7FFFFF);
    return .{ .word = cut24(held), .fits = held == v };
}

/// 2154 (kits 747, 748): with w6[0] the p tells whether the multiplier's result fits, whatever w5[31:30] but 01, which keeps
/// the count.
pub fn sumFits(state: *const State, bundle: []const u32) RunError!bool {
    if (try sumOf(state, bundle)) |v| return v.fits;
    if ((bundle[1] >> 11) & 7 == 0 or state.s[bundle[6] >> 28] == 0 or state.s[(bundle[6] >> 24) & 0xF] == 0) return true;
    return RunError.UnknownForm;
}

test "x00's modes 3 to 7 as 48-bit sums, saturated (2156, kit 748)" {
    const s5 = 0x73F2A5;
    const s8 = 0xF7812D;
    // w1[17:14], mode, X's s (5 or 8), a's (5 or 8); b is s5.
    const Case = struct { top: u32, mode: u32, x: u32, a: u32, want: u32, p: u1 };
    const cases = [_]Case{
        .{ .top = 0, .mode = 3, .x = 8, .a = 5, .want = 0x087ED2, .p = 1 },
        .{ .top = 2, .mode = 3, .x = 8, .a = 5, .want = 0x087ED3, .p = 1 },
        .{ .top = 0, .mode = 7, .x = 5, .a = 5, .want = 0x96FE33, .p = 1 },
        .{ .top = 1, .mode = 5, .x = 5, .a = 5, .want = 0x7FFFFF, .p = 0 },
        .{ .top = 1, .mode = 7, .x = 5, .a = 5, .want = 0x0AEAD8, .p = 1 },
        .{ .top = 4, .mode = 3, .x = 5, .a = 8, .want = 0x73F8A5, .p = 1 },
        .{ .top = 6, .mode = 3, .x = 5, .a = 8, .want = 0x73F8A6, .p = 1 },
        .{ .top = 4, .mode = 4, .x = 5, .a = 5, .want = 0xE7E54A, .p = 1 },
        .{ .top = 5, .mode = 4, .x = 8, .a = 5, .want = 0x6B73D2, .p = 0 },
        .{ .top = 5, .mode = 5, .x = 8, .a = 5, .want = 0x7C7178, .p = 0 },
        .{ .top = 6, .mode = 4, .x = 5, .a = 5, .want = 0x7FFFFF, .p = 0 },
        .{ .top = 7, .mode = 5, .x = 8, .a = 8, .want = 0x7C7179, .p = 1 },
        .{ .top = 7, .mode = 6, .x = 8, .a = 8, .want = 0xEFCF21, .p = 1 },
    };
    for (cases) |c| {
        var state = State{ .xd = 0x0E0006 };
        defer state.deinit(testing.allocator);
        state.s[5] = s5;
        state.s[8] = s8;
        const w1 = 0x22 | c.top << 14 | c.mode << 11;
        const w = [7]u32{ 0, w1, 0xC0114001 | c.x << 10, 0x1C000018, 0, 0x14020, 5 << 28 | c.a << 24 | 0x114001 };
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(c.want, state.s[1]);
        try testing.expectEqual(c.p, state.p[5]);
    }
}
