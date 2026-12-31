//! The ALU slot's other result, which a slot's mux 7 takes on 0x02 and 0x18 class 000 (2169, 2195; kits 751 to 753 and 799).
//! A shift moves the word through 48 bits: the ALU's result is one half, and this is the other, the bits shifted out.

const std = @import("std");
const testing = std.testing;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

const alu_zig = @import("alu.zig");
const plog = @import("flags.zig").plog;
const Slot = @import("alu_slot.zig").Slot;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// Null while the stream has too few bits.
pub fn otherHalf(k: Slot, state: *State) RunError!?u32 {
    return switch (k.code) {
        0, 2, 3, 5 => shiftedOut(k.code, k.n, sum(k)),
        0x30, 0x32, 0x33, 0x35 => switch (k.m) {
            2, 5, 6, 7 => shiftedOut(k.code - 0x30, k.n, .{ .signed = sx24(k.s[1]), .bits = k.s[1] & M24 }),
            else => k.value(state),
        },
        0x06, 0x08, 0x2E, 0x2F => back(alu_zig.smallWord(operands(k), k.code, k.n), if (k.n & 8 != 0) .left else .right, k.s[0]),
        0x36, 0x38 => back(
            operands(k).low(k.code == 0x36),
            alu_zig.turnWay(k.m, !plog(k.n, k.p[0], k.p[1])) orelse return k.value(state),
            k.s[0],
        ),
        // These shift something else than their result, which is the word as it was.
        0x16...0x19 => {
            var whole = k;
            whole.n = 0;
            return whole.value(state);
        },
        0x1A, 0x1B => @as(u32, @truncate(@as(u64, @bitCast(alu_zig.smallWord(operands(k), k.code, k.n))))) & M24,
        // The stream's bits go through the slot, and this is the adder beside them.
        0x20, 0x21, 0x22 => if (try k.value(state) == null) null else besideStream(k),
        0x39 => try byRegister(k),
        0x3A => ofB(k),
        0x3B => floatTop(k),
        0x3C => pickOf3C(k),
        0x3F => if (k.n < 4 or k.n & 2 != 0) k.value(state) else back(
            if (k.n & 1 == 1) sum(k).signed else sum(k).bits,
            if (k.n & 8 != 0) .right else .left,
            @min(k.s[0] & M24, 25),
        ),
        else => k.value(state),
    };
}

/// The half beside the stream's bits: b + # + 1 with code 0x20, else a + b.
pub fn besideStream(k: Slot) u32 {
    return (k.s[1] +% if (k.code == 0x20) k.n +% 1 else k.s[0]) & M24;
}

fn operands(k: Slot) alu_zig.Operands {
    return .{ .a = k.s[0] & M24, .b = k.s[1] & M24, .m = @truncate(k.m) };
}

/// What leaves a shift by the register a, signed: v shifted the other way by 24 less the count, which stops at 25.
fn back(v: i64, way: alu_zig.Way, a: u32) u32 {
    const by = sx24(a);
    const k: u5 = @intCast(@min(@abs(by), 25));
    const left = (way == .left) != (by < 0);
    const wide: u64 = @bitCast(if (k == 25) (if (left) v << 1 else v >> 1) else if (left) v >> (24 - k) else v << (24 - k));
    return @truncate(wide & M24);
}

/// 0x3A: b's top # bits, at the bottom (m 0, signed 1) or in their place (2, 3), or its low # bits, there (4, signed 5) or on
/// top (6, 7).
fn ofB(k: Slot) u32 {
    const by: u5 = @intCast(24 - k.n);
    const b = k.s[1] & M24;
    const top = b >> by;
    const low = b << by & M24;
    return switch (@as(u3, @truncate(k.m))) {
        0 => top,
        1 => @as(u32, @bitCast(sx24(b) >> by)) & M24,
        2, 3 => top << by,
        4 => low >> by,
        5 => @as(u32, @bitCast(sx24(low) >> by)) & M24,
        6, 7 => low,
    };
}

/// 0x39 with a for its count, unsigned: while it shifts left, b's top bits as 0x3A gives them, all of b from 24 on.
fn byRegister(k: Slot) RunError!u32 {
    const a = k.s[0] & M24;
    if (a > 24) return k.s[1] & M24;
    // To the right only the counts past the word are measured.
    if (!plog(k.n, k.p[0], k.p[1])) return RunError.UnknownForm;
    if (a == 24) return k.s[1] & M24;
    return ofB(.{ .code = 0x3A, .m = k.m & 3, .n = a, .s = k.s, .p = k.p });
}

/// 0x3C's # picks: 0 and 1 the sum, 10 the sum saturated, 5 its sign alone, 2 and 6 b, 12 b - a and 7 that saturated, the rest 0.
fn pickOf3C(k: Slot) u32 {
    const o = operands(k);
    const less = sx24(o.b) - sx24(o.a);
    return @as(u32, @bitCast(switch (k.n) {
        0, 1 => sum(k).signed,
        5 => sum(k).signed >> 31,
        10 => held(sum(k).signed),
        2, 6 => sx24(o.b),
        7 => held(less),
        12 => less,
        else => 0,
    })) & M24;
}

fn held(v: i32) i32 {
    return std.math.clamp(v, -0x800000, 0x7FFFFF);
}

