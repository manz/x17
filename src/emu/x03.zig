//! Low5 0x03.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguXrEval = agu_zig.aguXrEval;

const alu_zig = @import("alu.zig");
const ALU05 = alu_zig.ALU05;
const alu05Eval = alu_zig.alu05Eval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const roundShr = num_zig.roundShr;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const x02_zig = @import("x02.zig");
const mpyOperand = x02_zig.mpyOperand;

const x18_zig = @import("x18.zig");
const SWrite = x18_zig.SWrite;

/// x03 jumps (394, 679, 680, 682): w2[28] = 1 is jr q + sext(w1[28:18]) on p<w5[17:14]>, if set
/// with w2[27] = 1, if clear with w2[27] = 0; w2[31:29] is ignored; p0 reads 1, so k = 0 with
/// w2[27] = 1 always jumps.  w2[28:27] = 01 is unconditional (329).  Two delay slots, both run on every pass of a loop (680).
/// With w2[28] = 1 the e counter e<2*w4[2:0] + w3[31]> <- e<w3[26:23]> - 1 (349) also writes
/// p<w2[16:13]> <- (e_new > 0, signed 16) (915, 922) after the jump has read p, so it sees it one pass late
/// (675): an offset-0 jump on p3 with e = N - 1 and p3 = 1 runs the bundle and its slots N times.
/// Measured on mode-0 rows only.
pub fn x03CondJump(state: *State, bundle: []const u32) RunError!void {
    const w2 = bundle[2];
    const cond = (w2 >> 28) & 1 == 1;
    const sense = (w2 >> 27) & 1 == 1;
    if (!cond and !sense) return;
    const mode: u32 = (bundle[4] >> 11) & 7;
    const off11: u32 = (bundle[1] >> 18) & 0x7FF;
    const off: i32 = @as(i32, @bitCast(off11 << 21)) >> 21;
    if (!cond) {
        // w2[28:27] = 01: unconditional, mode 0 and the tap row (329, 679, 682); a jump to
        // itself runs away.
        if (off == 0 or (mode != 0 and mode != 5)) return RunError.UnknownForm;
        state.pending_jmp_offset = off;
        return;
    }
    const k: u32 = (bundle[5] >> 14) & 0xF;
    // 1337 (mk59, mk99): c0000003 c0000002 b0174000 8080000b 00004000 001e8000 (counter e1 - 1 into p10,
    // offset 0) jumps on p10 SET although w2[27] = 0, reading p10 before the counter writes it
    // (675's one-pass-late read): from p10 = 0 one pass (e1 3 -> 2, p10 <- 1); from p10 = 1 it
    // loops until the count goes negative (e1 3 -> 0xFFFF in four passes, p10 <- 0).  Only that word.
    const set_sense = bundle.len == 6 and bundle[0] == 0xC0000003 and bundle[1] == 0xC0000002 and bundle[2] == 0xB0174000 and
        bundle[3] == 0x8080000B and bundle[4] == 0x00004000 and bundle[5] == 0x001E8000;
    if (set_sense) {
        const p_old = state.p[k] != 0;
        const e_n: u32 = (state.e[(bundle[3] >> 23) & 0xF] -% 1) & 0xFFFF;
        state.e[1] = e_n;
        state.p[10] = @intFromBool(sx16(e_n) > 0);
        if (p_old) state.pending_jmp_offset = 0;
        return;
    }
    // p0 reads 1 here whatever it holds (682).
    const p_set = k == 0 or state.p[k] != 0;
    const taken = p_set == sense;
    if (mode == 5) {
        // The tap row (672) jumps like mode 0, both senses (682).  Its counter does not count
        // (1216, execX03Agu): p<w2[16:13]> <- 1 and e <- 0, so a jump to itself never ends.
        if (off == 0) return if (taken) RunError.RunawayProgram else RunError.UnknownForm;
        if (taken) state.pending_jmp_offset = off;
        return;
    }
    // the counter on modes 1-4, 6, 7 is unmeasured.  1322 (mk85): mode 1 with no counter
    // destination (e index 0, p<w2[16:13]> = p0) jumps like mode 0 (00000003 00680000 18000000
    // 40180000 00000818 30204000: +0x1A on p1 set skipped part of the kit's dump under p all 1 only).
    const no_counter = ((bundle[4] & 7) << 1) | (bundle[3] >> 31) == 0 and (w2 >> 13) & 0xF == 0;
    if (mode == 1 and no_counter) {
        if (off == 0 and taken) return RunError.RunawayProgram;
        if (taken) state.pending_jmp_offset = off;
        return;
    }
    if (mode != 0) return RunError.UnknownForm;
    const e_new: u32 = (state.e[(bundle[3] >> 23) & 0xF] -% 1) & 0xFFFF;
    const ec_dest: u32 = ((bundle[4] & 7) << 1) | (bundle[3] >> 31);
    if (ec_dest != 0) state.e[ec_dest] = e_new;
    // 915, 922: the counter writes p<w2[16:13]> (p3 in 675's loops, p10 and p8 in two measured jrs),
    // read by the jump before the write.  Index 0 writes nothing (p0 reads 1; own-x03jrc).
    const pd: u32 = (w2 >> 13) & 0xF;
    // Without the e write (ec_dest 0) the p8 jr writes 1 whatever e0, s3 or e8 hold (922): the
    // source is OPEN, the measured constant is kept.
    if (pd != 0) state.p[pd] = if (ec_dest == 0) 1 else @intFromBool(sx16(e_new) > 0);
    if (off == 0 and taken and k != pd) return RunError.RunawayProgram;
    if (taken) state.pending_jmp_offset = off;
}

