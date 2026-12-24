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

/// The class-100 row's s ALU (fact 517, 518), gated on S2 & 0x01FFFFF8 = 0 alone:
/// s<S1[28:25]> <- cell (head[29:27], S2[2:0]) of (a = s<S2[28:25]>, n = S1[31:29]), 24-bit
/// wrapping.  Mux 0 even codes but 6 give a << n, odd but 7 a << (n + 8) (589); mux 1 even codes
/// a >> n (arithmetic, rounded half up, 589); mux 2 a + n, a - n, a, a + 1 by code pairs.  The rest is OPEN.  Outside
/// the gate X16_EXTRA (583) applies.
const X16Op = enum { b, add, sub, add1, a, inc, dec, asr8, xor, xnor, or_, and_, xor8, xnor8, or8, and8, rsh_rnd, lsh, inc_lsh, rsh, nrsh, nlsh, add_rsh, sub_rsh, inc_rsh, rsh_rnd_pos, add_asr8, sub_asr8, inc_asr8, rsub, neg, neg_rsh_rnd, not_b, zero };

/// The class-100 s ALU outside its gate by (head[30], head[29:27], S2[2:0]): fact 583
/// (head[30] = 0) and 584 (head[30] = 1).
const X16_EXTRA = [2][8][8]X16Op{ .{
    .{ .add, .add_asr8, .sub, .sub_asr8, .a, .asr8, .inc, .inc_asr8 },
    .{ .rsh_rnd, .lsh, .rsh_rnd, .lsh, .rsh_rnd, .lsh, .rsh_rnd, .inc_lsh },
    .{ .add, .add, .sub, .sub, .a, .a, .inc, .inc },
    .{ .add, .add, .sub, .sub, .a, .a, .inc, .inc },
    .{ .sub, .sub, .add1, .add1, .a, .a, .dec, .dec },
    .{ .xor, .xor8, .xnor, .xnor8, .or_, .or8, .and_, .and8 },
    .{ .rsh, .lsh, .nrsh, .nlsh, .rsh, .lsh, .zero, .zero },
    .{ .xor, .xor, .xnor, .xnor, .or_, .or_, .and_, .and_ },
}, .{
    .{ .b, .b, .b, .b, .b, .b, .b, .b },
    .{ .b, .b, .b, .b, .b, .b, .b, .b },
    .{ .b, .b, .b, .b, .b, .b, .b, .b },
    .{ .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero },
    .{ .a, .a, .a, .a, .a, .asr8, .a, .a },
    .{ .a, .a, .lsh, .lsh, .rsh_rnd_pos, .rsh_rnd_pos, .a, .a },
    .{ .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero },
    .{ .add, .add_rsh, .sub, .sub_rsh, .a, .rsh, .inc, .inc_rsh },
} };

/// fact 588: cells 8-15 (S2[3] set) by (head[30], head[29:27], S2[2:0]); null is OPEN.
const X16_EXTRA_HI = blk: {
    var t: [2][8][8]?X16Op = @splat(@splat(@splat(null)));
    for ([_]u32{ 0, 2 }) |mx| {
        t[0][mx][0] = .dec;
        t[0][mx][2] = .rsub;
    }
    t[0][0][4] = .neg;
    t[0][3][4] = .neg;
    t[0][0][6] = .a;
    t[0][1][4] = .neg_rsh_rnd;
    t[0][5][0] = .not_b;
    t[0][7][4] = .b;
    t[0][7][6] = .b;
    t[1][0][4] = .b;
    break :blk t;
};

/// fact 588: S2[8] measured inert, alone and with n = 0, at these (head[30], mx, cell).
fn x16S2b8Inert(h30: u32, mx: u32, c: u32) bool {
    const k = h30 * 64 + mx * 8 + c;
    return switch (k) {
        // 5: 1655, 1666
        0, 5, 1 * 8 + 4, 3 * 8 + 2, 7 * 8 + 4, 64 + 4 => true,
        else => false,
    };
}

