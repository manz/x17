//! One-syllable forms: ldi, lde, rop, rli, stx, ldy, jmp, br, ptst, plog, stk and their neighbours.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const aguXrEval = agu_zig.aguXrEval;

const alu_zig = @import("alu.zig");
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

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;
const streamMove = stream_zig.streamMove;
const streamVlc = stream_zig.streamVlc;

/// class-0A z move (fact 889): R<[25:22]> <- z and s<[29:26]> <- sx16(z); [21:5] and [31]
/// inert in the one word flipped (par's [21:20] = 11 and ldy's [9] keep their forms); reads
/// do not consume z.
pub fn execZmv(state: *State, head: u32) RunError!void {
    const dest_r: u32 = (head >> 22) & 0xF;
    const dest_s: u32 = (head >> 26) & 0xF;
    if (dest_r != 0) state.r[dest_r] = state.z & 0xFFFF;
    if (dest_s != 0) state.s[dest_s] = sx16To24(state.z & 0xFFFF);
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
    // The X store through A0 lands at the previous bundle's immediate or result (649): refused.
    // Through A31 as execStx (1201, 649).
    const xa: u32 = (head >> 11) & 0x1F;
    if (xa == 0) return RunError.UnknownForm;
    state.putX(gpa, try stxAddr(state, xa), xv) catch return RunError.OutOfMemory;
    if ((head >> 9) & 1 == 0) return;
    if (k < 16) return RunError.UnknownForm;
    const yv: u32 = (state.getY(try yAddrE(state, (head >> 5) & 0xF)) orelse 0) & 0xFFFF;
    state.s[k - 16] = yv;
    if (dest_r != 0) state.r[dest_r] = yv;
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
    // An open link is replaced.
    if (mode == 4) {
        if (state.call_pending) return RunError.UnknownForm;
        const target: usize = state.call4_base + off_bits;
        state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
        state.call_pending = true;
        state.call_pending_moves = true;
        return;
    }
    // p<{[29], [28:26]}> (fact 218).
    const pred_idx: u32 = (head >> 26) & 0xF;
    const p_val: u32 = state.p[pred_idx];
    // 972: mode 15 falls through on p clear; 974: mode 12 on p set.  Taken, they land at
    // neither W + imm nor base + imm (974); 983: a taken 15 runs its two slots, then wedges.
    // 1004: in a longer run, a taken mode 12 runs its two slots and lands at W + imm.  974's frame
    // (0x658000CB, imm 6) landed elsewhere when taken; the longer run is taken as the rule.
    // 1247: mode 15 is mode 12's jump on p set: taken, it runs its two slots and lands at
    // q + imm (s14 counted the slots, then the store at q + 6 landed), and both arm the halt
    // deadline when taken: a halt soon after yields (0x04C00000), a long sled parks.  Not
    // taken, neither arms (mode 15 on p clear completed).
    if (mode == 15 or mode == 12) {
        const t = if (mode == 15) p_val != 0 else p_val == 0;
        if (t) {
            state.pending_jmp_offset = off_signed;
            state.arm_now = true;
        }
        return;
    }
    // 1248: modes 5, 6, 7 return like x00 control 5 (911), whatever p holds (p5 clear and set):
    // back past a mode-4 call's two delay slots, emptying the link.  A return with no link open
    // is unmeasured on this form: refused.
    if (mode >= 5 and mode <= 7) {
        const back = state.link orelse return RunError.UnknownForm;
        state.pending_jmp_offset = @as(i32, @intCast(back)) - @as(i32, @intCast(state.pc));
        state.link = null;
        state.call_pending_moves = true;
        return;
    }
    // 1248: mode 14 jumps on p set; on p clear it falls through and arms the halt deadline (it
    // parked 0x18 on, as 8 / 10 / 13 did).
    if (mode == 14) {
        if (p_val != 0) state.pending_jmp_offset = off_signed else state.arm_now = true;
        return;
    }
    const taken: bool = switch (mode) {
        // 1248: 17 always jumps to q + imm; 19 and 23 jump on p set (p clear falls through).
        17 => true,
        19, 23 => p_val != 0,
        1 => true,
        2 => p_val == 0,
        // 982: mode 22 is mode 3's relative jump on p set, two slots.
        3, 22 => p_val != 0,
        else => return RunError.UnknownForm,
    };
    if (taken) state.pending_jmp_offset = off_signed;
}