fn execX03Mpy(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 6) return RunError.UnknownForm;
    const w1 = bundle[1];
    const w2 = bundle[2];
    const dest_s: u32 = (w2 >> 9) & 0xF;
    const a_s: u32 = (w2 >> 1) & 0xF;
    const b_s: u32 = (w2 >> 5) & 0xF;
    // w5[6] = 1: the w2 slot reads X:[A<{w1[2:0], head[31:30]}>] instead
    // of multiplying (fact 192 / own-x03xw2).
    if ((bundle[5] >> 6) & 1 == 1) {
        if (dest_s != 0) state.s[dest_s] = state.readX(state.readA(x03AIndex(bundle))) orelse 0;
        return;
    }
    const mode: u32 = (w1 >> 11) & 0x7;
    // Same signedness and scaling bits as 0x02 (fact 185, 191).
    const b15: u32 = (w1 >> 15) & 1;
    const b16: u32 = (w1 >> 16) & 1;
    const av: i64 = mpyOperand(state.s[a_s], b15 != b16);
    const bv: i64 = mpyOperand(state.s[b_s], b15 == 1);
    const prod: i64 = av * bv;
    const p: i64 = if ((w1 >> 17) & 1 == 1)
        prod >> 24
    else
        roundShr(prod, 23);
    if (dest_s != 0) {
        const v: i64 = switch (mode) {
            4 => p,
            // mode 5: P + X; w1[14] = 1 takes X from s<{w2[0], w1[31:29]}>
            // (fact 254 / own-x03xsn, 605); X index 0 is OPEN.
            5 => blk: {
                if ((w1 >> 14) & 1 == 0) return;
                const x_s: u32 = x03AccXIndex(bundle);
                if (x_s == 0) return RunError.UnknownForm;
                break :blk p + @as(i64, state.s[x_s] & M24);
            },
            else => return,
        };
        state.s[dest_s] = @truncate(@as(u64, @bitCast(v)) & M24);
    }
    if (try x03ProductLow(state, bundle)) |w| state.s[w.dest] = w.value;
}

/// x03's accumulate X_hi index {w2[0], w1[31:29]} (605, the store's index).
fn x03AccXIndex(bundle: []const u32) u32 {
    return ((bundle[2] & 1) << 3) | (bundle[1] >> 29);
}

