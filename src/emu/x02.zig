//! Low5 0x02.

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
const alu05Shift = alu_zig.alu05Shift;
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const roundShr = num_zig.roundShr;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const scalar_zig = @import("scalar.zig");
const stxValue = scalar_zig.stxValue;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const x03_zig = @import("x03.zig");
const productLow = x03_zig.productLow;

/// The w4[13:11] modes' slots; false when no mode claims the bundle.
pub fn execX02Mode(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    const w4_mode: u32 = (bundle[4] >> 11) & 0x7;
    if (w4_mode == 6) {
        // 971: mode 110 writes s<w4[6:3]> <- 0xE00000 | head[31:11] (head[31:11] =
        // 0x1FFFFF, 0x1234, 0x8000 gave 0xFFFFFF, 0xE01234, 0xE08000; where bits 23:21 come
        // from is OPEN).  Measured with the w2 and third-slot dests at s0 only.
        if ((bundle[2] >> 9) & 0xF != 0 or (bundle[5] & 3) != 0 or bundle[4] >> 30 != 0) return RunError.UnknownForm;
        const dest_s: u32 = (bundle[4] >> 3) & 0xF;
        // 1328 (mk92): 00000802 00000000 06802000 20580000 0000f018 01801000 writes head[31:11] = 1 with bits
        // 23:21 clear (three frames, p all 1 / all 0); its R<w3[22:19]> = R11 write (0xEA33 / 0x3EB5 from two
        // seed sets) is OPEN.  Only that word drops the 0xE00000. 1527 (census t1): 00001802 00000000
        // 06c2e000 18100000 0000f028 00841000 drops it too (s5 <- 3).  971's words have w4[15:14] = 00 and no
        // fresh read; 1328's and 00001802 00000000 ..'s have 11 and w5[12] = 1: taken as w4[15], which of the
        // two is OPEN. 1714 (ck142 - ck144): 930's p write runs here too, p<w2[16:13]> <- (R<w5[25:22]> != 0)
        // with fn w2[26:22] = 26 and its inverse with 27 (by 1564): 00000802 00000000 ..'s p1 is R6 != 0, so
        // a frame with no scale factor bands skips the group loop.
        const p6: u32 = (bundle[2] >> 13) & 0xF;
        const fn6: u32 = (bundle[2] >> 22) & 0x1F;
        if (p6 != 0 and (fn6 == 26 or fn6 == 27)) state.p[p6] = @intFromBool((state.r[(bundle[5] >> 22) & 0xF] & 0xFFFF != 0) == (fn6 == 26));
        const top: u32 = if ((bundle[4] >> 15) & 1 == 1) 0 else 0xE00000;
        if (dest_s != 0) state.s[dest_s] = (top | (bundle[0] >> 11)) & M24;
        return true;
    }
    if (w4_mode == 1) {
        // 930, 931, 936: p<w2[16:13]> <- (R<w5[25:22]> != 0) with A-slot fn w2[26:22] = 26
        // (R 0 / 1 measured).  Not a function of the A-slot result: fns 16 / 18 give 1, 24 / 27 /
        // 28 / 10 give 0 on the same R (OPEN): left unwritten, as measured x02 rows with those
        // fns never read p.
        const p_dest: u32 = (bundle[2] >> 13) & 0xF;
        const a_fn: u32 = (bundle[2] >> 22) & 0x1F;
        const r_k: u32 = state.r[(bundle[5] >> 22) & 0xF];
        // 1243: fn 0 writes p <- 1 whatever R holds (R 0 / 1 / 2, p preset 0 and 1), as 16 / 18 do. 1544
        // (kits 390-394): with w5[18] set (1541's A load) it is instead whether the last X read returned 0
        // (24 bits): 00000162 00000000 .. set p2 after 00400018 19c28000 ..'s X:[A5] read 0 (a nop and an lde
        // between kept it) and cleared it after 1, 0x91 or 0x800000, or with no X read since reset (this
        // replaces 1510's clear).  00000002 0002a010 .. and fffff802 60000007 .. (w5[18] = 0) set p with no X
        // read (kits 360, 365).  Why w5[18] splits them is OPEN.
        const p_val: ?u8 = if (p_dest == 0) null else switch (a_fn) {
            26 => @intFromBool(r_k != 0),
            // 1564 (kits 411, 412): fn 27 is the inverse, p <- (R == 0) (00001002 ... 00904200: p3 1 with R2
            // 0, 0 with R2 0x100, 0x3002, 0x1122).
            27 => @intFromBool(r_k == 0),
            0 => if ((bundle[5] >> 18) & 1 == 1) @intFromBool(state.x_zero) else 1,
            else => null,
        };
        // 1243: the A slot runs on this row too, A<w2[21:17]> <- agu_xr(fn, A<w3[4:0]>, R<w5[25:22]>):
        // fn 0 stepped A4 + 1, fn 26 wrote R (the old R, before the R slot's step).  Other fns
        // with an A dest are unmeasured here: refused.
        const a_dest: u32 = (bundle[2] >> 17) & 0x1F;
        if (a_dest != 0 and a_fn != 0 and a_fn != 26) return RunError.UnknownForm;
        // 1382 (mk157): with source index A0 the slot writes 0, not 0 + 1 (00000002 00000310 00040000
        // 10080000 00000808 c1040800 left A2 = 0 from 0x55 and from 0).
        const a_src: u32 = bundle[3] & 0x1F;
        const a_val: u32 = if (a_src == 0) 0 else aguXrEval(a_fn, state.readA(a_src), r_k);
        const s_pre = state.s;
        defer if (p_val) |v| {
            state.p[p_dest] = v;
        };
        defer if (a_dest != 0) state.setA(a_dest, a_val);
        try execX02Xrd(gpa, state, bundle);
        // 1243: the third slot runs beside it (s9 <- s5 + s6 with code 0x0E; s8 <- 0 with code 0).
        try execX02X3Pre(gpa, state, bundle, s_pre);
        // 866: the w2 slot's X read runs here too, s<w2[12:9]> <- X:[A<w4[21:17]>] with w5[19];
        // without it the slot writes 0, not the product (868's probe).
        const dest_s: u32 = (bundle[2] >> 9) & 0xF;
        if ((bundle[5] >> 19) & 1 == 1) {
            try execX02Mpy(gpa, state, bundle);
        } else if (dest_s != 0) state.s[dest_s] = 0;
        return true;
    }
    // 1881: mode 3 with w5[31:30] = 11.  Two words with 00 there have their own rules (1055, 1056), whose Y load is the
    // same; what else 00 changes is OPEN.
    if (w4_mode == 5 or (w4_mode == 3 and bundle[5] >> 30 == 3)) {
        // Slots are VLIW; all slot inputs latch before any write
        // commits (fact 182/184 / own-x02x3, own-x02coll).
        // Snapshot s-regs so x3 reads pre-slot values.
        const s_pre = state.s;
        // A read into s0 is never seen (652).
        try execX02Xrd(gpa, state, bundle);
        // 1167: the multiply reads s as it stood before the bundle, not the X read's new
        // value (an x02.vc loading s3 while multiplying s3 by s4 gave the old s3's product).
        // Its own writes then land over the read's.
        const s_xrd = state.s;
        state.s = s_pre;
        try execX02Mpy(gpa, state, bundle);
        var merged = s_xrd;
        for ([_]u32{ (bundle[2] >> 9) & 0xF, (bundle[4] >> 7) & 0xF }) |d| {
            if (d != 0 and state.s[d] != s_pre[d]) merged[d] = state.s[d];
        }
        state.s = merged;
        try execX02Ainc(gpa, state, bundle);
        // 1165: the third slot and the low product on one s both land, ORed (184: against
        // the w2 product the third slot's value stays, as below).
        const plo_d: u32 = (bundle[4] >> 7) & 0xF;
        const x3_d: u32 = ((bundle[5] & 3) << 2) | (bundle[4] >> 30);
        const plo_v = state.s[plo_d];
        try execX02X3Pre(gpa, state, bundle, s_pre);
        if (plo_d != 0 and plo_d == x3_d) state.s[plo_d] |= plo_v;
        return true;
    }
    if (w4_mode == 0) {
        // The third slot runs here too (fact 549, own-x02t3).
        const s_pre = state.s;
        // 1851 (kit 638): so does 930's p write: fn 26 is R != 0, 27 its inverse.
        const p_dest: u32 = (bundle[2] >> 13) & 0xF;
        const a_fn: u32 = (bundle[2] >> 22) & 0x1F;
        const set = (state.r[(bundle[5] >> 22) & 0xF] & 0xFFFF != 0) == (a_fn == 26);
        try execX02Ainc(gpa, state, bundle);
        try execX02X3Pre(gpa, state, bundle, s_pre);
        if (p_dest != 0 and (a_fn == 26 or a_fn == 27)) state.p[p_dest] = @intFromBool(set);
        return true;
    }
    if (w4_mode == 2) {
        // 953, 954: asrc and esrc also run the w2 multiply (156), s<w2[12:9]> <-
        // s<w2[4:1]> * s<w2[8:5]>, reading s before the X read writes; dest s0 drops it.
        try execX02Mpy(gpa, state, bundle);
        try execX02Xrd(gpa, state, bundle); // esrc path
        // The A slot runs here too: asrc and esrc name A1 as its destination, so asrc An
        // sets A1 <- An + 1 and esrc steps A1 (157, 795).
        try execX02Ainc(gpa, state, bundle);
        return true;
    }
    return false;
}

