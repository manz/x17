//! Low5 0x16.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const agu10bEval = agu_zig.agu10bEval;
const aguWraps = agu_zig.aguWraps;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const alu_zig = @import("alu.zig");
const ALU05 = alu_zig.ALU05;
const alu05Eval = alu_zig.alu05Eval;
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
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

const x12_zig = @import("x12.zig");
const tstCond = x12_zig.tstCond;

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

/// 933, 934: S1 = 0 outside [23:16], S2 = 0xE037000x (S2[19] inert): Y:[e1] <- s<S2[3:0]>, e1 as
/// it stood before the bundle; e<S1[23:20]> <- head[20:5] (s5 saved at 0x2EB4, e1 <- 0x2EB5).
/// No flipped field moved the address; S2[17] = 0 writes e 0 and other S2[23:16] change the form (unmodelled).
pub fn x16YSave(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const addr: u32 = state.e[1];
    state.putY(gpa, addr, state.s[bundle[2] & 0xF] & 0xFFFF) catch return RunError.OutOfMemory;
    const ed: u32 = (bundle[1] >> 20) & 0xF;
    if (ed != 0) state.e[ed] = (bundle[0] >> 5) & 0xFFFF;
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
    if (w.dest != 0) state.s[w.dest] = w.val;
}

/// The 120 form's s slot, s<S1[12:9]> <- mux S1[17:15]; also runs beside agumul (638).
fn x16Agu2Slot(state: *State, bundle: []const u32) RunError!struct { dest: u32, val: u32 } {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const mux: u32 = (s1 >> 15) & 7;
    if ((s1 >> 13) & 1 == 0 or (s1 >> 30) & 1 == 1) return RunError.UnknownForm;
    const fn_op: u32 = (s1 >> 26) & 0xF;
    const x: u32 = state.e[(s2 >> 21) & 0xF];
    const y: u32 = state.r[(s1 >> 18) & 0xF];
    const dest: u32 = (s1 >> 9) & 0xF;
    const v: u32 = switch (mux) {
        // 610: mux 0's 0 reads the head code h[10:5] somehow (code 12 gave 1): only code 14's 0
        // is measured.
        0 => if (dest != 0 and (bundle[0] >> 5) & 0x3F != 14) return RunError.UnknownForm else 0,
        1 => if ((s2 >> 8) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y),
        // 638: Y:[x][7:0] << 8; no gate seen (not swept).
        3 => ((state.getY(x) orelse 0) & 0xFF) << 8,
        else => return RunError.UnknownForm,
    };
    return .{ .dest = dest, .val = v };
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
    // 1344: 440295f6 70178008 00000108 then loads A16 <- #h[20:5] = 0x14AF (its load read the
    // old A16; the next X:[A16] read the cell at 0x14AF), as 1343's jump word does.  Which field names
    // A16 is OPEN.  Only that word.
    if (bundle[0] == 0x440295F6 and s1 == 0x70178008 and s2 == 0x00000108) state.setA(16, (bundle[0] >> 5) & 0xFFFF);
}