pub fn execAlu(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // dest s[18:15], a s[14:11], b s[29:26], op [10:5], m [25:23], # [22:19].
    const dest: u32 = (head >> 15) & 0xF;
    const a_f: u32 = (head >> 11) & 0xF;
    const b_f: u32 = (head >> 26) & 0xF;

    // 1329 (provisional): op 0x22 at m 2 into s0, 783's stream-control op, waits like a starved
    // read (784) when the stream is on with no unread bits: a configure run (no packet queued)
    // ends there, as silicon's did, writing nothing after it.  With the stream off it changes
    // nothing (mk93).  With bits queued it runs as an alu into s0.
    if (dest == 0 and (head >> 5) & 0x3F == 0x22 and (head >> 23) & 7 == 2 and state.stream_on and
        state.stream_bit >= state.stream.items.len * 8)
    {
        state.stream_starved = true;
        return;
    }

    // 1729 (kit 585): op 0x20 at m 0 is a stream read: s<dest> <- the next #[22:19] + 1 bits, right- aligned
    // (40098405 2, 400a8405 2, 402a8405 6, 40198405 4 bits).  With the stream off it is the alu's 0.
    if (dest != 0 and head & 0x7F807FFF == 0x40000405 and state.stream_on) {
        state.s[dest] = streamBits(state, ((head >> 19) & 0xF) + 1) orelse return;
        return;
    }

    if (state.stream_on and streamMove(state, head)) return;

    // 1727, 1828 (kit 622): op 0x22 at m 1, # 3 is the variable-length decode, s<dest> <- one symbol by
    // the table at X:[s<a>].  With s0 on either side it is unmeasured.
    if (head & 0x7FF807FF == 0x40980445 and state.stream_on) {
        if (dest == 0 or a_f == 0) return RunError.UnknownForm;
        state.s[dest] = streamVlc(state, state.s[a_f]) orelse return;
        return;
    }

    // fact 70: source 0 reads zero.
    const a_val: u32 = if (a_f == 0) 0 else state.s[a_f];
    const b_val: u32 = if (b_f == 0) 0 else state.s[b_f];

    const result = (try aluWordOv(head, sx24(a_val), sx24(b_val), true)) orelse return RunError.UnknownForm;
    // The plain form refuses exactly the overflows the alu saturates.
    if (state.on_sat != null) {
        _ = aluWord(head, sx24(a_val), sx24(b_val)) catch {
            state.sat_now = true;
        };
    }
    state.s[dest] = result;
}

