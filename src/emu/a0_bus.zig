//! What each bundle leaves on the A0 bus for an X address through A0 in the next one (2206 to 2212).

const std = @import("std");

const agu = @import("agu.zig");
const State = @import("state.zig").State;

fn bits(w: u32, comptime hi: u5, comptime lo: u5) u32 {
    return (w >> lo) & ((@as(u32, 1) << (hi - lo + 1)) - 1);
}

/// What `bundle` leaves there, read before it writes anything; null where it is OPEN.  A word that writes A0 leaves what it sends
/// there, any other its address slot's sum, and an idle slot, fn 0 of A0, leaves 1 (2212).  ldy, stx and 0x12's A AGU put their
/// own word on it as they run.
pub fn left(state: *const State, bundle: []const u32) ?u32 {
    const head = bundle[0];
    const field = bits(head, 20, 5);
    const class = bundle[bundle.len - 1] >> 29;
    return switch (@as(u5, @truncate(head))) {
        0x05, 0x08, 0x0D, 0x0F, 0x12 => field,
        0x06 => if (bits(head, 25, 21) == 0) field else 1,
        0x0B => if (head >> 30 == 3) field else null, // ldi
        0x10 => if (bundle.len == 2 and class == 7) field else null,
        0x00 => if (bundle.len == 7) of00(state, bundle, class) else null,
        0x02 => if (bundle.len == 6) of02(state, bundle, class) else null,
        0x16 => if (bundle.len == 3) of16(state, bundle, class) else null,
        0x17 => if (bundle.len == 3) of17(state, bundle, class) else null,
        0x18 => if (bundle.len == 4) of18(state, bundle, class) else null,
        else => null,
    };
}

/// An address slot: its function, A and R registers, the R that wraps its sum (null where that is OPEN), whether the word writes A0,
/// and whether it is 0x00's with w5[0] (2211).
const Slot = struct {
    fn_op: u32,
    a: u32,
    r: u32,
    wrap: ?u32,
    to_a0: bool,
    second: bool = false,

    /// Fn 16's raw sum is A >> 1, but A is what the register gets.
    fn sum(slot: Slot, state: *const State) ?u32 {
        const a = state.readA(slot.a);
        if (slot.fn_op == 16) return if (slot.to_a0) a else a >> 1;
        const r = state.r[slot.r];
        const v = if (slot.second) agu.agu3Eval(slot.fn_op, a, r, 0) else agu.aguXrEval(slot.fn_op, a, r);
        return if (agu.aguWraps(slot.fn_op)) agu.wrapOnce(state, v, slot.wrap orelse return null) else v;
    }
};

/// Classes 000, 011 and 101 measured.  What D sends to A0 is OPEN.
fn of00(state: *const State, w: []const u32, class: u32) ?u32 {
    if (class != 0 and class != 3 and class != 5) return null;
    const to_a0 = bits(w[3], 24, 20) == 0;
    if (to_a0 and bits(w[4], 21, 21) == 1) return null;
    const slot: Slot = .{ .fn_op = bits(w[2], 31, 27), .a = bits(w[3], 9, 5), .r = bits(w[4], 27, 24), .wrap = bits(w[3], 28, 25), .to_a0 = to_a0, .second = w[5] & 1 == 1 };
    return slot.sum(state);
}

/// Classes 000 and 001 measured.  What the Y latch sends to A0 is OPEN.
fn of02(state: *const State, w: []const u32, class: u32) ?u32 {
    const to_a0 = bits(w[2], 21, 17) == 0;
    if (class > 1 or (to_a0 and bits(w[5], 18, 18) == 1)) return null;
    const slot: Slot = .{ .fn_op = bits(w[2], 26, 22), .a = bits(w[3], 4, 0), .r = bits(w[5], 25, 22), .wrap = bits(w[3], 18, 15), .to_a0 = to_a0 };
    return slot.sum(state);
}

/// Whether A<{w1[3:0], h[31]}> is A0, where 0x16, 0x17 class 110 and 0x18 name the A they write.
fn namesA0(w: []const u32) bool {
    return bits(w[1], 3, 0) == 0 and w[0] >> 31 == 0;
}

