//! The x00 to x04 bundles: the words measured whole, then the slots each word field selects.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguXrEval = agu_zig.aguXrEval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const wordsEq = num_zig.wordsEq;

const slots_zig = @import("slots.zig");
const byForm = slots_zig.byForm;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const transform_zig = @import("transform.zig");
const hi1748 = transform_zig.hi1748;
const mul1748 = transform_zig.mul1748;
const pair1748 = transform_zig.pair1748;
const put1748 = transform_zig.put1748;
const rev1758 = transform_zig.rev1758;
const shift1757 = transform_zig.shift1757;
const y8_1610 = transform_zig.y8_1610;

const x00_zig = @import("x00.zig");
const execX00 = x00_zig.execX00;

const x02_zig = @import("x02.zig");
const execX02Mode = x02_zig.execX02Mode;
const x02Common = x02_zig.x02Common;
const x02YSide = x02_zig.x02YSide;

const x03_zig = @import("x03.zig");
const execX03Agu = x03_zig.execX03Agu;
const execX03Mode0 = x03_zig.execX03Mode0;
const execX03Xrd = x03_zig.execX03Xrd;
const x03AIndex = x03_zig.x03AIndex;
const x03AluValue = x03_zig.x03AluValue;
const x03CondJump = x03_zig.x03CondJump;
const x03ProductHigh = x03_zig.x03ProductHigh;
const x03ProductLow = x03_zig.x03ProductLow;
const x03RYRead = x03_zig.x03RYRead;

const x04_zig = @import("x04.zig");
const execX04Agu = x04_zig.execX04Agu;

/// The x00 and x01 bundles.
pub fn runX00(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    // 1138, 1140: the 7-syllable word below clears s4, s6, s7, A4 and R9, writes e2 <- e3 - 1 and
    // sets p9, on both seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 })) {
        state.e[2] = (state.e[3] -% 1) & 0xFFFF;
        state.s[4] = 0;
        state.s[6] = 0;
        state.s[7] = 0;
        state.setA(4, 0);
        state.r[9] = 0;
        state.p[9] = 1;
        return;
    }
    // 1142, 1143: the x00 bundle below jumps to q + 0x6EF on p3 (relative: W 0x2000 and 0x2100;
    // only p3 of p1..p8 alone takes it; delay slots unmeasured, fact 94's two); clears s1, s4,
    // s6 and e6; s8 <- low 16 bits of s7 * s8 and s7 <- bits 31:24 of it (both seed sets
    // positive); p1 <- 1, p8 <- 0.  1145: R8 and e1 <- Y:[0] (the R slot's index-0 read, 516;
    // 3 and 0x5A5B stored just before were read back).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 })) {
        const y0: u32 = (state.getY(0) orelse 0) & 0xFFFF;
        const a: u64 = state.s[7] & M24;
        const b: u64 = state.s[8] & M24;
        if (a & 0x800000 != 0 or b & 0x800000 != 0) return RunError.UnknownForm;
        const prod: u64 = a * b;
        if (state.p[3] != 0) state.pending_jmp_offset = 0x6EF;
        state.s[1] = 0;
        state.s[4] = 0;
        state.s[6] = 0;
        state.e[6] = 0;
        state.s[8] = @intCast(prod & 0xFFFF);
        state.s[7] = @intCast((prod >> 24) & 0xFF);
        state.e[1] = y0;
        state.r[8] = y0;
        state.p[1] = 1;
        state.p[8] = 0;
        return;
    }
    // 0x01's head[31] is inert and head[30:27] is its R slot's y index (fact 320).
    if (bundle.len == 7) {
        try execX00(gpa, state, bundle);
        // 1223: the x01 words with w3 = 0x000280A0, w4 = 0x00040002 (norm, selneg) also step
        // A5 by 2 (0x7FFE -> 0x8000, no wrap).  Which syllable does it is not isolated.
        if (bundle[0] & 0x1F == 0x01 and bundle[3] == 0x000280A0 and bundle[4] == 0x00040002) state.setA(5, state.readA(5) +% 2);
        return;
    }
    return byForm(gpa, state, bundle);
}

