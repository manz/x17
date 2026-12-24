//! Low5 0x19.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const agu10IEval = agu_zig.agu10IEval;
const agu10bEval = agu_zig.agu10bEval;
const agu10qEval = agu_zig.agu10qEval;
const agu3Eval = agu_zig.agu3Eval;
const aguXrEval = agu_zig.aguXrEval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const quarter1802 = num_zig.quarter1802;
const roundShr = num_zig.roundShr;
const shift23 = num_zig.shift23;
const shl7 = num_zig.shl7;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const run_zig = @import("run.zig");
const runLinear = run_zig.runLinear;
const yAddrE = run_zig.yAddrE;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const transform_zig = @import("transform.zig");
const add1613 = transform_zig.add1613;
const sub1613 = transform_zig.sub1613;

/// 4-syllable VLIW.  Today only the (000, 000, 111) triple is modelled
/// (x19.ld); more sub-forms land as more silicon gates arrive.
pub fn execX19(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 4) return RunError.UnknownForm;
    const w1_class: u32 = (bundle[1] >> 29) & 0x7;
    const w2_class: u32 = (bundle[2] >> 29) & 0x7;
    const w3_class: u32 = (bundle[3] >> 29) & 0x7;
    if (try x19Words(gpa, state, bundle)) return;
    if (isX19SumStore(bundle)) return execX19SumStore(gpa, state, bundle);
    if (w1_class == 0 and w2_class == 0 and w3_class == 7) {
        return execX19Ld(gpa, state, bundle);
    }
    // w2 classes 001 and 101 too (556): w2[29] is the s<w2[30:27]> dest's bit.
    if (w1_class == 0 and (w2_class == 0 or w2_class == 1 or w2_class == 4 or w2_class == 5) and w3_class == 2) {
        return execX19Aagu(gpa, state, bundle);
    }
    // w1 class 101 is inert on the A AGU (fact 271 / own-x19aagu5).
    if (w1_class == 5 and w2_class == 0 and w3_class == 2) {
        return execX19Aagu(gpa, state, bundle);
    }
    // w2 class 100 is inert on the imm form (fact 272 / own-x19imm4).
    if (w1_class == 0 and w2_class == 4 and w3_class == 1) {
        return execX19Imm(gpa, state, bundle);
    }
    // w2[31] = 1 makes R<w3[10:7]> <- AGUA(A<w3[19:15]>) (fact 278).
    if (w1_class == 0 and w2_class == 4 and w3_class == 0) {
        return execX19RAgua(gpa, state, bundle);
    }
    // x19mac: w1 class 000/001 plain, 010/011/101 with the head ALU (fact 312, 384-386, 807).
    // w2 class 100 runs it as 001 (521, 7 of 7); with w3 class 101 it is OPEN and falls
    // through to the refusal below.  The two rows that wedged silicon (w2 = 0x80C80000) are
    // refused already: one by the open X store (w2[23:22] = 11), one by its w1 class 111.
    // 551: w2 classes 000 and 101 run it too.
    if ((w2_class == 0 or w2_class == 1 or w2_class == 4 or w2_class == 5) and w3_class == 6 and (w1_class <= 3 or w1_class == 5)) {
        return execX19Mac(gpa, state, bundle);
    }
    if (w1_class == 0 and w2_class == 0 and w3_class == 1) {
        return execX19Imm(gpa, state, bundle);
    }
    // w2[30] is inert (640): w2 class 010 is the same form.
    if (w1_class == 0 and (w2_class == 0 or w2_class == 2) and w3_class == 0) {
        return execX19Agu(gpa, state, bundle);
    }
    // Any w2 class (555): w2[30:29] are the s<w2[30:27]> dest's high bits.
    if (w1_class == 0 and w3_class == 4) {
        return execX19Alu(gpa, state, bundle);
    }
    if (w1_class == 2 and w2_class == 0 and w3_class == 0) {
        return execX19E(gpa, state, bundle);
    }
    if (w1_class == 0 and w2_class == 4 and w3_class == 3) {
        const src_sel: u32 = (bundle[1] >> 15) & 0x7;
        if (src_sel == 5) return execX19Xrd(gpa, state, bundle);
        if (src_sel == 1) return execX19A43(gpa, state, bundle);
    }
    // w2[9] = w2[1] = 1 with w3 class 3: Y store, any w1 class
    // (fact 257 / own-x19a3st).
    if (w2_class == 0 and w3_class == 3 and (bundle[2] & 0x202) == 0x202) {
        return execX19A3St(gpa, state, bundle);
    }
    if (w1_class == 0 and w2_class == 0 and w3_class == 3) {
        return execX19A3(gpa, state, bundle);
    }
    // x19k: w1[31:29] is the X-store source's high bits, not a selector (fact 235, 534).
    // w2[30:29] are inert there too (551): w2 classes 000-011.
    // 1246: w1 class 000 is x19k too beside a w2 class 001 or 011 (00025199 10b40000
    // 2be40000 11a06c01: e11 <- #h[20:5], R8 <- e8, p5 <- R13 != 0, as the class-1 rows);
    // classes 000 / 010 there are x19agu.
    if (w2_class < 4 and w3_class == 0 and (w1_class == 1 or w1_class == 3 or w1_class == 4 or w1_class == 5 or w1_class == 7 or (w1_class == 0 and (w2_class == 1 or w2_class == 3)))) {
        return execX19K00(gpa, state, bundle);
    }
    // 1025: x19 20000019 49e803a9 00000000 e4000001 does e2 <- e2 - R4, 16-bit wrap; R2 and the other e are
    // untouched.  Which fields name e2 and R4 is unsplit: only that word is admitted. 1823 (ck177, ck178, kit
    // 620): with p5 set, a short-window packet, it also jumps to 0000000f a0204010 past 0005da93 284cc500 and
    // 4140024a, the routine that scales the band edges by each group's length.
    if (bundle.len == 4 and bundle[0] == 0x20000019 and bundle[1] == 0x49E803A9 and bundle[2] == 0 and bundle[3] == 0xE4000001) {
        state.e[2] = (state.e[2] -% state.r[4]) & 0xFFFF;
        if (state.p[5] != 0) state.pending_jmp_offset = 0x1908 - 0x68E;
        return;
    }
    if (bundle[0] == 0x00000419 and bundle[1] & 0xF00FFFFF == 0x50004000 and bundle[2] & 0xFFFFF0FF == 0x81008001 and bundle[3] == 0x81E78000) {
        return execX19Getb(state, bundle);
    }
    return RunError.UnknownForm;
}

/// The words whose fields are not split: only the exact words run.
fn x19Words(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    // 1802 (kits 601, 609): d8954899 5f9c0001 .., 1047's of the scaled pass: X:[A7] <- s10 (as 1753's,
    // INFERRED), s10 <- (s6 - s9) / 4, A7 += 1 and the jump back on p3.
    if (wordsEq(bundle, &.{ 0xD8954899, 0x5F9C0001, 0x80CE0001, 0xC0038001 })) {
        state.putX(gpa, state.readA(7), state.s[10] & M24) catch return RunError.OutOfMemory;
        state.s[10] = quarter1802(sx24(state.s[6]) - sx24(state.s[9]));
        state.setA(7, (state.a[7] +% 1) & 0xFFFF);
        if (state.p[3] != 0) state.pending_jmp_offset = -0x19;
        return true;
    }
    // 1047, 1086: x19 9884b9f9 3f9c0002 80d40001 c0050001: s9 <- s6 - s7,
    // A10 <- A10 + 1, and on p3 = 1 a jump to q - 0x19 (1046's e5 count sets p3) after
    // two delay bundles.  Whether the writes also run when taken is unmeasured (run either way).
    if (bundle[0] == 0x9884B9F9 and bundle[1] == 0x3F9C0002 and bundle[2] == 0x80D40001 and bundle[3] == 0xC0050001) {
        // 1753 (INFERRED): X:[A10] <- s9, 000001e2 20002000 ..'s difference.
        state.putX(gpa, state.readA(10), state.s[9] & M24) catch return RunError.OutOfMemory;
        state.s[9] = sub1613(state.s[6], state.s[7]);
        state.setA(10, (state.a[10] +% 1) & 0xFFFF);
        if (state.p[3] != 0) state.pending_jmp_offset = -0x19;
        return true;
    }
    // 1037: x19 80000019 28cc020e 000d0000 fa000001 with p1 = 0 runs e13 <- e13 - 1 and R13 <- the new e13.
    // 1484 (mk326, mk327): with p1 = 1 (p1 alone of p1..p15) it jumps to q + w1[31:18] (+0xA33, 1245's
    // field), 1037's "stop" being that jump out of the kit.  1545 (ck23, ck24): the writes run when taken too
    // (80000019 28cc020e .. on the route: e13 0x30 -> 0x2F and R13 0xE0 -> 0x2F at 00028a38 66a40000 ..,
    // nothing else between writes them).  Only that word is admitted.
    if (bundle[0] == 0x80000019 and bundle[1] == 0x28CC020E and bundle[2] == 0x000D0000 and bundle[3] == 0xFA000001) {
        if (state.p[1] != 0) state.pending_jmp_offset = @intCast(bundle[1] >> 18);
        state.e[13] = (state.e[13] -% 1) & 0xFFFF;
        state.r[13] = state.e[13];
        return true;
    }
    // 1027: x19 00000019 00100129 00000400 e4000403 loads s1 <- Y:[e2] (16 bits)
    // and steps e2 + 1 after.  Its p effects and a hang after the dump are unattributed; a
    // sibling differs in S1[31:20] (0xFFF) and S2[1:0] (3) and does the same (1028).  Only
    // those two words are admitted.
    if (bundle[0] == 0x00000019 and bundle[1] & 0x000FFFFF == 0x00000129 and (bundle[1] >> 20 == 0x001 or bundle[1] >> 20 == 0xFFF) and bundle[2] & 0xFFFFFFFC == 0x00000400 and (bundle[2] & 3 == 0 or bundle[2] & 3 == 3) and bundle[3] == 0xE4000403) {
        state.s[1] = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        state.e[2] = (state.e[2] +% 1) & 0xFFFF;
        return true;
    }
    // 1245: x19 00000019 5ad00000 04040000 a2000037 stores s6's low 16 bits at Y:[e1]
    // whatever p14 holds, and on p14 jumps to q + w1[31:18] (+0x16B4, relative: bundle at q 0xA4,
    // 0xE4, 0x1A5) whatever s, e, A, R hold.  Delay slots as every jump's (fact 94).  Which fields
    // name s6, e1 and p14 is unsplit: only that word.
    if (bundle[0] == 0x00000019 and bundle[1] == 0x5AD00000 and bundle[2] == 0x04040000 and bundle[3] == 0xA2000037) {
        state.putY(gpa, state.e[1], state.s[6] & 0xFFFF) catch return RunError.OutOfMemory;
        if (state.p[14] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0x3FFF);
        return true;
    }
    return false;
}

