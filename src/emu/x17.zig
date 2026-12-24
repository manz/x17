//! Low5 0x17: the x17 family.

const std = @import("std");
const isa = @import("isa");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;
const agu10Eval = agu_zig.agu10Eval;
const agu10ImmEval = agu_zig.agu10ImmEval;
const aguWraps = agu_zig.aguWraps;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const alu_zig = @import("alu.zig");
const ALU05 = alu_zig.ALU05;
const AluTriple = alu_zig.AluTriple;
const alu05Shift = alu_zig.alu05Shift;
const aluOpen = alu_zig.aluOpen;
const aluWord = alu_zig.aluWord;
const aluWordOv = alu_zig.aluWordOv;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const run_zig = @import("run.zig");
const runFrom = run_zig.runFrom;
const yAddrE = run_zig.yAddrE;

const x16_zig = @import("x16.zig");

const scalar_zig = @import("scalar.zig");
const Jump = scalar_zig.Jump;
const jumpMode = scalar_zig.jumpMode;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const x19_zig = @import("x19.zig");
const rCond = x19_zig.rCond;

/// Classify an x17 bundle by its (S1 class, S2 class) field pair.
///   S2 class 101                      -> halt (no state change)
///   S1 class 011 + S2 class 111       -> imm load
///   S1 class 001 + S2 class 111       -> alu
/// Everything else is UnknownForm for now.
pub fn execX17(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
    if (try x17Words(state, bundle)) return;
    const s1 = bundle[1];
    const s2 = bundle[2];
    const s1_class: u32 = (s1 >> 29) & 0x7;
    const s2_class: u32 = (s2 >> 29) & 0x7;

    // S2 class 101: S2[1] stores Y:[e<S1[16:15]>] <- reg<S1[28:24]> (fact
    // 22, 32, 47; [16:15] = 10 hits the drifting pointer a2).
    if (s2_class == 0b101 and (s1 >> 19) & 0xF == 1) return x17JumpP8(state, bundle);
    if (s2_class == 0b101) return execX17Ms(gpa, state, bundle);
    // S1[22:20] = 010 on any other continue-shape form: its fields, then the stop
    // (fact 478: all 20 silicon rows stopped; the two-bundle shadow is the synthetic's).
    if (s1 & (7 << 20) == isa.STOP_ROW) {
        const b3 = [3]u32{ bundle[0], s1 & ~isa.STOP_ROW, s2 };
        // Forms with an operand on those bits (x17.ld, ...) read 010 as a field: not a stop.
        if (isa.matchSubForm(&b3)) |sf| if (isa.stopCapable(sf)) {
            try execX17(gpa, state, &b3);
            state.wedge_pending = true;
            return;
        };
    }
    if (s2_class == 0b110 and isX17Load(s1)) return execX17Load(state, bundle);
    if (s1_class == 0b011 and s2_class == 0b111) return execX17Imm(gpa, state, bundle);
    if (s2_class == 0b111) return execX17Alu(gpa, state, bundle);
    // Any S1 class but 000 (x17mve's) with S1[28]: 001 and 010 (609's row) measured, the rest
    // INFERRED from 113's "any S1[31:29]".
    if (s1_class != 0b000 and s2_class == 0b010 and (s1 >> 28) & 1 == 1) return execX17Agu(gpa, state, bundle);
    // S1 classes 011, 101 (fact 551) and 111 (619) run as 001.
    if (s1_class & 1 == 1 and s2_class == 0b000) return execX17Agu2(gpa, state, bundle);
    if (s1_class == 0b000 and s2_class == 0b100) return execX17E(state, bundle);
    if (s1_class == 0b000 and s2_class == 0b011) return execX17Ld(gpa, state, bundle);
    if (s2_class == 0b011) return execX17Sty(gpa, state, bundle);
    if (s1_class == 0b100 and s2_class == 0b100) return execX17Eagu(state, bundle);
    if (s1_class == 0b000 and s2_class == 0b000) return execX17Yld(state, bundle);
    if (s1_class == 0b000 and s2_class == 0b110) return execX17Alu05(gpa, state, bundle);
    if (s1_class == 0b000 and s2_class == 0b010) return execX17Mve(gpa, state, bundle);
    // x17sub ignores S1[31:29] (619, 620).
    if (s2_class == 0b001) return execX17Rsub(gpa, state, bundle);
    if ((s1_class == 0b001 or s1_class == 0b010) and s2_class == 0b110 and ((bundle[0] >> 27) & 1) == 0) return execX17Xld(state, bundle);
    if (bundle[0] & 0x3FFFFFFF == 0x20200017 and s1 & 0xFFFFFFF0 == 0x60300000 and bundle[2] & 0xFFFFFFF0 == 0x80202000) return x17Skip(state, bundle);
    return RunError.UnknownForm;
}

/// The words whose fields are not split: only the exact words run.
fn x17Words(state: *State, bundle: []const u32) RunError!bool {
    // 1395 (mk167): 00000017 36030080 40002c06 writes e3 <- e4 + R3 (16 bits; 0x1040 + 0x3003, and 0x13AA +
    // 0) and nothing else.  Only that word.
    if (bundle[0] == 0x00000017 and bundle[1] == 0x36030080 and bundle[2] == 0x40002C06) {
        state.e[3] = (state.e[4] +% state.r[3]) & 0xFFFF;
        return true;
    }
    // 1051: c0960017 100500a0 40000110, any p: A12 <- A12 + R8 and R8 <- the same sum,
    // 16 bits.  Only that word.
    if (bundle[0] == 0xC0960017 and bundle[1] == 0x100500A0 and bundle[2] == 0x40000110) {
        const v: u32 = (state.readA(12) +% state.r[8]) & 0xFFFF;
        state.setA(12, v);
        state.r[8] = v;
        return true;
    }
    // 1762 (kit 588): 08406012 a0000001 and 40820017 40000000 .., the group loop of a radix-2 stage: on p2 clear (p all 0 against
    // all 1; kit 603: each p alone, only p2 falls through) a jump after two delay bundles to q +
    // sx11(w2[24:14]) (-0x3B: 01200019 0a028001 .. / 81400019 0a028001 .., 1496's field), and A<h[31:28]> += R<w2[4:1]> (A6
    // += R3 / A4 += R5) either way. The jump is 1873's. 1049 / 1050 read the kit frames' jump out of the kit as a host wait.
    if (bundle[1] == 0x40000000 and (bundle[0] == 0x60830017 and bundle[2] == 0x41F14406 or
        bundle[0] == 0x40820017 and bundle[2] == 0x41F1440A))
    {
        const k: u5 = @intCast(bundle[0] >> 28);
        state.setA(k, (state.readA(k) +% state.r[(bundle[2] >> 1) & 0xF]) & 0xFFFF);
        return true;
    }
    return false;
}

/// 1921 (kits 672, 676; replaces 1016's "whatever p" and 1350): S1 class 011 jumps as class 000 does (1879): to
/// q + sx11({S1[8:0], h[31:30]}) after two slots, S1[24:20] the mode, on p<S2[15:12]>.
fn x17Skip(state: *State, bundle: []const u32) RunError!void {
    if ((try x17EJump(state, bundle)).taken) x17EOffset(state, bundle);
}

fn x17EOffset(state: *State, bundle: []const u32) void {
    const off: u32 = (bundle[1] & 0x1FF) << 2 | bundle[0] >> 30;
    state.pending_jmp_offset = @as(i32, @bitCast(off << 21)) >> 21;
}

/// S2 class 101.  S1[22:20] = 011 is the stop, with its S2[1] store.  Otherwise four slots, reads before writes (fact
/// 410-413, own-x17st/-r/-e/-y).  Y:[e<S1[18:15]>] <- s<S1[27:24]>; R<S2[8:5]> and
/// e<{S2[0], S1[31:29]}> <- #h[20:5]; with S1[28], s<h[24:21]> <- mux S2[3:1] of the Y word at
/// e<S1[18:15]>: 0 gives 0, 2 the word, 6 its low byte << 8.  S1[22:20] = 010 runs the slots,
/// two more bundles and stops unhalted (457, 465); S1[19], S1[22] and other S1[21] rows wedge;
/// mux 2 sign-extends (414), mux 4 is the same word (436); S1[28] = 0 with mux 4 loads 0 in a plain program (490); muxes
/// 1/3/5 are OPEN.
/// 922: S2 class 101 with S1[22:19] = 0001 jumps q + sx15(S2[23:9]) after two delay
/// bundles iff p8.  No flipped field moves the p (S1[28:25], S1[20] included): it is fixed for
/// this selector, or encoded in it.
fn x17JumpP8(state: *State, bundle: []const u32) RunError!void {
    const off: u32 = (bundle[2] >> 9) & 0x7FFF;
    if (off == 0) return RunError.UnknownForm;
    // 1351: the class-101 e slot (410-413) runs beside the jump: e<{S2[0], S1[31:29]}> <-
    // #h[20:5] before the delay slots (00021697 31088000 a1d5dc02 loaded e1 <- 0x10B4; the
    // store in its slot used it).
    const e_idx: u32 = ((bundle[2] & 1) << 3) | (bundle[1] >> 29);
    if (e_idx != 0) state.e[e_idx] = (bundle[0] >> 5) & 0xFFFF;
    if (state.p[8] != 0) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
}

