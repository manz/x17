//! Low5 0x15.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const alu05Base = alu_zig.alu05Base;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;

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
    if (dest_p != 0 and !and_op and !one_op and !or_op) return RunError.UnknownForm;
    const p_and: u8 = if (one_op) 1 else if (or_op) state.p[p_idx] | state.p[p_b] else state.p[p_idx] & state.p[p_b];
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
    const code: u32 = (head >> 5) & 0x3F;
    const a_s: u32 = (head >> 11) & 0xF;
    const dest_s: u32 = (head >> 15) & 0xF;
    const b_s: u32 = (head >> 26) & 0xF;
    const mux: u32 = (s1 >> 22) & 0x7;
    const dest_s2: u32 = (s1 >> 7) & 0xF;
    const a_val: u32 = state.s[a_s] & M24;
    const b_val: u32 = state.s[b_s] & M24;
    const v = try alu05Base(code, a_val, b_val);
    if (dest_s != 0) state.s[dest_s] = v;
    if (mux == 0b111 and dest_s2 != 0) state.s[dest_s2] = v;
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