/// 0x3B packs a 32-bit float, whose low bits are the ALU's result and whose top ones are these: a NaN, an infinity, the
/// exponent's bits over a word already packed, or b as the exponent over a's mantissa.
fn floatTop(k: Slot) u32 {
    const b = k.s[1];
    return switch (@as(u3, @truncate(k.m))) {
        0 => 0x7FC0,
        1 => 0x7F80,
        4 => b >> 7 & 0xFF,
        5 => (b & 0xFF) << 7 | (k.s[0] >> 16 & 0x7F),
        else => 0,
    };
}

/// The adder's word: with its sign, and as 25 bits with the carry or borrow on top.
const Sum = struct { signed: i32, bits: u32 };

fn sum(k: Slot) Sum {
    const a = k.s[0] & M24;
    const b = k.s[1] & M24;
    const x = sx24(a);
    const y = sx24(b);
    const s: Sum = switch (@as(u3, @truncate(k.m))) {
        0 => .{ .signed = x + y, .bits = a + b },
        1 => .{ .signed = y - x, .bits = b -% a },
        2 => .{ .signed = y, .bits = b },
        3 => .{ .signed = y + 1, .bits = b + 1 },
        4 => .{ .signed = y - 1, .bits = b -% 1 },
        5 => .{ .signed = x - y, .bits = a -% b },
        6 => .{ .signed = -y, .bits = 0 -% b },
        7 => if (y < 0) .{ .signed = -y, .bits = 0 -% b } else .{ .signed = y, .bits = b },
    };
    return .{ .signed = s.signed, .bits = s.bits & 0x1FF_FFFF };
}

/// What a shift by # moves out: left, signed (0) or with the carry (2); right (3 and 5).
fn shiftedOut(code: u32, n: u32, s: Sum) u32 {
    const by: u5 = @intCast(24 - n);
    return switch (code) {
        0 => @as(u32, @bitCast(s.signed >> by)) & M24,
        2 => s.bits >> by,
        else => @truncate(@as(u64, s.bits) << by & M24),
    };
}

fn other(code: u32, m: u32, n: u32, a: u32, b: u32) RunError!?u32 {
    var state = State{};
    return otherHalf(.{ .code = code, .m = m, .n = n, .s = .{ a, b }, .p = .{ true, true } }, &state);
}

test "mux 7 takes the bits a shift moves out (2169, 2195)" {
    const Row = struct { u32, u32, u32, u32, u32, u32 };
    for ([_]Row{
        .{ 0, 0, 0, 0xFEC000, 0, 0xFFFFFF },
        .{ 0, 0, 8, 0xFEC000, 0, 0xFFFFFE },
        .{ 1, 0, 0, 0xFEC000, 0, 0xFEC000 },
        .{ 2, 0, 4, 0xFEC000, 0x200000, 0x11 },
        .{ 3, 0, 15, 0x000123, 0, 0x024600 },
        .{ 0x3B, 1, 0, 0xFEC000, 0, 0x007F80 },
        // Kit 799: the sum past 24 bits, a borrow, b alone, the unshifted word.
        .{ 0, 1, 1, 0xC1E54B, 0x46E9D3, 0x000001 },
        .{ 0, 5, 1, 0xC1E54B, 0x46E9D3, 0xFFFFFE },
        .{ 2, 5, 0xC, 0x18C4E7, 0xE90A37, 0x0012FB },
        .{ 2, 6, 1, 0xC1E54B, 0x46E9D3, 0x000003 },
        .{ 2, 7, 1, 0xC1E54B, 0x46E9D3, 0 },
        .{ 5, 4, 3, 0x18C4E7, 0xE90A37, 0xC00000 },
        .{ 0x32, 2, 0xC, 0x18C4E7, 0xE90A37, 0x000E90 },
        .{ 0x33, 5, 3, 0x18C4E7, 0xE90A37, 0xE00000 },
        .{ 0x16, 0, 3, 0x18C4E7, 0xE90A37, 0xF1CED0 },
        .{ 0x39, 4, 0, 0x18C4E7, 0xE90A37, 0xE90A37 },
        // Kits 805 and 806: counts within the word, the float's top, 0x3C's picks, the adder beside the stream.
        .{ 0x06, 0, 3, 0x18C4E7, 0xE90A37, 0xF4851D },
        .{ 0x36, 5, 3, 0x000005, 0xE90A37, 0xFFFFFD },
        .{ 0x38, 1, 3, 0x000018, 0xE90A37, 0xE90A37 },
        .{ 0x3F, 0, 12, 0x000017, 0xE90A37, 0xD2149C },
        .{ 0x39, 1, 3, 0x000005, 0xE90A37, 0xFFFFFD },
        .{ 0x39, 6, 12, 0x000005, 0xE90A37, 0xE80000 },
        .{ 0x3A, 5, 12, 0x18C4E7, 0xE90A37, 0xFFFA37 },
        .{ 0x3B, 4, 0, 0x18C4E7, 0x46E9D3, 0x0000D3 },
        .{ 0x3B, 5, 0, 0xC1E54B, 0x00000C, 0x000641 },
        .{ 0x3C, 5, 5, 0xC1E54B, 0x46E9D3, 0xFFFFFF },
        .{ 0x3C, 0, 7, 0xC1E54B, 0x46E9D3, 0x7FFFFF },
    }) |r| try testing.expectEqual(@as(?u32, r[5]), try other(r[0], r[1], r[2], r[3], r[4]));
}
