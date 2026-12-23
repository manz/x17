//! The x16 to x19 bundles: the words measured whole, then the slots their classes select.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const quarter1802 = num_zig.quarter1802;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const slots_zig = @import("slots.zig");
const byForm = slots_zig.byForm;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const transform_zig = @import("transform.zig");
const add1613 = transform_zig.add1613;
const hi1748 = transform_zig.hi1748;
const mul1748 = transform_zig.mul1748;
const pair1748 = transform_zig.pair1748;
const shift1757 = transform_zig.shift1757;

const x16_zig = @import("x16.zig");
const execStreamRead = x16_zig.execStreamRead;
const execX16Agu = x16_zig.execX16Agu;
const execX16Agu100 = x16_zig.execX16Agu100;
const execX16Agu2 = x16_zig.execX16Agu2;
const execX16AguMul = x16_zig.execX16AguMul;
const execX16AluX = x16_zig.execX16AluX;
const execX16B16 = x16_zig.execX16B16;
const execX16Esa = x16_zig.execX16Esa;
const execX16Hd = x16_zig.execX16Hd;
const execX16Ld = x16_zig.execX16Ld;
const execX16Mac = x16_zig.execX16Mac;
const execX16Mul = x16_zig.execX16Mul;
const execX16Mul2 = x16_zig.execX16Mul2;
const execX16Sh = x16_zig.execX16Sh;
const execX16St2 = x16_zig.execX16St2;
const execX16Xld = x16_zig.execX16Xld;
const execX16Xs = x16_zig.execX16Xs;
const execX16XsA = x16_zig.execX16XsA;
const x16Call = x16_zig.x16Call;
const x16Jump = x16_zig.x16Jump;
const x16YSave = x16_zig.x16YSave;

const x18_zig = @import("x18.zig");
const execX18Br = x18_zig.execX18Br;
const execX18C0 = x18_zig.execX18C0;
const execX18C1 = x18_zig.execX18C1;
const execX18C2 = x18_zig.execX18C2;
const execX18C3 = x18_zig.execX18C3;
const execX18C4 = x18_zig.execX18C4;
const execX18C5 = x18_zig.execX18C5;
const execX18C7 = x18_zig.execX18C7;
const execX18Imm = x18_zig.execX18Imm;
const execX18Mpy = x18_zig.execX18Mpy;
const execX18Xrd = x18_zig.execX18Xrd;
const x18Alu110 = x18_zig.x18Alu110;
const x18PWrite = x18_zig.x18PWrite;

/// The x16 bundles, by the second slot word's class.
pub fn runX16(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    if (bundle.len < 3) return byForm(gpa, state, bundle);
    if (try x16LoopWords(state, bundle)) return;
    if (try x16LoadWords(state, bundle)) return;
    const s1_class: u32 = bundle[1] >> 29;
    const s2_class: u32 = bundle[2] >> 29;
    if ((bundle[1] >> 21) & 7 == 1 and bundle[2] >> 31 == 1 and s2_class & 1 == 0) return x16Call(state, bundle);
    switch (s2_class) {
        0b000 => {
            if (s1_class == 0) return x16Class0(state, bundle);
            if (s1_class == 3) return execX16Xld(state, bundle);
        },
        0b001 => {
            // head[25:11] carrying an ALU05 payload → x16.hd (head-ALU).
            const alu_code: u32 = (head >> 5) & 0x3F;
            const alu_dest: u32 = (head >> 15) & 0xF;
            if (alu_dest != 0 and alu_code != 0) return execX16Hd(gpa, state, bundle);
            return execX16Mul2(gpa, state, bundle);
        },
        0b010 => {
            // 1038: s1 <- 0 and A2 <- A1 + R1.  Only that word.
            if (wordsEq(bundle[0..3], &.{ 0x00200016, 0x42046001, 0x40000080 })) return execX16XsA(state, bundle);
            if (s1_class == 0 or (bundle[1] >> 24) & 1 == 1) return execX16Xs(state, bundle);
        },
        0b011 => return execX16Agu(gpa, state, bundle),
        0b100 => return execX16Agu100(state, bundle),
        0b101 => return if (s1_class == 0) execX16Agu2(state, bundle) else execX16AguMul(state, bundle),
        0b110 => {
            if (s1_class == 0 and (bundle[2] >> 16) & 0x1F <= 7) return execX16Mul(gpa, state, bundle);
            if (s1_class == 1) return execX16Mac(state, bundle);
        },
        else => return x16Class7(gpa, state, bundle),
    }
    return byForm(gpa, state, bundle);
}