/// 1014, 1015: x19 00000419 5kn04000 81008701 81E78000 reads the next w1[23:20] + 1
/// stream bits, MSB first, into s<w1[27:24]> (the element tag, 4 bits into s3); w2[11:8] is
/// inert, w1[15:12] = 2 wedged.  Only that word shape is admitted.  With the stream off it writes
/// 0 and reads nothing (as getb, 783).
fn execX19Getb(state: *State, bundle: []const u32) RunError!void {
    const dest: u32 = (bundle[1] >> 24) & 0xF;
    const count: usize = ((bundle[1] >> 20) & 0xF) + 1;
    const v = streamBits(state, count) orelse return;
    if (dest != 0) state.s[dest] = v;
}

/// x19k (fact 235-240, 534): every slot reads before any writes, and all fire together.
///   s<head[24:21]> <- mux w1[14:12]: 0 and 7 zero, 6 #head[20:5], 1/2 (w2[25] ? AGU10 :
///     AGU10B)[w1[27:24]](x, y), AGU10B's fn 2 reading e<w2[7:4]> (874);
///     with w1[17:15] = 5 / 7 instead s<w1[11:8]> <- a - b / |b| (16-bit), a = s<w1[7:4]>,
///     b = s<w3[6:3]>, and no head write.
///   R<w3[10:7]> <- (w2[25] ? AGU10 : AGU10B)[w1[27:24]](x, y).
///   X:[A<w2[21:17]>] <- s<w1[31:28]> when w2[23:22] = 11 (239); w1 class 000 is x19agu, so
///     the source is never s0.
///   Y:[e<w3[28:25]>] <- s<w2[3:0]> when w2[26] = w2[16] = 1 (677); with w1[18] = 0 the engine
///     wedges after the bundle, so that form is refused.
///   e<w1[23:20]> <- #head[20:5] (859).  p<w2[30:27]> <- cond w3[23:20] of y (862, 864-867).
/// x = e<w3[28:25]>, y = R<w3[14:11]>.  Muxes 3-5 are OPEN.
fn execX19K00(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const fn_op: u32 = (w1 >> 24) & 0xF;
    const x: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.r[(w3 >> 11) & 0xF];
    const store_val: u32 = state.s[(w1 >> 28) & 0xF] & M24;
    const y_store = (w2 >> 26) & 1 == 1 and (w2 >> 16) & 1 == 1;
    if (y_store and (w1 >> 18) & 1 == 0) return RunError.UnknownForm;
    const y_val: u32 = state.s[w2 & 0xF] & 0xFFFF;
    const kalu: bool = switch ((w1 >> 15) & 7) {
        5, 7 => true,
        else => false,
    };
    const mux: u32 = (w1 >> 12) & 7;
    const s_val: u32 = switch (mux) {
        0, 7 => 0,
        6 => (head >> 5) & 0xFFFF,
        1, 2 => if (kalu) x19KAlu(state, w1, w3) else try x19KAgu(state, fn_op, x, y, w2),
        else => return RunError.UnknownForm,
    };
    const r_val: u32 = if ((w2 >> 25) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y);
    // 862, 864, 865, 867: p<w2[30:27]> <- cond w3[23:20] of y (16-bit signed), read before the
    // R write; conds 2, 3 and 4 test y + 1, y - 1 and -y > 0 with 16-bit wrap.
    const pd: u32 = (w2 >> 27) & 0xF;
    const p_on = pd != 0;
    // 887: with the e slot live, cond 0 tests the e result instead (sx16 > 0), y unused;
    // other conds there are unmeasured.
    const dest_e2: u32 = (w2 >> 8) & 0xF;
    const e2_val: u32 = if ((w2 >> 25) & 1 == 0) 0 else (state.e[(w2 >> 4) & 0xF] -% 1) & 0xFFFF;
    if (dest_e2 != 0 and p_on and (w3 >> 20) & 0xF != 0) return RunError.UnknownForm;
    const p_val: u8 = @intFromBool(if (dest_e2 != 0) sx16(e2_val) > 0 else rCond((w3 >> 20) & 0xF, y));
    // 886: e<w2[11:8]> <- e<w2[7:4]> - 1 (16-bit) under w2[25] = 1 (AGU10), 0 under w2[25] = 0;
    // measured with fn w1[27:24] = 0 only.
    if (dest_e2 != 0 and fn_op != 0) return RunError.UnknownForm;
    // 885: A<{w1[2:0], head[31]}> <- #head[20:5] while w1[3] = 0, 872's slot.
    const dest_a: u32 = ((w1 & 7) << 1) | (head >> 31);
    if (kalu and (mux == 1 or mux == 2)) state.s[(w1 >> 8) & 0xF] = s_val else state.s[(head >> 21) & 0xF] = s_val;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    if (dest_r != 0) state.r[dest_r] = r_val;
    const x_on = (w2 >> 22) & 3 == 3;
    const x_ptr: u32 = state.readA((w2 >> 17) & 0x1F);
    if (x_on) state.putX(gpa, x_ptr, store_val) catch return RunError.OutOfMemory;
    if (y_store) state.putY(gpa, x, y_val) catch return RunError.OutOfMemory;
    // 859: e<w1[23:20]> <- #head[20:5], as b16's (855), written after the slots read e.
    const dest_e: u32 = (w1 >> 20) & 0xF;
    if (dest_e != 0) state.e[dest_e] = (head >> 5) & 0xFFFF;
    if (dest_e2 != 0) state.e[dest_e2] = e2_val;
    // 994: a word with X store on, e dest live and w2[25] = 0 loads A1 <- A10 + 1, the store pointer
    // + 1 with A10 kept, not the immediate; 885's word (X store on, no e dest, w2[25] = 1) took
    // the immediate.  Which of those two fields decides is unmeasured.
    const a_ptr = x_on and dest_e != 0 and (w2 >> 25) & 1 == 0;
    if ((w1 >> 3) & 1 == 0 and dest_a != 0) state.setA(dest_a, if (a_ptr) (x_ptr + 1) & M24 else (head >> 5) & 0xFFFF);
    if (p_on) state.p[pd] = p_val;
}

/// The R condition table (862, 864, 865, 867; x17 rsub too, 878): 16-bit signed tests of y,
/// conds 2 / 3 / 4 on y + 1, y - 1 and -y with 16-bit wrap.
pub fn rCond(cond: u32, y: u32) bool {
    const ys = sx16(y);
    return switch (cond & 0xF) {
        0 => true,
        1, 5 => false,
        2 => sx16((y +% 1) & 0xFFFF) > 0,
        3 => sx16((y -% 1) & 0xFFFF) > 0,
        4 => sx16((0 -% y) & 0xFFFF) > 0,
        6 => ys > 0,
        7, 13 => ys >= 0,
        8 => ys <= 0,
        9, 12 => ys < 0,
        10, 14 => ys != 0,
        else => ys == 0, // 11, 15
    };
}