fn execX17Ms(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s1 >> 20) & 7 == 0b011) {
        // The stop (halt row): S2[1] stores Y:[e<S1[16:15]>] <- reg<S1[28:24]> (fact
        // 22, 32, 47); the stop itself is the runner's.
        if (s2 & 2 != 0) {
            const k: u32 = (s1 >> 24) & 0x1F;
            if (k < 16) return RunError.UnknownForm;
            const v: u32 = if (k == 16) 0 else state.s[k - 16] & 0xFFFF;
            const ei: u32 = (s1 >> 15) & 3;
            state.putY(gpa, state.e[ei], v) catch return RunError.OutOfMemory;
            // 1262: then e<S1[16:15]> <- #h[20:5], seen by the shadow bundles (an
            // init-pass stopx with h[20:5] = 0xFDFF: its shadow st1 through e1 lands at Y:0xFDFF,
            // and a scrubbed configure reads it there).  Measured with that head only; the plain
            // halt (no S2[1] store) is left as it was.
            state.e[ei] = (h >> 5) & 0xFFFF;
        }
        return;
    }
    const wedge_row = (s1 >> 20) & 7 == 0b010;
    if ((s1 >> 19) & 1 == 1 or (s1 >> 22) & 1 == 1 or ((s1 >> 21) & 1 == 1 and !wedge_row)) return RunError.UnknownForm;
    if (wedge_row) {
        // With S1[27:24] = 0 silicon stored s1, not nothing (465): refused.
        if ((s1 >> 24) & 0xF == 0) return RunError.UnknownForm;
        // 1588, 1858: the row is a call to the arm's base + S2[21:9].  A flat program has nothing there: the
        // run leaves it and stops unhalted (457).
        if (state.map == null) state.wedge_pending = true else try x16_zig.x16Call(state, bundle);
    }
    const y_addr: u32 = state.e[(s1 >> 15) & 0xF];
    // S1[28] = 0 reads yd, the last Y read, instead of Y:[e] (550; 490's "0 in a plain program,
    // 0xA050 under x99" was yd).
    const yv: u32 = (if ((s1 >> 28) & 1 == 1) state.getY(y_addr) orelse 0 else state.yd) & 0xFFFF;
    const imm: u32 = (h >> 5) & 0xFFFF;
    const ld_dest: u32 = (h >> 21) & 0xF;
    var ld_val: u32 = 0;
    if (ld_dest != 0) {
        ld_val = switch ((s2 >> 1) & 7) {
            0 => 0,
            // mux 2 sign-extends, like ldy (414); mux 4 is the same word (436), its top byte
            // unmeasured and taken as 2's
            2, 4 => sx16To24(yv),
            6 => (yv << 8) & M24,
            // 1024: mux 1 loads 0 (0xE209 in Y gave 0)
            1 => 0,
            else => return RunError.UnknownForm,
        };
    }
    // 1024: under mux 1, A<{S1[3:0], h[31]}> <- #h[20:5] and p<S1[7:4]> <- 1 (R1 = seed, 0
    // and -1 alike); the store still takes the old s.  Measured on one word only.
    if ((s2 >> 1) & 7 == 1) {
        const dest_a = try aDest(h, s1);
        if (dest_a != 0) state.setA(dest_a, imm);
        const pd: u32 = (s1 >> 4) & 0xF;
        if (pd != 0) state.p[pd] = 1;
    } else try msFlagAndA(state, bundle);
    const st_src: u32 = (s1 >> 24) & 0xF;
    const st_val: u32 = state.s[st_src] & 0xFFFF;
    if (st_src != 0) state.putY(gpa, y_addr, st_val) catch return RunError.OutOfMemory;
    const r_dest: u32 = (s2 >> 5) & 0xF;
    if (r_dest != 0) state.r[r_dest] = imm;
    const e_dest: u32 = ((s2 & 1) << 3) | (s1 >> 29);
    if (e_dest != 0) state.e[e_dest] = imm;
    if (ld_dest != 0) state.s[ld_dest] = ld_val;
    if ((s1 >> 28) & 1 == 1) state.yd = yv; // the fresh read sets yd (571)
}

/// 1897 (kits 371, 593, 657): the other muxes load the same A, and p<S1[7:4]> by S1[11:8]: 0 (1935, kit 686, one word) and 10 set it, 9 clears it while h[10:5]
/// is 0 (it kept a set p at 0x20): the constants of 0x00's flag functions (1899).
fn msFlagAndA(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const dest_a = try aDest(bundle[0], s1);
    if (dest_a != 0) state.setA(dest_a, (bundle[0] >> 5) & 0xFFFF);
    const pd: u32 = (s1 >> 4) & 0xF;
    if (pd == 0) return;
    switch ((s1 >> 8) & 0xF) {
        9 => if ((bundle[0] >> 5) & 0x3F == 0) {
            state.p[pd] = 0;
        },
        0, 10 => state.p[pd] = 1,
        else => {},
    }
}

/// (S1 class != 0, S2 class 011) (fact 275): the x17ld bundle becomes
/// a Y store, Y:[e<S1[18:15]>] <- s<{S2[0], S1[31:29]}>, when S2[12:11] = 11.
/// With S2[3:1] = 1 or 5 (439): R<S1[14:11]> <- X17LD_OP[h[10:5]](s<S2[28:25]>, S1[26:23]),
/// S1[27] = 1 (0 wedges). Only row 0, a << n, is measured, and only with S2[12:11] = 10 (no Y
/// store seen); the other rows and the store beside it are refused.
fn execX17Sty(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const r_mode: u32 = (s2 >> 1) & 7;
    if (r_mode == 5 and (s1 >> 27) & 1 == 0) return execX17StyE(gpa, state, bundle);
    if (r_mode == 1 or r_mode == 5) {
        return execX17StyR(gpa, state, bundle);
    }
    if ((s2 >> 11) & 3 != 3) return RunError.UnknownForm;
    // Mux 7 and 2 (781, own-x17stym2): R<S1[14:11]> <- AGU10[S1[10:7]](x = e<S1[18:15]>, the
    // store's own address register, y = R<h[30:27]>, i = #h[26:11]) (fact 543, own-x17styr);
    // mux 0: yd[15:0] (550).
    const h = bundle[0];
    const r_val: ?u32 = switch (r_mode) {
        2, 7 => try agu10ImmEval((s1 >> 7) & 0xF, state.e[(s1 >> 15) & 0xF], state.r[(h >> 27) & 0xF], (h >> 11) & 0xFFFF),
        0 => state.yd & 0xFFFF,
        else => null,
    };
    // S1[28:27] = 00 with S1[5] = 0 is a stop form keyed by S1[2:0] (648, 667): k = 1 stops
    // after the store iff p1, k = 3 runs away (refused), any other k stops.  A stop lands the
    // store once and ends the run with no completion (bit 2 never rises): `stop_now`.
    // 916: S2[22:18] picks the stop: 00000 stops (648, 667's shape), 11111 stores and runs on; other values are not decoded: refused.
    const stop_sel: u32 = (s2 >> 18) & 0x1F;
    const stop_shape = (s1 >> 27) & 3 == 0 and (s1 >> 5) & 1 == 0;
    if (stop_shape and stop_sel != 0 and stop_sel != 0x1F) return RunError.UnknownForm;
    const stop_form = stop_shape and stop_sel == 0;
    if (stop_form and s1 & 7 == 3) return RunError.UnknownForm;
    // 801's k = 1 under p1 "stores again" was measured as a stop, retracted by 916: refused
    // under R mux 2.  968 ran one with R mux 0 (20003017 600105d1 61fe7800) under p1 = 1: it
    // stores and runs on.
    // 1283: S2[31:24] = 0x61 is the back-jump form (q + sx10(S2[23:14]) on p<S1[6:3]>, run in
    // executeSlots): a k = 1 word of that form runs on under p1, as 968's did, and is not refused.
    const jump_form = s2 >> 24 == 0x61;
    if (!jump_form and stop_shape and !stop_form and s1 & 7 == 1 and state.p[1] != 0 and r_mode != 0) return RunError.UnknownForm;
    const stops = !jump_form and stop_form and (s1 & 7 != 1 or state.p[1] != 0);
    // e<2*S1[2:0] + h[31]> <- AGU10[S1[10:7]](x = e<k>), written after the store (fact 658,
    // 429), measured with R mux 0 (fns x and x+1).  Under mux 2 it takes the R slot's AGU
    // result instead (801, measured on the stop form); elsewhere under a nonzero mux: refused.
    const ec_dest: u32 = ((s1 & 7) << 1) | (h >> 31);
    if (ec_dest != 0 and r_mode != 0 and !stops and !(r_mode == 2 and stop_shape)) return RunError.UnknownForm;
    const k: u32 = (s1 >> 15) & 0xF;
    // 968: fn 11 is y - i here (R4 - 6 = 0x2FFE).
    const e_fn: u32 = (s1 >> 7) & 0xF;
    const e_post: u32 = if (ec_dest == 0) 0 else if (e_fn == 11) (state.r[(h >> 27) & 0xF] -% ((h >> 11) & 0xFFFF)) & 0xFFFF else try agu10ImmEval(e_fn, state.e[k], state.r[(h >> 27) & 0xF], (h >> 11) & 0xFFFF);
    const v: u32 = state.s[((s2 & 1) << 3) | (s1 >> 29)] & 0xFFFF;
    state.putY(gpa, state.e[k], v) catch return RunError.OutOfMemory;
    if (r_val) |r| {
        const dest: u32 = (s1 >> 11) & 0xF;
        if (dest != 0) state.r[dest] = r;
    }
    // Under mux 7 the e write lands elsewhere; after a stop nothing reads it.
    if (ec_dest != 0 and r_mode == 0) state.e[ec_dest] = e_post;
    if (ec_dest != 0 and r_mode == 2 and stop_shape) {
        state.e[ec_dest] = r_val.?;
        // A stop whose side write moves its own store's e stores again at the new address
        // (801, measured with k = 1 under p1).
        if (stops and ec_dest == k) state.putY(gpa, state.e[k], v) catch return RunError.OutOfMemory;
    }
    if (stops and s1 & 7 == 1 and stopCycleEnds(state)) {
        // The first store and e<k>'s step already ran above.
        if (ec_dest != k or r_mode != 0) return RunError.UnknownForm;
        return stopCycle(gpa, state, k, v);
    }
    if (stops) state.stop_now = true;
    // 1254: k = 1 under p1 spins rather than wedging (782 was another k).
    if (stops and s1 & 7 == 1) state.spin_at = state.pc;
}