/// S1 class 011, S2 class 111: X:[A<S2[12:8]>] <- s<S1[31:28]> when
/// S2[14:13] = 11; Y:[e<S2[24:21]>] <- s<S2[3:0]> when S2[16] and S2[18]
/// (fact 214).
pub fn execX16St2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const xv: u32 = state.s[(s1 >> 28) & 0xF] & M24;
    const yv: u32 = state.s[s2 & 0xF] & 0xFFFF;
    if ((s2 >> 13) & 3 == 3) try state.putX(gpa, state.readA((s2 >> 8) & 0x1F), xv);
    if ((s2 >> 16) & 1 == 1 and (s2 >> 18) & 1 == 1) {
        state.putY(gpa, state.e[(s2 >> 21) & 0xF], yv) catch return RunError.OutOfMemory;
    }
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
    const agu = aguXrEval(fn_op, state.readA((s1 >> 25) & 0x1F), y);
    const rv: u32 = if (wide) wrapOnce(state, agu, if (aguWraps(fn_op)) (s2 >> 2) & 0xF else 0) else imm;
    const rd: u32 = (s2 >> 13) & 0xF;
    const sv = if ((h >> 21) & 0xF == 0) 0 else try x16XsLoad(state, bundle);
    try x16Alu(state, s1, s2);
    if ((h >> 21) & 0xF != 0) state.s[(h >> 21) & 0xF] = sv;
    if (rd != 0) state.r[rd] = rv;
    // 1699, 1852: p<S2[20:17]> <- tst's cond of the sum, the fn's number naming both.
    const p_dest: u32 = (s2 >> 17) & 0xF;
    if (p_dest != 0) state.p[p_dest] = @intFromBool(tstCond(@intCast(fn_op), @truncate(agu)));
    // 1038, 1852, 1876 (kit 656, every bit flipped): the sum also goes to A<{S1[2:0], h[31]}> unless S1[3], whichever
    // value S1[24] gives R<S2[16:13]>, and #h[20:5] to e<S1[23:20]> (00200016 42046001 40000080: A2 <- A1 + R1;
    // 0101a016 c00c1000 400e6680: s8, R3 <- 0xD00).  That the A takes the wrapped sum too is INFERRED.
    const a_dest: u32 = ((s1 & 7) << 1) | (h >> 31);
    if (a_dest != 0 and (s1 >> 3) & 1 == 0) state.setA(a_dest, if (wide) rv else agu);
    if ((s1 >> 20) & 0xF != 0) state.e[(s1 >> 20) & 0xF] = imm;
}

/// execX16Xs's s slot, by S1[14:12].
fn x16XsLoad(state: *const State, bundle: []const u32) RunError!u32 {
    const s2 = bundle[2];
    return switch ((bundle[1] >> 12) & 7) {
        // 1852 (kit 638): 0 and 3 write 0, 1 the immediate sign-extended; 1038: 6 writes 0.
        0, 3, 6 => 0,
        1 => sx16To24((bundle[0] >> 5) & 0xFFFF),
        5 => switch ((s2 >> 11) & 3) {
            0 => 0,
            2 => (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF,
            else => RunError.UnknownForm,
        },
        else => RunError.UnknownForm,
    };
}

pub fn execX16Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 7) & 0xF;
    const dest_s: u32 = (s2 >> 3) & 0xF;
    // x = e<{S2[2:0], S1[31]}> (fact 207 / own-x16agu-x1).
    const x_e: u32 = ((2 * (s2 & 0x7)) | (s1 >> 31)) & 0xF;
    const y_r: u32 = (head >> 27) & 0xF;
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    // S1[30:28] is a source mux (fact 207): 001 = AGU10, 101 = Y:[x],
    // 011 = Y:[x][7:0] << 8 (refused, 488), 100 = (Y:[x] << 7)[15:0], 110 = head[26:11] << 6.
    const mux: u32 = (s1 >> 28) & 7;
    // 895: mux 000 with no s dest is the e slot: e<{S1[2:0], head[31]}> <- AGU10 fn S1[10:7]
    // (y = R<h[30:27]>, i = h[26:11]): 10 y + i, 11 y - i, 8 i, 14 y, 2 zero (measured set).
    if (mux == 0) {
        if (dest_s != 0) return RunError.UnknownForm;
        const i: u32 = (head >> 11) & 0xFFFF;
        const ev: u32 = switch (fn_op) {
            10 => y_val +% i,
            11 => y_val -% i,
            8 => i,
            14 => y_val,
            2 => 0,
            else => return RunError.UnknownForm,
        } & 0xFFFF;
        const alu0 = try x16AguAlu(state, head, s1, s2);
        const dest_e: u32 = ((s1 & 7) << 1) | (head >> 31);
        if (dest_e != 0) state.e[dest_e] = ev;
        if (alu0) |w| state.s[w.dest] = w.val;
        // 942: with head[6] = 1, head[9] = 0 and S1[23] = 1 the slot also sets
        // p<S2[10:7]>; which of the three is the enable or the value is OPEN.
        const pd: u32 = (s2 >> 7) & 0xF;
        if (pd != 0 and (head >> 6) & 1 == 1 and (head >> 9) & 1 == 0 and (s1 >> 23) & 1 == 1) state.p[pd] = 1;
        return;
    }
    const yd: u32 = (state.getY(x_val) orelse 0) & 0xFFFF;
    const v: u32 = switch (mux) {
        1 => switch (fn_op) {
            10 => (y_val +% ((head >> 11) & 0xFFFF)) & 0xFFFF,
            8, 11 => return RunError.UnknownForm,
            else => try agu10Eval(fn_op, x_val, y_val),
        },
        5 => yd,
        // 488: mux 3 varies from run to run on silicon: refused.
        4 => shl7(yd),
        6 => (((head >> 11) & 0xFFFF) << 6) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    const alu = try x16AguAlu(state, head, s1, s2);
    if (alu) |w| if (dest_s != 0 and dest_s == w.dest) return RunError.UnknownForm;
    if (dest_s != 0) state.s[dest_s] = v;
    if (alu) |w| state.s[w.dest] = w.val;
}