/// x03's high dest beside w4 mode 5 (604, 605): s<w2[12:9]> <- the 40-bit
/// {X_hi : X_lo} op 2ab, [39:24]; X_hi = s<{w2[0], w1[31:29]}>, X_lo = s<w5[12:9]>; op by
/// mode 4 P, 5 X + P, 6 P - X, 7 X - P; w1[15] = 1 adds 2^23 first, 0 floors.  Mode 5 takes
/// X_lo unsigned (670).  Measured with
/// w1[14] = 1 and w1[17:16] = 0 only, the operands signed (0x7000 * -0x123 floors to -1).
/// The running MAC's accumulator (701): 48 bits, hi = acc[47:24] and lo = acc[23:0], both
/// 24-bit, fed back as X = sx24(hi) << 24 + lo (unsigned); 24-bit signed operands, P = 2ab.
/// The sum saturates at both ends of [-2^47, 2^47 - 1] (701, 702).
/// Modes 6 / 7 run the same acc as 2ab - X / X - 2ab (737).
pub fn mac48(mode: u32, x_hi: u32, x_lo: u32, a: u32, b: u32) i64 {
    const x: i64 = (@as(i64, sx24(x_hi)) << 24) + (x_lo & M24);
    const p: i64 = 2 * @as(i64, sx24(a)) * sx24(b);
    const acc: i64 = switch (mode) {
        4 => p,
        6 => p - x,
        7 => x - p,
        else => x + p,
    };
    return std.math.clamp(acc, -(@as(i64, 1) << 47), (@as(i64, 1) << 47) - 1);
}

/// x03 modes 4-7 with w1[15] = 0 and w1[17:16] = 0 (670's row): the 701 running MAC;
/// mode 4 starts it, acc = 2ab with the X registers ignored (702); 6 / 7 subtract (737).
fn x03Mac48(state: *const State, bundle: []const u32) RunError!?i64 {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const mode = (w1 >> 11) & 7;
    if (mode < 4 or (w1 >> 14) & 1 == 0 or (w1 >> 15) & 7 != 0) return null;
    const a = state.s[(w2 >> 1) & 0xF];
    const b = state.s[(w2 >> 5) & 0xF];
    if (mode == 4) return mac48(4, 0, 0, a, b);
    const x_hi_s = x03AccXIndex(bundle);
    if (x_hi_s == 0) return RunError.UnknownForm;
    return mac48(mode, state.s[x_hi_s], state.s[(bundle[5] >> 9) & 0xF], a, b);
}

/// The rounded product s<w2[4:1]> * s<w2[8:5]> of mode 4 (185, 191; beside a tap 1842, kit 629).
fn productRounded(state: *const State, bundle: []const u32) u32 {
    const w1 = bundle[1];
    const b15 = (w1 >> 15) & 1 == 1;
    const b16 = (w1 >> 16) & 1 == 1;
    const prod: i64 = mpyOperand(state.s[(bundle[2] >> 1) & 0xF], b15 != b16) * mpyOperand(state.s[(bundle[2] >> 5) & 0xF], b15);
    const p: i64 = if ((w1 >> 17) & 1 == 1) prod >> 24 else roundShr(prod, 23);
    return @truncate(@as(u64, @bitCast(p)) & M24);
}

pub fn x03ProductHigh(state: *const State, bundle: []const u32) RunError!?SWrite {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const dest: u32 = (w2 >> 9) & 0xF;
    if (dest == 0) return null;
    const mode: u32 = (w1 >> 11) & 0x7;
    if ((w1 >> 14) & 1 == 0 and mode == 4) return .{ .dest = dest, .value = productRounded(state, bundle) };
    if ((w1 >> 14) & 1 == 0 or (w1 >> 16) & 3 != 0 or mode < 4) return RunError.UnknownForm;
    if (try x03Mac48(state, bundle)) |acc| return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(acc >> 24)) & M24) };
    const x_hi_s = x03AccXIndex(bundle);
    if (mode != 4 and x_hi_s == 0) return RunError.UnknownForm;
    const a_m: i64 = sx24(state.s[(w2 >> 1) & 0xF]);
    const b_m: i64 = sx24(state.s[(w2 >> 5) & 0xF]);
    // The rounded running sum (w1[15] = 1) is measured with 16-bit magnitudes only.
    if (mode == 5 and (a_m < -0x8000 or a_m > 0x7FFF or b_m < -0x8000 or b_m > 0x7FFF)) return RunError.UnknownForm;
    const prod: i64 = a_m * b_m;
    // Mode 5's X_lo is unsigned 24 (670: X_lo = 0x900000, P = 0 gives hi 0), so (hi, lo) fed
    // back chain exactly with w1[15] = 0; modes 6 and 7 keep 605's signed reading.
    const x_lo_v: u32 = state.s[(bundle[5] >> 9) & 0xF];
    const x_lo: i64 = if (mode == 5) @as(i64, x_lo_v & M24) else sx24(x_lo_v);
    const x: i64 = if (mode == 4) 0 else (@as(i64, state.s[x_hi_s] & 0xFFFF) << 24) + x_lo;
    const acc: i64 = switch (mode) {
        4, 5 => x + prod * 2,
        6 => prod * 2 - x,
        else => x - prod * 2,
    } + if ((w1 >> 15) & 1 == 1) @as(i64, 1 << 23) else 0;
    return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(acc >> 24)) & 0xFFFF) };
}