const stop_cycle_words = [_]u32{ 0x00000010, 0xA0062220, 0x40000005, 0x480211C6, 0x00200030, 0x64460800 };

/// Whether the syllables after the current stop are 1259's measured followers.
fn stopCycleEnds(state: *const State) bool {
    for (stop_cycle_words, 0..) |w, j| {
        const got = (state.syllableAt(state.cur_prog, state.bundle_end + 1 + j) catch return false) orelse return false;
        if (got != w) return false;
    }
    return true;
}

/// The R slot of S2[3:1] = 1 or 5, and the store beside it.
fn execX17StyR(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s1 >> 27) & 1 == 0) return RunError.UnknownForm;
    const op: u32 = (bundle[0] >> 5) & 0x3F;
    const n: u32 = (s1 >> 23) & 0xF;
    // 1018: op 0xE at n = 0 passes a, beside the Y store Y:[e<S1[18:15]>] <- s<{S2[0],
    // S1[31:29]}> (S2[12:11] = 11; s5 measured).  Its other n are unmeasured.
    const op_e = op == 0xE and n == 0;
    if (!(op == 0 or op_e)) return RunError.UnknownForm;
    const st = (s2 >> 11) & 3;
    if (!(st == 2 or (st == 3 and op_e))) return RunError.UnknownForm;
    const a: u32 = state.s[(s2 >> 25) & 0xF];
    if (st == 3) {
        const src: u32 = ((s2 & 1) << 3) | (s1 >> 29);
        state.putY(gpa, state.e[(s1 >> 15) & 0xF], state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
    }
    const r_dest: u32 = (s1 >> 11) & 0xF;
    if (r_dest != 0) state.r[r_dest] = (a << @intCast(n)) & 0xFFFF;
    // 1335 (mk98): e<2 * S1[2:0] + h[31]> takes the same value, after the Y store's address
    // read (800001d7 a8008800 62001a0a: e1 <- s1 = 0x123 / 0, beside R1).
    const e_dest: u32 = ((s1 & 7) << 1) | (bundle[0] >> 31);
    if (e_dest != 0) state.e[e_dest] = (a << @intCast(n)) & 0xFFFF;
}

/// 1259: under p1, k = 1 followed by bcc p4 #0x20, a nop, lde e2 #0x108e and bcc p12 #0 (00000010 a0062220
/// 40000005 480211c6 00200030 64460800) stores four times with e<k> walking (fn x + 1), then runs on past
/// those four words, whatever p12 holds; e2 ends at 28000004 00000586 .. and s1 at 1 (the bcc's s write).
/// Other followers spin (1254).  Only that sequence.
fn stopCycle(gpa: std.mem.Allocator, state: *State, k: u32, v: u32) RunError!void {
    var n: usize = 1;
    while (n < 4) : (n += 1) {
        state.putY(gpa, state.e[k], v) catch return RunError.OutOfMemory;
        state.e[k] = (state.e[k] +% 1) & 0xFFFF;
    }
    state.e[2] = 0x108E;
    state.s[1] = 1;
    // 1324: the last follower (00200030 64460800) is 1021's pair: R1 <- Y:[e2] beside the
    // s1 write.
    state.r[1] = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
    // 1284: the cycle ends with p1 clear (p1 1 -> 0 across it on silicon).
    state.p[1] = 0;
    // 1272: the first follower steps e1 down (its effect alone, mk25).
    state.e[1] = (state.e[1] -% 1) & 0xFFFF;
    state.skip_after = stop_cycle_words.len;
}

/// x17sty stop form under S2[3:1] = 101 (fact 908): v = op S2[10:8] of s<S2[28:25]> goes to
/// e<{S1[2:0], h[31]}>, R<S1[14:11]> and s<S1[22:19]>; Y:[old e<S1[18:15]>] <- s<{S2[0],
/// S1[31:29]}> with S2[12:11] = 11.  Measured with k = S1[2:0] = 1.  p1 = 1 does not stop
/// here (909): it branches to q + 8 after two delay bundles (910; offset field vs skip not
/// split).  h[10] (kills e) and the other k are refused.
fn execX17StyE(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const stop_form = (s1 >> 27) & 3 == 0 and (s1 >> 5) & 1 == 0;
    if (!stop_form or s1 & 7 != 1 or (h >> 10) & 1 == 1 or (s2 >> 11) & 3 != 3) return RunError.UnknownForm;
    const v = try walkOp((s2 >> 8) & 7, state.s[(s2 >> 25) & 0xF]);
    const y_val: u32 = state.s[((s2 & 1) << 3) | (s1 >> 29)] & 0xFFFF;
    state.putY(gpa, state.e[(s1 >> 15) & 0xF], y_val) catch return RunError.OutOfMemory;
    const dest_r: u32 = (s1 >> 11) & 0xF;
    const dest_s: u32 = (s1 >> 19) & 0xF;
    if (dest_r != 0) state.r[dest_r] = v;
    if (dest_s != 0) state.s[dest_s] = v;
    state.e[((s1 & 7) << 1) | (h >> 31)] = v;
    if (state.p[1] != 0) state.pending_jmp_offset = 8;
}

/// (S1 class 100, S2 class 100) with S2[3:0] = 10 (fact 273):
/// s<head[24:21]> <- AGU10[S2[28:25]](x = e<S2[7:4]>, y = R<8 + S1[31:30]>).
fn execX17Eagu(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if (s2 & 0xF != 10) return RunError.UnknownForm;
    const v = try agu10Eval((s2 >> 25) & 0xF, state.e[(s2 >> 4) & 0xF], state.r[8 + ((s1 >> 30) & 3)]);
    const dest: u32 = (bundle[0] >> 21) & 0xF;
    if (dest != 0) state.s[dest] = v;
}

