//! One-syllable forms: ldi, lde, rop, rli, stx, ldy, jmp, br, ptst, plog, stk and their neighbours.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const flags_zig = @import("flags.zig");
const plog = flags_zig.plog;
const ptstRel = flags_zig.ptstRel;
const aluFlag = @import("alu_flag.zig").aluFlag;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16To24 = num_zig.sx16To24;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;

const run_zig = @import("run.zig");
const runFrom = run_zig.runFrom;
const yAddrE = run_zig.yAddrE;

const state_zig = @import("state.zig");
const y_store_zig = @import("y_store.zig");
const s0Word = y_store_zig.s0Word;
const yData = y_store_zig.yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

const Slot = @import("alu_slot.zig").Slot;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

/// class-0A z move (fact 889): R<[25:22]> <- z and s<[29:26]> <- sx16(z); [21:5] and [31]
/// inert in the one word flipped (par's [21:20] = 11 and ldy's [9] keep their forms); reads
/// do not consume z.
pub fn execZmv(state: *State, head: u32) RunError!void {
    const dest_r: u32 = (head >> 22) & 0xF;
    const dest_s: u32 = (head >> 26) & 0xF;
    state.setR(dest_r, state.z & 0xFFFF);
    state.setS(dest_s, sx16To24(state.z & 0xFFFF));
    // 907: with [21:18] = 0101 a zero z clears p1..p3 (z = 0x920D writes no p).  Other
    // codes on a zero z are unmeasured: refused.
    if (state.z & 0xFFFF != 0) return;
    if ((head >> 18) & 0xF != 5) return RunError.UnknownForm;
    for (1..4) |i| state.p[i] = 0;
}

/// class-0A parallel move (fact 68, 69, 76): X:[A<[15:11]>] <- s<[19:16]>
/// with [21:20] = 11, and s<[30:26]> <- Y:[e<[8:5]>] (bit 9 set; without it
/// the address lags, OPEN).  The store reads the old s.
pub fn execPar(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const k: u32 = (head >> 26) & 0x1F;
    // Without bit 9 the load's address lags (OPEN): only an s0 target is let through.
    // R<[25:22]> also gets the load (fact 523, 7B368AAA writes R12); without bit 9 both
    // take the stale latch, unmodelled.
    const dest_r: u32 = (head >> 22) & 0xF;
    if ((head >> 9) & 1 == 0 and (k != 16 or dest_r != 0)) return RunError.UnknownForm;
    const xv: u32 = try stxValue(state, (head >> 16) & 0xF);
    state.putX(gpa, try state.storeA((head >> 11) & 0x1F), xv) catch return RunError.OutOfMemory;
    if ((head >> 9) & 1 == 0) return state.feedA0(0); // 2206; beside a load it is not measured
    if (k < 16) return RunError.UnknownForm;
    const yv: u32 = (state.getY(try yAddrE(state, (head >> 5) & 0xF)) orelse 0) & M24;
    state.setS(k - 16, sx16To24(yv)); // 2105 (kit 731)
    state.setR(dest_r, yv);
    state.feedA0(yv);
}

pub fn execBr(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // offset [25:11] in syllables; pred [29:26]: 4-bit.  1310: the offset is signed: 0x780 jumps
    // back 0x80 (mk72's kit looped from q - 0x80).
    // Read as sx11([21:11]); widths 8..11 all fit, and [25:22] past them is unmeasured.
    const off: i32 = @as(i32, @bitCast(((head >> 11) & 0x7FF) << 21)) >> 21;
    const pred_idx: u32 = (head >> 26) & 0xF;
    if (state.p[pred_idx] != 0) state.pending_jmp_offset = off;
}

pub fn execJmp(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // offset [20:5]: signed 16-bit in syllables.
    const off_bits: u32 = (head >> 5) & 0xFFFF;
    const off_signed: i32 = if (off_bits & 0x8000 != 0)
        @as(i32, @bitCast(off_bits | 0xFFFF0000))
    else
        @as(i32, @intCast(off_bits));
    const mode: u32 = (head >> 21) & 0x1F;
    // 310, 967: mode 4 calls imm[20:5] whatever p holds, after two delay bundles; an x00
    // control 5 returns past them (1258: also in a decode arm).  1257: the target is the base of
    // the arm that started the run + imm: a +0x98C arm entered at 0x18 calling imm 0x200 / 0x400
    // landed at 0x218 / 0x418.  1042: a measured packet-0 call landed at its bare imm: OPEN.
    // An open link waits behind the new one (2205).
    if (mode == 4) {
        if (state.call_pending) return RunError.UnknownForm;
        const target: usize = state.call4_base + off_bits;
        state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
        state.call_pending = true;
        return;
    }
    // p<{[29], [28:26]}> (fact 218).
    const pred_idx: u32 = (head >> 26) & 0xF;
    const p_val: u32 = state.p[pred_idx];
    // 1248: modes 5, 6, 7 return like x00 control 5 (911), whatever p holds (p5 clear and set):
    // back past a mode-4 call's two delay slots, emptying the link.  A return with no link open
    // is unmeasured on this form: refused.
    if (mode >= 5 and mode <= 7) {
        return returnToLink(state);
    }
    const go = jumpMode(mode, p_val != 0) orelse return RunError.UnknownForm;
    if (go.taken) state.pending_jmp_offset = off_signed;
    if (go.arms) state.arm_now = true;
}

