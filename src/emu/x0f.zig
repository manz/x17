//! Low5 0x0F: st.y, st.e, rimm and their pairs.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;

const run_zig = @import("run.zig");
const yAddrE = run_zig.yAddrE;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

/// st paired with its wr second ([31:29] = 001 or 011, [16:15] = 11; 899).
pub fn isStWr(slice: []const u32) bool {
    return slice.len == 2 and slice[0] & 0x1F == 0x0F and slice[0] >> 29 == 1 and stSecond(slice[1]) and (slice[1] >> 15) & 3 == 3;
}

/// A word st takes as its second: class 001 or 011 (765, 899).  Another st head (low5 0x0F)
/// is x17's back-to-back store shorthand (the own-st3 gates; on silicon each has its own
/// second, 899), so it is not taken.
pub fn stSecond(w: u32) bool {
    return (w >> 29 == 0b001 or w >> 29 == 0b011) and w & 0x1F != 0x0F;
}

/// st (fact 21, 47, 65, 75): Y:[head[20:5]] <- the lane's V; a second
/// syllable with [16:15] = 11 is a wr, Y:[e<[20:17]>] <- reg[25:21] (16 reads 0),
/// its address read before st's own e1 <- [20:5].
pub fn execStY(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const addr: u32 = (head >> 5) & 0xFFFF;
    // sel [22:21] (fact 21-22): before the store, 1 sets V2 and 2 sets
    // V1 and V3 to the previous store's address; 3 does nothing.
    switch ((head >> 21) & 3) {
        1 => state.v[2] = state.e[1],
        2 => {
            state.v[1] = state.e[1];
            state.v[3] = state.e[1];
        },
        else => {},
    }
    const pair = bundle.len >= 2 and stSecond(bundle[1]);
    if (pair) {
        // 765: with a class-001 store second the one store is Y:[e<w[20:17]>] <- s<w[24:21]>,
        // e as it stood before the bundle; w[25] inert, no lane or position dependence.
        // 899: class 011 is the same; [16:15] = 00 writes e1 alone, no store; 972: 10 too; 01 OPEN.
        const w = bundle[1];
        // 935: with S[3:0] = 4 and S[9] = 0, s<head[24:21]> <- e<S[8:5]> as it stood
        // before the bundle.  Other S[3:0] values give other words (OPEN, not modelled).
        // 989: S[3:0] = 2 with S[9] = 1 and S[8:5] = 0 (head[24:21] = 6) copies an R, as
        // it stood before the bundle.  1319: the R is R<head[28:25]> (four heads gave R6, R12,
        // R11, R1 into s6), not the s dest's index.
        const s_copy: ?u32 = if (w >> 29 == 1 and w & 0xF == 4 and (w >> 9) & 1 == 0)
            state.e[(w >> 5) & 0xF]
        else if (w >> 29 == 1 and w & 0x3EE == 0x202)
            state.r[(head >> 25) & 0xF]
        else if (w >> 29 == 1 and w & 0x3FF == 0x200) // 2069 (kit 696, one word)
            state.e[(w >> 17) & 0xF]
        else
            null;
        defer if (s_copy) |v| {
            state.setS((head >> 21) & 0xF, v);
        };
        switch ((w >> 15) & 3) {
            3 => {
                const v: u32 = state.s[(w >> 21) & 0xF] & 0xFFFF;
                state.putY(gpa, try yAddrE(state, (w >> 17) & 0xF), v) catch return RunError.OutOfMemory;
            },
            0, 2 => {},
            else => return RunError.UnknownForm,
        }
    } else {
        const value: u32 = state.v[state.cur_lane & 0x3];
        state.putY(gpa, addr, value) catch return RunError.OutOfMemory;
        if (bundle.len >= 2 and bundle[1] != 0) {
            const w = bundle[1];
            if (!(w >> 29 == 1 and (w >> 15) & 3 == 0)) return RunError.UnknownForm;
        }
    }
    // 1898 (kit 657): S[0] = 1 makes it e9; a class-001 second with it runs in execSte (2148).
    if (pair and bundle[1] & 1 == 1) {
        state.e[9] = addr;
        return;
    }
    state.e[1] = addr;
    state.e[0] = addr;
}