/// (S1 class 000, S2 class 000) (fact 274): s<S2[13:10]> <- Y:[e<S2[24:21]>].
fn execX17Yld(state: *State, bundle: []const u32) RunError!void {
    const s2 = bundle[2];
    const dest: u32 = (s2 >> 10) & 0xF;
    if (dest != 0) state.s[dest] = (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF;
}

/// S2 class 110's address layout: S1[13] set, S1[16], S1[14] and S1[3] clear, and S1[17] and S1[15] both set for the X
/// load or both clear.  Every word measured has it but x17xld's own (141, 528).
fn isX17Load(s1: u32) bool {
    return s1 & 0x0001_6008 == 0x2000 and (s1 >> 17) & 1 == (s1 >> 15) & 1;
}

/// 1877 (kits 463 to 465, 469, 471, 489, 578, 586, 588, 601, 609, 658): an S2 of class 110 loads X, steps an A, counts an e
/// and runs the head's ALU word, all from the registers as they were.
///   s<S2[13:10]> <- X:[A<{S2[1:0], S1[31:29]}>], with S1[17] and S1[15]
///   sum = fn S2[24:20] of A<h[30:26]> and R<S1[21:18]> (6 to 11 wrapped by R<S2[5:2]>, 0x16's field: INFERRED)
///   A<{S1[3:0], h[31]}> <- sum; A<S1[26:22]> <- sum + A<S1[12:8]>
///   e<S2[9:6]> <- e<S2[19:16]> - 1 and p<S1[7:4]> <- that > 0, signed 16 bits, with S1[28:27] = 11 (every word
///   measured has the same e in both fields: which is the source is INFERRED)
///   Without a count p<S1[7:4]> <- 1 (1935, kit 686, one word)
///   s<h[18:15]> <- the class-05 word h of s<h[14:11]> and s<S2[28:25]>
fn execX17Load(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const loads = (s1 >> 17) & 1 == 1;
    const ld_dest: u32 = if (loads) (s2 >> 10) & 0xF else 0;
    const alu_dest: u32 = (h >> 15) & 0xF;
    const counts = (s1 >> 27) & 3 == 3;
    if (alu_dest != 0 and alu_dest == ld_dest) return RunError.UnknownForm;
    if (!counts and ((s1 >> 27) & 3 != 0 or (s2 >> 6) & 0xF != 0)) return RunError.UnknownForm;
    if (alu_dest != 0 and aluOpen(&xld_alu_open, h)) return RunError.UnknownForm;
    const alu_v: ?u32 = if (alu_dest == 0) null else try aluWordOv(h, sx24(state.s[(h >> 11) & 0xF]), sx24(state.s[(s2 >> 25) & 0xF]), true) orelse
        return RunError.UnknownForm;
    const fn_op: u32 = (s2 >> 20) & 0x1F;
    const raw = aguXrEval(fn_op, state.readA((h >> 26) & 0x1F), state.r[(s1 >> 18) & 0xF]);
    const sum = if (aguWraps(fn_op) and (s2 >> 2) & 0xF != 0) wrapOnce(state, raw, (s2 >> 2) & 0xF) else raw;
    const second = (sum +% state.readA((s1 >> 8) & 0x1F)) & 0xFFFF;
    const count = (state.e[(s2 >> 16) & 0xF] -% 1) & 0xFFFF;

    if (loads) state.s[ld_dest] = (state.readX(state.readA(((s2 & 3) << 3) | s1 >> 29)) orelse 0) & M24;
    if (alu_v) |v| state.s[alu_dest] = v;
    const a_dest = try aDest(h, s1);
    if (a_dest != 0) state.setA(a_dest, sum);
    if ((s1 >> 22) & 0x1F != 0) state.setA((s1 >> 22) & 0x1F, second);
    if (!counts) {
        if ((s1 >> 4) & 0xF != 0) state.p[(s1 >> 4) & 0xF] = 1;
        return;
    }
    if ((s2 >> 6) & 0xF != 0) state.e[(s2 >> 6) & 0xF] = count;
    if ((s1 >> 4) & 0xF != 0) state.p[(s1 >> 4) & 0xF] = @intFromBool(sx16(count) > 0);
}

/// x17xld's head ALU slot (528): add (code 0x01) with m = 5, #12.
pub const xld_alu_open = [_]AluTriple{.{ .op = .add, .m = 5, .s = 12 }};

/// x17xld, S1 class 001 / 010 + S2 class 110, head[27] clear: s<S2[13:10]> <- X:[A<8*S2[1:0] +
/// S1[31:29]>] (fact 141); and x17a05's head ALU slot, s<h[18:15]> <- alu_word(h,
/// s<h[14:11]>, s<S2[28:25]>) (528, own-x17xla).  Both read before either writes; the pairs
/// alu_word leaves OPEN, and one s for both writes, are refused.
fn execX17Xld(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s2 = bundle[2];
    const ld_dest: u32 = (s2 >> 10) & 0xF;
    const alu_dest: u32 = (h >> 15) & 0xF;
    if (alu_dest != 0 and alu_dest == ld_dest) return RunError.UnknownForm;
    if (alu_dest != 0 and aluOpen(&xld_alu_open, h)) return RunError.UnknownForm;
    const alu_v: ?u32 = if (alu_dest == 0) null else try aluWord(h, sx24(state.s[(h >> 11) & 0xF]), sx24(state.s[(s2 >> 25) & 0xF])) orelse
        return RunError.UnknownForm;
    const a_idx: u32 = (8 * (s2 & 3) + (bundle[1] >> 29)) & 0x1F;
    state.s[ld_dest] = state.readX(state.readA(a_idx)) orelse 0;
    if (alu_v) |v| state.s[alu_dest] = v;
}

/// 1918 (kits 142 to 145, 672): cond h[24:21] on R<S2[4:1]> - A<h[30:26]>, 16 bits signed, as the pcond syllable reads its
/// A (0x7FFF and 0x8000 against 0: 1 and 0).
fn lessACond(state: *const State, bundle: []const u32) u8 {
    const r = state.r[(bundle[2] >> 1) & 0xF];
    const a = state.readA((bundle[0] >> 26) & 0x1F);
    return @intFromBool(rCond((bundle[0] >> 21) & 0xF, (r -% a) & 0xFFFF));
}

fn execX17Rsub(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const s1 = bundle[1];
    const s2 = bundle[2];

    const dest_s: u32 = (s1 >> 19) & 0xF;
    const imm_b: u32 = (s1 >> 8) & 0xF;
    const op: u32 = (s1 >> 12) & 0x7;
    const a_src: u32 = (s2 >> 25) & 0xF;

    // 872: op 0 with S1[3] = 0 writes A<{S1[2:0], head[31]}> <- #head[20:5], and (flipped on)
    // s<S1[22:19]> <- 0 and R<S2[8:5]> <- #head[20:5].  Its Y side slot is OPEN.
    if (op == 0) {
        const h = bundle[0];
        if (s2 >> 31 == 1) return RunError.UnknownForm;
        const imm: u32 = (h >> 5) & 0xFFFF;
        // 878: p<S1[7:4]> <- rCond(head[24:21], R<S2[4:1]>), R read before the R write;
        // measured with head[25] = 1 (0 not split: refused).
        const pd: u32 = (s1 >> 4) & 0xF;
        if (pd != 0 and (h >> 25) & 1 == 0) return RunError.UnknownForm;
        const p_val = lessACond(state, bundle);
        const dest_a = try aDest(h, s1);
        if (dest_a != 0) state.setA(dest_a, imm);
        if (pd != 0) state.p[pd] = p_val;
        const r_dest: u32 = (s2 >> 5) & 0xF;
        if (r_dest != 0) state.r[r_dest] = imm;
        if (dest_s != 0) state.s[dest_s] = 0;
        return;
    }
    // 1020: op 2 runs op 0's writes but p<S1[7:4]> <- 0 under cond 13 (p1 cleared from
    // 1 with R2 = -1, 0 with R2 = 5 and 0).  Measured with S1[3] = 0, head[25] = 1, cond 13.
    if (op == 2) {
        const h = bundle[0];
        if (s2 >> 31 == 1 or (h >> 25) & 1 == 0 or (h >> 21) & 0xF != 13) return RunError.UnknownForm;
        const imm: u32 = (h >> 5) & 0xFFFF;
        const dest_a = try aDest(h, s1);
        if (dest_a != 0) state.setA(dest_a, imm);
        const pd: u32 = (s1 >> 4) & 0xF;
        const p_val = lessACond(state, bundle);
        if (pd != 0) state.p[pd] = p_val;
        const r_dest: u32 = (s2 >> 5) & 0xF;
        // 1365 (mk136-mk138): aba00017 0310a812 26000104 writes s<S1[22:19]> <- s<S2[28:25]> << s1
        // (s3 1 / 3 with s1 4 / 5 / 6 gave 0x10 / 0x20 / 0x40 / 0x60; s1 = 0x123 gave 0, 1020's frame
        // too).  Which field names s1 is OPEN: only that word; the rest of op 2 keeps 1020's 0.
        const shl: u32 = blk: {
            if (!(h == 0xABA00017 and s1 == 0x0310A812 and s2 == 0x26000104)) break :blk 0;
            const sh: u32 = state.s[1] & M24;
            break :blk if (sh >= 24) 0 else (state.s[(s2 >> 25) & 0xF] << @intCast(sh)) & M24;
        };
        if (r_dest != 0) state.r[r_dest] = imm;
        if (dest_s != 0) state.s[dest_s] = shl;
        return;
    }
    // op 5 is b - a.  Other ops await a measurement.
    if (op != 5) return RunError.UnknownForm;

    const a_val: u32 = if (a_src == 0) 0 else state.s[a_src];
    const b_signed: i64 = @intCast(imm_b);
    const a_signed: i64 = sx24(a_val);
    const diff: i32 = @truncate(b_signed - a_signed);
    state.s[dest_s] = @as(u32, @bitCast(diff)) & M24;
}

fn execX17Mve(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];

    const dest_e: u32 = (s1 >> 16) & 0xF;
    const src_s: u32 = (s2 >> 25) & 0xF;
    // 896: p<h[14:11]> <- cond h[25:22] of R<S2[4:1]> (the shared R table), read first.  The
    // side slots seen on flips (A<h[18:15]>, e<S1[15:12]>, s<S1[20,22,23]>, R<S2[8:5]>) are
    // OPEN: refused when set.
    if ((h >> 15) & 0xF != 0 or (s1 >> 12) & 0xF != 0 or (s1 >> 20) & 0xD != 0 or (s2 >> 5) & 0xF != 0) return RunError.UnknownForm;
    const pd: u32 = (h >> 11) & 0xF;
    const pv: u8 = @intFromBool(rCond((h >> 22) & 0xF, state.r[(s2 >> 1) & 0xF]));

    const src_val: u32 = if (src_s == 0) 0 else state.s[src_s];
    // Plain s + 1, no saturation (960 supersedes 959: 0xFF8000 reads back 0x8001).
    state.e[dest_e] = (src_val +% 1) & M24;
    if (pd != 0) state.p[pd] = pv;
}

