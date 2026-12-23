//! The bundles of one or two syllables that their first word mostly decides.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguXrEval = agu_zig.aguXrEval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const peak1800 = num_zig.peak1800;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;
const execAset0b = scalar_zig.execAset0b;
const execBr = scalar_zig.execBr;
const execJmp = scalar_zig.execJmp;
const execLde = scalar_zig.execLde;
const execPar = scalar_zig.execPar;
const execPlog = scalar_zig.execPlog;
const execPtst = scalar_zig.execPtst;
const execRagu0c = scalar_zig.execRagu0c;
const execRop = scalar_zig.execRop;
const execStk = scalar_zig.execStk;
const execZmv = scalar_zig.execZmv;

const slots_zig = @import("slots.zig");
const byForm = slots_zig.byForm;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const x0e_zig = @import("x0e.zig");
const execLd0e = x0e_zig.execLd0e;
const execPsel = x0e_zig.execPsel;
const execX0E = x0e_zig.execX0E;

const x0f_zig = @import("x0f.zig");
const execRimm = x0f_zig.execRimm;
const execSte = x0f_zig.execSte;
const execSte011 = x0f_zig.execSte011;
const execStx0f = x0f_zig.execStx0f;

const x11_zig = @import("x11.zig");
const execJr2 = x11_zig.execJr2;

const x13_zig = @import("x13.zig");
const execMul13 = x13_zig.execMul13;
const execX13Agu = x13_zig.execX13Agu;
const execX13St = x13_zig.execX13St;

/// The class-05 words.
pub fn run05(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1800 (1070): c682ad45 is s5 <- max(s5, s1), signed (kit 613), the peak of the scan before a scaled
    // pass.  Only that word.
    if (wordsEq(bundle, &.{0xC682AD45})) {
        state.s[5] = peak1800(state);
        return;
    }
    // The class-05 ALU word with its [25:19] modifiers (fact 65-67).
    if ((head >> 30) == 1) return execAlu(gpa, state, head);
    return byForm(gpa, state, bundle);
}

/// The lde words.
pub fn run06(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // lde with [31] = 1 (fact 280): same fields as class 01x.
    if ((head >> 30) == 0b11) return execLde(gpa, state, head);
    // lde class 101 (fact 479): e<h[29:26]> <- #h[20:5]; h[29] = 1 makes it e8..e15.
    // The halt-deadline arm is the runner's.
    if ((head >> 29) == 0b101) return execLde(gpa, state, head);
    return byForm(gpa, state, bundle);
}

/// The rop words.
pub fn run07(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // rop at classes 011 and 100 (fact 281, 285): s<[29:26]>. 1581 (kit 437): class 110 is rop too: cc2c2107
    // s3 <- e8 + R1 through AGU10 fn 6 (0x4081 / 0x1A11 under two seed sets).
    if (((head >> 29) == 0b011 or (head >> 29) == 0b100 or (head >> 29) == 0b110)) return execRop(gpa, state, head);
    return byForm(gpa, state, bundle);
}