pub fn execPtst(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // 1295: 5d5e016d (row 010, h[18:15] = 12) left p7 = 0 in every kit: s8 = 0 / 1 / 2, s4 and s12
    // odd or even (mk51, mk52); 824's "x even" does not hold for it.  Only that word.
    if (head == 0x5D5E016D) {
        state.p[7] = 0;
        return;
    }
    // 1586 (kits 433, 441, 442), 1739 (kit 575, ck147): rel 10 is p <- (s<h[22:19]> != 0).  5d1d016d reads s3
    // (zeroing it alone cleared p7), 450d016d s1 (0 for an unsigned codebook); 981's 7975016d reads s14 by
    // the same field and was always set. 1779 (ck161): 490d016d reads s1 by it, the overflow flag that sends
    // the filter's set-up round again: clear on the route, so silicon goes on at 00000018 e0540003 ...
    if (head == 0x5D1D016D or head == 0x450D016D or head == 0x490D016D) {
        state.p[(head >> 26) & 0xF] = @intFromBool(state.s[(head >> 19) & 0xF] & M24 != 0);
        return;
    }
    // 1412 (mk194), 1420 (mk209 - mk211): 549a096d is p5 <- (s1 != s3), not a compare with s0: s3 0x64
    // against s1 0x64 left p5 0, 0x63 / 0x65 / 0x100 / -0x64 set it, and s1 -0x64 against 0x64 set it (kit
    // 194's p5 1 had s3 at its seed).  p5 clear or set before. 1799 (1064, ck167): 449a416d is p1 <- (s8 !=
    // s3) by the same fields: 1064's frames had them apart, and the transform's every second pass has them
    // equal.  Only those words.
    if (head == 0x549A096D or head == 0x449A416D) {
        state.p[(head >> 26) & 0xF] = @intFromBool((state.s[(head >> 11) & 0xF] ^ state.s[(head >> 19) & 0xF]) & M24 != 0);
        return;
    }
    // 1783 (kits 609, 610): 60b5396d is p8 <- (s7 != s6) over all 24 bits, row 001's operands as 1412's
    // 549a096d: the fill element's "count == 15".  Only that word.
    if (head == 0x60B5396D) {
        state.p[8] = @intFromBool((state.s[7] ^ state.s[6]) & M24 != 0);
        return;
    }
    // 1717 (kit 577): 4891216d is p2 <- (s4 > s2) and 54a1516d p5 <- (s10 > s4), signed 24: rel 2 with 1709's
    // index for the second operand, read as b < a.  Only those words.
    if (head == 0x4891216D or head == 0x54A1516D) {
        const b_i: u32 = ((head >> 21) & 3) * 4 + ((head >> 19) & 3);
        state.p[(head >> 26) & 0xF] = @intFromBool(sx24(state.s[(head >> 11) & 0xF]) > sx24(state.s[b_i]));
        return;
    }
    // 1709 (kits 568, 570): 44a2896d is p1 <- (s1 == s4), 5492896d p5 <- (s1 == s2): rel 5 against s<4 * c +
    // h[20:19]>, the index 1412's s3 fits.  Only those words.
    if (head == 0x44A2896D or head == 0x5492896D) {
        const b_i: u32 = ((head >> 21) & 3) * 4 + ((head >> 19) & 3);
        state.p[(head >> 26) & 0xF] = @intFromBool((state.s[1] ^ state.s[b_i]) & M24 == 0);
        return;
    }
    const p_dest: u32 = (head >> 26) & 0xF;
    const cond: u32 = (head >> 21) & 0x1F;
    const a_s: u32 = (head >> 11) & 0xF;
    const a_val: u32 = state.s[a_s] & M24;
    const op: u32 = (head >> 5) & 0x3F;
    if (op == 0x1E) {
        // 632, 633: p <- (a & b) != 0, measured only with h[18:15] = 10 and c 14 (b = s10) or
        // 15 (b = s12); the b index rule is OPEN.
        const b_s: u32 = switch (cond) {
            14 => 10,
            15 => 12,
            else => return RunError.UnknownForm,
        };
        if ((head >> 15) & 0xF != 10) return RunError.UnknownForm;
        if (p_dest != 0) state.p[p_dest] = @intFromBool(a_val & state.s[b_s] & M24 != 0);
        return;
    }
    // 24-bit signed: sign bit is bit 23.
    const signed: i32 = if (a_val & 0x800000 != 0)
        @as(i32, @bitCast(a_val | 0xFF000000))
    else
        @as(i32, @bitCast(a_val));
    // fact 376/377: row c[4:2], b = s<4 * c[1:0]> (s0, s4, s8, s12).  Silicon probe 2026-11-06: c1 is a <=
    // -s4 (7 of 7 rows), not a < 0.  own-ptst-eq is c7 = row 001 (a >= b, b = s12); row 111 is b == 0 per the
    // 377 sweep fit. 1745 (ck150): b is s<h[22:19]>, c[1:0] being its high half: 491b816d tests s3.
    const b_s: u32 = (head >> 19) & 0xF;
    const b_raw: u32 = state.s[b_s] & M24;
    const b: i32 = if (b_raw & 0x800000 != 0) @as(i32, @bitCast(b_raw | 0xFF000000)) else @as(i32, @bitCast(b_raw));
    // h[18:15] picks the relation between the row's two operands, 0 keeping the row's own
    // (823): row 010 compares (b, 0), row 101 (a, b).  Measured on those two rows only.
    const rel: u32 = (head >> 15) & 0xF;
    if (rel != 0) {
        // 12 tests b's bit 0 (824), measured on row 010 only.
        if (rel == 12 and cond >> 2 != 2) return RunError.UnknownForm;
        // 970: row 001 under rel 7 read true for (a, b) = (0x100, 0x200), (0x200, 0x200),
        // (0x300, 0x200), (-0x100, 0x100): every b positive, so (b, 0) as row 010 fits; a
        // negative b there is unmeasured.
        if (cond >> 2 == 1 and rel == 7) {
            if (b < 0) return RunError.UnknownForm;
            if (p_dest != 0) state.p[p_dest] = 1;
            return;
        }
        // 981: row 010 under rel 10 set p for b = 0x0C23, -5 and 0, whatever p held (7975016d,
        // a = s0, b = s12): not ptstRel's b != 0.
        if (cond >> 2 == 2 and rel == 10) {
            if (p_dest != 0) state.p[p_dest] = 1;
            return;
        }
        const xy: [2]i32 = switch (cond >> 2) {
            2 => .{ b, 0 },
            5 => .{ signed, b },
            else => return RunError.UnknownForm,
        };
        const r = ptstRel(rel, xy[0], xy[1]);
        if (p_dest != 0) state.p[p_dest] = @intFromBool(r);
        return;
    }
    const t: bool = switch (@as(u3, @intCast(cond >> 2))) {
        0 => signed <= -b,
        1 => signed >= b,
        2 => b <= 0,
        3 => b < 0,
        4 => b <= 1,
        5 => signed <= b,
        6 => b >= 0,
        7 => b == 0,
    };
    const v: u8 = @intFromBool(t);
    if (p_dest != 0) state.p[p_dest] = v;
}

