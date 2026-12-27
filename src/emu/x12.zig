//! Low5 0x12: tst and the A / e steps.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const aguFlagImm = agu_zig.aguFlagImm;
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// tst (fact 84, 85, 375): p<S[28:25]> <- cond<head[25:21]>(A<head[30:26]> - #S[5:3]), the
/// difference read as 16-bit signed.  The rows over all 32 conditions were measured on 15 A
/// values with S[5:3] = 0; 1011: cond 30 (!=) against S[5:3] = 1, 4-7 is A != k (seven
/// measured words).
pub fn execTst(state: *State, bundle: []const u32) RunError!void {
    if ((bundle[1] >> 25) & 0xF == 0) return RunError.UnknownForm; // p0 write: unmeasured
    state.p[(bundle[1] >> 25) & 0xF] = @intFromBool(tstCondOf(state, bundle));
}

/// tst's condition (1974; 375, 1521): fn h[25:21] of A<h[30:26]>, R<h[16:13]> and #S[18:3].
pub fn tstCondOf(state: *const State, bundle: []const u32) bool {
    const h = bundle[0];
    const hk: u32 = (h >> 26) & 0x1F; // five bits: 43a00012 tests A16 (1934, kit 686)
    // 1724: the constant is 16 bits: 22084000 compares with 0x800, and 24080060 with 12.
    return aguFlagImm(state, h >> 21, hk, state.r[(h >> 13) & 0xF], (bundle[1] >> 3) & 0xFFFF);
}

/// 2081 (kits 707, 717): the A / R AGU's flag, fn h[25:21] of A<h[30:26]> and R<h[16:13]>.  23 and 24 look at the R
/// alone (>= 0, <= 0), as elsewhere from A0.
pub fn aguRFlag(state: *const State, h: u32) bool {
    const fn_op = (h >> 21) & 0x1F;
    const k = if (fn_op == 23 or fn_op == 24) 0 else (h >> 26) & 0x1F;
    return aguFlag(state, fn_op, k, state.r[(h >> 13) & 0xF]);
}

pub fn execX12Aset(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s = bundle[1];
    // 1560 (kit 411): A<2 * S[3:0] + h[31]> (82c0a012 a0000000: A1 <- R5).
    const dest_a: u32 = 2 * (s & 0xF) + (head >> 31);
    const src_r: u32 = (head >> 13) & 0xF;
    // fact 522, 2116 (kit 695): S[10] and S[8] also store X:[A<S[19:15]>] <- sx24 s<S[7:4]>, the address
    // read before this bundle's A write.  Source index 0 is OPEN (neither s0 nor a constant).
    if ((s >> 8) & 5 == 5) {
        const src_s: u32 = (s >> 4) & 0xF;
        if (src_s == 0) return RunError.UnknownForm;
        const addr: u32 = state.readA((s >> 15) & 0x1F);
        state.putX(gpa, addr, state.s[src_s] & M24) catch return RunError.OutOfMemory;
    }
    // 1542, 1850: e<h[12:9]> <- AGU10 fn h[20:17] of e<h[8:5]> and R<h[16:13]> (02cd35f2 a0100001: e10 <- R9 + e15,
    // fn 6; 14402492 a0100001: e2 <- e4, fn 0; 0003d812 a0110580: e12 <- R14, fn 1).
    const y = if (src_r == 0) 0 else state.r[src_r];
    const x_e: u32 = (head >> 5) & 0xF;
    const dest_e: u32 = (head >> 9) & 0xF;
    // An fn with no value here (8, 10, 11) is refused only where the value goes somewhere.
    const counts = (s >> 20) & 1 == 1;
    const e_used = dest_e != 0 or (!counts and ((s >> 21) & 0xF != 0 or ((s >> 25) & 0xF != 0 and (s >> 9) & 1 == 0)));
    const e_val = if (e_used) try agu10Eval((head >> 17) & 0xF, if (x_e == 0) 0 else state.e[x_e], y) else 0;
    // 1850 (kit 637): e<S[24:21]> and p<S[28:25]> <- (it > 0, signed), from e<S[14:11]> - 1 with S[20] = 1 (20000012
    // ae9425a4: e4, p7), else from the head's e value (9441e152 a4000001: p2 <- e10 > 0).
    const count = if (counts) (state.e[(s >> 11) & 0xF] -% 1) & 0xFFFF else e_val;
    // 1554, 1571, 1764, 1850, 2081 (kit 707): A<{S[3:0], h[31]}> <- the A / R AGU's fn h[25:21] of A<h[30:26]> and
    // R<h[16:13]>: 29 is A - R.
    const fn_a: u32 = (head >> 21) & 0x1F;
    const x_a = state.readA((head >> 26) & 0x1F);
    const a_val = aguXrEval(fn_a, x_a, y);
    // 2081 (kit 707): S[9] = 1 makes p<S[28:25]> that AGU's flag instead of the count's.
    const flag = if ((s >> 9) & 1 == 1) aguRFlag(state, head) else sx16(count) > 0;
    if (dest_e != 0) state.e[dest_e] = e_val;
    if ((s >> 21) & 0xF != 0) state.e[(s >> 21) & 0xF] = count;
    if ((s >> 25) & 0xF != 0) state.p[(s >> 25) & 0xF] = @intFromBool(flag);
    if (dest_a != 0) state.setA(dest_a, a_val);
}

