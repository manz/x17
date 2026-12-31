//! An ALU slot's flag, the same in every unit (1953): whole over every code, m and # on four pairs of operands (2183, kits
//! 782 and 783).  Three kinds: plog's function # of the slot's two predicates, ptst's relation # of the value against 0, and
//! for the other codes whether the value fits the signed 24-bit range before it is cut or saturated.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const Operands = alu_zig.Operands;
const low25 = alu_zig.low25;
const signed25 = alu_zig.signed25;

const flags_zig = @import("flags.zig");
const plog = flags_zig.plog;
const ptstRel = flags_zig.ptstRel;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

/// null for the stream's codes, 0x20 to 0x22.
pub fn aluFlag(code: u32, m: u32, n: u32, s: [2]u32, p: [2]bool) ?bool {
    const o: Operands = .{ .a = s[0] & M24, .b = s[1] & M24, .m = @truncate(m) };
    return switch (code) {
        0x0E, 0x0F, 0x1F, 0x2A, 0x2B => plog(n, p[0], p[1]),
        0x0B, 0x0C, 0x0D, 0x1D, 0x1E, 0x26, 0x27 => relation(o, code, n),
        0x20...0x22 => null,
        0x3F => flag3F(o, n, p[1]),
        else => fits(exact(o, code, n, p)),
    };
}

fn fits(v: i64) bool {
    return v >= -0x800000 and v <= 0x7FFFFF;
}

/// ptst's relation, but 13 tells b's sign (2097) and 15 whether the value fits.  # 6 to 11 take 0x0B's sum wrapped to 24 bits and
/// 0x0D's as 25 unsigned bits, which its other # read as signed (2044, 2097).
fn relation(o: Operands, code: u32, n: u32) bool {
    if (n == 13) return sx24(o.b) >= 0;
    const v: i64 = switch (code) {
        0x0B, 0x0C => o.sum(true),
        0x0D => signed25(o.sum(false)),
        0x1D, 0x1E => o.logic(code == 0x1D),
        else => o.pick(code == 0x26),
    };
    if (n == 15) return fits(v);
    if (n < 6 or n > 11) return ptstRel(n, @intCast(v));
    return ptstRel(n, @intCast(switch (code) {
        0x0B => sx24(@as(u32, @truncate(@as(u64, @bitCast(v)))) & M24),
        0x0D => low25(v),
        else => v,
    }));
}

/// The value of a code that neither compares nor asks plog, whole; 0 for those that always fit.
fn exact(o: Operands, code: u32, n: u32, p: [2]bool) i64 {
    const adds = !plog(n, p[0], p[1]);
    return switch (code) {
        0x00, 0x01 => o.sum(true) << count(n),
        0x02 => low25(o.sum(false)) << count(n),
        0x03 => o.sum(true) >> count(n),
        0x04 => alu_zig.right(o.sum(true), n, true),
        0x05 => if (n == 0) signed25(o.sum(false)) else low25(o.sum(false)) >> count(n),
        0x08 => small08(o, n),
        0x06, 0x07, 0x1A, 0x1B, 0x2E, 0x2F => alu_zig.small(o, code, n, false),
        0x10...0x15 => o.steered(@truncate((code - 0x10) >> 1), adds),
        0x16, 0x17 => o.logic(code == 0x16) << count(n),
        0x19 => o.logic(false) >> count(n),
        0x23, 0x24 => if (adds) o.sum(true) else 0,
        0x2C => o.pick(true) << count(n),
        0x30...0x32, 0x35 => ofB(o, code, if (plog(o.m, p[0], p[1])) 0 else n),
        0x36...0x38 => turned(o, code, adds),
        0x3B => switch (o.m) {
            4 => (o.b & 0xFF) << 16,
            6, 7 => o.a,
            else => 0,
        },
        0x3D => o.sum(n & 1 == 1),
        0x3E => alu_zig.shift3E(o, n, false),
        else => 0,
    };
}