/// x19k's s-slot AGU (871, 874): AGU10 with w2[25] = 1 (own-x19kmux2), else AGU10B, as the R
/// slot; under AGU10B fn 2 reads e<w2[7:4]> (874: fns 0, 1, 3, 6 matched AGU10B with x = y = 0).
fn x19KAgu(state: *const State, fn_op: u32, x: u32, y: u32, w2: u32) RunError!u32 {
    if ((w2 >> 25) & 1 == 1) return agu10Eval(fn_op, x, y);
    if (fn_op == 2) return state.e[(w2 >> 4) & 0xF];
    return agu10bEval(fn_op, x, y);
}

/// x19k's w1[17:15] ALU (own-x19kalu m = 5: a - b; own-x19kabs m = 7: |b| over 16 bits).
fn x19KAlu(state: *const State, w1: u32, w3: u32) u32 {
    const b: u32 = state.s[(w3 >> 3) & 0xF] & M24;
    if ((w1 >> 15) & 7 == 7) return @intCast(@abs(sx16(b)) & M24);
    return ((state.s[(w1 >> 4) & 0xF] & M24) -% b) & M24;
}

/// Y:[e<w3[28:25]>] <- s<{w2[0], w1[31:29]}>.
/// Also runs the s slot: s<head[24:21]> <- by 529's mux w1[17:15]: 0 zero, 2 AGU3[w3[24:20]](x =
/// A<w3[19:15]>) (612, measured with w1[31:29] = 0 and 7; 1-6 INFERRED); other muxes refused.
/// The store reads s before that write.  w1[31:29] = 7: e<w1[6:3]> <- #head[20:5] (148), and
/// A<w1[26:22]> (x99 only) refuses with a dest; other values: R<w1[14:11]> <- AGU10[w1[10:7]](
/// e<w3[28:25]>, R<w1[21:18]>) (144, 149).
fn execX19A3St(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const src_s: u32 = ((bundle[2] & 1) << 3) | ((bundle[1] >> 29) & 0x7);
    const addr_e: u32 = (bundle[3] >> 25) & 0xF;
    const v: u32 = state.s[src_s] & 0xFFFF;
    const w3 = bundle[3];
    const dest_s: u32 = (bundle[0] >> 21) & 0xF;
    const w1 = bundle[1];
    const c7 = w1 >> 29 == 7;
    if (c7 and (w1 >> 22) & 0x1F != 0) return RunError.UnknownForm;
    const e_dest: u32 = if (c7) (w1 >> 3) & 0xF else 0;
    const r_dest: u32 = if (c7) 0 else (w1 >> 11) & 0xF;
    const r_val: u32 = if (r_dest == 0) 0 else try agu10Eval((w1 >> 7) & 0xF, state.e[addr_e], state.r[(w1 >> 18) & 0xF]);
    const s_val: u32 = if (dest_s == 0) 0 else switch ((w1 >> 15) & 7) {
        0 => 0,
        2 => agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), 0, 2 * (w3 & 0x7FFF)),
        else => return RunError.UnknownForm,
    };
    state.putY(gpa, state.e[addr_e], v) catch return RunError.OutOfMemory;
    if (dest_s != 0) state.s[dest_s] = s_val;
    if (e_dest != 0) state.e[e_dest] = (bundle[0] >> 5) & 0xFFFF;
    if (r_dest != 0) state.r[r_dest] = r_val;
}

/// x19a3, classes (0,0,3) (fact 149, 529): with x = A<w3[19:15]>, y = R<w1[21:18]>, i =
/// 2*w3[14:0], A<head[29:25]> <- AGU3[w3[24:20]] and s<head[24:21]> <- mux w1[17:15]: 1/2 the
/// AGU3 value, 0 and 7 zero, 5 D = X:[A<{w1[2:0], head[31:30]}>] read before the A write (1765:
/// all 24 bits, kit 588),
/// 4 (D << 7)[15:0] (611; 4 and 7 from the x99 sweep), 3 and 6 OPEN.  R<w1[14:11]> <-
/// AGU10[w1[10:7]](e<w3[28:25]>, y).  1841 (kits 588, 629, five words): beside fn 5, A<w1[26:22]> <- x + {i, w2[31]};
/// other fns' second step is unmeasured and not written.  All read before any writes.
fn execX19A3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w3 = bundle[3];
    // Every measured row sets w1[27]; clearing it wedges (559).
    if ((w1 >> 27) & 1 == 0) return RunError.UnknownForm;
    const y: u32 = state.r[(w1 >> 18) & 0xF];
    const x = state.readA((w3 >> 15) & 0x1F);
    const fn3 = (w3 >> 20) & 0x1F;
    const agu = agu3Eval(fn3, x, y, 2 * (w3 & 0x7FFF));
    const d: u32 = (state.readX(state.readA(((w1 & 7) << 2) | (head >> 30))) orelse 0) & M24;
    const s_val: u32 = switch ((w1 >> 15) & 7) {
        1, 2 => agu,
        0, 7 => 0,
        5 => d,
        4 => shl7(d),
        else => return RunError.UnknownForm,
    };
    const r_val = try agu10Eval((w1 >> 7) & 0xF, state.e[(w3 >> 25) & 0xF], y);
    // w2[13:9] = 01101 also stores X:[A<{w1[2:0], head[31:30]}>] <- sx24 s<w2[8:5]>, the A
    // read before the A write (613); other w2[13:9] values store nothing seen.
    const w2 = bundle[2];
    const x_addr: u32 = state.readA(((w1 & 7) << 2) | (head >> 30));
    const x_st: ?u32 = if ((w2 >> 9) & 0x1F == 0b01101) state.s[(w2 >> 5) & 0xF] & M24 else null;
    const dest_a: u32 = (head >> 25) & 0x1F;
    if (dest_a != 0) state.setA(dest_a, agu);
    const step_a: u32 = (w1 >> 22) & 0x1F;
    if (step_a != 0 and fn3 == 5) state.setA(step_a, (x +% ((w3 & 0x7FFF) << 1 | w2 >> 31)) & 0xFFFF);
    state.s[(head >> 21) & 0xF] = s_val;
    if (x_st) |v| state.putX(gpa, x_addr, v) catch return RunError.OutOfMemory;
    const dest_r: u32 = (w1 >> 11) & 0xF;
    if (dest_r != 0) state.r[dest_r] = r_val;
}

fn execX19A43(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const dest_s: u32 = (head >> 21) & 0xF;
    const agu3_fn: u32 = (w3 >> 20) & 0x1F;
    const i_base: u32 = w3 & 0x7FFF;
    const w2_hi: u32 = (w2 >> 31) & 1;
    const v: u32 = switch (agu3_fn) {
        25 => ((i_base << 1) | w2_hi) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    if (dest_s != 0) state.s[dest_s] = v;
}

fn execX19Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    // The read index is A<{w1[2:0], head[31:30]}> (fact 651, which revises 154); w3[19:15]
    // feeds the A write below, not the read. A0 and A31 are not plain address registers (649): refused.
    const src_a: u32 = ((w1 & 7) << 2) | (head >> 30);
    if (src_a == 0 or src_a == 31) return RunError.UnknownForm;
    // The bundle also writes A<head[29:25]> <- AGU3[w3[24:20]](x = A<w3[19:15]>, i = 2 *
    // w3[14:0] | w2[31]) after the read (fact 654: fns 0, 5 and 21 measured, the rest refused).
    const dest_a: u32 = (head >> 25) & 0x1F;
    const w3 = bundle[3];
    const fn3: u32 = (w3 >> 20) & 0x1F;
    if (dest_a != 0 and !(fn3 == 0 or fn3 == 5 or fn3 == 21)) return RunError.UnknownForm;
    if (dest_a == 31) return RunError.UnknownForm;
    const v: u32 = state.readX(state.readA(src_a)) orelse 0;
    if (dest_s != 0) state.s[dest_s] = v;
    if (dest_a != 0) state.setA(dest_a, agu3Eval(fn3, state.a[(w3 >> 15) & 0x1F], 0, (2 * (w3 & 0x7FFF)) | (bundle[2] >> 31)));
}