/// The x16agu's 0x05 ALU word (fact 592): s<S1[27:24]> <- alu_word(code h[10:5],
/// a = s<S1[19:16]>, b = s<S2[28:25]>, m = S1[13:11], #s = S1[23:20]); 0 means no write.
/// Measured codes only: add 0 / 1 at m 0/2/3/6/7 (with #s only at m 2); at m 2 with #s = 0 sub
/// 16, asr 6, mova 35, sel 42, movb 51, clr 32 / 34.  Read 16-bit, so the top byte is the
/// alu_word's.
fn x16AguAlu(state: *const State, h: u32, s1: u32, s2: u32) RunError!?struct { dest: u32, val: u32 } {
    const d: u32 = (s1 >> 24) & 0xF;
    if (d == 0) return null;
    const code: u32 = (h >> 5) & 0x3F;
    const m: u32 = (s1 >> 11) & 7;
    const sh: u32 = (s1 >> 20) & 0xF;
    // 877, 895: clr 0x20 writes 0 under any modifier.
    if (code == 32) return .{ .dest = d, .val = 0 };
    const ok = switch (code) {
        0, 1 => (m == 0 or m == 2 or m == 3 or m == 6 or m == 7) and (sh == 0 or m == 2),
        16, 6, 35, 42, 51, 32, 34 => m == 2 and sh == 0,
        else => false,
    };
    if (!ok) return RunError.UnknownForm;
    const a = sx24(state.s[(s1 >> 16) & 0xF]);
    const b = sx24(state.s[(s2 >> 25) & 0xF]);
    // m 2 left the non-adder ops as they are at m 0 (592): evaluate them unmodified.
    if (ALU05[code] != .add and ALU05[code] != .sub) return .{ .dest = d, .val = alu05Eval(ALU05[code], a, b) };
    const word: u32 = (code << 5) | (sh << 19) | (m << 23);
    const v = (try aluWord(word, a, b)) orelse return RunError.UnknownForm;
    return .{ .dest = d, .val = v };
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

/// x16, S1 class 000 / S2 class 111, head code 0x0E, mux S1[14:12] = 110 (fact 879):
/// s<head[24:21]> <- #head[20:5]; v = X16_ALU[S1[15]][S1[18:16]](a = s<S2[28:25]>, b =
/// s<S1[7:4]>) over 16 bits, read before the s write; e<S1[23:20]> <- v (0 with S2[20] = 0)
/// and A<2*S1[2:0] + head[31]> <- v with S1[3] = 0; s<S1[11:8]> <- v too (fact 880).
/// S2[17] and an S1[11:8] equal to head[24:21] are OPEN.
pub fn execX16Esa(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest_s: u32 = (h >> 21) & 0xF;
    const dest_v: u32 = (s1 >> 8) & 0xF;
    if ((s2 >> 17) & 1 == 1 or (dest_v != 0 and dest_v == dest_s)) return RunError.UnknownForm;
    const v: u32 = (try x16AluOp(s1, state.s[(s2 >> 25) & 0xF] & M24, state.s[(s1 >> 4) & 0xF] & M24)) & 0xFFFF;
    if (dest_s != 0) state.s[dest_s] = (h >> 5) & 0xFFFF;
    if (dest_v != 0) state.s[dest_v] = v;
    const dest_e: u32 = (s1 >> 20) & 0xF;
    if (dest_e != 0) state.e[dest_e] = if ((s2 >> 20) & 1 == 1) v else 0;
    const dest_a: u32 = ((s1 & 7) << 1) | (h >> 31);
    if ((s1 >> 3) & 1 == 0 and dest_a != 0) state.setA(dest_a, v);
}

/// S2 class 111: S2[13] latches xi <- S2[12:8]; source S1[14:12] = 101 with
/// S2[19] reads X:[A<xi>] into s<head[24:21]> (fact 116).
pub fn execX16AluX(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    // 1385 (mk160): these mux-0 words (S2[18] set) also store Y:[e<S2[24:21]>] <- s<S1[11:8]>,
    // both as they stood before the bundle (the ALU's dest before its write; e1 before the
    // # write).  Whether S2[18] is the store's enable is OPEN.  Only those words.
    const st1385 = (bundle[0] == 0x38029D36 and s1 == 0x00158700 and s2 == 0xF2370077) or
        (bundle[0] == 0x38029D16 and s1 == 0x00158500 and s2 == 0xEE370075);
    if (st1385) state.putY(gpa, state.e[(s2 >> 21) & 0xF], state.s[(s1 >> 8) & 0xF] & 0xFFFF) catch return RunError.OutOfMemory;
    if ((s2 >> 13) & 1 == 1) state.x16_xi = (s2 >> 8) & 0x1F;
    try x16AluPost(state, (bundle[0] >> 25) & 0x3F, s1, s2);
    const src: u32 = (s1 >> 12) & 7;
    // mux 1 / 5 with S2[18] (and not S2[19]): Y:[e<S2[24:21]>] fresh, not yd (521, 15 of 15)
    if ((src == 1 or src == 5) and (s2 >> 18) & 3 == 1) {
        const dest_y: u32 = (bundle[0] >> 21) & 0xF;
        const v: u32 = (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF;
        if (dest_y != 0) state.s[dest_y] = v;
        state.yd = v; // 571, own-ydx16
        return;
    }
    // 966, 968: mux 0 with the head dest s0 writes e<S1[23:20]> <- #head[20:5] (S2[20] = 1;
    // 0x14E9 and 0 measured) beside the ALU result in s<S1[11:8]>.  A<2 * S1[2:0] + head[31]>
    // (S1[3] = 0) took 0 with # = 0 and v = 0, so which it takes is OPEN: refused otherwise.
    if (src == 0 and (s2 >> 19) & 1 == 0 and (bundle[0] >> 21) & 0xF == 0) {
        // 1358 (mk129): with head[31] = 1 both writes take the a operand s<S2[28:25]> instead of
        // # (9c000016 00150000 ec100000: e1 = A1 = s6 = 0x623 / 0x123, s9 with S2[28:25] = 9;
        // # = 0x50 ignored).
        if (bundle[0] >> 31 == 1) {
            const av: u32 = state.s[(s2 >> 25) & 0xF] & 0xFFFF;
            const de: u32 = (s1 >> 20) & 0xF;
            if (de != 0 and (s2 >> 20) & 1 == 1) state.e[de] = av;
            const da: u32 = ((s1 & 7) << 1) | 1;
            if ((s1 >> 3) & 1 == 0) state.setA(da, av);
            return;
        }
        const imm: u32 = (bundle[0] >> 5) & 0xFFFF;
        const dest_a: u32 = ((s1 & 7) << 1) | (bundle[0] >> 31);
        const a_on = (s1 >> 3) & 1 == 0 and dest_a != 0;
        if (a_on and (imm != 0 or state.s[(s1 >> 8) & 0xF] & 0xFFFF != 0)) return RunError.UnknownForm;
        const dest_e: u32 = (s1 >> 20) & 0xF;
        if (dest_e != 0 and (s2 >> 20) & 1 == 1) state.e[dest_e] = imm;
        if (a_on) state.setA(dest_a, 0);
        return;
    }
    if (src != 5 or (s2 >> 19) & 1 == 0) return RunError.UnknownForm;
    const xi = state.x16_xi orelse return RunError.UnknownForm;
    if (xi == 0) return RunError.UnknownForm;
    const dest: u32 = (bundle[0] >> 21) & 0xF;
    if (dest != 0) state.s[dest] = (state.readX(state.readA(xi & 0x1F)) orelse 0) & M24; // 1884
    // 1306: x16ld's A write rides along, after the X read (1303): head[31] = 1 and S1[3] = 0 give
    // A<2 * S1[2:0] + 1> <- #head[20:5] (9c206996 00045317 e64f2f04 reads X:[A15], then
    // A15 <- 0x34C).
    if (bundle[0] >> 31 == 1 and (s1 >> 3) & 1 == 0) state.setA(2 * (s1 & 7) + 1, (bundle[0] >> 5) & 0xFFFF);
}

/// x16.getb, the stream read (fact 783): A<2*S1[3:0] + 1> <- the next S2[7:4] + 1 stream bits,
/// MSB first, right-aligned.  head[30:25] = 0x21 or 0x22 writes 0 and reads nothing.  Before the
/// ld0e enable a read gives 0 and does not advance; with too few bits queued the program stops
/// at the read until the host queues more (784).  Admitted: the measured shape, head[24:5] = 0,
/// S1 only [18] and [3:0] (index 7 and up wrote none of the odd A, refused), S2[28:13] = 0
/// (S2[12:8] and [3:0] inert), 1 to 13 bits.  head[24:21]'s s write beside the read is refused.
pub fn execStreamRead(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((h >> 5) & 0xFFFFF != 0) return RunError.UnknownForm;
    if (s1 & ~@as(u32, 0x0004000F) != 0) return RunError.UnknownForm;
    if (s2 & 0x1FFFE000 != 0) return RunError.UnknownForm;
    const k: u32 = s1 & 0xF;
    if (k >= 8) return RunError.UnknownForm;
    const count: usize = ((s2 >> 4) & 0xF) + 1;
    if (count > 13) return RunError.UnknownForm;
    // 1349 (mk118): with h[31] = 0 the read lands in A<2k> (40000016 00040002 e0000000 read one
    // bit into A4, A5 untouched); measured with that head only.
    const dest: u32 = 2 * k + (h >> 31);
    // With the enable off (783, or dropped by a configure, 958) the read is unmeasured:
    // silicon's ~18 s packets hint at a wait, but x17 keeps A <- 0.
    if ((h >> 25) & 0x3F != 0x20 or !state.stream_on) {
        state.setA(dest, 0);
        return;
    }
    state.setA(dest, streamBits(state, count) orelse return);
}

/// S1/S2 class 000 (fact 115, 122, 217): S2[3] latches xi <- S2[8:4];
/// source S1[14:12]: 101 = X:[A<xi>], 111 = 0, 110 with S1[26:25] = 11 =
/// #head[20:5].  head[31] with S1[3] = 0: A<2*S1[2:0]+1> <- head[20:5].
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
    const a_write = h >> 31 == 1 and (s1 >> 3) & 1 == 0;
    defer if (a_write) state.setA(2 * (s1 & 7) + 1, (h >> 5) & 0xFFFF);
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
            break :blk ((state.readX(addr) orelse 0) & 0xFF) << 8;
        } else return RunError.UnknownForm,
        else => return RunError.UnknownForm,
    };
    state.s[dest] = v;
}