/// The br and stk words.
pub fn run08(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1125, 1126: c0400668 changes no register, p or Y word and falls through (to
    // the next word).  1379 (mk151, mk153): after the e6 count of 00000018 88c00050 800380d9
    // 06000000 it jumps back 8 syllables (to that count) while the count left e6 > 0 (signed 16),
    // with one delay slot run on each taken branch (e6 0 / 1 / 3: 1 / 1 / 3 passes, 0 / 0 / 2 slot
    // runs); 1125's frame, with no count before it, fell through with e6 = 0x1060.  Which p or
    // latch carries the count's flag is OPEN.  Only that word.
    // mk155: after 00023a97 0086ca00 80030300 (e6 <- 0x2F, from a 0x30 field), the loop instead
    // ran 0x30 passes and left e6 = 0xFFFF: that word arms a pass count of e6 + 1, which the
    // branch counts down in place of the e6 test.
    if (wordsEq(bundle, &.{0xC0400668})) {
        const in_loop = state.loop1379_count > 0 or state.loop1379_seen;
        const taken = if (state.loop1379_count > 0) blk: {
            state.loop1379_count -= 1;
            break :blk state.loop1379_count > 0;
        } else state.loop1379;
        if (taken) {
            state.pending_jmp_offset = -8;
            state.jump_one_slot = true;
            state.slot1381 = true;
        } else if (in_loop) {
            // 1381: leaving the loop stores the last read once more at e3, without a step (0x31
            // cells from 0x30 passes on silicon; kit 154's slot_nop: 4 cells, e3 + 3).
            try state.putY(gpa, state.e[3], state.s[1] & 0xFFFF);
        }
        // 1380 (mk156): p5 ends the loop cleared (1 -> 0, armed or not; no other p moved): written
        // with the branch's decision here, after an e6 count or an arm only (1125's c0400668 alone
        // moved no p).  Which field names p5 is OPEN.
        if (in_loop) state.p[5] = @intFromBool(taken);
        state.loop1379 = false;
        state.loop1379_seen = false;
        return;
    }
    if ((head >> 29) == 0b010 and (head >> 5) & 0x30 == 0x30) {
        return execStk(gpa, state, head);
    }
    // 1244: class 010 with op [10:5] = 0x11 or 0x13 (stk's class, not its 0x30 + k) changed no
    // s, e, R or A, no Y at e1 / e3, cleared no p and did not jump (s field 0 and 5).
    if ((head >> 29) == 0b010 and ((head >> 5) & 0x3F == 0x11 or (head >> 5) & 0x3F == 0x13)) return;
    // Every measured br has h[31:30] = 00; c0400668 (h[31:30] = 11) read as one jumped
    // +0x800 into the wrong path, so other classes are refused until measured.
    if (head >> 30 != 0) return RunError.UnknownForm;
    return execBr(gpa, state, head);
}

/// The class-0A words.
pub fn run0A(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    if ((head >> 30) & 1 == 1 and (head >> 20) & 3 == 3) return execPar(gpa, state, head);
    // 889: class-0A words with [30] = 1 and ldy's enable [9] clear read z ([30] = 0 wedges).
    if (bundle.len == 1 and (head >> 30) & 1 == 1 and (head >> 9) & 1 == 0) return execZmv(state, head);
    return byForm(gpa, state, bundle);
}

/// The jmp, plog and lda words.
pub fn run0B(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1088, 1090, 1102, 1105, 1107, 1108: head & 0xFFF07E1F == 0x8010200B is A<head[19:15]> <-
    // Y:[e<head[8:5]>] (16 bits, e and the other A kept).  Measured for A1..A15 through e1, e2, e3, e6, e7,
    // e9, e12.  1134: e13 too (one word loads A9 <- Y:[e13] = 0xE20D; why 1108 read something else is OPEN).
    // 1118: A16 through e1 (read back by stx A16); A18+ and A16 / A17 through another e stay refused.  1481:
    // 8018a02b, A17 through e1, is admitted on the 5-bit field 1118 showed (not measured on its own).
    if (bundle.len == 1 and head & 0xFFF07E1F == 0x8010200B) {
        const dest: u32 = (head >> 15) & 0x1F;
        const src: u32 = (head >> 5) & 0xF;
        const src_ok = switch (src) {
            1, 2, 3, 6, 7, 9, 12, 13 => true,
            else => false,
        };
        if (dest == 0 or dest > 17 or (dest >= 16 and src != 1) or !src_ok) return RunError.UnknownForm;
        state.setA(dest, (state.getY(state.e[src]) orelse 0) & 0xFFFF);
        return;
    }
    const high3: u32 = (head >> 29) & 0x7;
    if (high3 == 0b010 or high3 == 0b011) return execJmp(gpa, state, head);
    if (high3 == 0b001 and (head >> 19) & 1 == 1) return execPlog(gpa, state, head);
    if (high3 == 0b100 or high3 == 0b101) return execAset0b(state, head);
    return byForm(gpa, state, bundle);
}

/// The ragu0c words.
pub fn run0C(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1132, 1133: e848e1ac, ragu0c with R dest 13 and slot 2: R13 <- A14 - R4 (fn 3)
    // and p2 <- the result > 0 signed, 0's taken from execRagu0c's own compare (1725: R13 = 0xC
    // gives p2 = 1 in ck146; 1132's results were negative).
    if (wordsEq(bundle, &.{0xE848E1AC})) {
        const v: u32 = aguXrEval(3, state.readA(14), state.r[4]) & 0xFFFF;
        state.r[13] = v;
        state.p[2] = @intFromBool(sx16(v) > 0);
        return;
    }
    if ((head >> 31) == 1) return execRagu0c(state, head);
    return byForm(gpa, state, bundle);
}

/// The ptst words.
pub fn run0D(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1074, 1107: c923016d writes p2 <- (s4 <= 0, signed 16) and nothing else; s6, the
    // e family and the other p do not feed it.  Only that word.
    if (wordsEq(bundle, &.{0xC923016D})) {
        state.p[2] = @intFromBool(sx16(state.s[4]) <= 0);
        return;
    }
    // ptst at class 011: head[29] is the dest's bit 3 (fact 219).
    if ((head >> 29) == 0b011) return execPtst(gpa, state, head);
    return byForm(gpa, state, bundle);
}

/// The x0E bundles.
pub fn run0E(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1082, 1087: 0680000e 20156200 s2 <- s2 >> 1 (arithmetic: 0x8000 gives 0xC000
    // in the 16 bits read back), s4 <- 0.  Only that word.
    if (wordsEq(bundle, &.{ 0x0680000E, 0x20156200 })) {
        const v: u32 = @as(u32, @bitCast(sx24(state.s[2]) >> 1)) & M24;
        state.s[2] = v;
        state.s[4] = 0;
        return;
    }
    if (bundle.len >= 2) {
        if (head >> 31 == 1) return execLd0e(gpa, state, bundle);
        if ((head >> 25) & 0x3F == 0x23) return execPsel(gpa, state, bundle);
        return execX0E(state, bundle);
    }
    return byForm(gpa, state, bundle);
}

/// The x0F bundles.
pub fn run0F(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    if (bundle.len == 2) {
        const w1 = bundle[1];
        if (w1 >> 29 == 0b001 and (head >> 29) != 0b001) return execSte(gpa, state, bundle);
        if (w1 >> 29 == 0b101 and w1 & 0x00500000 == 0x00500000) return execStx0f(gpa, state, bundle);
        if (w1 >> 29 == 0b101) return execRimm(state, bundle);
        // 757: st.y with a class-011 second; the loop head (0x6044800x) keeps its own row.
        if (w1 >> 29 == 0b011 and head >> 29 != 0b001 and head & 0xFFFFFFF0 != 0x60448000) return execSte011(state, bundle);
    }
    return byForm(gpa, state, bundle);
}

/// The x11 bundles.
pub fn run11(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    // 1386 (mk160): c0903c51 20200003 stores Y:[e1] <- s3 and moves no register.  Only that word.
    if (wordsEq(bundle, &.{ 0xC0903C51, 0x20200003 })) {
        try state.putY(gpa, state.e[1], state.s[3] & 0xFFFF);
        return;
    }
    // jr2 (302, 303, 617): 0x11 + a class-100 second with w1[23:21] = 001.
    if (bundle.len == 2 and bundle[1] >> 29 == 0b100 and (bundle[1] >> 21) & 7 == 1) return execJr2(gpa, state, bundle);
    return byForm(gpa, state, bundle);
}

/// The x13 bundles.
pub fn run13(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        // S class 011 runs as 001 (621).
        if (s_class == 0b001 or s_class == 0b011) return execX13Agu(gpa, state, bundle);
        if (s_class == 0b101) {
            const h13 = bundle[0];
            const code13: u32 = (h13 >> 5) & 0x3F;
            if ((bundle[1] >> 19) & 1 == 1) return execMul13(gpa, state, bundle);
            if (code13 != 0) return execX13St(gpa, state, bundle);
            // mul13 dest field location still open; not yet modelled.
            return RunError.UnknownForm;
        }
    }
    return byForm(gpa, state, bundle);
}

test "A16 loads from Y:[e1] (fact 1118)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x700, 0x0ABC);
    state.e[1] = 0x700;
    try executeBundle(testing.allocator, &state, &.{0x8018202B});
    try testing.expectEqual(@as(u32, 0x0ABC), state.a[16]);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0x8018204B}));
}