/// Both slot words of class 000: a jump, a shift or an X load.
fn x16Class0(state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    if ((head >> 25) & 3 != 3 and (bundle[2] >> 9) & 0x7FFF != 0) return x16Jump(state, bundle);
    // 1573: the offset-0 form with an X load into s<head[24:21]> (a 3-bundle loop with its
    // two delay slots).
    if ((head >> 25) & 3 != 3 and (bundle[2] >> 9) & 0x7FFF == 0 and (head >> 21) & 0xF != 0 and bundle[1] & 0xFFFFFF == 0x005000 and bundle[2] & 0xFFFFFF0F == 8) return x16Jump(state, bundle);
    if ((bundle[2] >> 12) & 1 == 1) return execX16Sh(state, bundle);
    return execX16Ld(state, bundle);
}

/// The second slot word of class 111: saves, stream reads, stores and the ALU.
fn x16Class7(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const s1_class16: u32 = bundle[1] >> 29;
    if (bundle[1] & 0xFF00FFFF == 0 and bundle[2] & 0xFFF7FFF0 == 0xE0370000) return x16YSave(gpa, state, bundle);
    // 1276: 0002f1b6 40140000 e0376101 (S1[30] set) is the same save: Y:[e1] <- s1, then
    // e1 <- #h[20:5] = 0x178D, under two seed sets.  Only that word.
    if (wordsEq(bundle[0..3], &.{ 0x0002F1B6, 0x40140000, 0xE0376101 })) return x16YSave(gpa, state, bundle);
    // 783: head[31] with head[30:25] 0x20-0x22, S1 class 000 with S1[18]: the stream read.
    const code16: u32 = (head >> 25) & 0x3F;
    if (s1_class16 == 0 and code16 >= 0x20 and code16 <= 0x22 and (bundle[1] >> 18) & 1 == 1 and (head >> 31 == 1 or (head == 0x40000016 and bundle[1] & ~@as(u32, 0xF) == 0x00040000))) return execStreamRead(state, bundle);
    // 778: S1[18] with S2 & 0xE0050000 = 0xE0040000 is b16 under S1 classes other than
    // 000; class 000 keeps x16alu (563, 571 measured bundles match the same pattern).
    if (s1_class16 != 0 and ((bundle[1] >> 18) & 1 == 1 and bundle[2] & 0xE0050000 == 0xE0040000)) return execX16B16(gpa, state, bundle);
    if (s1_class16 == 1) return execX16B16(gpa, state, bundle);
    if (s1_class16 == 3) return execX16St2(gpa, state, bundle);
    // 1250: S1 class 100 (S1[27:0] = 0x0040000 only) is st2 too: Y:[e1] <- s13, X:[A13] <- s9.
    if (s1_class16 == 4 and bundle[1] & 0x0FFFFFFF == 0x00040000) return execX16St2(gpa, state, bundle);
    // 879: head code 0x0E with S1 mux 110 is its own shape (s / e / A slots).
    if (s1_class16 == 0 and code16 == 0x0E and (bundle[1] >> 12) & 7 == 6) return execX16Esa(state, bundle);
    if (s1_class16 == 0) return execX16AluX(gpa, state, bundle);
    return byForm(gpa, state, bundle);
}

/// Loop jumps and counts measured whole; true when the bundle was one.
fn x16LoopWords(state: *State, bundle: []const u32) RunError!bool {
    const head = bundle[0];
    // 1127-1131: 10000016 00000391 61fee001 writes e2 <- e2 - R2 (operands read first)
    // and jumps to q - 5 after two delay bundles if p2 (only p2 of p1..p15 decides); no p
    // moves.  Only that word.
    if (wordsEq(bundle, &.{ 0x10000016, 0x00000391, 0x61FEE001 })) {
        if (state.p[2] != 0) state.pending_jmp_offset = -5;
        state.e[2] = (state.e[2] -% state.r[2]) & 0xFFFF;
        return true;
    }
    // 1132, 1133: 300001d6 00a04306 60002103 writes e12 <- e6 + R6 and sets p2; both measured sums were
    // positive.  1726 (ck146): a sum of 0 sets it too, for 00000017 56000180 .. falls through after it; a
    // negative sum is refused.  Only that word.
    if (wordsEq(bundle, &.{ 0x300001D6, 0x00A04306, 0x60002103 })) {
        const v: u32 = (state.e[6] +% state.r[6]) & 0xFFFF;
        if (sx16(v) < 0) return RunError.UnknownForm;
        state.e[12] = v;
        state.p[2] = 1;
        return true;
    }
    // 1398 (mk177): 00000016 01181848 80012800 clears R3; every other s / e / R / A and p kept, with p all
    // clear, all set and the program's.  A Y / X side effect is OPEN. 1399 (mk178): it also jumps to q + 0x94
    // after two slots when p9 is set (p all set took it, p all clear and x17's p with p9 clear did not;
    // silicon's program p differs only in p9 and lands at 60156610 4014012a).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000016, 0x01181848, 0x80012800 })) {
        state.r[3] = 0;
        if (state.p[9] != 0) state.pending_jmp_offset = 0x94;
        return true;
    }
    // 1126: 00000016 54640000 4002e740 clears e6 and R7.  1388 (mk161): it also sets p1, from any
    // e6 (0x13CE, 0, 0x8000), R7 (0x3007, 0) and p (all set, all clear); no other p moves.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00000016, 0x54640000, 0x4002E740 })) {
        // 1721 (kits 579, 582): p1 is R1 >= A10 (signed 16), kit 161's frame had it so.
        state.p[1] = @intFromBool(sx16(state.r[1]) >= sx16(state.readA(10)));
        state.e[6] = 0;
        state.r[7] = 0;
        return true;
    }
    // 1114: 80025416 01180019 80004000 jumps q + 32 after two delay bundles on p3 only (p1, p2, p5, p9, p14,
    // p15 inert), not unconditionally as 917's S1[8:5] = 0 reads.  The field holding 3 is not separated
    // (S1[22:19] fits it and 917's word).  1491 (sweep of 8014206b .. 9ca07fd3 20000a03, 80025416 01180019
    // ..): with p3 clear it writes e3 <- 0x12A0, its h[20:5], whatever e3, e0 and R4 held; nothing else
    // moved.  Taken, it is given the same write (INFERRED: a run's band count loads through e3 in the
    // second slot).  Only that word.
    if (wordsEq(bundle, &.{ 0x80025416, 0x01180019, 0x80004000 })) {
        if (state.p[3] != 0) {
            state.pending_jmp_offset = 32;
        }
        state.e[3] = (head >> 5) & 0xFFFF;
        return true;
    }
    return false;
}