/// x17agu2's bare alu05 op (fact 629); index 0 reads 0 (s0 is 0 here).
fn x17Agu2Alu(head: u32, a_raw: u32, b_raw: u32) RunError!u32 {
    const a = a_raw & M24;
    const b = b_raw & M24;
    return switch (ALU05[(head >> 5) & 0x3F]) {
        .add => (a +% b) & M24,
        .sub => (a -% b) & M24,
        .rsub => (b -% a) & M24,
        .xor_op => a ^ b,
        .mova => a,
        .movb, .addi => b,
        .clr => 0,
        .asr => alu05Shift(a, b, .asr),
        else => RunError.UnknownForm,
    };
}

fn execX17Agu2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 7) & 0xF;
    const y_r: u32 = (head >> 27) & 0xF;
    const imm: u32 = (head >> 11) & 0xFFFF;
    const dest_s: u32 = (s2 >> 10) & 0xF;
    // 780: e<2*S1[2:0] + h[31]>.
    const dest_e: u32 = (2 * (s1 & 0x7) + (head >> 31)) & 0xF;
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    // v = AGU10[S1[10:7]](x = e<S2[24:21]>, y = R<h[30:27]>, i = h[26:11]) (631); fn 11 is
    // y - i here (780, own-a2f11; still refused in x17ld, 443).
    const x_e: u32 = (s2 >> 21) & 0xF;
    const result = if (fn_op == 11) (y_val -% imm) & 0xFFFF else try agu10ImmEval(fn_op, if (x_e == 0) 0 else state.e[x_e], y_val, imm);
    // 894: s<S2[13:10]>'s mux S2[9:6]: 6 is Y:[e<S2[24:21]>] zero-extended (e0 loads nothing,
    // left as the AGU result: OPEN); 4 and 14 gave another sign-extended word (OPEN).
    const s_mux: u32 = (s2 >> 6) & 0xF;
    if (dest_s != 0 and (s_mux == 4 or s_mux == 14)) return RunError.UnknownForm;
    if (dest_s != 0 and s_mux == 6 and x_e == 0) return RunError.UnknownForm;
    const s_val: u32 = if (s_mux == 6) (state.getY(state.e[x_e]) orelse 0) & 0xFFFF else result;
    // S2[5:2] = k != 0 (630): e<k> <- e<{S2[1:0], S1[31:30]}> - 1, read before the writes.
    const dec_k: u32 = (s2 >> 2) & 0xF;
    const dec_v: u32 = (state.e[((s2 & 3) << 2) | (s1 >> 30)] -% 1) & 0xFFFF;
    if (dec_k != 0 and dec_k == dest_e) return RunError.UnknownForm;
    // 1874 (kits 653, 654): p<S2[20:17]> <- that count > 0, signed 16-bit, with S2[6] = 1 and any k.  With S2[6] = 0
    // it stayed set at 0xFFFF: OPEN; with S1[27] = 0 the word never came back.  Fn 14 counts from something else.
    const p_dest: u32 = (s2 >> 17) & 0xF;
    if (p_dest != 0 and ((s2 >> 6) & 1 == 0 or (s1 >> 27) & 1 == 0)) return RunError.UnknownForm;
    if (dec_k != 0 and fn_op == 14) return RunError.UnknownForm;
    // s<S1[22:19]> <- the bare alu05 op h[10:5] (629): no h[25:19] modifiers (they are the
    // immediate).  Each class was measured on one code; the class's other codes are INFERRED.
    const alu_d: u32 = (s1 >> 19) & 0xF;
    // 1897 (kit 657): code 0x20 reads the stream's next S1[26:23] + 1 bits.
    const reads = alu_d != 0 and (head >> 5) & 0x3F == 0x20 and state.stream_on;
    const alu_v: u32 = if (reads) streamBits(state, ((s1 >> 23) & 0xF) + 1) orelse return else if (alu_d == 0) 0 else try x17Agu2Alu(head, state.s[(s1 >> 15) & 0xF], state.s[(s2 >> 25) & 0xF]);
    if (alu_d != 0 and alu_d == dest_s) return RunError.UnknownForm;
    if (alu_d != 0) state.s[alu_d] = alu_v;
    if (dest_s != 0) state.s[dest_s] = s_val;
    if (dest_e != 0) state.e[dest_e] = result;
    if (dec_k != 0) state.e[dec_k] = dec_v;
    if (p_dest != 0) state.p[p_dest] = @intFromBool(dec_v != 0 and dec_v & 0x8000 == 0);
    // R<S1[14:11]> takes it too, x17ld's R field (fact 540, own-x17a2r).
    const dest_r: u32 = (s1 >> 11) & 0xF;
    if (dest_r != 0) state.r[dest_r] = result;
}

fn execX17Alu05(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const s2 = bundle[2];

    const dest: u32 = (head >> 15) & 0xF;
    const a_idx: u32 = (head >> 11) & 0xF;
    const b_idx: u32 = (s2 >> 25) & 0xF;

    const a_val: u32 = if (a_idx == 0) 0 else state.s[a_idx];
    const b_val: u32 = if (b_idx == 0) 0 else state.s[b_idx];
    // 1867: the whole class-05 word, m h[25:23] and # h[22:19] included (kit 595: 0x10 by 4 gives 0x100 for code 6 m 2 # 8).
    state.s[dest] = (try aluWordOv(head, sx24(a_val), sx24(b_val), true)) orelse return RunError.UnknownForm;
}

fn execX17Ld(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const s1 = bundle[1];
    const s2 = bundle[2];

    // S1[27] = 0 (fact 443, 460): with S2[2], R<S1[14:11]> <- AGU10[S1[10:7]](y =
    // R<h[30:27]>, i = #h[26:11]); without it no R write. Only fn 10 (y + i) is measured (fn 11
    // wedges), and only with S1[22:15] and S1[2:0] zero, so whether the asr and Y slots still run
    // beside it is unmeasured: anything else is refused.
    if ((s1 >> 27) & 1 == 0) {
        // facts 1007-1009: S1[22:15] = 5 with S1[2:0] = 1 (no R write) jumps q + sx10(S2[23:14])
        // on p<S1[5:3]> (q - 0x1BB on p7 measured).  Only that shape is measured.
        if ((s1 >> 15) & 0xFF == 5 and s1 & 7 == 1) {
            if ((s1 >> 7) & 0xFF != 0 or (s2 >> 2) & 1 != 0) return RunError.UnknownForm;
            const ps: u32 = (s1 >> 3) & 7;
            if (ps == 0) return RunError.UnknownForm;
            if (state.p[ps] != 0) state.pending_jmp_offset = @as(i32, @bitCast(((s2 >> 14) & 0x3FF) << 22)) >> 22;
            return;
        }
        if ((s1 >> 15) & 0xFF != 0 or s1 & 7 != 0) return RunError.UnknownForm;
        if ((s2 >> 2) & 1 == 0) return;
        if ((s1 >> 7) & 0xF != 10) return RunError.UnknownForm;
        const h = bundle[0];
        const r_dest: u32 = (s1 >> 11) & 0xF;
        if (r_dest != 0) state.r[r_dest] = try agu10ImmEval(10, 0, state.r[(h >> 27) & 0xF], (h >> 11) & 0xFFFF);
        return;
    }

    const dest_s: u32 = (s1 >> 19) & 0xF;
    const src_s: u32 = (s2 >> 25) & 0xF;
    const shift: u32 = (s1 >> 23) & 0xF;
    const src_e_mem: u32 = (s1 >> 15) & 0xF;
    const dest_e_half: u32 = s1 & 0x7;

    // Scalar asr first (reads pre-state s<src_s>, writes s<dest_s>).
    // 1897 (kit 657): S2[8:6] = 5 subtracts s<S2[13:10]> first; the other values leave it out (0 measured), and that the shift
    // comes after is INFERRED.
    const less: u32 = if ((s2 >> 6) & 7 == 5) state.s[(s2 >> 10) & 0xF] else 0;
    const a_val: u32 = (state.s[src_s] -% less) & M24;
    const shifted: u32 = @as(u32, @bitCast(sx24(a_val) >> @as(u5, @intCast(shift & 0x1F)))) & M24;
    state.s[dest_s] = shifted;

    // Y-memory load: Y:[e<src_e_mem>] into e<{S1[2:0], h[31]}> (h[31]: 1897).
    const y_addr: u32 = if (src_e_mem == 0) 0 else state.e[src_e_mem];
    const loaded: u32 = state.getY(y_addr) orelse 0;
    state.e[2 * dest_e_half + (bundle[0] >> 31)] = loaded;
}