/// low5 0x0F, S class 101 without S[22] & S[20] (fact 127): R<S[14:11]> <- #head[20:5];
/// a bundle that also writes s<head[24:21]> is refused (488).
pub fn execRimm(state: *State, bundle: []const u32) RunError!void {
    try checkRimm(bundle);
    state.head_imm_now = true;
    const h = bundle[0];
    const sw = bundle[1];
    const imm: u32 = (h >> 5) & 0xFFFF;
    // Read before the writes.
    const e_dest: u32 = (sw >> 3) & 0xF;
    const e_val: u32 = try sentTo(e_dest, eSlot(state, sw, imm));
    const dest_s: u32 = (h >> 21) & 0xF;
    if (loadsY(sw) and dest_s != 0) state.setS(dest_s, ((state.getY(state.e[(sw >> 15) & 0xF]) orelse 0) << 8) & M24);
    rimmWrite(state, bundle);
    state.setE(e_dest, e_val);
    // 1522, 1903: A<head[29:25]> <- #head[20:5] as st.x's (869) does (1400000f a0002000 1400000f
    // a0002000 A10, 080268af a0088128 A4 <- 0x1345, 0xC94 A6 <- 0x13C7).
    const a_dest: u32 = (h >> 25) & 0x1F;
    if (a_dest != 0) state.setA(a_dest, imm);
}

/// e<S[6:3]> <- #head[20:5] with S[21] (437, 1522), else the AGU's fn S[10:7] of e<S[18:15]> (1958, kits 657 to 687: fns
/// 0, 2 and 4).  Its R operand has no known field, so the functions that take it are refused.
fn eSlot(state: *const State, sw: u32, imm: u32) RunError!u32 {
    if ((sw >> 21) & 1 == 1) return imm;
    const fn_op = (sw >> 7) & 0xF;
    return switch (fn_op) {
        0, 2, 4, 9 => agu10Eval(fn_op, state.e[(sw >> 15) & 0xF], 0),
        else => RunError.UnknownForm,
    };
}

/// 1943 (kit 688): S[28:24] = 1 loads s<head[24:21]> <- Y:[e<S[18:15]>] << 8.
fn loadsY(sw: u32) bool {
    return (sw >> 24) & 0x1F == 1;
}

/// 488: rimm's s<head[24:21]> write reads 0x0700 before any st.y and 0x5000 after (source
/// OPEN): refused, on rimm and on st.x alike (525).
fn checkRimm(bundle: []const u32) RunError!void {
    if ((bundle[0] >> 21) & 0xF != 0 and !loadsY(bundle[1])) return RunError.UnknownForm;
}

/// R<S[14:11]> <- #head[20:5] (127; st.x too, 525).
fn rimmWrite(state: *State, bundle: []const u32) void {
    const dest: u32 = (bundle[1] >> 11) & 0xF;
    state.setR(dest, (bundle[0] >> 5) & 0xFFFF);
}

/// low5 0x0F, S class 101 with S[22] and S[20] (fact 127):
/// X:[A<4*S[2:0] + head[31:30]>] <- sx24 s<S[28:25]>; and e<S[6:3]> <- #head[20:5] under any
/// head[31:30] (437, measured with S[22:20] = 111 only); and rimm's writes (525); and
/// A<head[29:25]> <- #head[20:5] (869).
pub fn execStx0f(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try checkRimm(bundle);
    const sw = bundle[1];
    const a_idx: u32 = 4 * (sw & 7) + (bundle[0] >> 30);
    // Through A0 the store lands at the previous word's h[20:5] (694; a nop before it gives 0):
    // not modelled, refused.
    if (a_idx == 0) return RunError.UnknownForm;
    const v: u32 = state.s[(sw >> 25) & 0xF] & M24;
    state.putX(gpa, state.readA(a_idx), v) catch return RunError.OutOfMemory;
    const e_dest: u32 = (sw >> 3) & 0xF;
    const e_val = try sentTo(e_dest, eSlot(state, sw, (bundle[0] >> 5) & 0xFFFF));
    state.setE(e_dest, e_val);
    rimmWrite(state, bundle);
    // 869, 1903: A<head[29:25]> <- #head[20:5], after the store read its A.
    const dest_a: u32 = (bundle[0] >> 25) & 0x1F;
    if (dest_a != 0) state.setA(dest_a, (bundle[0] >> 5) & 0xFFFF);
}