fn execX19Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    // head[9:5] = 23 (shift op), a = s<w2[21:18]>, b = s<w1[19:16]>
    // dest = s<w1[27:24]>.  Mode 0xB: the 32-op table (147, 699).
    const code: u32 = (head >> 5) & 0x1F;
    const dest_s: u32 = (w1 >> 24) & 0xF;
    const a_s: u32 = (w2 >> 18) & 0xF;
    const b_s: u32 = (w1 >> 16) & 0xF;
    const a_val: i64 = sx24(state.s[a_s]);
    const b_val: i64 = sx24(state.s[b_s]);
    // w1[14:11] is the mode (fact 454): 0xB the table below (147), 8 ops on a + b, 0xA
    // ops on a, 9 writes nothing; w1[2:0] != 0 beside 8/9/0xA is OPEN.
    const mode: u32 = (w1 >> 11) & 0xF;
    const xw = try x19AluX(state, w2, dest_s);
    // Mode 0xB's 32 ops, 24 bits wide (147, 699).
    const r: ?i64 = if (mode == 0xB) switch (code) {
        23 => shift23(a_val, b_val),
        0, 1, 2, 8, 9, 14, 15, 22, 24, 25, 27, 30 => 0,
        3, 4, 28, 29 => a_val + 1,
        5, 16, 17, 18, 19, 20, 21, 26 => a_val,
        6, 7, 10, 11, 12, 13 => b_val,
        31 => a_val + 2,
        else => return RunError.UnknownForm,
    } else blk: {
        // w1[2:0] != 0 beside 8/9/0xA is OPEN for the ALU result; with no ALU destination the
        // X writes still land (533, own-x19alx's second bundle).
        if (w1 & 7 != 0 and dest_s != 0) return RunError.UnknownForm;
        if (w1 & 7 != 0 and mode == 8) try x19AluE(state, bundle);
        break :blk switch (mode) {
            8 => x19ModeOp(code, a_val, b_val, false),
            // 857: op 31 here is a | b (b = s<w1[19:16]>), not a.
            0xA => if (code == 31) a_val | b_val else x19ModeOp(code, a_val, 0, true),
            9 => null,
            // 883: mode 0xE op 2 writes 0 (s9 <- 0); 1226 the rest of the table.
            0xE => try x19ModeE(code, a_val, b_val, (w1 >> 20) & 0xF),
            else => return RunError.UnknownForm,
        };
    };
    state.s[(w2 >> 4) & 0xF] = xw.x;
    state.s[(w2 >> 27) & 0xF] = xw.muxed;
    // 646: the ALU write is conditional on p1 through w1[23:20]: 0, 1, 3 write while p1 = 0;
    // 2, 5, 7 while p1 = 1; 6 and 9 always.  4, 8 and 10-15 did not write in the one context
    // measured, so they are refused until a program needs them.
    // 857: in mode 0xA (w3[23:20] = 0) conds 0 and 6 write whatever p1 holds, beside 858's
    // Y bit test into p<w2[17:14]>; other conds there are unmeasured.
    if (mode == 0xA and (bundle[3] >> 20) & 0xF == 0) {
        const cond: u32 = (w1 >> 20) & 0xF;
        if (dest_s != 0 and cond != 0 and cond != 6) return RunError.UnknownForm;
        (try x19AluYBit(state, bundle)).write(state);
        if (r) |x| if (dest_s != 0) {
            state.s[dest_s] = @truncate(@as(u64, @bitCast(x)) & M24);
        };
        return;
    }
    // 1229: in mode 0xE w1[23:20] is the shift amount; the write ignores p1.
    const writes = if (r == null or dest_s == 0 or mode == 0xE) true else blk: {
        const p1 = state.p[1] == 1;
        break :blk switch ((w1 >> 20) & 0xF) {
            0, 1, 3 => !p1,
            2, 5, 7 => p1,
            6, 9 => true,
            else => return RunError.UnknownForm,
        };
    };
    if (writes) if (r) |x| {
        state.s[dest_s] = @truncate(@as(u64, @bitCast(x)) & M24);
    };
    // 647: with w3[23:20] = 0xE the bundle sets p<w2[17:14]> <- 1, whatever the result; p15
    // too (1222, op 23 under presets 0 and 1), and also when the p1 condition holds the ALU
    // write back (a longer program: cond 7 at p1 = 0 left s5, set p10).  Other w3[23:20] values
    // leave p alone (OPEN).
    const pk = (w2 >> 14) & 0xF;
    if ((bundle[3] >> 20) & 0xF == 0xE) state.p[pk] = 1;
}

/// x19alu's e slot (fact 851), mode 8 with w1[2:0] != 0: e<2*w1[2:0] + head[31]> <-
/// op w1[10:7] of #head[26:11] (852, measured with imm 5): 1000 / 1010 the immediate, 1011
/// its negation, 001x 1, 010x 0xFFFF, the rest 0.  Beside it 858's Y bit test into
/// p<w2[17:14]>, blind to the value and op (852).
fn x19AluE(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const imm: u32 = (h >> 11) & 0xFFFF;
    const val: u32 = switch ((w1 >> 7) & 0xF) {
        0b1000, 0b1010 => imm,
        0b1011 => (0x10000 - imm) & 0xFFFF,
        0b0010, 0b0011 => 1,
        0b0100, 0b0101 => 0xFFFF,
        else => 0,
    };
    const dest_e: u32 = ((w1 & 7) << 1) | (h >> 31);
    const ybit = try x19AluYBit(state, bundle);
    if (dest_e != 0) state.e[dest_e] = val;
    ybit.write(state);
}

/// x19alu's p write (858; 851 and 857 saw it clear with e = 0, Y:0 odd on the unit):
/// p<w2[17:14]> <- !(Y:[e<w3[28:25]>] & 1), as ytst / xst (852); w2[0] = 1 skips it.  e
/// with bit 15 set is unmeasured (852): refused.  Read before the bundle's writes.
const PWrite = struct {
    pd: u32,
    v: u8,
    fn write(self: PWrite, state: *State) void {
        if (self.pd != 0) state.p[self.pd] = self.v;
    }
};

fn x19AluYBit(state: *State, bundle: []const u32) RunError!PWrite {
    const w2 = bundle[2];
    const pd: u32 = (w2 >> 14) & 0xF;
    if (pd == 0 or w2 & 1 == 1) return .{ .pd = 0, .v = 0 };
    const addr: u32 = state.e[(bundle[3] >> 25) & 0xF];
    if (addr & 0x8000 != 0) return RunError.UnknownForm;
    return .{ .pd = pd, .v = @intFromBool((state.getY(addr) orelse 0) & 1 == 0) };
}

/// x19alu's two X writes (fact 533), both from X = X:[A<w2[26:22]>]: s<w2[7:4]> <- X and
/// s<w2[30:27]> <- mux w2[3:1]: 5 X, 4 X[15:0] << 7 (884), 1 the stale yd, 0 zero (others OPEN).
/// Two writes to one s are refused.
fn x19AluX(state: *State, w2: u32, alu_dest: u32) RunError!struct { x: u32, muxed: u32 } {
    const d1: u32 = (w2 >> 4) & 0xF;
    const d2: u32 = (w2 >> 27) & 0xF;
    if ((d1 != 0 and (d1 == d2 or d1 == alu_dest)) or (d2 != 0 and d2 == alu_dest)) return RunError.UnknownForm;
    const x: u32 = if (d1 == 0 and d2 == 0) 0 else state.readX(state.readA((w2 >> 22) & 0x1F)) orelse 0;
    const muxed: u32 = switch ((w2 >> 1) & 7) {
        0 => 0,
        1 => state.yd,
        // 884: X[15:0] << 7 kept over 24 bits (0x8978AE gives 0x3C5700), not shl7's 16.
        4 => (x & 0xFFFF) << 7,
        5 => x,
        else => return RunError.UnknownForm,
    };
    return .{ .x = x, .muxed = muxed };
}

/// x19alu mode 0xE (1226), a = s<w2[21:18]>, b = s<w1[19:16]>, 24 bits; k = w1[23:20] is the
/// shift amount and select constant of ops 8, 12-14, 16-21, 26, 30 (1229; 1226 had k = 6).
/// Ops 22, 23, 31 are OPEN, refused.  Shifts by b go left for b < 0; magnitudes past 23 and
/// rotations outside -23..23 are refused, except that b >= 24 empties the logical shifts
/// (b = 0xA23 measured).
fn x19ModeE(code: u32, a: i64, b: i64, k: u32) RunError!i64 {
    const ua: i64 = a & M24;
    const kk: u6 = @intCast(k);
    const half: i64 = if (k == 0) 0 else @as(i64, 1) << @intCast(k - 1);
    const sel: i64 = if (a < 0) b else a;
    const lo: i64 = -(@as(i64, 1) << 23);
    const hi: i64 = (@as(i64, 1) << 23) - 1;
    return switch (code) {
        8 => if (a < 0) @as(i64, k) else a,
        12 => @max(lo, @min(hi, sel << kk)),
        13 => (sel + half) >> kk,
        14 => blk: {
            const v: i64 = if (a < 0) @as(i64, k) else a;
            break :blk if (b >= 24) 0 else if (b >= 0) v >> @intCast(b) else if (b > -24) v << @intCast(-b) else RunError.UnknownForm;
        },
        16, 18 => a << kk,
        17 => @max(lo, @min(hi, a << kk)),
        19 => a >> kk,
        20 => (a + half) >> kk,
        21, 26 => ua >> kk,
        30 => (ua + half) >> kk,
        0, 1, 2, 27 => 0,
        3 => -a,
        4, 28 => @max(-(@as(i64, 1) << 23), @min((@as(i64, 1) << 23) - 1, -a)),
        5, 7, 9, 11 => a,
        6, 10 => if (a < 0) b else a,
        15, 25 => if (b >= 24) 0 else if (b >= 0) ua >> @intCast(b) else if (code == 25) 0 else if (b > -24) (ua << @intCast(-b)) & M24 else RunError.UnknownForm,
        24 => if (b > -24 and b < 24) blk: {
            const rot: u5 = @intCast(@mod(b, 24));
            break :blk if (rot == 0) ua else ((ua << rot) | (ua >> @intCast(24 - @as(u6, rot)))) & M24;
        } else RunError.UnknownForm,
        29 => if (a >= 0) -a else -(@as(i64, 1) << 23),
        else => RunError.UnknownForm,
    };
}