/// 1849 (kit 636): A<h[29:25]> <- fn S2[24:20] of A<S1[29:25]>.  Fn 5 is from 0c054e17 18069200 .. (1408); the
/// fns not measured are refused.
fn x17AStep(state: *const State, bundle: []const u32) RunError!u32 {
    const x = state.readA((bundle[1] >> 25) & 0x1F);
    return switch ((bundle[2] >> 20) & 0x1F) {
        0 => (x +% 1) & 0xFFFF,
        1 => (x -% 1) & 0xFFFF,
        2, 5, 8, 16 => x & 0xFFFF,
        4 => (0 -% x) & 0xFFFF,
        else => RunError.UnknownForm,
    };
}

/// 1879 (kits 96, 481, 629, 636, 657, 658): S1 class 000 with an S2 of class 100 counts, loads and jumps, reads first.
///   s<h[24:21]> <- #h[20:5], or e<S2[19:16]> with S1[19] (e0: the constant, kit 677)
///   e<S2[11:8]> <- #h[20:5] with S1[18], else x17EStep
///   e<S1[16:13]> <- e<S2[19:16]> - 1 with S1[17], and p<S1[12:9]> <- that > 0, signed 16 bits
///   A<h[29:25]> <- x17AStep
///   a jump to q + sx11({S1[8:0], h[31:30]}) by S1[24:20], the plain jmp's mode, on p<S2[15:12]> (0 reads as set)
fn execX17E(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest_s: u32 = (h >> 21) & 0xF;
    const imm: u32 = (h >> 5) & 0xFFFF;
    // S2[3:0] = 4 stops the program one bundle later and loads s<h[24:21]> from a counter that
    // rises 9 a run (fact 448); its value is unmeasured, so a dest is refused.
    if (s2 & 0xF == 4) {
        if ((s1 >> 20) & 0xF != 0 or dest_s != 0 or (s1 >> 17) & 3 != 0) return RunError.UnknownForm;
        state.stop_pending = true;
        return;
    }
    const go = try x17EJump(state, bundle);
    const src: u32 = (s2 >> 16) & 0xF;
    const src_val: u32 = if (src == 0) 0 else state.e[src];
    const count: ?u32 = try x17ECount(s1, src, src_val);
    const dest_a: u32 = (h >> 25) & 0x1F;
    const a_val: u32 = if (dest_a == 0) 0 else try x17AStep(state, bundle);

    const loads = (s1 >> 18) & 1 == 1;
    if ((s2 >> 8) & 0xF != 0) state.e[(s2 >> 8) & 0xF] = if (loads) imm else x17EStep(state, bundle);
    if (dest_s != 0) state.s[dest_s] = if ((s1 >> 19) & 1 == 1 and src != 0) src_val else imm;
    if (count) |v| {
        const dest_e: u32 = (s1 >> 13) & 0xF;
        const dest_p: u32 = (s1 >> 9) & 0xF;
        if (dest_e != 0) state.e[dest_e] = v;
        if (dest_p != 0 and (s1 >> 17) & 1 == 1) state.p[dest_p] = @intFromBool(sx16(v) > 0);
    }
    if (dest_a != 0) state.setA(dest_a, a_val);
    if (go.arms) state.arm_now = true;
    if (go.taken) x17EOffset(state, bundle);
}

/// 1922 (kit 677): what e<S2[11:8]> takes without S1[18]: a = e<S2[7:4]> through {S2[26:25], S1[17]}.
fn x17EStep(state: *const State, bundle: []const u32) u32 {
    const a = state.e[(bundle[2] >> 4) & 0xF];
    const op: u32 = (bundle[2] >> 25 & 3) << 1 | (bundle[1] >> 17 & 1);
    return switch (op) {
        0, 1 => a,
        5 => a +% 1,
        6 => 0 -% a,
        7 => 1,
        else => 0,
    } & 0xFFFF;
}

/// Whether the word jumps.  1026: mode 8 of 00023a97 0086ca00 80030300 stops a kit but not a longer run, so play's
/// wait reading (as 986) falls through it.  What releases it is unmeasured.
fn x17EJump(state: *const State, bundle: []const u32) RunError!Jump {
    const mode: u32 = (bundle[1] >> 20) & 0x1F;
    if (mode == 8 and state.resume_after_wait) return .{ .taken = false };
    const k: u32 = (bundle[2] >> 12) & 0xF;
    return jumpMode(mode, k == 0 or state.p[k] != 0) orelse RunError.UnknownForm;
}

/// The count slot's value.  Without S1[17], e0 gives 0 (kit 636) and 00600057 00048000 8a040300 steps up (1531): S1[15]
/// is the only other bit seen set there, so the rest are refused.
fn x17ECount(s1: u32, src: u32, v: u32) RunError!?u32 {
    if ((s1 >> 17) & 1 == 1) return (v -% 1) & 0xFFFF;
    if ((s1 >> 13) & 0xF == 0) return null;
    if (src == 0) return 0;
    return if ((s1 >> 15) & 1 == 1) (v +% 1) & 0xFFFF else RunError.UnknownForm;
}

/// The e walk op (fact 902, 908): 010 copy, 011 +1, 110 negate, 16 bits; others refused.
fn walkOp(op: u32, sv: u32) RunError!u32 {
    const v: u32 = switch (op) {
        2 => sv,
        3 => sv +% 1,
        6 => 0 -% sv,
        else => return RunError.UnknownForm,
    };
    return v & 0xFFFF;
}

test "x17.e steps A<h[29:25]> from A<S1[29:25]> by S2[24:20] (1849, kit 636)" {
    for ([_]struct { w: [3]u32, d: u32, want: u32 }{
        .{ .w = .{ 0xD4000FD7, 0x14340000, 0x80007100 }, .d = 10, .want = 0x2A1 },
        .{ .w = .{ 0xD4000FD7, 0x1C340000, 0x80007100 }, .d = 10, .want = 0x2E1 },
        .{ .w = .{ 0xDC000FD7, 0x14340000, 0x80007100 }, .d = 14, .want = 0x2A1 },
        .{ .w = .{ 0xD4000FD7, 0x14340000, 0x80107100 }, .d = 10, .want = 0x29F },
        .{ .w = .{ 0xD4000FD7, 0x14340000, 0x80207100 }, .d = 10, .want = 0x2A0 },
        .{ .w = .{ 0xD4000FD7, 0x14340000, 0x80407100 }, .d = 10, .want = 0xFD60 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| state.setA(@as(u32, @intCast(k)), 0x200 + 0x10 * @as(u32, @intCast(k)));
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.want, state.readA(c.d));
    }
}

/// x17imm, S1 class 011 + S2 class 111 (fact 134, 537): s<S1[10:7]> <- #h[26:11]; and the
/// ALU slot T = alu_word(code h[10:5], m = S1[13:11], #S1[23:20], a = s<S1[19:16]>, b =
/// s<S2[28:25]>) into s<S1[27:24]> and R<S2[16:13]>, from pre-bundle operands.  Refused: the
/// OPEN triples, the Y slot (S2[24:21] != 0), and two writes to one s.
fn execX17Imm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s2 >> 21) & 0xF != 0) return RunError.UnknownForm;
    const imm_dest: u32 = (s1 >> 7) & 0xF;
    const t_dest: u32 = (s1 >> 24) & 0xF;
    const r_dest: u32 = (s2 >> 13) & 0xF;
    if (t_dest != 0 and t_dest == imm_dest) return RunError.UnknownForm;
    const word: u32 = (h & (0x3F << 5)) | (((s1 >> 11) & 7) << 23) | (((s1 >> 20) & 0xF) << 19);
    const t: ?u32 = if (t_dest == 0 and r_dest == 0) null else blk: {
        // 537's OPEN triples (xori m3 #15, sel m1 #4) are outside alu_word's domain already.
        break :blk try aluWord(word, sx24(state.s[(s1 >> 16) & 0xF]), sx24(state.s[(s2 >> 25) & 0xF])) orelse return RunError.UnknownForm;
    };
    // 1897 (kits 606, 607, 657): code 0x3B with m 6 sets p<S2[20:17]> while s<S1[19:16]> >= 0 (0 itself is INFERRED).
    const flag_dest: u32 = (s2 >> 17) & 0xF;
    if (flag_dest != 0 and (h >> 5) & 0x3F == 0x3B and (s1 >> 11) & 7 == 6)
        state.p[flag_dest] = @intFromBool(sx24(state.s[(s1 >> 16) & 0xF]) >= 0);
    state.s[imm_dest] = (h >> 11) & 0xFFFF;
    if (t) |v| {
        state.s[t_dest] = v;
        if (r_dest != 0) state.r[r_dest] = v & 0xFFFF;
    }
}

