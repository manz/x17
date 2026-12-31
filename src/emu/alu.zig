//! The ALU: 64 codes under m and # of a and b, one block that the class-05 word and every unit's ALU slot share (1968).
//! Measured whole on the class-05 word, every code but the stream's three, every m and #, and shift counts either side of
//! the word's width (2179, kits 767 to 773).

const std = @import("std");
const testing = std.testing;

const flags_zig = @import("flags.zig");
const plog = flags_zig.plog;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

/// Code 0x3F under m2 (fact 269): #[22:21] = 00 is b, 01 is b << a, 1x
/// is b >> a; a left shift past the width gives 0, or 0xFFFF when #[20] = 1.
pub fn shiftM2(n: u32, a: u32, b: u32) u32 {
    return switch ((n >> 2) & 3) {
        0 => b,
        1 => if (a >= 16) (if ((n >> 1) & 1 == 1) 0xFFFF else 0) else (b << @intCast(a)) & 0xFFFF,
        else => if (a >= 16) 0 else b >> @intCast(a),
    };
}

/// One class-05 word: code [10:5], m [25:23], # [22:19].  Its two predicates are p0, which reads 1.
pub fn aluWord(h: u32, a: i32, b: i32) u32 {
    const n = (h >> 19) & 0xF;
    return alu((h >> 5) & 0x3F, (h >> 23) & 7, n, .{ true, true }, .{ @bitCast(a), @bitCast(b) });
}

/// Code under m and #.  Of the slot's two predicates p the steered codes take #'s function (1966), and add while it is false;
/// 0x30 to 0x35 take m's, and shift while that is (2180); 0x3A, 0x3C and 0x3F read the second one alone (2182).  The stream's codes 0x20 to 0x22 are not the ALU's: 0.
pub fn alu(code: u32, m: u32, n: u32, p: [2]bool, s: [2]u32) u32 {
    const adds = !plog(n, p[0], p[1]);
    const o: Operands = .{ .a = s[0] & M24, .b = s[1] & M24, .m = @truncate(m) };
    return cut(switch (code) {
        0x3C => if (n == 2 and p[1]) o.a else held(o.sum(true), n != 2 and n != 12),
        0x00...0x05, 0x09...0x0F, 0x3D => sums(o, code, n),
        0x06...0x08, 0x1A, 0x1B, 0x2E, 0x2F => small(o, code, n, code == 0x07),
        0x10...0x15 => held(o.steered(@truncate((code - 0x10) >> 1), adds), code & 1 == 0),
        0x16...0x19, 0x1C...0x1F => logic(o, code, n),
        0x23 => if (adds) o.sum(true) else o.a,
        0x24 => if (adds) held(o.sum(true), true) else o.a,
        0x25 => if (adds) o.b else if (o.m == 7) (if (sx24(o.b) < 0) o.b else o.a) else o.logic(true), // m 7: kit 784
        0x26...0x2D => picks(o, code, n),
        0x30...0x35 => if (plog(o.m, p[0], p[1])) o.b else shiftsOfB(o, code, n),
        0x3A => if ((o.m < 4) == p[1]) o.low(o.m & 1 == 1 or p[1]) << count(n) else o.low(o.m & 1 == 1) >> count(n),
        0x36...0x38 => turns(o, code, adds),
        0x39 => fixed(o.low(m & 1 == 1), if (adds) .right else .left, o.a),
        0x3B => packs(o),
        0x3E => shift3E(o, n, o.m & 2 != 0),
        0x3F => shift3F(o, n, p[1]),
        else => 0,
    });
}

fn cut(v: i64) u32 {
    return @truncate(@as(u64, @bitCast(v)) & M24);
}

/// v, or v saturated to 24 bits.
fn held(v: i64, saturates: bool) i64 {
    return if (saturates) std.math.clamp(v, -0x800000, 0x7FFFFF) else v;
}

/// The low 25 bits of an unsigned sum, its carry or borrow on top.
pub fn low25(v: i64) i64 {
    return v & 0x1FFFFFF;
}

/// The same with the top bit as the sign.
pub fn signed25(v: i64) i64 {
    return (low25(v) ^ 0x1000000) - 0x1000000;
}

/// No value here has more than 26 bits, so past 32 a count changes nothing any more.
fn count(k: i64) u6 {
    return @intCast(@min(k, 32));
}

