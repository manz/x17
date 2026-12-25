//! Low5 0x19 as a loop's end: an X store, an A step and the head's ALU beside a jump on p (facts 1908, 1909).

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguXrEval = agu_zig.aguXrEval;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const roundShr = num_zig.roundShr;
const sx24 = num_zig.sx24;

const run_zig = @import("run.zig");
const yAddrE = run_zig.yAddrE;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

fn jumpOnP(state: *State, bundle: []const u32, offset: i32) void {
    const p = (bundle[3] & 7) << 1 | bundle[2] >> 31;
    if (state.p[p] != 0) state.pending_jmp_offset = offset;
}

/// 1909 (kit 658): 00000019 ffc8a000 88040003 b2244c03 takes s1 <- Y:[e9] << 8 and s2 <- the rounded s1 * s2 / 2^23
/// (INFERRED: the row's product is 0), and jumps to q + {w2[1:0], w1[31:18]} on p7.
pub fn execX19MulJump(state: *State, bundle: []const u32) RunError!bool {
    if (!num_zig.wordsEq(bundle, &.{ 0x00000019, 0xFFC8A000, 0x88040003, 0xB2244C03 })) return false;
    const y = (state.getY(try yAddrE(state, 9)) orelse 0) & 0xFFFF;
    const product = roundShr(@as(i64, sx24(state.s[1])) * sx24(state.s[2]), 23);
    state.s[2] = @as(u32, @truncate(@as(u64, @bitCast(@min(product, 0x7FFFFF))))) & M24;
    state.s[1] = y << 8;
    jumpOnP(state, bundle, @as(i16, @bitCast(@as(u16, @truncate(bundle[2] << 14 | bundle[1] >> 18)))));
    return true;
}

test "x19's loop end stores, steps and jumps by its fields (1908, kit 658)" {
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[7] = p;
        state.s[1] = 0x123;
        state.setA(4, 0x240);
        try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x3FE80001, 0x80C80000, 0xC0020003 });
        try testing.expectEqual(@as(?u32, 0x123), state.getX(0x240));
        try testing.expectEqual(@as(u32, 0x241), state.readA(4));
        try testing.expectEqual(if (p == 1) @as(?i32, -6) else null, state.pending_jmp_offset);
    }
}

test "00000019 ffc8a000 .. multiplies, loads Y << 8 and jumps back 14 on p7 (1909, kit 658)" {
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[7] = p;
        state.s[1] = 0xC00000;
        state.s[2] = 0x100;
        state.e[9] = 0x1090;
        try state.putY(testing.allocator, 0x1090, 0x0A09);
        try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xFFC8A000, 0x88040003, 0xB2244C03 });
        try testing.expectEqual(@as(u32, 0x0A0900), state.s[1]);
        try testing.expectEqual(@as(u32, 0xFFFF80), state.s[2]);
        try testing.expectEqual(if (p == 1) @as(?i32, -14) else null, state.pending_jmp_offset);
    }
}