/// Back past a call's two delay slots, to the entry on top of the ring of eight (2205, 2213).  Entry 0 always reads 0, so a
/// return more than the calls starts the program again, and leaves the ring one entry lower: entry 7 is next, then 6.  A run
/// that has made no call goes where the last one before it returned (2157).  An entry x17 saw nothing write is refused; in the
/// two bundles after a halt no jump is taken (2109).
pub fn returnToLink(state: *State) RunError!void {
    const none = state.link_depth <= 0;
    if (none and state.halted) return;
    const first = none and !state.called;
    if (first and state.returned) return RunError.UnknownForm;
    const back = (if (first) state.link_left else state.links[state.linkTop()]) orelse return RunError.UnknownForm;
    state.pending_jmp_offset = @as(i32, @intCast(back)) - @as(i32, @intCast(state.pc));
    state.returned = true;
    if (!first) state.link_depth -= 1;
}

pub const Jump = struct { taken: bool, arms: bool = false };

/// What the plain jmp's modes do with their p, shared by 0x17's S2[13:9] (1873); null where that is not known, or
/// is a call or a return.
///   0, 16, 24 to 31 never; 1, 17 always; 2, 18, 20, 21 on p clear; 3, 19, 22, 23 on p set
///   (94, 982, 1248, 1871: kit 651)
///   8 to 11 as 0 to 3, arming the halt deadline whatever p holds (2111, 2203)
///   12 on p clear and 15 on p set, both arming the halt deadline when taken (1004, 1247)
///   13 on p clear and 14 on p set, both arming it when not taken (1248, 1871)
pub fn jumpMode(mode: u32, p: bool) ?Jump {
    return switch (mode) {
        0, 16, 24...31 => .{ .taken = false },
        1, 17 => .{ .taken = true },
        2, 18, 20, 21 => .{ .taken = !p },
        3, 19, 22, 23 => .{ .taken = p },
        // 2203 (2111, 2132, 2146): 0 to 3 again, armed.
        8 => .{ .taken = false, .arms = true },
        9 => .{ .taken = true, .arms = true },
        10 => .{ .taken = !p, .arms = true },
        11 => .{ .taken = p, .arms = true },
        12 => .{ .taken = !p, .arms = !p },
        15 => .{ .taken = p, .arms = p },
        13 => .{ .taken = !p, .arms = p },
        14 => .{ .taken = p, .arms = !p },
        else => null,
    };
}

pub fn execAlu(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // dest s[18:15], a s[14:11], b s[29:26], op [10:5], m [25:23], # [22:19].
    const dest: u32 = (head >> 15) & 0xF;
    const a_f: u32 = (head >> 11) & 0xF;
    const b_f: u32 = (head >> 26) & 0xF;

    // 1329 (provisional): op 0x22 at m 2 # 1 into s0 waits like a starved
    // read (784) when the stream is on with no unread bits: a configure run (no packet queued)
    // ends there, as silicon's did, writing nothing after it.  With the stream off it changes
    // nothing (mk93).  With bits queued it runs as an alu into s0.
    if (dest == 0 and (head >> 5) & 0x3F == 0x22 and (head >> 19) & 0x7F == 0x21 and state.stream_on and
        state.stream_bit >= state.stream.items.len * 8)
    {
        state.stream_starved = true;
        return;
    }

    // 1729, 1986: codes 0x20 and 0x22 work the stream.
    const slot = Slot.ofHead(state, head, 0);
    if (slot.streams()) {
        const v = try slot.value(state) orelse return;
        state.setS(dest, v);
        return;
    }

    // fact 70: source 0 reads zero.
    const a_val: u32 = if (a_f == 0) 0 else state.s[a_f];
    const b_val: u32 = if (b_f == 0) 0 else state.s[b_f];

    const result = aluWord(head, sx24(a_val), sx24(b_val));
    // A code 0x10 result at either end of the range.
    if (state.on_sat != null and (head >> 5) & 0x3F == 0x10 and (result == 0x800000 or result == 0x7FFFFF)) state.sat_now = true;
    state.setS(dest, result);
}

