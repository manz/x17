//! Low5 0x15.

const std = @import("std");
const testing = std.testing;

const flags_zig = @import("flags.zig");
const plog = flags_zig.plog;
const pReads = flags_zig.pReads;

const Slot = @import("alu_slot.zig").Slot;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

pub fn execX15Pt(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const lut: u32 = (s >> 8) & 0x7;
    const p_idx: u32 = (s >> 3) & 0xF;
    // 894: S[16:15] = 11 stores Y:[e<S[20:17]>] <- s<S[24:21]> (16 bits); either bit clear
    // removes it.  Read before the e write.
    const y_on = (s >> 15) & 3 == 3;
    const y_addr: u32 = state.e[(s >> 17) & 0xF];
    const y_val: u32 = state.s[(s >> 21) & 0xF] & M24;
    // 860: e<2*S[2:0] + head[31]> <- #head[20:5], the 845 / 851 form.
    const dest_e: u32 = ((s & 7) << 1) | (head >> 31);
    // 921, 911, 1029, 1116, 1946: p<S[28:25]> <- plog's function {S[10:8], S[7]} of a = p<S[14:11]> and b = p<S[6:3]>;
    // 3, 4, 7, 9 and 10 are measured, the others INFERRED (1961).
    const dest_p: u32 = (s >> 25) & 0xF;
    const p_a: u32 = (s >> 11) & 0xF;
    const p_v = plog((s >> 7) & 0xF, pReads(state, p_a), pReads(state, p_idx));
    if (y_on and dest_e != 0) state.sendE0(y_addr);
    if (y_on) state.putY(gpa, y_addr, try yData(state, (s >> 21) & 0xF, y_val)) catch return RunError.OutOfMemory;
    state.setE(dest_e, (head >> 5) & 0xFFFF);
    if (dest_p != 0) state.p[dest_p] = @intFromBool(p_v);
    if (dest_s == 0) return;
    const p_val: u8 = if (p_idx == 0) 0 else state.p[p_idx];
    const v: u32 = switch (lut) {
        1 => p_val, // identity
        0 => if (p_idx == 0) 0 else @as(u32, 1) ^ p_val, // not; p0 reads as set (2151, kit 745)
        // 1959 (kit 687): not p<S[14:11]>.
        4 => @as(u32, 1) ^ @as(u32, if (p_a == 0) 0 else state.p[p_a]),
        2 => 0, // 2151 (kit 745, one word)
        else => return,
    };
    state.setS(dest_s, v);
}

pub fn execX15Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const loaded = (state.readX(state.readA(((s1 & 7) << 2) | (head >> 30))) orelse 0) & M24;
    const dest_s: u32 = (head >> 15) & 0xF;
    const dest_s2: u32 = (s1 >> 7) & 0xF;
    // 1883: the whole class-05 word, m h[25:23] and # h[22:19] included.
    const v = try Slot.ofHead(state, head, s1 >> 3).value(state) orelse return;
    state.setS(dest_s, v);
    // 1883, 2083 (kits 657, 658, 717): s<S1[10:7]> by S1[24:22], D the word X:[A<{S1[2:0], h[31:30]}>].
    if (dest_s2 != 0) switch ((s1 >> 22) & 7) {
        0, 1, 2 => state.setS(dest_s2, 0),
        3 => state.setS(dest_s2, (loaded << 8) & M24),
        4 => state.setS(dest_s2, (loaded << 7) & 0xFFFF), // 16 bits as the other load muxes: INFERRED
        5 => state.setS(dest_s2, loaded),
        6 => state.setS(dest_s2, (head >> 5) & 0xFFFF),
        // 123: the ALU's result.  0x22 under m 1 gives the slot none (kit 717); its other m are INFERRED.
        else => if ((head >> 5) & 0x3F != 0x22) {
            state.setS(dest_s2, v);
        },
    };
    countE(state, s1);
}

/// 1883, 2083: e<S1[18:15]> <- e<S1[14:11]> - 1 with S1[19] set, else 0, and p<S1[28:25]> <- (that > 0, signed).
fn countE(state: *State, s1: u32) void {
    const count = if ((s1 >> 19) & 1 == 1) (state.e[(s1 >> 11) & 0xF] -% 1) & 0xFFFF else 0;
    const dest_e = (s1 >> 15) & 0xF;
    const dest_p = (s1 >> 25) & 0xF;
    if (dest_e != 0) state.setE(dest_e, count);
    if (dest_p != 0) state.p[dest_p] = @intFromBool(sx16(count) > 0);
}