fn ptstRel(rel: u32, x: i32, y: i32) bool {
    if (rel == 15) return true;
    if (rel == 13 or rel == 14) return x >= y;
    if (rel == 12) return x & 1 == 0;
    return switch (rel % 6) {
        0 => x <= y,
        1 => x >= y,
        2 => x < y,
        3 => x > y,
        4 => x != y,
        else => x == y,
    };
}

pub fn execPlog(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest: u32 = (head >> 11) & 0xF;
    const a: u32 = (head >> 21) & 0xF;
    // p<{[29], [28:26]}> (fact 220).
    const b: u32 = (head >> 26) & 0xF;
    const fn_op: u32 = (head >> 15) & 0xF;
    const av: u8 = state.p[a];
    const bv: u8 = state.p[b];
    const v: u8 = switch (fn_op) {
        0 => bv,
        1 => if (av == bv) 1 else 0,
        2 => av ^ bv,
        3 => av & bv,
        4 => av | bv,
        5 => (~(av & bv)) & 1,
        6 => (~(av | bv)) & 1,
        7 => (~bv) & 1,
        8 => av,
        9 => 0,
        else => 1,
    };
    if (dest != 0) state.p[dest] = v;
}

/// dld, low5 0x09 with [31] = 0 (fact 524): s<[25:22]> <- X:[A<[19:15]>] when [20] = 1;
/// s<[29:26]> <- sx16 Y:[e<[8:5]>] when [13] = 1 (as ldy, 54), and e<[12:9]> <- the raw word
/// (854).  Refused: [30] = 0 (wedges, 54,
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
        xv = (state.readX(state.readA((head >> 15) & 0x1F)) orelse 0) & M24;
    }
    var yv: u32 = 0;
    var yraw: u32 = 0;
    const ed: u32 = (head >> 9) & 0xF;
    // 900: with [13] = 1 the Y half reads even with s0 as its s destination, for e<[12:9]>.
    const y_on = (head >> 13) & 1 == 1 and (yd != 0 or ed != 0);
    if (yd != 0 and !y_on) return RunError.UnknownForm;
    if (y_on) {
        yraw = (state.getY(try yAddrE(state, (head >> 5) & 0xF)) orelse 0) & 0xFFFF;
        yv = sx16To24(yraw);
    }
    state.s[xd] = xv;
    state.s[yd] = yv;
    // 854: the Y word also lands raw in e<[12:9]> (524's "inert" field).
    if (y_on and ed != 0) state.e[ed] = yraw;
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
    const raw: u32 = (state.getY(addr) orelse 0) & 0xFFFF;
    // Sign-extends the 16-bit word (fact 409, own-ldysx).
    state.s[dest_s] = sx16To24(raw);
    if (dest_r != 0) state.r[dest_r] = raw;
    // 1240: ldy sets yd to the word it read (0x5A5A, 0x0F0F, 0x7FFF, read back by the paint).
    state.yd = raw;
}