const X02Common = struct {
    x_on: bool = false,
    x_addr: u32 = 0,
    x_val: u32 = 0,
    r_dest: u32 = 0,
    r_val: u32 = 0,
    /// The R slot's Y side sets yd (571): a fresh read with w5[12], else yd itself.
    yd: ?u32 = null,
    e_dest: u32 = 0,
    e_val: u32 = 0,
    a_dest: u32 = 0,
    a_val: u32 = 0,

    pub fn apply(c: X02Common, gpa: std.mem.Allocator, state: *State) RunError!void {
        if (c.x_on) state.putX(gpa, c.x_addr, c.x_val) catch return RunError.OutOfMemory;
        if (c.r_dest != 0) state.r[c.r_dest] = c.r_val;
        if (c.e_dest != 0) state.e[c.e_dest] = c.e_val;
        if (c.a_dest != 0) state.setA(c.a_dest, c.a_val);
        if (c.yd) |v| state.yd = v;
    }
};

/// 0x02 slots outside the w4 modes (fact 513, 547): w5[10:9] = 11 stores sx24
/// s<{w2[0], w1[31:29]}> at X:[A<w4[21:17]>]; R<w3[22:19]> <- by w5[27:26]: 00 w5[31:30] = 11
/// #head[26:11], 00 the Y side, 10 the third slot's value (594), 01 refused; 01 (w5[11] ? AGU10 : AGU10B)[w1[10:7]](x =
/// e<w3[30:27]>, y = R<w5[25:22]>); w5[27] = 1 OPEN (265's "R <- 1" holds only in fresh state).
/// The Y side with w5[17] also writes e<w1[6:3]> (863).  All read before the bundle writes.
pub fn x02Common(state: *State, bundle: []const u32) RunError!X02Common {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    var c: X02Common = .{};
    if ((w5 >> 9) & 3 == 3) {
        c.x_on = true;
        c.x_addr = state.readA((w4 >> 17) & 0x1F);
        // From s0 it stores the xd latch << 8, as stx does (709, 1175).
        c.x_val = try stxValue(state, ((w2 & 1) << 3) | (w1 >> 29));
    }
    const r_dest: u32 = (w3 >> 19) & 0xF;
    if (r_dest != 0) {
        c.r_dest = r_dest;
        c.r_val = switch ((w5 >> 26) & 3) {
            0 => switch (w5 >> 30) {
                3 => (h >> 11) & 0xFFFF,
                2 => (try x02RFromX3(state, bundle)) & 0xFFFF, // 594
                // 1242: 01 is the multiply's low half, (s<w2[4:1]> * s<w2[8:5]>)[15:0], doubled
                // unless w1[17] (one x02, three seed sets); with w5[17] it also lands in
                // e<w1[6:3]>, as the Y side does (863).
                1 => blk: {
                    // s0 as a multiply input is not always 0 (1213): unmeasured here, refused.
                    if ((w2 >> 1) & 0xF == 0 or (w2 >> 5) & 0xF == 0) return RunError.UnknownForm;
                    const v = productLow(state.s[(w2 >> 1) & 0xF], state.s[(w2 >> 5) & 0xF], w1);
                    if ((w5 >> 17) & 1 == 1 and (w1 >> 3) & 0xF != 0) {
                        if ((w4 >> 2) & 1 == 1) return RunError.UnknownForm;
                        c.e_dest = (w1 >> 3) & 0xF;
                        c.e_val = v;
                    }
                    break :blk v;
                },
                0 => blk: {
                    const v = x02YSide(state, bundle) & 0xFFFF;
                    c.yd = v;
                    // 863: with w5[17] the Y side also lands raw in e<w1[6:3]>; w4[2] adds 0x100
                    // to that copy (unmodelled: refused).
                    if ((w5 >> 17) & 1 == 1 and (w1 >> 3) & 0xF != 0) {
                        if ((w4 >> 2) & 1 == 1) return RunError.UnknownForm;
                        c.e_dest = (w1 >> 3) & 0xF;
                        c.e_val = v;
                    }
                    break :blk v;
                },
                else => return RunError.UnknownForm,
            },
            1 => blk: {
                const fn_op: u32 = (w1 >> 7) & 0xF;
                const x: u32 = state.e[(w3 >> 27) & 0xF];
                const y: u32 = state.r[(w5 >> 22) & 0xF];
                break :blk if ((w5 >> 11) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y);
            },
            // The A slot's sum, wrapped by R<w3[18:15]> for fn 6..11 (566, 567, 963).
            2 => wrapOnce(state, aguXrEval((w2 >> 22) & 0x1F, state.readA(w3 & 0x1F), state.r[(w5 >> 22) & 0xF]), if (aguWraps((w2 >> 22) & 0x1F)) (w3 >> 15) & 0xF else 0),
            else => return RunError.UnknownForm,
        };
    } else if ((w5 >> 26) & 3 == 0 and w5 >> 30 == 0 and (w5 >> 17) & 1 == 1 and (w1 >> 3) & 0xF != 0 and (w4 >> 2) & 1 == 0) {
        // 1331 (mk94): 863's e copy of the Y side runs without an R destination too:
        // 00000002 00000008 06806000 18000000 0000c868 30821000 (R<w3[22:19]> = R0) loaded
        // e1 <- Y:[e3] (0x1234 / 0).
        const v = x02YSide(state, bundle) & 0xFFFF;
        c.yd = v;
        c.e_dest = (w1 >> 3) & 0xF;
        c.e_val = v;
    }
    if (w5 >> 30 == 3) {
        // 1345, 1851 (kit 638): the immediate #h[26:11] is a source of its own, whatever R takes: w5[17] copies it to
        // e<w1[6:3]> and w5[18] to A<w2[21:17]> (000e0002 40000020 86d0e001 ..: e4, R2 and A8 <- 0x1C0).
        if ((w5 >> 17) & 1 == 1 and (w4 >> 2) & 1 == 0) {
            c.e_dest = (w1 >> 3) & 0xF;
            c.e_val = (h >> 11) & 0xFFFF;
        }
        if ((w5 >> 18) & 1 == 1) {
            c.a_dest = (w2 >> 17) & 0x1F;
            c.a_val = (h >> 11) & 0xFFFF;
        }
    }
    return c;
}