/// 1939, 2184 (kits 433 to 784): p<h[29:26]> <- the flag an ALU slot of these fields has: code h[10:5], m h[25:23], # h[18:15],
/// a = s<h[14:11]>, b = s<h[22:19]>.  Neither predicate is named, so both read set.
pub fn execPtst(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const a = ptstOperand(head, state.s[(head >> 11) & 0xF]);
    const b = ptstOperand(head, state.s[(head >> 19) & 0xF]);
    const code = (head >> 5) & 0x3F;
    const n = (head >> 15) & 0xF;
    const on = if (code == 0x20)
        flags_zig.ptstRel(n, try ptstStream(state, head) orelse return)
    else
        aluFlag(code, (head >> 23) & 7, n, .{ @bitCast(a), @bitCast(b) }, .{ true, true }) orelse return RunError.UnknownForm;
    const p_dest: u32 = (head >> 26) & 0xF;
    if (p_dest != 0) state.p[p_dest] = @intFromBool(on);
}

/// With h[31] the operands are 16 bits, signed (1074, 1107: c923016d, the only word measured).
fn ptstOperand(head: u32, v: u32) i32 {
    return if (head >> 31 == 1) @intCast(sx16(v)) else sx24(v);
}

/// Code 0x20 reads the stream (1480, 1716: h[22:19] = 0, one bit; the count as 1938's, INFERRED); null when it waits.
fn ptstStream(state: *State, head: u32) RunError!?i32 {
    if ((head >> 23) & 7 != 0) return RunError.UnknownForm;
    return @intCast(streamBits(state, ((head >> 19) & 0xF) + 1) orelse return null);
}

pub fn execPlog(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest: u32 = (head >> 11) & 0xF;
    const a: u32 = (head >> 21) & 0xF;
    // p<{[29], [28:26]}> (fact 220).
    const b: u32 = (head >> 26) & 0xF;
    const fn_op: u32 = (head >> 15) & 0xF;
    if (dest != 0) state.p[dest] = @intFromBool(plog(fn_op, state.p[a] != 0, state.p[b] != 0));
}

/// dld, low5 0x09 with [31] = 0 (fact 524): s<[25:22]> <- X:[A<[19:15]>] when [20] = 1;
/// s<[29:26]> <- sx16 Y:[e<[8:5]>] when [13] = 1 (as ldy, 54), and e<[12:9]> <- the raw word
/// (854).  It sets yd (2122).  Refused: [30] = 0 (wedges, 54,
/// 116), [20] = 0 beside an X destination (another word, OPEN), [13] = 0 beside a Y one (the
/// stale latch) and one s for both halves.
pub fn execDld(state: *State, head: u32) RunError!void {
    if ((head >> 30) & 1 == 0) return RunError.UnknownForm;
    const xd: u32 = (head >> 22) & 0xF;
    const yd: u32 = (head >> 26) & 0xF;
    if (xd != 0 and yd == xd) return RunError.UnknownForm;
    var xv: u32 = 0;
    if (xd != 0) {
        if ((head >> 20) & 1 == 0) return RunError.UnknownForm;
        xv = (state.readX(state.xAddr((head >> 15) & 0x1F)) orelse 0) & M24;
    }
    var yv: u32 = 0;
    var yraw: u32 = 0;
    const ed: u32 = (head >> 9) & 0xF;
    // 900: with [13] = 1 the Y half reads even with s0 as its s destination, for e<[12:9]>.
    // Without any destination e0 reads it (2171); through e0 itself it is not known then.
    const y_on = (head >> 13) & 1 == 1 and (yd | ed | (head >> 5) & 0xF) != 0;
    if (yd != 0 and !y_on) return RunError.UnknownForm;
    const at: u32 = if (y_on) try yAddrE(state, (head >> 5) & 0xF) else 0;
    if (y_on) {
        yraw = state.loadY(at); // 2122
        yv = sx16To24(yraw);
    }
    state.setS(xd, xv);
    state.setS(yd, yv);
    // 854: the Y word also lands raw in e<[12:9]> (524's "inert" field).
    if (y_on) state.setE(ed, yraw);
    if (y_on) state.sendE0(at);
}

pub fn execLdy(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest_k: u32 = (head >> 26) & 0x1F;
    const src_e: u32 = (head >> 5) & 0xF;
    // R<[25:22]> gets the same word (fact 523), measured with [30] = 1 only.
    const dest_r: u32 = (head >> 22) & 0xF;
    if (dest_k < 16) {
        if (dest_r != 0) return RunError.UnknownForm;
        return;
    }
    const dest_s: u32 = dest_k - 16;
    const addr: u32 = try yAddrE(state, src_e);
    const raw: u32 = (state.getY(addr) orelse 0) & M24;
    state.feedA0(raw); // 2207
    // Sign-extends the 16-bit word (fact 409, own-ldysx).
    state.setS(dest_s, sx16To24(raw));
    state.setR(dest_r, raw);
    // 1240: ldy sets yd to the word it read (0x5A5A, 0x0F0F, 0x7FFF, read back by the paint).
    state.yd = raw;
    state.sendE0(raw);
}

pub fn execStx(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const a_idx: u32 = (head >> 11) & 0x1F;
    const src_s: u32 = (head >> 16) & 0xF;
    try state.putX(gpa, try state.storeA(a_idx), try stxValue(state, src_s));
    state.feedA0(0);
}

