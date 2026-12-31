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

/// A sum's top 24 bits, its low 24, and what w6[0] writes to the p (2154).
pub const Sum = struct { word: u32, low: u32 = 0, fits: bool };

/// The fields a sum goes by.
const Mode = struct {
    n: u3,
    /// w1[17]: the product is not doubled, nothing is rounded or saturated, and w1[15] is the sign instead.
    wide: bool,
    by_b: bool,
    high: bool,
    named: bool,

    fn of(w1: u32) Mode {
        const on = struct {
            fn f(w: u32, b: u5) bool {
                return (w >> b) & 1 == 1;
            }
        }.f;
        return .{ .n = @truncate(w1 >> 11), .wide = on(w1, 17), .by_b = on(w1, 16), .high = on(w1, 15), .named = on(w1, 14) };
    }

    fn unsigned(m: Mode) bool {
        return m.wide and !m.high;
    }

    fn magnitude(m: Mode) bool {
        return m.n == 3 and !m.by_b;
    }

    /// {b, a} instead of the product.
    fn pairs(m: Mode) bool {
        return m.by_b and (m.n == 3 or (!m.wide and m.n < 6));
    }

    /// {b, a} + X or - X.
    fn steps(m: Mode) bool {
        return m.pairs() and m.n != 3;
    }

    fn read(m: Mode, v: u32) i64 {
        return if (m.unsigned()) v & M24 else sx24(v);
    }

    /// w1[17:14] = 11x0 in modes 4 and 5: only one of a and b is signed (kits 764, 765).
    fn mixed(m: Mode) bool {
        return m.wide and m.by_b and !m.named and (m.n == 4 or m.n == 5);
    }

    /// X at 48 bits, from its two halves; the low one alone has its own sign (kit 764).
    fn addend(m: Mode, xs: u32, low: u32) i64 {
        if (m.named or m.magnitude() or m.steps() or (m.mixed() and m.high and m.n == 5)) return (m.read(xs) << 24) + low;
        return if (m.wide) m.read(low) else m.read(low) << 24;
    }
};

/// 0x00's modes 3 to 7, and 0x01's 4 to 7 under w1[17:16] = 01, as one 48-bit sum (2154, 2156, 2165: kits 745 to 750).  Its
/// top half is s<w6[19:16]>, its low half 0x00's s<w6[11:8]>.
///   P    a * b, doubled without w1[17]
///   X    {s<w2[13:10]>, s<w4[16:13]>} with w1[14], the last X word read << 8 for a field 0; without w1[14] only that word: in
///        the top half, or with w1[17] in the low one (modes 4 and 5 of {b, a} and |X| take both halves all the same)
///   w1[16] = 0: 3 |X| (both halves), 4 P, 5 P + X, 6 P - X, 7 X - P
///   w1[16] = 1: 3 {b, a} + X, 4 {b, a} + X, 5 {b, a} - X, 6 and 7 P + X; with w1[17] 4 is P and 5 P + X
/// Without w1[17] the top half is rounded with w1[15] and saturates; modes 4 and 5 of {b, a} wrap without w1[15] and are not
/// rounded without w1[14].  With it
/// w1[15] = 0 takes a, b and X unsigned, and the p is clear on a carry or a borrow; signed, the p is the sign, inverted.
/// With w1[17:16] = 11 and no w1[14], modes 4 and 5 take a unsigned, or with w1[15] b, and with it mode 5 both halves of X.
/// null: another rule's.
pub fn sumOf(state: *const State, bundle: []const u32) RunError!?Sum {
    const w1 = bundle[1];
    const m: Mode = .of(w1);
    const x01 = bundle[0] & 0x1F == 1;
    if (m.n < 3 or (x01 and (!m.by_b or m.wide or m.n == 3))) return null;
    const a = state.s[(bundle[6] >> 24) & 0xF] & M24;
    const b = state.s[(bundle[6] >> 28) & 0xF] & M24;
    const latch: u32 = if (!x01 and (bundle[0] >> 10) & 1 == 1) 0 else (state.xd << 8) & M24;
    const field = (bundle[2] >> 10) & 0xF;
    const low_field = if (x01) 0 else (bundle[4] >> 13) & 0xF;
    const xs = if (field == 0) latch else state.s[field] & M24;
    const x_low = if (low_field == 0) latch else state.s[low_field] & M24;
    const x = m.addend(xs, x_low);
    const product = m.read(a) * @as(i64, if (m.unsigned() != m.mixed()) @as(i64, b) else sx24(b)) * @as(i64, if (m.wide) 1 else 2);
    const pair = (m.read(b) << 24) + a;
    const sum = switch (m.n) {
        3 => if (m.by_b) pair + x else if (m.unsigned() and x >> 47 == 1) (1 << 48) - x else @as(i64, @intCast(@abs(x))),
        4 => if (m.pairs()) pair + x else product,
        5 => if (m.pairs()) pair - x else product + x,
        6 => if (m.by_b) product + x else product - x,
        7 => if (m.by_b) product + x else x - product,
        else => unreachable,
    };
    const low = cut24(sum);
    if (m.wide) return .{ .word = cut24(sum >> 24), .low = low, .fits = if (!m.unsigned()) sum >= 0 else if (m.magnitude()) x >> 47 == 0 else sum >> 48 == 0 };
    if (m.steps() and !m.high) {
        // Without w1[14] the p is b's sign, clear (12 values of b and s, 2154).
        const fits = if (m.named) noCarry(m, .{ b, a }, .{ xs, x_low }) else sx24(b) >= 0;
        return .{ .word = cut24(sum >> 24), .low = low, .fits = fits };
    }
    var s = saturated(sum, m.high and (m.named or !m.steps()));
    s.low = if (s.fits) low else if (sum < 0) 0 else M24; // all 48 bits saturate (kit 765)
    return s;
}