/// x16 S1 class 001 / S2 class 110, 40-bit MAC (fact 203, 213):
/// acc = (s<{S2[0], S1[31:29]}> << 24) + s<S1[27:24]> + P, P =
/// s<S2[4:1]> * s<S2[8:5]> << 1 under mode S2[15:14] = 01 (only one measured);
/// acc[39:24] -> s<S2[13:10]>, acc[15:0] -> s<S1[23:20]>.
pub fn execX16Mac(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s2 >> 14) & 3 != 1) return RunError.UnknownForm;
    const x_hi: i64 = sx16(state.s[((s2 & 1) << 3) | (s1 >> 29)]);
    const x_lo: i64 = sx16(state.s[(s1 >> 24) & 0xF]);
    const p: i64 = sx16(state.s[(s2 >> 1) & 0xF]) * sx16(state.s[(s2 >> 5) & 0xF]) * 2;
    const acc: u64 = @bitCast((x_hi << 24) + x_lo + p);
    const hi_dest: u32 = (s2 >> 10) & 0xF;
    const lo_dest: u32 = (s1 >> 20) & 0xF;
    if (lo_dest != 0) state.s[lo_dest] = @truncate(acc & 0xFFFF);
    if (hi_dest != 0) state.s[hi_dest] = @truncate((acc >> 24) & 0xFFFF);
}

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
        if (sd_j != 0) state.s[sd_j] = (state.e[(s1 >> 15) & 0xF] +% ((s1 >> 8) & 1)) & 0xFFFF;
        if (dest_e != 0) state.e[dest_e] = (h >> 5) & 0xFFFF;
        // 1583 (kit 439): fact 92's R<S1[14:11]> <- #head[20:5] runs beside the jump too (00000036 01780838
        // 80001000: R1 <- 1 not taken, q + 8 on p7).  Taken, the write is unmeasured (the kit's dump was
        // skipped).
        if (rd_j != 0) state.r[rd_j] = (h >> 5) & 0xFFFF;
        return;
    }
    const alu_dest: u32 = (s1 >> 25) & 0xF;
    const rd: u32 = (s1 >> 11) & 0xF;
    const r_from_cell = rd != 0 and (s1 >> 24) & 1 == 0;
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
        0, 1 * 8 + 4, 3 * 8 + 2, 7 * 8 + 4, 64 + 4 => true,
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
        // 517: mux 7 codes 6 / 7 at n = 7 give a >> 12 (positive a only; the rest of the row
        // is OPEN).
        7 => if ((code == 6 or code == 7) and n == 7 and a & 0x800000 == 0) a >> 12 else return RunError.UnknownForm,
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
        16 + 5 => .lsh,
        3 * 16 + 4 => .a,
        128 + 12 => .zero,
        else => return RunError.UnknownForm,
    };
    if (b8 and op != .a) return RunError.UnknownForm;
    return x16Extra(op, a, b);
}

