//! Low5 0x14: yagu, ypair, pc14, yrm, ytst and xst.

const std = @import("std");

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;
const agu10Eval = agu_zig.agu10Eval;
const agu10IEval = agu_zig.agu10IEval;
const agu10qEval = agu_zig.agu10qEval;
const aguWraps = agu_zig.aguWraps;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const Slot = @import("alu_slot.zig").Slot;

const num_zig = @import("num.zig");
const bits = num_zig.bits;
const M24 = num_zig.M24;
const sx16To24 = num_zig.sx16To24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

/// pc14, low5 0x14 with a class-010 or class-011 second (1972; replaces 107, 380, 381, 464, 478, 486, 487, 1275 and 1356): the ALU
/// slot's flag, code h[30:25], m S[14:12], # S[11:8], b s<S[22:19]>, into p<S[7:4]>; s<h[24:21]> <- by S[28:27]: 0 the flag
/// negated, 1 and 2 #h[20:5]; A<{S[3:0], h[31]}> <- #h[20:5].  a and plog's operands have no known field: S[18:15] is 0 in
/// every word seen.
pub fn execPc14(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    const slot = Slot{ .code = bits(h, 30, 25), .m = bits(sw, 14, 12), .n = bits(sw, 11, 8), .s = .{ 0, state.s[bits(sw, 22, 19)] }, .p = .{ true, true } };
    if (bits(sw, 18, 15) != 0) return RunError.UnknownForm;
    const s_dest = bits(h, 24, 21);
    const mux = bits(sw, 28, 27);
    if (s_dest != 0 and mux == 3) return RunError.UnknownForm;
    const a_dest = aDest(h, sw);
    const on = try slot.anyFlag(state, null) orelse return;
    const p_dest = bits(sw, 7, 4);
    state.setS(s_dest, if (mux == 0) @intFromBool(!on) else bits(h, 20, 5));
    if (p_dest != 0) state.p[p_dest] = @intFromBool(on);
    if (a_dest != 0) state.setA(a_dest, bits(h, 20, 5));
}

pub fn execYrm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const dest_r: u32 = s1 & 0xF;
    // 1898 (kit 657): R<S[3:0]> and e<S[12:9]> <- AGU10[S[20:17]](e<S[24:21]>, R<S[16:13]>).
    const v = try agu10Eval((s1 >> 17) & 0xF, state.e[(s1 >> 21) & 0xF], state.r[(s1 >> 13) & 0xF]);
    const dest_e: u32 = (s1 >> 9) & 0xF;
    state.setS(dest_s, imm);
    state.setR(dest_r, v);
    state.setE(dest_e, v);
    state.sendIdleCount();
}

const AGU14_F = [16]?u8{ 0, 1, 2, null, 4, 5, 6, 7, 9, 9, 1, 1, 1, 6, 1, 1 };

/// yagu, low5 0x14 with a class-100 second and S[25] (fact 100, 103):
/// v = AGU14[S[20:17]](x = e<S[24:21]>, y = R<S[16:13]>); e<S[12:9]> with S[8] (1960, kit 687), e<S[24:21]> without, and
/// R<S[3:0]> <- v; s<S[7:4]> <- head[30] = 1: Y:[x] (and yd), else yd;
/// head target s<head[24:21]> <- S[28:27] = 0: 0, 1-2: v.
pub fn execYagu(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    const k: u32 = (sw >> 21) & 0xF;
    const x: u32 = state.e[k];
    const fn_ag = AGU14_F[(sw >> 17) & 0xF] orelse return RunError.UnknownForm;
    const v = try agu10Eval(fn_ag, x, state.r[(sw >> 13) & 0xF]);
    const s_dest: u32 = (sw >> 4) & 0xF;
    if (s_dest != 0) {
        if ((h >> 30) & 1 == 1) state.yd = (state.getY(x) orelse 0) & M24;
        state.setS(s_dest, state.yd);
    }
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) {
        const m: u32 = (sw >> 27) & 3;
        if (m == 3) return RunError.UnknownForm;
        state.setS(hd, if (m == 0) 0 else v);
    }
    const e_dest: u32 = if ((sw >> 8) & 1 == 1) (sw >> 9) & 0xF else k;
    state.setE(e_dest, v);
    state.sendIdleCount();
    state.setR(sw & 0xF, v);
    // 1308: A<h[29:25]> <- #h[20:5], 1305's pair field (0b000094 8ac00d08: A5 <- 4).  A0 is left out: unmeasured.
    const a_dest: u32 = (h >> 25) & 0x1F;
    if (a_dest != 0) state.setA(a_dest, (h >> 5) & 0xFFFF);
}

