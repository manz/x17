//! Low5 0x10: bcc, ystm, agu10r, ldi2, ealu and the X / Y pairs.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const agu10bEval = agu_zig.agu10bEval;
const agu10IEval = agu_zig.agu10IEval;

const slot_zig = @import("alu_slot.zig");
const sReg = slot_zig.sReg;
const slotAluOn = slot_zig.slotAluOn;
const headAlu = slot_zig.headAlu;
const headFlag = slot_zig.headFlag;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;
const shiftM2 = alu_zig.shiftM2;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const bits = num_zig.bits;
const sx24 = num_zig.sx24;

const returnToLink = @import("scalar.zig").returnToLink;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

/// ystm, low5 0x10 with a class-010 second (fact 109, 110): Y:[e<head[8:5]>]
/// <- s<S[15:12]> when S[17:16] = 11; v = head[26] = 1: AGU10[head[20:17]](x =
/// e<head[8:5]>, y = R<head[16:13]>, i = {S[11:0], head[31:28]}), else yd;
/// e<head[12:9]> and R<S[28:25]> <- v.  S[18] = 0 arms the halt deadline (kits 650, 651).
pub fn execYstm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    // 1872: four stores, about 20 bundles, still run after it; what it writes is INFERRED to be the same.
    if ((sw >> 18) & 1 == 0) {
        if ((sw >> 19) & 1 == 0) return RunError.UnknownForm;
        state.arm_now = true;
    }
    const x: u32 = state.e[(h >> 5) & 0xF];
    const y: u32 = state.r[(h >> 13) & 0xF];
    // h[26] = 0 (514): s[17:16] = 10 reads Y:[e<h[8:5]>] fresh (and latches it); s[17] = 0
    // gives the stale latch.  h[26] = 1 with the store on: s[20] = 0 is AGU10B, 1 AGU10.
    const store_on = (sw >> 16) & 3 == 3;
    const i: u32 = ((sw & 0xFFF) << 4) | (h >> 28);
    // 2010 (kits 657, 672, 687, 688; replaces 868 and 1945): with the store on and h[27:26] = 0, e<h[12:9]> takes fn
    // h[20:17] of x, R<h[16:13]> and i: AGU10 with S[20], else AGU10B, 8, 10 and 11 naming i in both.  h[27] = 1 (a Y
    // word) and the R / A / e side slots (S[28:25], h[24:21], S[24:21]) are OPEN there.
    if (store_on and (h >> 26) & 3 == 0) {
        const fn_op = bits(h, 20, 17);
        const by_i = fn_op == 8 or fn_op == 10 or fn_op == 11;
        const v: u32 = if (by_i or (sw >> 20) & 1 == 1) try agu10IEval(fn_op, x, y, i) else agu10bEval(fn_op, x, y);
        if ((sw >> 21) & 0xFF != 0 or (h >> 21) & 0xF != 0) return RunError.UnknownForm;
        state.putY(gpa, x, try yData(state, (sw >> 12) & 0xF, state.s[(sw >> 12) & 0xF] & M24)) catch return RunError.OutOfMemory;
        if ((h >> 9) & 0xF != 0) state.e[(h >> 9) & 0xF] = v;
        return;
    }
    const v: u32 = if ((h >> 26) & 1 == 0) blk0: {
        if ((sw >> 16) & 3 == 2) {
            state.yd = (state.getY(x) orelse 0) & M24;
        }
        break :blk0 state.yd;
    } else if (store_on and (sw >> 20) & 1 == 0) agu10bEval((h >> 17) & 0xF, x, y) else blk: {
        break :blk switch ((h >> 17) & 0xF) {
            8 => i & 0xFFFF,
            10 => (y +% i) & 0xFFFF,
            11 => (y -% i) & 0xFFFF,
            else => |f| try agu10Eval(f, x, y),
        };
    };
    // 890: with h[26] = 0 and the store off, a fresh read with AGU10 fn h[20:17] 10 / 11 makes f = y + i / y
    // - i.  1525 (mk365, mk375, mk369): f goes to the side slot e<S[24:21]> when it is set, e<h[12:9]> then
    // taking the Y word (1360: 28f64690 46860000, e4 <- R2 - 2, e3 <- the word; 1376: a0142010 40440274, e2
    // <- R1 + 0x274A), else to e<h[12:9]> (890; 30179270 58160000: e9 <- R12 - 3, e3 kept; 30162670 54160000
    // e3 <- R1 - 3).  R<S[28:25]> takes the word. Other fns keep the Y word (OPEN).
    const fn_f = (h >> 17) & 0xF;
    // 1959 (kit 687): fn 1 is y, the other fns INFERRED.
    const fn_read = (h >> 26) & 1 == 0 and !store_on;
    const f_val: u32 = if (!fn_read) 0 else switch (fn_f) {
        10 => (y +% i) & 0xFFFF,
        11 => (y -% i) & 0xFFFF,
        else => try agu10Eval(fn_f, x, y),
    };
    const side: u32 = (sw >> 21) & 0xF;
    const e_val: u32 = if (fn_read and side == 0) f_val else v;
    // the fresh read only runs with the store off, so the order cannot show
    if (store_on) {
        state.putY(gpa, x, try yData(state, (sw >> 12) & 0xF, state.s[(sw >> 12) & 0xF] & M24)) catch return RunError.OutOfMemory;
    }
    if ((h >> 9) & 0xF != 0) state.e[(h >> 9) & 0xF] = e_val;
    if (fn_read and side != 0) state.e[side] = f_val;
    if ((sw >> 25) & 0xF != 0) state.r[(sw >> 25) & 0xF] = v;
    // 897: A<h[25:21]> mirrors the e write (A1 = e4 measured), as lde's A slot (882).  1506 (mk360): on 890's
    // fn 10 read it takes the Y word instead, as R<S[28:25]> does (4154a670 48160000: A10 = R4 = the word, e3
    // <- y + i, under two seed sets and any p).
    const dest_a: u32 = (h >> 21) & 0x1F;
    if (dest_a == 31) return RunError.UnknownForm;
    // 1959 (kit 687): and beside h[26] = 1 while S[17:16] = 10 reads it.
    const y_read = (sw >> 16) & 3 == 2;
    if (dest_a != 0) state.setA(dest_a, if (fn_read) v else if (y_read) (state.getY(x) orelse 0) & 0xFFFF else e_val);
}

