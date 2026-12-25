//! Number helpers: sign extension, rounding shifts, saturation, and the word-list compare.

const std = @import("std");
const testing = std.testing;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// The forms isa.classify names, after the bit-pattern rows in executeBundle.
/// Word-exact match against a comptime word list: length and head first, so a miss costs a
/// compare or two (the hooks run on every bundle).
pub inline fn wordsEq(a: []const u32, comptime b: []const u32) bool {
    if (a.len != b.len or a[0] != b[0]) return false;
    for (a[1..], b[1..]) |x, y| if (x != y) return false;
    return true;
}

/// w[hi:lo].
pub fn bits(w: u32, hi: u5, lo: u5) u32 {
    return (w >> lo) & ((@as(u32, 2) << (hi - lo)) - 1);
}

pub fn sx16(v: u32) i64 {
    const w: u32 = v & 0xFFFF;
    return if (w & 0x8000 != 0) @as(i64, w) - 0x10000 else @as(i64, w);
}

/// (w << 7)[15:0], the load muxes' scaled source (fact 116, 221, 532, 533).
pub fn shl7(w: u32) u32 {
    return (w << 7) & 0xFFFF;
}

/// x >> n rounded half up (half up on negatives too), the multiplier's and the shifters'
/// rounding (fact 147, 165); n = 0 is x.
pub fn roundShr(x: i64, n: u6) i64 {
    if (n == 0) return x;
    return (x + (@as(i64, 1) << (n - 1))) >> n;
}

/// 0x19 ALU op 23 (fact 147): b >= 0 gives sat24(a << b); b < 0 gives the rounded
/// a >> -b, (a + 2^(-b-1)) >> -b, half up on negatives.  MEASURED: own-x19alu and the
/// own-x19shr-* / own-x19shl-* gates (PROBES.md); counts past +-23 shift fully out (515).
pub fn shift23(a: i64, b: i64) i64 {
    if (b >= 0) {
        const s: u6 = @intCast(@min(b, 40));
        return std.math.clamp(a << s, -0x800000, 0x7FFFFF);
    }
    return roundShr(a, @intCast(@min(-b, 40)));
}

/// Logical >> of v's 24 bits (587), as a signed value so in24 keeps the pattern.  OPEN, so
/// refused: a negative amount, 15 or more on a negative v (586), v past 24 bits.
pub fn lsr24(v: i64, b: i64) RunError!i64 {
    if (b < 0 or b >= 0x20 or (v < 0 and b >= 15)) return RunError.UnknownForm;
    const pat: u32 = try in24(v);
    return sx24(pat >> @intCast(b));
}

/// v's 24 bits << b, 0 past the width.  A negative amount is measured only past it (2057).
pub fn lsl24(v: i64, b: i64) RunError!i64 {
    if (b < 0 and b > -24) return RunError.UnknownForm;
    if (b < 0 or b >= 24) return 0;
    return sx24((try in24(v)) << @intCast(b));
}

pub fn rshRound(a: i64, b: i64, big_neg: bool) RunError!i64 {
    if (big_neg) return RunError.UnknownForm;
    if (b == 0) return a;
    return (a + (@as(i64, 1) << @intCast(@min(b - 1, 62)))) >> @intCast(@min(b, 63));
}

/// A table result as 24 bits; one outside the signed 24-bit range is OPEN (586 saw no wrap at
/// 16 bits, never the 24-bit edge).
pub fn in24(r: i64) RunError!u32 {
    if (r < -0x800000 or r > 0x7FFFFF) return RunError.UnknownForm;
    return @truncate(@as(u64, @bitCast(r)) & M24);
}

pub fn satShl(v: i64, n: i64) RunError!i64 {
    const r: i64 = v << @intCast(@min(n, 40));
    if (r > 0x7FFFFF) return 0x7FFFFF;
    if (r < -0x800000) return -0x800000; // 1963 (kits 678, 687)
    return r;
}

pub fn sat48(v: i64) i64 {
    return std.math.clamp(v, -(@as(i64, 1) << 47), (@as(i64, 1) << 47) - 1);
}

pub fn sx16To24(v: u32) u32 {
    const w: u32 = v & 0xFFFF;
    return if (w & 0x8000 != 0) w | 0xFF0000 else w;
}

/// x asr n rounded half up.
pub fn asrRound(x: i64, n: u6) i64 {
    return if (n == 0) x else (x + (@as(i64, 1) << (n - 1))) >> n;
}

pub fn sx24FromU32(v: u32) i64 {
    if ((v & 0x0080_0000) != 0) return @as(i64, v) - 0x100_0000;
    return @as(i64, v);
}

/// sm1 ALU is 24-bit wrapping arithmetic.  the Python ISA model calls this
/// mask `M24`; we spell it out.
pub const M24: u32 = 0x00FF_FFFF;

/// Sign-extend a 24-bit value into an i32.  Negative inputs in M24 encode
/// the high bit at position 23; above that lives junk from any prior OR.
pub fn sx24(v: u32) i32 {
    const masked: u32 = v & M24;
    if ((masked & 0x0080_0000) != 0) {
        // Sign bit set: subtract 2^24 to get the signed form.
        return @bitCast(masked | 0xFF00_0000);
    }
    return @bitCast(masked);
}

/// ptst's h[18:15] relation x ? y (823): 1..11 cycle <=, >=, <, >, !=, == (6..11 repeat
/// 0..5); 13 and 14 read >=; 15 is always true; 12 is x even (824).
/// 1802: v / 4 rounded to nearest, halves up.
pub fn quarter1802(v: i32) u32 {
    return @as(u32, @bitCast((v + 2) >> 2)) & M24;
}

/// 1800 (kit 613): the larger of s5 and s1, signed.
pub fn peak1800(state: *const State) u32 {
    return @as(u32, @bitCast(@max(sx24(state.s[5]), sx24(state.s[1])))) & M24;
}

/// 1746: signed 24-bit v >> n, rounded to nearest; n <= 0 keeps v.
pub fn shiftRound(v: u32, n: i32) u32 {
    if (n <= 0) return v & M24;
    if (n > 24) return 0;
    const k: u5 = @intCast(n);
    return @as(u32, @bitCast((sx24(v) + (@as(i32, 1) << (k - 1))) >> k)) & M24;
}

test "roundShr rounds half up, negatives included" {
    try testing.expectEqual(@as(i64, 5), roundShr(5, 0));
    try testing.expectEqual(@as(i64, 3), roundShr(5, 1));
    try testing.expectEqual(@as(i64, -1), roundShr(-3, 1));
    try testing.expectEqual(@as(i64, 0), roundShr(-1, 1));
    try testing.expectEqual(@as(i64, -2), roundShr(-5, 1));
    try testing.expectEqual(@as(i64, 0x30), roundShr(0x4000 * 0x6000, 23));
}

/// An 11-bit jump offset.
pub fn sx11(v: u32) i32 {
    return @as(i32, @bitCast(v << 21)) >> 21;
}