/// 0x0F with a class-001 second (fact 279, 552): e<{w1[0], head[31:29]}> <- #head[20:5];
/// with that index 0, s<head[24:21]> <- e<w1[20:17]>, + 1 when w1[2].  Fact 827: p<w1[28:25]>
/// <- 1 iff R<head[28:25]> and R<w1[12:9]> are both 0 (no 16- or 24-bit sum); 1528: R<head[28:25]>
/// alone with w1[14:13] = 11.  1363: with
/// w1[16:15] = 11 it also stores Y:[e<w1[20:17]>] <- s<w1[24:21]> (16 bits), e read before the
/// bundle's e write, as fact 47's wr syllable.
pub fn execSte(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    // 1363: five 4002xxxf 20x58000 words in a longer program stored s2 / s3 / s4 at Y:[e2] before moving e2
    // (0xE0, 0, 8, 3, 5 landed where silicon had them). 1378 (mk152): the store holds for any w1[14:0]:
    // #230's w1[14:0] = 0 gate dropped real stores (20a78202 at 66a5dacf 20a78202..76a5da6f 20a78202,
    // 20b18084 at 80a5d82f 20b18084, 202b80c4 at a025d8cf 202b80c4 in a longer program; kit 152: old s1 to
    // the old e5, as 1363).
    if ((w1 >> 15) & 3 == 3) {
        // 1723 (ck146): the source is 4 bits, w1[25] being the p field's: b820100f 2a2bed24 stores s1, the
        // group count 40002aa9 reads back.
        const src: u32 = (w1 >> 21) & 0xF;
        state.putY(gpa, state.e[(w1 >> 17) & 0xF], state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
    }
    const p_dest: u32 = (w1 >> 25) & 0xF;
    if (p_dest != 0) {
        const ra = state.r[(bundle[0] >> 25) & 0xF];
        // 827's word (w1[14:13] = 00) alone takes a second R.
        const both = (w1 >> 13) & 3 == 0;
        const rb = state.r[(w1 >> 9) & 0xF];
        // 2030 (kits 657 to 696; takes in 1528, 1958): the AGU's compare, w1[14:10] of R<head[28:25]> on A0: 24, 26 and 27.
        state.p[p_dest] = @intFromBool(if (both) ra == 0 and rb == 0 else agu_zig.aguFlag(state, (w1 >> 10) & 0x1F, 0, ra));
    }
    const dest: u32 = ((w1 & 1) << 3) | (bundle[0] >> 29);
    if (dest != 0) {
        // 1364, 1369 (mk135, mk147): 757's s mux runs on class-001 seconds too: s<h[24:21]> <- by
        // w1[2:1]: 1 R<h[28:25]> (R1 / R3 / R12 / R11 seeds landed in s5), 2 e<w1[8:5]> read before
        // the e write (old e5 / e3).  Mux 3 is unmeasured here: no s write.
        const hs: u32 = (bundle[0] >> 21) & 0xF;
        const ri: u32 = (bundle[0] >> 25) & 0xF;
        const ei: u32 = (w1 >> 5) & 0xF;
        // Its value is the address unit's (2145, 2152, 2174); the operands no field names keep the s (552).
        const names = switch ((w1 >> 1) & 0xF) {
            0 => (w1 >> 17) & 0xF != 0,
            1 => ri != 0,
            2 => w1 & 0x200 != 0 or ei != 0 or (w1 >> 15) & 3 == 3,
            else => true,
        };
        const mux_v: ?u32 = if (names) try steStep(state, bundle) else null;
        state.sendE0(try steSent(state, bundle));
        state.setE(dest, (bundle[0] >> 5) & 0xFFFF);
        if (hs != 0) if (mux_v) |v| {
            state.setS(hs, v);
        };
        return;
    }
    // 2145: under mux 2 e<w1[8:5]>, as with an e.
    const ei = (w1 >> 5) & 0xF;
    if ((w1 >> 1) & 3 == 2 and ei != 0) return state.setS((bundle[0] >> 21) & 0xF, state.e[ei]);
    state.setS((bundle[0] >> 21) & 0xF, (state.e[(w1 >> 17) & 0xF] +% ((w1 >> 2) & 1)) & 0xFFFF);
}

/// The address unit of a class-001 second (2174, kit 753): fn w1[4:1] of x = e<w1[20:17]> and y = R<h[28:25]>, AGU10 with
/// w1[9], else AGU10Q with q = e<w1[8:5]>.
fn steStep(state: *const State, bundle: []const u32) RunError!u32 {
    const w1 = bundle[1];
    const fn_op = (w1 >> 1) & 0xF;
    const x = state.e[(w1 >> 17) & 0xF];
    const y = state.r[(bundle[0] >> 25) & 0xF];
    if ((w1 >> 9) & 1 == 1) return if (fn_op == 8) 0 else agu_zig.agu10ImmEval(fn_op, x, y, 0);
    return agu_zig.agu10qEval(fn_op, x, y, state.counterE((w1 >> 5) & 0xF));
}

/// What it sends e0 (2171, kit 753): that value, or with w1[9] the count of e<w1[8:5]>.
fn steSent(state: *const State, bundle: []const u32) RunError!u32 {
    const w1 = bundle[1];
    const step = try sentTo(0, steStep(state, bundle));
    if ((w1 >> 9) & 1 == 0) return step;
    return agu_zig.countStep((w1 >> 1) & 0xF, state.e[(w1 >> 5) & 0xF], state.r[(bundle[0] >> 25) & 0xF], step);
}

/// 0x0F with a class-011 second (fact 757): e<{w1[0], head[31:29]}> <- #head[20:5]; when
/// head[24:21] != 0, s<head[24:21]> <- 326's mux on w1[2:1] (0, R<head[28:25]>, e<w1[8:5]>, 0).
/// Measured with w1[16:15] = 00 only (no store); the store forms and index 0 are refused.
pub fn execSte011(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    if ((w1 >> 15) & 3 != 0) return RunError.UnknownForm;
    const dest: u32 = ((w1 & 1) << 3) | (h >> 29);
    if (dest == 0) return RunError.UnknownForm;
    const s_dest: u32 = (h >> 21) & 0xF;
    const s_val: u32 = switch ((w1 >> 1) & 3) {
        1 => state.r[(h >> 25) & 0xF],
        2 => state.e[(w1 >> 5) & 0xF],
        else => 0,
    };
    state.setE(dest, (h >> 5) & 0xFFFF);
    state.setS(s_dest, s_val);
}

test "st.y writes the lane's V register to Y memory" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.v[2] = 2; // silicon default for lane 2 per fact 21
    state.cur_lane = 2;

    const b = try asm_mod.assembleOne("st.y Y:0x200");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 2), state.getY(0x200).?);
}