pub fn execX10Alu(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    // 948: S1[15:14] = 00 also jumps q + 4 * S1[12:0] after two delay bundles (a measured word skips a loop;
    // own-x10alu0's halt sits in a delay slot). 1698 (kit 564): taken only with p<S1[20:17]> set (0a0001d0
    // 80a20017: p1, no other p matters); a field of 0 is unmeasured and taken as always.  A zero offset is
    // unmeasured and does not jump, nor does S1[30:28] != 0. 1711: head[31:30] are the offset's low bits:
    // with them all 8 such words measured land on an instruction, 7 without; measured on cd41a8d0 800203b4
    // and 09d91bb0 820203a6 (kit 573).
    const s1 = bundle[1];
    const ps = (s1 >> 17) & 0xF;
    const taken = ps == 0 or state.p[ps] != 0;
    if ((s1 >> 29) & 3 == 0 and (s1 >> 14) & 3 == 0 and s1 & 0x1FFF != 0 and taken) state.pending_jmp_offset = @as(i32, @bitCast(((s1 & 0x1FFF) << 2 | h >> 30) << 17)) >> 17; // 1989
    // 1713 (kit 574): 00800410 with S1[15:14] = 01 reads one stream bit while p<S1[20:17]> is clear,
    // p<S1[28:25]> <- its negation (00800410 84044000 p2, 00800410 82024000 p1, 00800410 8a0a4000 p5); set,
    // it does nothing.
    // 1938 (kits 672, 689; replaces 1936 and the word rules of 1716 and 1722): with m 0 it reads h[22:19] + 1 bits
    // whatever p is, R<S1[24:21]> <- the bits and p<S1[28:25]> <- their value is 0 (the flag INFERRED past one bit).
    const m = (h >> 23) & 7;
    const n = (h >> 19) & 0xF;
    if ((h >> 5) & 0x3F == 0x20 and h & 0x3F07F800 == 0 and (m == 0 or m == 1 and n == 0)) {
        if (m == 1 and (s1 >> 14) & 3 == 1 and state.p[ps] != 0 and ps != 0) return;
        const v = streamBits(state, n + 1) orelse return;
        const rd = (s1 >> 21) & 0xF;
        if (m == 0 and rd != 0) state.r[rd] = v;
        if ((s1 >> 25) & 0xF != 0) state.p[(s1 >> 25) & 0xF] = @intFromBool(v == 0);
        return;
    }
    const dest: u32 = (bundle[1] >> 21) & 0xF;
    if ((h >> 5) & 0x3F == 0x3F and (h >> 23) & 7 == 2) {
        if (dest != 0) state.r[dest] = shiftM2((h >> 19) & 0xF, state.s[(h >> 11) & 0xF] & 0xFFFF, state.s[(h >> 26) & 0xF] & 0xFFFF);
        return;
    }
    // 1959 (kits 568 to 687; 1712 and 1898 were rows of it): p<S1[20:17]> steers the slot, whose flag p<S1[28:25]> takes.
    const flag = if ((s1 >> 25) & 0xF == 0) null else try headFlag(state, h, ps);
    const v = try headAlu(state, h, ps);
    if (dest != 0) state.r[dest] = v & 0xFFFF;
    if (flag) |f| state.p[(s1 >> 25) & 0xF] = @intFromBool(f);
    // 846: the head word's own s dest takes it too (s15 <- s12 << 2 measured).
    if ((h >> 15) & 0xF != 0) state.s[(h >> 15) & 0xF] = v;
}