/// x03's product low half s<w4[10:7]> (191, 603): (X op P) mod 2^24, unmasked (663), P = a * b over
/// s<w2[4:1]>, s<w2[8:5]> (<< 1 unless w1[17]), X = s<w5[12:9]>, op by mode w1[13:11]:
/// 4 P, 5 X + P, 6 P - X, 7 X - P.  w1[14] = 0 is measured for mode 4 only (own-x03plo).
pub fn x03ProductLow(state: *const State, bundle: []const u32) RunError!?SWrite {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const dest: u32 = (bundle[4] >> 7) & 0xF;
    if (dest == 0) return null;
    const mode: u32 = (w1 >> 11) & 0x7;
    if ((w1 >> 14) & 1 == 0 and mode != 4) return RunError.UnknownForm;
    if (try x03Mac48(state, bundle)) |acc| return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(acc)) & M24) };
    const b15: u32 = (w1 >> 15) & 1;
    const b16: u32 = (w1 >> 16) & 1;
    const prod: i64 = mpyOperand(state.s[(w2 >> 1) & 0xF], b15 != b16) * mpyOperand(state.s[(w2 >> 5) & 0xF], b15 == 1);
    const pl: i64 = if ((w1 >> 17) & 1 == 1) prod else prod *% 2;
    const x: i64 = sx24(state.s[(bundle[5] >> 9) & 0xF]);
    const lv: i64 = switch (mode) {
        4 => pl,
        5 => x + pl,
        6 => pl - x,
        7 => x - pl,
        else => return RunError.UnknownForm,
    };
    return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(lv)) & M24) };
}

pub fn execX03Mode0(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const e_w = try x03EWalk(state, bundle);
    const y_st = x03YStore(state, bundle);
    try execX03Mode0Slots(gpa, state, bundle);
    if (y_st) |w| state.putY(gpa, w.addr, w.value) catch return RunError.OutOfMemory;
    if (e_w) |w| state.e[w.dest] = w.value;
}

const EWrite = struct { dest: u32, value: u32 };
const YWrite = struct { addr: u32, value: u32 };

/// Fact 902: with w0[0] = 1 and w5[4] = 1, e<w1[6:3]> <- op w0[25:23] of s<w0[29:26]>:
/// 010 copy, 011 +1, 110 negate.  Op 000, w0[10] (gives 0) and w0[22] (wedges) are refused.
fn x03EWalk(state: *const State, bundle: []const u32) RunError!?EWrite {
    const w0 = bundle[0];
    const dest: u32 = (bundle[1] >> 3) & 0xF;
    if (dest == 0 or w0 & 1 == 0 or (bundle[5] >> 4) & 1 == 0) return null;
    // w0[22] wedged beside 910's plain row; beside a counted jr (w2[28] = 1, the p8 one) it
    // changes nothing (922).
    if ((w0 >> 10) & 1 == 1 or ((w0 >> 22) & 1 == 1 and (bundle[2] >> 28) & 1 == 0)) return RunError.UnknownForm;
    // 1316: op 000 with source s0 loads e<dst> <- Y:[e<dst>] (16 bits, the old e as the address:
    // e8 = 0x2EC7 / 0x7C0 over Y = 0x456 / 0x123).  Op 000 with another
    // source is unmeasured.
    if ((w0 >> 23) & 7 == 0 and (w0 >> 26) & 0xF == 0) return .{ .dest = dest, .value = (state.getY(state.e[dest]) orelse 0) & 0xFFFF };
    return .{ .dest = dest, .value = try walkOp((w0 >> 23) & 7, state.s[(w0 >> 26) & 0xF]) };
}