/// Loads and sums measured whole; true when the bundle was one.
fn x16LoadWords(state: *State, bundle: []const u32) RunError!bool {
    const head = bundle[0];
    // 1315 (mk80, mk81): 003801d6 18a82040 a042a100 writes p1 <- !p2 and nothing else visible (two seed sets; p all 1 / all 0; each p cleared alone).  Which
    // fields name p1 and p2 is OPEN.  Only that word.
    // 1390 (mk163): it also writes e2 <- e2 + R10 and R5 <- the same sum (16 bits; 0x1020 +
    // 0x5A31), in any p; no other e or R moves.
    if (wordsEq(bundle[0..3], &.{ 0x003801D6, 0x18A82040, 0xA042A100 })) {
        const sum: u32 = (state.e[2] +% state.r[10]) & 0xFFFF;
        state.e[2] = sum;
        state.r[5] = sum;
        state.p[1] = @intFromBool(state.p[2] == 0);
        return true;
    }
    // 1041: 44029536 00040052 e1a70019 writes A<2 * S1[2:0] + h[31]> = A4 <-
    // #h[20:5] = 0x14A9 and nothing else, in any p.  Only that word is admitted.
    if (wordsEq(bundle[0..3], &.{ 0x44029536, 0x00040052, 0xE1A70019 })) {
        state.setA(4, (head >> 5) & 0xFFFF);
        return true;
    }
    // mk42, mk44: 80025036 01300000 80000000 (S1[20] set) is no call: kits never reached its
    // call target, and a longer program on silicon ran on (923's measured call has S1[20] = 0).  The
    // longer-program readings come from halt probes that can catch a later arrival, so this is
    // provisional.  Only that word.
    if (wordsEq(bundle[0..3], &.{ 0x80025036, 0x01300000, 0x80000000 })) return true;
    // 1039, 1073, 1076: x16 with S1 = 01005000 and p1 = 0 loads s<head[25:21]> <- X:[A<S2[8:4]>]
    // (A kept): s1 / A3, s8 / A13, s3 / A1.  1767: p1 = 1 jumps to q + sx15(S2[23:9]) (-13, -2,
    // -2) after two delay bundles, the load running too, and the load is 24 bits: INFERRED (the
    // frames saw the jump leave, and read 16 bits).  Only those three words.
    if (bundle[1] == 0x01005000 and ((bundle[0] == 0x00200016 and bundle[2] == 0x01FFE638) or
        (bundle[0] == 0x01000016 and bundle[2] == 0x01FFFCD8) or
        (bundle[0] == 0x00600016 and bundle[2] == 0x01FFFC18)))
    {
        const v: u32 = (state.readX(state.readA((bundle[2] >> 4) & 0x1F)) orelse 0) & M24;
        const d: u32 = (bundle[0] >> 21) & 0x1F;
        if (state.p[1] != 0) state.pending_jmp_offset = @as(i32, @bitCast((bundle[2] >> 9) << 17)) >> 17;
        if (d != 0 and d < 16) state.s[d] = v;
        return true;
    }
    // 1065, 1084: 00000396 93100008 6609e012: s2 <- e5, s3 <- s3 ^ 1, and on p1 = 1 a
    // jump to q + 0x27 after the two delay bundles (sled: p1 = 0 lands W + 5, p1 = 1 W + 0x27).
    // Whether the writes also run when taken is unmeasured (the taken dump skips s1..s7).
    // Only that word.
    if (wordsEq(bundle[0..3], &.{ 0x00000396, 0x93100008, 0x6609E012 })) {
        const e5: u32 = state.e[5];
        state.s[3] ^= 1;
        state.s[2] = e5;
        if (state.p[1] != 0) state.pending_jmp_offset = 0x27;
        return true;
    }
    return false;
}

