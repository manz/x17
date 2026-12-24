//! Low5 0x0E: ld0e, psel and the 0x0E moves.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;
const aluWordOv = alu_zig.aluWordOv;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const shl7 = num_zig.shl7;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;

const x00_zig = @import("x00.zig");
const x01Xori = x00_zig.x01Xori;

const x16_zig = @import("x16.zig");
const x16AluOp = x16_zig.x16AluOp;

/// low5 0x0E, head[31] = 0, code != 0x23 (fact 221): s<S[11:8]> <-
/// ALU05[head[30:25]](a = s<S[7:4]>, b = s<S[31:28]>), m = S[17:15]; and
/// s<head[24:21]> <- mux S[14:12]: c / # / # / D[7:0]<<8 / (D<<7)[15:0] / D / # /
/// the ALU result, # = head[20:5], D = X:[A<xi>], c = execPtest's value.
pub fn execX0E(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    // S[18] = 0 hung every run with the engine cycling q..q+4 (63 of 63, two passes; the
    // measured rows all have S[18] = 1): refused.  With head[31] = 1 it runs (607).
    if (h >> 31 == 0 and (sw >> 18) & 1 == 0) return RunError.UnknownForm;
    const mux: u32 = (sw >> 12) & 7;
    const alu_dest: u32 = (sw >> 8) & 0xF;
    const alu_val: u32 = if (alu_dest == 0 and mux != 7) 0 else blk: {
        // 1341 (mk110): code 9 (addi) takes its # from S[23:20] (8 - s7 at m 5: 0x100 gave
        // 0xFFFF08); 1898 (kit 657): the shifts of codes 0 to 5 too (code 3, m 2, # 3).
        const code: u32 = (h >> 25) & 0x3F;
        const m: u32 = (sw >> 15) & 7;
        const imm4: u32 = if (code <= 5 or code == 9 or code == 0x1C) (sw >> 20) & 0xF else 0;
        if (code == 0x1C) break :blk try x01Xori(m, sx24(state.s[(sw >> 28) & 0xF]), imm4);
        if (signedByP(state, code, m, sw)) |v| break :blk v;
        const word: u32 = (code << 5) | (m << 23) | (imm4 << 19);
        // 1241: x0e's ALU equals the one-syllable alu's for every code at m = 0 (63 codes).
        break :blk (try aluWordOv(word, sx24(state.s[(sw >> 4) & 0xF]), sx24(state.s[(sw >> 28) & 0xF]), true)) orelse return RunError.UnknownForm;
    };
    const imm: u32 = (h >> 5) & 0xFFFF;
    const hd: u32 = (h >> 21) & 0xF;
    const d: u32 = if (mux >= 3 and mux <= 5) blk: {
        const xi = state.x16_xi orelse return RunError.UnknownForm;
        break :blk state.readX(state.readA(xi & 0x1F)) orelse 0;
    } else 0;
    const hv: u32 = switch (mux) {
        0 => blk: {
            const pv: u8 = @intFromBool(state.p[(sw >> 24) & 0xF] != 0);
            break :blk switch ((sw >> 21) & 7) {
                0 => if (pv == 0) 1 else 0,
                1 => pv,
                // 608: 2 and 3 are constants; 972: 7 gives 0 with p10 clear or set.
                2, 7 => 0,
                3 => 1,
                else => return RunError.UnknownForm,
            };
        },
        // 1255: mux 1's immediate is sign-extended (0xFFFF -> 0xFFFFFF, 0x8435 -> 0xFF8435);
        // 2 and 6 are taken the same way, unmeasured past bit 15.
        1, 2, 6 => sx16To24(imm),
        3 => (d << 8) & M24,
        4 => shl7(d),
        5 => d,
        else => alu_val,
    };
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
    if (hd != 0) state.s[hd] = hv;
    // 1309: ld0e's A load runs here too, A<2 * S[3:0] + head[31]> = A<2 * S[3:0]> <- #head[20:5]
    // (ld0e's 4n + 1 + 2 * S[0] with head[31] = 1): 1d0083ae 04040006 loads A12 <- 0x41D.  A0 is unmeasured.
    const a_idx = try aDest(h, sw);
    if (a_idx != 0) state.setA(a_idx, imm);
}