/// The e walk op (fact 902, 908): 010 copy, 011 +1, 110 negate, 16 bits; others refused.
pub fn walkOp(op: u32, sv: u32) RunError!u32 {
    const v: u32 = switch (op) {
        2 => sv,
        3 => sv +% 1,
        6 => 0 -% sv,
        else => return RunError.UnknownForm,
    };
    return v & 0xFFFF;
}

/// Fact 902 / 898: with w0[0] = 1, w5[13] = w5[21] = 1 and no R read or w5[20] row,
/// Y:[e<w3[30:27]>] <- s<w5[12:9]>, both read before the bundle's writes.
fn x03YStore(state: *const State, bundle: []const u32) ?YWrite {
    const w5 = bundle[5];
    if (bundle[0] & 1 == 0 or (w5 >> 13) & 1 == 0 or (w5 >> 21) & 1 == 0) return null;
    // 1536 (mk385, mk386): w5[20] = 1 stores too: c0000003 .. a2800007 00004002 003ce600 put s3 at Y:[e4]
    // (both seed sets, s3 0x4321 at 0x1040; route Y:[0x13C8] <- 8).
    if ((bundle[3] >> 19) & 0xF != 0) return null;
    return .{ .addr = state.e[(bundle[3] >> 27) & 0xF], .value = state.s[(w5 >> 9) & 0xF] & 0xFFFF };
}

fn execX03Mode0Slots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try execX03XStore(gpa, state, bundle);
    try execX03Alu(gpa, state, bundle);
    try execX03Mpy(gpa, state, bundle);
    return execX03RSlot(gpa, state, bundle);
}

pub fn x03AIndex(bundle: []const u32) u32 {
    return (((bundle[1] & 0x7) << 2) | ((bundle[0] >> 30) & 0x3)) & 0xF;
}

/// w5[19:18] = 11: X:[A<{w1[2:0], head[31:30]}>] <- s<{w2[0], w1[31:29]}>, all 24 bits
/// (fact 255 / own-x03xst, 708).  w5[18] alone stores nothing.
fn execX03XStore(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (((bundle[5] >> 18) & 0x3) != 0b11) return;
    const src_s: u32 = ((bundle[2] & 1) << 3) | ((bundle[1] >> 29) & 0x7);
    try state.putX(gpa, state.readA(x03AIndex(bundle)), state.s[src_s] & M24);
}

/// x03's R slot Y read (fact 519, own-x03ry): w5[21] = 1 with w5[27:26] = 00 gives
/// R<w3[22:19]> <- Y:[e<w3[30:27]>], fresh (w5[21] = 0 keeps the stale latch).  Refused where
/// it is OPEN: beside w5[20] (a row storing Y in the same bundle read 0x1101), at e index 0 (no
/// row measured), and beside the AGU fns 10 / 14 that write the same R.  Nothing
/// else in the bundle reads R, so it lands first.
pub fn x03RYRead(state: *State, bundle: []const u32) RunError!void {
    const w5 = bundle[5];
    const dest_r: u32 = (bundle[3] >> 19) & 0xF;
    if (dest_r == 0 or (w5 >> 21) & 1 == 0 or (w5 >> 26) & 3 != 0) return;
    const idx: u32 = (bundle[3] >> 27) & 0xF;
    const fn_op: u32 = (bundle[1] >> 7) & 0xF;
    if ((w5 >> 20) & 1 == 1 or idx == 0 or fn_op == 10 or fn_op == 14) return RunError.UnknownForm;
    const v: u32 = (state.getY(state.e[idx]) orelse 0) & 0xFFFF;
    state.r[dest_r] = v;
    // 1527 (census t1): A<w2[21:17]> takes the word too (00000003 .. A12 = R12).
    const a_dest: u32 = (bundle[2] >> 17) & 0x1F;
    if (a_dest != 0) state.setA(a_dest, v);
}

