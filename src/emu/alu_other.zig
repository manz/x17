//! The ALU slot's other result, which a slot's mux 7 takes on 0x02 and 0x18 class 000 (2169, 2195; kits 751 to 753 and 799).
//! A shift moves the word through 48 bits: the ALU's result is one half, and this is the other, the bits shifted out.

const std = @import("std");
const testing = std.testing;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

const Slot = @import("alu_slot.zig").Slot;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// Null while the stream has too few bits.  The codes whose rule is not known are refused.
pub fn otherHalf(k: Slot, state: *State) RunError!?u32 {
    return switch (k.code) {
        0, 2, 3, 5 => shiftedOut(k.code, k.n, sum(k)),
        0x30, 0x32, 0x33, 0x35 => switch (k.m) {
            2, 5, 6, 7 => shiftedOut(k.code - 0x30, k.n, .{ .signed = sx24(k.s[1]), .bits = k.s[1] & M24 }),
            else => k.value(state),
        },
        // These shift something else than their result, which is the word as it was.
        0x16...0x19 => {
            var whole = k;
            whole.n = 0;
            return whole.value(state);
        },
        0x39 => k.s[1] & M24,
        0x3B => switch (k.m) {
            0 => 0x007FC0,
            1 => 0x007F80,
            4, 5 => RunError.UnknownForm,
            else => k.value(state),
        },
        0x36, 0x38 => switch (k.m) {
            1, 2, 5 => RunError.UnknownForm,
            else => k.value(state),
        },
        0x06, 0x08, 0x1A, 0x1B, 0x20...0x22, 0x2E, 0x2F, 0x3A, 0x3C, 0x3F => RunError.UnknownForm,
        else => k.value(state),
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
    }) |r| try testing.expectEqual(@as(?u32, r[5]), try other(r[0], r[1], r[2], r[3], r[4]));
}

test "mux 7 is refused on the codes without a rule" {
    for ([_][2]u32{ .{ 0x06, 0 }, .{ 0x1B, 0 }, .{ 0x3C, 0 }, .{ 0x3B, 5 }, .{ 0x38, 2 } }) |k|
        try testing.expectError(RunError.UnknownForm, other(k[0], k[1], 0, 1, 2));
}