/// One X16_EXTRA cell on 24-bit operands, 24-bit result (586, 587).  Rounded >> is arithmetic,
/// half up; >> 8 is arithmetic, truncating; every truncating >> b is logical in 24 bits; a
/// signed amount b below 0 on head[30] = 0's rounded >> shifts left, saturating at 0x7FFFFF
/// (582).  OPEN, so refused: other negative amounts, amounts of 0x20 or more, amounts of 15 or
/// more on a negative value, and a signed result outside 24 bits.
fn x16Extra(op: X16Op, a_raw: u32, b_raw: u32) RunError!u32 {
    if (op == .b) return b_raw; // 586: all 24 bits, raw
    const a: i64 = sx24(a_raw);
    const b: i64 = sx24(b_raw);
    const big_neg = a < 0 and b >= 15;
    const r: i64 = switch (op) {
        .b => unreachable,
        .add => a + b,
        .sub => a - b,
        .add1 => a + b + 1,
        .a => a,
        .inc => a + 1,
        .dec => a - 1,
        .asr8 => a >> 8,
        .add_asr8 => (a + b) >> 8,
        .sub_asr8 => (a - b) >> 8,
        .inc_asr8 => (a + 1) >> 8,
        .xor => a ^ b,
        .xnor => ~(a ^ b),
        .or_ => a | b,
        .and_ => a & b,
        .xor8 => (a ^ b) << 8,
        .xnor8 => ~(a ^ b) << 8,
        .or8 => (a | b) << 8,
        .and8 => (a & b) << 8,
        .rsh_rnd => if (b < 0) try satShl(a, -b) else try rshRound(a, b, big_neg),
        .rsh_rnd_pos => if (b < 0) return RunError.UnknownForm else try rshRound(a, b, big_neg),
        .lsh => if (b < 0 or b >= 0x20) return RunError.UnknownForm else try satShl(a, b),
        .inc_lsh => if (b < 0 or b >= 0x20) return RunError.UnknownForm else try satShl(a + 1, b),
        .rsh => try lsr24(a, b),
        .nrsh => try lsr24(~a, b),
        .nlsh => if (b < 0 or b >= 0x20) return RunError.UnknownForm else try satShl(~a, b),
        .add_rsh => try lsr24(a + b, b),
        .sub_rsh => try lsr24(a - b, b),
        .inc_rsh => try lsr24(a + 1, b),
        .rsub => b - a,
        .neg => -a,
        .neg_rsh_rnd => if (b < 0) return RunError.UnknownForm else try rshRound(-a, b, -a < 0 and b >= 15),
        .not_b => ~b,
        .zero => 0,
    };
    return in24(r);
}

/// fact 585: the X16_EXTRA cells (head[30] = 0) measured with n = S1[31:29] != 0.
fn x16ExtraN(cell: u32, a_raw: u32, b_raw: u32, n: u32) RunError!u32 {
    const a: i64 = sx24(a_raw);
    const b: i64 = sx24(b_raw);
    const r: i64 = switch (cell) {
        0 => (a + b) >> @intCast(n), // mx 0 c 0, arithmetic (586)
        8 * 5 => try satShl(a ^ b, n), // mx 5 c 0
        8 * 1 + 1 => if (b < 0) return RunError.UnknownForm else try satShl(a + n, b), // mx 1 c 1
        8 * 2 + 2 => a - b, // mx 2 c 2: n ignored
        else => return RunError.UnknownForm,
    };
    return in24(r);
}