/// x03's R slot without w5[20] (fact 250): fn 10 y, fn 14 y + 1 (AGU10B's); other fns
/// write nothing.  w5[27]'s "+1" (265) holds only in fresh state (547): refused.
fn x03RAgu10b(state: *State, bundle: []const u32) RunError!void {
    const dest_r: u32 = (bundle[3] >> 19) & 0xF;
    if (dest_r == 0) return;
    if ((bundle[5] >> 27) & 1 == 1) return RunError.UnknownForm;
    const y_val: u32 = state.r[(bundle[5] >> 22) & 0xF];
    state.r[dest_r] = switch ((bundle[1] >> 7) & 0xF) {
        10 => y_val & 0xFFFF,
        14 => (y_val +% 1) & 0xFFFF,
        else => return,
    };
}

/// 0x03 carries 0x02's R slot (fact 250).  w5[20] = 1 switches it
/// from AGU10B to AGU10 with i = 0 (fact 252 / own-x03ragu10).
fn execX03RSlot(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if ((bundle[5] >> 20) & 1 == 0) return x03RAgu10b(state, bundle);
    const fn_op: u32 = (bundle[1] >> 7) & 0xF;
    const dest_r: u32 = (bundle[3] >> 19) & 0xF;
    const y_r: u32 = (bundle[5] >> 22) & 0xF;
    if (dest_r == 0) return;
    const y_val: u32 = state.r[y_r];
    state.r[dest_r] = switch (fn_op) {
        3 => (y_val +% 1) & 0xFFFF,
        else => return,
    };
}

fn execX03Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (try x03AluValue(state, bundle)) |w| state.s[w.dest] = w.value;
}

/// The head's ALU slot: s<head[18:15]> <- op head[10:5] of s<head[14:11]>, s<head[29:26]>.
pub fn x03AluValue(state: *State, bundle: []const u32) RunError!?struct { dest: u32, value: u32 } {
    const head = bundle[0];
    const dest_s: u32 = (head >> 15) & 0xF;
    const a_s: u32 = (head >> 11) & 0xF;
    const b_s: u32 = (head >> 26) & 0xF;
    const code: u32 = (head >> 5) & 0x3F;
    if (dest_s == 0) return null;
    // w5[16:14] can force an add (569, 570, 606), gated by head[22:19] with no rule: OPEN.
    if ((bundle[5] >> 14) & 7 != 0) return RunError.UnknownForm;
    const av: u32 = if (a_s == 0) 0 else state.s[a_s];
    const bv: u32 = if (b_s == 0) 0 else state.s[b_s];
    return .{ .dest = dest_s, .value = alu05Eval(ALU05[code], sx24(av), sx24(bv)) };
}

/// 0x04 slots, inputs latched (fact 276, 290, 292, 293):
/// R<w3[22:19]> <- w5[27:26] = 01: AGU10[w1[10:7]](y = R<head[30:27]>,
/// i = head[26:11]), 10 = y+i, 11 = y-i; = 00: the Y read.  The Y read is
/// Y:[e<w3[30:27]>] and also goes to s<w4[6:3]> when w5[27:26] = 00.  X store
/// (w5[23:22] = 11) of sx24 s<{w2[0], w1[31:29]}> at X:[A<w4[21:17]>].
/// The multiply's low half as an R slot reads it (fact 516, 522): (a * b)[15:0], the
/// product doubled first unless w1[17].
pub fn productLow(a: u32, b: u32, w1: u32) u32 {
    const prod: u64 = @bitCast(@as(i64, sx24(a)) * sx24(b));
    const sh: u6 = if ((w1 >> 17) & 1 == 1) 0 else 1;
    return @truncate((prod << sh) & 0xFFFF);
}