pub fn execBcc(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const s1 = bundle[1];
    // S[8:0] signed 9-bit, scaled by 4; pred S[18:15]; S[14] = 1 wedges.
    const off9: u32 = s1 & 0x1FF;
    const off_signed: i32 = if (off9 & 0x100 != 0)
        @as(i32, @bitCast(off9 | 0xFFFFFE00))
    else
        @as(i32, @intCast(off9));
    if (((s1 >> 14) & 1) != 0) return RunError.UnknownForm;
    const pred_idx: u32 = (s1 >> 15) & 0xF;
    // 846: the head is an ALU word into s<h[18:15]> (one falls through copying s15 into
    // s14); whether it also runs when the branch is taken is unmeasured.
    const h = bundle[0];
    const hd: u32 = (h >> 15) & 0xF;
    if (hd != 0) {
        const a: u32 = state.s[(h >> 11) & 0xF];
        const b: u32 = state.s[(h >> 26) & 0xF];
        state.s[hd] = (try aluWord(h, sx24(a), sx24(b))) orelse return RunError.UnknownForm;
    }
    // p0 is always true (fact 111 / own-bcc-fwd).  1833: the target is q + 4 * S[8:0] + h[31:30], the
    // head's top bits being the offset's low two: ca0101d0 lands at - 3 * 4 + 3 and 8a0101d0 at + 2 (mk29),
    // 100091d0 at - 4 (mk364), 6c0441d0 at - 0xB (ck161), all with a wide first slot.  A head with 10
    // and offset 0 jumps to the next bundle: beside a back-jump to the same place it starts a loop
    // whose exit slots run once (ck179).
    const low: i32 = @intCast(h >> 30);
    if (pred_idx == 0 or state.p[pred_idx] != 0) state.pending_jmp_offset = off_signed * 4 + low;
}

pub fn execXld10(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    // Every measured row sets S1[18]; clearing it wedges (559).
    if ((bundle[1] >> 18) & 1 == 0) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const a_half: u32 = (head >> 30) & 0x3;
    const dest_s2: u32 = (head >> 21) & 0xF;
    const imm16: u32 = (head >> 5) & 0xFFFF;
    const dest_s_x: u32 = (s1 >> 7) & 0xF;
    const a_low: u32 = s1 & 0x7;
    const a_idx: u32 = (4 * a_low + a_half) & 0x1F;
    const addr: u32 = state.readA(a_idx);
    const v: u32 = state.readX(addr) orelse 0;
    // 1959 (kit 687): R<S[14:11]> as the pair's.
    const rd: u32 = (s1 >> 11) & 0xF;
    if (rd != 0) state.r[rd] = try pairValue(state, head, s1);
    if (dest_s_x != 0) state.s[dest_s_x] = v;
    if (dest_s2 != 0) state.s[dest_s2] = imm16;
    // 930: e<S[6:3]> <- head[20:5], as the [7] = 0 pair's (835); 130's "S[6:3] inert" saw no e.
    if ((s1 >> 3) & 0xF != 0) {
        state.e[(s1 >> 3) & 0xF] = imm16;
        return;
    }
    // 1347: with S[6:3] = 0 the immediate goes to A<h[29:25]> instead, after the load, as the
    // pair's (mk65, 1305): 08029550 / 08029570 60248x81 load through A4, then A4 <- 0x14AA /
    // 0x14AB (each next load read the next cell on silicon).
    const a_dest: u32 = (head >> 25) & 0x1F;
    if (a_dest != 0) state.setA(a_dest, imm16);
}