pub fn execStx(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const a_idx: u32 = (head >> 11) & 0x1F;
    const src_s: u32 = (head >> 16) & 0xF;
    // Through A0 the store lands at the previous bundle's immediate or result (649): refused.
    // Through A31 it lands at an x03.agu pin (1201) and at X:0 after lda A31 (649); A31 set
    // any other way stays refused.
    if (a_idx == 0) return RunError.UnknownForm;
    const addr: u32 = try stxAddr(state, a_idx);
    try state.putX(gpa, addr, try stxValue(state, src_s));
}

/// The X address an stx through A<k> stores at: A<k>, or for A31 its x03.agu pin (1201), X:0
/// after lda A31 (649), refused when anything else set it.
fn stxAddr(state: *const State, k: u32) RunError!u32 {
    if (k != 31) return state.readA(k);
    return switch (state.a31_by) {
        .agu => state.readA(31),
        .lda => 0,
        .other => RunError.UnknownForm,
    };
}

/// The value an stx or x02 store writes from s<src>: s0 stores the last X word read's bits 15:0
/// << 8, not 0 (709: 0x011100 after reading 0x111; 1175, 1176), and 0 when the bundle before
/// read X (1175, x03.tap0 included: 709's 0x022200 was the latch a previous run left).
pub fn stxValue(state: *State, src: u32) RunError!u32 {
    const after_store = state.x_store_last;
    state.x_store_now = true;
    if (src != 0) return state.s[src] & M24;
    // 1205: right after an x02.vs store of s5 (latch 0xABC) it stores 0x000ABC, not 0x0ABC00
    // (one point): refused.
    if (after_store) return RunError.UnknownForm;
    if (state.x_read_last) return 0;
    // 1205: right after rimm R5, #0x1234 it stores 0x003400 (one point; the slice, and the value
    // after lde / ldi, OPEN): refused.
    if (state.head_imm_last) return RunError.UnknownForm;
    return (state.xd & 0xFFFF) << 8;
}

/// low5 0x08, [31:29] = 010, op[10:5] = 0x30 + k (fact 61, 101):
/// Y:[e<k>] <- s<[25:22]>.
pub fn execStk(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const v: u32 = state.s[(head >> 22) & 0xF] & 0xFFFF;
    state.putY(gpa, try yAddrE(state, (head >> 5) & 0xF), v) catch return RunError.OutOfMemory;
}