pub fn execX03Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32, e_pre: [16]u32) RunError!void {
    _ = gpa;
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const fn_op: u32 = (w2 >> 22) & 0x1F;
    const dest_a: u32 = (w3 >> 10) & 0x1F;
    const x_val: u32 = state.readA(w3 & 0x1F);
    const i_val: u32 = ((w5 & 1) << 15) | ((w4 >> 17) & 0x7FFF);
    // Second A dest (fact 193): A<w2[21:17]> <- fn(A<w3[4:0]>) by w2[26:22], fn 5 = x (670),
    // fn 0 = x + 1 (672, the one-bundle tap's pointer step), fns 1-3 agu_xr's x - 1, x + r,
    // x - r with r = R<w5[25:22]> (740, 741); other fns unmeasured. With w5[5] = 1 it is the
    // Y read Y:[e<w3[30:27]>].
    const acp_dest: u32 = (w2 >> 17) & 0x1F;
    // 1206 (inferred): x03.acp from A0 right after a head immediate may read A0 as that
    // immediate (649): refused. The #1 (Y read) form after lde matches x17 at 0, 1 and 2 nops.
    if (acp_dest != 0 and (w5 >> 5) & 1 == 0 and w3 & 0x1F == 0 and state.head_imm_last) return RunError.UnknownForm;
    const acp_val: u32 = if ((w5 >> 5) & 1 == 1) (state.getY(state.e[(w3 >> 27) & 0xF]) orelse 0) & 0xFFFF else switch (fn_op) {
        5 => x_val,
        0 => (x_val +% 1) & M24,
        21 => (x_val -% i_val) & 0xFFFF, // 1842
        1, 2, 3 => aguXrEval(fn_op, x_val, state.r[(w5 >> 22) & 0xF]),
        else => if (acp_dest != 0) return RunError.UnknownForm else 0,
    };
    // AGU table "5" = x + i (fact 164); 1225: every fn, measured with w3[18:15] = 0.
    if (dest_a != 0) {
        if (fn_op != 5 and (w3 >> 15) & 0xF != 0) return RunError.UnknownForm;
        state.setA(dest_a, x03AguSecond(fn_op, x_val, state.r[(w5 >> 22) & 0xF], i_val));
        // 1201: an x03.agu pin of A31 is an address stx stores through.
        if (dest_a == 31) state.a31_by = .agu;
    }
    if (acp_dest != 0 and acp_dest != dest_a) state.setA(acp_dest, acp_val);
    // The e counter (fact 349): e<2 * w4[2:0] + w3[31]> <- e<w3[26:23]> - 1, the source read
    // before the bundle; e0 as the destination is off.  Measured on the mode-5 A copy.
    // 1216: with the jump's w2[28] = 1 (the tap row) it writes 0 whatever e held (two values).
    const ec_dest: u32 = ((w4 & 7) << 1) | (w3 >> 31);
    const jump_counter = (bundle[2] >> 28) & 1 == 1;
    if (ec_dest != 0) state.e[ec_dest] = if (jump_counter) 0 else (e_pre[(w3 >> 23) & 0xF] -% 1) & 0xFFFF;
}

/// 1843 (kit 629, w5[20] = 1): AGU10[w1[10:7]](x = e<w3[30:27]>, y = R<w5[25:22]>) into e<w1[6:3]> and R<w3[22:19]>,
/// beside a tap or w4 mode 0; fn 6 (x + y) into e and fn 2 (x + 1) into R are measured.
pub fn x03EAgu(state: *const State, bundle: []const u32) ?struct { e: u32, r: u32, value: u32 } {
    const w5 = bundle[5];
    if ((w5 >> 20) & 1 == 0 or (w5 >> 21) & 1 == 1) return null;
    const fn_op = (bundle[1] >> 7) & 0xF;
    const e_dest = (bundle[1] >> 3) & 0xF;
    const r_dest = (bundle[3] >> 19) & 0xF;
    const x = state.e[(bundle[3] >> 27) & 0xF];
    return switch (fn_op) {
        6 => .{ .e = e_dest, .r = 0, .value = (x +% state.r[(w5 >> 22) & 0xF]) & 0xFFFF },
        2 => .{ .e = 0, .r = r_dest, .value = (x +% 1) & 0xFFFF },
        else => null,
    };
}

/// x03.agu's A<w3[14:10]> (1225): T[fn](x, r) + i over 16 bits.  fns 0-15 are agu_xr's
/// period-6 table; 16 is x >> 1, 17 x, 18 r + 1, 19 r - 1, 20 -r, 22 r, 23 / 24 x - r, 25 0,
/// and 21 / 26-31 subtract i from x instead of adding it.
fn x03AguSecond(fn_op: u32, x: u32, r: u32, i: u32) u32 {
    const v: u32 = switch (fn_op & 0x1F) {
        16 => ((x & 0xFFFF) >> 1) +% i,
        17 => x +% i,
        18 => r +% 1 +% i,
        19 => r -% 1 +% i,
        20 => (0 -% r) +% i,
        21, 26, 27, 28, 29, 30, 31 => x -% i,
        22 => r +% i,
        23, 24 => x -% r +% i,
        25 => i,
        else => |f| aguXrEval(f, x, r) +% i,
    };
    return v & 0xFFFF;
}