fn execX17Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 24) & 0xF;
    const x_idx: u32 = (s1 >> 5) & 0xF;
    const y_idx: u32 = (s2 >> 1) & 0xF;
    const dest: u32 = (s2 >> 5) & 0xF;

    // fact 70: index 0 reads zero.
    const x_val: u32 = if (x_idx == 0) 0 else state.e[x_idx];
    const y_val: u32 = if (y_idx == 0) 0 else state.r[y_idx];
    const v = try agu10Eval(fn_op, x_val, y_val);
    // s<S1[23:20]> takes the same value (609), measured for fn 0 (x) only.
    const dest_s: u32 = (s1 >> 20) & 0xF;
    if (dest_s != 0 and fn_op != 0) return RunError.UnknownForm;
    if (dest != 0) state.r[dest] = v;
    if (dest_s != 0) state.s[dest_s] = v;
}

/// Ported from the Python ISA model X17OP.
/// Ops marked OPEN in the python table raise UnknownForm here.
fn x17opEval(op: u32, a: i32, b: i32, n: u32) RunError!u32 {
    const shift: u5 = @intCast(n & 0x1F);
    const result_signed: i64 = switch (op) {
        0 => (@as(i64, a) + @as(i64, b)) << shift, // (a + b) << n
        1 => blk: { // round-half-up shift right: (a + b + (1 << n >> 1)) >> n
            const half: i64 = if (shift == 0) 0 else (@as(i64, 1) << (shift - 1));
            break :blk (@as(i64, a) + @as(i64, b) + half) >> shift;
        },
        3, 15 => @as(i64, a) + @as(i64, b),
        4 => @as(i64, b) - @as(i64, a),
        5 => -@as(i64, a) - @as(i64, b) - 2,
        6 => blk: { // (a xor b) >> n
            const xored: u32 = (@as(u32, @bitCast(a)) ^ @as(u32, @bitCast(b))) & M24;
            break :blk @as(i64, xored >> shift);
        },
        8 => 0,
        9 => @as(i64, b),
        10 => @as(i64, @as(i32, @bitCast(n))),
        11 => @as(i64, b) << shift,
        12, 13, 14 => @as(i64, a),
        else => return RunError.UnknownForm,
    };
    // All results wrap back into 24 bits.
    const wrapped: u32 = @as(u32, @bitCast(@as(i32, @truncate(result_signed)))) & M24;
    return wrapped;
}

fn execX17Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];

    const op: u32 = (head >> 7) & 0xF;
    const dest_s: u32 = (s1 >> 24) & 0xF;
    const a_field: u32 = (s2 >> 25) & 0xF;
    const b_field: u32 = (s1 >> 16) & 0xF;
    const n: u32 = (s1 >> 20) & 0xF;

    // fact 70: source 0 reads zero, regardless of the register bank.
    const a_val: u32 = if (a_field == 0) 0 else state.s[a_field];
    const b_val: u32 = if (b_field == 0) 0 else state.s[b_field];

    const result = try x17opEval(op, sx24(a_val), sx24(b_val), n);
    // S1 class 000 (554): S2[4:3] = 11 also stores Y:[e<S2[24:21]>] <- s<2*S2[2:0]>, the value
    // before this bundle's write; S2[4:3] = 01 and a zero source index are OPEN.
    if (s1 >> 29 == 0) switch ((s2 >> 3) & 3) {
        3 => {
            const src: u32 = 2 * (s2 & 7);
            if (src == 0) return RunError.UnknownForm;
            const addr = try yAddrE(state, (s2 >> 21) & 0xF);
            state.putY(gpa, addr, state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
        },
        1 => return RunError.UnknownForm,
        else => {},
    };
    state.s[dest_s] = result;
}

test "x17.imm loads the scalar via sub-form dispatch" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b = try asm_mod.assembleOne("x17.imm s5, #0x0BEE");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x0BEE), state.s[5]);
}

test "x17.halt executes as a noop" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x1234;

    const b = try asm_mod.assembleOne("x17.halt");
    try executeBundle(testing.allocator, &state, b.slice());
    // halt must not scramble state.
    try testing.expectEqual(@as(u32, 0x1234), state.s[3]);
}

test "x17.alu op=0 shl matches own-x17alu-shl silicon" {
    // Pre-state: s8 = 0x246, s2 = 1.  Program: x17.alu s1, s8, s2, #0, #3.
    //   op 0 = (a + b) << n = (0x246 + 1) << 3 = 0x247 * 8 = 0x1238.
    // Silicon stored 0x1238 at Y:0x700 (own-x17alu-shl).
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x246;
    state.s[2] = 1;

    const b = try asm_mod.assembleOne("x17.alu s1, s8, s2, #0, #3");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x1238), state.s[1]);
}

test "x17.alu op=4 b-a matches own-x17alu-rsub silicon" {
    // Pre-state: s8 = 0x246, s4 = 0x701.  Program: x17.alu s1, s8, s4, #4, #3.
    //   op 4 = b - a = 0x701 - 0x246 = 0x4BB.  Silicon: Y:0x700 = 0x4BB.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x246;
    state.s[4] = 0x701;

    const b = try asm_mod.assembleOne("x17.alu s1, s8, s4, #4, #3");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x4BB), state.s[1]);
}

test "x17.alu register 0 reads as zero (fact 70)" {
    // Even if s0 holds a value, the a-field index 0 forces a = 0.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[0] = 0xDEAD;
    state.s[2] = 0x100;

    // x17.alu s1, s0, s2, #3, #0 -> op 3 = a + b.  a-field=0 -> a=0, b=0x100.
    const b = try asm_mod.assembleOne("x17.alu s1, s0, s2, #3, #0");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x100), state.s[1]);
}

test "x17sty k = 1 under p1 stores and runs on; fn 11 is y - i (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[1] = 1;
    state.e[2] = 0x1020;
    state.r[4] = 0x3004;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &.{ 0x20003017, 0x600105d1, 0x61fe7800 });
    try testing.expectEqual(@as(?u32, 0x323), state.getY(0x1020));
    try testing.expectEqual(@as(u32, 0x2FFE), state.e[2]);
    try testing.expect(!state.stop_now);
}

test "S2 class 110 loads, steps two A and counts (1877, kits 625, 658)" {
    const gpa = testing.allocator;
    // Frame A: A<k> = 0x200 + 0x10k, R<k> = 0x3000 + k, e<k> = 0x1000 + 0x10k, X:[A<k>] = 0xE0000 + k.
    for ([_]struct { w: [3]u32, s: u4, x: u32, a: u5, av: u32, e: u4 = 0, ev: u32 = 0, p: u4 = 0 }{
        .{ .w = .{ 0x14000017, 0xC02AA003, 0xC0204400 }, .s = 1, .x = 0xE0006, .a = 6, .av = 0x325A },
        .{ .w = .{ 0x0C000017, 0x402AA001, 0xC0204400 }, .s = 1, .x = 0xE0002, .a = 2, .av = 0x323A },
        .{ .w = .{ 0xA4000017, 0x6002A001, 0xC0604814 }, .s = 2, .x = 0xE0003, .a = 3, .av = 0x291 },
        .{ .w = .{ 0x1C000017, 0x2002A003, 0xC0504400 }, .s = 1, .x = 0xE0001, .a = 6, .av = 0x270 },
        .{ .w = .{ 0x8C000017, 0xD802A034, 0xC06761D4 }, .s = 8, .x = 0xE0006, .a = 9, .av = 0x231, .e = 7, .ev = 0x106F, .p = 3 },
        .{ .w = .{ 0x04000017, 0x20CEA500, 0xC0204801 }, .s = 2, .x = 0xE0009, .a = 3, .av = 0x3463 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        for (1..16) |k| {
            const i: u32 = @intCast(k);
            state.setA(@as(u5, @intCast(k)), 0x200 + 0x10 * i);
            state.r[k] = 0x3000 + i;
            state.e[k] = 0x1000 + 0x10 * i;
            try state.putX(gpa, 0x200 + 0x10 * i, 0xE0000 + i);
        }
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(c.x, state.s[c.s]);
        try testing.expectEqual(c.av, state.readA(c.a));
        if (c.e != 0) try testing.expectEqual(c.ev, state.e[c.e]);
        if (c.p != 0) try testing.expectEqual(@as(u8, 1), state.p[c.p]);
    }
}

test "x17 xpm counts e4 into p (fact 985)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const b = [_]u32{ 0x3282ad57, 0x9802a076, 0xc6044d01 };
    state.a[12] = 0x2C0;
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 } }) |row| {
        state.e[4] = row[0];
        state.p[7] = 1 - @as(u8, @intCast(row[2]));
        try executeBundle(testing.allocator, &state, &b);
        try testing.expectEqual(row[1], state.e[4]);
        try testing.expectEqual(@as(u8, @intCast(row[2])), state.p[7]);
    }
    try testing.expectEqual(@as(u32, 0x2C3), state.a[12]);
}

test "x17ld S1[22:15] = 5 jumps back on p<S1[5:3]> (facts 1007-1009)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x00028039, 0x61915008 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[7] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x00028039, 0x61915008 });
    try testing.expectEqual(@as(?i32, -0x1BB), state.pending_jmp_offset);
}