/// Code 8's 25 bits, signed while the shift moves nothing (2200, kit 819), as code 5's are under # 0.
fn small08(o: Operands, n: u32) i64 {
    const v = alu_zig.small(o, 0x08, n, false);
    return if (v == alu_zig.smallWord(o, 0x08, n)) signed25(v) else v;
}

fn count(n: u32) u6 {
    return @intCast(n);
}

fn ofB(o: Operands, code: u32, n: u32) i64 {
    const v = o.low(code < 0x32);
    return if (code == 0x35) v >> count(n) else v << count(n);
}

/// b shifted by a as alu's turns does; m 6 and 7, which turn it round there, count as shifts left and right.
fn turned(o: Operands, code: u32, adds: bool) i64 {
    const b = o.low(code != 0x38);
    const way: alu_zig.Way = switch (o.m) {
        0 => return b,
        1, 6 => .left,
        2, 7 => .right,
        3 => if (adds) .left else return b,
        4 => if (adds) .right else return b,
        5 => if (adds) .right else .left,
    };
    return alu_zig.turning(b, way, o.a, false);
}

/// 0x3F: with #[1] clear whether the sum is 0 or more, whatever the shift; else whether it fits once shifted, # 2 and 3 not at all.
fn flag3F(o: Operands, n: u32, p: bool) bool {
    const signed = n & 1 == 1;
    const v = o.sum(signed) + alu_zig.more3F(o, p);
    if (n & 2 == 0) return (if (signed) v else signed25(v)) >= 0;
    if (n < 4) return fits(v);
    return fits(alu_zig.fixed(v, if (n & 8 != 0) .right else .left, o.a));
}