/// x02's Y-side source (fact 186, 545): Y:[e<w3[30:27]>] when w5[12], else yd, the last
/// Y read before the bundle.
pub fn x02YSide(state: *const State, bundle: []const u32) u32 {
    if ((bundle[5] >> 12) & 1 == 0) return state.yd;
    return state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0;
}

fn execX02Ainc(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w5 = bundle[5];
    // The A slot (fact 403, own-x02aa): sum = agu_xr(w2[26:22], A<w3[4:0]>, R<w5[25:22]>);
    // A<w2[21:17]> <- sum, or the Y latch yd if w5[18]; A<w3[14:10]> <- sum + A<w3[9:5]>, or sum
    // alone if w5[21].  The second add is measured for fn < 16 only.  w1 is inert.
    const fn_op: u32 = (w2 >> 22) & 0x1F;
    const dest_a: u32 = (w2 >> 17) & 0x1F;
    const dest_b: u32 = (w3 >> 10) & 0x1F;
    // Wrapped once by R<w3[18:15]> for fn 6..11 only (567, 963); the second write adds to the
    // wrapped sum, unwrapped (626, 963).  Mode 5 (vc) wraps the same way (964).
    const sum = wrapOnce(state, aguXrEval(fn_op, state.readA(w3 & 0x1F), state.r[(w5 >> 22) & 0xF]), if (aguWraps(fn_op)) (w3 >> 15) & 0xF else 0);
    if (dest_a != 0) state.setA(dest_a, if ((w5 >> 18) & 1 == 1) state.yd else sum);
    if (dest_b != 0) {
        if ((w5 >> 21) & 1 == 1) {
            state.setA(dest_b, sum);
        } else {
            // 1232: fns 16-31 add y too, except 16 = (x >> 1) + y and 21 = x.
            const y = state.a[(w3 >> 5) & 0x1F];
            const x = state.readA(w3 & 0x1F) & 0xFFFF;
            const v: u32 = switch (fn_op) {
                16 => (x >> 1) +% y,
                21 => x,
                else => sum +% y,
            };
            state.setA(dest_b, v & 0xFFFF);
        }
    }
}