pub fn right(v: i64, k: i64, rounds: bool) i64 {
    const by = count(k);
    return (v + if (rounds) (@as(i64, 1) << by) >> 1 else 0) >> by;
}

pub const Way = enum { left, right };

/// v shifted by the register a, signed: a negative one turns the shift round (971).  `rounds` rounds to the right and saturates.
pub fn turning(v: i64, way: Way, a: u32, rounds: bool) i64 {
    const by: i64 = sx24(a);
    const leftward = (way == .left) != (by < 0);
    const k: i64 = @intCast(@abs(by));
    return held(if (leftward) v << count(k) else right(v, k, rounds), rounds);
}

/// v shifted by the register a, unsigned: from 25 on nothing is left but the sign (kits 771, 772).
pub fn fixed(v: i64, way: Way, a: u32) i64 {
    return if (way == .left) v << count(@min(a, 25)) else v >> count(@min(a, 25));
}

/// a and b with the m that says what the adder and the logic make of them.
pub const Operands = struct {
    a: u32,
    b: u32,
    m: u3,

    const Terms = struct { x: i64, y: i64, c: i64 };

    pub fn low(o: Operands, signed: bool) i64 {
        return if (signed) sx24(o.b) else o.b;
    }

    /// The same m on # in the place of a.
    fn with(o: Operands, n: u32) Operands {
        return .{ .a = n, .b = o.b, .m = o.m };
    }

    /// a + b, b - a, b, b + 1, b - 1, a - b, -b, |b|.
    fn terms(o: Operands, signed: bool) Terms {
        const x: i64 = if (signed) sx24(o.a) else o.a;
        const y = o.low(signed);
        return switch (o.m) {
            0 => .{ .x = x, .y = y, .c = 0 },
            1 => .{ .x = ~x, .y = y, .c = 1 },
            2 => .{ .x = 0, .y = y, .c = 0 },
            3 => .{ .x = 0, .y = y, .c = 1 },
            4 => .{ .x = -1, .y = y, .c = 0 },
            5 => .{ .x = x, .y = ~y, .c = 1 },
            6 => .{ .x = 0, .y = ~y, .c = 1 },
            7 => if (sx24(o.b) < 0) .{ .x = 0, .y = ~y, .c = 1 } else .{ .x = 0, .y = y, .c = 0 },
        };
    }

    pub fn sum(o: Operands, signed: bool) i64 {
        const t = o.terms(signed);
        return t.x + t.y + t.c;
    }

    /// Codes 0x10 to 0x15: the sum while they add, else with y (0x10), x (0x12) or both (0x14) complemented.
    pub fn steered(o: Operands, kind: u2, adds: bool) i64 {
        if (adds) return o.sum(true);
        const t = o.terms(true);
        return switch (kind) {
            0 => t.x + ~t.y + 1,
            1 => ~t.x + t.y + @as(i64, if (o.m == 3) 0 else 1),
            else => ~t.x + ~t.y + t.c,
        };
    }

    /// a ^ b, ~(a ^ b), a | b, a & b, ~a, b's bits that repeat its sign (unsigned: its leading zeros), a, the lesser (502, 970).
    pub fn logic(o: Operands, signed: bool) i64 {
        const v = switch (o.m) {
            0 => o.a ^ o.b,
            1 => ~(o.a ^ o.b),
            2 => o.a | o.b,
            3 => o.a & o.b,
            4 => ~o.a,
            5 => return if (signed) signRun(o.b) else @as(i64, @clz(o.b)) - 8,
            6 => o.a,
            7 => return Operands.pick(.{ .m = 0, .a = o.a, .b = o.b }, signed), // 0x26's and 0x27's at m 0 (kit 777)
        } & M24;
        return if (signed) sx24(v) else v;
    }

    /// a, or b while the sum is negative or, unsigned, carries: the lesser at m 1, the greater at m 5 (870, 1878, 1956).
    pub fn pick(o: Operands, signed: bool) i64 {
        const v = o.sum(signed);
        if (v < 0 or (!signed and v > M24)) return o.low(signed);
        return if (signed) sx24(o.a) else o.a;
    }
};

/// How many bits below b's sign repeat it: 23 for -1, and 24 for 0 (667).
fn signRun(b: u32) i64 {
    if (b == 0) return 24;
    return @as(i64, @clz(if (sx24(b) < 0) ~b & M24 else b)) - 9;
}

