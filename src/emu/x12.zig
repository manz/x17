//! Low5 0x12: tst and the A / e steps.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// tst (fact 84, 85, 375): p<S[28:25]> <- cond<head[25:21]>(A<head[29:26]> - #S[5:3]), the
/// difference read as 16-bit signed.  The rows over all 32 conditions were measured on 15 A
/// values with S[5:3] = 0; 1011: cond 30 (!=) against S[5:3] = 1, 4-7 is A != k (seven
/// measured words).
pub fn execTst(state: *State, bundle: []const u32) RunError!void {
    if ((bundle[1] >> 25) & 0xF == 0) return RunError.UnknownForm; // p0 write: unmeasured
    state.p[(bundle[1] >> 25) & 0xF] = @intFromBool(tstCondOf(state, bundle));
}

/// tst's condition: cond h[25:21] of A<h[29:26]> - S[5:3] (16 bits).
pub fn tstCondOf(state: *const State, bundle: []const u32) bool {
    const h = bundle[0];
    const hk: u32 = (h >> 26) & 0xF;
    const sel: u5 = @intCast((h >> 21) & 0x1F);
    // 1724: the constant is 16 bits, S[18:3]: 1598's 22084000 compares with 0x800, and 24080060 with 12 (p2 =
    // 0 at A9 = 0xA, ck146).
    const k: u32 = (bundle[1] >> 3) & 0xFFFF;
    // 1326: A0 here is 649's latch of the previous bundle's result (0 unless a measured word set it).
    const a: u32 = if (hk == 0) state.a0_prev else state.readA(hk);
    return tstCond(sel, @truncate(a -% k));
}

/// Fact 375's 32 conditions on a 16-bit signed v; the +1 / -1 forms wrap at 16 bits.
pub fn tstCond(sel: u5, a: u16) bool {
    const v: i16 = @bitCast(a);
    return switch (sel) {
        2, 3, 5, 8, 9, 11, 14, 15, 17, 21, 28 => v > 0,
        0, 6, 12 => v +% 1 > 0,
        1, 7, 13 => v -% 1 > 0,
        4, 10 => v < 0 and v != std.math.minInt(i16),
        16 => v & 1 == 0,
        18 => true,
        19, 20, 22, 25 => false,
        23, 30 => v != 0,
        24, 31 => v == 0,
        26 => v >= 0,
        27 => v < 0,
        29 => v <= 0,
    };
}
pub fn execX12Aset(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s = bundle[1];
    // 1560 (kit 411): A<2 * S[2:0] + h[31]> (82c0a012 a0000000: A1 <- R5).
    const dest_a: u32 = 2 * (s & 0x7) + (head >> 31);
    const src_r: u32 = (head >> 13) & 0xF;
    // fact 522: S[10:8] = 101 also stores X:[A<S[19:15]>] <- sx24 s<S[7:4]>, the address
    // read before this bundle's A write.  Source index 0 is OPEN (neither s0 nor a constant).
    if ((s >> 8) & 7 == 5) {
        const src_s: u32 = (s >> 4) & 0xF;
        if (src_s == 0) return RunError.UnknownForm;
        const addr: u32 = state.readA((s >> 15) & 0x1F);
        state.putX(gpa, addr, state.s[src_s] & M24) catch return RunError.OutOfMemory;
    }
    // 1542 (kit 391): e<h[12:9]> <- R<h[16:13]> + e<h[8:5]>, read before the bundle's writes (02cd35f2
    // a0100001: e10 <- R9 + e15 under two seed sets).
    const dest_e: u32 = (head >> 9) & 0xF;
    const e_val: u32 = (state.r[src_r] +% state.e[(head >> 5) & 0xF]) & 0xFFFF;
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_a == 0) return;
    // 1554 (kit 365): plus A<h[29:26]> (20408012 a0000004: A8 <- A8 + R4, two seed sets); h[29:26] = 0 adds
    // nothing.
    const base: u32 = if ((head >> 26) & 0xF == 0) 0 else state.readA((head >> 26) & 0xF);
    // fact 124, 1571 (kit 417): the addend by h[25:21]: 0 / 6 give 1, 21 gives 0, 22 / 23 (and 1554's 2)
    // R<h[16:13]>.  With 1554's base, h[25:21] = 0 is an A step (28000012 a0050515: A10 <- A10 + 1; 20000012
    // a0040514: A8 <- A8 + 1, two seed sets and 402's).
    const addend: u32 = switch ((head >> 21) & 0x1F) {
        0, 6 => 1,
        1 => M24, // 1764 (kit 588): 1 steps down (10200012 a0000002: A4 <- A4 - 1)
        21 => 0,
        else => if (src_r == 0) 0 else state.r[src_r],
    };
    state.setA(dest_a, (base +% addend) & M24);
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
    const v = try agu10Eval(fn_op, x_val, y_val);
    if (dest_e != 0) state.e[dest_e] = v;
    if (s_dest != 0) state.s[s_dest] = v;
    if (dest_r != 0) state.r[dest_r] = v;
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
        var got: u32 = 0;
        for (0..32) |sel| got |= @as(u32, @intFromBool(tstCond(@intCast(sel), @intCast(r[0])))) << @intCast(sel);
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