/// The x02 bundles.
pub fn runX02(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 6) return byForm(gpa, state, bundle);
    if (try x02Slots(gpa, state, bundle)) return;
    // 1056: 00000002 40000110 03060000 100309a3 000a1808 00001e00, any p:
    // s1 <- Y:[e2] << 8 and e2 += 1, A3 += 1, A2 <- A13 + rev(the new A3) (1758).  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x00000002, 0x40000110, 0x03060000, 0x100309A3, 0x000A1808, 0x00001E00 })) {
        const e2: u32 = state.e[2];
        const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
        state.s[1] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.setA(2, (rev1758(a3, state.r[6]) +% state.a[13]) & 0xFFFF);
        state.setA(3, a3);
        return;
    }
    // 1055: 000000e2 00000110 04402001 13033da3 88d85843 00001e80, any p:
    // s8 <- Y:[e2] << 8 and e2 += 1, s2 <- s2 >> s3 (1757), e6 <- e6 - 1, A15 <- A13 + rev(A3)
    // (1758: kits 598, 601: A3's low R6 bits reversed, the rest kept), operands
    // read first; p1 <- (new e6 > 0, signed 16 bits) (1063).  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 })) {
        const e2: u32 = state.e[2];
        const a15: u32 = (rev1758(state.readA(3), state.r[6]) +% state.readA(13)) & 0xFFFF;
        state.s[8] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.s[2] = shift1757(state.s[2], state.s[3]);
        const e6: u32 = (state.e[6] -% 1) & 0xFFFF;
        state.e[6] = e6;
        state.setA(15, a15);
        state.p[1] = @intFromBool(sx16(e6) > 0);
        return;
    }
    return byForm(gpa, state, bundle);
}

/// An x02 bundle's common slots and its mode's; true when a mode took it.
fn x02Slots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    const head = bundle[0];
    // The X store and the immediate/yd R source (fact 513) latch before the mode's
    // slots write and land after them.
    const y_side: u32 = x02YSide(state, bundle) & 0xFFFF;
    const common = try x02Common(state, bundle);
    const handled = try execX02Mode(gpa, state, bundle);
    try common.apply(gpa, state);
    // 1527 (census t1): mode 6 with w5[18] also runs the A slot's yd write, A<w2[21:17]> <- the fresh Y
    // word (00001802 00000000 ..: A1 = R2's word).  Mode 6's A slot otherwise is OPEN. 1541 (kit 389):
    // mode 1 too (00000162 00000000 ..: A2 = s2 = Y:[e7], two seeds, two patterns), with the fresh read
    // w5[12] only: 00000002 00000310 ..'s mode-1 00000002 00000310 00040000 10080000 00000808 c1040800
    // (w5[12] = 0) leaves A2 alone (ck22 at 40229a07).
    const mode: u32 = (bundle[4] >> 11) & 7;
    if ((mode == 6 or mode == 1) and (bundle[5] >> 18) & 1 == 1 and (bundle[5] >> 12) & 1 == 1 and (bundle[2] >> 17) & 0x1F != 0)
        state.setA((bundle[2] >> 17) & 0x1F, y_side);
    // 1314 (mk79): 00a75c02 20000110 00000000 03000000 40021028 e0020604 also loads
    // e2 <- #head[26:11], whatever e2 and s5 held (two seed sets).  Which
    // field names e2 is OPEN.  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x00A75C02, 0x20000110, 0x00000000, 0x03000000, 0x40021028, 0xE0020604 })) state.e[2] = (head >> 11) & 0xFFFF;
    // 1318: 01764c02 00000118 00002000 01800000 00001028 e0020000 also sets p1 <- 1 whatever R2 / R12 hold (four rows from p all 0); s5 <- e3 is x17's own.
    // Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000 })) state.p[1] = 1;
    return handled;
}