/// The adder's sum: shifted by # (0x00 to 0x05), with # for a (0x09, 0x0A), or whole.
fn sums(o: Operands, code: u32, n: u32) i64 {
    return switch (code) {
        0x00, 0x02 => o.sum(true) << count(n),
        0x01 => held(o.sum(true) << count(n), true),
        0x03 => o.sum(true) >> count(n),
        0x04 => held(right(o.sum(true), n, true), true),
        0x05 => low25(o.sum(false)) >> count(n),
        0x09, 0x0A => held(o.with(n).sum(true), code == 0x0A),
        0x0B, 0x0D, 0x0E => o.sum(true),
        0x0C, 0x0F => held(o.sum(true), true),
        else => clamped(o, n & 3, 0), // 0x3D
    };
}

/// 0x3D and the first four # of 0x3F: 2 saturates the unsigned sum's 25 bits, 3 the signed one.
fn clamped(o: Operands, n: u32, more: i64) i64 {
    return if (n == 2) held(signed25(o.sum(false) + more), true) else held(o.sum(true) + more, n == 3);
}

/// The codes that work #[2:0] with b and shift by a, left with #[3].
pub fn small(o: Operands, code: u32, n: u32, rounds: bool) i64 {
    return turning(smallWord(o, code, n), if (n & 8 != 0) .left else .right, o.a, rounds);
}

/// The word they shift.
pub fn smallWord(o: Operands, code: u32, n: u32) i64 {
    const k = o.with(n & 7);
    return switch (code) {
        0x06, 0x07 => k.sum(true),
        0x08 => low25(k.sum(false)),
        0x1A, 0x1B => k.logic(code == 0x1A),
        else => k.pick(code == 0x2E),
    };
}

/// The logic, << # (0x16, 0x17), >> # (0x18, 0x19), of # (0x1C) or as it is.
fn logic(o: Operands, code: u32, n: u32) i64 {
    return switch (code) {
        0x16, 0x17 => o.logic(code == 0x16) << count(n),
        0x18, 0x19 => o.logic(code == 0x18) >> count(n),
        0x1C => o.with(n).logic(true),
        else => o.logic(code != 0x1E),
    };
}

fn picks(o: Operands, code: u32, n: u32) i64 {
    return switch (code) {
        0x26, 0x2A => o.pick(true),
        0x27, 0x2B => o.pick(false),
        0x28, 0x29 => o.with(n).pick(code == 0x28),
        0x2C => held(o.pick(true) << count(n), true),
        else => right(o.pick(true), n, true), // 0x2D
    };
}

/// b shifted by #: 0x30 to 0x32 left, 0x33 to 0x35 right.
fn shiftsOfB(o: Operands, code: u32, n: u32) i64 {
    return switch (code) {
        0x30, 0x32 => o.low(true) << count(n),
        0x31 => held(o.low(true) << count(n), true),
        0x33 => o.low(true) >> count(n),
        0x34 => right(o.low(true), n, true),
        else => @as(i64, o.b) >> count(n),
    };
}

/// b shifted by a: m 0 not at all, 1 left, 2 right, 3 left while the slot adds, 4 right while it does, 5 right, else left; 6 and
/// 7 turn b left and right (645, 646, 699, 1970).
fn turns(o: Operands, code: u32, adds: bool) i64 {
    if (o.m >= 6) return turned(o, code);
    return turning(o.low(code != 0x38), turnWay(o.m, adds) orelse return o.b, o.a, code == 0x37);
}

/// The way they shift under m 0 to 5, null where they do not.
pub fn turnWay(m: u32, adds: bool) ?Way {
    return switch (m) {
        1 => .left,
        2 => .right,
        3 => if (adds) .left else null,
        4 => if (adds) .right else null,
        5 => if (adds) .right else .left,
        else => null,
    };
}

/// b turned by a, not at all past the word's width.  0x36 and 0x37 read a negative b's low bit as 1, but where b does not turn
/// only to the right, an a of 0 being to the right at m 6 (kit 774).
fn turned(o: Operands, code: u32) i64 {
    const by = sx24(o.a);
    const odd = if (code != 0x38 and sx24(o.b) < 0) o.b | 1 else o.b;
    if (by == 0 or @abs(by) > 23) return if (if (o.m == 6) by <= 0 else by > 0) odd else o.b;
    const k: u5 = @intCast(@mod(if (o.m == 6) by else -by, 24));
    return (odd << k) | (odd >> (24 - k));
}