fn execX02Mpy(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 6) return RunError.UnknownForm;
    const w1 = bundle[1];
    const w2 = bundle[2];
    // mode w1[13:11] = 4 (P).  Operand signedness (fact 185):
    // a is signed when w1[15] != w1[16]; b is signed when w1[15] = 1.
    // w1[17] = 1: floor(P / 2^24); else round(P / 2^23).
    const a_s: u32 = (w2 >> 1) & 0xF;
    const b_s: u32 = (w2 >> 5) & 0xF;
    const dest_s: u32 = (w2 >> 9) & 0xF;
    // w5[19] = 1: the w2 slot takes the w4 slot's X read instead of P
    // (fact 158, 161 / own-x02c6).
    if ((bundle[5] >> 19) & 1 == 1) {
        const a_idx: u32 = (bundle[4] >> 17) & 0x1F;
        if (dest_s != 0) state.s[dest_s] = state.readX(state.readA(a_idx)) orelse 0;
        return;
    }
    const b15: u32 = (w1 >> 15) & 1;
    const b16: u32 = (w1 >> 16) & 1;
    const av: i64 = mpyOperand(state.s[a_s], b15 != b16);
    const bv: i64 = mpyOperand(state.s[b_s], b15 == 1);
    const prod: i64 = av * bv;
    const scaled: i64 = if ((w1 >> 17) & 1 == 1)
        prod >> 24
    else
        @min(roundShr(prod, 23), 0x7FFFFF); // -1 * -1 saturates (fact 402)
    // Modes (fact 161, 733, 735): X = xd << 8 at 24 bits, xd the X word read before the bundle.
    // 1 = a + X, 2 = a - X; 5 = P + X, 6 = P - X, 7 = X - P; otherwise P.
    // 756: w1[17] = 1 shifts modes 1 / 2's X right 24, X = sx16(xd[15:0]) << 8, so only the
    // sign survives; measured with w1[16:15] = 01 only.
    const x24: i64 = @intCast((state.xd_pre << 8) & M24);
    const mode: u32 = (w1 >> 11) & 7;
    const w17 = (w1 >> 17) & 1 == 1;
    if ((mode == 1 or mode == 2) and w17 and (w1 >> 15) & 3 != 1) return RunError.UnknownForm;
    const x_sh: i64 = @as(i64, sx16(state.xd_pre & 0xFFFF)) << 8;
    const r: i64 = switch (mode) {
        1 => @as(i64, sx24(state.s[a_s])) + if (w17) x_sh >> 24 else x24,
        2 => @as(i64, sx24(state.s[a_s])) + if (w17) (-x_sh) >> 24 else -x24,
        5 => scaled + x24,
        6 => scaled - x24,
        7 => x24 - scaled,
        else => scaled,
    };
    const v: u32 = @truncate(@as(u64, @bitCast(r)) & M24);
    if (dest_s != 0) state.s[dest_s] = v;
    // x02.plo: w4[10:7] carries a second dest: (2P) mod 2^24 (fact 657), or with w1[17] = 1
    // P mod 2^24 (fact 655). Neither is masked to 16 bits; 399's product sat under 2^15.
    // -1 * -1 saturates the doubled product, so its low half is 0xFFFFFF (fact 1183).
    const w4 = bundle[4];
    const plo_dest: u32 = (w4 >> 7) & 0xF;
    if (plo_dest != 0) state.s[plo_dest] = if ((w1 >> 17) & 1 == 1)
        @truncate(@as(u64, @bitCast(prod)) & M24)
    else if (prod == 1 << 46)
        M24
    else
        @truncate(@as(u64, @bitCast(prod *% 2)) & M24);
}