/// psel, low5 0x0E with head[30:25] = 0x23 (fact 126, 152): s<S[11:8]> <- c ? r : b with
/// c = p<S[27:24]> (S[21] = 0 inverts) and r = X16_ALU(a = s<S[31:28]>, b = s<S[7:4]>); and
/// shape A's head write (531), s<head[24:21]> <- mux S[14:12]: 0 zero (152), 1/2/6
/// #head[20:5]; the other muxes are OPEN and refused.
pub fn execPsel(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const h = bundle[0];
    const s1 = bundle[1];
    const hv: u32 = switch ((s1 >> 12) & 7) {
        0 => 0,
        1, 2, 6 => (h >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    const raw: u8 = state.p[(s1 >> 24) & 0xF];
    const pv: u8 = if ((s1 >> 21) & 1 == 1) raw else @as(u8, 1) -% raw;
    const b_val: u32 = state.s[(s1 >> 4) & 0xF] & M24;
    const r = try x16AluOp(s1, state.s[(s1 >> 28) & 0xF] & M24, b_val);
    state.s[(s1 >> 8) & 0xF] = if (pv != 0) r & M24 else b_val;
    state.s[(h >> 21) & 0xF] = hv;
    // 1903 (kit 662): ld0e's A load runs here too.
    const a_idx = try aDest(h, s1);
    if (a_idx != 0) state.setA(a_idx, (h >> 5) & 0xFFFF);
}

/// 783: code 0x22 at m 2 over a = s12, b = s14 enables the stream when s12 = 1 and s14 has bit 2 set and
/// bits 1:0 clear; other values leave it off.  s14 with bits 2:1 = 11 starts elsewhere, other operand
/// registers and the ALU result are unmeasured: refused.
fn streamEnable(state: *State, sw: u32) RunError!void {
    if ((sw >> 4) & 0xF != 12 or sw >> 28 != 14 or (sw >> 8) & 0xF != 0) return RunError.UnknownForm;
    const b: u32 = state.s[14] & M24;
    if (state.s[12] & M24 != 1 or b & 4 == 0) return;
    switch (b & 3) {
        0 => state.stream_on = true,
        2 => return RunError.UnknownForm,
        else => {},
    }
}

/// 1941 (kit 688): p<S[27:24]> (S[21] = 0 inverts, as psel's) picks the result or its negative.  Measured:
/// code 0x10 m 2 (b or -b) and code 0x14 m 1 (b - a or a - b); null for the rest.
fn signedByP(state: *const State, code: u32, m: u32, sw: u32) ?u32 {
    const a = sx24(state.s[(sw >> 4) & 0xF]);
    const b = sx24(state.s[(sw >> 28) & 0xF]);
    const v = if (code == 0x10 and m == 2) b else if (code == 0x14 and m == 1) b - a else return null;
    const take = (state.p[(sw >> 24) & 0xF] != 0) == ((sw >> 21) & 1 == 1);
    return @as(u32, @bitCast(if (take) v else -v)) & M24;
}

/// ld0e, head[31] = 1: psel and execX0E with an odd A destination.
pub fn execLd0e(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const code = (bundle[0] >> 25) & 0x3F;
    if (code == 0x23) return execPsel(gpa, state, bundle);
    const m = (bundle[1] >> 15) & 7;
    if (code == 0x22 and m == 2) try streamEnable(state, bundle[1]);
    // 607: at m 0 these read a + b, by an unknown override (569).
    if (m == 0 and (code >= 0x10 and code <= 0x15 or code == 0x24)) return RunError.UnknownForm;
    return execX0E(state, bundle);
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