test "an ALU slot's flag under every #, read from the chip (2183, kits 782 and 783)" {
    const Case = struct { a: u32, b: u32, p: bool = true, code: u32, m: u32, want: []const u8 };
    for ([_]Case{
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x00, .m = 0, .want = "1111100000000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x00, .m = 4, .want = "1110000000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x01, .m = 0, .want = "1111100000000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x01, .m = 3, .want = "1110000000000000" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x02, .m = 5, .want = "1110000000000000" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x02, .m = 2, .want = "1100000000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x03, .m = 1, .want = "0111111111111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x03, .m = 2, .want = "1111111111111111" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x04, .m = 0, .want = "0111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x04, .m = 7, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x05, .m = 6, .want = "0011111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x05, .m = 1, .want = "0111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x06, .m = 0, .want = "0000000011111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x06, .m = 1, .want = "1111111100000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x07, .m = 4, .want = "1111111100000000" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x07, .m = 5, .want = "0000000011111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x08, .m = 6, .want = "1111111100000000" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x08, .m = 1, .want = "0000000011111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x09, .m = 5, .want = "1111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x0A, .m = 5, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x0B, .m = 0, .want = "1010101010101001" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x0B, .m = 6, .want = "0101100101100011" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x0B, .m = 6, .want = "1010101010100101" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x0C, .m = 5, .want = "1010101010101100" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x0C, .m = 6, .want = "1010101010100101" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x0D, .m = 6, .want = "1010100101100101" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x0D, .m = 3, .want = "0101100101101010" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x0D, .m = 5, .want = "1010100101101001" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x0E, .m = 2, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x0E, .m = 4, .want = "0010110110111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x0F, .m = 6, .want = "0010110110111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x0F, .m = 5, .want = "1101100010111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x10, .m = 0, .want = "0010011101000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x10, .m = 1, .want = "1101100010111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x11, .m = 5, .want = "1101100010111111" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x11, .m = 5, .want = "0010011101000000" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x12, .m = 1, .want = "0010011101000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x12, .m = 5, .want = "1101100010111111" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x13, .m = 0, .want = "1101100010111111" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x13, .m = 5, .want = "0010011101000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x14, .m = 1, .want = "1111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x15, .m = 1, .want = "0000000000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x15, .m = 0, .want = "1111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x16, .m = 3, .want = "1111110000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x16, .m = 1, .want = "1111000000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x17, .m = 3, .want = "1111110000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x17, .m = 1, .want = "1111000000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x18, .m = 5, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x19, .m = 4, .want = "0111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x19, .m = 4, .want = "1111111111111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x1A, .m = 4, .want = "1111111100000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x1A, .m = 0, .want = "0000000011111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x1B, .m = 0, .want = "1111111100000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x1B, .m = 0, .want = "0000000011111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x1C, .m = 1, .want = "1111111111111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x1D, .m = 1, .want = "1010101010100101" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x1D, .m = 0, .want = "1010101010101001" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x1E, .m = 6, .want = "0101100101100011" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x1E, .m = 1, .want = "0101100101100110" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x1F, .m = 6, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x1F, .m = 2, .want = "0010110110111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x23, .m = 5, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x23, .m = 2, .want = "1111111111111111" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x24, .m = 0, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x24, .m = 2, .want = "1111111111111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x25, .m = 3, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x26, .m = 7, .want = "0101100101100011" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x26, .m = 4, .want = "1010101010100101" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x27, .m = 3, .want = "0101100101100011" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x27, .m = 7, .want = "0101100101100110" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x28, .m = 1, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x29, .m = 2, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x2A, .m = 7, .want = "0010110110111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x2A, .m = 3, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x2B, .m = 1, .want = "0010110110111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x2B, .m = 3, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x2C, .m = 4, .want = "1110000000000000" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x2C, .m = 6, .want = "1100000000000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x2D, .m = 2, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x2E, .m = 3, .want = "1111111100000000" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x2E, .m = 4, .want = "0000000011111111" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x2F, .m = 5, .want = "1111111100000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x2F, .m = 5, .want = "0000000011111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x30, .m = 7, .want = "1110000000000000" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x30, .m = 6, .want = "1100000000000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x31, .m = 0, .want = "1110000000000000" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x31, .m = 5, .want = "1100000000000000" },
        .{ .a = 0x46E9D3, .b = 0x2B7D19, .code = 0x32, .m = 5, .want = "1100000000000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x32, .m = 2, .want = "1000000000000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x33, .m = 0, .want = "1111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x34, .m = 2, .want = "1111111111111111" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x35, .m = 2, .want = "0111111111111111" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x35, .m = 0, .want = "0000000000000000" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x36, .m = 5, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x36, .m = 5, .want = "1101001001000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x37, .m = 5, .want = "0010011101000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x37, .m = 3, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x38, .m = 5, .want = "0010011101000000" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x38, .m = 5, .want = "1101001001000000" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x38, .m = 4, .want = "1101100010111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x39, .m = 5, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3A, .m = 0, .want = "1111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x3B, .m = 3, .want = "1111111111111111" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x3C, .m = 5, .want = "1111111111111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x3D, .m = 5, .want = "1010101010101010" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x3D, .m = 7, .want = "0101010101010101" },
        .{ .a = 0x000005, .b = 0xE90A37, .code = 0x3E, .m = 0, .want = "1111111100000000" },
        .{ .a = 0x8F5DA1, .b = 0xB2370F, .code = 0x3E, .m = 1, .want = "0000000011111111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x3F, .m = 0, .want = "1001100010111011" },
        .{ .a = 0x000005, .b = 0xE90A37, .p = false, .code = 0x3F, .m = 6, .want = "0101010001110111" },
        .{ .a = 0xB2370F, .b = 0x46E9D3, .code = 0x3F, .m = 1, .want = "0110010001110111" },
    }) |c| for (c.want, 0..) |want, n| {
        try testing.expectEqual(@as(?bool, want == '1'), aluFlag(c.code, c.m, @intCast(n), .{ c.a, c.b }, .{ true, c.p }));
    };
}
