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

const slots = @import("x17_slots.zig");

const x16_zig = @import("x16.zig");

const scalar_zig = @import("scalar.zig");
const Jump = scalar_zig.Jump;
const jumpMode = scalar_zig.jumpMode;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const SelfLoop = state_zig.SelfLoop;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const alu_slot_zig = @import("alu_slot.zig");
const Slot = alu_slot_zig.Slot;
const sReg = alu_slot_zig.sReg;

const x19_zig = @import("x19.zig");
const rCond = x19_zig.rCond;

/// Classify an x17 bundle by its (S1 class, S2 class) field pair.
///   S2 class 101                      -> halt (no state change)
///   S1 class 011 + S2 class 111       -> imm load
///   S1 class 001 + S2 class 111       -> alu
/// Everything else is UnknownForm for now.
pub fn execX17(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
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
    return switch (s2_class) {
        0 => slots.class0(state, bundle),
        1 => slots.class1(state, bundle),
        2 => slots.class2(state, bundle),
        3 => execX17Class3(gpa, state, bundle),
        4 => execX17E(state, bundle),
        6 => if (isX17Load(s1)) execX17Load(state, bundle) else if (s1_class == 0) execX17Alu05(gpa, state, bundle) else if ((s1_class == 1 or s1_class == 2) and (bundle[0] >> 27) & 1 == 0) execX17Xld(state, bundle) else RunError.UnknownForm,
        else => slots.class7(gpa, state, bundle),
    };
}

/// Class 3's slots, and what a jump to itself comes to (1916, 1966).  With no predicate named it never ends: the store
/// lands and the run stops (648, 667); where the word also moves the store's address the stores go on (667): refused.
/// On p<S1[6:3]> it goes round with its two slots until one of them clears p (1259), and spins where none does (1254).
fn execX17Class3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const e_dest = (s1 & 7) << 1 | bundle[0] >> 31;
    const k = (s1 >> 3) & 0xF;
    const itself = (s1 >> 27) & 1 == 0 and (bundle[2] >> 14) & 0x7FF == 0;
    const taken = itself and (k == 0 or state.p[k] != 0);
    if (taken and k == 0 and e_dest != 0 and e_dest == (s1 >> 15) & 0xF) return RunError.UnknownForm;
    try slots.class3(gpa, state, bundle);
    if (itself) try goRound(state, taken, k, e_dest);
}

fn goRound(state: *State, taken: bool, k: u32, e_dest: u32) RunError!void {
    if (!taken) {
        state.self_loop = null;
        return;
    }
    var now: SelfLoop = .{ .q = state.pc, .s = state.s, .e = state.e, .r = state.r, .a = state.a, .p = state.p, .bit = state.stream_bit };
    now.e[e_dest] = 0;
    const spins = if (state.self_loop) |last| std.meta.eql(last, now) else false;
    state.self_loop = now;
    if (k != 0 and !spins) return;
    state.stop_now = true;
    if (k != 0) state.spin_at = state.pc;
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
    const yv: u32 = (if ((s1 >> 28) & 1 == 1) state.getY(y_addr) orelse 0 else state.yd) & M24;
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
            5 => imm, // 1967 (kit 688, one word)
            // 1024: mux 1 loads 0 (0xE209 in Y gave 0)
            1 => 0,
            else => return RunError.UnknownForm,
        };
    }
    // 878, 1024: A<{S1[3:0], h[31]}> <- #h[20:5].
    const dest_a = try aDest(h, s1);
    const p_dest: u32 = (s1 >> 4) & 0xF;
    const flag: ?bool = if (p_dest == 0) null else try slots.class5Flag(state, bundle) orelse return;
    if (dest_a != 0) state.setA(dest_a, imm);
    if (flag) |on| state.p[p_dest] = @intFromBool(on);
    const st_src: u32 = (s1 >> 24) & 0xF;
    const st_val: u32 = state.s[st_src] & M24;
    if (st_src != 0) state.putY(gpa, y_addr, st_val) catch return RunError.OutOfMemory;
    const r_dest: u32 = (s2 >> 5) & 0xF;
    if (r_dest != 0) state.r[r_dest] = imm;
    const e_dest: u32 = ((s2 & 1) << 3) | (s1 >> 29);
    if (e_dest != 0) state.e[e_dest] = imm;
    if (ld_dest != 0) state.s[ld_dest] = ld_val;
    if ((s1 >> 28) & 1 == 1) state.yd = yv; // the fresh read sets yd (571)
}

