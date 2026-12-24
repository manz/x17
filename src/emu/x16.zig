//! Low5 0x16.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;
const agu10Eval = agu_zig.agu10Eval;
const agu10bEval = agu_zig.agu10bEval;
const aguWraps = agu_zig.aguWraps;
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const alu_zig = @import("alu.zig");
const ALU05 = alu_zig.ALU05;
const alu05Eval = alu_zig.alu05Eval;
const aluWord = alu_zig.aluWord;
const aluWordOv = alu_zig.aluWordOv;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const mac_zig = @import("mac.zig");
const M24 = num_zig.M24;
const asrRound = num_zig.asrRound;
const in24 = num_zig.in24;
const lsr24 = num_zig.lsr24;
const roundShr = num_zig.roundShr;
const rshRound = num_zig.rshRound;
const satShl = num_zig.satShl;
const shl7 = num_zig.shl7;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const run_zig = @import("run.zig");
const yAddrE = run_zig.yAddrE;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const x00_zig = @import("x00.zig");
const cond646 = x00_zig.cond646;
const condAluOn = x00_zig.condAluOn;
const flagLogic = x00_zig.flagLogic;

pub fn execX16Hd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 3) return RunError.UnknownForm;
    const head = bundle[0];
    const s2 = bundle[2];
    const dest_s: u32 = (head >> 15) & 0xF;
    const a_s: u32 = (head >> 11) & 0xF;
    const b_s: u32 = (s2 >> 25) & 0xF;
    if (dest_s == 0) return;
    const av: u32 = if (a_s == 0) 0 else state.s[a_s];
    const bv: u32 = if (b_s == 0) 0 else state.s[b_s];
    // Full class-05 word with its [25:19] m/s modifiers (fact 210).
    const v = (try aluWord(head, sx24(av), sx24(bv))) orelse return RunError.UnknownForm;
    state.s[dest_s] = v;
}

/// S2 class 001 with an ALU slot in its head: fact 121's multiply (jump, store) runs beside it (1866).  Both read first.
pub fn execX16HdMul(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const before = state.s;
    try execX16Hd(gpa, state, bundle);
    const dest: u32 = (bundle[0] >> 15) & 0xF;
    const sum = state.s[dest];
    state.s[dest] = before[dest];
    try execX16Mul2(gpa, state, bundle);
    state.s[dest] = sum;
}

/// 917: x16 with S1 / S2 class 000 and head[26:25] != 11 (not the shifter) jumps like mul2
/// (893, 905): q + sx15(S2[23:9]) after two delay bundles, taken iff S1[8:5] = 0 or
/// p<S1[8:5]> (+ 0x5F on p2 measured).  Measured with no s dest (head[24:21], S1[11:8] = 0):
/// other slots refused.
pub fn x16Jump(state: *State, bundle: []const u32) RunError!void {
    if ((bundle[1] >> 8) & 0xF != 0) return RunError.UnknownForm;
    // 1573 (kits 417, 418, ck42): with head[24:21] != 0 it loads s<head[24:21]> <- X:[A<S2[7:4]>] beside the
    // jump (00200016 04005000 000000a8: s1 <- X:[A10], jump on p4; 00200016 03005000 00000088: s1 <- X:[A8],
    // on p3; 0x7A0 / 0x780 from 402's X). Measured with S2[3:0] = 8 and an offset of 0 only; other S2 low
    // bits refused.
    const ld_s: u32 = (bundle[0] >> 21) & 0xF;
    if (ld_s != 0) {
        if (bundle[2] & 0xF != 8) return RunError.UnknownForm;
        state.s[ld_s] = (state.getX(state.readA((bundle[2] >> 4) & 0xF)) orelse 0) & M24;
    }
    const off: u32 = (bundle[2] >> 9) & 0x7FFF;
    // 1271, 1279, 1294: the predicate is p<S1[27:24]>, or p<S1[6:3]> when that field is 0 (p0
    // always): 00008496 0b000006 00003c00 is taken iff p11, 44029556 0a100058 0000be00 iff p10
    // (only p2, its S1[8:5], set: falls through, retracting 917's p<S1[8:5]>), 9c000016 00180033
    // 880c1c04 iff p6 (S1[27:24] = 0, S1[6:3] = 6; a binary split of p1..p15, mk50).
    // 1343: 44029556 0a100058 0000be00 also loads A16 <- #h[20:5] = 0x14AA, taken or not (a
    // marker stored through A16 landed there right after it; the next bundle's X:[A16] load read
    // that cell).  Which field names A16 (S1[20:16] = 0x10?) is OPEN.  Only that word.
    if (bundle[0] == 0x44029556 and bundle[1] == 0x0A100058 and bundle[2] == 0x0000BE00) state.setA(16, (bundle[0] >> 5) & 0xFFFF);
    const hi: u32 = (bundle[1] >> 24) & 0xF;
    const p_sel: u32 = if (hi != 0) hi else (bundle[1] >> 3) & 0xF;
    if (p_sel != 0 and state.p[p_sel] == 0) return;
    state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
}

/// 923, 924: x16 with S1[23:21] = 001, S2[31] = 1 and S2[29] = 0 calls the arm's base (928) +
/// S2[21:9] after two delay bundles, linking past them.  Its other
/// slots are unmeasured; an open link is replaced (1042).
pub fn x16Call(state: *State, bundle: []const u32) RunError!void {
    if (state.call_pending) return RunError.UnknownForm;
    const target: usize = state.call_base + ((bundle[2] >> 9) & 0x1FFF);
    state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
    state.call_pending = true;
    state.call_pending_moves = true;
}