/// The x17 bundles.
pub fn runX17(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    // 1134, 1135: 3801e017 00003d90 61ff2004 steps R7 -= 0x3C (measured from 0x3007
    // only) and jumps to q - 4 on p2 (p1, p3, p4 alone fall through, p5..p15 alone unrun; all
    // clear falls through).  Delay slots unmeasured: fact 94's two.  Only that word.
    if (wordsEq(bundle, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 })) {
        state.r[7] = (state.r[7] -% 0x3C) & 0xFFFF;
        if (state.p[2] != 0) state.pending_jmp_offset = -4;
        return;
    }
    return byForm(gpa, state, bundle);
}

/// The x18 bundles, by the last word's class.
pub fn runX18(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (try x18LoopWords(state, bundle)) return;
    if (bundle.len < 4) return byForm(gpa, state, bundle);
    if (try x18ScaleWords(state, bundle)) return;
    return switch (bundle[3] >> 29) {
        0b000 => {
            // 485, 487: with w2[17], w2[18] and w3[7] all clear a class-000 bundle may stop two
            // slots later or run on (own-x18e2nd-w17 of 180 runs, the template wedges with w3[8]
            // set or clear); no field decides yet.
            if (bundle[2] & 0x60000 == 0 and bundle[3] & 0x80 == 0) return RunError.UnknownForm;
            return execX18C0(gpa, state, bundle);
        },
        0b001 => execX18C1(gpa, state, bundle),
        0b010 => execX18C2(gpa, state, bundle),
        0b011 => if (bundle[3] & 0x101 == 0x100) execX18Br(gpa, state, bundle) else execX18C3(gpa, state, bundle),
        0b100 => execX18C4(gpa, state, bundle),
        0b101 => execX18C5(gpa, state, bundle),
        0b110 => x18Class6(gpa, state, bundle),
        else => execX18C7(gpa, state, bundle),
    };
}

/// The last word of class 110: the p write, the multiply, the X read or store and the ALU slot.
fn x18Class6(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1_mode: u32 = (bundle[1] >> 12) & 0x7;
    // Class 110's X store (599) is measured beside the p / multiply slots only.
    const st110 = (bundle[2] >> 22) & 3 == 3;
    if (st110 and (((bundle[3] >> 8) & 1) == 1 or w1_mode == 5)) return RunError.UnknownForm;
    if ((bundle[3] >> 8) & 1 == 1) {
        // The class-110 p write and multiply slots run beside the branch (fact 470: own-x18p1 carries
        // w3[8] with branch predicate p0). 1684 (kit 558): the branch reads its p before that write
        // (00000018 002c0000 30006000 c0000100, p3 for both: clear runs on and ends 1, set jumps).
        try execX18Br(gpa, state, bundle);
        try x18PWrite(state, bundle);
        return execX18Mpy(gpa, state, bundle);
    }
    // The ALU2 slot reads before the bundle writes, and writes last (527).
    const alu2 = try x18Alu110(state, bundle);
    const st_s: u32 = ((bundle[2] & 1) << 3) | (bundle[1] >> 29);
    const st_old: u32 = state.s[st_s];
    if (w1_mode == 5) {
        // The p write runs beside the X read too (706's word has w1 mode 5).
        try x18PWrite(state, bundle);
        // The multiply beside the X read reads xd before the read sets it (689).
        if ((bundle[2] >> 9) & 0xF != 0 or (bundle[2] >> 24) & 0xF != 0) try execX18Mpy(gpa, state, bundle);
        try execX18Xrd(gpa, state, bundle);
    } else if (bundle[2] != 0) {
        try x18PWrite(state, bundle);
        try execX18Mpy(gpa, state, bundle);
    } else try execX18Imm(gpa, state, bundle);
    if (alu2) |w| state.s[w.dest] = w.value;
    if (st110) {
        // X:[A<w2[21:17]>] <- sx24 s<{w2[0], w1[31:29]}> (599); the old s, and only
        // measured where nothing else in the bundle writes that s.
        if (state.s[st_s] != st_old) return RunError.UnknownForm;
        try state.putX(gpa, state.readA((bundle[2] >> 17) & 0x1F), st_old & M24);
    }
    // 345: A<2*w1[3:0] + head[31]> <- #head[20:5]; A31 is not a plain register (649).
    const a110: u32 = 2 * (bundle[1] & 0xF) + (bundle[0] >> 31);
    if (a110 == 31) return RunError.UnknownForm;
    if (a110 != 0) state.setA(a110, (bundle[0] >> 5) & 0xFFFF);
}