/// 0x0B with head[31:30] = 10 (fact 258, 259, 324): v = Y:[e<[8:5]>]; s<[29:26]> ([29] = bit 3,
/// so classes 100 and 101 are one op), R<[25:22]> <- v, A<[18:15]> <- v when [14:13] = 01, else
/// yd, only while [19] = 0 (862); e<[12:9]> <- v raw, s sign-extended (861).  [20] = 0 wedges
/// (258).  How the
/// 16-bit value widens into a 24-bit A is unmeasured: refused when its bit 15 is set.
pub fn execAset0b(state: *State, head: u32) RunError!void {
    if ((head >> 20) & 1 == 0) return RunError.UnknownForm;
    const v: u32 = (state.getY(try yAddrE(state, (head >> 5) & 0xF)) orelse 0) & 0xFFFF;
    const dest_s: u32 = (head >> 26) & 0xF;
    const dest_r: u32 = (head >> 22) & 0xF;
    const dest_a: u32 = (head >> 15) & 0xF;
    const a_val: u32 = if ((head >> 13) & 3 == 1) v else state.yd & 0xFFFF;
    // 862: [19] = 1 turns the A write off.
    const a_on = (head >> 19) & 1 == 0;
    // 1244: a word with bit 15 set lands raw (Y = 0x8123 gave A13 = 0x8123).
    // 861: s takes the word sign-extended, and e<[12:9]> the raw word (dld's pair, 854).
    if (dest_s != 0) state.s[dest_s] = sx16To24(v);
    if (dest_r != 0) state.r[dest_r] = v;
    if (a_on and dest_a != 0) state.setA(dest_a, a_val);
    const dest_e: u32 = (head >> 9) & 0xF;
    if (dest_e != 0) state.e[dest_e] = v;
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
        state.r[dest] = aguXrEval(fn_op, x, r);
        return;
    }
    if (slot == 0) return;
    const rs: i64 = sx16(r);
    const as: i64 = sx16(x);
    const t: bool = switch (fn_op) {
        22 => rs > 0,
        23 => rs >= 0,
        24 => rs <= 0,
        25 => rs < 0,
        26 => rs != 0,
        27 => rs == 0,
        28 => rs < as,
        29 => rs >= as,
        30 => rs != as,
        31 => rs == as,
        // 1230: fn 16 tests the bit 1225's x >> 1 shifts out; fns 0-21 otherwise test
        // agu_xr's result > 0 (signed 16).
        16 => x & 1 == 0,
        0...15, 17...21 => sx16(aguXrEval(fn_op, x, r)) > 0,
        else => return RunError.UnknownForm,
    };
    state.p[slot] = @intFromBool(t);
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
        const dest: u32 = (head >> 21) & 0x1F;
        state.setA(dest, imm);
        // 649: after lda A31 an stx through A31 lands at X:0 (whether lda sets A31 is OPEN).
        if (dest == 31) state.a31_by = .lda;
        return;
    }
    // 882: class 011 (k = 8..15 under h[31:30] = 01) writes A<[25:21]> as well; the other
    // classes with h[29] = 1 (lde.arm, 111) are unmeasured and keep the e write alone.
    const a_idx: u32 = (head >> 21) & 0x1F;
    if (head >> 29 == 0b011 and a_idx != 0) state.setA(a_idx, imm);
    state.e[k] = imm;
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
    if (dest_s != 0) state.s[dest_s] = if (pass) sx16To24(v) else v;
    if (dest_r != 0) state.r[dest_r] = v;
    // 1136: h[12:9] is an e destination (402c44c7: e2 <- e6 + R2 through AGU10 fn 6);
    // measured on that word only, with the s and R dests 0.
    const dest_e: u32 = (head >> 9) & 0xF;
    if (dest_e != 0) state.e[dest_e] = v & 0xFFFF;
}