test "the scan's peak is a signed maximum (fact 1800, kit 613)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0x100, 0x200, 0x200 }, .{ 0x200, 0x100, 0x200 }, .{ 0xFFFF00, 0x80, 0x80 }, .{ 0x100, 0xFFFF00, 0x100 }, .{ 0x800000, 0x100, 0x100 }, .{ 0xABCDEF, 0x0F0F0F, 0x0F0F0F } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[1] = c[0];
        state.s[5] = c[1];
        try executeBundle(gpa, &state, &.{0xC682AD45});
        try testing.expectEqual(c[2], state.s[5]);
    }
}

test "c923016d sets p2 to s4 <= 0, signed 16 (facts 1074, 1107)" {
    for ([_][2]u32{ .{ 0, 1 }, .{ 0x8000, 1 }, .{ 0xFFFF, 1 }, .{ 1, 0 }, .{ 0x423, 0 }, .{ 0x7FFF, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[4] = c[0];
        state.s[6] = 0x623;
        state.p[2] = @intCast(1 - c[1]);
        try executeBundle(testing.allocator, &state, &.{0xC923016D});
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
        try testing.expectEqual(@as(u8, 0), state.p[1]);
    }
}

test "the A <- Y:[e] form loads A<head[19:15]> through e<head[8:5]> (fact 1108)" {
    for ([_]struct { w: u32, a: u5, e: u4 }{
        .{ .w = 0x8014A0EB, .a = 9, .e = 7 },
        .{ .w = 0x8013A18B, .a = 7, .e = 12 },
        .{ .w = 0x8016212B, .a = 12, .e = 9 },
        .{ .w = 0x8010A04B, .a = 1, .e = 2 },
        .{ .w = 0x8010A0CB, .a = 1, .e = 6 },
        .{ .w = 0x8017202B, .a = 14, .e = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| {
            state.e[k] = @intCast(0x800 + k);
            try state.putY(testing.allocator, @intCast(0x800 + k), @intCast(0xA000 + k));
        }
        state.a[3] = 0xBEEF;
        try executeBundle(testing.allocator, &state, &.{c.w});
        try testing.expectEqual(@as(u32, 0xA000) + c.e, state.a[c.a]);
        if (c.a != 3) try testing.expectEqual(@as(u32, 0xBEEF), state.a[3]);
    }
}

test "the A <- Y:[e] form loads A9 through e13 and refuses A18+ (facts 1108, 1118, 1134, 1481)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x10D0, 0xE20D);
    state.e[13] = 0x10D0;
    try executeBundle(testing.allocator, &state, &.{0x8014A1AB});
    try testing.expectEqual(@as(u32, 0xE20D), state.a[9]);
    state.e[1] = 0x10D0;
    try executeBundle(testing.allocator, &state, &.{0x8018A02B});
    try testing.expectEqual(@as(u32, 0xE20D), state.a[17]);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0x8019202B}));
}