pub fn execX16Mul2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest_s: u32 = (((s2) & 0x3) << 2) | ((s1 >> 30) & 0x3);
    const a_s: u32 = (s1 >> 1) & 0xF;
    const b_s: u32 = (s1 >> 26) & 0xF;
    const half: bool = (s1 & 1) == 1;
    // 893: a relative jump to q + sx15(S2[23:9]) after two delay bundles while S1[14:13] = 0
    // (either bit set blocks it; no p condition).  A zero offset is OPEN (it re-ran the
    // store in one frame): no jump.
    // 905: taken only when S1[8:5] = 0 or p<S1[8:5]> = 1.  S1[14] wedges: refused.
    const off: u32 = (s2 >> 9) & 0x7FFF;
    if ((s1 >> 14) & 1 == 1) return RunError.UnknownForm;
    const p_sel: u32 = (s1 >> 5) & 0xF;
    const p_ok = p_sel == 0 or state.p[p_sel] != 0;
    if ((s1 >> 13) & 1 == 0 and p_ok and off != 0) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
    // S2[3:2] = 11: X:[A<S2[8:4]>] <- s<S1[25:22]> (fact 209).
    if ((s2 >> 2) & 3 == 3) {
        try state.putX(gpa, state.readA((s2 >> 4) & 0x1F), state.s[(s1 >> 22) & 0xF] & M24);
    }
    if (dest_s == 0) return;
    // head[28] = 0: the multiply slot writes 0 (fact 121).
    if ((head >> 28) & 1 == 0) {
        state.s[dest_s] = 0;
        return;
    }
    // 24-bit signed operands, 24-bit result (698).
    const av: i64 = if (a_s == 0) 0 else sx24(state.s[a_s]);
    const bv: i64 = if (b_s == 0) 0 else sx24(state.s[b_s]);
    const prod: i64 = av * bv;
    const round_bias: i64 = if ((head >> 30) & 1 == 1) @as(i64, 1) << 22 else 0;
    const shifted: i64 = (prod + round_bias) >> 23;
    const v: i64 = if (half) shifted >> 1 else shifted;
    state.s[dest_s] = @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24;
}

/// S1 class != 000 with S2 class 101: head[28] runs the multiply,
/// s<4*S2[1:0] + S1[31:30]> <- s<S1[4:1]> * s<S2[5:2]> >> 23 (fact 212).
pub fn execX16AguMul(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest: u32 = ((s2 & 3) << 2) | ((s1 >> 30) & 3);
    // S1[30:28] = 000 also runs the 120 form's s slot, both reading the old s (638).
    const slot = if ((s1 >> 28) & 7 == 0) try x16Agu2Slot(state, bundle) else null;
    const a: i64 = sx16(state.s[(s1 >> 1) & 0xF]);
    const b: i64 = sx16(state.s[(s2 >> 2) & 0xF]);
    const prod: u32 = if ((h >> 28) & 1 == 0) 0 else @truncate(@as(u64, @bitCast((a * b) >> 23)) & 0xFFFF);
    if (slot) |w| {
        if (w.dest != 0 and w.dest == dest) return RunError.UnknownForm;
        if (w.dest != 0) state.s[w.dest] = w.val;
    }
    if (dest != 0) state.s[dest] = prod;
}

/// S1 class 000, S2 class 101 (fact 120): mux S1[17:15] = 001 runs
/// (S2[8] ? AGU10 : AGU10B)[S1[29:26]](e<S2[24:21]>, R<S1[21:18]>) into
/// s<S1[12:9]>; mux 000 writes 0.
pub fn execX16Agu2(state: *State, bundle: []const u32) RunError!void {
    if (bundle[2] & 3 != 0) return RunError.UnknownForm;
    const w = try x16Agu2Slot(state, bundle);
    // 1896 (kits 361, 397, 403, 657): R<S2[16:13]> and e<S1[25:22]> take the same step of e<S2[24:21]> whatever the s mux.
    const dest_r: u32 = (bundle[2] >> 13) & 0xF;
    const dest_e: u32 = (bundle[1] >> 22) & 0xF;
    const v = if (dest_r | dest_e != 0) try x16Agu2Step(state, bundle) else 0;
    if (w.dest != 0) state.s[w.dest] = w.val;
    if (dest_r != 0) state.r[dest_r] = v;
    if (dest_e != 0) state.e[dest_e] = v;
    x16Agu2Flag(state, bundle);
}

/// 1923 (kit 680): p<S2[20:17]> <- 0x00's flag function h[24:19] (1899) of p<S2[12:9]> and p<S1[8:5]>, p0 reading 1.  20 (its
/// code h[10:5] is 0x0B, not 0x0E) is s1 != s2 (1920); which fields name the two is OPEN.  Other functions write nothing.
fn x16Agu2Flag(state: *State, bundle: []const u32) void {
    const dest: u32 = (bundle[2] >> 17) & 0xF;
    if (dest == 0) return;
    const n: u32 = (bundle[0] >> 19) & 0x3F;
    const a = flagSet(state, bundle[2] >> 9);
    const b = flagSet(state, bundle[1] >> 5);
    const f = if (n == 20) (state.s[1] ^ state.s[2]) & M24 != 0 else flagLogic(n, a, b) orelse return;
    state.p[dest] = @intFromBool(f);
}