/// The x03 bundles.
pub fn runX03(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 6) return byForm(gpa, state, bundle);
    // 1058: c0000003 00002003 01400a42 0000300c 00042a38 00040102, any p:
    // s5:s4 <- 2 * s1 * s2 (1758), s7 <- X:[A15] (A15 kept), A12 += 2, operands
    // read first.  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0xC0000003, 0x00002003, 0x01400A42, 0x0000300C, 0x00042A38, 0x00040102 })) {
        const x: u32 = (state.readX(state.readA(15)) orelse 0) & M24;
        put1748(state, 5, 4, mul1748(state.s[1], state.s[2]));
        state.s[7] = x;
        state.setA(12, (state.a[12] +% 2) & 0xFFFF);
        return;
    }
    // 1053: 00000003 2000f300 01580270 10001401 00020818 20900d00, any p: s1 <- 2 * s3 * s8 - s1:s6 (1759),
    // s3 <- e2 + R2, A12 <- A1, A5 <- A1 + 1, operands read first.  Only that word.
    if (wordsEq(bundle[0..6], &.{ 0x00000003, 0x2000F300, 0x01580270, 0x10001401, 0x00020818, 0x20900D00 })) {
        const s1: u32 = hi1748(mul1748(state.s[3], state.s[8]) - pair1748(state, 1, 6));
        const s3: u32 = (state.e[2] +% state.r[2]) & M24;
        const a1: u32 = state.readA(1);
        state.s[1] = s1;
        state.s[3] = s3;
        state.setA(12, a1);
        state.setA(5, (a1 +% 1) & 0xFFFF);
        return;
    }
    // 1110, 1111: this word jumps to q - 10 on p7 (the x03 layout) and sets e9 <- e2 + R6,
    // A6 += 1, s2 <- 0, operands read first.  Its s1 write is OPEN (kept).  Only that word.
    if (wordsEq(bundle, &.{ 0x40008003, 0x1FD8A348, 0x180C0424, 0x10000006, 0x00000000, 0x0195C008 })) {
        if (state.p[7] != 0) state.pending_jmp_offset = -10;
        state.e[9] = (state.e[2] +% state.r[6]) & 0xFFFF;
        state.setA(6, (state.a[6] +% 1) & 0xFFFF);
        state.s[2] = 0;
        return;
    }
    // 1695 (kit 560): 00000003 60180002 18108000 49000008 00004829 201d0000 is 00000003 60000002 ..'s word
    // with the jump at + 6 (00000003 60300002 ..'s is + 0xC) and s5 <- e9 beside it.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000003, 0x60180002, 0x18108000, 0x49000008, 0x00004829, 0x201D0000 })) {
        const e9 = state.e[9];
        try executeBundle(gpa, state, &.{ 0x00000003, 0x60180002, 0x18108000, 0x01000008, 0x00004001, 0x001D0000 });
        state.s[5] = @intCast(sx16To24(e9));
        return;
    }
    try x03CondJump(state, bundle);
    // 1675 (kit 549, retracting 1325's single slot): 0d5001c3 00240040 18190000 00000000 00000000
    // 80008030 (jump +9 on p2 set) runs two delay bundles like the others.  In the slot of a taken jump
    // (4862ac2b) its second is the first bundle at that jump's target.
    const w4_mode: u32 = (bundle[4] >> 11) & 0x7;
    const agu = if (w4_mode == 5 or w4_mode == 0) x03_zig.x03EAgu(state, bundle) else null;
    defer if (agu) |w| {
        if (w.e != 0) state.e[w.e] = w.value;
        if (w.r != 0) state.r[w.r] = w.value;
    };
    try x03RYRead(state, bundle);
    switch (w4_mode) {
        5 => return x03Tap(gpa, state, bundle),
        0 => return x03Plain(gpa, state, bundle),
        else => if (try x03Lane(state, bundle, w4_mode)) return,
    }
    return byForm(gpa, state, bundle);
}