/// S2 class 110's address layout: S1[13] set, S1[14] clear, and S1[17:15] 5 for the X load, 2 for the sum (2058) or 0.  Every word measured has it but x17xld's own (141, 528).
fn isX17Load(s1: u32) bool {
    return s1 & 0x6000 == 0x2000 and switch ((s1 >> 15) & 7) {
        0, 2, 5 => true,
        else => false,
    };
}

/// The head's ALU word with b = s<S2[28:25]>.
fn headSlot(state: *const State, bundle: []const u32) Slot {
    var k = Slot.ofHead(state, bundle[0], 0);
    k.s[1] = sReg(state, (bundle[2] >> 25) & 0xF);
    return k;
}

/// 1877 (kits 463 to 465, 469, 471, 489, 578, 586, 588, 601, 609, 658): an S2 of class 110 loads X, steps an A, counts an e
/// and runs the head's ALU word, all from the registers as they were.
///   s<S2[13:10]> by S1[17:15]: 5 X:[A<{S2[1:0], S1[31:29]}>], 2 the sum (2058, kit 696)
///   sum = fn S2[24:20] of A<h[30:26]> and R<S1[21:18]> (6 to 11 wrapped by R<S2[5:2]>, 0x16's field: INFERRED)
///   A<{S1[3:0], h[31]}> <- sum; A<S1[26:22]> <- sum + A<S1[12:8]>
///   e<S2[9:6]> <- e<S2[19:16]> - 1 with S1[28] (2024, kit 696; most words measured have the same e in both fields: which is
///   the source is INFERRED)
///   p<S1[7:4]> <- that count > 0, signed 16 bits, with S1[27], else the head's ALU flag with b = s<S2[28:25]> (1967, 2063)
///   s<h[18:15]> <- the class-05 word h of s<h[14:11]> and s<S2[28:25]>
fn execX17Load(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const loads = (s1 >> 17) & 1 == 1;
    const sums = (s1 >> 16) & 1 == 1;
    const ld_dest: u32 = if (loads or sums) (s2 >> 10) & 0xF else 0;
    const alu_dest: u32 = (h >> 15) & 0xF;
    const counts = (s1 >> 28) & 1 == 1;
    const count_flag = (s1 >> 27) & 1 == 1;
    const p_dest = (s1 >> 4) & 0xF;
    if (alu_dest != 0 and alu_dest == ld_dest) return RunError.UnknownForm;
    if (!counts and ((s1 >> 27) & 3 != 0 or (s2 >> 6) & 0xF != 0)) return RunError.UnknownForm;
    if (alu_dest != 0 and aluOpen(&xld_alu_open, h)) return RunError.UnknownForm;
    const slot = headSlot(state, bundle);
    const alu_v: ?u32 = if (slot.streams(state)) try slot.value(state) orelse return else if (alu_dest == 0) null else try aluWord(h, sx24(slot.s[0]), sx24(slot.s[1])) orelse
        return RunError.UnknownForm;
    const fn_op: u32 = (s2 >> 20) & 0x1F;
    const raw = aguXrEval(fn_op, state.readA((h >> 26) & 0x1F), state.r[(s1 >> 18) & 0xF]);
    const sum = if (aguWraps(fn_op) and (s2 >> 2) & 0xF != 0) wrapOnce(state, raw, (s2 >> 2) & 0xF) else raw;
    const second = (agu_zig.reversedStep(state, fn_op, sum, (s2 >> 2) & 0xF) +% state.readA((s1 >> 8) & 0x1F)) & 0xFFFF;
    const count = (state.e[(s2 >> 16) & 0xF] -% 1) & 0xFFFF;
    const flag: ?bool = if (p_dest == 0) null else if (count_flag) sx16(count) > 0 else try slots.class6Flag(state, bundle) orelse return;

    if (sums and ld_dest != 0) state.s[ld_dest] = sum & 0xFFFF;
    if (loads) state.s[ld_dest] = (state.readX(state.readA(((s2 & 3) << 3) | s1 >> 29)) orelse 0) & M24;
    if (alu_v) |v| if (alu_dest != 0) {
        state.s[alu_dest] = v;
    };
    const a_dest = try aDest(h, s1);
    if (a_dest != 0) state.setA(a_dest, sum);
    if ((s1 >> 22) & 0x1F != 0) state.setA((s1 >> 22) & 0x1F, second);
    if (counts and (s2 >> 6) & 0xF != 0) state.e[(s2 >> 6) & 0xF] = count;
    if (flag) |on| state.p[p_dest] = @intFromBool(on);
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
    state.s[dest] = (try aluWord(head, sx24(a_val), sx24(b_val))) orelse return RunError.UnknownForm;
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
    // S2[3:0] = 4 stops the program one bundle later and loads s<h[24:21]> from a counter that
    // rises 9 a run (fact 448); its value is unmeasured, so a dest is refused.
    if (s2 & 0xF == 4 and (s1 >> 17) & 0xFF == 0) {
        if (dest_s != 0) return RunError.UnknownForm;
        state.stop_pending = true;
        return;
    }
    const go = try x17EJump(state, bundle);
    const src: u32 = (s2 >> 16) & 0xF;
    const src_val: u32 = if (src == 0) 0 else state.e[src];
    const count: ?u32 = try x17ECount(s1, src, src_val);
    try slots.class4(state, bundle);
    if (count) |v| {
        const dest_e: u32 = (s1 >> 13) & 0xF;
        const dest_p: u32 = (s1 >> 9) & 0xF;
        if (dest_e != 0) state.e[dest_e] = v;
        if (dest_p != 0 and (s1 >> 17) & 1 == 1) state.p[dest_p] = @intFromBool(sx16(v) > 0);
    }
    if (go.arms) state.arm_now = true;
    if (go.taken) x17EOffset(state, bundle);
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
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x400001D7, 0xA0440303, 0x17060048 }));
}