pub fn execX12Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_e: u32 = (head >> 9) & 0xF;
    const x_e: u32 = (head >> 5) & 0xF;
    const y_r: u32 = (head >> 13) & 0xF;
    const fn_op: u32 = (head >> 17) & 0xF;
    const s_hi: u32 = (head >> 31) & 1;
    const s_low: u32 = s1 & 0x7;
    const dest_r: u32 = (s1 >> 21) & 0xF;
    const s_dest: u32 = (2 * s_low + s_hi) & 0xF;
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    // 2114 (kits 719, 720): x + 1 needs S1[20]; without it the unit gives 0.  The other steps by one are unmeasured there.
    const steps = (s1 >> 20) & 1 == 1;
    const v = if (steps) try agu10Eval(fn_op, x_val, y_val) else switch (fn_op) {
        2 => 0,
        3, 4, 5 => return RunError.UnknownForm,
        else => try agu10Eval(fn_op, x_val, y_val),
    };
    if (dest_e != 0) state.e[dest_e] = v;
    if (s_dest != 0) state.s[s_dest] = v;
    if (dest_r != 0) state.r[dest_r] = v;
}

test "a class-101 x12 stores X with S[9] set or clear (522, 2116)" {
    for ([_]u32{ 0xA8070720, 0xA8070520 }) |s| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.a[14] = 0x380;
        state.s[2] = 0x111;
        try executeBundle(testing.allocator, &state, &.{ 0x2BA10012, s });
        try testing.expectEqual(@as(?u32, 0x111), state.readX(0x380));
    }
}

test "0x12 class 001 adds one to x only with S1[20] (2114)" {
    for ([_]struct { s1: u32, e: u32 }{ .{ .s1 = 0x20200000, .e = 0 }, .{ .s1 = 0x20300000, .e = 0x1021 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[2] = 0x1020;
        try executeBundle(testing.allocator, &state, &.{ 0x00040452, c.s1 });
        try testing.expectEqual([2]u32{ c.e, c.e }, [2]u32{ state.e[2], state.r[1] });
    }
}

test "tst reads A<hk> as 16-bit signed through fact 375's conditions" {
    var state = State{};
    defer state.deinit(testing.allocator);
    // 13600012 2c080000: hk 4, sel 27 (v < 0) into p6.
    state.a[4] = 0x8002;
    try executeBundle(testing.allocator, &state, &.{ 0x13600012, 0x2c080000 });
    try testing.expectEqual(@as(u8, 1), state.p[6]);
    state.a[4] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x13600012, 0x2c080000 });
    try testing.expectEqual(@as(u8, 0), state.p[6]);
}

test "tst rows match fact 375's measured rows over all 32 conditions" {
    const rows = [_][2]u32{
        .{ 0, 0xA5051041 },      .{ 1, 0x54A6DB6D },      .{ 2, 0x54A7FBEF },      .{ 0x7FFE, 0x54A7FBEF },
        .{ 3, 0x54A6FBEF },      .{ 0x7FFF, 0x54A6EBAE }, .{ 0x8000, 0x68852082 }, .{ 0x8001, 0x68840410 },
        .{ 0xFFFF, 0x68840410 }, .{ 0x8002, 0x68850410 }, .{ 0xC000, 0x68850410 }, .{ 0xFFFE, 0x68850410 },
    };
    for (rows) |r| {
        var state = State{};
        state.setA(4, r[0]);
        var got: u32 = 0;
        for (0..32) |sel| got |= @as(u32, @intFromBool(aguFlagImm(&state, @intCast(sel), 4, 0, 0))) << @intCast(sel);
        try testing.expectEqual(r[1], got);
    }
}