test "A11 loads from Y:[e1] in the 1090 form (fact 1107)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x801;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8015A02B});
    try testing.expectEqual(@as(u32, 0x4321), state.a[11]);
}

test "A8 loads from Y:[e3] (fact 1088)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    try state.putY(testing.allocator, 0x1030, 0xE203);
    try executeBundle(testing.allocator, &state, &.{0x8014206B});
    try testing.expectEqual(@as(u32, 0xE203), state.a[8]);
    try testing.expectEqual(@as(u32, 0x1030), state.e[3]);
}

test "A5 loads from Y:[e1] in the 1090 form (fact 1102)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x801;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8012A02B});
    try testing.expectEqual(@as(u32, 0x4321), state.a[5]);
    try testing.expectEqual(@as(u32, 0), state.a[15]);
}

test "A2 loads from Y:[e1] in the 1090 form (fact 1105)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x800;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8011202B});
    try testing.expectEqual(@as(u32, 0x1234), state.a[2]);
    try testing.expectEqual(@as(u32, 0), state.a[5]);
}

test "A15 loads from Y:[e1] in 1088's form (fact 1090)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x14EF;
    state.e[3] = 0x1030;
    try state.putY(testing.allocator, 0x14EF, 0x0008);
    try executeBundle(testing.allocator, &state, &.{0x8017A02B});
    try testing.expectEqual(@as(u32, 0x0008), state.a[15]);
    try testing.expectEqual(@as(u32, 0), state.a[8]);
}