test "class 110 steps an A above 15 too (2002, kit 695)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(15, 0x178);
    try executeBundle(testing.allocator, &state, &.{ 0x3C000017, 0x0002A008, 0xC0005802 });
    try testing.expectEqual(@as(u32, 0x179), state.readA(16));
}

test "0x17 class 110: S1[28] counts, S1[27] picks whose flag p takes (2063)" {
    const gpa = testing.allocator;
    // e3 <- e3 - 1, p1 <- s1 + 0 >= 0 (code 0x0B m 2 #7) or the count > 0.
    for ([_]struct { s1: u32, own: u32, want: u8 }{
        .{ .s1 = 0x10002010, .own = 0xFFFFF0, .want = 0 },
        .{ .s1 = 0x10002010, .own = 5, .want = 1 },
        .{ .s1 = 0x18002010, .own = 0xFFFFF0, .want = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[3] = 9;
        state.s[1] = c.own;
        try executeBundle(gpa, &state, &.{ 0x17 | 0x0B << 5 | 7 << 19 | 2 << 23, c.s1, 0xC0000000 | 1 << 25 | 3 << 16 | 3 << 6 });
        try testing.expectEqual(@as(u32, 8), state.e[3]);
        try testing.expectEqual(c.want, state.p[1]);
    }
}
