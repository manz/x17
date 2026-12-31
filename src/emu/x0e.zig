//! Low5 0x0E: ld0e, psel and the 0x0E moves.

const std = @import("std");
const testing = std.testing;

const slot_zig = @import("alu_slot.zig");
const Slot = slot_zig.Slot;

const pReads = @import("flags.zig").pReads;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const bits = num_zig.bits;
const M24 = num_zig.M24;
const shl7 = num_zig.shl7;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;

const streamControl = @import("stream.zig").streamControl;

/// Low5 0x0E (1972; replaces 126, 152, 221, 531, 607, 608, 972 and 1668): the ALU slot, code h[30:25], m S[17:15], # S[23:20],
/// a s<S[7:4]>, b s<S[31:28]>, steered by p<S[27:24]>, into s<S[11:8]>; s<h[24:21]> by S[14:12]; A<{S[3:0], h[31]}> <- #h[20:5].
pub fn execX0E(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    const slot = Slot{
        .code = bits(h, 30, 25),
        .m = bits(sw, 17, 15),
        .n = bits(sw, 23, 20),
        .s = .{ state.s[bits(sw, 7, 4)], state.s[sw >> 28] },
        .p = .{ true, pReads(state, bits(sw, 27, 24)) },
    };
    if (bits(sw, 19, 18) == 0 and try unknownFlow(state, h, sw, slot)) return RunError.UnknownForm;
    const mux = bits(sw, 14, 12);
    const alu_dest = bits(sw, 11, 8);
    const used = alu_dest != 0 or mux == 7 or slot.code == 0x20;
    const alu = if (used) try slot.value(state) orelse return else 0;
    const s_dest = bits(h, 24, 21);
    const s_val = if (s_dest == 0) 0 else try headMux(state, slot, mux, bits(h, 20, 5), if (used) alu else null) orelse return;
    const a_dest = aDest(h, sw);
    if (slot.code == 0x22 and slot.m == 2) {
        if (alu_dest != 0) return RunError.UnknownForm;
        if (slot.n == 2) try streamControl(state, slot.s[0], slot.s[1]);
    }
    state.setS(alu_dest, alu);
    state.setS(s_dest, s_val);
    if (a_dest != 0) state.setA(a_dest, bits(h, 20, 5));
}

/// S[19:18] = 00.  With a set predicate named, immediate 0 and S[3:0] = 4 the word ran again and again (2186, kit
/// 778: 122 of 122 rows); with S[3:0] = 0 (608) or another immediate it did not.  With none named m 0
/// gave a + b where the steering says a - b (607).  Neither is understood; with S[18] = 1 both do as every slot (kit 781).
fn unknownFlow(state: *State, h: u32, sw: u32, slot: Slot) RunError!bool {
    const k = bits(sw, 27, 24);
    if (k != 0) return slot.p[1] and bits(h, 20, 5) == 0 and bits(sw, 3, 0) != 0;
    if (h >> 31 == 0 or slot.m != 0 or slot.code == 0x23 or slot.streams()) return false;
    var clear = slot;
    clear.p[1] = false;
    return try clear.value(state) != try slot.value(state);
}

/// S[14:12]: 0 the slot's flag negated, 1, 2 and 6 the immediate, signed (1255), 3 to 5 the X word << 8, << 7 (16 bits) and
/// as it is, 7 the ALU's value.
fn headMux(state: *State, slot: Slot, mux: u32, imm: u32, alu: ?u32) RunError!?u32 {
    switch (mux) {
        0 => return @intFromBool(!(try slot.anyFlag(state, alu) orelse return null)),
        1, 2, 6 => return sx16To24(imm),
        7 => return alu,
        else => {},
    }
    const xi = state.x16_xi orelse return RunError.UnknownForm;
    const d = state.readX(state.readA(xi & 0x1F)) orelse 0;
    return switch (mux) {
        3 => (d << 8) & M24,
        4 => shl7(d),
        else => d,
    };
}

test "ld0e code 0x1C: s9 <- s9 & 7, A11 <- 0x18B1 (fact 913)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 });
    try testing.expectEqual(@as(u32, 3), state.s[9]);
    try testing.expectEqual(@as(u32, 0x18B1), state.a[11]);
    // m 2 (S[15] flipped): s9 | 7.
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 ^ (1 << 15) });
    try testing.expectEqual(@as(u32, 0x927), state.s[9]);
    // S[21] flipped: i = 5.
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 ^ (1 << 21) });
    try testing.expectEqual(@as(u32, 1), state.s[9]);
}

test "ld0e code 9 m5: s9 <- 8 - s9, s3 <- 0, A15 <- 0 (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x323;
    state.s[9] = 0x923;
    state.a[15] = 0x2F0;
    try executeBundle(testing.allocator, &state, &.{ 0x9260000e, 0x9086e907 });
    try testing.expectEqual(@as(u32, 0xFFF6E5), state.s[9]);
    try testing.expectEqual(@as(u32, 0), state.s[3]);
    try testing.expectEqual(@as(u32, 0), state.a[15]);
}

test "ld0e code 3 m2: s3 <- s9 >> 3 (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0x8602688e, 0x90350307 });
    try testing.expectEqual(@as(u32, 0x124), state.s[3]);
    try testing.expectEqual(@as(u32, 0x1344), state.a[15]);
}

test "low5 0x0E takes any ALU code and either parity of A (1941, kit 688)" {
    const Want = struct { u4, u32 };
    for ([_]struct { w: [2]u32, p: u8 = 0, s: Want, a: Want = .{ 0, 0 } }{
        .{ .w = .{ 0x9C008EEE, 0x30048323 }, .s = .{ 3, 0x100 }, .a = .{ 7, 0x477 } },
        .{ .w = .{ 0x92008F4E, 0x50640B03 }, .s = .{ 11, 0x529 }, .a = .{ 7, 0x47A } },
        .{ .w = .{ 0xBE00882E, 0xB0050B51 }, .s = .{ 11, 0xF23 }, .a = .{ 3, 0x441 } },
        .{ .w = .{ 0x3E00878E, 0x00060221 }, .s = .{ 2, 0xFFFDDC }, .a = .{ 2, 0x43C } },
        // p picks the sign: p10 as it is, p3 inverted.
        .{ .w = .{ 0x2000000E, 0x5A750500 }, .s = .{ 5, 0xFFFADD } },
        .{ .w = .{ 0x2000000E, 0x5A750500 }, .p = 1, .s = .{ 5, 0x523 } },
        .{ .w = .{ 0x2800000E, 0x23048130 }, .s = .{ 1, 0xFFFF00 } },
        .{ .w = .{ 0x2800000E, 0x23048130 }, .p = 1, .s = .{ 1, 0x100 } },
        // psel with head[31] set.
        .{ .w = .{ 0xC600040E, 0x11048114 }, .s = .{ 1, 0 }, .a = .{ 9, 0x20 } },
        .{ .w = .{ 0xC600040E, 0x11048114 }, .p = 1, .s = .{ 1, 0x123 }, .a = .{ 9, 0x20 } },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| {
            state.s[k] = @intCast(0x100 * k + 0x23);
            state.p[k] = c.p;
        }
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.s[1], state.s[c.s[0]]);
        if (c.a[0] != 0) try testing.expectEqual(c.a[1], state.a[c.a[0]]);
    }
}