pub fn execEalu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const s1 = bundle[1];
    const dest_e: u32 = (s1 >> 3) & 0xF;
    const src_s: u32 = (s1 >> 18) & 0xF;
    const op_bit: u32 = (s1 >> 11) & 1;
    const op: u32 = (s1 >> 12) & 0x7;
    const a_val: u32 = state.s[src_s] & M24;
    const neg_a: u32 = (0 -% a_val) & M24;
    // 766: w[11] = 0, op 4 is a + b with b = 0 (w[28:22], w[2:0] inert).  132 (table 119's
    // w[11] = 0 row): op 5 = a, op 7 = -a; head[9] = 1 turns op 5 into -a.  Table-only rows
    // (op 6, w[11] = 1 ops 4/6/7, head[9] elsewhere) stay refused until measured in ealu.
    // head[9] is inert at op 4 (767), -a at op 5 (132), OPEN at the other ops.
    const h9 = (bundle[0] >> 9) & 1 == 1;
    const sel: u32 = op_bit << 3 | op;
    if (h9 and sel != 4 and sel != 5) return RunError.UnknownForm;
    const v: u32 = if (h9 and sel == 5) neg_a else switch (sel) {
        4, 5 => a_val,
        7 => neg_a,
        8 | 5 => (a_val +% 1) & M24,
        else => return RunError.UnknownForm,
    };
    if (dest_e != 0) state.e[dest_e] = v & 0xFFFF;
    // 767, 875: s<w[10:7]> <- #sx16(head[26:11]), an index (875: 9 writes s9; 767's one-hot rows
    // and 487's 1001 only read s1 / s2 / s4 / s8).  w[24:22] picks the source as a pair's S[24:22]
    // does (1885): 1, 2 and 6 the immediate (1959, kit 687); 0, 3 and 5 write nothing the readout showed (875).
    const side: u32 = (s1 >> 7) & 0xF;
    const picks = switch ((s1 >> 22) & 7) {
        1, 2, 6 => true,
        0, 3, 5 => false,
        else => return RunError.UnknownForm,
    };
    if (side != 0 and picks) state.s[side] = sx16To24((bundle[0] >> 11) & 0xFFFF);
}

pub fn execYld10(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const low = try yldAlu(state, head, s1);
    const dest_s: u32 = (head >> 21) & 0xF;
    const src_e: u32 = (s1 >> 25) & 0xF;
    const addr: u32 = state.e[src_e];
    const v = (state.getY(addr) orelse 0) & M24;
    if (dest_s != 0) state.s[dest_s] = if ((s1 >> 22) & 3 == 1) sx16To24(v) else v; // 2105 (kit 731)
    // 844, 845: e<2*S[2:0] + head[31]> <- #head[20:5] beside the load (137's index rule;
    // e8 <- 0xFD83 seen).  Measured landing in e5 and e8.
    const dest_e: u32 = ((s1 & 7) << 1) | (head >> 31);
    if (dest_e != 0) state.e[dest_e] = (head >> 5) & 0xFFFF;
    if (low) |r| state.s[(s1 >> 3) & 0xF] = r;
    state.yd = v; // 571
}

/// yld10's ALU slot (1861, 1945): s<S[6:3]> <- code h[30:25] of a = s<S[15:12]> and b = s<S[21:18]>, m S[11:9], the
/// low bit of # S[8]: min for code 0x2A's max (2014, kits 237 to 239, 657, 672, 687, 688).
fn yldAlu(state: *const State, head: u32, s1: u32) RunError!?u32 {
    if ((s1 >> 3) & 0xF == 0) return null;
    const s = [2]u32{ sReg(state, (s1 >> 12) & 0xF), sReg(state, (s1 >> 18) & 0xF) };
    return try slotAluOn((head >> 25) & 0x3F, (s1 >> 9) & 7, (s1 >> 8) & 1, false, s);
}