/// x16 b16 (fact 90, 778): S1 class 001 / S2 class 111, or any S1 class with S1[18] = 1 and
/// S2 & 0xE0050000 = 0xE0040000.  Y load s<head[24:21]> <- Y:[e<S2[24:21]>] placed by
/// S1[13:12] (00: 0, 01: sign-extended, 10: zero-extended (800), 11: << 8); s<S1[11:8]> <- s<S2[28:25]> (a move,
/// 778); X store X:[xa] <- sx24 s<S1[31:28]> with S1[18], S2[14:13] = 11, S2[11] = 0, using
/// xa = A17 (992, inferred) as it was before the bundle; then A17 <- head[20:5] when head[31] and S1[3], and
/// A<2*S1[3:0] + head[31]> and e<S1[23:20]> <- head[20:5] (840, 855).  The move and the store
/// read before the bundle's writes.
pub fn execX16B16(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const yv: u32 = (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF;
    const hv: u32 = switch ((s1 >> 12) & 3) {
        0 => 0,
        1 => sx16To24(yv),
        2 => yv, // zero-extended (800)
        3 => (yv << 8) & M24,
        else => unreachable,
    };
    const mv_dest: u32 = (s1 >> 8) & 0xF;
    const mv_val: u32 = state.s[(s2 >> 25) & 0xF] & M24;
    // 992 (inferred): the store address xa is A17 (an lda A17 aims the next word's store); read before the
    // bundle's writes, as 90 measured the latch.
    if ((s1 >> 18) & 1 == 1 and (s2 >> 13) & 3 == 3 and (s2 >> 11) & 1 == 0) {
        state.putX(gpa, state.readA(17), state.s[(s1 >> 28) & 0xF] & M24) catch return RunError.OutOfMemory;
    }
    const imm: u32 = (h >> 5) & 0xFFFF;
    // 855: A<2*S1[3:0] + head[31]> <- head[20:5] (840's A17 is S1[3] with head[31]); A31 is
    // not a plain register (649).
    const dest_a: u32 = ((s1 & 0xF) << 1) | (h >> 31);
    if (dest_a == 31) return RunError.UnknownForm;
    // 855: e<S1[23:20]> <- head[20:5] with S2[20] = S2[17] = 1, 0 with either clear; both
    // clear is unmeasured.
    const dest_e: u32 = (s1 >> 20) & 0xF;
    const e_ops: u32 = ((s2 >> 19) & 2) | ((s2 >> 17) & 1);
    if (dest_e != 0 and e_ops == 0) return RunError.UnknownForm;
    if (h >> 31 == 1 and (s1 >> 3) & 1 == 1) state.setA(17, imm);
    if (dest_a != 0) state.setA(dest_a, imm);
    if (dest_e != 0) state.e[dest_e] = if (e_ops == 3) imm else 0;
    if (mv_dest != 0) state.s[mv_dest] = mv_val;
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) state.s[hd] = hv;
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

/// x16alu with its post-op code (fact 563, 564): codes 11, 15, 63, and 3 with n = 0, keep
/// the plain ALU; any other code runs X16_POST's cell for (op, S1[15]), refused where unmeasured.
fn x16AluPost(state: *State, code: u32, s1: u32, s2: u32) RunError!void {
    const n: u32 = (s2 >> 4) & 0xF;
    const plain = code == 11 or code == 15 or code == 63 or (code == 3 and n == 0);
    if (plain) return x16Alu(state, s1, s2);
    // 563 measured 16-bit signed operands under a shift (n = 1, 4).  With n = 0 the result keeps
    // 24 bits (1304: code 14 adds 0xC2A8 + 0x5000 = 0x112A8); the
    // operands are then read as 24-bit.
    const wide = n == 0;
    const a: i64 = if (wide) sx24(state.s[(s2 >> 25) & 0xF]) else sx16(state.s[(s2 >> 25) & 0xF]);
    const b: i64 = if (wide) sx24(state.s[(s1 >> 4) & 0xF]) else sx16(state.s[(s1 >> 4) & 0xF]);
    const v = x16Post((s1 >> 16) & 7, (s1 >> 15) & 1, code, a, b, @intCast(n)) orelse return RunError.UnknownForm;
    const dest: u32 = (s1 >> 8) & 0xF;
    const mask: u32 = if (wide) 0xFFFFFF else 0xFFFF;
    if (dest != 0) state.s[dest] = @as(u32, @truncate(@as(u64, @bitCast(v)))) & mask;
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

test "x16 mux 7 code 6 at n 7: s5 <- s3 >> 12 (fact 517)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x3303;
    try executeBundle(testing.allocator, &state, &.{ 0xb80211d6, 0xeb000007, 0x86000006 });
    try testing.expectEqual(@as(u32, 3), state.s[5]);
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