test "a0200017 60300002 80202004 jumps after two slots on p<S2[15:12]> (1921, kit 676)" {
    // One-syllable adds s3 += s5 follow it.  Offset 10: q + 3 and q + 4 are the slots, q + 5 .. q + 9 are skipped on p2.
    for ([_][2]u32{ .{ 0, 24 }, .{ 1, 19 } }) |c| {
        var prog = [_]u32{ 0xA0200017, 0x60300002, 0x80202004 } ++ @as([24]u32, @splat(0x540199C5)) ++ [_]u32{ 0x00000017, 0x31308000, 0xA0000000 };
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[5] = 1;
        state.p[2] = @intCast(c[0]);
        _ = try runFrom(testing.allocator, &state, &prog, 0, 64);
        try testing.expectEqual(c[1], state.s[3]);
    }
}

test "S1 class 000 with S2 class 100: what e<S2[11:8]> takes without S1[18] (1922, kit 677)" {
    // {S2[26:25], S1[17]}, e4 = 0x1040: a, a, 0, 0, 0, a + 1, -a, 1; s6 takes the constant.
    for ([_]u32{ 0x1040, 0x1040, 0, 0, 0, 0x1041, 0xEFC0, 1 }, 0..) |want, op| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[4] = 0x1040;
        const k: u32 = @intCast(op);
        try executeBundle(testing.allocator, &state, &.{ 0x40C08017, 0x00100001 | (k & 1) << 17, 0x80000340 | (k >> 1) << 25 });
        try testing.expectEqual([2]u32{ want, 0x400 }, [2]u32{ state.e[3], state.s[6] });
    }
}

test "2ba2a037 00000013 20002014 sets p1 to cond 13 on R10 - A10 (1918, kit 675)" {
    for ([_][2]u32{ .{ 37, 0 }, .{ 42, 1 }, .{ 43, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[10] = c[0];
        state.setA(10, 42);
        try executeBundle(testing.allocator, &state, &.{ 0x2BA2A037, 0x00000013, 0x20002014 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[1]);
    }
}

test "x17sty op 0xE at n = 0 passes a beside its Y store (fact 1018)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0xFFF0F0;
    state.s[5] = 0x523;
    state.e[1] = 0x7A0;
    try executeBundle(testing.allocator, &state, &.{ 0x800001d7, 0xa8008800, 0x62001a0a });
    try testing.expectEqual(@as(u32, 0xF0F0), state.r[1]);
    try testing.expectEqual(@as(?u32, 0x523), state.getY(0x7A0));
}

test "x17rsub op 2 clears its p beside op 0's writes (fact 1020)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[1] = 1;
    state.r[2] = 0xFFFF;
    state.s[2] = 7;
    state.a[5] = 0x205;
    state.r[8] = 0x3008;
    try executeBundle(testing.allocator, &state, &.{ 0xaba00017, 0x0310a812, 0x26000104 });
    try testing.expectEqual(@as(u8, 0), state.p[1]);
    try testing.expectEqual(@as(u32, 0), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.a[5]);
    try testing.expectEqual(@as(u32, 0), state.r[8]);
}

test "x17ms mux 1 loads 0, writes its A and sets its p (fact 1024)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.e[9] = 0x1090;
    try state.putY(testing.allocator, 0x1090, 0xE209);
    try executeBundle(testing.allocator, &state, &.{ 0x1c229617, 0x11048a93, 0xa0000002 });
    try testing.expectEqual(@as(u32, 0), state.s[1]);
    try testing.expectEqual(@as(?u32, 0x123), state.getY(0x1090));
    try testing.expectEqual(@as(u32, 0x14B0), state.a[6]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
}

test "S2 class 100 counts into a p and jumps to itself while it was set (1879, kit 658)" {
    for ([_]struct { p6: u8, e8: u32, passes: u32, left: u32 }{
        .{ .p6 = 0, .e8 = 0x1080, .passes = 1, .left = 0x107F },
        .{ .p6 = 1, .e8 = 0x900, .passes = 0x901, .left = 0xFFFF },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[6] = c.p6;
        state.e[8] = c.e8;
        state.s[6] = 0x123;
        var passes: u32 = 0;
        while (true) {
            passes += 1;
            state.pending_jmp_offset = null;
            try executeBundle(testing.allocator, &state, &.{ 0x00C00017, 0x01630C00, 0x80086000 });
            if (state.pending_jmp_offset == null) break;
            try testing.expectEqual(@as(?i32, 0), state.pending_jmp_offset);
        }
        try testing.expectEqual(c.passes, passes);
        try testing.expectEqual(c.left, state.e[8]);
        try testing.expectEqual(@as(u8, 1 - c.p6), state.p[6]);
        try testing.expectEqual(@as(u32, 0), state.s[6]);
    }
}

test "S2 class 100's other slots: s from an e, a count into p4, e0 with no count (1879, kits 636, 657)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x80E5D7F7, 0x00FC0003, 0x84014108 });
    try testing.expectEqual(@as(u32, 0x1010), state.s[7]);
    try testing.expectEqual(@as(?i32, 0xE), state.pending_jmp_offset);
    try testing.expect(state.arm_now);
    state = .{};
    state.e[2] = 0x1020;
    try executeBundle(testing.allocator, &state, &.{ 0x0A008017, 0x02064800, 0x80520600 });
    try testing.expectEqual(@as(u32, 0x101F), state.e[2]);
    try testing.expectEqual(@as(u32, 0x400), state.e[6]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try executeBundle(testing.allocator, &state, &.{ 0xD4000FD7, 0x14344000, 0x80007100 });
    try testing.expectEqual(@as(u32, 0), state.e[2]);
}

test "x17e 00023a97 waits in play and writes e3 and e6 (fact 1026)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x00023a97, 0x0086ca00, 0x80030300 }));
    state.resume_after_wait = true;
    try executeBundle(testing.allocator, &state, &.{ 0x00023a97, 0x0086ca00, 0x80030300 });
    try testing.expectEqual(@as(u32, 0x11D4), state.e[3]);
    try testing.expectEqual(@as(u32, 0x102F), state.e[6]);
}

test "x17 1c000017 counts e5 down into p3 (fact 1046)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.a[6] = 0x777;
        state.a[7] = 0x777;
        try state.putX(testing.allocator, 0x777, 0xEA8B);
        try executeBundle(testing.allocator, &state, &.{ 0x1C000017, 0xD802A034, 0xC0056D40 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0xEA8B), state.s[11]);
        try testing.expectEqual(@as(u32, 0x778), state.a[8]);
    }
}

test "x17 c0960017 adds R8 into A12 and R8 (fact 1051)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[12] = 0x2C0;
    state.r[8] = 0x3008;
    try executeBundle(testing.allocator, &state, &.{ 0xC0960017, 0x100500A0, 0x40000110 });
    try testing.expectEqual(@as(u32, 0x32C8), state.a[12]);
    try testing.expectEqual(@as(u32, 0x32C8), state.r[8]);
}

test "x17 8c000017 4002a001 loads s2 from X:[A2] and steps A3 (fact 1057)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[2] = 0x220;
    state.a[3] = 0x230;
    try state.putX(testing.allocator, 0x220, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x8C000017, 0x4002A001, 0xC0004800 });
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[2]);
    try testing.expectEqual(@as(u32, 0x220), state.a[2]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
}

test "8c000017 7802a021 loads s1 through A3 and counts e5 into p2 (fact 1067)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.a[3] = 0x777;
        try state.putX(testing.allocator, 0x777, 0xFDA9);
        try executeBundle(testing.allocator, &state, &.{ 0x8C000017, 0x7802A021, 0xC0054540 });
        try testing.expectEqual(@as(u32, 0xFDA9), state.s[1]);
        try testing.expectEqual(@as(u32, 0x778), state.a[3]);
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[2]);
    }
}

test "the x17 head ALU slot takes its m and # (1867)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 4;
    state.s[5] = 0x10;
    try executeBundle(testing.allocator, &state, &.{ 0x0D4298D7, 0x00C42700, 0xCA200000 });
    try testing.expectEqual(@as(u32, 0x100), state.s[5]);
}

test "0x17's count sets p<S2[20:17]> while it is above 0 (fact 1874)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 }, .{ 0x8001, 0x8000, 0 } }) |c| {
        for ([_]struct { u32, usize }{ .{ 0x17060048, 3 }, .{ 0x17040048, 2 }, .{ 0x17160048, 11 } }) |w| {
            var state = State{};
            defer state.deinit(testing.allocator);
            state.e[2] = c[0];
            state.p[w[1]] = @intCast(c[2] ^ 1);
            try executeBundle(testing.allocator, &state, &.{ 0x400001D7, 0xA8440303, w[0] });
            try testing.expectEqual(c[1], state.e[2]);
            try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[w[1]]);
        }
    }
    var state = State{};
    defer state.deinit(testing.allocator);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x400001D7, 0xA8440303, 0x17060008 }));
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x400001D7, 0xA0440303, 0x17060048 }));
}