/// The value an stx or x02 store writes from s<src>; s0 is not 0 there (709, 1175, 1176, 2107: y_store.zig).
pub fn stxValue(state: *State, src: u32) RunError!u32 {
    state.x_store_now = true;
    return if (src != 0) state.s[src] & M24 else s0Word(state);
}

/// low5 0x08, [31:29] = 010, op[10:5] = 0x30 + k (fact 61, 101):
/// Y:[e<k>] <- s<[25:22]>.
pub fn execStk(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const src: u32 = (head >> 22) & 0xF;
    const v = try yData(state, src, state.s[src] & M24);
    state.putY(gpa, try yAddrE(state, (head >> 5) & 0xF), v) catch return RunError.OutOfMemory;
}

/// 0x0B with head[31:30] = 10 (fact 258, 259, 324): v = Y:[e<[8:5]>]; s<[29:26]> ([29] = bit 3,
/// so classes 100 and 101 are one op), R<[25:22]> <- v, A<[19:15]> <- v when [14:13] = 01, else
/// yd (862, 1903); e<[12:9]> <- v raw, s sign-extended (861).  [20] = 0 wedges
/// (258).  How the
/// 16-bit value widens into a 24-bit A is unmeasured: refused when its bit 15 is set.
pub fn execAset0b(state: *State, head: u32) RunError!void {
    if ((head >> 20) & 1 == 0) return RunError.UnknownForm;
    const at = try yAddrE(state, (head >> 5) & 0xF);
    const latched = state.yd & M24;
    const v = state.loadY(at);
    const dest_s: u32 = (head >> 26) & 0xF;
    const dest_r: u32 = (head >> 22) & 0xF;
    const dest_a: u32 = (head >> 15) & 0x1F;
    const a_val: u32 = if ((head >> 13) & 3 == 1) v else latched;
    // 1244: a word with bit 15 set lands raw (Y = 0x8123 gave A13 = 0x8123).
    // 861: s takes the word sign-extended, and e<[12:9]> the raw word (dld's pair, 854).
    defer state.sendE0(at);
    state.setS(dest_s, sx16To24(v));
    state.setR(dest_r, v);
    if (dest_a != 0) state.setA(dest_a, a_val);
    const dest_e: u32 = (head >> 9) & 0xF;
    state.setE(dest_e, v);
}

/// 0x0C with [31] = 1 (fact 282, 378; measured 2026-11-06): one form.
/// R<[30:27]> <- agu_xr(fn = [11:7], x = A<[16:12]>, r = R<[20:17]>), and with
/// R dest 0 the pcond rows: p<[24:21]> <- c22-27 R >0 >=0 <=0 <0 !=0 ==0,
/// c28-31 R<A R>=A R!=A R==A (signed).  [5] = 1 required (without it, wedge
/// per 306).  c0-21 (1230) agu_xr > 0, c16 A even.  OPEN: p with R dest != 0, p0 with slot 0.
pub fn execRagu0c(state: *State, head: u32) RunError!void {
    if ((head >> 5) & 1 == 0) return RunError.UnknownForm;
    const dest: u32 = (head >> 27) & 0xF;
    const slot: u32 = (head >> 21) & 0xF;
    const fn_op: u32 = (head >> 7) & 0x1F;
    const x: u32 = state.readA((head >> 12) & 0x1F);
    const r: u32 = state.r[(head >> 17) & 0xF];
    if (dest != 0) {
        if (slot != 0) return RunError.UnknownForm;
        state.setR(dest, aguXrEval(fn_op, x, r));
        return;
    }
    if (slot != 0) state.p[slot] = @intFromBool(aguFlag(state, fn_op, (head >> 12) & 0x1F, r));
}

/// lda of an A other than A0: whatever the A and the #, it leaves 1 on the A0 bus (2208, kit 836).
pub fn isLdaOther(head: u32) bool {
    return head & 0x1F == 0x06 and (head >> 26) & 0xF == 0 and (head >> 21) & 0x1F != 0;
}

pub fn execLde(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const k: u32 = (head >> 26) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    state.head_imm_now = true;
    // k = 0 loads A<[25:21]> instead (fact 51, 829); with k = 1..7, [25:21] is ignored (59, 829).
    // 1202: lda sets A1..A30, A16 included; stores land at the pin from the next
    // bundle on.  This supersedes 1118's lda A16 that left A16 as it was.
    if (k == 0) {
        state.setA((head >> 21) & 0x1F, imm);
        return;
    }
    // 882: class 011 (k = 8..15 under h[31:30] = 01) writes A<[25:21]> as well; the other
    // classes with h[29] = 1 (lde.arm, 111) are unmeasured and keep the e write alone.
    const a_idx: u32 = (head >> 21) & 0x1F;
    // 1898, 2067 (kits 657, 687, 696): and class 010 (k = 1, 2 and 6 measured); 829 saw k = 3 leave it.
    if ((head >> 29 == 0b011 or (head >> 29 == 0b010 and k != 3)) and a_idx != 0) state.setA(a_idx, imm);
    state.setE(k, imm);
}