fn x16Agu100Alu(state: *State, h: u32, s1: u32, s2: u32) RunError!u32 {
    // S1[4:3] = 01 (623): head[30] = 1's mx 0 cell 4 move reads a instead of b; every other cell
    // is unmeasured there and refuses.  S1[2] is inert.
    if ((s1 >> 3) & 3 == 1) {
        const move = (h >> 30) & 1 == 1 and (h >> 25) & 0x1F == 3 and s2 & 0x01FFFF0F == 4 and s1 >> 29 == 0;
        if (!move) return RunError.UnknownForm;
        return state.s[(s2 >> 25) & 0xF] & M24;
    }
    if (s2 & 0x01FFFFF8 != 0) return x16Agu100Extra(state, h, s1, s2);
    // The row is head[29:25] (590); the gate grid holds at head[26:25] = 0 and head[30] = 0
    // only (with head[30] = 1 its R feed read 0, 589).  591 measured two more cells giving a:
    // head[26:25] = 2 mx 3 c 4 n 0, and head[26:25] = 0 mx 4 c 4 n 7.
    if ((h >> 30) & 1 == 0 and s2 & 7 == 4) {
        const row: u32 = (h >> 25) & 0x1F;
        if ((row == 3 * 4 + 2 and s1 >> 29 == 0) or (row == 4 * 4 and s1 >> 29 == 7))
            return state.s[(s2 >> 25) & 0xF] & M24;
    }
    // 589: s0 gives 0 there with head[30] = 1.
    if ((h >> 25) & 3 == 0 and (h >> 30) & 1 == 1 and (s2 >> 25) & 0xF == 0) return 0;
    if ((h >> 25) & 3 != 0 or (h >> 30) & 1 == 1) return RunError.UnknownForm;
    const a: u32 = state.s[(s2 >> 25) & 0xF] & M24;
    const n: u5 = @intCast(s1 >> 29);
    const code: u32 = s2 & 7;
    const r: u32 = switch ((h >> 27) & 7) {
        // 589: odd cells are a << (n + 8); mx 1's >> rounds half up.
        0 => if (code == 6 or code == 7) return RunError.UnknownForm else if (code & 1 == 0) a << n else a << (n + 8),
        1 => if (code & 1 == 0) @truncate(@as(u64, @bitCast(try rshRound(sx24(a), n, false)))) else return RunError.UnknownForm,
        2 => switch (code >> 1) {
            0 => a +% n,
            1 => a -% n,
            2 => a,
            else => a +% 1,
        },
        // 1896 (kit 657, correcting 517): mux 7 codes 6 and 7 give a & n (n = 7 measured, the others INFERRED).
        7 => if (code == 6 or code == 7) a & n else return RunError.UnknownForm,
        else => return RunError.UnknownForm,
    };
    return r & M24;
}

/// With S2 bits in 0x01FFFFF8 (580-588): b = s<S2[7:4]>, cell S2[3:0].  Cells 0-7 are
/// X16_EXTRA[head[30]][head[29:27]][c], 8-15 X16_EXTRA_HI (refused where null); n =
/// S1[31:29] != 0 only in 585's and 588's cells; S2[8] only alone at X16_S2B8_INERT.
fn x16Agu100Extra(state: *State, h: u32, s1: u32, s2: u32) RunError!u32 {
    // The row is head[29:25] (590): X16_EXTRA was measured at head[26:25] = 3, a few cells at
    // 2 (591).  The rest OPEN.
    if (s2 & 0x01FFFE00 != 0) return RunError.UnknownForm;
    const src: u32 = (s2 >> 4) & 0xF;
    const b: u32 = if (src == 0) 0 else state.s[src] & M24;
    const h30: u32 = (h >> 30) & 1;
    const mx: u32 = (h >> 27) & 7;
    const c: u32 = s2 & 0xF;
    const a: u32 = state.s[(s2 >> 25) & 0xF] & M24;
    const n: u32 = s1 >> 29;
    if ((h >> 25) & 3 == 2) {
        if (n != 0) return RunError.UnknownForm;
        return x16Agu100Row2(h30 * 128 + mx * 16 + c, (s2 >> 8) & 1 == 1, a, b);
    }
    if ((h >> 25) & 3 != 3) return RunError.UnknownForm;
    if ((s2 >> 8) & 1 == 1) {
        if (s2 & 0x01FFFFF8 != 0x100 or n != 0) return RunError.UnknownForm;
        if (!x16S2b8Inert(h30, mx, c)) return RunError.UnknownForm;
    }
    if (c >= 8) {
        if (n != 0) return RunError.UnknownForm;
        return x16Extra(X16_EXTRA_HI[h30][mx][c - 8] orelse return RunError.UnknownForm, a, b);
    }
    if (n == 0) return x16Extra(X16_EXTRA[h30][mx][c], a, b);
    if (h30 == 1) {
        // 588: mx 0 c 2/4/6 with n in {2, 5, 6, 7} runs mx 2's cell, else the move.
        if (mx != 0 or c & 1 == 1 or c == 0) return RunError.UnknownForm;
        const alu = n == 2 or n >= 5;
        return x16Extra(if (alu) X16_EXTRA[0][2][c] else .b, a, b);
    }
    return x16ExtraN(mx * 8 + c, a, b, n);
}