pub fn mpyOperand(raw: u32, signed: bool) i64 {
    const v: u32 = raw & M24;
    if (signed and (v & 0x800000) != 0) return @as(i64, v) - 0x1000000;
    return @as(i64, v);
}

/// x02's third slot (fact 182, 549): s<{w5[1:0], w4[31:30]}> <- alu_word over the head
/// ALU code h[10:5] with m = w5[8:6] and #n = w5[5:2], a = s<w4[25:22]>, b = s<w4[29:26]>,
/// read before the bundle's slots write (`s_pre`).  Only adder codes are measured: codes 0-2
/// shift left, 3/5 right, 4 right rounded, the rest unshifted; non-adder codes are OPEN.
fn execX02X3Pre(gpa: std.mem.Allocator, state: *State, bundle: []const u32, s_pre: [16]u32) RunError!void {
    _ = gpa;
    const w4 = bundle[4];
    const w5 = bundle[5];
    const dest_s: u32 = ((w5 & 3) << 2) | (w4 >> 30);
    if (dest_s == 0) return;
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    if (ALU05[code] == .add) {
        state.s[dest_s] = try x02X3Value(bundle, s_pre);
        return;
    }
    state.s[dest_s] = try x02X3Other(code, w5, s_pre[(w4 >> 22) & 0xF] & M24, s_pre[(w4 >> 26) & 0xF] & M24);
}