/// Loop counts measured whole; true when the bundle was one.
fn x18LoopWords(state: *State, bundle: []const u32) RunError!bool {
    // 1132, 1133: the x18 words 00000018 c9800020 (004180ee / 002180ee / 000180ee) 0c000101
    // step e6 += 1 and e11 -= 1 and set p2, from p clear and on both seed sets.  Every result
    // was positive, so p2 may be a test on one: other signs are refused.  Only those words.
    if (bundle.len == 4 and bundle[0] == 0x00000018 and bundle[1] == 0xC9800020 and bundle[3] == 0x0C000101 and
        (bundle[2] == 0x004180EE or bundle[2] == 0x002180EE or bundle[2] == 0x000180EE))
    {
        const e6n: u32 = (state.e[6] +% 1) & 0xFFFF;
        const e11n: u32 = (state.e[11] -% 1) & 0xFFFF;
        // 1383 (mk158): the 000180ee word measured e11 down through 0 to negative; its p2 is set
        // by rules_beside's x18_rep.
        const c_word = bundle[2] == 0x000180EE;
        if (sx16(e6n) <= 0 or (!c_word and sx16(e11n) <= 0)) return RunError.UnknownForm;
        state.e[6] = e6n;
        state.e[11] = e11n;
        state.p[2] = 1;
        return true;
    }
    // 1113: 00200018 40030030 00028055 00000000 counts e5 down, sets p3 <- (new e5 > 0,
    // signed 16) and s1 <- 0, the 1110 counter writing p3.  Only that word.
    if (wordsEq(bundle, &.{ 0x00200018, 0x40030030, 0x00028055, 0x00000000 })) {
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[3] = @intFromBool(sx16(state.e[5]) > 0);
        state.s[1] = 0;
        return true;
    }
    return false;
}

/// The scaled pass's and the transform's words, each whole; true when the bundle was one.
fn x18ScaleWords(state: *State, bundle: []const u32) RunError!bool {
    // 1066: 80a00018 01430001 00028000 0c528000, any p: s5 <- 0, e5 <- e6, A3 <- A5.
    // Only that word.
    if (wordsEq(bundle[0..4], &.{ 0x80A00018, 0x01430001, 0x00028000, 0x0C528000 })) {
        const e6: u32 = state.e[6];
        const a5: u32 = state.readA(5);
        state.s[5] = 0;
        state.e[5] = e6;
        state.setA(3, a5);
        return true;
    }
    // 1802 (kit 601): 08200018 80005790 .., 1075's of the scaled pass: s9 <- s12:s11 + 2 * s1 * s4, s7 <-
    // (s7 + s9) / 4.
    if (wordsEq(bundle, &.{ 0x08200018, 0x80005790, 0x00501229, 0xC4742C39 })) {
        const acc: u32 = hi1748(pair1748(state, 12, 11) + mul1748(state.s[1], state.s[4]));
        state.s[7] = quarter1802(sx24(state.s[7]) + sx24(state.s[9]));
        state.s[9] = acc;
        state.s[1] = (state.readX(state.readA(8)) orelse 0) & M24;
        return true;
    }
    // 1075: 1e200018 80005aa0 00500e2b c0742c39, any p: s7 <- s12:s11 + 2 * s1 * s5 (1752), s10 <- s7 + s10 (1750),
    // s1 <- X:[A8] (A8 kept), operands read first.  Only that word.
    if (wordsEq(bundle[0..4], &.{ 0x1E200018, 0x80005AA0, 0x00500E2B, 0xC0742C39 })) {
        const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
        const acc: u32 = hi1748(pair1748(state, 12, 11) + mul1748(state.s[1], state.s[5]));
        const sum: u32 = add1613(state.s[7], state.s[10]);
        state.s[7] = acc;
        state.s[10] = sum;
        state.s[1] = x;
        return true;
    }
    // 1059: 0e000018 6804e800 00040001 81044118, any p: s2 <- s6:s1 + 2 * s2 * s8 (1758),
    // s8 <- s4 >> s3 (1757).  Only that word.
    if (wordsEq(bundle[0..4], &.{ 0x0E000018, 0x6804E800, 0x00040001, 0x81044118 })) {
        state.s[2] = hi1748(pair1748(state, 6, 1) + mul1748(state.s[2], state.s[8]));
        state.s[8] = shift1757(state.s[4], state.s[3]);
        return true;
    }
    // 1688 (kit 560): 00600038 80030040 00028048 00000000: s3 <- #1 (head), e2 <- e2 - 1, p4 <- (new e2 >
    // 0, signed 16).  Only that word.
    if (wordsEq(bundle, &.{ 0x00600038, 0x80030040, 0x00028048, 0x00000000 })) {
        state.s[3] = 1;
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.p[4] = @intFromBool(sx16(state.e[2]) > 0);
        return true;
    }
    // 1054: 8e000018 42250831 28110635 ec0781d2, any p: s2 <- s4:s5 + 2 * s2 * s8 (1759), s8 <- s1 >> s3 (1757),
    // e2 <- e6 + 1, e6 <- e3 - 1, A3 <- A15 + 1, operands read first.  Only that word.
    if (wordsEq(bundle[0..4], &.{ 0x8E000018, 0x42250831, 0x28110635, 0xEC0781D2 })) {
        const s2: u32 = hi1748(pair1748(state, 4, 5) + mul1748(state.s[2], state.s[8]));
        const e2: u32 = (state.e[6] +% 1) & 0xFFFF;
        const e6: u32 = (state.e[3] -% 1) & 0xFFFF;
        const a3: u32 = (state.readA(15) +% 1) & 0xFFFF;
        state.s[2] = s2;
        state.s[8] = shift1757(state.s[1], state.s[3]);
        state.e[2] = e2;
        state.e[6] = e6;
        state.setA(3, a3);
        return true;
    }
    // 1040: 80800018 80028024 0000a97b 00048100 loads s4 <- X:[A9 + e14] (old
    // values), A9 <- A9 + e14 + 1, e14 <- 0xFFFF and p2 <- 0; no p gate.  Only that word.
    if (wordsEq(bundle[0..4], &.{ 0x80800018, 0x80028024, 0x0000A97B, 0x00048100 })) {
        const addr: u32 = (state.readA(9) +% state.e[14]) & 0xFFFF;
        state.s[4] = (state.readX(addr) orelse 0) & M24;
        state.setA(9, (addr +% 1) & 0xFFFF);
        state.e[14] = 0xFFFF;
        state.p[2] = 0;
        return true;
    }
    return false;
}