/// ypair, low5 0x14 with a class-111 second and S[25] (fact 105):
/// s<2*S[2:0]> <- S[28:27]: 0x5B00 / yd / #head[20:5] / 0.
pub fn execYpair(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    const dest: u32 = 2 * (sw & 7);
    if (dest == 0) return;
    state.s[dest] = switch ((sw >> 27) & 3) {
        0 => 0x5B00,
        1 => state.yd,
        2 => (h >> 5) & 0xFFFF,
        else => 0,
    };
}

/// 0x14 with a class-110 second and S[25] (1859, kit 647, one bit at a time), every slot reading before any writes:
///   ten = fn h[20:17] of e<h[8:5]> and R<h[16:13]>: AGU10 with S[18:17] = 1, AGU10Q with 0
///   three = fn h[25:21] of A<h[30:26]> and R<h[16:13]>, wrapped by R<S[22:19]> (1960, kit 687)
///   e<h[12:9]> <- ten, or Y:[e<h[8:5]>] with S[18]
///   s<{S[2:0], h[31]}> <- by S[28:27]: 0 zero, 1 and 2 ten, 3 the Y word << 8 with S[24:23] = 2, zero with 0 and 3
///   A<S[7:3]> <- three + A<S[12:8]>; R<S[16:13]> <- three
pub fn execX14Agu(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    const x: u32 = state.e[(h >> 5) & 0xF];
    const y: u32 = state.r[(h >> 13) & 0xF];
    const e_dest: u32 = (h >> 9) & 0xF;
    const e_val: u32 = if ((sw >> 18) & 1 == 1) yWord(state, x) else try sentTo(e_dest, tenOf(h, sw, x, y));
    const s_dest: u32 = ((sw & 7) << 1) | (h >> 31);
    const s_val: u32 = if (s_dest == 0) 0 else switch ((sw >> 27) & 3) {
        0 => 0,
        1, 2 => try tenOf(h, sw, x, y),
        else => switch ((sw >> 23) & 3) {
            2 => (yWord(state, x) << 8) & M24,
            0, 3 => 0,
            else => return RunError.UnknownForm,
        },
    };
    const fn_a: u32 = (h >> 21) & 0x1F;
    const sum = aguXrEval(fn_a, state.readA((h >> 26) & 0x1F), y);
    const three = if (aguWraps(fn_a)) wrapOnce(state, sum, (sw >> 19) & 0xF) else sum;
    const a_dest: u32 = (sw >> 3) & 0x1F;
    const a_val = (agu_zig.reversedStep(state, fn_a, three, (sw >> 19) & 0xF) +% state.readA((sw >> 8) & 0x1F)) & 0xFFFF;
    const r_dest: u32 = (sw >> 13) & 0xF;
    state.setE(e_dest, e_val);
    state.sendIdleCount();
    state.setS(s_dest, s_val);
    if (a_dest != 0) state.setA(a_dest, a_val);
    state.setR(r_dest, three & 0xFFFF);
}

fn yWord(state: *const State, addr: u32) u32 {
    return (state.getY(addr) orelse 0) & M24;
}

/// execX14Agu's ten.  AGU10Q's third operand has no known field: refused where the fn takes it.
fn tenOf(h: u32, sw: u32, x: u32, y: u32) RunError!u32 {
    const fn_op: u32 = (h >> 17) & 0xF;
    if ((sw >> 17) & 1 == 1) return agu10IEval(fn_op, x, y, 0);
    return switch (fn_op) {
        0, 1, 3, 4, 6, 7, 8, 9 => agu10qEval(fn_op, x, y, 0),
        else => RunError.UnknownForm,
    };
}