pub fn execRop(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // s<[29:26]>: class 010 keeps bit 29 clear, class 011 sets it (281).
    const dest_s: u32 = (head >> 26) & 0xF;
    const dest_r: u32 = (head >> 22) & 0xF;
    const x_e: u32 = (head >> 5) & 0xF;
    const y_r: u32 = (head >> 13) & 0xF;
    const fn_op: u32 = (head >> 17) & 0xF;

    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];

    // head[21] = 1 computes through AGU10 (fact 521, own-ropagu, 162 silicon rows), 0
    // through ROP07 = AGU10B:  x, y, 0, -x, -y, 1, x+y, x-y, 0, 0, y, y, y, -y, y+1, y-1
    const v: u32 = if ((head >> 21) & 1 == 1) try agu10Eval(fn_op, x_val, y_val) else switch (fn_op & 0xF) {
        0 => x_val & M24,
        1, 10, 11, 12 => y_val & M24,
        2, 8, 9 => 0,
        3 => (0 -% x_val) & M24,
        4, 13 => (0 -% y_val) & M24,
        5 => 1,
        6 => (x_val +% y_val) & M24,
        7 => (x_val -% y_val) & M24,
        14 => (y_val +% 1) & M24,
        15 => (y_val -% 1) & M24,
        else => return RunError.UnknownForm,
    };

    // An e or R passed through to s arrives sign-extended from 16 bits (810); whether the other functions see
    // signed operands is unmeasured. 1543 (kit 391): the AGU10 path's result is 16 bits and lands
    // sign-extended too (4a6fa167, fn 7: s2 <- 0xFFE0A3 / 0xFFF783 under two seed sets, R9 the 16 bits).
    const pass = (head >> 21) & 1 == 1 or switch (fn_op) {
        0, 1, 10, 11, 12 => true,
        else => false,
    };
    state.setS(dest_s, if (pass) sx16To24(v) else v);
    state.setR(dest_r, v & 0xFFFF);
    // 1136: h[12:9] is an e destination (402c44c7: e2 <- e6 + R2 through AGU10 fn 6);
    // measured on that word only, with the s and R dests 0.
    const dest_e: u32 = (head >> 9) & 0xF;
    state.setE(dest_e, v & 0xFFFF);
    state.sendIdleCount();
}

pub fn execRli(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest_r: u32 = (head >> 27) & 0xF;
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    state.setR(dest_r, imm);
    state.setS(dest_s, imm);
}

pub fn execLdi(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest_k: u32 = (head >> 21) & 0x1F;
    const imm: u32 = (head >> 5) & 0xFFFF;
    state.head_imm_now = true;
    if (dest_k < 16) {
        // isa.toml: "16..31 = source k-16 (32 of 32), 0 = address entry 0,
        // 1 = source 1; 2..15 OPEN".  The model only commits to 16..31 so
        // far - map those to scalar registers; refuse the rest.
        return RunError.LdiDestOpen;
    }
    const s_idx: u32 = dest_k - 16;
    // head[29:27] is a source mux (fact 501): 0 and 7 load 0, 1/2/6 the immediate,
    // 3/4/5 lanes of D (source OPEN, refused).
    const k: u32 = (head >> 27) & 7;
    if (k >= 3 and k <= 5) return RunError.UnknownForm;
    // The immediate is sign-extended to 24 bits (own-x02u24's operands, built with ldi:
    // 0xC321 lands as 0xFFC321).
    state.setS(s_idx, if (k == 0 or k == 7) 0 else sx16To24(imm));
    // e0 = the last instruction's [20:5] (fact 65).
    state.e[0] = imm;
}

test "ldi sets the scalar register" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b = try asm_mod.assembleOne("ldi s5, #0x1234");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x1234), state.s[5]);
    // Other scalar regs untouched.
    try testing.expectEqual(@as(u32, 0), state.s[0]);
    try testing.expectEqual(@as(u32, 0), state.s[15]);
}

test "ldi to s0 (dest k=16) is discarded: s0 always reads 0 (fact 438)" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b = try asm_mod.assembleOne("ldi s0, #0xDEAD");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0), state.s[0]);
}

test "two ldi in sequence land in distinct regs" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b1 = try asm_mod.assembleOne("ldi s2, #0x0012");
    try executeBundle(testing.allocator, &state, b1.slice());
    const b2 = try asm_mod.assembleOne("ldi s9, #0x0099");
    try executeBundle(testing.allocator, &state, b2.slice());

    try testing.expectEqual(@as(u32, 0x0012), state.s[2]);
    try testing.expectEqual(@as(u32, 0x0099), state.s[9]);
}