/// head[26:25] = 2 (581, 591), n = 0: the move (head[30] = 1, mx 0, c 0 / 4),
/// a << b (mx 1 c 5), a (mx 3 c 4, S2[8] inert there), 0 (head[30] = 1, mx 0 c 12).
fn x16Agu100Row2(cell: u32, b8: bool, a: u32, b: u32) RunError!u32 {
    const op: X16Op = switch (cell) {
        128, 128 + 4 => .b,
        // 1738: an amount past 24 gives 0.
        16 + 4 => if (b >= 24) .zero else .rsh_rnd,
        16 + 5 => .lsh,
        3 * 16 + 4 => .a,
        128 + 12 => .zero,
        else => return RunError.UnknownForm,
    };
    if (b8 and op != .a) return RunError.UnknownForm;
    return x16Extra(op, a, b);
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

/// The ALU with its post-op code (fact 563, 564): codes 11, 15, 63, and 3 with n = 0, keep the plain ALU; any other code runs
/// X16_POST's cell for (op, S1[15]), refused where unmeasured.
pub fn x16PostValue(state: *const State, code: u32, s1: u32, s2: u32) RunError!u32 {
    const n: u32 = (s2 >> 4) & 0xF;
    const a_raw = state.s[(s2 >> 25) & 0xF];
    const b_raw = state.s[(s1 >> 4) & 0xF];
    const plain = code == 11 or code == 15 or code == 63 or (code == 3 and n == 0);
    if (plain) return (try x16AluOp(s1, a_raw, b_raw)) & M24;
    const v = x16Post((s1 >> 16) & 7, (s1 >> 15) & 1, code, sx24(a_raw), sx24(b_raw), @intCast(n)) orelse return RunError.UnknownForm;
    return @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24;
}

const PostShift = enum { none, shl, asr, asr_rnd, imm_n, b_is_n };
const PostFn = enum { a, b, zero, neg1, add, sub, rsub, a_or_b, a_xor_b, a_and_b, xnor, neg_a, neg_a2, neg_ab2, a1, a_m1, not_a, not_ab, ab1 };
const PostCell = struct { sh: PostShift, f: PostFn };
const PostRow = [64]?PostCell;
const PostTable = struct { o50: PostRow, o40: PostRow, o51: PostRow, o41: PostRow, o70: PostRow, o61: PostRow };

fn postFn(f: PostFn, a: i64, b: i64) i64 {
    return switch (f) {
        .a => a,
        .b => b,
        .zero => 0,
        .neg1 => -1,
        .add => a + b,
        .sub => a - b,
        .rsub => b - a,
        .a_or_b => a | b,
        .a_xor_b => a ^ b,
        .a_and_b => a & b,
        .xnor => ~(a ^ b),
        .neg_a => -a,
        .neg_a2 => -a - 2,
        .neg_ab2 => -a - b - 2,
        .a1 => a + 1,
        .a_m1 => a - 1,
        .not_a => ~a,
        .not_ab => ~(a + b),
        .ab1 => a + b + 1,
    };
}

/// The post-op on 16-bit signed operands; the shift sees the exact value (0x5505 + 0x4404 asr 4
/// = 0x0990).  null: unmeasured.
fn x16Post(op: u32, s15: u32, code: u32, a: i64, b: i64, n: u6) ?i64 {
    const row: *const PostRow = switch (op << 1 | s15) {
        5 << 1 => &X16_POST.o50,
        4 << 1 => &X16_POST.o40,
        5 << 1 | 1 => &X16_POST.o51,
        4 << 1 | 1 => &X16_POST.o41,
        7 << 1 => &X16_POST.o70,
        6 << 1 | 1 => &X16_POST.o61,
        else => return null,
    };
    const c = row[code] orelse return null;
    return switch (c.sh) {
        .none => postFn(c.f, a, b),
        .shl => postFn(c.f, a, b) << n,
        .asr => postFn(c.f, a, b) >> n,
        .asr_rnd => asrRound(postFn(c.f, a, b), n),
        .imm_n => n,
        .b_is_n => postFn(c.f, a, n),
    };
}

pub const x16PostForTest = x16Post;

/// fact 563/564, one row per (op, S1[15]) the sweeps covered; missing codes are OPEN.
const X16_POST: PostTable = blk: {
    @setEvalBranchQuota(20000);
    const G = struct { codes: []const u6, sh: PostShift, f: PostFn };
    const fill = struct {
        fn row(groups: []const G) PostRow {
            var r: PostRow = @splat(null);
            for (groups) |g| for (g.codes) |c| {
                r[c] = .{ .sh = g.sh, .f = g.f };
            };
            return r;
        }
        // The groups ops 4 and 5 share at S1[15] = 0, over (native, logic).
        fn base0(nat: PostFn, lg: PostFn) [13]G {
            return .{
                .{ .codes = &.{ 0, 1, 2 }, .sh = .shl, .f = nat },
                .{ .codes = &.{58}, .sh = .shl, .f = .a },
                .{ .codes = &.{ 3, 5 }, .sh = .asr, .f = nat },
                .{ .codes = &.{4}, .sh = .asr_rnd, .f = nat },
                .{ .codes = &.{ 11, 12, 13, 14, 15, 60, 61, 63 }, .sh = .none, .f = nat },
                .{ .codes = &.{ 22, 23 }, .sh = .shl, .f = lg },
                .{ .codes = &.{ 24, 25 }, .sh = .asr, .f = lg },
                .{ .codes = &.{ 29, 30, 31, 37 }, .sh = .none, .f = lg },
                .{ .codes = &.{ 32, 33, 34, 59 }, .sh = .none, .f = .zero },
                .{ .codes = &.{ 35, 36, 38, 39, 42, 43 }, .sh = .none, .f = .b },
                .{ .codes = &.{ 40, 41 }, .sh = .imm_n, .f = .zero },
                .{ .codes = &.{44}, .sh = .shl, .f = .b },
                .{ .codes = &.{45}, .sh = .asr_rnd, .f = .b },
            };
        }
        // The groups ops 4 and 5 share at S1[15] = 1.
        fn base1(nat: PostFn, lg: PostFn) [12]G {
            return .{
                .{ .codes = &.{ 0, 1, 2 }, .sh = .shl, .f = nat },
                .{ .codes = &.{ 3, 5 }, .sh = .asr, .f = nat },
                .{ .codes = &.{4}, .sh = .asr_rnd, .f = nat },
                .{ .codes = &.{ 11, 12, 13, 14, 15, 60, 61, 63 }, .sh = .none, .f = nat },
                .{ .codes = &.{ 22, 23 }, .sh = .shl, .f = lg },
                .{ .codes = &.{ 24, 25 }, .sh = .asr, .f = lg },
                .{ .codes = &.{ 29, 30, 31, 37 }, .sh = .none, .f = lg },
                .{ .codes = &.{ 6, 7, 8, 27, 32, 33, 34, 46, 47, 57, 59, 62 }, .sh = .none, .f = .zero },
                .{ .codes = &.{ 35, 36 }, .sh = .none, .f = .b },
                .{ .codes = &.{ 40, 41 }, .sh = .imm_n, .f = .zero },
                .{ .codes = &.{ 48, 49, 50, 51, 52, 53 }, .sh = .none, .f = .a },
                .{ .codes = &.{58}, .sh = .shl, .f = .a },
            };
        }
        // The groups ops 7 (S1[15] = 0) and 6 (S1[15] = 1) share.
        fn base67(nat: PostFn) [9]G {
            return .{
                .{ .codes = &.{ 0, 1, 2 }, .sh = .shl, .f = nat },
                .{ .codes = &.{ 3, 5 }, .sh = .asr, .f = nat },
                .{ .codes = &.{4}, .sh = .asr_rnd, .f = nat },
                .{ .codes = &.{ 11, 12, 13, 14, 15, 60, 61, 63 }, .sh = .none, .f = nat },
                .{ .codes = &.{6}, .sh = .none, .f = .neg1 },
                .{ .codes = &.{ 7, 8, 26, 27, 32, 33, 34, 46, 47, 57 }, .sh = .none, .f = .zero },
                .{ .codes = &.{ 35, 36 }, .sh = .none, .f = .b },
                .{ .codes = &.{ 48, 49, 50 }, .sh = .shl, .f = .a },
                .{ .codes = &.{ 51, 52, 53, 58, 62 }, .sh = .asr, .f = .a },
            };
        }
    };
    const t: PostTable = .{
        .o50 = fill.row(&(fill.base0(.a, .a_or_b) ++ [_]G{
            .{ .codes = &.{ 48, 49, 50 }, .sh = .shl, .f = .a },
            .{ .codes = &.{ 51, 53 }, .sh = .asr, .f = .a },
            .{ .codes = &.{52}, .sh = .asr_rnd, .f = .a },
            .{ .codes = &.{ 9, 10, 18, 19 }, .sh = .none, .f = .a },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .a_or_b },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .neg_a },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .neg_a2 },
        })),
        .o40 = fill.row(&(fill.base0(.add, .a_xor_b) ++ [_]G{
            .{ .codes = &.{ 48, 49, 50, 51, 52, 53, 54, 55, 56 }, .sh = .none, .f = .a },
            .{ .codes = &.{ 6, 7, 8, 26, 27, 46, 47, 57, 62 }, .sh = .none, .f = .zero },
            .{ .codes = &.{ 9, 10 }, .sh = .b_is_n, .f = .add },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .a_xor_b },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .rsub },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .sub },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .neg_ab2 },
        })),
        .o51 = fill.row(&(fill.base1(.a1, .a_and_b) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .none, .f = .a1 },
            .{ .codes = &.{ 54, 55, 56 }, .sh = .none, .f = .a },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .neg_a },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .a_m1 },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .not_a },
            .{ .codes = &.{26}, .sh = .none, .f = .zero },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .a_and_b },
            .{ .codes = &.{ 38, 39, 42, 43 }, .sh = .none, .f = .b },
            .{ .codes = &.{44}, .sh = .shl, .f = .b },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .b },
        })),
        // 38, 39, 42, 43 and 44 OPEN.
        .o41 = fill.row(&(fill.base1(.sub, .xnor) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .b_is_n, .f = .sub },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .not_ab },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .ab1 },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .rsub },
            .{ .codes = &.{ 26, 55 }, .sh = .none, .f = .neg1 },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .xnor },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .a },
            .{ .codes = &.{ 54, 56 }, .sh = .none, .f = .zero },
        })),
        .o70 = fill.row(&(fill.base67(.neg_a) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .none, .f = .neg_a },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .a1 },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .not_a },
            .{ .codes = &.{ 20, 21, 38, 39, 40, 41, 42, 43, 54, 55, 56 }, .sh = .none, .f = .a },
            .{ .codes = &.{ 22, 23 }, .sh = .shl, .f = .b },
            .{ .codes = &.{ 24, 25 }, .sh = .asr, .f = .b },
            .{ .codes = &.{ 29, 30, 31, 37 }, .sh = .none, .f = .b },
            .{ .codes = &.{28}, .sh = .imm_n, .f = .zero },
            .{ .codes = &.{44}, .sh = .shl, .f = .a },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .a },
            .{ .codes = &.{59}, .sh = .none, .f = .zero },
        })),
        // The logic codes (22-25, 28-31, 37) are OPEN.
        .o61 = fill.row(&(fill.base67(.rsub) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .b_is_n, .f = .rsub },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .ab1 },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .not_ab },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .sub },
            .{ .codes = &.{ 38, 39, 42, 43, 59 }, .sh = .none, .f = .b },
            .{ .codes = &.{ 40, 41 }, .sh = .none, .f = .a },
            .{ .codes = &.{44}, .sh = .shl, .f = .b },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .b },
            .{ .codes = &.{ 54, 56 }, .sh = .none, .f = .zero },
            .{ .codes = &.{55}, .sh = .none, .f = .neg1 },
        })),
    };
    break :blk t;
};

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