/// The x19alu ops in modes 8 and 0xA (fact 454, one operand pair): mode 0xA is mode 8
/// with b = 0, except that the ops mode 8 leaves unwritten give a. Null is no write. Rows that
/// pass a through may be shifts by an amount that was 0 in the measured pair (OPEN).
fn x19ModeOp(code: u32, a: i64, b: i64, on_a: bool) ?i64 {
    return switch (code) {
        0...5, 11...15 => a + b,
        9, 10, 28 => a,
        6, 7, 8, 26, 27 => 0,
        16, 17 => b - a,
        20, 21 => -(a + b) - 2,
        else => if (on_a) a else null, // 18, 19, 22-25, 29-31
    };
}

fn execX19E(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    // e<w1[23:20]> <- head[20:5]; s<head[24:21]> <- source picked by w1[14:12].
    const e_imm: u32 = (head >> 5) & 0xFFFF;
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const dest_s: u32 = (head >> 21) & 0xF;
    const mux: u32 = (w1 >> 12) & 0x7;
    if (dest_e != 0) state.e[dest_e] = e_imm;
    const v: u32 = switch (mux) {
        2 => blk: {
            const e_src: u32 = (w2 >> 4) & 0xF;
            break :blk state.e[e_src];
        },
        else => return RunError.UnknownForm,
    };
    if (dest_s != 0) state.s[dest_s] = v;
}

fn execX19Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w1 = bundle[1];
    const w3 = bundle[3];
    const fn_op: u32 = (w1 >> 24) & 0xF;
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    const x_e: u32 = (w3 >> 25) & 0xF;
    const y_r: u32 = (w3 >> 11) & 0xF;
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    // The AGU10 value feeds e, R and s mux 1; mux 2 (636) has its own function table, so a
    // bundle using only mux 2 does not need AGU10[fn] to be known.
    const needs_v = dest_e != 0 or dest_r != 0 or (bundle[1] >> 12) & 7 == 1;
    const v = if (needs_v) try agu10Eval(fn_op, x_val, y_val) else 0;
    // w2[24] = 1: the e destination takes #head[20:5] (fact 270).
    const e_val: u32 = if ((bundle[2] >> 24) & 1 == 1) (bundle[0] >> 5) & 0xFFFF else v;
    const s_val = try x19AguS(state, bundle, v);
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_r != 0) state.r[dest_r] = v;
    state.s[(bundle[0] >> 21) & 0xF] = s_val;
    // 1346: x19k's A slot (885) runs here too: A<{w1[2:0], head[31]}> <- #head[20:5] while
    // w1[3] = 0, after the reads (80c00019 02142005 01000010 00000004 cleared A11, 1340's word
    // loaded A11 <- 0x1A1A).
    const a_idx: u32 = ((w1 & 7) << 1) | (bundle[0] >> 31);
    if ((w1 >> 3) & 1 == 0 and a_idx != 0) state.setA(a_idx, (bundle[0] >> 5) & 0xFFFF);
}

/// x19agu's s<head[24:21]> source, mux w1[14:12] (fact 532): 0 zero, 1 the AGU value, 4
/// (X << 7)[15:0], 5 X, with X = X:[A<w2[21:17]>], or the stale yd latch when w3[1] = 0.  The
/// other muxes are OPEN.
fn x19AguS(state: *State, bundle: []const u32, agu: u32) RunError!u32 {
    const mux: u32 = (bundle[1] >> 12) & 7;
    if (mux == 0 or mux == 6) return 0; // 6: 640
    if (mux == 1) return agu;
    if (mux == 2) {
        // 636: (w2[25] ? AGU10 : AGU10Q)[w1[27:24]](x = e<w3[28:25]>, y = R<w3[14:11]>,
        // q = e<w2[7:4]>); index 0 reads 0.  w2[24] inert here.
        const fn_op: u32 = (bundle[1] >> 24) & 0xF;
        const xi: u32 = (bundle[3] >> 25) & 0xF;
        const yi: u32 = (bundle[3] >> 11) & 0xF;
        const qi: u32 = (bundle[2] >> 4) & 0xF;
        const x: u32 = if (xi == 0) 0 else state.e[xi];
        const y: u32 = if (yi == 0) 0 else state.r[yi];
        if ((bundle[2] >> 25) & 1 == 1) return agu10Eval(fn_op, x, y);
        return agu10qEval(fn_op, x, y, if (qi == 0) 0 else state.e[qi]);
    }
    if (mux == 3) {
        // 637: Y:[e<w3[28:25]>][7:0] << 8, only with w2[26] = 1, w2[16] = 0, w3[1] = 0.
        if ((bundle[2] >> 26) & 1 != 1 or (bundle[2] >> 16) & 1 != 0 or (bundle[3] >> 1) & 1 != 0) return RunError.UnknownForm;
        return ((state.getY(state.e[(bundle[3] >> 25) & 0xF]) orelse 0) & 0xFF) << 8;
    }
    if (mux != 4 and mux != 5) return RunError.UnknownForm;
    const x: u32 = if ((bundle[3] >> 1) & 1 == 0) state.yd else state.readX(state.readA((bundle[2] >> 17) & 0x1F)) orelse 0;
    return if (mux == 4) shl7(x) else x;
}

fn execX19Imm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];

    const head_31_29: u32 = (head >> 29) & 0x7;
    const w1_0: u32 = w1 & 0x1;
    const dest_e: u32 = ((w1_0 << 3) | head_31_29) & 0xF;
    const x_src: u32 = (w3 >> 25) & 0xF;
    const y_src: u32 = (head >> 25) & 0xF;
    const fn_op: u32 = (w1 >> 1) & 0xF;
    const imm: u32 = (w2 >> 15) & 0xFFFF;

    // fn 0 (x, fact 272) and fn 10 (y + i) are the measured cases.
    const v: u32 = switch (fn_op) {
        0 => state.e[x_src] & 0xFFFF,
        10 => ((if (y_src == 0) 0 else state.r[y_src]) +% imm) & 0xFFFF,
        // 1031: fn 11 is y - i (R5 - 4 measured; e3 does not enter).
        11 => ((if (y_src == 0) 0 else state.r[y_src]) -% imm) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    // 891: R<w1[16:13]> <- Y:[e<w3[28:25]>] with w2[3] = 1, w2[4] = w2[14] = 0 (flips killed
    // it; w3[29] is the class bit); s<head[24:21]> takes v as e does.  s<w1[23:20]> (X:0 seen)
    // is OPEN.
    if ((w1 >> 20) & 0xF != 0) return RunError.UnknownForm;
    const dest_r: u32 = (w1 >> 13) & 0xF;
    const r_on = dest_r != 0 and (w2 >> 3) & 1 == 1 and (w2 >> 4) & 1 == 0 and (w2 >> 14) & 1 == 0;
    const r_val: u32 = if (r_on) (state.getY(state.e[x_src]) orelse 0) & 0xFFFF else 0;
    // 1532 (ck17, census t1): with w2[3] = 1 and no R dest the Y word takes v's place: a0000019 00040600
    // 80002028 27e08000 (fn 0) writes e5 <- Y:[e3] (route 0xE0, stale in the census), not e3.  INFERRED from
    // that word.
    const y_to_e = dest_r == 0 and (w2 >> 3) & 1 == 1 and (w2 >> 4) & 1 == 0 and (w2 >> 14) & 1 == 0;
    const ev: u32 = if (y_to_e) (state.getY(state.e[x_src]) orelse 0) & 0xFFFF else v;
    const p_dest: u32 = (w1 >> 9) & 0xF;
    const flag = try x19ImmFlag(state, bundle);
    const dest_s: u32 = (head >> 21) & 0xF;
    if (dest_e != 0) state.e[dest_e] = ev;
    if (dest_s != 0) state.s[dest_s] = ev;
    if (r_on) state.r[dest_r] = r_val;
    if (flag) |f| state.p[p_dest] = f;
}