/// What a pair writes to its e and R (1836, kits 625, 626): #head[20:5] with S[15] = 1; else Y:[e<S[28:25]>] with
/// S[19:16] = 6 (1021), and 0 with 4.  The 0 was measured with h[29:25] = 0; other codes are unmeasured.
fn pairValue(state: *State, head: u32, s1: u32) RunError!u32 {
    if ((s1 >> 15) & 1 == 1) return (head >> 5) & 0xFFFF;
    const code: u32 = (s1 >> 16) & 0xF;
    if (code == 6) return (state.getY(state.e[(s1 >> 25) & 0xF]) orelse 0) & M24;
    const writes = (s1 >> 11) & 0xF != 0 or (s1 >> 3) & 0xF != 0;
    if (code == 5 or (writes and (code != 4 or (head >> 25) & 0x1F != 0))) return RunError.UnknownForm;
    return 0;
}

/// 0x10 with a class-011 second, S[7] = 0 and S[18] = 1: e<S[6:3]> and R<S[14:11]> <- pairValue, s<h[24:21]> <-
/// #head[20:5] beside them, and 876's X load.  S[18] = 0 is another form, which leaves the straight line
/// (1836, kit 626): refused.
pub fn execPair(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    if ((s1 >> 18) & 1 == 0) return RunError.UnknownForm;
    const rd: u32 = (s1 >> 11) & 0xF;
    const imm_or_y = try pairValue(state, head, s1);
    if (rd != 0) state.r[rd] = imm_or_y;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const a_load: u32 = (4 * (s1 & 7) + (head >> 30)) & 0x1F;
    // 1885: S[24:22] names what s<h[24:21]> takes: 5 is X:[A<{S[2:0], h[31:30]}>] through the old A (kits 657, 658),
    // 1 the immediate (1023, 1342, 1367), whose sign extension is unmeasured; the rest run as 1 (6 and 2 seen).
    const sd: u32 = (head >> 21) & 0xF;
    if (sd != 0) state.s[sd] = if ((s1 >> 22) & 7 == 5) (state.readX(state.readA(a_load)) orelse 0) & M24 else imm;
    // 876: with S[21:20] = 10 and S[18], s<S[10:7]> <- X:[A<4*S[2:0] + head[31:30]>] (24 bits),
    // xld10's load; flipping S[20] or S[21] stopped it.
    const ld_dest: u32 = (s1 >> 7) & 0xF;
    if (ld_dest != 0 and (s1 >> 20) & 3 == 2 and (s1 >> 18) & 1 == 1) {
        state.s[ld_dest] = (state.readX(state.readA(a_load)) orelse 0) & M24;
        // 900: head[25] = 1 steps that A down by one after the load (A1 0x1496 ->
        // 0x1495); head[25] = 0 leaves it.
        if ((head >> 25) & 1 == 1) state.setA(a_load, (state.a[a_load] -% 1) & 0xFFFF);
    }
    // e<S[6:3]> (fact 835: S[6:3] = 5 and 13 land in e5 and e13).  A<h[29:25]> takes the
    // immediate, beside it or not (kit 687; mk65's three words into A1; 1305: d7233dd0
    // 61648002, A11 <- 0x19EE with e0 left 0).
    const e_dest: u32 = (s1 >> 3) & 0xF;
    if (e_dest != 0) state.e[e_dest] = imm_or_y;
    // 1305, 1307: h[29:25] = 0 is unmeasured, and 00800050 62466800 leaves A0 at 0: it loads no A.
    const a_idx: u32 = (head >> 25) & 0x1F;
    if (a_idx != 0) state.setA(a_idx, if ((s1 >> 16) & 0xF == 6 and (s1 >> 15) & 1 == 0) imm_or_y else imm);
}

/// IMM10_SECONDS of class 001 (fact 74 pass 100); the class-011 ones decode elsewhere.
const LDI2_IMM10_SECONDS = [_]u32{ 0x20040000, 0x20400000, 0x20440000, 0x22463000 };