test "tst compares A with #S[5:3] (fact 1011)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]struct { s: u32, p: u5, k: u32 }{
        .{ .s = 0x2c080000, .p = 6, .k = 0 }, .{ .s = 0x2e080008, .p = 7, .k = 1 },
        .{ .s = 0x30080030, .p = 8, .k = 6 }, .{ .s = 0x22080038, .p = 1, .k = 7 },
    }) |c| for (0..8) |id| {
        state.a[15] = @intCast(id);
        try executeBundle(testing.allocator, &state, &.{ 0x3fc00012, c.s });
        try testing.expectEqual(@as(u8, @intFromBool(id != c.k)), state.p[c.p]);
    };
}

test "236c8672 adds R4 to e3 and clears p3 (fact 1115)" {
    for ([_][3]u32{ .{ 0x10AD, 0, 0x10AD }, .{ 0xFFFF, 1, 0 }, .{ 0x7FFF, 1, 0x8000 }, .{ 1, 0xFFFF, 0 }, .{ 0, 0, 0 }, .{ 0x8000, 0, 0x8000 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = c[0];
        state.r[4] = c[1];
        state.setA(8, 0x280);
        state.p[3] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x236C8672, 0x26180100 });
        try testing.expectEqual(c[2], state.e[3]);
        try testing.expectEqual(@as(u8, 0), state.p[3]);
    }
}

test "0bcd20b2 23b80068 sets p1 (1493)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x0BCD20B2, 0x23B80068 });
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "a class-101 x12 counts an e register into a flag beside its A step (1850)" {
    const Row = struct { w: [2]u32, e4: u32 = 0x1040, e5: u32 = 0x1050, a8: u32 = 0x280, p7: u8 = 1 };
    for ([_]Row{
        .{ .w = .{ 0x20000012, 0xAE9425A4 }, .e4 = 0x103F, .a8 = 0x281 },
        .{ .w = .{ 0x20200012, 0xAE9425A4 }, .e4 = 0x103F, .a8 = 0x27F },
        .{ .w = .{ 0x20800012, 0xAE9425A4 }, .e4 = 0x103F, .a8 = 0xFD80 },
        .{ .w = .{ 0x24000012, 0xAE9425A4 }, .e4 = 0x103F, .a8 = 0x291 },
        .{ .w = .{ 0x20000012, 0xAE9405A4 }, .e4 = 0xFFFF, .a8 = 0x281, .p7 = 0 },
        .{ .w = .{ 0x20000012, 0xAE8425A4 }, .e4 = 0, .a8 = 0x281, .p7 = 0 },
        .{ .w = .{ 0x20000012, 0xAEB425A4 }, .e5 = 0x103F, .a8 = 0x281 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[4] = 0x1040;
        state.e[5] = 0x1050;
        state.setA(8, 0x280);
        state.setA(9, 0x290);
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual([4]u32{ c.e4, c.e5, c.a8, c.p7 }, [4]u32{ state.e[4], state.e[5], state.readA(8), state.p[7] });
    }
}

test "43a00012 34080000 tests A16, five index bits (1934)" {
    for ([_][2]u32{ .{ 0x380, 0 }, .{ 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(16, c[0]);
        try executeBundle(testing.allocator, &state, &.{ 0x43A00012, 0x34080000 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[10]);
    }
}

test "0x12 compares A with R under S[9], and A - R is its fn 29 (2081, kits 707, 717)" {
    for ([_]struct { w: [2]u32, p: u8, a1: u32 = 0 }{
        .{ .w = .{ 0xABA10012, 0xA8070720 }, .p = 1, .a1 = 0xD298 }, // fn 29: R8 >= A10
        .{ .w = .{ 0x2B810012, 0xA8070720 }, .p = 0 }, // fn 28: R8 < A10
        .{ .w = .{ 0x2BA00012, 0xA8070720 }, .p = 0 }, // fn 29 against R0
        .{ .w = .{ 0x2BA10012, 0xA8070520 }, .p = 0 }, // S[9] clear: the count, 0 here
        .{ .w = .{ 0xAAE10012, 0xA8070720 }, .p = 1, .a1 = 0x3008 }, // fn 23: R8 >= 0
        .{ .w = .{ 0xAB010012, 0xA8070720 }, .p = 0, .a1 = 0x3008 }, // fn 24: R8 <= 0
        .{ .w = .{ 0x2BB10012, 0xA8070720 }, .p = 1 }, // the e slot's fn 8 goes nowhere
        .{ .w = .{ 0x2BA10012, 0x28070720 }, .p = 1 }, // class 001 with S[19] clear
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(10, 0x2A0);
        state.r[8] = 0x3008;
        state.p[4] = 1 - c.p;
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.p, state.p[4]);
        try testing.expectEqual(c.a1, state.readA(1));
    }
}