/// 1838 (kits 630, 632): p<w1[12:9]> <- a signed 16-bit compare, code w3[23:20], read before the bundle's writes.
/// w2[13] = 1: A<w3[19:15]> against #{w3[4:0], w2[31]}, codes A to F as >= < > <= != ==, each at 20, 21, 22 and
/// 0x8000 against 21.  w2[13] = 0: R<h[28:25]> against A<w3[19:15]>: 8 <= (632), A != (1488), B == (1811), D >=
/// (1557: R2 against A4).  The other codes compare something else (632's rows: some read R<h[28:25]> with w2[13] = 1
/// too) and constants over 63 are unmeasured: both refuse.  a0000019 00040600 .. rules out w1[17] as the selector:
/// its p3 is A1 != 1 (1532 and the packets' saved flag, A1 0).
fn x19ImmFlag(state: *State, bundle: []const u32) RunError!?u8 {
    const w1 = bundle[1];
    const w3 = bundle[3];
    if ((w1 >> 9) & 0xF == 0) return null;
    const code = (w3 >> 20) & 0xF;
    const a = sx16(state.readA((w3 >> 15) & 0x1F));
    if ((bundle[2] >> 13) & 1 == 1) {
        if (w3 & 0x7FE0 != 0) return RunError.UnknownForm;
        const c: i32 = @intCast((w3 & 0x1F) << 1 | bundle[2] >> 31);
        return @intFromBool(switch (code) {
            0xA => a >= c,
            0xB => a < c,
            0xC => a > c,
            0xD => a <= c,
            0xE => a != c,
            0xF => a == c,
            else => return RunError.UnknownForm,
        });
    }
    const r = sx16(state.r[(bundle[0] >> 25) & 0xF]);
    return @intFromBool(switch (code) {
        0x8 => r <= a,
        0xA => r != a,
        0xB => r == a,
        0xD => r >= a,
        else => return RunError.UnknownForm,
    });
}

/// 1839: the sum beside a store; h[25] = 0 is only seen with 1c000019 10048141 and its sister.
fn isX19SumStore(bundle: []const u32) bool {
    return bundle.len == 4 and bundle[0] & 0x7DFFFFFF == 0x1C000019 and bundle[1] & 0x0FFF7000 == 0x00040000 and
        bundle[2] & ~@as(u32, 0x1F << 17) == 0x00C00000 and bundle[3] & ~@as(u32, 0x000F8078) == 0;
}

/// 1839 (kits 630, 631: 52 of 52, twelve register sets): X:[A<w2[21:17]>] <- s<w1[31:28]>; s<w1[11:8]> <-
/// s<w3[6:3]> + s<w1[7:4]>, or minus it with w1[15] = 1, held to 24 bits (1750); A<{w1[3:0], h[31]}> <-
/// A<w3[19:15]> + 1.  Every operand is read before the writes.
fn execX19SumStore(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w3 = bundle[3];
    const a = state.s[(w3 >> 3) & 0xF];
    const b = state.s[(w1 >> 4) & 0xF];
    const sum = if ((w1 >> 15) & 1 == 1) sub1613(a, b) else add1613(a, b);
    const next = (state.readA((w3 >> 15) & 0x1F) +% 1) & 0xFFFF;
    state.putX(gpa, state.readA((bundle[2] >> 17) & 0x1F), state.s[w1 >> 28] & M24) catch return RunError.OutOfMemory;
    state.s[(w1 >> 8) & 0xF] = sum;
    state.setA((w1 & 0xF) << 1 | bundle[0] >> 31, next);
}

fn execX19RAgua(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w3 = bundle[3];
    const dest_r: u32 = (w3 >> 7) & 0xF;
    const x_val: u32 = state.readA((w3 >> 15) & 0x1F);
    // Only fn 0 with w3[14:0] = 0 is measured: x + 1 (w2[31] is the class
    // bit here, not an i bit, per own-x19ragua's 0x346).
    if (((w3 >> 20) & 0x1F) != 0 or (w3 & 0x7F) != 0) return RunError.UnknownForm;
    if (dest_r != 0) state.r[dest_r] = (x_val +% 1) & 0xFFFF;
}

/// x19mac (fact 145, 312, 384-386), one bundle, every read before any write
/// (the multiply sees the old s when the head ALU writes it: measured 2026-11-06).
///   head ALU, w1 class 010/101: s<h[18:15]> <- ALU05[h[10:5]](s<h[14:11]>, s<h[29:26]>)
///   multiply, op w1[13:11] (0 -> 0, 4 -> P; others OPEN), x = s<w2[8:5]>, y = s<w2[4:1]>
///   (24-bit signed): P = low16(xy), doubled when w1[17] = 0; e<w1[6:3]> <- P (0 unless
///   w2[24]), R<w3[10:7]> <- P (0 if w2[28]); s<w2[12:9]> <- floor(xy / 2^24) (w1[17] = 1)
///   or floor(xy / 2^23 + 1/2) (w1[17] = 0, w1[15] = 1)
///   A slot: A<w2[20:17]> <- agu_xr(w3[24:20], A<w3[19:15]>, R<w3[14:11]>); dest 0 is no
///   write and A0 reads 0.  X store (w2[23:22] = 3, 312 / 384): X:[A<{w1[2:0], h[31:30]}>] <-
///   sx24 s<{w2[0], w1[31:29]}>, read before the writes.
fn execX19Mac(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const op: u32 = (w1 >> 11) & 0x7;
    if (op != 0 and op != 4) return RunError.UnknownForm;
    // w1[16] = 1 gives d + x instead (312, OPEN): refused.
    if ((w1 >> 16) & 1 == 1) return RunError.UnknownForm;
    // X store (312, 384): w2[23:22] = 11 stores sx24 s<{w2[0], w1[31:29]}> at X:[A<{w1[2:0],
    // h[31:30]}>] as-is, both read before the bundle's writes; the store's own A step is
    // unmeasured (none seen).
    const x_on = (w2 >> 22) & 3 == 3;
    // 521: w2 = 0x80C80000 (store on, w2[31] = 1) wedged twice; w2[31] is necessary to it.
    if (x_on and w2 >> 31 == 1) return RunError.UnknownForm;
    const x_addr: u32 = state.readA(((w1 & 7) << 2) | (bundle[0] >> 30));
    const x_val: u32 = state.s[((w2 & 1) << 3) | (w1 >> 29)] & M24;
    const xs: u32 = (w2 >> 5) & 0xF;
    const ys: u32 = (w2 >> 1) & 0xF;
    const x: i64 = if (xs == 0) 0 else sx24(state.s[xs]);
    const y: i64 = if (ys == 0) 0 else sx24(state.s[ys]);
    const prod: i64 = x * y;
    const wide = (w1 >> 17) & 1 == 1;
    const p: u32 = if (op == 4) @as(u32, @truncate(@as(u64, @bitCast(if (wide) prod else 2 * prod)))) & 0xFFFF else 0;

    const hi_s: u32 = (w2 >> 9) & 0xF;
    var hi: u32 = 0;
    if (hi_s != 0) {
        if (op != 4) return RunError.UnknownForm;
        // w1[17] = 0: w1[15] = 1 rounds half up, 0 truncates (312); sat: 402.
        const h: i64 = if (wide) prod >> 24 else if ((w1 >> 15) & 1 == 1) @min(roundShr(prod, 23), 0x7FFFFF) else @min(prod >> 23, 0x7FFFFF);
        hi = @as(u32, @truncate(@as(u64, @bitCast(h)))) & M24;
    }
    const a_dest: u32 = (w2 >> 17) & 0xF;
    const a_val: u32 = aguXrEval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), state.r[(w3 >> 11) & 0xF]);

    const cls: u32 = w1 >> 29;
    // Classes 010, 011 and 101 run the head ALU (384, 807).
    if (cls == 2 or cls == 3 or cls == 5) try execAlu(gpa, state, bundle[0]);

    // 1561 (kit 411): w2[24] = 0 leaves e<w1[6:3]> alone (00000019 0002a068 22000062 da000200 kept e13, two
    // seed sets), where 0 was assumed.
    if ((w2 >> 24) & 1 == 1) state.e[(w1 >> 3) & 0xF] = p;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    // 1561 (kit 411): with w2[28] = 1, R<w3[10:7]> <- e<w3[28:25]> + R<w3[14:11]> (005001d9 0002a038 ..: R5
    // <- e13; 00000019 0002a360 ..: R5 <- e7 + R5), the "0" seen before being e0 + R0.
    const r_sum: u32 = (state.e[(w3 >> 25) & 0xF] +% state.r[(w3 >> 11) & 0xF]) & 0xFFFF;
    if (dest_r != 0) state.r[dest_r] = if ((w2 >> 28) & 1 == 1) r_sum else p;
    if (hi_s != 0) state.s[hi_s] = hi;
    if (a_dest != 0) state.setA(a_dest, a_val);
    if (x_on) state.putX(gpa, x_addr, x_val) catch return RunError.OutOfMemory;
}