pub fn execLdi2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const sw = bundle[1];
    // 634: h[31:30] = 00 and a second with S[20:19] = 11, S[18:0] = 0, or one of the class-001
    // IMM10_SECONDS (74 pass 100: no extra write).  Other seconds wedge or are OPEN.  Whether
    // the A load runs with an IMM10 second is unmeasured: A<h[29:25]> != 0 refused there.
    // 1910 covers 966, 1396 and 1632: with S[14] = 1 the bundle also jumps to q + {S[13:0], h[31:30]}, signed, after
    // two delay slots, beside the store or not; forward too (2019, kit 696).
    // 2061 (INFERRED from two words, which wedged when run with no call open): S[18:14] = 5 is the plain jmp's mode 5, a return.
    const returns = (sw >> 14) & 0x1F == 5;
    const jumps = (sw >> 14) & 1 == 1;
    if (head >> 30 != 0 and !jumps) return RunError.UnknownForm;
    // 1247: S[15] = 1 beside the store second (S[16] = 0) stores and runs on; S[16:15] = 11
    // stores, then stops the run with completion like a halt (two shadow bundles assumed, as
    // the halt's); S[16:15] = 10 wedges (refused below).
    const low: u32 = if (returns) sw & 0x180000 else if (jumps) sw & 0x1F8000 else sw & 0x1FFFFF;
    const store = low == 0x180000 or low == 0x188000 or low == 0x198000;
    if (low == 0x198000) state.end_pending = true;
    if (!store) {
        // 914, 966: without the store S[28:15] is 0 (p<S[18:15]> other than p0 is unmeasured); S[14] = 0 fell through
        // with S[13:0] = 4, the one word measured.
        if (std.mem.indexOfScalar(u32, &LDI2_IMM10_SECONDS, sw) == null) {
            if (sw & 0x1FFF_8000 != 0 and !returns) return RunError.UnknownForm;
            if (!jumps and sw != 0x20000004) return RunError.UnknownForm;
        } else if ((head >> 25) & 0x1F != 0) return RunError.UnknownForm;
    }
    if (returns) try returnToLink(state) else if (jumps) state.pending_jmp_offset = @as(i16, @bitCast(@as(u16, @truncate(sw << 2 | head >> 30))));
    const imm: u32 = (head >> 5) & 0xFFFF;
    // Y:[e<S[28:25]>] <- s<S[24:21]>, s read before the head's write (fact 89, 634).
    if (store) {
        const v: u32 = try yData(state, (sw >> 21) & 0xF, state.s[(sw >> 21) & 0xF] & M24);
        state.putY(gpa, state.e[(sw >> 25) & 0xF], v) catch return RunError.OutOfMemory;
    }
    // s<h[24:21]> <- sx16 #, and A<h[29:25]> <- # (634).  A0 is skipped: INFERRED, A0 reads 0
    // elsewhere and a write there is unmeasured.
    const dest_s: u32 = (head >> 21) & 0xF;
    const dest_a: u32 = (head >> 25) & 0x1F;
    if (dest_s != 0) state.s[dest_s] = sx16To24(imm);
    if (dest_a != 0) state.setA(dest_a, imm);
}

pub fn execAgu10r(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];

    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const y_base: u32 = (head >> 27) & 0x3;
    const dest_r: u32 = (s1 >> 21) & 0xF;
    const x_idx: u32 = (s1 >> 25) & 0xF;
    const fn_op: u32 = (s1 >> 1) & 0xF;

    if (dest_s != 0) state.s[dest_s] = imm;

    const x_val: u32 = if (x_idx == 0) 0 else state.e[x_idx];
    // 1559 (kit 411, mk382): y is R<h[28:25]> (a4000010 aa46000c R2, e8600110 af46000c R4, 12600210 b4f6000c
    // R9; R<4 * h[28:27]> read R8 for 12600210 b4f6000c).
    _ = y_base;
    const y_idx: u32 = (head >> 25) & 0xF;
    // 1734 (kits 411, 586, 593) merges 1272, 1320, 1530, 1559 and 1731.  The sum goes to e<S[0], h[31:29]>
    // (a4000010 aa46000c: e5; a0000010 b626d2c9: e13) and to R<S[24:21]> when S[20] = 1 (12600210 b4f6000c);
    // with S[20] = 0 that R takes #h[20:5]. Beside it e<S[16:13]> <- e<S[8:5]> - 1 and p<S[12:9]> <- (the
    // result > 0, s16).
    const y_val: u32 = if (y_idx == 0) 0 else state.r[y_idx];
    const count_from: u32 = (s1 >> 5) & 0xF;
    const count: u32 = (state.e[count_from] -% 1) & 0xFFFF;
    const dest_e: u32 = (s1 & 1) << 3 | head >> 29;
    const posts = dest_e != 0 or (fn_op == 0 and x_idx == 0);
    if (dest_r != 0 or dest_e != 0) {
        const v = try agu10Eval(fn_op, x_val, y_val);
        if (dest_e != 0) state.e[dest_e] = v & 0xFFFF;
        if (dest_r != 0) state.r[dest_r] = if (posts and (s1 >> 20) & 1 == 0) imm else v;
    }
    const count_p: u32 = (s1 >> 9) & 0xF;
    // 1959 (kit 687): with S[17] = 0 the p tests the sum, not the count (one word, INFERRED).
    if ((s1 >> 17) & 1 == 0 and count_p != 0) state.p[count_p] = @intFromBool(sx16(try agu10Eval(fn_op, x_val, y_val)) > 0);
    if (count_from == 0) return;
    const count_to: u32 = (s1 >> 13) & 0xF;
    if (count_to != 0) state.e[count_to] = count;
    if (count_p != 0 and (s1 >> 17) & 1 == 1) state.p[count_p] = @intFromBool(sx16(count) > 0);
}