test "alu add: s7 = s2 + s9" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x100;
    state.s[9] = 0x200;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x00");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x300), state.s[7]);
}

test "alu sub: 0x300 - 0x100 = 0x200 (code 0x10)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x300;
    state.s[9] = 0x100;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x10");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x200), state.s[7]);
}

test "alu rsub: s9 - s2 = 0x100 (code 0x12)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x200;
    state.s[9] = 0x300;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x12");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x100), state.s[7]);
}

test "alu xor: 0xAAAA ^ 0x5555 = 0xFFFF (code 0x16)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0xAAAA;
    state.s[9] = 0x5555;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x16");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0xFFFF), state.s[7]);
}

test "alu clr: s7 = 0 (code 0x20)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0xDEAD;
    state.s[9] = 0xBEEF;
    state.s[7] = 0x1234;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x20");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0), state.s[7]);
}

test "alu movb: s7 = s9 (code 0x30)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0xDEAD;
    state.s[9] = 0x6789;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x30");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x6789), state.s[7]);
}

test "alu nadd: -a - b - 2 (code 0x14) wraps to 24 bits" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x100;
    state.s[9] = 0x200;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x14");
    try executeBundle(testing.allocator, &state, b.slice());
    // -0x100 - 0x200 - 2 = -0x302; wrapped to 24 bits = 0xFFFCFE.
    try testing.expectEqual(@as(u32, 0xFFFCFE), state.s[7]);
}

test "alu register 0 reads as zero (fact 70)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[0] = 0xDEAD; // ignored for both a and b slots
    state.s[9] = 0x100;

    // add: a (s0 -> 0) + b (s9) = 0x100.
    const b = try asm_mod.assembleOne("alu s7, s0, s9, #0x00");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x100), state.s[7]);
}

test "ldi sign-extends its 16-bit immediate" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const neg = try asm_mod.assembleOne("ldi s5, #-9");
    try executeBundle(testing.allocator, &state, neg.slice());
    try testing.expectEqual(@as(u32, 0xFFFFF7), state.s[5]);
    const pos = try asm_mod.assembleOne("ldi s5, #0x7FFF");
    try executeBundle(testing.allocator, &state, pos.slice());
    try testing.expectEqual(@as(u32, 0x7FFF), state.s[5]);
}

test "jmp mode 4 calls base + imm; a bare x00 control 5 returns past its delay bundles (fact 967)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    // q0 jmp mode 4 to 12; q1, q2 delay; q3 ldi s13 0xBAC; q4 halt.  q12: ldi s14, ctl 5, nops.
    var prog: [32]u32 = @splat(0);
    prog[0] = 0x4080000B | 12 << 5;
    prog[1] = 0x40000005;
    prog[2] = 0x40000005;
    const back = try asm_mod.assembleOne("ldi s13, #0xBAC");
    prog[3] = back.slice()[0];
    prog[4] = 0x00000017;
    prog[5] = 0x31308000;
    prog[6] = 0xA0000000;
    const mark = try asm_mod.assembleOne("ldi s14, #0xA40");
    prog[12] = mark.slice()[0];
    @memcpy(prog[13..20], &[_]u32{ 0, 0, 0, 5, 0, 0, 0 });
    prog[20] = 0x40000005;
    prog[21] = 0x40000005;
    _ = try runFrom(testing.allocator, &state, &prog, 0, 64);
    try testing.expectEqual(@as(u32, 0xA40), state.s[14]);
    try testing.expectEqual(@as(u32, 0xBAC), state.s[13]);
}

test "A25..A31 hold a write for one bundle, then read as A<k-8> | A24 (1907, kits 668, 673)" {
    for (25..32) |k| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.a[k - 8] = 0x801;
        state.a[24] = 0x840;
        state.s[5] = 5;
        const n: u32 = @intCast(k);
        const lda = 0x40000006 | n << 21 | 0x222 << 5;
        const stx = 0x4030000A | n << 11 | 5 << 16;
        try executeBundle(testing.allocator, &state, &.{lda});
        try executeBundle(testing.allocator, &state, &.{stx});
        try testing.expectEqual(@as(?u32, 5), state.readX(0x222));
        try executeBundle(testing.allocator, &state, &.{stx});
        try testing.expectEqual(@as(?u32, 5), state.readX(0x841));
        // Any bundle between the write and the read is enough to lose it.
        state.s[5] = 6;
        try executeBundle(testing.allocator, &state, &.{lda});
        try executeBundle(testing.allocator, &state, &.{0x40000005});
        try executeBundle(testing.allocator, &state, &.{stx});
        try testing.expectEqual(@as(?u32, 5), state.readX(0x222));
        try testing.expectEqual(@as(?u32, 6), state.readX(0x841));
    }
}

test "lda sets A1..A24, A16 included (fact 1202)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]u32{ 5, 15, 16, 20, 24 }) |n| {
        state.a[n] = 0x111;
        const w = 0x40000006 | n << 21 | 0x222 << 5;
        try executeBundle(testing.allocator, &state, &.{w});
        try testing.expectEqual(@as(u32, 0x222), state.a[n]);
    }
}