/// Whether {b, a} and X add or subtract without an unsigned carry or borrow.
fn noCarry(m: Mode, ba: [2]u32, x: [2]u32) bool {
    const u = @as(u64, ba[0]) << 24 | ba[1];
    const v = @as(u64, x[0]) << 24 | x[1];
    return if (m.n == 5) u >= v else u + v < 1 << 48;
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

test "x00's two multiplier results are the halves of one 48-bit sum (2165, kit 750)" {
    // w1[17:14], mode, X's s (8, or 0 for the last X word), a's; b is s5.
    const Case = struct { top: u32, mode: u32, x: u32, a: u32, high: u32, low: u32, p: u1 };
    const cases = [_]Case{
        .{ .top = 0b0000, .mode = 3, .x = 8, .a = 5, .high = 0x087ED2, .low = 0xFFFA00, .p = 1 },
        .{ .top = 0b0100, .mode = 5, .x = 0, .a = 8, .high = 0x73ECA5, .low = 0xF77B2D, .p = 1 },
        .{ .top = 0b0101, .mode = 4, .x = 8, .a = 5, .high = 0x6B73D2, .low = 0x73F8A5, .p = 0 },
        .{ .top = 0b1000, .mode = 7, .x = 0, .a = 8, .high = 0x8FE661, .low = 0x2639FF, .p = 0 },
        .{ .top = 0b1001, .mode = 5, .x = 8, .a = 5, .high = 0x2C0513, .low = 0x3A6459, .p = 0 },
        .{ .top = 0b1010, .mode = 4, .x = 0, .a = 8, .high = 0xFC26F9, .low = 0xD9CC01, .p = 0 },
        .{ .top = 0b1100, .mode = 5, .x = 8, .a = 5, .high = 0x3483E6, .low = 0x3A6459, .p = 1 },
        .{ .top = 0b1110, .mode = 5, .x = 8, .a = 5, .high = 0x2C0513, .low = 0x3A6459, .p = 1 },
    };
    for (cases) |c| {
        var state = State{ .xd = 0x0E0006 };
        defer state.deinit(testing.allocator);
        state.s[5] = 0x73F2A5;
        state.s[8] = 0xF7812D;
        const w = [7]u32{ 0, 0x22 | c.top << 14 | c.mode << 11, 0xC0114001 | c.x << 10, 0x1C000018, 0, 0x14020, 5 << 28 | c.a << 24 | 0x114C01 };
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(c.high, state.s[1]);
        try testing.expectEqual(c.low, state.s[12]);
        try testing.expectEqual(c.p, state.p[5]);
    }
}

test "x00's wide sums: X's own sign, one unsigned operand, and a saturated low half (2165, kits 764, 765)" {
    // w1[17:14], mode, a and b; X is s1 at the top and s6 at the bottom.
    const Case = struct { top: u32, mode: u32, a: u32, b: u32, high: u32, low: u32 };
    for ([_]Case{
        .{ .top = 0xe, .mode = 4, .a = 0xC1E54B, .b = 0xE90A37, .high = 0xC77736, .low = 0xE0311D },
        .{ .top = 0xe, .mode = 5, .a = 0xC1E54B, .b = 0xE90A37, .high = 0x21B3A8, .low = 0x7D77A0 },
        .{ .top = 0xc, .mode = 4, .a = 0xC1E54B, .b = 0xE90A37, .high = 0xEE9C22, .low = 0xE0311D },
        .{ .top = 0xc, .mode = 5, .a = 0x46E9D3, .b = 0xC1E54B, .high = 0xEECBF9, .low = 0xA08654 },
        .{ .top = 0x6, .mode = 5, .a = 0x46E9D3, .b = 0xC1E54B, .high = 0x800000, .low = 0x000000 },
        .{ .top = 0x7, .mode = 4, .a = 0xE90A37, .b = 0x46E9D3, .high = 0x7FFFFF, .low = 0xFFFFFF },
        .{ .top = 0x0, .mode = 5, .a = 0x46E9D3, .b = 0xC1E54B, .high = 0x800000, .low = 0x000000 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = 0x5A3C71;
        state.s[6] = 0x9D4683;
        state.s[2] = c.a;
        state.s[4] = c.b;
        const w = [7]u32{ 0, c.top << 14 | c.mode << 11, 1 << 10 | 1 << 14, 0, 6 << 13, 0, 4 << 28 | 2 << 24 | 7 << 16 | 8 << 8 };
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(c.high, state.s[7]);
        try testing.expectEqual(c.low, state.s[8]);
    }
}