/// x02 third slot XOR_M[w5[8:6]] (628); f5 OPEN.
const X02_XOR_M = [8]?enum { xor, xnor, or_, and_, not_a, a }{ .xor, .xnor, .or_, .and_, .not_a, null, .a, .a };

/// The third slot's non-adder head codes (627, 628), w5[16] = 0 only: 6 asr and 7 asrrs of
/// b by a (w5[5] negates a), 22 / 31 XOR_M (22 then << w5[5:2]), 32 / 34 clear, and 0x10
/// a - b, as the alu's (1165; measured with m = 0 and #0 only).
fn x02X3Other(code: u32, w5: u32, a: u32, b: u32) RunError!u32 {
    if ((w5 >> 16) & 1 == 1) return RunError.UnknownForm;
    const n: u32 = if ((w5 >> 5) & 1 == 1) (0 -% a) & M24 else a;
    return switch (code) {
        6 => if ((w5 >> 2) & 7 != 0) RunError.UnknownForm else alu05Shift(n, b, .asr),
        7 => alu05Shift(n, b, .asrrs),
        22, 31 => blk: {
            const v: u32 = switch (X02_XOR_M[(w5 >> 6) & 7] orelse return RunError.UnknownForm) {
                .xor => a ^ b,
                .xnor => ~(a ^ b),
                .or_ => a | b,
                .and_ => a & b,
                .not_a => ~a,
                .a => a,
            };
            const sh: u5 = if (code == 22) @intCast((w5 >> 2) & 0xF) else 0;
            break :blk (v << sh) & M24;
        },
        32, 34 => 0,
        0x10 => if ((w5 >> 2) & 0x7F != 0) RunError.UnknownForm else (a -% b) & M24,
        else => RunError.UnknownForm,
    };
}

/// Whether x02's third slot computes alu code `code` with m, #n as a one-syllable alu does:
/// the adder codes through the same alu_word (182, 549), 0x10 sub and the asr / asrrs / clear
/// codes with no modifiers (627, 628, 1165).
pub fn x3RunsAlu(code: u32, m: u32, n: u32) bool {
    if (code > 0x3F) return false;
    if (ALU05[code] == .add) return true;
    return switch (code) {
        0x10, 6, 7, 32, 34 => m == 0 and n == 0,
        else => false,
    };
}

/// The third slot's alu_word value (182, 549), also the R slot's source with w5[31:30] = 10.
fn x02X3Value(bundle: []const u32, s: [16]u32) RunError!u32 {
    const w4 = bundle[4];
    const w5 = bundle[5];
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    const word: u32 = (code << 5) | (((w5 >> 6) & 7) << 23) | (((w5 >> 2) & 0xF) << 19);
    return try aluWord(word, sx24(s[(w4 >> 22) & 0xF]), sx24(s[(w4 >> 26) & 0xF])) orelse RunError.UnknownForm;
}

/// x02's R slot with w5[31:30] = 10 (594): the third slot's value, measured for head codes 0,
/// 3 and 0xE (a shift only with code 0), every m = w5[8:6].
fn x02RFromX3(state: *const State, bundle: []const u32) RunError!u32 {
    const w5 = bundle[5];
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    const sh: u32 = (w5 >> 2) & 0xF;
    const code_ok = code == 0 or ((code == 3 or code == 0xE) and sh == 0);
    if (!code_ok) return RunError.UnknownForm;
    return try x02X3Value(bundle, state.s);
}