test "stY S[16:15] = 10 writes e1 only; x0e mux 0 sel 7 is 0; jmp mode 15 on p clear falls through (fact 972)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x201ff84f, 0x20030000 });
    try testing.expectEqual(@as(u32, 0xFFC2), state.e[1]);
    for ([_]u8{ 0, 1 }) |pv| {
        state.p[10] = pv;
        state.s[1] = 0x123;
        try executeBundle(testing.allocator, &state, &.{ 0x4020000e, 0x0af48000 });
        try testing.expectEqual(@as(u32, 0), state.s[1]);
    }
    state.p[14] = 0;
    try executeBundle(testing.allocator, &state, &.{0x79e0008b});
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[14] = 1;
    // 1247: taken on p set, to q + imm, arming the halt deadline.
    try executeBundle(testing.allocator, &state, &.{0x79e0008b});
    try testing.expectEqual(@as(?i32, 4), state.pending_jmp_offset);
    try testing.expect(state.arm_now);
    state.pending_jmp_offset = null;
    state.arm_now = false;
}

test "an st pair copies R6 into s6 (fact 989)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[6] = 0x777;
    state.e[1] = 0x555;
    state.s[12] = 0x666;
    try executeBundle(testing.allocator, &state, &.{ 0x2cc5d9cf, 0x20000202 });
    try testing.expectEqual(@as(u32, 0x777), state.s[6]);
}