fn flagSet(state: *const State, k: u32) bool {
    return k & 0xF == 0 or state.p[k & 0xF] != 0;
}

/// The 120 form's s slot, s<S1[12:9]> <- mux S1[17:15]; also runs beside agumul (638).
fn x16Agu2Slot(state: *State, bundle: []const u32) RunError!struct { dest: u32, val: u32 } {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const mux: u32 = (s1 >> 15) & 7;
    if ((s1 >> 13) & 1 == 0 or (s1 >> 30) & 1 == 1) return RunError.UnknownForm;
    const x: u32 = state.e[(s2 >> 21) & 0xF];
    const dest: u32 = (s1 >> 9) & 0xF;
    const v: u32 = switch (mux) {
        // 610: mux 0's 0 reads the head code h[10:5] somehow (code 12 gave 1): only code 14's 0
        // is measured.
        0 => if (dest != 0 and (bundle[0] >> 5) & 0x3F != 14) return RunError.UnknownForm else 0,
        1 => try x16Agu2Step(state, bundle),
        // 638: Y:[x][7:0] << 8; no gate seen (not swept).
        3 => ((state.getY(x) orelse 0) << 8) & M24,
        else => return RunError.UnknownForm,
    };
    return .{ .dest = dest, .val = v };
}

/// (S2[8] ? AGU10 : AGU10B)[S1[29:26]](e<S2[24:21]>, R<S1[21:18]>).
fn x16Agu2Step(state: *const State, bundle: []const u32) RunError!u32 {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 26) & 0xF;
    const x: u32 = state.e[(s2 >> 21) & 0xF];
    const y: u32 = state.r[(s1 >> 18) & 0xF];
    return if ((s2 >> 8) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y);
}

/// S1 class 011, S2 class 000: S2[3] latches xi <- S2[8:4], then
/// s<S1[31:28]> <- X:[A<xi>][15:0] (fact 216).
pub fn execX16Xld(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s2 >> 3) & 1 == 1) state.x16_xi = (s2 >> 4) & 0x1F;
    const xi = state.x16_xi orelse return RunError.UnknownForm;
    const dest: u32 = (s1 >> 28) & 0xF;
    const addr: u32 = if (xi == 0) 0 else state.readA(xi & 0x1F);
    if (dest != 0) state.s[dest] = (state.readX(addr) orelse 0) & 0xFFFF;
    // 1344, 1903: then A<{S1[3:0], h[31]}> <- #h[20:5].
    const a_dest = try aDest(bundle[0], s1);
    if (a_dest != 0) state.setA(a_dest, (bundle[0] >> 5) & 0xFFFF);
}

/// S2 class 010 (fact 119, 208): the X16 ALU, plus x18's
/// X slot into s<head[24:21]>: mux S1[14:12] = 101 with S2[12:11] = 10
/// reads Y:[e<S2[24:21]>]; 001 takes #head[20:5].
pub fn execX16Xs(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const wide = (s1 >> 24) & 1 == 1;
    const fn_op: u32 = (s2 >> 6) & 0x1F;
    const y: u32 = state.r[((s2 & 3) << 2) | (s1 >> 30)];
    // S1[24] picks agu_xr for R<S2[16:13]>, wrapped once by R<S2[5:2]> (568).
    const imm: u32 = (h >> 5) & 0xFFFF;
    const x = state.readA((s1 >> 25) & 0x1F);
    const agu = aguXrEval(fn_op, x, y);
    const rv: u32 = if (wide) wrapOnce(state, agu, if (aguWraps(fn_op)) (s2 >> 2) & 0xF else 0) else imm;
    const rd: u32 = (s2 >> 13) & 0xF;
    const sv = if ((h >> 21) & 0xF == 0) 0 else try x16XsLoad(state, bundle);
    try x16Alu(state, s1, s2);
    if ((h >> 21) & 0xF != 0) state.s[(h >> 21) & 0xF] = sv;
    if (rd != 0) state.r[rd] = rv;
    // 1699, 1852, 1905: p<S2[20:17]> <- the compare the AGU makes beside that sum.
    const p_dest: u32 = (s2 >> 17) & 0xF;
    if (p_dest != 0) state.p[p_dest] = @intFromBool(aguFlag(fn_op, x, y, agu));
    // 1038, 1852, 1876 (kit 656, every bit flipped): the sum also goes to A<{S1[3:0], h[31]}>, whichever
    // value S1[24] gives R<S2[16:13]>, and #h[20:5] to e<S1[23:20]> (00200016 42046001 40000080: A2 <- A1 + R1;
    // 0101a016 c00c1000 400e6680: s8, R3 <- 0xD00).  That the A takes the wrapped sum too is INFERRED.
    const a_dest = try aDest(h, s1);
    if (a_dest != 0) state.setA(a_dest, if (wide) rv else agu);
    if ((s1 >> 20) & 0xF != 0) state.e[(s1 >> 20) & 0xF] = imm;
}