/// These wrap fields were 0 in kit 840; what another R there does to the bus is OPEN.
fn known0(k: u32) ?u32 {
    return if (k == 0) 0 else null;
}

fn of16(state: *const State, w: []const u32, class: u32) ?u32 {
    const field = bits(w[0], 20, 5);
    const slot: Slot = .{ .fn_op = bits(w[2], 10, 6), .a = bits(w[1], 29, 25), .r = bits(w[2], 1, 0) << 2 | w[1] >> 30, .wrap = known0(bits(w[2], 5, 2)), .to_a0 = namesA0(w) };
    return switch (class) {
        2 => slot.sum(state),
        3, 5 => field,
        6 => if (!namesA0(w)) 1 else if (bits(w[1], 14, 13) == 0) field else null,
        7 => if (!namesA0(w)) 1 else if (bits(w[2], 17, 17) == 1) field else null,
        else => null,
    };
}

fn of17(state: *const State, w: []const u32, class: u32) ?u32 {
    const fn_op = bits(w[2], 24, 20);
    const beside: Slot = .{ .fn_op = fn_op, .a = bits(w[1], 29, 25), .r = bits(w[2], 1, 0) << 2 | w[1] >> 30, .wrap = 0, .to_a0 = bits(w[0], 29, 25) == 0 };
    const own: Slot = .{ .fn_op = fn_op, .a = bits(w[0], 30, 26), .r = bits(w[1], 21, 18), .wrap = known0(bits(w[2], 5, 2)), .to_a0 = namesA0(w) };
    return switch (class) {
        0 => bits(w[0], 20, 5),
        4 => beside.sum(state),
        6 => own.sum(state),
        else => null,
    };
}

/// Classes 110 and 111 take R<w2[26:23]> (2210, 2212), the others R<w3[14:11]>.
fn of18(state: *const State, w: []const u32, class: u32) ?u32 {
    const field = bits(w[0], 20, 5);
    const w3 = w[3];
    const to_a0 = namesA0(w);
    const slot: Slot = .{
        .fn_op = bits(w3, 24, 20),
        .a = bits(w3, 19, 15),
        .r = if (class >= 6) bits(w[2], 26, 23) else bits(w3, 14, 11),
        .wrap = if (class >= 5) 0 else known0(bits(w[2], 27, 24)),
        .to_a0 = to_a0,
    };
    return switch (class) {
        0 => if (to_a0 and bits(w[2], 30, 30) == 1) field else slot.sum(state),
        1, 4 => field,
        3 => if (!to_a0) slot.sum(state) else if (bits(w3, 3, 3) == 1) field else null,
        5 => slot.sum(state),
        6 => if (to_a0) field else slot.sum(state),
        7 => if (to_a0 and bits(w[2], 23, 23) == 1) field else slot.sum(state),
        else => null,
    };
}