/// x19aagu (fact 144, 152, 335, 341, 342), every slot reading before any writes:
///   T = agu_xr[w3[24:20]](x = A<w3[19:15]>, r = R<h[30:27]>), i = 2*w3[14:0] | w2[31];
///   A<w1[7:3]> <- T + i when w1[25] (fn 21: only A0, discarded);
///   A<w1[20:16]> <- T (fn 21: x - i), or s<w2[21:18]> with w1[15];
///   e<{w1[2:0], h[31]}> <- s<w2[21:18]>;
///   X:[A<w2[26:22]>] <- sx24 s<w1[24:21]> when w1[8] and w1[10];
///   R<w1[14:11]> <- (w2[13] ? AGU10 : table B)[w1[31:28]](x = e<w3[28:25]>, y = R<h[30:27]>,
///     i = h[26:11]);
///   e<w2[3:0]> <- w2[13] = 0: table B, + i on fn 12-15; w2[13] = 1: e<w2[7:4]> - 1 on fn < 12,
///     else E1[fn - 12] (measured with w2[7:4] = 0 only);
///   s<w2[30:27]> <- Y:[e<w3[28:25]>][7:0] << 8 when w2[12:11] = 2 (the other muxes OPEN).
/// w1[26] = 0 wedges.
fn execX19Aagu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    if ((w1 >> 26) & 1 == 0) return RunError.UnknownForm;
    const fn_a: u32 = (w3 >> 20) & 0x1F;
    const x: u32 = state.readA((w3 >> 15) & 0x1F);
    const ry: u32 = state.r[(h >> 27) & 0xF];
    const i: u32 = ((w3 & 0x7FFF) << 1) | (w2 >> 31);
    const t: u32 = aguXrEval(fn_a, x, ry);
    const s_src: u32 = state.s[(w2 >> 18) & 0xF];

    const main_dest: u32 = if ((w1 >> 25) & 1 == 1) (w1 >> 3) & 0x1F else 0;
    if (fn_a == 21 and main_dest != 0) return RunError.UnknownForm;
    const main_val: u32 = (t +% i) & 0xFFFF;
    const copy_dest: u32 = (w1 >> 16) & 0x1F;
    const copy_val: u32 = if ((w1 >> 15) & 1 == 1) s_src else if (fn_a == 21) (x -% i) & 0xFFFF else t;
    const e2_dest: u32 = ((w1 & 7) << 1) | (h >> 31);

    const st_on = (w1 >> 8) & 1 == 1 and (w1 >> 10) & 1 == 1;
    if (!st_on and ((w1 >> 8) & 1 == 1 or (w1 >> 10) & 1 == 1)) return RunError.UnknownForm;
    const st_addr: u32 = state.readA((w2 >> 22) & 0x1F);
    const st_val: u32 = sx16To24(state.s[(w1 >> 21) & 0xF]);

    const fn_r: u32 = w1 >> 28;
    const ex: u32 = state.e[(w3 >> 25) & 0xF];
    const ri: u32 = (h >> 11) & 0xFFFF;
    const use10 = (w2 >> 13) & 1 == 1;
    const r_dest: u32 = (w1 >> 11) & 0xF;
    const r_val: u32 = if (r_dest == 0) 0 else if (use10) try agu10IEval(fn_r, ex, ry, ri) else x19aaguB(fn_r, ex, ry, ri);
    const e1_dest: u32 = w2 & 0xF;
    const e1_val: u32 = if (e1_dest == 0) 0 else if (use10) blk: {
        if (fn_r < 12) break :blk (state.e[(w2 >> 4) & 0xF] -% 1) & 0xFFFF;
        if ((w2 >> 4) & 0xF != 0) return RunError.UnknownForm;
        break :blk switch (fn_r) {
            12 => (ry +% ri) & 0xFFFF,
            13 => (ex +% ry +% ri) & 0xFFFF,
            14 => ((ry >> 1) +% ri) & 0xFFFF,
            else => ry >> 1,
        };
    } else (x19aaguB(fn_r, ex, ry, ri) +% (if (fn_r >= 12) ri else 0)) & 0xFFFF;
    if (e1_dest != 0 and e1_dest == e2_dest) return RunError.UnknownForm;

    const sd: u32 = (w2 >> 27) & 0xF;
    const yv: u32 = if (sd == 0) 0 else (state.getY(try yAddrE(state, (w3 >> 25) & 0xF)) orelse 0) & 0xFFFF;
    const sv: ?u32 = if (sd == 0) null else switch ((w2 >> 11) & 3) {
        2 => (yv & 0xFF) << 8,
        else => return RunError.UnknownForm,
    };

    if (st_on) state.putX(gpa, st_addr, st_val) catch return RunError.OutOfMemory;
    if (main_dest != 0) state.setA(main_dest, main_val);
    if (copy_dest != 0) state.setA(copy_dest, copy_val);
    if (r_dest != 0) state.r[r_dest] = r_val;
    if (e1_dest != 0) state.e[e1_dest] = e1_val;
    if (e2_dest != 0) state.e[e2_dest] = s_src & 0xFFFF;
    if (sv) |v| {
        state.s[sd] = v;
        state.yd = yv; // 571
    }
}

/// x19aagu's table B (fact 342, 343): AGU10B with i at 8, 10 and 11.
fn x19aaguB(fn_op: u32, x: u32, y: u32, i: u32) u32 {
    const v: u32 = switch (fn_op & 0xF) {
        0 => x,
        1 => y,
        2, 9 => 0,
        3 => 0 -% x,
        4, 13 => 0 -% y,
        5 => 1,
        6 => x +% y,
        7 => x -% y,
        8 => i,
        10 => y +% i,
        11 => y -% i,
        12 => y,
        14 => y +% 1,
        else => y -% 1,
    };
    return v & 0xFFFF;
}

fn execX19Ld(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];

    const dest_s: u32 = (w2 >> 10) & 0xF;
    const dest_e_half: u32 = w1 & 0x7;
    const head31: u32 = (head >> 31) & 0x1;
    const dest_e: u32 = (2 * dest_e_half + head31) & 0xF;
    const y_src_e: u32 = (w3 >> 25) & 0xF;
    const fn_op: u32 = (w1 >> 7) & 0xF;

    // w1 outside its operand fields: w1[3] set, the rest clear.  w1[20] and w1[5] write an A
    // (from the last X access's index) and grow the e step on later loads (793): refused.
    if (w1 & ~@as(u32, 0x0787) != 0x8) return RunError.UnknownForm;
    // An st.wr with 0..2 bundles between it and the load stalls it on silicon (804); 3..6 are
    // unmeasured, 7 completes.
    if (state.since_st_wr < 7) return RunError.UnknownForm;

    // 1) Load from Y memory using the pre-state element register, sign-extended (705).
    const src_e_val: u32 = if (y_src_e == 0) 0 else state.e[y_src_e];
    const loaded: u32 = sx16To24((state.getY(src_e_val) orelse 0) & 0xFFFF);
    state.s[dest_s] = loaded;

    // 2) AGU update: feed the same source register as x and y, then write back.
    const new_e = try agu10Eval(fn_op, src_e_val, src_e_val);
    state.e[dest_e] = new_e;

    // No store (707: 143's Y write came from its program's own trailing st.y).
    _ = gpa;
}

test "0x19 op 23: a negative count is a rounded right shift; left shifts saturate both ways" {
    try testing.expectEqual(@as(i64, 0x700), shift23(7, 8)); // own-x19alu
    try testing.expectEqual(@as(i64, 0x71), shift23(0x708, -4));
    try testing.expectEqual(@as(i64, -0x70), shift23(-0x708, -4));
    try testing.expectEqual(@as(i64, 0x7FFFFF), shift23(0x400000, 2));
    try testing.expectEqual(@as(i64, -0x800000), shift23(-0x400000, 2));
    try testing.expectEqual(@as(i64, -16), shift23(-1, 4));
    // 515 (own-x19shrfar and its sweep): counts past 23 shift fully out, no wrap mod 32 or 64
    for ([_]i64{ 0x7FFFFF, 0x400000, -0x400000, -1, -0x800000 }) |a| {
        for ([_]i64{ -24, -25, -31, -32, -40, -64 }) |b| try testing.expectEqual(@as(i64, 0), shift23(a, b));
        for ([_]i64{ 24, 40 }) |b| try testing.expectEqual(@as(i64, if (a > 0) 0x7FFFFF else -0x800000), shift23(a, b));
    }
}

test "x19.alu #23 with a negative count register shifts right, rounded" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x708;
    state.s[6] = 0xFFFFFC; // -4
    const b_alu = try asm_mod.assembleOne("x19.alu s7, s3, s6, #23");
    const b_halt = try asm_mod.assembleOne("x17.halt");
    var buf: [16]u32 = undefined;
    @memcpy(buf[0..b_alu.len], b_alu.slice());
    @memcpy(buf[b_alu.len .. b_alu.len + b_halt.len], b_halt.slice());
    _ = try runLinear(testing.allocator, &state, buf[0 .. b_alu.len + b_halt.len]);
    try testing.expectEqual(@as(u32, 0x71), state.s[7]);
}

test "x19 xrd writes A<h[29:25]> <- AGU3 after its read (fact 654)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[4] = 0x45;
    state.a[8] = 0x48;
    state.a[6] = 0x60;
    try state.putX(testing.allocator, 0x48, 0x77);
    try state.putX(testing.allocator, 0x60, 0x222);
    // 08e00019 08028002 80003000 60530554: s7 <- X:[A8], A4 <- A6 (fn 5).
    try executeBundle(testing.allocator, &state, &.{ 0x08e00019, 0x08028002, 0x80003000, 0x60530554 });
    try testing.expectEqual(@as(u32, 0x77), state.s[7]);
    try testing.expectEqual(@as(u32, 0x60), state.a[4]);
}