test "ptst tests an ALU word of two s against 0 (1939)" {
    for ([_]struct { w: u32, a: struct { u4, u32 }, b: struct { u4, u32 }, p: u4, want: u8 }{
        // b - a >= 0 (970), != 0 (1412), > 0 and == 0.
        .{ .w = 0x68F3A96D, .a = .{ 5, 0x300 }, .b = .{ 14, 0xE23 }, .p = 10, .want = 1 },
        .{ .w = 0x68F3A96D, .a = .{ 5, 0x300 }, .b = .{ 14, 4 }, .p = 10, .want = 0 },
        .{ .w = 0x7092196D, .a = .{ 3, 0x2B7D19 }, .b = .{ 2, 0xC1E54B }, .p = 12, .want = 1 },
        .{ .w = 0x68B9B16D, .a = .{ 6, 0x9D4683 }, .b = .{ 7, 0x0C5B6F }, .p = 10, .want = 1 },
        .{ .w = 0x5CCA916D, .a = .{ 2, 0xC1E54B }, .b = .{ 9, 0x46E9D3 }, .p = 7, .want = 0 },
        // The unsigned compare, and the and.
        .{ .w = 0x4CD8D1AD, .a = .{ 10, 0xA23 }, .b = .{ 11, 0xB23 }, .p = 3, .want = 1 },
        .{ .w = 0x4CD8D1AD, .a = .{ 10, 0xB2370F }, .b = .{ 11, 0x18C4E7 }, .p = 3, .want = 0 },
        .{ .w = 0x4DE5DBAD, .a = .{ 11, 0xB23 }, .b = .{ 12, 0xC23 }, .p = 3, .want = 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[c.p] = 1 - c.want;
        state.s[c.a[0]] = c.a[1];
        state.s[c.b[0]] = c.b[1];
        try executeBundle(testing.allocator, &state, &.{c.w});
        try testing.expectEqual(c.want, state.p[c.p]);
    }
}

test "jmp mode 12 falls through on p set (fact 974)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{0x658000cb});
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "ptst 7975016d tests s14 != 0 (981, 1939)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]u32{ 0xE23, 4, 0 }) |v| {
        state.s[14] = v;
        state.p[14] = 0;
        try executeBundle(testing.allocator, &state, &.{0x7975016d});
        try testing.expectEqual(@as(u8, @intFromBool(v != 0)), state.p[14]);
    }
}

test "jmp mode 22 jumps relative on p set (fact 982)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[10] = 1;
    try executeBundle(testing.allocator, &state, &.{0x6ac0080b});
    try testing.expectEqual(@as(?i32, 0x40), state.pending_jmp_offset);
    var off = State{};
    defer off.deinit(testing.allocator);
    try executeBundle(testing.allocator, &off, &.{0x6ac0080b});
    try testing.expectEqual(@as(?i32, null), off.pending_jmp_offset);
}

test "jmp mode 12 with p clear jumps W + imm after two slots (fact 1004)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{0x5980008b});
    try testing.expectEqual(@as(?i32, 4), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{0x5980008b});
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "a jmp mode 4 call lands at the arm's base + imm (1042, 1257)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.pushLink(0xCFE);
    state.pc = 0x2BC;
    state.call_base = 0x100;
    state.call4_base = 0x100;
    try executeBundle(testing.allocator, &state, &.{0x4083dc2b});
    try testing.expect(state.call_pending);
    try testing.expectEqual(@as(?i32, 0x100 + 0x1EE1 - 0x2BC), state.pending_jmp_offset);
}

fn returnsTo(state: *State) RunError!i64 {
    try returnToLink(state);
    return @as(i64, @intCast(state.pc)) + state.pending_jmp_offset.?;
}

test "a run's first return with no call goes where the last call's went, a second is refused (2157, 2204)" {
    var state = State{ .pc = 0x100 };
    defer state.deinit(testing.allocator);
    try testing.expectError(RunError.UnknownForm, returnToLink(&state));
    state.link_left = 0x166;
    try testing.expectEqual(0x166, try returnsTo(&state));
    try testing.expectError(RunError.UnknownForm, returnToLink(&state));
}

test "calls nest seven deep and return newest first (2205, kit 827)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..8) |k| try state.pushLink(k * 0x10);
    try testing.expectError(RunError.UnknownForm, state.pushLink(0x80));
    for (0..7) |k| try testing.expectEqual(@as(i64, @intCast((7 - k) * 0x10)), try returnsTo(&state));
}