test "0x14 with a class-110 second, by field (1859, kit 647)" {
    const base = [2]u32{ 0x80070454, 0xDB020005 };
    const Row = struct { i: usize = 0, flip: u32 = 0, f: enum { s, e, a, r }, k: u32, v: u32 };
    for ([_]Row{
        .{ .f = .s, .k = 11, .v = 0x0A0200 },
        .{ .f = .e, .k = 2, .v = 0x3009 },
        .{ .flip = 1 << 5, .f = .s, .k = 11, .v = 0x0A0300 },
        .{ .flip = 1 << 11, .f = .e, .k = 6, .v = 0x3009 },
        .{ .flip = 1 << 13, .f = .e, .k = 2, .v = 0x300A },
        .{ .flip = 1 << 17, .f = .e, .k = 2, .v = 0x1021 },
        .{ .flip = 1 << 18, .f = .e, .k = 2, .v = 0x3008 },
        .{ .flip = 1 << 19, .f = .e, .k = 2, .v = 0xE018 },
        .{ .flip = 1 << 20, .f = .e, .k = 2, .v = 0x3008 },
        .{ .flip = 1 << 31, .f = .s, .k = 10, .v = 0x0A0200 },
        .{ .i = 1, .flip = 1 << 2, .f = .s, .k = 3, .v = 0x0A0200 },
        .{ .i = 1, .flip = 1 << 5, .f = .a, .k = 4, .v = 1 },
        .{ .i = 1, .flip = 1 << 15, .f = .r, .k = 4, .v = 1 },
        .{ .i = 1, .flip = 1 << 17, .f = .e, .k = 2, .v = 0xEFE0 },
        .{ .i = 1, .flip = 1 << 18, .f = .e, .k = 2, .v = 0x0A02 },
        .{ .i = 1, .flip = 1 << 23, .f = .s, .k = 11, .v = 0 },
        .{ .i = 1, .flip = 1 << 27, .f = .s, .k = 11, .v = 0x3009 },
    }) |c| {
        var state = State{};
        defer state.deinit(std.testing.allocator);
        for (1..16) |k| {
            const n: u32 = @intCast(k);
            state.r[k] = 0x3000 + n;
            state.e[k] = 0x1000 + 0x10 * n;
            state.setA(k, 0x200 + 0x10 * n);
            try state.putY(std.testing.allocator, 0x1000 + 0x10 * n, 0x0A00 + n);
        }
        var w = base;
        w[c.i] ^= c.flip;
        try execX14Agu(&state, &w);
        try std.testing.expectEqual(c.v, switch (c.f) {
            .s => state.s[c.k],
            .e => state.e[c.k],
            .a => state.readA(c.k),
            .r => state.r[c.k],
        });
    }
}

/// low5 0x14 with a class-000 second and S[25] (fact 891, 42229314 0a200738):
/// A<head[28:25]> <- #head[20:5] (S[10] = 1; 0 takes R2 instead, OPEN) and s<head[24:21]> <-
/// sx16 fn S[20:17] of e<S[24:21]>: 0 e, 2 e + 1, 4 e - 1, 8 zero.  Only the measured mux
/// S[28:25] = 5 with S[31:29] = 0 runs; S[11] = 1 sets p1.  Reads before writes.
pub fn execX14A(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    if ((sw >> 25) & 0xF != 5 or sw >> 29 != 0 or (sw >> 10) & 1 == 0) return RunError.UnknownForm;
    const e: u32 = state.e[(sw >> 21) & 0xF];
    const v: u32 = switch ((sw >> 17) & 0xF) {
        0 => e,
        2 => e +% 1,
        4 => e -% 1,
        8 => 0,
        else => return RunError.UnknownForm,
    } & 0xFFFF;
    const dest_a: u32 = (h >> 25) & 0xF;
    const dest_s: u32 = (h >> 21) & 0xF;
    // 1330: ytst's X store (625) runs here too: with S[8] and S[3] set, X:[A<{S[2:0], h[31:30]}>]
    // <- s<S[7:4]>, the A read before this word's A write (42229314 0a200738 stored s3 = 1 at
    // X:[old A1] while loading A1 <- #h[20:5]).
    if ((sw >> 8) & 1 == 1 and (sw >> 3) & 1 == 1) {
        const ai: u32 = ((sw & 7) << 2) | (h >> 30);
        state.putX(gpa, state.readA(ai), state.s[(sw >> 4) & 0xF] & M24) catch return RunError.OutOfMemory;
    }
    if (dest_a != 0) state.setA(dest_a, (h >> 5) & 0xFFFF);
    state.setS(dest_s, sx16To24(v));
    if ((sw >> 11) & 1 == 1) state.p[1] = 1;
}

/// w1[16]: the unit reads Y.
fn reads(w1: u32) bool {
    return (w1 >> 16) & 1 == 1;
}