test "a word leaves its address slot's sum or its h[20:5] on the A0 bus (2209 to 2212, kits 837 to 842)" {
    var state = State{};
    defer state.deinit(std.testing.allocator);
    for (1..16) |i| {
        const k: u32 = @intCast(i);
        state.setA(k, 0x200 + 0x10 * k);
        state.r[k] = 0x20 + k;
    }
    for ([_]struct { w: []const u32, want: ?u32 }{
        .{ .w = &.{ 0x040003E0, 0x00032800, 0x18004008, 0x200000C0, 0x09010000, 0xEC000001, 0xB700280C }, .want = 0x237 },
        .{ .w = &.{ 0x00000162, 0x0000A210, 0x00806890, 0x10000003, 0x44882810, 0x01404A58 }, .want = 0x255 },
        .{ .w = &.{ 0x00000002, 0x00000020, 0x048E0000, 0x48300003, 0x00001010, 0x31461000 }, .want = 0x26 },
        .{ .w = &.{ 0x00000502, 0x00000010, 0x008A0000, 0x00002063, 0x04022848, 0x81424350 }, .want = null }, // class 100: OPEN
        .{ .w = &.{ 0x1D200016, 0x4C74A8A0, 0x4A0000C2 }, .want = 0x237 },
        .{ .w = &.{ 0x1E000016, 0xC0040330, 0x4A040600 }, .want = 0x23 }, // fn 24
        .{ .w = &.{ 0x20008456, 0x4C007580, 0x600020C2 }, .want = 0x422 },
        .{ .w = &.{ 0x001801D6, 0x4602A280, 0xA0A60001 }, .want = 0xC00E },
        .{ .w = &.{ 0x60003837, 0x4C390504, 0x06302402 }, .want = 0x1C1 },
        .{ .w = &.{ 0x014480F7, 0x460E8200, 0x8E240339 }, .want = 0x255 },
        .{ .w = &.{ 0x1C000018, 0x40000731, 0x00028004, 0x01634980 }, .want = 0x29 },
        .{ .w = &.{ 0x18DFB2B8, 0x05F83022, 0x00000A00, 0x2C01A858 }, .want = 0xFD95 },
        .{ .w = &.{ 0x1AE41238, 0x00010001, 0x000042DC, 0x6033480D }, .want = 0x237 },
        .{ .w = &.{ 0x1AA00018, 0x00010000, 0x000082E8, 0x60334805 }, .want = null },
        .{ .w = &.{ 0x1AA02478, 0x00010000, 0x000082E8, 0x60334809 }, .want = 0x123 }, // to A0
        .{ .w = &.{ 0x1AA02478, 0x00010003, 0x000082E8, 0x60334801 }, .want = 0x237 }, // to A6
        .{ .w = &.{ 0x1A002478, 0xE0008080, 0x07004A38, 0xC021AC19 }, .want = 0x123 },
        .{ .w = &.{ 0x1A002478, 0xE0008081, 0x07004A38, 0xC021AC19 }, .want = 0x25E }, // R14
        .{ .w = &.{ 0x46A00018, 0x4001EA61, 0xA0000008, 0xA1634850 }, .want = 0x29 },
        .{ .w = &.{ 0x18B90977, 0x00242022, 0xC4300000 }, .want = 0x237 },
        .{ .w = &.{ 0x0CB90977, 0x00142022, 0xC5000000 }, .want = 0x118 },
        .{ .w = &.{ 0x00002476, 0x46540000, 0xC0110029 }, .want = 0x123 },
        .{ .w = &.{ 0x00002476, 0x46540003, 0xC0110029 }, .want = 1 },
        .{ .w = &.{ 0x06C02476, 0x46052500, 0xEAE60021 }, .want = 0x123 },
        .{ .w = &.{ 0x06C02476, 0x46052503, 0xEAE40021 }, .want = 1 },
        .{ .w = &.{0x48C02466}, .want = 1 }, // lde e2, A6
        .{ .w = &.{ 0x01802470, 0xE2420084 }, .want = 0x123 },
        .{ .w = &.{ 0x1E000018, 0x04248223, 0x32173000, 0xE4130040 }, .want = 0x25F },
        .{ .w = &.{ 0x1E000018, 0x04248223, 0x32173000, 0xE421A840 }, .want = 0x254 }, // 2210: R4, by w2[26:23]
        .{ .w = &.{ 0x1E002478, 0x04248203, 0x30973000, 0xE4230040 }, .want = 0x281 }, // R1, though A6 gets #0x123
        .{ .w = &.{ 0x040003E0, 0x00032800, 0xC0004008, 0x20600060, 0x05010000, 0xEC000001, 0xB700280C }, .want = 0x20B }, // 2211
        .{ .w = &.{ 0x040003E0, 0x00032800, 0xC0004008, 0x20600060, 0x050E0000, 0xEC000100, 0xB700280C }, .want = 0x25 },
        .{ .w = &.{ 0x00000002, 0x00000020, 0x040E0000, 0x48300003, 0x00001010, 0x31421000 }, .want = 0x118 }, // fn 16
        .{ .w = &.{ 0x1D200016, 0x4674A8A0, 0x4A000401 }, .want = 0x230 },
        .{ .w = &.{ 0x1D200016, 0x4674A8A0, 0x4A000205 }, .want = null }, // a wrap R not measured
    }) |c| try std.testing.expectEqual(c.want, left(&state, c.w));
}