pub fn execRli(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest_r: u32 = (head >> 27) & 0xF;
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    if (dest_r != 0) state.r[dest_r] = imm;
    if (dest_s != 0) state.s[dest_s] = imm;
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
    state.s[s_idx] = if (k == 0 or k == 7) 0 else sx16To24(imm);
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

test "a call and its return move A26..A30: a read before a rewrite refuses, A25 survives (fact 1202)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[25] = 0x301;
    state.a[27] = 0x302;
    state.s[5] = 5;
    // q0 call to 12, q1, q2 delay; back at q3: stx through A25, then through A27.  q12 returns.
    var prog: [32]u32 = @splat(0);
    prog[0] = 0x4080000B | 12 << 5;
    prog[1] = 0x40000005;
    prog[2] = 0x40000005;
    prog[3] = 0x4030000A | 25 << 11 | 5 << 16; // stx A25, s5
    prog[4] = 0x4030000A | 27 << 11 | 5 << 16; // stx A27, s5
    @memcpy(prog[12..19], &[_]u32{ 0, 0, 0, 5, 0, 0, 0 });
    prog[19] = 0x40000005;
    prog[20] = 0x40000005;
    try testing.expectError(RunError.UndefinedA, runFrom(testing.allocator, &state, &prog, 0, 64));
    try testing.expectEqual(@as(usize, 4), state.pc);
    try testing.expectEqual(@as(?u32, 5), state.readX(0x301));
    // A rewrite after the return makes A27 a plain register again.
    const agu = try asm_mod.assembleOne("x03.agu A27, A0, #0x302, #0, A0");
    try executeBundle(testing.allocator, &state, agu.slice());
    try executeBundle(testing.allocator, &state, &.{prog[4]});
    try testing.expectEqual(@as(?u32, 5), state.readX(0x302));
}

test "stx through A31 lands at an x03.agu pin (1201), at X:0 after lda (649), else refuses" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x5A1F;
    const stx31: u32 = 0x4030000A | 31 << 11 | 1 << 16;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{stx31}));
    const agu = try asm_mod.assembleOne("x03.agu A31, A0, #0x31F, #0, A0");
    try executeBundle(testing.allocator, &state, agu.slice());
    try executeBundle(testing.allocator, &state, &.{stx31});
    try testing.expectEqual(@as(?u32, 0x5A1F), state.readX(0x31F));
    try executeBundle(testing.allocator, &state, &.{0x40000006 | 31 << 21 | 0x25F << 5}); // lda A31, #0x25F
    state.s[1] = 0x1234;
    try executeBundle(testing.allocator, &state, &.{stx31});
    try testing.expectEqual(@as(?u32, 0x1234), state.readX(0));
}

test "lda sets A1..A30, A16 included (fact 1202)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]u32{ 5, 15, 16, 20, 26, 30 }) |n| {
        state.a[n] = 0x111;
        const w = 0x40000006 | n << 21 | 0x222 << 5;
        try executeBundle(testing.allocator, &state, &.{w});
        try testing.expectEqual(@as(u32, 0x222), state.a[n]);
    }
}

test "ptst row 001 rel 7 reads true for a positive b (fact 970)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x300;
    state.s[12] = 0x200;
    try executeBundle(testing.allocator, &state, &.{0x68f3a96d});
    try testing.expectEqual(@as(u8, 1), state.p[10]);
}

test "jmp mode 12 falls through on p set (fact 974)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{0x658000cb});
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "ptst row 010 rel 10 sets p (fact 981)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]u32{ 0xC23, 0xFFFFFB, 0 }) |v| {
        state.s[12] = v;
        state.p[14] = 0;
        try executeBundle(testing.allocator, &state, &.{0x7975016d});
        try testing.expectEqual(@as(u8, 1), state.p[14]);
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

test "a jmp mode 4 call lands at the arm's base + imm and replaces an open link (1042, 1257)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.link = 0xCFE;
    state.pc = 0x2BC;
    state.call_base = 0x100;
    state.call4_base = 0x100;
    try executeBundle(testing.allocator, &state, &.{0x4083dc2b});
    try testing.expect(state.call_pending);
    try testing.expectEqual(@as(?i32, 0x100 + 0x1EE1 - 0x2BC), state.pending_jmp_offset);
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