test "0000000f clears R5 and e2, 27c401f2 sets p1 with R7 (fact 1151)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x2462;
    state.r[5] = 0x5AF;
    try executeBundle(testing.allocator, &state, &.{ 0x0000000F, 0xA0202810 });
    try testing.expectEqual(@as(u32, 0), state.e[2]);
    try testing.expectEqual(@as(u32, 0), state.r[5]);
    state.e[15] = 0x26DF;
    try executeBundle(testing.allocator, &state, &.{ 0x27C401F2, 0x22F80068 });
    try testing.expectEqual(@as(u32, 0x26E0), state.r[7]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "0000000f a0205828 clears R11 and e5 (1410, mk188)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[11] = 0x300B;
    state.e[5] = 0x1050;
    state.r[3] = 0x1030;
    try executeBundle(testing.allocator, &state, &.{ 0x0000000F, 0xA0205828 });
    try testing.expectEqual(@as(u32, 0), state.r[11]);
    try testing.expectEqual(@as(u32, 0), state.e[5]);
    try testing.expectEqual(@as(u32, 0x1030), state.r[3]);
}

test "an s0 store writes 0 right after rimm, and after an x02 store what that one sent (2107, 2145)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[2] = 0x300;
    state.s[5] = 0x7ABCDE;
    const stx0: u32 = 0x4030000A | 2 << 11;
    const rimm = try asm_mod.assembleOne("rimm R5, #0x1234");
    try executeBundle(testing.allocator, &state, rimm.slice());
    try executeBundle(testing.allocator, &state, &.{stx0});
    try testing.expectEqual(0, state.getX(0x300));
    const pks5 = try asm_mod.assembleOne("x02.vs s0, A2, A2, A0, A2, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #5, #0, #0, R0");
    const pks0 = try asm_mod.assembleOne("x02.vs s0, A2, A2, A0, A2, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, #0, R0");
    try executeBundle(testing.allocator, &state, pks5.slice());
    try testing.expectEqual(@as(?u32, 0x7ABCDE), state.readX(0x300));
    try executeBundle(testing.allocator, &state, pks0.slice());
    try executeBundle(testing.allocator, &state, (try asm_mod.assembleOne("alu s0, s0, s0, #0")).slice());
    try executeBundle(testing.allocator, &state, pks0.slice());
}

test "080268af a0088128 writes e5 <- e1 + 1 and 88004804 00000581 .. steps e5 down (1489, 1490)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    state.e[5] = 0x1050;
    try executeBundle(testing.allocator, &state, &.{ 0x080268AF, 0xA0088128 });
    try testing.expectEqual(@as(u32, 0x1011), state.e[5]);
    try executeBundle(testing.allocator, &state, &.{ 0x88004804, 0x00000581, 0x0000C000, 0xCAE00000, 0x00004002, 0x03000000 });
    try testing.expectEqual(@as(u32, 0x1010), state.e[5]);
}

test "class 001's s muxes 2 and 3 step and negate e<w1[20:17]> (2152, kit 746)" {
    for ([_]struct { low: u32, want: u32 }{
        .{ .low = 2 << 1, .want = 0 },
        .{ .low = 2 << 1 | 3 << 5, .want = 0x860 },
        .{ .low = 2 << 1 | 1 << 9, .want = 0x961 },
        .{ .low = 3 << 1, .want = 0xF6A0 },
        .{ .low = 3 << 1 | 1 << 9, .want = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x860;
        state.e[11] = 0x960;
        try execSte(testing.allocator, &state, &.{ 0x4060000F, 1 << 29 | 3 << 15 | 11 << 17 | c.low });
        try testing.expectEqual(c.want, state.s[3]);
    }
}