/// execX16Xs's s slot, by S1[14:12].
fn x16XsLoad(state: *const State, bundle: []const u32) RunError!u32 {
    const s2 = bundle[2];
    return switch ((bundle[1] >> 12) & 7) {
        // 1852 (kit 638): 0 and 3 write 0, 1 the immediate sign-extended; 1038: 6 writes 0.
        0, 3 => 0,
        6 => (bundle[0] >> 5) & 0xFFFF, // 1896: 1038's 0 was the immediate
        1 => sx16To24((bundle[0] >> 5) & 0xFFFF),
        5 => switch ((s2 >> 11) & 3) {
            0 => 0,
            2 => (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF,
            else => RunError.UnknownForm,
        },
        else => RunError.UnknownForm,
    };
}

/// op = S2[20:16]: op & 1 multiplies 16-bit signed, op & 4 rounds; even
/// ops give 0 (fact 118).
/// x16mul, S1 class 000 + S2 class 110 (fact 118, 213, 538): s<S2[13:10]> <- the product
/// of s<S2[4:1]> and s<S2[8:5]> (16-bit) >> 23, rounded with op S2[20:16] bit 2, 0 unless bit
/// 0; s<h[24:21]> <- #h[20:5] when S1[14:13] is 00, 01 (639) or 11; with S1[28] and S2[9],
/// Y:[e<S2[24:21]>] <- s<S1[27:24]>, read before the immediate lands.  Refused: S1[14:13] = 10, an s0 store
/// source (0xA400, OPEN), S1[11:8] (a gated s write, source OPEN) and one s for both writes.
pub fn execX16Mul(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s1 >> 8) & 0xF != 0) return RunError.UnknownForm;
    if ((s1 >> 13) & 3 == 2) return RunError.UnknownForm;
    const store: bool = (s1 >> 28) & 1 == 1 and (s2 >> 9) & 1 == 1;
    const src: u32 = (s1 >> 24) & 0xF;
    if (store and src == 0) return RunError.UnknownForm;
    const mul_dest: u32 = (s2 >> 10) & 0xF;
    const imm_dest: u32 = (h >> 21) & 0xF;
    if (mul_dest != 0 and mul_dest == imm_dest) return RunError.UnknownForm;
    const op: u32 = (s2 >> 16) & 0x1F;
    // 24-bit signed operands, 24-bit result (698).
    const prod: i64 = @as(i64, sx24(state.s[(s2 >> 1) & 0xF])) * sx24(state.s[(s2 >> 5) & 0xF]);
    // -1 x -1 saturates to 0x7FFFFF as in 402 (1210: #1 and #5 measured).
    const q: i64 = @min(if (op & 4 != 0) roundShr(prod, 23) else prod >> 23, 0x7FFFFF);
    const v: u32 = if (op & 1 == 0) 0 else @truncate(@as(u64, @bitCast(q)) & M24);
    if (store) state.putY(gpa, try yAddrE(state, (s2 >> 21) & 0xF), state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
    state.s[mul_dest] = v;
    state.s[imm_dest] = (h >> 5) & 0xFFFF;
}

/// s<S1[11:8]> <- X16_ALU[S1[15]][S1[18:16]](s<S2[28:25]>, s<S1[7:4]>)
/// (fact 116, 119).  Ops 0-3 wedge silicon.
fn x16Alu(state: *State, s1: u32, s2: u32) RunError!void {
    const v = try x16AluOp(s1, state.s[(s2 >> 25) & 0xF], state.s[(s1 >> 4) & 0xF]);
    const dest: u32 = (s1 >> 8) & 0xF;
    // 24 bits wide (697: 0x007FFF - 0xFF8000 = 0x00FFFF, no 16-bit wrap).
    if (dest != 0) state.s[dest] = v & M24;
}

/// X16_ALU[S[15]][S[18:16]](a, b), unmasked (fact 116, 119; psel too, 126).  Ops 0-3
/// wedge silicon.
pub fn x16AluOp(sw: u32, a: u32, b: u32) RunError!u32 {
    const op: u32 = (sw >> 16) & 7;
    if (op < 4) return RunError.UnknownForm;
    return if ((sw >> 15) & 1 == 0) switch (op) {
        4 => a +% b,
        5 => a,
        6 => a -% 1,
        else => 0 -% a,
    } else switch (op) {
        4 => a -% b,
        5 => a +% 1,
        else => a,
    };
}