/// x02's w4 slot, s<w4[6:3]> <- by mode w4[13:11] (fact 186, 187, 191, 545, 548): 101
/// memory, X:[A<w4[21:17]>] when w5[14], else the Y side; 001 / 010 by the w5[29:28] override:
/// 00 the mode's own source (001 #head[26:11], 010 e<w3[30:27]>), 10 x01's T[w1[10:7]] (a =
/// e<w3[30:27]>, y = R<w5[25:22]>, b = e<w3[26:23]>; fns 0-2 seen), 01 A<w3[4:0]> + 1 (010 only;
/// 001 OPEN), 11 the Y side (a fresh read sign-extended, 863).
fn execX02Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const mode: u32 = (w4 >> 11) & 7;
    const e_src: u32 = state.e[(w3 >> 27) & 0xF];
    const v: u32 = if (mode == 3) blk: {
        // 1881 (kit 658, three words, both frames): 011 is the Y side << 8, a 16-bit word as a 24-bit fraction.
        // Measured fresh (w5[12]) with w5[29:28] = 00 and w5[14] = 0.
        if ((w5 >> 12) & 1 == 0 or (w5 >> 28) & 3 != 0 or (w5 >> 14) & 1 == 1) return RunError.UnknownForm;
        break :blk (x02YSide(state, bundle) & 0xFFFF) << 8;
    } else if (mode == 5) blk: {
        if ((w5 >> 14) & 1 == 1) {
            // 739: w5[10:9] gates the read: 01 reads X memory; 00 / 10 / 11 (the store, 730) give xd.
            if ((w5 >> 9) & 3 != 1) break :blk state.xd;
            break :blk state.readX(state.readA((w4 >> 17) & 0x1F)) orelse 0;
        }
        break :blk x02YSide(state, bundle);
    } else switch ((w5 >> 28) & 3) {
        // 1249: mode 1's head[26:11] lands sign-extended (head fffff802 gave 0xFFFFFF).
        0 => if (mode == 1) sx16To24((bundle[0] >> 11) & 0xFFFF) else e_src,
        2 => switch ((bundle[1] >> 7) & 0xF) {
            0 => e_src,
            1 => state.r[(w5 >> 22) & 0xF],
            2 => state.e[(w3 >> 23) & 0xF],
            else => return RunError.UnknownForm,
        },
        1 => if (mode == 2) (state.readA(w3 & 0x1F) +% 1) & M24 else return RunError.UnknownForm,
        // 863: a fresh Y read (w5[12]) lands sign-extended (mode 001); 734's stale yd does not.
        else => if ((w5 >> 12) & 1 == 1) sx16To24(x02YSide(state, bundle)) else x02YSide(state, bundle),
    };
    // Read into s0, the word reaches no other slot of the bundle: s0 stays 0 (fact 652).
    const dest_s: u32 = (w4 >> 3) & 0xF;
    if (dest_s != 0) state.s[dest_s] = v;
}