/// The x19 words measured whole, then the x19 form.
pub fn runX19(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    // 1136, 1137: 00000ff9 00240000 17010993 04000000 loads e2 <- 0x7F, steps e9 -= 1
    // and writes p2 <- (new e9 > 0, signed 16), the loop counter 10000016 00000391 61fee001's jump reads.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 })) {
        const e9n: u32 = (state.e[9] -% 1) & 0xFFFF;
        state.e[2] = 0x7F;
        state.e[9] = e9n;
        state.p[2] = @intFromBool(sx16(e9n) > 0);
        return;
    }
    // 1336 (mk101, mk101b, mk102, mk103): 9c034359 00080595 52000110 0000002c (x19 classes
    // (0, 2, 0)) lets q + 4 .. q + 0x1B run once (a bundle starting there and running past
    // completes; one starting at q + 0x1C does not), then the core stalls: in kits for good
    // (stream fed or not, R8 / e8 / s8 0 or 3, an x02 at the end), while a longer program went on
    // past it.  What releases it is OPEN; x17 runs on, as that program did.  1340 (mk105-mk109): the
    // word itself writes s5 <- s5 + s9, p10 <- 1 and A<2 * S1[2:0] + h[31]> = A11 <- #h[20:5] =
    // 0x1A1A (the next bundle's X:[A11] load then read that cell), s9 left alone; with it in
    // front, a longer program's counted jump (1337) ran its full count.  Only that word.
    if (wordsEq(bundle, &.{ 0x9C034359, 0x00080595, 0x52000110, 0x0000002C })) {
        state.s[5] = (state.s[5] +% state.s[9]) & M24;
        state.p[10] = 1;
        state.setA(11, (head >> 5) & 0xFFFF);
        return;
    }
    // 1124 (1120): this word jumps to q - 0xE8A after two delay bundles in every clean frame;
    // what condition, if any, it tests is OPEN (1120's blocked runs had carried-over state).
    if (wordsEq(bundle, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 })) {
        state.pending_jmp_offset = -0xE8A;
        return;
    }
    // 1119, 1124: this word writes e1 and clears p6 (from any p row and s1..s14), and nothing
    // else.  1492: e1 <- e4 - 1, 1119's 0x103F being the e4 seed 0x1040 less one (zero seeds give
    // 0xFFFF; silicon's 80000019 60004200 .. with e4 2 gave e1 1).
    if (wordsEq(bundle, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 })) {
        state.e[1] = (state.e[4] -% 1) & 0xFFFF;
        state.p[6] = 0;
        return;
    }
    // 1127, 1129: this word jumps to q + 0x123B (w1[30:18], relative: W 0x2000 and 0x2100 both)
    // and loads e6, nothing else moving.  1321: e6 <- R2 + 0x1451 (1127's 0x4453 was the R2
    // seed 0x3002 + 0x1451; R2 = 0, 7 and 0x10 give 0x1451, 0x1458, 0x1461).  Its
    // delay slots are unmeasured: fact 94's two.  Only that word.
    if (wordsEq(bundle, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 })) {
        // 1721 (ck146, kit 582): it jumps when R2 >= A10 only (signed 16), the group loop's end.
        if (sx16(state.r[2]) >= sx16(state.readA(10))) state.pending_jmp_offset = 0x123B;
        state.e[6] = (state.r[2] +% 0x1451) & 0xFFFF;
        return;
    }
    return byForm(gpa, state, bundle);
}