test "0x15 class 101 loads an s from X and counts an e beside its ALU (1883)" {
    const e_in = 0x10E0;
    for ([_]struct { w: [2]u32, s: u4 = 0, a: u5 = 0, d: u4, c: u4, p: u4 }{
        .{ .w = .{ 0xC0000015, 0xA36F7100 }, .s = 2, .a = 3, .d = 14, .c = 14, .p = 1 },
        .{ .w = .{ 0x40000015, 0xA36EEA01 }, .s = 4, .a = 5, .d = 13, .c = 13, .p = 1 },
        .{ .w = .{ 0x00200415, 0xA4099800 }, .d = 3, .c = 3, .p = 2 },
        .{ .w = .{ 0x040091D5, 0xA0098800 }, .d = 3, .c = 1, .p = 0 },
    }) |c| for ([_]u32{ e_in, 1 }) |e| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[c.c] = e;
        state.p[c.p] = @intFromBool(e == 1);
        state.setA(c.a, 0x200);
        try state.putX(testing.allocator, 0x200, 0x0E0003);
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(e - 1, state.e[c.d]);
        if (c.p != 0) try testing.expectEqual(@intFromBool(e != 1), state.p[c.p]);
        if (c.s != 0) try testing.expectEqual(@as(u32, 0x0E0003), state.s[c.s]);
    };
}

test "0x15 class 101's ALU reads m and # (1883, kits 657, 658)" {
    // s6 = 0x623, s7 = 0x723: 1833b835 is (s7 + s6) << 6; s1 = 0x123: 05188075 is s1 >> 3.
    for ([_]struct { w: [2]u32, d: u4, want: u32 }{
        .{ .w = .{ 0x1833B835, 0xAD6C4301 }, .d = 7, .want = 0x35180 },
        .{ .w = .{ 0x05188075, 0xA40F7000 }, .d = 1, .want = 0x24 },
        .{ .w = .{ 0xC4088135, 0xA1600200 }, .d = 1, .want = 0x124 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = 0x123;
        state.s[6] = 0x623;
        state.s[7] = 0x723;
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.want, state.s[c.d]);
    }
}

test "a shifted sum saturates on 0x15 and 0x05 (1895, kit 678)" {
    for ([_][3]u32{
        .{ 0xFDE9FD, 2, 0x800000 },
        .{ 0x021000, 2, 0x7FFFFF },
        .{ 0x01FFFD, 2, 0x7FFFC0 },
        .{ 0xFE0000, 0, 0x800000 },
        .{ 0xFDFFFF, 0, 0x800000 },
        .{ 0x7FFFFF, 1, 0x7FFFFF },
    }) |c| {
        for ([_][]const u32{ &.{ 0x1833B835, 0xAD6C4301 }, &.{0x5833B825} }) |word| {
            var state = State{};
            defer state.deinit(testing.allocator);
            state.s[6] = c[0];
            state.s[7] = c[1];
            try executeBundle(testing.allocator, &state, word);
            try testing.expectEqual(c[2], state.s[7]);
        }
    }
}

test "x15pt lut 2 with S[7] = 0 ORs its p (fact 1029)" {
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 1 }, .{ 1, 0, 1 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[8] = c[0];
        state.p[7] = c[1];
        state.p[3] = 1 - c[2];
        try executeBundle(testing.allocator, &state, &.{ 0x9c0278b5, 0x26e5ba41 });
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(@as(u32, 0x13C5), state.e[3]);
    }
}

test "0x15 class 101's second s takes X, scaled X or #h[20:5], and its e counts or clears (2083, kit 717)" {
    for ([_]struct { s1: u32, s2: u32, e4: u32 = 0x880, p4: u8 = 1 }{
        .{ .s1 = 0xA9620100, .s2 = 0x0E0002, .e4 = 0, .p4 = 0 }, // S[19] clear
        .{ .s1 = 0xA97A1900, .s2 = 0x0E0002, .e4 = 0x85F }, // S[20:19] = 11 counts as 01
        .{ .s1 = 0xA0600100, .s2 = 0 },
        .{ .s1 = 0xA0C00100, .s2 = 0x200 },
        .{ .s1 = 0xA1000100, .s2 = 0x100 },
        .{ .s1 = 0xA1800100, .s2 = 0xE8A2 },
        .{ .s1 = 0xA1C00100, .s2 = 0xC1E54B },
        .{ .s1 = 0xE1600100, .s2 = 0x0E0002 }, // class 111
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[2] = 0xC1E54B;
        state.e[3] = 0x860;
        state.e[4] = 0x880;
        state.p[4] = 1;
        state.setA(2, 0x110);
        try state.putX(testing.allocator, 0x110, 0x0E0002);
        try executeBundle(testing.allocator, &state, &.{ 0x809D1455, c.s1 });
        try testing.expectEqual([3]u32{ c.s2, c.e4, c.p4 }, [3]u32{ state.s[2], state.e[4], state.p[4] });
    }
}

test "0x15 class 011 loads its e as class 001 does (2147, kits 688, 693)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000315, 0x61FEA005 });
    try testing.expectEqual(0x18, state.e[10]);
}