test "mode 3 of the w4 slot loads the Y word << 8 (1881, kit 658)" {
    for ([_]struct { w: [6]u32, d: u4, e: u4 }{
        .{ .w = .{ 0x00010002, 0x00000008, 0x014C1000, 0x10000006, 0x00041858, 0xC00A1200 }, .d = 11, .e = 2 },
        .{ .w = .{ 0x00020002, 0x0000A000, 0x00CC0442, 0x48080006, 0x00001808, 0xC0C01000 }, .d = 1, .e = 9 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[c.e] = 0x1000;
        try state.putY(testing.allocator, 0x1000, 0x8A02);
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(@as(u32, 0x8A0200), state.s[c.d]);
    }
}

test "x02.vc: the multiply reads the s its own X read overwrites as it was (fact 1167)" {
    const gpa = testing.allocator;
    // x02.vc s3, A5, A0, A0, A0, s9, s3, s4, s11, ... (the assembler refuses it, so raw)
    const words = [_]u32{ 0x00000002, 0x0000A000, 0x00001286, 0x00000000, 0x000A2D98, 0x00004200 };
    var state = State{};
    defer state.deinit(gpa);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    state.a[5] = 0x250;
    try state.putX(gpa, 0x250, 0x105);
    try executeBundle(gpa, &state, &words);
    try testing.expectEqual(@as(u32, 0x105), state.s[3]);
    // 2 * 0x323 * 0x423, the old s3's low product.
    try testing.expectEqual(@as(u32, 0x19F392), state.s[11]);
}

test "x02.vs: the multiply and low product run beside the X store (fact 1166)" {
    const gpa = testing.allocator;
    const b = try asm_mod.assembleOne("x02.vs s0, A12, A12, A0, A12, s9, s3, s4, s11, #1, #0, #0, s0, s0, #0, #0, #7, #0, #0, R0");
    var state = State{};
    defer state.deinit(gpa);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    state.s[3] = 0x1234;
    state.s[4] = 0x4000;
    state.a[12] = 0x2C0;
    try executeBundle(gpa, &state, b.slice());
    try testing.expectEqual(@as(u32, 9), state.s[9]);
    try testing.expectEqual(@as(u32, 0x1A0000), state.s[11]);
    try testing.expectEqual(@as(u32, 0x2C1), state.a[12]);
    try testing.expect(state.getX(0x2C0) != null);
}

test "x02.vs from s0 stores the last X word read << 8, as stx does (fact 709, 1175, 1176)" {
    const gpa = testing.allocator;
    // the measured words: x02.vs s0, A8, A8, A0, A8, s0, ...
    const b = [_]u32{ 0x00000002, 0x0000A000, 0x00100000, 0x00000008, 0x00102800, 0x00004600 };
    var state = State{};
    defer state.deinit(gpa);
    try state.putX(gpa, 0x280, 0x5A5A);
    _ = state.readX(0x280);
    try executeBundle(gpa, &state, &.{0x40000005});
    state.a[8] = 0x1B8B;
    try executeBundle(gpa, &state, &b);
    try testing.expectEqual(@as(?u32, 0x5A5A00), state.getX(0x1B8B));
    // an X read in the bundle right before: 0
    try state.putX(gpa, 0x600, 0x0ABC);
    state.a[1] = 0x600;
    const ld = try asm_mod.assembleOne("xld10 s0, #1, #0, s3, #0");
    try executeBundle(gpa, &state, ld.slice());
    try testing.expectEqual(@as(u32, 0x0ABC), state.s[3]);
    state.a[8] = 0x1B8B; // the store stepped A8
    try executeBundle(gpa, &state, &b);
    try testing.expectEqual(@as(?u32, 0), state.getX(0x1B8B));
    // only the latch's bits 15:0 are stored (1176)
    try executeBundle(gpa, &state, &.{0x40000005});
    state.xd = 0xABCDEF;
    state.a[8] = 0x1B8B;
    try executeBundle(gpa, &state, &b);
    try testing.expectEqual(@as(?u32, 0xCDEF00), state.getX(0x1B8B));
}

test "x02 third slot: sub, and an OR with plo on one register (fact 1165)" {
    const gpa = testing.allocator;
    const line = "x02.vc s0, A0, A0, A0, A0, s9, s3, s4, s11, #1, #2, #2, s5, s6, #0, #0, #16, #0, R0";
    var b = try asm_mod.assembleOne(line);
    var state = State{};
    defer state.deinit(gpa);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    try executeBundle(gpa, &state, b.slice());
    // s10 <- s5 - s6; s9 and s11 take the high and low products of s3 * s4.
    try testing.expectEqual(@as(u32, 0xFFFF00), state.s[10]);
    try testing.expectEqual(@as(u32, 0), state.s[9]);
    try testing.expectEqual(@as(u32, 0x19F392), state.s[11]);
    // and on s11 too (w4[31:30] = 3: s<2 << 2 | 3>): silicon ORs the two writes.
    b = try asm_mod.assembleOne("x02.vc s0, A0, A0, A0, A0, s9, s3, s4, s11, #1, #2, #2, s5, s6, #3, #0, #31, #0, R0");
    var w = b.slice();
    var words: [6]u32 = undefined;
    @memcpy(words[0..w.len], w);
    words[4] |= 3 << 30;
    w = words[0..b.len];
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    try executeBundle(gpa, &state, w);
    try testing.expectEqual(@as(u32, 0x19F7B3), state.s[11]);
}

test "x02 mode 6 writes 0xE00000 | head[31:11]; the X store takes the old s (fact 971)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    state.a[11] = 0x2B0;
    for ([_][2]u32{ .{ 0xfffff802, 0xFFFFFF }, .{ 0x0091A002, 0xE01234 }, .{ 0x04000002, 0xE08000 } }) |c| {
        state.s[9] = 0x923;
        try executeBundle(testing.allocator, &state, &.{ c[0], 0x20000007, 0x00000001, 0x00000000, 0x00163048, 0x00000600 });
        try testing.expectEqual(c[1], state.s[9]);
        try testing.expectEqual(@as(?u32, 0x923), state.readX(0x2B0));
    }
}

test "x02's immediate goes to e, R and A by w5's bits (1851)" {
    const w = [_]u32{ 0x000E0002, 0x40000020, 0x86D0E001, 0x00100000, 0x0010C000, 0xC0860600 };
    for ([_]struct { i: usize = 0, flip: u32 = 0, e4: u32 = 0x1C0, r2: u32 = 0x1C0, a8: u32 = 0x1C0, p7: u8 = 0 }{
        .{},
        .{ .flip = 1 << 11, .e4 = 0x1C1, .r2 = 0x1C1, .a8 = 0x1C1 },
        .{ .i = 2, .flip = 1 << 22, .p7 = 1 },
        .{ .i = 5, .flip = 1 << 18, .a8 = 0x3002 },
        .{ .i = 5, .flip = 1 << 26, .r2 = 0 },
        .{ .i = 5, .flip = 1 << 27, .r2 = 0x3002 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[4] = 0x1040;
        state.r[2] = 0x3002;
        state.setA(8, 0x280);
        state.p[7] = 1 - c.p7;
        var b = w;
        b[c.i] ^= c.flip;
        try executeBundle(testing.allocator, &state, &b);
        try testing.expectEqual([4]u32{ c.e4, c.r2, c.a8, c.p7 }, [4]u32{ state.e[4], state.r[2], state.readA(8), state.p[7] });
    }
}