test "ldi2 class-001 second branches 4 * sext14(S[13:0]) when S[14] = 1 (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x08029590, 0x20007a1c });
    try testing.expectEqual(@as(?i32, -0x1790), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x14AC), state.a[4]);
    var b = State{};
    defer b.deinit(testing.allocator);
    try executeBundle(testing.allocator, &b, &.{ 0x08029590, 0x20007ffe });
    try testing.expectEqual(@as(?i32, -8), b.pending_jmp_offset);
    var c = State{};
    defer c.deinit(testing.allocator);
    try executeBundle(testing.allocator, &c, &.{ 0x08029590, 0x20000004 });
    try testing.expectEqual(@as(?i32, null), c.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x14AC), c.a[4]);
}

test "0x10's class-011 pair loads R<S[14:11]> (fact 1021)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x108E;
    try state.putY(testing.allocator, 0x108E, 4);
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64460800 });
    try testing.expectEqual(@as(u32, 4), state.r[1]);
    try testing.expectEqual(@as(u32, 0), state.r[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64461000 });
    try testing.expectEqual(@as(u32, 4), state.r[2]);
}

test "0x10's class-011 pair writes s<h[24:21]> <- #h[20:5] (fact 1023)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0xFFFF;
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64460800 });
    try testing.expectEqual(@as(u32, 1), state.s[1]);
}

test "a bcc lands q - 3 on p2: head bit 30 adds 1 (facts 1069, 1078)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x478081D0, 0x000101FF });
    try testing.expectEqual(@as(?i32, -3), state.pending_jmp_offset);
}

test "0x10's stream read takes h[22:19] + 1 bits whatever p is (1938)" {
    // The word, whether p2 is set, the bits it took and R<S1[24:21]>.
    const rows = [_]struct { w: [2]u32, r: u4, v: u32, bits: usize }{
        .{ .w = .{ 0x00000410, 0x80C04000 }, .r = 6, .v = 1, .bits = 1 },
        .{ .w = .{ 0x00080410, 0x80804000 }, .r = 4, .v = 2, .bits = 2 },
        .{ .w = .{ 0x00180410, 0x81004000 }, .r = 8, .v = 9, .bits = 4 },
        .{ .w = .{ 0x40000410, 0x84040003 }, .r = 0, .v = 0, .bits = 1 },
    };
    for (rows) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        @memset(&state.p, p);
        state.stream_on = true;
        try state.stream.appendSlice(testing.allocator, &.{ 0x92, 0x34 });
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.v, state.r[c.r]);
        try testing.expectEqual(c.bits, state.stream_bit);
    };
}

test "0x10 class 001 with S[18:14] = 5 returns past the call, keeping its A load (2061)" {
    const gpa = testing.allocator;
    var state = State{ .pc = 0x100, .link = 0x40 };
    defer state.deinit(gpa);
    try executeBundle(gpa, &state, &.{ 0x02000010 | 0x123 << 5, 0x20014000 });
    try testing.expectEqual(@as(u32, 0x123), state.readA(1));
    try testing.expectEqual(@as(?i32, 0x40 - 0x100), state.pending_jmp_offset);
    try testing.expectEqual(null, state.link);
}