/// w4 mode 5: the MAC row, its products and the ALU slot beside the X read.
fn x03Tap(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // The repeat class w2[31:29] = 011 runs the MAC row once and hangs later (673).
    if (bundle[2] >> 29 == 3) return RunError.UnknownForm;
    // The product low half runs beside the Xrd path (603), reading before it writes.
    if ((bundle[4] >> 7) & 0xF != 0 and (bundle[5] >> 6) & 1 == 1) return RunError.UnknownForm;
    // The w2[12:9] high dest is live here too (604, 605).
    const phi = try x03ProductHigh(state, bundle);
    const plo = try x03ProductLow(state, bundle);
    // 1238: with w5[19:18] = 2 or 3 (the tap's own is 1) and head[31:30] = 3 the tap
    // loaded X:[A1], not A<{w1[2:0], head[31:30]}>: refused.
    if ((bundle[5] >> 18) & 3 > 1 and head >> 30 != 0) return RunError.UnknownForm;
    // 1238: the head's ALU slot (x03.alu's fields) runs beside the tap, reading first.
    const alu = try x03AluValue(state, bundle);
    const e_pre = state.e;
    try execX03Xrd(gpa, state, bundle);
    try execX03Agu(gpa, state, bundle, e_pre);
    // 1157, 1158: p<w2[16:13]> <- 1 whatever the operands (A6 <- A14 + 0 with A14 = 0,
    // = A6, > 0, < 0; w2[16:13] = 5 moved it to p5).  Measured on that agu word only.
    const pd: u32 = (bundle[2] >> 13) & 0xF;
    if (pd != 0) state.p[pd] = 1;
    if (phi) |w| state.s[w.dest] = w.value;
    if (plo) |w| state.s[w.dest] = w.value;
    if (alu) |w| state.s[w.dest] = w.value;
}

/// w4 mode 0, and the step of the X store's A.
fn x03Plain(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    // 1842 (kit 629): with w5[8] = 1 the tap's A steps run here too, their operands read first.
    if ((bundle[5] >> 8) & 1 == 1) {
        var pre = state.*;
        try execX03Mode0(gpa, state, bundle);
        try execX03Agu(gpa, &pre, bundle, pre.e);
        for ([_]u32{ (bundle[2] >> 17) & 0x1F, (bundle[3] >> 10) & 0x1F }) |k| if (k != 0) state.setA(k, pre.readA(k));
    } else try execX03Mode0(gpa, state, bundle);
    // w3[31] is the counter's index bit, not a repeat (679): one pass.  Loops are
    // x03CondJump's jumps.  With w2[28] = 1 the X store post-increments its A on every
    // pass (675, 679); the field is not separated from the jump.  The step is agu_xr
    // fn w2[26:22] with r = R<w5[25:22]>: 0 x + 1, 1 x - 1, 2 x + r, 3 x - r (741).
    if ((bundle[2] >> 28) & 1 == 1 and ((bundle[5] >> 18) & 3) == 3) {
        const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
        if (fn_op > 3) return RunError.UnknownForm;
        const ai = x03AIndex(bundle);
        state.setA(ai, aguXrEval(fn_op, state.a[ai], state.r[(bundle[5] >> 22) & 0xF]));
    }
}

