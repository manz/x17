//! What each bundle leaves on the A0 bus for an X address through A0 in the next one (2206 to 2211).

const std = @import("std");

const agu = @import("agu.zig");
const State = @import("state.zig").State;
const x00 = @import("x00.zig");

/// One address slot's inputs: its function, A register and R register, and the R that wraps its sum, null where that is OPEN.
const Sum = struct { fn_op: u32, a: u32, r: u32, wrap: ?u32 };

fn bits(w: u32, comptime hi: u5, comptime lo: u5) u32 {
    return (w >> lo) & ((@as(u32, 1) << (hi - lo + 1)) - 1);
}

/// What `bundle` leaves there, read before it writes anything; null where it is OPEN.  lda, ldy, stx and 0x12's A AGU put their
/// own word on it as they run.
pub fn left(state: *const State, bundle: []const u32) ?u32 {
    if (carriesField(bundle)) return bits(bundle[0], 20, 5);
    const sum = sumOf(bundle) orelse return null;
    return valueOf(state, bundle, sum);
}

/// The words measured to leave h[20:5], a number there or not (2207, 2209).
fn carriesField(bundle: []const u32) bool {
    const head = bundle[0];
    const class = bundle[bundle.len - 1] >> 29;
    return switch (@as(u5, @truncate(head))) {
        0x05, 0x08, 0x0D, 0x0F, 0x12 => true,
        0x06 => bits(head, 25, 21) == 0, // with an A of its own it is lda's (2208), or OPEN beside an e
        0x0B => head >> 30 == 3, // ldi
        0x16 => bundle.len == 3 and (class == 3 or class == 5),
        0x17 => bundle.len == 3 and class == 0,
        0x18 => bundle.len == 4 and (class == 1 or class == 4),
        else => false,
    };
}

/// The words whose address slot puts its sum there, whether an A takes it or not (2209, kits 837 and 838).
fn sumOf(bundle: []const u32) ?Sum {
    const w = bundle;
    const class = w[w.len - 1] >> 29;
    return switch (@as(u5, @truncate(w[0]))) {
        0x00 => if (w.len == 7 and (class == 0 or class == 3 or class == 5)) .{ .fn_op = bits(w[2], 31, 27), .a = bits(w[3], 9, 5), .r = bits(w[4], 27, 24), .wrap = bits(w[3], 28, 25) } else null,
        0x02 => if (w.len == 6 and class <= 1) .{ .fn_op = bits(w[2], 26, 22), .a = bits(w[3], 4, 0), .r = bits(w[5], 25, 22), .wrap = bits(w[3], 18, 15) } else null,
        0x16 => if (w.len == 3 and class == 2) xsSum(w, bits(w[2], 10, 6), known0(bits(w[2], 5, 2))) else null,
        0x17 => if (w.len == 3 and class == 4) xsSum(w, bits(w[2], 24, 20), 0) else null,
        0x18 => if (w.len == 4) x18Sum(w[2], w[3]) else null,
        else => null,
    };
}

/// 0x16's and 0x17's: A<w1[29:25]> and R<{w2[1:0], w1[31:30]}>.
fn xsSum(w: []const u32, fn_op: u32, wrap: ?u32) Sum {
    return .{ .fn_op = fn_op, .a = bits(w[1], 29, 25), .r = bits(w[2], 1, 0) << 2 | w[1] >> 30, .wrap = wrap };
}

/// These wrap fields were 0 in kit 840; what another R there does to the bus is OPEN.
fn known0(k: u32) ?u32 {
    return if (k == 0) 0 else null;
}

/// Classes 000, 011 with w3[3], and 111, whose R is another field (2210).
fn x18Sum(w2: u32, w3: u32) ?Sum {
    const class = w3 >> 29;
    if (class != 0 and class != 7 and !(class == 3 and bits(w3, 3, 3) == 1)) return null;
    return .{
        .fn_op = bits(w3, 24, 20),
        .a = bits(w3, 19, 15),
        .r = if (class == 7) bits(w2, 26, 23) else bits(w3, 14, 11),
        .wrap = if (class == 7) 0 else known0(bits(w2, 27, 24)),
    };
}

/// Fn 16 leaves A >> 1 there, A on 0x16 and 0x17 (2209, kits 839 and 840); the A register it writes gets A.
fn valueOf(state: *const State, bundle: []const u32, sum: Sum) ?u32 {
    const unit = bundle[0] & 0x1F;
    const a = state.readA(sum.a);
    const r = state.r[sum.r];
    if (sum.fn_op == 16 and unit != 0x16 and unit != 0x17) return a >> 1;
    const v = if (unit == 0) x00.addressSum(bundle, a, r) else agu.aguXrEval(sum.fn_op, a, r);
    if (!agu.aguWraps(sum.fn_op)) return v;
    return agu.wrapOnce(state, v, sum.wrap orelse return null);
}

test "a word leaves its address slot's sum or its h[20:5] on the A0 bus (2209, kits 837 and 838)" {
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