test "a return beyond the calls goes to 0, and the next outermost call is lost (2213, kit 843)" {
    var state = State{ .pc = 0x100 };
    defer state.deinit(testing.allocator);
    // Two calls and three returns, over and over, as the rows ran.
    for ([_]i64{ 0x10, 0, 0 }) |outer| {
        for ([_]usize{ 0x10, 0x20 }) |q| try state.pushLink(q);
        try testing.expectEqual(0x20, try returnsTo(&state));
        try testing.expectEqual(outer, try returnsTo(&state));
        if (outer != 0) try testing.expectEqual(0, try returnsTo(&state));
    }
    // One further down is entry 7, which nothing here wrote.
    try testing.expectError(RunError.UnknownForm, returnToLink(&state));
    state.links[7] = 0x166;
    try testing.expectEqual(0x166, try returnsTo(&state));
}

test "a low5 0x08 word outside h[31:30] = 00 is not a br" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0xC0400669}));
}

test "ptst 549a096d is p5 <- s1 != s3 (549a096d, 1412, 1420, mk194, mk211)" {
    const cases = [_][3]u32{
        .{ 0x64, 0x323, 1 }, .{ 0, 0x323, 1 },       .{ 0xFFFFFB, 0x323, 1 }, // kit 194, s3 its seed
        .{ 0x64, 0x64, 0 },  .{ 0x64, 0x63, 1 },     .{ 0x64, 0x65, 1 },
        .{ 0x64, 0x100, 1 }, .{ 0x64, 0xFFFF9C, 1 }, .{ 0xFFFF9C, 0x64, 1 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.s[3] = c[1];
        try executeBundle(testing.allocator, &state, &.{0x549A096D});
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[5]);
    }
}

test "alu sub saturates on signed overflow, add wraps (1209)" {
    const cases = [_]struct { w: u32, a: u32, b: u32, want: u32 }{
        .{ .w = 0x7400e205, .a = 0x800000, .b = 1, .want = 0x800000 },
        .{ .w = 0x7400e205, .a = 0xC7868C, .b = 0x7FFFFF, .want = 0x800000 },
        .{ .w = 0x7400e205, .a = 0, .b = 0x800000, .want = 0x7FFFFF },
        .{ .w = 0x7400e205, .a = 0x7FFFFF, .b = 0xFFFFFF, .want = 0x7FFFFF },
        .{ .w = 0x7400e205, .a = 5, .b = 7, .want = 0xFFFFFE },
        .{ .w = 0x7400e1c5, .a = 0x7FFFFF, .b = 1, .want = 0x800000 },
        .{ .w = 0x7400e1c5, .a = 0x800000, .b = 0xFFFFFF, .want = 0x7FFFFF },
        .{ .w = 0x7480e205, .a = 0xC7868C, .b = 0x800001, .want = 0x7FFFFF },
        .{ .w = 0x7680e205, .a = 0xC7868C, .b = 0x800001, .want = 0x800000 },
    };
    for (cases) |c| {
        var st = State{};
        defer st.deinit(testing.allocator);
        // a = s<[14:11]>, b = s<[29:26]>
        st.s[(c.w >> 11) & 0xF] = c.a;
        st.s[(c.w >> 26) & 0xF] = c.b;
        try executeBundle(testing.allocator, &st, &.{c.w});
        try testing.expectEqual(c.want, st.s[(c.w >> 15) & 0xF]);
    }
}

test "on_sat reports the bundle whose alu sub saturated (1209)" {
    const Ctx = struct {
        var hits: [4]usize = undefined;
        var n: usize = 0;
        fn f(_: *anyopaque, pc: usize, _: []const u32) void {
            hits[n] = pc;
            n += 1;
        }
    };
    Ctx.n = 0;
    var st = State{};
    defer st.deinit(testing.allocator);
    var dummy: u8 = 0;
    st.on_sat = .{ .ctx = &dummy, .f = Ctx.f };
    st.s[12] = 0x800000;
    st.s[13] = 1;
    // 0x800000 - 1 saturates at q 0 and again at q 1 (a s12, b s13 -> s1).
    const prog = [_]u32{ 0x7400e205, 0x7400e205, 0x00000017, 0x31308000, 0xA0000000 };
    _ = try runFrom(testing.allocator, &st, &prog, 0, 8);
    try testing.expectEqual(@as(usize, 2), Ctx.n);
    try testing.expectEqual(@as(usize, 0), Ctx.hits[0]);
}

test "rop's R is 16 bits: 408600c7 R2 <- -e6 (kit 660)" {
    var state = State{};
    defer state.deinit(std.testing.allocator);
    state.e[6] = 0x1060;
    try execRop(std.testing.allocator, &state, 0x408600C7);
    try std.testing.expectEqual(@as(u32, 0xEFA0), state.r[2]);
}

test "jump modes 8 to 11 are 0 to 3 with the halt deadline armed (2203, kits 824, 825)" {
    for (0..4) |m| for ([_]bool{ false, true }) |p| {
        const plain = jumpMode(@intCast(m), p).?;
        try testing.expectEqual(Jump{ .taken = plain.taken, .arms = true }, jumpMode(@intCast(m + 8), p).?);
    };
}