/// 0x3B: a's low 16 bits, and at m 4 b's low byte above them, its top bit also 1 where b[14:8] is not 0.
fn packs(o: Operands) i64 {
    const byte = (o.b & 0xFF) | @as(u32, if (o.b & 0x7F00 != 0) 0x80 else 0);
    return switch (o.m) {
        4 => (byte << 16) | (o.a & 0xFFFF),
        5 => o.a & 0xFFFF,
        else => 0,
    };
}

/// 0x3E: b shifted by a, or from m 4 on by #[2:0], left with #[3]; m[0] is b's sign, m[1] rounds and saturates.
pub fn shift3E(o: Operands, n: u32, rounds: bool) i64 {
    const v = o.low(o.m & 1 == 1);
    const way: Way = if (n & 8 != 0) .left else .right;
    if (o.m < 4) return turning(v, way, o.a, rounds);
    return held(if (way == .left) v << count(n & 7) else right(v, n & 7, rounds), rounds);
}

/// With the second predicate clear 0x3F's sum is one more, except at m 2 and 6 (2182).
pub fn more3F(o: Operands, p: bool) i64 {
    return @intFromBool(!p and o.m & 3 != 2);
}

/// 0x3F: the sum shifted by a, unsigned: #[3] right, else #[2] left; #[0] is the sign, #[1] rounds and saturates.
fn shift3F(o: Operands, n: u32, p: bool) i64 {
    const more = more3F(o, p);
    if (n < 4) return clamped(o, n, more);
    const signed = n & 1 == 1;
    const rounds = n & 2 != 0;
    const v = if (signed) o.sum(true) + more else low25(o.sum(false) + more);
    if (n & 8 != 0) {
        const r = right(v, @min(o.a, 25), rounds);
        return if (rounds) held(if (signed) r else signed25(r), true) else r;
    }
    return held(fixed(if (rounds and !signed and o.a > 24) signed25(v) else v, .left, o.a), rounds);
}