test "x19k beside its X store loads A with the store pointer + 1 (fact 994)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[10] = 0x2A0;
    try executeBundle(testing.allocator, &state, &.{ 0x800213f9, 0x80140000, 0x01d40000, 0x00050000 });
    try testing.expectEqual(@as(u32, 0x2A1), state.a[1]);
    try testing.expectEqual(@as(u32, 0x2A0), state.a[10]);
    try testing.expectEqual(@as(u32, 0x109F), state.e[1]);
}

test "the getb x19 reads w1[23:20] + 1 stream bits into s<w1[27:24]> (facts 1014, 1015)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.stream.appendSlice(testing.allocator, &.{ 0x11, 0x22 });
    state.stream_on = true;
    state.stream_bit = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00000419, 0x53304000, 0x81008701, 0x81E78000 });
    try testing.expectEqual(@as(u32, 8), state.s[3]);
    state.stream_bit = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00000419, 0x55504000, 0x81008701, 0x81E78000 });
    try testing.expectEqual(@as(u32, 0x22), state.s[5]);
    try testing.expectEqual(@as(usize, 9), state.stream_bit);
}

test "x19 20000019 steps e2 back by R4 (fact 1025)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.r[4] = 0x3004;
    try executeBundle(testing.allocator, &state, &.{ 0x20000019, 0x49E803A9, 0x00000000, 0xE4000001 });
    try testing.expectEqual(@as(u32, 0xE01C), state.e[2]);
}

test "x19 00000019 00100129 loads s1 from Y:[e2] and steps e2 (fact 1027)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1030;
    try state.putY(testing.allocator, 0x1030, 0xE203);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00100129, 0x00000400, 0xE4000403 });
    try testing.expectEqual(@as(u32, 0xE203), state.s[1]);
    try testing.expectEqual(@as(u32, 0x1031), state.e[2]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xFFF00129, 0x00000403, 0xE4000403 });
    try testing.expectEqual(@as(u32, 0x1032), state.e[2]);
}

test "x19imm fn 11 is y - i, its R load from the old e (fact 1031)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[5] = 0x10;
    state.e[3] = 0x1040;
    try state.putY(testing.allocator, 0x1040, 0xE204);
    try executeBundle(testing.allocator, &state, &.{ 0x6A000019, 0x00070816, 0x00022008, 0x27D38000 });
    try testing.expectEqual(@as(u32, 0x000C), state.e[3]);
    try testing.expectEqual(@as(u32, 0xE204), state.r[8]);
}

test "x19imm sets a flag from an A register against a constant (fact 1838)" {
    // Kit 632: codes A to F at 20, 21, 22 and 0x8000 against 21.
    const want = [6][4]u8{ .{ 0, 1, 1, 0 }, .{ 1, 0, 0, 1 }, .{ 0, 0, 1, 0 }, .{ 1, 1, 0, 1 }, .{ 1, 0, 1, 1 }, .{ 0, 1, 0, 0 } };
    for (want, 0xA..) |row, code| for (row, [_]u32{ 20, 21, 22, 0x8000 }) |w, v| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(5, v);
        state.p[1] = 1 - w;
        try executeBundle(testing.allocator, &state, &.{ 0x2C000019, 0x00060216, 0x80022000, 0x2102800A | @as(u32, @intCast(code)) << 20 });
        try testing.expectEqual(w, state.p[1]);
    };
}

test "x19imm sets a flag from an R register against an A register (fact 1838)" {
    const Case = struct { w: [4]u32, p: u4, r: u4, a: u5 = 0, av: u32 = 0, v: [3]u32, want: [3]u8 };
    const cases = [_]Case{
        .{ .w = .{ 0x06000019, 0x00046200, 0x00000008, 0x37800000 }, .p = 1, .r = 3, .v = .{ 0, 1, 0x8000 }, .want = .{ 1, 0, 1 } },
        .{ .w = .{ 0x18000019, 0x00045000, 0x00000008, 0x27A00000 }, .p = 8, .r = 12, .v = .{ 0, 1, 0x8000 }, .want = .{ 0, 1, 1 } },
        .{ .w = .{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 }, .p = 2, .r = 2, .v = .{ 0, 1, 0x8000 }, .want = .{ 1, 0, 0 } },
        .{ .w = .{ 0x04000019, 0x00058C00, 0x00000008, 0x29D20000 }, .p = 6, .r = 2, .a = 4, .av = 0x400, .v = .{ 0x3FF, 0x400, 0x8000 }, .want = .{ 0, 1, 0 } },
        .{ .w = .{ 0x04000019, 0x00058C00, 0x00000008, 0x29D20000 }, .p = 6, .r = 2, .a = 4, .av = 5, .v = .{ 0x3FF, 0x400, 0x8000 }, .want = .{ 1, 1, 0 } },
    };
    for (cases) |c| for (c.v, c.want) |v, w| {
        var state = State{};
        defer state.deinit(testing.allocator);
        if (c.a != 0) state.setA(c.a, c.av);
        state.r[c.r] = v;
        state.p[c.p] = 1 - w;
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(w, state.p[c.p]);
    };
}

test "00000019 08000a40 .. sets p5 unless A9 is 15 (fact 1838)" {
    for ([_][2]u32{ .{ 15, 0 }, .{ 14, 1 }, .{ 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(9, c[0]);
        state.p[5] = @intCast(1 - c[1]);
        try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x08000A40, 0x80002000, 0x21E48007 });
        try testing.expectEqual(c[1], state.p[5]);
    }
}

test "x19imm refuses a flag compare no kit has read (fact 1838)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x2C000019, 0x00060216, 0x80022000, 0x2132800A }));
}

test "x19a3 steps a second A register by the constant beside its load (fact 1841)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(9, 0x290);
    state.setA(14, 0x2E0);
    try state.putX(testing.allocator, 0x290, 0x0E0009);
    try executeBundle(testing.allocator, &state, &.{ 0x41000019, 0x0B828002, 0x00003000, 0x60548001 });
    try testing.expectEqual(@as(u32, 0x0E0009), state.s[8]);
    try testing.expectEqual(@as(u32, 0x292), state.readA(14));
    try testing.expectEqual(@as(u32, 0x290), state.readA(9));
}

test "x19 sum beside a store: the store, the sum and the step name their own registers (fact 1839)" {
    // Kit 631's first set: X:[A13] <- s5, s7 <- s3 - s8, A10 <- A5 + 1.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(5, 0x250);
    state.setA(13, 0x2D0);
    state.s[3] = 0x10;
    state.s[5] = 0x123456;
    state.s[8] = 0x30;
    try executeBundle(testing.allocator, &state, &.{ 0x1E000019, 0x50048785, 0x00DA0000, 0x00028018 });
    try testing.expectEqual(@as(?u32, 0x123456), state.getX(0x2D0));
    try testing.expectEqual(@as(u32, 0xFFFFE0), state.s[7]);
    try testing.expectEqual(@as(u32, 0x251), state.readA(10));
    try testing.expectEqual(@as(u32, 0x250), state.readA(5));
}

test "x19imm 6a000019 clears p4 (fact 1036)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(7, 1);
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x6A000019, 0x00070816, 0x00022008, 0x27D38000 });
    try testing.expectEqual(@as(u8, 0), state.p[4]);
}

test "x19 80000019 steps e13 down into R13, and jumps + 0xA33 on p1 (1037, 1484, 1545)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x80000019, 0x28CC020E, 0x000D0000, 0xFA000001 };
    state.e[13] = 0x30;
    state.r[13] = 0xE0;
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0xA33), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x2F), state.e[13]);
    try testing.expectEqual(@as(u32, 0x2F), state.r[13]);
    state.pending_jmp_offset = null;
    state.p[1] = 0;
    state.e[13] = 0x10D0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x10CF), state.e[13]);
    try testing.expectEqual(@as(u32, 0x10CF), state.r[13]);
}

test "x19 9884b9f9 runs s9 <- s6 - s7 and branches back on p3 (facts 1047, 1086)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x9884B9F9, 0x3F9C0002, 0x80D40001, 0xC0050001 };
    state.s[6] = 0x623;
    state.s[7] = 0x723;
    state.a[10] = 0x2A0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0xFFFF00), state.s[9]);
    try testing.expectEqual(@as(u32, 0x2A1), state.a[10]);
    state.p[3] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, -0x19), state.pending_jmp_offset);
}

test "20000019 49e803a9 .. leaves for the short windows' band edges on p5 (fact 1823)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[5] = p;
        state.e[2] = 0x7F;
        state.r[4] = 0x7F;
        state.r[8] = 0xE;
        try executeBundle(gpa, &state, &.{ 0x20000019, 0x49E803A9, 0x00000000, 0xE4000001 });
        try testing.expectEqual(@as(u32, 0), state.e[2]);
        try testing.expectEqual(@as(u32, 0xE), state.r[8]);
        try testing.expectEqual(@as(?i32, if (p == 1) 0x1908 - 0x68E else null), state.pending_jmp_offset);
    }
}