/// w4 modes 1 to 4: a read of the Y lane or an e into s<w4[6:3]>; false for the rest.
fn x03Lane(state: *State, bundle: []const u32, w4_mode: u32) RunError!bool {
    // Y path (w5[21] = 1): the read enters the 24-bit lane as D << 8;
    // mux 011 takes lane[15:0], mux 100 lane[16:1] (fact 236).
    // With w5[1] = 0 and w5[21] = 0 the lane takes yd instead of a fresh read (565).
    const yd_lane = (bundle[5] >> 1) & 1 == 0 and (bundle[5] >> 21) & 1 == 0;
    if ((w4_mode == 3 or w4_mode == 4) and ((bundle[5] >> 21) & 1 == 1 or yd_lane)) {
        const dest_s: u32 = (bundle[4] >> 3) & 0xF;
        const src_e: u32 = (bundle[3] >> 27) & 0xF;
        const d: u32 = (if (yd_lane) state.yd else state.getY(state.e[src_e]) orelse 0) & 0xFFFF;
        state.yd = d;
        const lane: u32 = (d << 8) & M24;
        const v: u32 = if (w4_mode == 3) lane & 0xFFFF else (lane >> 1) & 0xFFFF;
        if (dest_s != 0) state.s[dest_s] = v;
        return true;
    }
    // w4 mux 001 / 010 with w5[29:28] = 11: s<w4[6:3]> <- Y:[e<w3[30:27]>] with w5[21],
    // else yd (602, 565's rule).  The fresh read sets yd (after 602).  Mode 1 extends the sign to 24 bits, mode 2
    // does not (1844, kit 633: 0xFFDA, 0x8000 and 0x7FFF; five other bits flipped do nothing).
    if ((w4_mode == 1 or w4_mode == 2) and ((bundle[5] >> 28) & 0x3) == 0b11) {
        const dest_s: u32 = (bundle[4] >> 3) & 0xF;
        const fresh = (bundle[5] >> 21) & 1 == 1;
        const v: u32 = if (fresh) (state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0) & 0xFFFF else state.yd;
        if (fresh) state.yd = v;
        if (dest_s != 0) state.s[dest_s] = if (w4_mode == 1) @intCast(sx16To24(v)) else v;
        return true;
    }
    // w4 mux 001 / 010 with w5[29:28] = 10: s<w4[6:3]> <- e<w3[30:27]>, or e<w3[26:23]>
    // with w1[8] (fact 190 / own-x03esrc; 519, 2 of 3 rows).
    if ((w4_mode == 1 or w4_mode == 2) and ((bundle[5] >> 28) & 0x3) == 0b10) {
        const dest_s: u32 = (bundle[4] >> 3) & 0xF;
        const alt = (bundle[1] >> 8) & 1 == 1;
        const src_e: u32 = if (alt) (bundle[3] >> 23) & 0xF else (bundle[3] >> 27) & 0xF;
        // 519: w1[8] with index 0 read 0x3422, not e0 (OPEN)
        if (alt and src_e == 0) return RunError.UnknownForm;
        if (dest_s != 0) state.s[dest_s] = state.e[src_e];
        return true;
    }
    return false;
}

/// The x04 bundles.
pub fn runX04(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 6) return byForm(gpa, state, bundle);
    // 1044: a0000004 00000582 00060000 00280003 00102828 09404000, any p: s5 <- X:[A8] (A8 kept), e5 <-
    // R4, A3 <- A3 + 1, R5 <- the new A3, operands read first.  Only that word is admitted. 1802 (kit
    // 609): a0000004 00000582 .., the scaled pass's: s4 for s5 and R3 for R5.
    if (wordsEq(bundle, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00180003, 0x00102820, 0x09404000 })) {
        const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
        const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
        state.s[4] = x;
        state.e[5] = state.r[4];
        state.setA(3, a3);
        state.r[3] = a3;
        return;
    }
    if (wordsEq(bundle[0..6], &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00280003, 0x00102828, 0x09404000 })) {
        const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
        const r4: u32 = state.r[4];
        const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
        state.s[5] = x;
        state.e[5] = r4;
        state.setA(3, a3);
        state.r[5] = a3;
        return;
    }
    return execX04Agu(gpa, state, bundle);
}

test "x04 a0000004 loads s5 from X:[A8] and steps A3 into R5 (fact 1044)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[8] = 0x280;
    state.a[3] = 0x230;
    state.r[4] = 0x3004;
    try state.putX(testing.allocator, 0x280, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00280003, 0x00102828, 0x09404000 });
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[5]);
    try testing.expectEqual(@as(u32, 0x3004), state.e[5]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x231), state.r[5]);
    try testing.expectEqual(@as(u32, 0x280), state.a[8]);
}

test "00000003 2000f300 negates s1 and copies A1 into A12 and A5 (fact 1053)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.e[2] = 0x1020;
    state.r[2] = 0x3002;
    state.a[1] = 0x210;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x2000F300, 0x01580270, 0x10001401, 0x00020818, 0x20900D00 });
    try testing.expectEqual(@as(u32, 0xFEDD), state.s[1] & 0xFFFF);
    try testing.expectEqual(@as(u32, 0x4022), state.s[3]);
    try testing.expectEqual(@as(u32, 0x210), state.a[12]);
    try testing.expectEqual(@as(u32, 0x211), state.a[5]);
}