/// S1/S2 class 000 (fact 115, 122, 217): S2[3] latches xi <- S2[8:4];
/// source S1[14:12]: 101 = X:[A<xi>], 111 = 0, 110 with S1[26:25] = 11 =
/// #head[20:5].  A<{S1[3:0], head[31]}> <- head[20:5].
pub fn execX16Ld(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const imm_mux: bool = (s1 >> 25) & 3 == 3;
    // 431, 1339 (mk104): head[30:27] = 7 with op 5 at S1[15] = 1 writes a & 7 (a = s<S2[28:25]>),
    // not a + 1 (431's 6 was #S2[27:25] only by its operand); its other ops are OPEN.
    const h7 = (h >> 27) & 0xF == 7 and (s1 >> 15) & 1 == 1 and (s1 >> 16) & 7 == 5;
    // 404: head[30:27] = 3 keeps the S1 op; measured on a + b (op 4) and a + 1 (op 5, S1[15]).
    const op15: u32 = (s1 >> 15) & 0xF;
    const h3 = (h >> 27) & 0xF == 3 and (op15 == 8 or op15 == 0xB);
    if (s2 & 4 != 0 or ((h >> 27) & 0xF != 0 and !h7 and !h3)) return RunError.UnknownForm;
    if ((s2 >> 3) & 1 == 1) state.x16_xi = (s2 >> 4) & 0x1F;
    if (h7) {
        if (imm_mux) return RunError.UnknownForm;
        const d: u32 = (s1 >> 8) & 0xF;
        if (d != 0) state.s[d] = state.s[(s2 >> 25) & 0xF] & 7;
    } else if (!imm_mux) try x16Alu(state, s1, s2);
    const dest: u32 = (h >> 21) & 0xF;
    // 1303: the X read below uses A as it stood before this word's A write (9ca32436 00045335
    // 0a0000b8 loads X:[old A11] while it sets A11 <- #h[20:5]).
    const a_dest = try aDest(h, s1);
    defer if (a_dest != 0) state.setA(a_dest, (h >> 5) & 0xFFFF);
    if (dest == 0) return;
    const src: u32 = (s1 >> 12) & 7;
    const v: u32 = switch (src) {
        5 => blk: {
            const xi = state.x16_xi orelse return RunError.UnknownForm;
            const addr: u32 = if (xi == 0) 0 else state.readA(xi & 0x1F);
            break :blk (state.readX(addr) orelse 0) & M24; // 1884
        },
        7 => 0,
        6 => if (imm_mux) (h >> 5) & 0xFFFF else return RunError.UnknownForm,
        // S1[26:25] = 11 with mux 011: X:[A<xi>][7:0] << 8 (fact 217).
        3 => if (imm_mux) blk: {
            const xi = state.x16_xi orelse return RunError.UnknownForm;
            const addr: u32 = if (xi == 0) 0 else state.readA(xi & 0x1F);
            break :blk ((state.readX(addr) orelse 0) << 8) & M24;
        } else return RunError.UnknownForm,
        else => return RunError.UnknownForm,
    };
    state.s[dest] = v;
}

/// x16 S1 class 001 / S2 class 110, 48-bit MAC (203, 213, 1925): the accumulator 0x03 and 0x18 have,
/// acc = s<{S2[0], S1[31:29]}> : s<S1[27:24]> + 2 * s<S2[4:1]> * s<S2[8:5]>, all 24 bits, under mode
/// S2[15:14] = 01 (only one measured); acc[47:24] -> s<S2[13:10]>, acc[23:0] -> s<S1[23:20]>.
pub fn execX16Mac(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s2 >> 14) & 3 != 1) return RunError.UnknownForm;
    const x_hi = state.s[((s2 & 1) << 3) | (s1 >> 29)];
    const x_lo = state.s[(s1 >> 24) & 0xF];
    const acc: u64 = @bitCast(mac_zig.mac48(X16_MAC_MODE, x_hi, x_lo, state.s[(s2 >> 1) & 0xF], state.s[(s2 >> 5) & 0xF]));
    const hi_dest: u32 = (s2 >> 10) & 0xF;
    const lo_dest: u32 = (s1 >> 20) & 0xF;
    if (lo_dest != 0) state.s[lo_dest] = @truncate(acc & M24);
    if (hi_dest != 0) state.s[hi_dest] = @truncate((acc >> 24) & M24);
}

/// mac48's running sum, X + 2ab.
const X16_MAC_MODE = 5;

const X16_FN100 = [16]?i8{ 0, null, 1, null, -1, null, 0, 0, null, null, null, null, null, 0, null, null };

/// 1869 (kit 650): x16 class 100's jump goes by S1[21:19], in the plain jmp's order: 0 never, 1 always (whatever
/// S1[6:3] names), 3, 6 and 7 on p<S1[6:3]> set (1551, 1583, 1680, 1819), 2 on it clear (INFERRED from jmp's).
/// 4 is the call; 5 is unmeasured.
fn x16Taken(state: *const State, s1: u32) RunError!bool {
    const p = state.p[(s1 >> 3) & 0xF] != 0;
    return switch ((s1 >> 19) & 7) {
        0 => false,
        1 => true,
        2 => !p,
        3, 6, 7 => p,
        else => RunError.UnknownForm,
    };
}