test "x16 00200016 42046001 zeroes s1 and writes A2 <- A1 + R1 (fact 1038)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.a[1] = 0x210;
    state.r[1] = 0x3001;
    state.a[2] = 0x220;
    try executeBundle(testing.allocator, &state, &.{ 0x00200016, 0x42046001, 0x40000080 });
    try testing.expectEqual(@as(u32, 0), state.s[1]);
    try testing.expectEqual(@as(u32, 0x3211), state.a[2]);
}

test "x16 with S1 01005000 loads s1 from X:[A3] under p1 clear (fact 1039)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00200016, 0x01005000, 0x01FFE638 };
    state.a[3] = 0x777;
    try state.putX(testing.allocator, 0x777, 0x5A3C);
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[1]);
    try testing.expectEqual(@as(u32, 0x777), state.a[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, -13), state.pending_jmp_offset); // 1767
}

test "x18 80800018 loads s4 from X:[A9 + e14] and steps A9 past it (fact 1040)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[9] = 0x290;
    state.e[14] = 0x10E0;
    state.p[2] = 1;
    try state.putX(testing.allocator, 0x1370, 0x4444);
    try executeBundle(testing.allocator, &state, &.{ 0x80800018, 0x80028024, 0x0000A97B, 0x00048100 });
    try testing.expectEqual(@as(u32, 0x4444), state.s[4]);
    try testing.expectEqual(@as(u32, 0x1371), state.a[9]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[14]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
}

test "x16 44029536 loads A4 with its immediate (fact 1041)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[4] = 0x240;
    try executeBundle(testing.allocator, &state, &.{ 0x44029536, 0x00040052, 0xE1A70019 });
    try testing.expectEqual(@as(u32, 0x14A9), state.a[4]);
}

test "x18 8e000018 steps e6 and e3 with old values first (fact 1054)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[4] = 0x423;
    state.s[8] = 0x823;
    state.e[3] = 0x1030;
    state.e[6] = 0x1060;
    state.a[15] = 0x2F0;
    try executeBundle(testing.allocator, &state, &.{ 0x8E000018, 0x42250831, 0x28110635, 0xEC0781D2 });
    try testing.expectEqual(@as(u32, 0x423), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1061), state.e[2]);
    try testing.expectEqual(@as(u32, 0x102F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x2F1), state.a[3]);
}

test "x18 0e000018 copies s6 into s2 and shifts s4 into s8 (facts 1059, 1757)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[6] = 0x623;
    state.s[3] = 0xFFFFFD;
    state.s[4] = 0x100;
    try executeBundle(testing.allocator, &state, &.{ 0x0E000018, 0x6804E800, 0x00040001, 0x81044118 });
    try testing.expectEqual(@as(u32, 0x623), state.s[2]);
    try testing.expectEqual(@as(u32, 0x800), state.s[8]);
}

test "x19 10a28819 jumps +0x123B loading e6, 10000016 jumps -5 on p2 with e2 - R2 (facts 1127-1131)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[6] = 0x1060;
    state.r[2] = 0x3002;
    try executeBundle(testing.allocator, &state, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(?i32, 0x123B), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x4453), state.e[6]); // 1127's seeded frame: R2 + 0x1451
    var z = State{};
    defer z.deinit(testing.allocator);
    try executeBundle(testing.allocator, &z, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(u32, 0x1451), z.e[6]); // 1321
    var b = State{};
    defer b.deinit(testing.allocator);
    b.e[2] = 0x1020;
    b.r[2] = 0x1234;
    for (1..16) |k| b.p[k] = @intFromBool(k != 2);
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, null), b.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0xFDEC), b.e[2]);
    b.p[2] = 1;
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, -5), b.pending_jmp_offset);
}

test "3801e017 steps R7 down 0x3C and jumps back 4 on p2 (facts 1134, 1135)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[7] = 0x3007;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(u32, 0x2FCB), state.r[7]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(?i32, -4), state.pending_jmp_offset);
}

test "c0400668 changes nothing and 00000016 54640000 clears e6 and R7 (facts 1125, 1126)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{0xC0400668});
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
    try testing.expectEqual(@as(u32, 0), state.e[6]);
    try testing.expectEqual(@as(u32, 0), state.r[7]);
    try testing.expectEqual(@as(u32, 0x1050), state.e[5]);
    try testing.expectEqual(@as(u32, 0x3008), state.r[8]);
}

test "00000016 01181848 80012800 clears R3 and nothing else (00000016 01181848 .., 1398)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.s[k] = 0x100 * @as(u32, @intCast(k)) + 0x23;
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.setA(k, 0x200 + 0x10 * @as(u32, @intCast(k)));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
        state.p[k] = @intCast(k & 1);
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(u32, 0), state.r[3]);
    var want = before.r;
    want[3] = 0;
    try testing.expectEqual(want, state.r);
    try testing.expectEqual(before.s, state.s);
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(before.p, state.p);
    try testing.expectEqual(before.readA(12), state.readA(12));
}