test "the ALU's words under every m, read from the chip (2179, kits 767 to 773)" {
    const Case = struct { a: u32, b: u32, code: u32, n: u32, want: [8]u32 };
    for ([_]Case{
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x00, .n = 3, .want = .{ 0x4851E0, 0x485190, 0x4851B8, 0x4851C0, 0x4851B0, 0xB7AE70, 0xB7AE48, 0xB7AE48 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x04, .n = 1, .want = .{ 0xF4851E, 0xF48519, 0xF4851C, 0xF4851C, 0xF4851B, 0x0B7AE7, 0x0B7AE5, 0x0B7AE5 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x05, .n = 1, .want = .{ 0x74851E, 0x748519, 0x74851B, 0x74851C, 0x74851B, 0x8B7AE7, 0x8B7AE4, 0x8B7AE4 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x07, .n = 7, .want = .{ 0xFF4852, 0xFF4852, 0xFF4852, 0xFF4852, 0xFF4852, 0x00B7AF, 0x00B7AE, 0x00B7AE } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x08, .n = 0, .want = .{ 0x074851, 0x074851, 0x074851, 0x074851, 0x074851, 0x08B7AE, 0x08B7AE, 0x08B7AE } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x09, .n = 3, .want = .{ 0xE90A3A, 0xE90A34, 0xE90A37, 0xE90A38, 0xE90A36, 0x16F5CC, 0x16F5C9, 0x16F5C9 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x10, .n = 0, .want = .{ 0x16F5CE, 0x16F5C3, 0x16F5C9, 0x16F5C9, 0x16F5C8, 0xE90A3D, 0xE90A38, 0xE90A38 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x10, .n = 2, .want = .{ 0xE90A3C, 0xE90A32, 0xE90A37, 0xE90A38, 0xE90A36, 0x16F5CE, 0x16F5C9, 0x16F5C9 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x12, .n = 0, .want = .{ 0xE90A32, 0xE90A3D, 0xE90A37, 0xE90A36, 0xE90A38, 0x16F5C3, 0x16F5C8, 0x16F5C8 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x14, .n = 0, .want = .{ 0x16F5C2, 0x16F5CE, 0x16F5C7, 0x16F5C8, 0x16F5C8, 0xE90A32, 0xE90A37, 0xE90A37 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x16, .n = 1, .want = .{ 0xD21464, 0x2DEB9A, 0xD2146E, 0x00000A, 0xFFFFF4, 0x000004, 0x00000A, 0xD2146E } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x1A, .n = 8, .want = .{ 0x2146E0, 0xDEB900, 0x2146E0, 0x000000, 0xFFFFE0, 0x000040, 0x000000, 0x2146E0 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x1C, .n = 5, .want = .{ 0xE90A32, 0x16F5CD, 0xE90A37, 0x000005, 0xFFFFFA, 0x000002, 0x000005, 0xE90A37 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x1E, .n = 0, .want = .{ 0xE90A32, 0x16F5CD, 0xE90A37, 0x000005, 0xFFFFFA, 0x000000, 0x000005, 0x000005 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x25, .n = 0, .want = .{ 0xE90A32, 0x16F5CD, 0xE90A37, 0x000005, 0xFFFFFA, 0x000002, 0x000005, 0xE90A37 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x28, .n = 3, .want = .{ 0xE90A37, 0xE90A37, 0xE90A37, 0xE90A37, 0xE90A37, 0x000003, 0x000003, 0x000003 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x2D, .n = 1, .want = .{ 0xF4851C, 0xF4851C, 0xF4851C, 0xF4851C, 0xF4851C, 0x000003, 0x000003, 0x000003 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x2F, .n = 9, .want = .{ 0x000020, 0x000020, 0x000020, 0x000020, 0x000020, 0x2146E0, 0x2146E0, 0x2146E0 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x31, .n = 3, .want = .{ 0xE90A37, 0xE90A37, 0x800000, 0xE90A37, 0xE90A37, 0x800000, 0x800000, 0x800000 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x34, .n = 2, .want = .{ 0xE90A37, 0xE90A37, 0xFA428E, 0xE90A37, 0xE90A37, 0xFA428E, 0xFA428E, 0xFA428E } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x36, .n = 0, .want = .{ 0xE90A37, 0x2146E0, 0xFF4851, 0xE90A37, 0xE90A37, 0x2146E0, 0x2146FD, 0xBF4851 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x36, .n = 2, .want = .{ 0xE90A37, 0x2146E0, 0xFF4851, 0x2146E0, 0xFF4851, 0xFF4851, 0x2146FD, 0xBF4851 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x38, .n = 2, .want = .{ 0xE90A37, 0x2146E0, 0x074851, 0x2146E0, 0x074851, 0x074851, 0x2146FD, 0xBF4851 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x39, .n = 2, .want = .{ 0x074851, 0xFF4851, 0x074851, 0xFF4851, 0x074851, 0xFF4851, 0x074851, 0xFF4851 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3A, .n = 1, .want = .{ 0xD2146E, 0xD2146E, 0xD2146E, 0xD2146E, 0x74851B, 0xF4851B, 0x74851B, 0xF4851B } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3B, .n = 0, .want = .{ 0x000000, 0x000000, 0x000000, 0x000000, 0xB70005, 0x000005, 0x000000, 0x000000 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3D, .n = 2, .want = .{ 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x800000, 0x800000, 0x800000 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3E, .n = 0, .want = .{ 0x074851, 0xFF4851, 0x074852, 0xFF4852, 0xE90A37, 0xE90A37, 0x7FFFFF, 0xE90A37 } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3E, .n = 9, .want = .{ 0x2146E0, 0x2146E0, 0x7FFFFF, 0x800000, 0xD2146E, 0xD2146E, 0x7FFFFF, 0xD2146E } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3F, .n = 6, .want = .{ 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF } },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3F, .n = 10, .want = .{ 0x074852, 0x074852, 0x074852, 0x074852, 0x074852, 0x08B7AE, 0x08B7AE, 0x08B7AE } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x13, .n = 0, .want = .{ 0x850488, 0x08CF1F, 0x46E9D3, 0x46E9D2, 0x46E9D4, 0xF730E1, 0xB9162C, 0x46E9D3 } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x1E, .n = 0, .want = .{ 0x870C98, 0x78F367, 0xC7EDDB, 0x40E143, 0x3E1AB4, 0x000001, 0xC1E54B, 0x46E9D3 } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x27, .n = 8, .want = .{ 0x46E9D3, 0x46E9D3, 0xC1E54B, 0xC1E54B, 0xC1E54B, 0xC1E54B, 0x46E9D3, 0xC1E54B } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x37, .n = 2, .want = .{ 0x46E9D3, 0x000000, 0x7FFFFF, 0x000000, 0x7FFFFF, 0x7FFFFF, 0x46E9D3, 0x46E9D3 } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x3C, .n = 12, .want = .{ 0x08CF1E, 0x850488, 0x46E9D3, 0x46E9D4, 0x46E9D2, 0x7AFB78, 0xB9162D, 0x46E9D3 } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x3D, .n = 3, .want = .{ 0x08CF1E, 0x7FFFFF, 0x46E9D3, 0x46E9D4, 0x46E9D2, 0x800000, 0xB9162D, 0x46E9D3 } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x3F, .n = 7, .want = .{ 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF, 0x800000, 0x800000, 0x7FFFFF } },
        .{ .a = 0xC1E54B, .b = 0x46E9D3, .code = 0x3F, .n = 9, .want = .{ 0x000000, 0x000000, 0x000000, 0x000000, 0x000000, 0xFFFFFF, 0xFFFFFF, 0x000000 } },
        .{ .a = 0xFFFFFF, .b = 0x800000, .code = 0x0A, .n = 3, .want = .{ 0x800003, 0x800000, 0x800000, 0x800001, 0x800000, 0x7FFFFF, 0x7FFFFF, 0x7FFFFF } },
        .{ .a = 0xFFFFFF, .b = 0x800000, .code = 0x36, .n = 0, .want = .{ 0x800000, 0xC00000, 0x000000, 0x800000, 0x800000, 0xC00000, 0xC00000, 0x000003 } },
        .{ .a = 0xFFFFFF, .b = 0x800000, .code = 0x38, .n = 0, .want = .{ 0x800000, 0x400000, 0x000000, 0x800000, 0x800000, 0x400000, 0x400000, 0x000001 } },
        .{ .a = 0xFFFFFF, .b = 0x800000, .code = 0x39, .n = 0, .want = .{ 0x000000, 0x000000, 0x000000, 0x000000, 0x000000, 0x000000, 0x000000, 0x000000 } },
        .{ .a = 0xFFFFFF, .b = 0x800000, .code = 0x3F, .n = 10, .want = .{ 0x000001, 0x000001, 0x000000, 0x000000, 0x000000, 0x000000, 0x000001, 0x000001 } },
    }) |c| for (c.want, 0..) |want, m| {
        try testing.expectEqual(want, aluWord(c.code << 5 | @as(u32, @intCast(m)) << 23 | c.n << 19, sx24(c.a), sx24(c.b)));
    };
}

test "a steered code takes its other operand while the slot adds (1942, 1966)" {
    const s = [2]u32{ 5, 0x300 };
    try testing.expectEqual(@as(u32, 0x305), alu(0x23, 0, 0, .{ true, false }, s));
    try testing.expectEqual(@as(u32, 5), alu(0x23, 0, 0, .{ true, true }, s));
    try testing.expectEqual(@as(u32, 0x300), alu(0x25, 0, 0, .{ true, false }, s));
    try testing.expectEqual(@as(u32, 0x6000), alu(0x36, 3, 0, .{ true, false }, s));
    try testing.expectEqual(@as(u32, 0x300), alu(0x36, 3, 0, .{ true, true }, s));
}

test "the leading bits of 0: 24 signed and unsigned (667, 971)" {
    try testing.expectEqual(@as(u32, 24), alu(0x1C, 5, 0, .{ true, true }, .{ 0, 0 }));
    try testing.expectEqual(@as(u32, 24), alu(0x19, 5, 0, .{ true, true }, .{ 0, 0 }));
}

test "0x30 to 0x35 shift while m's function of the two predicates is false (2180, kit 775)" {
    // m 0 to 7 under the predicates 00, 01, 10 and 11: a 1 where the chip shifted.
    const shifted = [_][8]u1{ .{ 1, 0, 1, 1, 1, 0, 0, 0 }, .{ 0, 1, 0, 1, 0, 0, 1, 1 }, .{ 1, 1, 0, 1, 0, 0, 1, 0 }, .{ 0, 0, 1, 0, 0, 1, 1, 1 } };
    for (shifted, 0..) |ms, k| for (ms, 0..) |on, m| {
        const p = [2]bool{ k & 2 != 0, k & 1 != 0 };
        try testing.expectEqual(@as(u32, if (on == 1) 0x400 else 0x100), alu(0x30, @intCast(m), 2, p, .{ 3, 0x100 }));
        try testing.expectEqual(@as(u32, if (on == 1) 0x40 else 0x100), alu(0x34, @intCast(m), 2, p, .{ 3, 0x100 }));
    };
}