/// x16 S2 class 100 (fact 92): s<head[24:21]> <- FN[S1[10:7]](x = e<S1[18:15]>),
/// FN = x, 0, x+1, 1, x-1, -1, x, x, 0 x5, x, 0, 0; R<S1[14:11]> <- #head[20:5].
pub fn execX16Agu100(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    // facts 1007-1009: with S2[23:9] != 0 the row is a jump, q + sx15(S2[23:9]) on p<S1[6:3]> (1551) after
    // two delay bundles (q + 0x12 on p6 measured), x16Jump's offset field.  Measured with
    // no slot destinations: anything beside it is refused.
    const off: u32 = (bundle[2] >> 9) & 0x7FFF;
    // 1549 (ck25-ck28): e<2*S1[2:0] + head[31]> <- #head[20:5] beside it, 860's form (0004e956 0118000d
    // 81feb200: e10 <- 0x274A, then 0bcdb552 36180068's AGU adds R13: silicon e10 0x282B + n on pass n at
    // 0bc00012 36080070).
    const dest_e: u32 = ((s1 & 7) << 1) | (h >> 31);
    if (off != 0) {
        // 1680 (kit 556): fact 92's s<head[24:21]> slot runs beside the jump, fn 0 measured (00600016
        // 00b78008 81ffef00: s3 <- e15, q - 9 on p1); 1819 (kit 619): fn 2 too (00800016 00b70158 81ffef00:
        // s4 <- e14 + 1; p1 to p5 alone do not jump, S1[6:3] = 11).  The other fns are refused.  Taken, the
        // write is unmeasured.
        const sd_j: u32 = (h >> 21) & 0xF;
        if ((s1 >> 25) & 0xF != 0 or (sd_j != 0 and (s1 >> 7) & 0xD != 0)) return RunError.UnknownForm;
        const taken = try x16Taken(state, s1);
        const rd_j: u32 = (s1 >> 11) & 0xF;
        if (taken) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
        const word_j: u32 = if ((s1 >> 24) & 1 == 1) (h >> 5) & 0xFFFF else if (dest_e != 0 or rd_j != 0) try x16Agu100Alu(state, h, s1, bundle[2] & ~@as(u32, 0x01FFFE00)) & 0xFFFF else 0;
        if (sd_j != 0) state.s[sd_j] = (state.e[(s1 >> 15) & 0xF] +% ((s1 >> 8) & 1)) & 0xFFFF;
        if (dest_e != 0) state.e[dest_e] = word_j;
        // 1583 (kit 439): fact 92's R<S1[14:11]> <- #head[20:5] runs beside the jump too (00000036 01780838
        // 80001000: R1 <- 1 not taken, q + 8 on p7).  Taken, the write is unmeasured (the kit's dump was
        // skipped).
        if (rd_j != 0) state.r[rd_j] = word_j;
        return;
    }
    const alu_dest: u32 = (s1 >> 25) & 0xF;
    const rd: u32 = (s1 >> 11) & 0xF;
    const r_from_cell = (rd != 0 or dest_e != 0) and (s1 >> 24) & 1 == 0;
    // 589, 591: the cell runs without an s destination too, feeding R.
    const alu_val: u32 = if (alu_dest == 0 and !r_from_cell) 0 else try x16Agu100Alu(state, h, s1, bundle[2]);
    const f: u32 = (s1 >> 7) & 0xF;
    const x: u32 = state.e[(s1 >> 15) & 0xF];
    const v: u32 = switch (f) {
        3 => 1,
        5 => 0xFFFF,
        else => if (X16_FN100[f]) |d| (x +% @as(u32, @bitCast(@as(i32, d)))) & 0xFFFF else 0,
    };
    // R<S1[14:11]> muxes on S1[24] (558): 1 the head's #imm, 0 the cell's value (589).
    const rv: u32 = if ((s1 >> 24) & 1 == 1) (h >> 5) & 0xFFFF else alu_val & 0xFFFF;
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) state.s[hd] = v;
    if (rd != 0) state.r[rd] = rv;
    if (dest_e != 0) state.e[dest_e] = rv; // 1896
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
}

/// The class-100 s ALU (517, 518, 580-591, 1947): the class-05 word, code h[30:25], m S2[3:1], # {S2[0], S1[31:29]},
/// a = s<S2[7:4]>, b = s<S2[28:25]>, the steered codes on p<S1[6:3]>, p0 reading 1.  S2[8] is inert (588).
fn x16Agu100Alu(state: *State, h: u32, s1: u32, s2: u32) RunError!u32 {
    const code = (h >> 25) & 0x3F;
    const m = (s2 >> 1) & 7;
    const n = (s2 & 1) << 3 | s1 >> 29;
    const a = sx24(state.s[(s2 >> 4) & 0xF]);
    const b = sx24(state.s[(s2 >> 25) & 0xF]);
    const k = (s1 >> 3) & 0xF;
    // 1729's stream read, # + 1 bits (kit 688: 1 and 5 bits, the kit's stream unknown).
    if (code == 0x20 and m == 0 and state.stream_on) return streamBits(state, n + 1) orelse RunError.UnknownForm;
    // 581, 591: code 0x22 at # 0 moves a here, where the one-syllable word gives 0 (775).
    if (code == 0x22 and n == 0 and (m == 0 or m == 2)) return state.s[(s2 >> 4) & 0xF] & M24;
    if (condAluOn(code, m, cond646(n, k == 0 or state.p[k] != 0), a, b)) |v| return v;
    const spent = code == 0x10 or code == 0x11;
    return (try aluWordOv(code << 5 | m << 23 | (if (spent) 0 else n << 19), a, b, true)) orelse RunError.UnknownForm;
}

/// x16 shifter, S1 / S2 class 000 with S2[12] (fact 91): s<head[24:21]> <-
/// S1[14:12] = 110: #head[20:5], 111: 0, 010: yd; s<S1[11:8]> <- s<S2[28:25]> asr
/// S1[23:20] with head[26:25] = 11 (amount 0 writes nothing).  The result
/// arrives late (a write-back window); that is not modelled.
pub fn execX16Sh(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if (s1 >> 29 != 0 or (s1 >> 17) & 1 == 1 or (h >> 25) & 3 != 3) return RunError.UnknownForm;
    const hv: u32 = switch ((s1 >> 12) & 7) {
        6 => (h >> 5) & 0xFFFF,
        7 => 0,
        2 => state.yd,
        else => return RunError.UnknownForm,
    };
    const n: u32 = (s1 >> 20) & 0xF;
    const dest: u32 = (s1 >> 8) & 0xF;
    const sh: u32 = @as(u32, @bitCast(sx24(state.s[(s2 >> 25) & 0xF]) >> @intCast(n))) & M24;
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) state.s[hd] = hv;
    if (dest != 0 and n != 0) state.s[dest] = sh;
}