test "00000016 01181848 80012800 jumps to q + 0x94 on p9 (00000016 01181848 .., 1399)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, 0x94), state.pending_jmp_offset);
}

test "00000016 54640000 4002e740 sets p1 and moves no other p (1388, mk161)" {
    for ([_]u8{ 0, 1 }) |p| {
        for ([_]u32{ 0x13CE, 0, 0x8000 }) |e6| {
            var state = State{};
            defer state.deinit(testing.allocator);
            for (1..16) |k| state.p[k] = p;
            state.e[6] = e6;
            state.r[7] = 0x3007;
            try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
            var want: [16]u8 = @splat(p);
            want[0] = 1;
            want[1] = 1;
            try testing.expectEqual(want, state.p);
            try testing.expectEqual(@as(u32, 0), state.e[6]);
        }
    }
}

test "00000019 c5d80000 jumps back 0xE8A and 80000019 60004200 sets e1 <- e4 - 1, clears p6 (facts 1119, 1124, 1492)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 });
    try testing.expectEqual(@as(?i32, -0xE8A), state.pending_jmp_offset);
    var b = State{};
    defer b.deinit(testing.allocator);
    for (1..16) |k| b.p[k] = 1;
    b.e[1] = 0x1010;
    b.e[4] = 0x1040;
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0x103F), b.e[1]);
    b.e[4] = 0;
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0xFFFF), b.e[1]);
    for (1..16) |k| try testing.expectEqual(@as(u8, if (k == 6) 0 else 1), b.p[k]);
}

test "80025416 jumps +32 on p3 alone and writes e3 <- 0x12A0 (facts 1114, 1491)" {
    for ([_]struct { mask: u16, taken: bool }{
        .{ .mask = 1 << 3, .taken = true },
        .{ .mask = 0b1110, .taken = true },
        .{ .mask = 1 << 1, .taken = false },
        .{ .mask = 1 << 2, .taken = false },
        .{ .mask = (1 << 5) | (1 << 9), .taken = false },
        .{ .mask = (1 << 14) | (1 << 15), .taken = false },
        .{ .mask = 0, .taken = false },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| state.p[k] = @intCast((c.mask >> @intCast(k)) & 1);
        state.pc = 0xC51;
        try executeBundle(testing.allocator, &state, &.{ 0x80025416, 0x01180019, 0x80004000 });
        try testing.expectEqual(if (c.taken) @as(?i32, 32) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x12A0), state.e[3]);
    }
}

test "00200018 40030030 counts e5 down into p3 and clears s1 (fact 1113)" {
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.s[1] = 0x77;
        try executeBundle(testing.allocator, &state, &.{ 0x00200018, 0x40030030, 0x00028055, 0x00000000 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0), state.s[1]);
    }
}

test "00000396 copies e5 into s2, flips s3 bit 0 and jumps on p1 (facts 1065, 1084)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00000396, 0x93100008, 0x6609E012 };
    state.e[5] = 0x1050;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1050), state.s[2]);
    try testing.expectEqual(@as(u32, 0x322), state.s[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.s[3] = 0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 1), state.s[3]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x27), state.pending_jmp_offset);
}

test "x18 80a00018 clears s5 and copies e6 and A5 (fact 1066)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    state.e[6] = 0x1060;
    state.a[5] = 0x250;
    try executeBundle(testing.allocator, &state, &.{ 0x80A00018, 0x01430001, 0x00028000, 0x0C528000 });
    try testing.expectEqual(@as(u32, 0), state.s[5]);
    try testing.expectEqual(@as(u32, 0x1060), state.e[5]);
    try testing.expectEqual(@as(u32, 0x250), state.a[3]);
}

test "an x16 loads s8 through A13 (fact 1073)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[13] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x01000016, 0x01005000, 0x01FFFCD8 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[8]);
}

test "an x16 loads s3 through A1 like 1073's s8 through A13 (facts 1073, 1076)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[1] = 0x777;
    state.s[8] = 0x823;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[3]);
    try testing.expectEqual(@as(u32, 0x823), state.s[8]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(?i32, -2), state.pending_jmp_offset); // 1767
}

test "x18 1e200018 accumulates on s12, adds s7 + s10 and loads s1 through A8 (facts 1075, 1752)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[7] = 0x823;
    state.s[10] = 0x923;
    state.s[12] = 0xC23;
    state.a[8] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x1E200018, 0x80005AA0, 0x00500E2B, 0xC0742C39 });
    try testing.expectEqual(@as(u32, 0xC23), state.s[7]);
    try testing.expectEqual(@as(u32, 0x1146), state.s[10]);
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[1]);
}