pub fn execX03Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 6) return RunError.UnknownForm;
    const head = bundle[0];
    const w1 = bundle[1];
    const w4 = bundle[4];
    const dest_s: u32 = (w4 >> 3) & 0xF;
    const a_hi: u32 = w1 & 0x7;
    const a_lo: u32 = (head >> 30) & 0x3;
    const a_idx: u32 = ((a_hi << 2) | a_lo) & 0x1F;
    // w5[1] = 1: X:[A<4*w1[2:0] + h[31:30]>] whatever w5[21] says (565).  w5[1] = 0: w5[21] = 1
    // reads Y:[e<w3[30:27]>] (190 / own-x03yrd), 0 delivers yd (565).
    const w5 = bundle[5];
    const fresh = (w5 >> 1) & 1 == 0 and (w5 >> 21) & 1 == 1;
    const v: u32 = if ((w5 >> 1) & 1 == 1)
        state.readX(state.readA(a_idx)) orelse 0
    else if (fresh)
        (state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0) & 0xFFFF
    else
        state.yd;
    if (fresh) state.yd = v;
    if (dest_s != 0) state.s[dest_s] = v;
}

test "x03's Y load beside w5[29:28] = 3 is signed in w4 mode 1, unsigned in mode 2 (fact 1844)" {
    for ([_][3]u32{ .{ 0xFFDA, 0xFFFFDA, 0x00FFDA }, .{ 0x8000, 0xFF8000, 0x008000 }, .{ 0x7FFF, 0x007FFF, 0x007FFF } }) |c| {
        for ([_]u32{ 0x01004835, 0x01005035 }, c[1..3]) |w4, want| {
            var state = State{};
            defer state.deinit(testing.allocator);
            state.e[10] = 0x1700;
            try state.putY(testing.allocator, 0x1700, c[0]);
            try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000170, 0x0140A000, 0x57001405, w4, 0x30300100 });
            try testing.expectEqual(want, state.s[6]);
        }
    }
}

test "x03's tap carries a rounded product, an A step and an e sum (facts 1842, 1843)" {
    // Kit 629: s8 <- round(s11 * s8), A2 <- A1 - 2, e6 <- e2 + R1.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x000823;
    state.s[11] = 0x000B23;
    state.e[2] = 0x1020;
    state.r[1] = 0x3001;
    state.setA(1, 0x210);
    state.setA(3, 0x230);
    try executeBundle(testing.allocator, &state, &.{ 0xC0000003, 0x0000A330, 0x05441116, 0x10000001, 0x00042858, 0x00540102 });
    try testing.expectEqual(@as(u32, 1), state.s[8]);
    try testing.expectEqual(@as(u32, 0x20E), state.readA(2));
    try testing.expectEqual(@as(u32, 0x4021), state.e[6]);
}

test "x03's A steps run beside w4 mode 0 with w5[8] (fact 1842)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(10, 0x2A0);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00200000, 0x19460000, 0x0000140A, 0x00800000, 0x00004100 });
    try testing.expectEqual(@as(u32, 0x2A0), state.readA(3));
    try testing.expectEqual(@as(u32, 0x2E0), state.readA(5));
}

test "x03.acp's A0 base right after a head immediate refuses (1206)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const lde = try asm_mod.assembleOne("lde e6, #0x120");
    const acp = try asm_mod.assembleOne("x03.acp A5, A0, e6, #0");
    const acp_y = try asm_mod.assembleOne("x03.acp A5, A0, e6, #1");
    try executeBundle(testing.allocator, &state, lde.slice());
    try executeBundle(testing.allocator, &state, acp_y.slice());
    try executeBundle(testing.allocator, &state, lde.slice());
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, acp.slice()));
    try executeBundle(testing.allocator, &state, (try asm_mod.assembleOne("alu s0, s0, s0, #0")).slice());
    try executeBundle(testing.allocator, &state, acp.slice());
}
