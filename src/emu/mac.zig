//! The multiply-accumulate unit 0x03, 0x04 and 0x18's class 110 share.

const std = @import("std");

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;

/// The running MAC's accumulator (701): 48 bits, hi = acc[47:24] and lo = acc[23:0], both
/// 24-bit, fed back as X = sx24(hi) << 24 + lo (unsigned); 24-bit signed operands, P = 2ab.
/// The sum saturates at both ends of [-2^47, 2^47 - 1] (701, 702).
/// Modes 6 / 7 run the same acc as 2ab - X / X - 2ab (737).
pub fn mac48(mode: u32, x_hi: u32, x_lo: u32, a: u32, b: u32) i64 {
    const x: i64 = (@as(i64, sx24(x_hi)) << 24) + (x_lo & M24);
    const p: i64 = 2 * @as(i64, sx24(a)) * sx24(b);
    const acc: i64 = switch (mode) {
        4 => p,
        6 => p - x,
        7 => x - p,
        else => x + p,
    };
    return std.math.clamp(acc, -(@as(i64, 1) << 47), (@as(i64, 1) << 47) - 1);
}

/// What the multiply's hi and lo outputs are made of, read before the writes.
pub const Mac = struct {
    /// w3[24]: the product as it is, not doubled.
    integer: bool,
    w21: bool,
    /// w3[22]: round, or in integer mode a signed product.
    w22: bool,
    /// w3[23] = 1 is a second table (718, 719, 721), measured in every form and mode.
    w23: bool,
    mode: u32,
    a: u32,
    b: u32,
    /// P mod 2^24.
    p_lo: u32,
    /// The index X and the field X.
    xi: u32,
    xf: u32,
    field: bool,

    /// Doubled mode (600): hi = P[39:24] of the signed product, w3[22] = 1 rounding half up,
    /// 0 flooring.  Integer mode (after 600): no rounding; w3[22] = 1 a signed product,
    /// 0 unsigned 24-bit (b measured negative, and a too: 2052, kit 696).
    pub fn product(m: Mac) RunError!u32 {
        if (m.integer) {
            if (!m.w22) {
                return @truncate(((@as(u64, m.a & M24) * (m.b & M24)) >> 24) & M24);
            }
            const sp: i64 = @as(i64, sx24(m.a)) * sx24(m.b);
            return @as(u32, @truncate(@as(u64, @bitCast(sp >> 24)))) & M24;
        }
        const sp: i64 = (@as(i64, sx24(m.a)) * sx24(m.b)) << 1;
        const half: i64 = if (m.w22) 1 << 23 else 0;
        return @as(u32, @truncate(@as(u64, @bitCast((sp + half) >> 24)))) & M24;
    }

    /// The lo output, except where it is P alone (mode 4 with w3[23] = 0).
    pub fn lo(m: Mac) RunError!u32 {
        const p = m.p_lo;
        const b = m.b & M24;
        const v: u32 = if (m.integer) (if (m.w23) switch (m.mode) {
            // 719, 721: integer; w3[21] only moves mode 0, which is 2 * (P + Xf) under
            // w3[21] = 1 (721, 722).
            0 => if (!m.w21) p +% m.xf else (p +% m.xf) << 1,
            1, 2 => b,
            3 => b +% m.xf,
            4 => p,
            else => p +% m.xf,
        } else switch (m.mode) {
            // 713, 717: P + X / P - X whatever w3[21]; other integer modes unmeasured.
            5 => p +% m.xf,
            6 => p -% m.xf,
            else => return RunError.UnknownForm,
        }) else if (!m.w21) (if (m.w23) switch (m.mode) {
            // 719: fractional, w3[21] = 0; modes 3, 6 and 7 add no X to lo.
            0 => p -% m.xf,
            1, 2, 3 => b,
            4 => b +% m.xf,
            5 => b -% m.xf,
            else => p,
        } else switch (m.mode) {
            // 713: the field went to hi and lo is P (modes 5, 6); mode 3 is +X (719), 0 no product (2145).
            0 => 0,
            3 => m.xf,
            5, 6 => p,
            else => return RunError.UnknownForm,
        }) else if (m.w23) switch (m.mode) {
            0 => m.xf -% p,
            1, 2 => b,
            3, 4 => b +% m.xf,
            5 => b -% m.xf,
            else => p +% m.xf,
        } else switch (m.mode) {
            0 => 0,
            1 => b +% m.xf,
            2 => b -% m.xf,
            3 => m.xf,
            5 => p +% m.xf,
            6 => p -% m.xf,
            else => m.xf -% p,
        };
        return v & M24;
    }

    /// Integer hi; p is the product's own.
    pub fn hiInteger(m: Mac, p: u32) RunError!u32 {
        if (m.w23) return (if (m.w21) switch (m.mode) {
            // 719, 721: integer, w3[21] = 1; mode 0 is 2P (Xi does not enter).
            0 => p << 1,
            1, 2 => m.a,
            3 => m.a +% m.xi,
            4 => p,
            else => p +% m.xi,
        } else switch (m.mode) {
            // 721: integer, w3[21] = 0; hi drops Xi except in mode 5.
            1, 2, 3 => m.a,
            5 => p +% m.xi,
            else => p,
        }) & M24;
        // w3[21] = 0 with a field: no X term (712, 713); w3[21] = 1: hi +- the index X (714).
        if (m.mode != 5 and m.mode != 6) return RunError.UnknownForm;
        if (!m.w21) return p; // with no field too (2145)
        // 2052 (kit 696): the two X are one 48-bit number here too, so the low half carries.
        const low: i64 = if (m.field) m.xf & M24 else 0;
        const x = (@as(i64, sx24(m.xi)) << 24) + low;
        const whole: i64 = if (m.w22) @as(i64, sx24(m.a)) * sx24(m.b) else @as(i64, m.a & M24) * (m.b & M24);
        const acc = if (m.mode == 5) whole +% x else whole -% x;
        return @truncate(@as(u64, @bitCast(acc >> 24)) & M24);
    }

    /// 2064 (kit 696): integer mode 0 with w3[23:21] = 001 is no product: the pair Xi : Xf where p<w3[17:14]> is set, else a : b.
    /// Which of the word's two p picks is INFERRED from its use.
    pub fn picked(m: Mac, on: bool) ?[2]u32 {
        if (!m.integer or m.w23 or m.w22 or !m.w21 or m.mode != 0 or !m.field) return null;
        return if (on) .{ m.xi & M24, m.xf & M24 } else .{ m.a & M24, m.b & M24 };
    }

    /// Fractional hi: the terms sit at acc[47:24].
    pub fn hiFraction(m: Mac) u32 {
        const xi: i64 = @as(i64, sx24(m.xi)) << 24;
        const xf: i64 = @as(i64, sx24(m.xf)) << 24;
        const a_hi: i64 = @as(i64, m.a & M24) << 24;
        const sp: i64 = (@as(i64, sx24(m.a)) * sx24(m.b)) << 1;
        // Mode 3 under w3[23] = 0 is +index X with any index, 0 included (719, 720; 689's ~
        // cell is withdrawn).
        const acc: i64 = if (m.w23 and m.w21) switch (m.mode) {
            0 => xi - sp,
            1, 2 => a_hi,
            3, 4 => a_hi + xi,
            5 => a_hi - xi,
            else => sp + xi,
        } else if (m.w23) switch (m.mode) {
            // 719: fractional, w3[21] = 0.  Mode 0 is P + ~Xi, with no rounding carry.
            0 => sp + ~xi,
            1, 2 => a_hi,
            3 => a_hi + xf,
            4 => a_hi + xi,
            5 => a_hi - xi,
            else => sp + xf,
        } else blk: {
            // 1968: with w3[21] the two X are the halves of one 48-bit accumulator, and the low one carries (1752, 1802).
            const low: i64 = if (m.w21 and m.field) m.xf & M24 else 0;
            const x = if (m.w21 or m.mode == 3) xi + low else xf;
            break :blk switch (m.mode) {
                0 => 0,
                1 => a_hi + x,
                2 => a_hi - x,
                3 => x,
                5 => sp + x,
                6 => sp - x,
                else => x - sp,
            };
        };
        const no_round = m.mode == 3 or (m.w23 and !m.w21 and m.mode == 0);
        const half: i64 = if (m.w22 and !no_round) 1 << 23 else 0;
        const held = std.math.clamp(acc + half, -(@as(i64, 1) << 47), (@as(i64, 1) << 47) - 1);
        return @as(u32, @truncate(@as(u64, @bitCast(held >> 24)))) & M24;
    }
};