test "000000e2 00000110 reads a Y byte through e2 and sets p1 (fact 1055)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.e[6] = 0x1060;
    state.s[2] = 0x223;
    state.s[3] = 3;
    state.r[6] = 10;
    state.a[3] = 2;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x44), state.s[2]);
    try testing.expectEqual(@as(u32, 0x105F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x3D0), state.a[15]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "000000e2 00000110's p1 is the e6 count-down test (fact 1063)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 }, .{ 0xFFFF, 0xFFFE, 0 }, .{ 0x7FFF, 0x7FFE, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[6] = c[0];
        state.p[1] = @intCast(1 - c[2]);
        try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
        try testing.expectEqual(c[1], state.e[6]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "00000002 40000110 reads a Y byte through e2 and steps A3 into A2 (fact 1056)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.a[3] = 0x230;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x40000110, 0x03060000, 0x100309A3, 0x000A1808, 0x00001E00 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[1]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x501), state.a[2]);
}

test "c0000003 00002003 takes the low word of the doubled product and steps A12 (fact 1058)" {
    for ([_][3]u32{ .{ 0x123, 0x223, 0x4DB92 }, .{ 0x777, 0x223, 0x1FE68A }, .{ 0x123, 0x777, 0x10F88A }, .{ 0x47, 0x87, 0x4AE2 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.s[2] = c[1];
        state.s[5] = 0x523;
        state.a[15] = 0x2F0;
        state.a[12] = 0x2C0;
        try state.putX(testing.allocator, 0x2F0, 0x5A3C);
        try executeBundle(testing.allocator, &state, &.{ 0xC0000003, 0x00002003, 0x01400A42, 0x0000300C, 0x00042A38, 0x00040102 });
        try testing.expectEqual(c[2], state.s[4]);
        try testing.expectEqual(@as(u32, 0x5A3C), state.s[7]);
        try testing.expectEqual(@as(u32, 0), state.s[5]);
        try testing.expectEqual(@as(u32, 0x2C2), state.a[12]);
    }
}

test "23000d00 and 40171012 on both seed sets (facts 1138, 1140)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x2493;
    state.s[4] = 0x423;
    state.r[9] = 0x3009;
    try executeBundle(testing.allocator, &state, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 });
    try testing.expectEqual(@as(u32, 0x2492), state.e[2]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
    try testing.expectEqual(@as(u32, 0), state.r[9]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
    state.r[8] = 0x618;
    try executeBundle(testing.allocator, &state, &.{ 0x40171012, 0x2BAD8CD2 });
    try testing.expectEqual(@as(u32, 0x618), state.s[4]);
    try testing.expectEqual(@as(u32, 0x618), state.e[8]);
    try testing.expectEqual(@as(u32, 0x618), state.r[13]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
}

test "the x00 product word's Y:0 load, clears and p3 jump (facts 1142, 1143, 1145)" {
    const w = [_]u32{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0, 0x5A5B);
    state.s[7] = 0x6889;
    state.s[8] = 0x6778;
    state.p[8] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1F38), state.s[8]);
    try testing.expectEqual(@as(u32, 0x2A), state.s[7]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.r[8]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.e[1]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
    try testing.expectEqual(@as(u8, 0), state.p[8]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[3] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x6EF), state.pending_jmp_offset);
}

test "40008003 jumps back on p7 and walks e9 to e2 + R6 (facts 1110, 1111)" {
    for ([_]u8{ 0, 1 }) |p7| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.pc = 0x155F;
        state.p[7] = p7;
        state.e[2] = 0x2000;
        state.r[6] = 0x3006;
        state.a[6] = 0x260;
        state.s[2] = 0x223;
        try executeBundle(testing.allocator, &state, &.{ 0x40008003, 0x1FD8A348, 0x180C0424, 0x10000006, 0x00000000, 0x0195C008 });
        try testing.expectEqual(if (p7 == 1) @as(?i32, -10) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x5006), state.e[9]);
        try testing.expectEqual(@as(u32, 0x261), state.a[6]);
        try testing.expectEqual(@as(u32, 0), state.s[2]);
    }
}