/// The class-111 ALU (563, 564, 1947): the class-05 word, code h[30:25], m S1[17:15], # S2[7:4], a = s<S1[7:4]>,
/// b = s<S2[28:25]>.  No p is known to steer it: its codes ran unsteered.
pub fn x16PostValue(state: *const State, code: u32, s1: u32, s2: u32) RunError!u32 {
    if ((s1 >> 18) & 1 == 0) return RunError.UnknownForm;
    return postAlu(code, (s1 >> 15) & 7, (s2 >> 4) & 0xF, state.s[(s1 >> 4) & 0xF], state.s[(s2 >> 25) & 0xF]);
}

pub fn postAlu(code: u32, m: u32, n: u32, a_raw: u32, b_raw: u32) RunError!u32 {
    const a = sx24(a_raw);
    const b = sx24(b_raw);
    if (condAluOn(code, m, false, a, b)) |v| return v;
    const spent = code == 0x10 or code == 0x11;
    return (try aluWordOv(code << 5 | m << 23 | (if (spent) 0 else n << 19), a, b, true)) orelse RunError.UnknownForm;
}

test "x16 mux 7 code 6 at n 7: s5 <- s3 & 7 (517, 1896)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x3305;
    try executeBundle(testing.allocator, &state, &.{ 0xb80211d6, 0xeb000007, 0x86000006 });
    try testing.expectEqual(@as(u32, 5), state.s[5]);
}

test "x16 mux 0 on s0 clears e1 and A4, A11 untouched (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    state.a[4] = 0x240;
    state.a[11] = 0x2B0;
    try executeBundle(testing.allocator, &state, &.{ 0x40000016, 0x00140002, 0xe0100030 });
    try testing.expectEqual(@as(u32, 0), state.e[1]);
    try testing.expectEqual(@as(u32, 0), state.a[4]);
    try testing.expectEqual(@as(u32, 0x2B0), state.a[11]);
}

test "x16ld head 7 op 5 writes s<S2[28:25]> & 7 (431, 1339, mk104)" {
    for ([_][3]u32{ .{ 0x120000b8, 9, 0x8 }, .{ 0x120000b8, 9, 0x1234 }, .{ 0x0c0000b8, 6, 0xABCDEF } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[6] = 0x623;
        state.s[9] = 0x923;
        state.s[c[1]] = c[2];
        try executeBundle(testing.allocator, &state, &.{ 0xb8631cf6, 0x0075d905, c[0] });
        try testing.expectEqual(c[2] & 7, state.s[9]);
    }
}

test "x16 mux 0 writes e<S1[23:20]> <- #head[20:5] beside the ALU (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x38029d36, 0x00158700, 0xf2370077 });
    try testing.expectEqual(@as(u32, 0x14E9), state.e[1]);
    try testing.expectEqual(@as(u32, 3), state.s[7] & 0xFFFF);
}

test "x16ld head 3 keeps the S1 op (fact 404)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x5505;
    state.s[3] = 0x3303;
    // the word with its X load into s0 (head dest cleared) and no A write (head[31] cleared)
    try executeBundle(testing.allocator, &state, &.{ 0x1c032436, 0x00045335, 0x0a0000b8 });
    try testing.expectEqual(@as(u32, 0x8808), state.s[3]);
}

test "x16 class 100 with an offset jumps on p<S1[6:3]> (facts 1007-1009, 1551)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00007ff6, 0x01180032, 0x80002400 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00007ff6, 0x01180032, 0x80002400 });
    try testing.expectEqual(@as(?i32, 0x12), state.pending_jmp_offset);
}

test "x16.mul's -1 x -1 saturates to 0x7FFFFF (1210)" {
    for ([_][]const u8{ "x16.mul s3, s1, s2, #5", "x16.mul s3, s1, s2, #1" }) |src| {
        const m = try asm_mod.assembleOne(src);
        var st = State{};
        defer st.deinit(testing.allocator);
        st.s[1] = 0x800000;
        st.s[2] = 0x800000;
        try executeBundle(testing.allocator, &st, m.slice());
        try testing.expectEqual(@as(u32, 0x7FFFFF), st.s[3]);
    }
}

