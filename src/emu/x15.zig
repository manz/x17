//! Low5 0x15.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const aluWordOv = alu_zig.aluWordOv;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;

const condAlu = @import("x00.zig").condAlu;

const state_zig = @import("state.zig");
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
    const y_val: u32 = state.s[(s >> 21) & 0xF] & 0xFFFF;
    // 860: e<2*S[2:0] + head[31]> <- #head[20:5], the 845 / 851 form.
    const dest_e: u32 = ((s & 7) << 1) | (head >> 31);
    // 921: p<S[28:25]> <- p<S[6:3]> AND p<S[14:11]> under lut 001 with S[7] = 1.  911:
    // lut 101 with S[7] = 0 and both sources p0 writes 1 (p2 set measured).  Other ops refused.
    const dest_p: u32 = (s >> 25) & 0xF;
    const p_b: u32 = (s >> 11) & 0xF;
    const and_op = lut == 1 and (s >> 7) & 1 == 1;
    const one_op = lut == 5 and (s >> 7) & 1 == 0 and p_idx == 0 and p_b == 0;
    // 1029: lut 010 with S[7] = 0 is OR (p3 <- p8 | p7, all four pairs).
    const or_op = lut == 2 and (s >> 7) & 1 == 0;
    // 1116, 1946 (kit 688): lut 011 with S[7] = 1 is NOT p<S[6:3]> beside p0; lut 100 with S[7] = 1 and both p0 is 0.
    const not_op = lut == 3 and (s >> 7) & 1 == 1 and p_b == 0;
    const zero_op = lut == 4 and (s >> 7) & 1 == 1 and p_idx == 0 and p_b == 0;
    if (dest_p != 0 and !and_op and !one_op and !or_op and !not_op and !zero_op) return RunError.UnknownForm;
    const p_and: u8 = if (one_op) 1 else if (zero_op) 0 else if (not_op) 1 - state.p[p_idx] else if (or_op) state.p[p_idx] | state.p[p_b] else state.p[p_idx] & state.p[p_b];
    if (y_on) state.putY(gpa, y_addr, y_val) catch return RunError.OutOfMemory;
    if (dest_e != 0) state.e[dest_e] = (head >> 5) & 0xFFFF;
    if (dest_p != 0) state.p[dest_p] = p_and;
    if (dest_s == 0) return;
    const p_val: u8 = if (p_idx == 0) 0 else state.p[p_idx];
    const v: u32 = switch (lut) {
        1 => p_val, // identity
        0 => @as(u32, 1) ^ p_val, // not
        else => return,
    };
    state.s[dest_s] = v;
}

pub fn execX15Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const loaded = state.readX(state.readA(((s1 & 7) << 2) | (head >> 30))) orelse 0;
    const dest_s: u32 = (head >> 15) & 0xF;
    const mux: u32 = (s1 >> 22) & 0x7;
    const dest_s2: u32 = (s1 >> 7) & 0xF;
    // 1883: the whole class-05 word, m h[25:23] and # h[22:19] included.
    const v = try aluSlot(state, head, s1);
    if (dest_s != 0) state.s[dest_s] = v;
    if (mux == 0b111 and dest_s2 != 0) state.s[dest_s2] = v;
    // 1883 (kits 657, 658): S1[24:21] = 1011 loads s<S1[10:7]> <- X:[A<{S1[2:0], h[31:30]}>], the whole 24 bits.
    if ((s1 >> 21) & 0xF == 0b1011 and dest_s2 != 0) state.s[dest_s2] = loaded & M24;
    if ((s1 >> 19) & 3 == 1) countE(state, s1);
}

/// The class-05 word, condAlu's codes on cond646[h[22:19]] of p<S[6:3]> (1942).
fn aluSlot(state: *const State, h: u32, s: u32) RunError!u32 {
    const a = sx24(state.s[(h >> 11) & 0xF]);
    const b = sx24(state.s[(h >> 26) & 0xF]);
    const code = (h >> 5) & 0x3F;
    const k = (s >> 3) & 0xF;
    if (condAlu(state, code, (h >> 23) & 7, (h >> 19) & 0xF, k, a, b)) |v| return v;
    const word = if (k != 0 and (code == 0x10 or code == 0x11)) h & ~@as(u32, 0xF << 19) else h;
    return (try aluWordOv(word, a, b, true)) orelse RunError.UnknownForm;
}

/// 1883: S1[20:19] = 01 counts, e<S1[18:15]> <- e<S1[14:11]> - 1, and p<S1[28:25]> <- (that > 0, signed).
fn countE(state: *State, s1: u32) void {
    const count = (state.e[(s1 >> 11) & 0xF] -% 1) & 0xFFFF;
    const dest_e = (s1 >> 15) & 0xF;
    const dest_p = (s1 >> 25) & 0xF;
    if (dest_e != 0) state.e[dest_e] = count;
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