/// The word classes 000 and 001 test and send to an A and e0 (2177): h[20:5] with w1[10], else Y:[e<w1[24:21]>], e0 included,
/// with w1[16], else 0.  The read fills the Y latch either way.
fn testedWord(state: *State, head: u32, w1: u32) u32 {
    const read = if (reads(w1)) state.loadY(state.e[(w1 >> 21) & 0xF]) else 0;
    const word = if ((w1 >> 10) & 1 == 1) (head >> 5) & 0xFFFF else read;
    state.sendE0(word);
    return word;
}

/// ytst (fact 99, 625): p<S1[14:11]> <- !Y:[e<S1[24:21]>][0]; head classes 0/2/4/6;
/// with S1[8] and S1[3] both set, X:[A<{S1[2:0], head[31:30]}>] <- sx24 s<S1[7:4]>.  The head
/// also writes s<h[24:21]> <- e<S1[24:21]> and A<h[28:25]> <- the word (635, 2177).
pub fn execYtst(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const s1 = bundle[1];
    const h = bundle[0];
    if ((h >> 29) & 1 == 1) return RunError.UnknownForm;
    const dest_a: u32 = (h >> 25) & 0xF;
    const stores = (s1 >> 8) & 1 == 1 and (s1 >> 3) & 1 == 1;
    const ai: u32 = ((s1 & 7) << 2) | (h >> 30);
    // The store's A against the head's A write on one register: unmeasured.
    if (stores and dest_a != 0 and ai == dest_a) return RunError.UnknownForm;
    if (stores) state.putX(gpa, state.readA(ai), state.s[(s1 >> 4) & 0xF] & M24) catch return RunError.OutOfMemory;
    const dest_s: u32 = (h >> 21) & 0xF;
    state.setS(dest_s, state.e[(s1 >> 21) & 0xF]);
    const p_dest: u32 = (s1 >> 11) & 0xF;
    const word = testedWord(state, h, s1);
    if (p_dest != 0) state.p[p_dest] = @intFromBool(word & 1 == 0);
    if (dest_a != 0) state.setA(dest_a, word); // A0 INFERRED to be left, as in ldi2
}

/// xst (fact 106): S[3] = S[8] = 1 stores X:[A<4*S[2:0] + head[31:30]>] <- s<S[7:4]> (24
/// bits); s<head[24:21]> <- by S[28:27]: 01 yd, 10 #head[20:5], 11 0 (00 OPEN).  852: like
/// ytst, p<S[14:11]> <- !(Y:[e<S[24:21]>] & 1), measured below Y 0x8000 (above OPEN).
pub fn execXst(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const s_val: u32 = switch ((s1 >> 27) & 3) {
        0 => if (dest_s != 0) return RunError.UnknownForm else 0,
        1 => state.yd,
        2 => (head >> 5) & 0xFFFF,
        else => 0,
    };
    const p_dest: u32 = (s1 >> 11) & 0xF;
    if (reads(s1) and p_dest != 0 and state.e[(s1 >> 21) & 0xF] & 0x8000 != 0) return RunError.UnknownForm;
    if ((s1 >> 8) & 1 == 1 and (s1 >> 3) & 1 == 1) {
        const a_idx: u32 = (4 * (s1 & 7) + (head >> 30)) & 0x1F;
        try state.putX(gpa, state.readA(a_idx), state.s[(s1 >> 4) & 0xF] & M24);
    }
    state.setS(dest_s, s_val);
    const word = testedWord(state, head, s1);
    if (p_dest != 0) state.p[p_dest] = @intFromBool(word & 1 == 0);
    // 2048 (kit 696), 2177: A<h[29:25]> takes the word p tests.
    const dest_a: u32 = (head >> 25) & 0x1F;
    if (dest_a != 0) state.setA(dest_a, word & 0xFFFF);
}

test "xst reads Y at e0 only with w1[16] (2177, kits 690, 756)" {
    var state = State{};
    defer state.deinit(std.testing.allocator);
    // Neither the last address loaded nor Y:[0] is read: both words are odd.
    state.e[0] = 0x1010;
    try state.putY(std.testing.allocator, 0x1010, 0x0A01);
    try state.putY(std.testing.allocator, 0, 1);
    try execXst(std.testing.allocator, &state, &.{ 0x00C00014, 0x32006400 });
    try std.testing.expectEqual(@as(u8, 1), state.p[12]);
    try execXst(std.testing.allocator, &state, &.{ 0x00C00014, 0x32016000 });
    try std.testing.expectEqual(@as(u8, 0), state.p[12]);
}