test "x16's S2 class 010 compares R with 0 in fn 26, not the sum's sign (1905)" {
    for ([_]struct { r: u32, p: u8 }{ .{ .r = 0, .p = 0 }, .{ .r = 1, .p = 1 }, .{ .r = 0x8001, .p = 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = c.r;
        state.p[7] = 1 - c.p;
        try executeBundle(testing.allocator, &state, &.{ 0x0101A016, 0xC00C1000, 0x400E6680 });
        try testing.expectEqual(c.p, state.p[7]);
    }
}

test "x16's S2 class 010 writes its immediate to s, R and e and tests the sum (1852)" {
    const w = [_]u32{ 0x0101A016, 0xC00C1000, 0x400E6680 };
    for ([_]struct { i: usize = 0, flip: u32 = 0, s8: u32 = 0xD00, r3: u32 = 0xD00, e2: u32 = 0x1020, a2: u32 = 0x220, p7: u8 = 1 }{
        .{},
        .{ .flip = 1 << 20, .s8 = 0xFF8D00, .r3 = 0x8D00 },
        .{ .i = 1, .flip = 1 << 0, .a2 = 0x3003 },
        .{ .i = 1, .flip = 1 << 12, .s8 = 0 },
        .{ .i = 1, .flip = 1 << 21, .e2 = 0xD00 },
        .{ .i = 1, .flip = 1 << 24, .r3 = 0x3003 },
        .{ .i = 2, .flip = 1 << 6, .p7 = 0 },
        .{ .i = 2, .flip = 1 << 8 },
        .{ .i = 2, .flip = 1 << 10, .p7 = 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = 0x3003;
        state.e[2] = 0x1020;
        state.setA(2, 0x220);
        state.p[7] = 1 - c.p7;
        var b = w;
        b[c.i] ^= c.flip;
        try executeBundle(testing.allocator, &state, &b);
        try testing.expectEqual([5]u32{ c.s8, c.r3, c.e2, c.a2, c.p7 }, [5]u32{ state.s[8], state.r[3], state.e[2], state.readA(2), state.p[7] });
    }
}

test "an ALU slot in the head runs beside the class-001 multiply (1866)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x200000;
    state.s[5] = 0x600000;
    state.s[6] = 0xCB;
    try executeBundle(testing.allocator, &state, &.{ 0x51430056, 0x4C00200A, 0x2C000001 });
    try testing.expectEqual([2]u32{ 0x180000, 0xCB00 }, [2]u32{ state.s[5], state.s[6] });
}

test "x16 class 100 jumps by S1[21:19] (fact 1869)" {
    // Predicate p1, clear then set.
    for ([_]struct { c: u32, clear: bool, set: bool }{
        .{ .c = 0, .clear = false, .set = false },
        .{ .c = 1, .clear = true, .set = true },
        .{ .c = 2, .clear = true, .set = false },
        .{ .c = 3, .clear = false, .set = true },
        .{ .c = 7, .clear = false, .set = true },
    }) |c| for ([_]bool{ c.clear, c.set }, 0..) |want, p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[1] = @intCast(p);
        try executeBundle(testing.allocator, &state, &.{ 0x0005DB36, 0x01000009 | c.c << 19, 0x80001000 });
        try testing.expectEqual(@as(?i32, if (want) 8 else null), state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x2ED9), state.e[2]);
    };
}

test "0x16's class-010 sum goes to R and to A<{S1[2:0], h[31]}> (fact 1876)" {
    const Case = struct { w: [3]u32, a: u5, a_want: u32, r_want: u32 };
    for ([_]Case{
        .{ .w = .{ 0x00000016, 0xD5040005, 0x40008080 }, .a = 10, .a_want = 0x32A3, .r_want = 0x32A3 },
        .{ .w = .{ 0x80000016, 0xD5040005, 0x40008080 }, .a = 11, .a_want = 0x32A3, .r_want = 0x32A3 },
        .{ .w = .{ 0x00000016, 0xD504000D, 0x40008080 }, .a = 10, .a_want = 0x2A0, .r_want = 0x32A3 }, // S1[3]
        .{ .w = .{ 0x00000016, 0xD4040005, 0x40008080 }, .a = 10, .a_want = 0x32A3, .r_want = 0 }, // S1[24]
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = 0x3003;
        state.setA(10, 0x2A0);
        try execX16Xs(&state, &c.w);
        try testing.expectEqual(c.a_want, state.readA(c.a));
        try testing.expectEqual(c.r_want, state.r[4]);
    }
}

test "0x16 class 101's p is the flag function h[24:19] of p<S2[12:9]> and p<S1[8:5]> (1923, kit 680)" {
    // p_k is bit k of `before`.  p3 or p2; p5 and p11.
    for ([_]struct { w: [3]u32, before: u16, p5: u8 }{
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0xAAAA, .p5 = 1 },
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0x5554, .p5 = 1 },
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0x3332, .p5 = 0 },
        .{ .w = .{ 0x002001D6, 0x13402040, 0xA1ABA700 }, .before = 0xF0F0, .p5 = 0 },
        .{ .w = .{ 0x001801D6, 0x00002160, 0xA18AEB00 }, .before = 0xAAAA, .p5 = 1 },
        .{ .w = .{ 0x001801D6, 0x00002160, 0xA18AEB00 }, .before = 0xF0F0, .p5 = 0 },
        .{ .w = .{ 0x001801D6, 0x00002160, 0xA18AEB00 }, .before = 0x00FE, .p5 = 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| state.p[k] = @intCast((c.before >> @intCast(k)) & 1);
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.p5, state.p[5]);
    }
}

test "0x16's MAC keeps a 48-bit sum of 24-bit operands (1925)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x012345;
    state.s[2] = 0xFEDCBA;
    state.s[4] = 0xF4919D;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x22240000, 0xC0034488 });
    const x: i64 = 0x012345 << 24 | 0xFEDCBA;
    const b: i64 = 0xF4919D - 0x1000000;
    const want: u64 = @intCast(x + 2 * b * b);
    try testing.expectEqual([2]u32{ @truncate(want >> 24), @truncate(want & M24) }, [2]u32{ state.s[1], state.s[2] });
}
