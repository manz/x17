//! Low5 0x02.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const countStep = agu_zig.countStep;
const agu10qEval = agu_zig.agu10qEval;
const aguFlag = agu_zig.aguFlag;
const aguWraps = agu_zig.aguWraps;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const alu_slot_zig = @import("alu_slot.zig");
const Slot = alu_slot_zig.Slot;
const sReg = alu_slot_zig.sReg;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const flags_zig = @import("flags.zig");
const aluFlag = @import("alu_flag.zig").aluFlag;

const mac_zig = @import("mac.zig");
const Pair = mac_zig.Pair;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const roundShr = num_zig.roundShr;
const sat48 = num_zig.sat48;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const scalar_zig = @import("scalar.zig");
const jumpMode = scalar_zig.jumpMode;
const stxValue = scalar_zig.stxValue;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

const transform_zig = @import("transform.zig");
const mul1748 = transform_zig.mul1748;
const rev1758 = @import("agu.zig").rev1758;
const agu3Eval = @import("agu.zig").agu3Eval;

const otherHalf = @import("alu_other.zig").otherHalf;
const y_store = @import("y_store.zig");
const x03_zig = @import("x03.zig");
const productLow = x03_zig.productLow;

/// The w4[13:11] modes' slots; false when no mode claims the bundle.
pub fn execX02Mode(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    const w4_mode: u32 = (bundle[4] >> 11) & 0x7;
    if (w4_mode == 6) {
        // 1980 (971, 1328, 1691, 1955): s<w4[6:3]> <- #{w1[2:0], h[31:11]}.
        const dest_s: u32 = (bundle[4] >> 3) & 0xF;
        const s_pre = state.s;
        state.setS(dest_s, (bundle[1] & 7) << 21 | bundle[0] >> 11);
        // 2035 (kit 696), 2145: the multiply runs beside it.
        try execX02Mpy(gpa, state, bundle, s_pre);
        try execX02X3Pre(gpa, state, bundle, s_pre);
        try execX02Ainc(gpa, state, bundle);
        return true;
    }
    if (w4_mode == 1) {
        // 1243, 1705: the A slot runs on this row too, both its writes.
        const s_pre = state.s;
        try execX02Xrd(gpa, state, bundle);
        // 1243: the third slot runs beside it (s9 <- s5 + s6 with code 0x0E; s8 <- 0 with code 0).
        try execX02X3Pre(gpa, state, bundle, s_pre);
        // 866: the w2 slot's X read runs here too, s<w2[12:9]> <- X:[A<w4[21:17]>] with w5[19];
        // without it and under multiply mode 0 it writes 0 (868).
        // 1929 (kit 681): and the product with the multiply's own mode.
        try execX02Mpy(gpa, state, bundle, s_pre);
        try execX02Ainc(gpa, state, bundle);
        return true;
    }
    if (w4_mode >= 3 and w4_mode <= 5) {
        // Slots are VLIW; all slot inputs latch before any write
        // commits (fact 182/184 / own-x02x3, own-x02coll).
        // Snapshot s-regs so x3 reads pre-slot values.
        const s_pre = state.s;
        // A read into s0 is never seen (652).
        try execX02Xrd(gpa, state, bundle);
        // 1167: the multiply reads s as it stood before the bundle, not the X read's new
        // value (an x02.vc loading s3 while multiplying s3 by s4 gave the old s3's product).
        try execX02Mpy(gpa, state, bundle, s_pre);
        try execX02X3Pre(gpa, state, bundle, s_pre);
        try execX02Ainc(gpa, state, bundle);
        return true;
    }
    if (w4_mode == 7) {
        // 2195 (kits 796 and 799): s<w4[6:3]> takes the third slot's other half.
        const s_pre = state.s;
        const v = try otherHalf(thirdSlot(state, bundle), state) orelse return true;
        state.setS((bundle[4] >> 3) & 0xF, v);
        try execX02Mpy(gpa, state, bundle, s_pre);
        try execX02X3Pre(gpa, state, bundle, s_pre);
        try execX02Ainc(gpa, state, bundle);
        return true;
    }
    if (w4_mode == 0) {
        // The third slot runs here too (fact 549, own-x02t3), and the w2 slot with its low half (1891).
        const s_pre = state.s;
        // 2145, 2194 (kit 801): s<w4[6:3]> takes the third slot's flag, negated.
        const dest_s: u32 = (bundle[4] >> 3) & 0xF;
        const flag = dest_s == 0 or (if (state.wide_read) |v| v == 0 else try x02SlotFlag(state, bundle) orelse true);
        state.setS(dest_s, @intFromBool(!flag));
        try execX02Mpy(gpa, state, bundle, s_pre);
        try execX02X3Pre(gpa, state, bundle, s_pre);
        try execX02Ainc(gpa, state, bundle);
        return true;
    }
    if (w4_mode == 2) {
        // 953, 954: asrc and esrc also run the w2 multiply (156), s<w2[12:9]> <-
        // s<w2[4:1]> * s<w2[8:5]>, reading s before the X read writes; dest s0 drops it.
        const s_pre = state.s;
        try execX02Mpy(gpa, state, bundle, s_pre);
        try execX02Xrd(gpa, state, bundle); // esrc path
        try execX02X3Pre(gpa, state, bundle, s_pre); // 1986, kit 672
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
    /// The Y word read, and the one stored.
    yd: ?u32 = null,
    y_stored: ?u32 = null,
    y_addr: u32 = 0,
    e_dest: u32 = 0,
    e_val: u32 = 0,
    a_dest: u32 = 0,
    a_val: u32 = 0,
    a_on: bool = false,
    count_dest: u32 = 0,
    count: u32 = 0,
    p_dest: u32 = 0,
    p_val: bool = false,

    pub fn apply(c: X02Common, gpa: std.mem.Allocator, state: *State) RunError!void {
        if (c.x_on) state.putX(gpa, c.x_addr, c.x_val) catch return RunError.OutOfMemory;
        state.setR(c.r_dest, c.r_val);
        state.setE(c.e_dest, c.e_val);
        if (c.a_dest != 0) state.setA(c.a_dest, c.a_val) else if (c.a_on) state.feedA0(c.a_val);
        state.setE(c.count_dest, c.count);
        if (c.p_dest != 0) state.p[c.p_dest] = @intFromBool(c.p_val);
        if (c.yd) |v| state.yd = v;
        if (c.y_stored) |v| state.putY(gpa, c.y_addr, v) catch return RunError.OutOfMemory;
    }
};

/// 0x02 slots outside the w4 modes (fact 513, 547): w5[10:9] = 11 stores sx24
/// s<{w2[0], w1[31:29]}> at X:[A<w4[21:17]>]; R<w3[22:19]> <- by w5[27:26]: 00 w5[31:30] = 11
/// #head[26:11], 00 the Y side, 10 the third slot's value (594), 01 refused; 01 (w5[11] ? AGU10 : AGU10B)[w1[10:7]](x =
/// e<w3[30:27]>, y = R<w5[25:22]>); w5[27] = 1 OPEN (265's "R <- 1" holds only in fresh state).
/// The Y side with w5[17] also writes e<w1[6:3]> (863).  All read before the bundle writes.
pub fn x02Common(state: *State, bundle: []const u32) RunError!X02Common {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    var c: X02Common = .{};
    if ((w5 >> 9) & 3 == 3) {
        c.x_on = true;
        c.x_addr = state.xAddr((w4 >> 17) & 0x1F);
        // From s0 it stores the xd latch << 8, as stx does (709, 1175).
        c.x_val = try stxValue(state, ((w2 & 1) << 3) | (w1 >> 29));
    }
    c.r_dest = (w3 >> 19) & 0xF;
    c.e_dest = (w1 >> 3) & 0xF;
    // 1890: the source w5[31:30] picks goes to R (w5[27:26] = 00), to e<w1[6:3]> with w5[17] and to A<w2[21:17]> with
    // w5[18] (863, 1242, 1331, 1345, 1541, 1851); without w5[17] the e takes the AGU's step, w5[11]
    // only picking its table (1929, kit 681).
    const e_copies = (w5 >> 17) & 1 == 1;
    const to_r = c.r_dest != 0 and (w5 >> 26) & 3 == 0;
    const to_e = c.e_dest != 0 and e_copies;
    const to_a = (w2 >> 17) & 0x1F != 0 and (w5 >> 18) & 1 == 1;
    // 863: w4[2] without a count adds 0x100 to the e's copy: unmodelled.
    if (to_e and w5 >> 30 == 0 and (w4 >> 2) & 1 == 1 and (w4 >> 14) & 3 != 1) return RunError.UnknownForm;
    const src: u32 = if (to_r or to_e or to_a) try x02Source(state, bundle) else 0;
    // A read stays in the latch whatever takes it (571, kit 798).
    if (yReads(bundle)) c.yd = x02YSide(state, bundle) & 0xFFFF;
    if (yStores(bundle)) c.y_stored = try y_store.yData(state, 0, 0);
    c.y_addr = state.e[(w3 >> 27) & 0xF];
    if (to_a) {
        c.a_dest = (w2 >> 17) & 0x1F;
        c.a_val = src;
        c.a_on = true;
    } else if ((w5 >> 18) & 1 == 1) {
        c.a_val = x02Source(state, bundle) catch 0;
        c.a_on = true;
    }
    c.e_val = if (to_e) src else try sentTo(c.e_dest, if (e_copies) x02Source(state, bundle) else x02Agu(state, bundle));
    if (c.r_dest != 0) c.r_val = switch ((w5 >> 26) & 3) {
        0 => src,
        1 => try x02Agu(state, bundle),
        // The A slot's sum, wrapped by R<w3[18:15]> for fn 6..11 (566, 567, 963).
        2 => x02Sum(state, bundle),
        else => return RunError.UnknownForm,
    };
    try x02Flag(state, bundle, &c);
    return c;
}

/// 1889 (kits 657, 658): p<w2[16:13]> by w4[15:14]: 00 the third slot's flag (1953), set by a code that
/// makes none (1243), 01 a count, e<{w4[2:0],
/// w3[31]}> <- e<w3[26:23]> - 1, above 0 (1647, 1691), 10 whether the word w5[31:30] picks
/// is even (1730, 1927), 11 the A slot's compare
/// (930, 1564).
fn x02Flag(state: *const State, bundle: []const u32, c: *X02Common) RunError!void {
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    c.p_dest = (w2 >> 13) & 0xF;
    // The count runs whatever p takes (1653: 00000062 00000040 .. steps e4).  From e0 beside another
    // p source the e takes the AGU's word instead (1929, kit 681: fn 0 of e0 gives 0; the word itself INFERRED).
    const selector = (w4 >> 14) & 3;
    const w5_11 = (bundle[5] >> 11) & 1 == 1;
    const from = (w3 >> 23) & 0xF;
    c.count_dest = ((w4 & 7) << 1) | (w3 >> 31);
    const counts = w5_11 and (selector == 1 or from != 0);
    const q = state.counterE(from);
    // 2143: the count takes the R's word in functions 12 to 15 (kits 797 and 800).
    const fn_op = (bundle[1] >> 7) & 0xF;
    c.count = (if (counts and fn_op >= 12) countStep(fn_op, q, state.r[(bundle[5] >> 22) & 0xF], try x02Agu(state, bundle)) else if (counts) state.countDown(from) else if (c.count_dest == 0 and w5_11) 0xFFFF else try sentTo(c.count_dest, x02Agu(state, bundle))) & 0xFFFF;
    if (c.p_dest == 0) return;
    switch (selector) {
        0 => c.p_val = if (state.wide_read) |v| v == 0 else try x02SlotFlag(state, bundle) orelse true,
        1 => c.p_val = if (counts) agu_zig.countFlag(fn_op, state.r[(bundle[5] >> 22) & 0xF], c.count) else sx16(c.count) > 0,
        2 => c.p_val = try x02Even(state, bundle),
        // 2145: of the wrapped sum, where the function wraps.
        else => c.p_val = if (aguWraps((w2 >> 22) & 0x1F)) sx16(x02Sum(state, bundle)) > 0 else aguFlag(state, (w2 >> 22) & 0x1F, w3 & 0x1F, state.r[(bundle[5] >> 22) & 0xF]),
    }
}

/// The third slot: code h[10:5], m w5[8:6], # w5[5:2], a s<w4[25:22]>, b s<w4[29:26]>; no field steers it.
pub fn thirdSlot(state: *const State, bundle: []const u32) Slot {
    const w4 = bundle[4];
    const w5 = bundle[5];
    return .{
        .code = (bundle[0] >> 5) & 0x3F,
        .m = (w5 >> 6) & 7,
        .n = (w5 >> 2) & 0xF,
        .s = .{ sReg(state, (w4 >> 22) & 0xF), sReg(state, (w4 >> 26) & 0xF) },
        .p = .{ true, true },
    };
}

/// 1953: the third slot's flag; no p steers it (2188).
fn x02SlotFlag(state: *const State, bundle: []const u32) RunError!?bool {
    const w4 = bundle[4];
    const w5 = bundle[5];
    const code = (bundle[0] >> 5) & 0x3F;
    const n = (w5 >> 2) & 0xF;
    return aluFlag(code, (w5 >> 6) & 7, n, .{ state.s[(w4 >> 22) & 0xF], state.s[(w4 >> 26) & 0xF] }, .{ true, true });
}

/// w2[31:27], the plain jmp's mode (1893, 2149: kits 638, 744), to q + sx11(w1[28:18]) after two delay slots.  No field names
/// its p: it reads set, as p0 does.  Under 4, a call by that table, the iPod did not come back; 4 to 7 are refused.
pub fn control(state: *State, bundle: []const u32) RunError!void {
    const go = jumpMode(bundle[2] >> 27, true) orelse return RunError.UnknownForm;
    if (go.arms) state.arm_now = true;
    if (go.taken) state.pending_jmp_offset = @as(i32, @bitCast(((bundle[1] >> 18) & 0x7FF) << 21)) >> 21;
}

/// Whether the word w5[31:30] picks is even: the third slot (1927), #h[26:11] (2135), the multiply's low half (INFERRED),
/// or the Y side, 0 without a fresh read (w5[12]) whatever yd holds.
fn x02Even(state: *const State, bundle: []const u32) RunError!bool {
    if (bundle[5] >> 30 != 0) return try x02Source(state, bundle) & 1 == 0;
    return x02YSide(state, bundle) & 1 == 0;
}

/// The e / R slot's AGU: w5[11] picks the table, fn w1[10:7] of e<w3[30:27]> and R<w5[25:22]>.
/// The e / R slot's AGU, without an immediate: functions 8, 10 and 11 give 0, y and y (2194, kit 803).
fn x02Agu(state: *const State, bundle: []const u32) RunError!u32 {
    const fn_op: u32 = (bundle[1] >> 7) & 0xF;
    const x: u32 = state.e[(bundle[3] >> 27) & 0xF];
    const y: u32 = state.r[(bundle[5] >> 22) & 0xF];
    return if ((bundle[5] >> 11) & 1 == 1) try agu_zig.agu10IEval(fn_op, x, y, 0) else agu10qEval(fn_op, x, y, state.counterE((bundle[3] >> 23) & 0xF));
}

/// The word w5[31:30] picks: 00 the Y side, 01 the multiply's low half (1242), 10 the third slot (594), 11 #h[26:11].
fn x02Source(state: *const State, bundle: []const u32) RunError!u32 {
    switch (bundle[5] >> 30) {
        0 => return x02YSide(state, bundle) & 0xFFFF,
        1 => return (try productWord(state, bundle)) & 0xFFFF,
        2 => return (try x02RFromX3(state, bundle)) & 0xFFFF,
        else => return (bundle[0] >> 11) & 0xFFFF,
    }
}

fn productWord(state: *const State, bundle: []const u32) RunError!u32 {
    return (try multiply(state, bundle, &state.s, true)).lo;
}

/// What w5[13:12] does at Y:[e<w3[30:27]>] (2194, kits 796 to 798): 01 reads it, 11 stores s0 there.
fn yReads(bundle: []const u32) bool {
    return (bundle[5] >> 12) & 3 == 1;
}

fn yStores(bundle: []const u32) bool {
    return (bundle[5] >> 12) & 3 == 3;
}

/// x02's Y-side source (186, 545): the word read, else yd, the last one read before the bundle.
pub fn x02YSide(state: *const State, bundle: []const u32) u32 {
    if (!yReads(bundle)) return state.yd;
    return state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0;
}

/// The A slot's sum: function w2[26:22] of A<w3[4:0]> and R<w5[25:22]>, wrapped once by R<w3[18:15]> for functions 6 to
/// 11 (403, 566, 567, 963).
fn x02Sum(state: *const State, bundle: []const u32) u32 {
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const x = state.readA(bundle[3] & 0x1F);
    const r = state.r[(bundle[5] >> 22) & 0xF];
    const sum = if ((bundle[5] >> 21) & 1 == 1) agu3Eval(fn_op, x, r, 0) else aguXrEval(fn_op, x, r); // 2216
    return wrapOnce(state, sum, if (aguWraps(fn_op)) (bundle[3] >> 15) & 0xF else 0);
}

/// What A<w3[14:10]> takes: the sum + A<w3[9:5]>, or the sum alone (2216).
fn x02Second(state: *const State, bundle: []const u32, sum: u32) u32 {
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const w3 = bundle[3];
    const second_table = (bundle[5] >> 21) & 1 == 1;
    const adds = agu_zig.addsOther(fn_op, second_table);
    const y = if (adds) state.readA((w3 >> 5) & 0x1F) else 0;
    // 1232: fns 16-31 add y too, except 16 = (x >> 1) + y and 21 = x.
    const v: u32 = switch (fn_op) {
        16 => ((state.readA(w3 & 0x1F) & 0xFFFF) >> 1) +% y,
        21 => if (second_table) sum +% y else sum,
        // 1758, 1892: fns 12 to 17 reverse the sum's low R<w3[18:15]> bits here, as 6 to 11 wrap it.
        12...15, 17 => if (adds) rev1758(sum, state.r[(w3 >> 15) & 0xF]) +% y else sum,
        else => sum +% y,
    };
    return v & 0xFFFF;
}

fn execX02Ainc(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w5 = bundle[5];
    // The A slot (fact 403, own-x02aa): sum = agu_xr(w2[26:22], A<w3[4:0]>, R<w5[25:22]>);
    // A<w2[21:17]> <- sum, or the Y latch yd if w5[18]; A<w3[14:10]> <- sum + A<w3[9:5]>, or sum
    // alone if w5[21], by the function (2216).  w1 is inert.
    const dest_a: u32 = (w2 >> 17) & 0x1F;
    const dest_b: u32 = (w3 >> 10) & 0x1F;
    // Wrapped once by R<w3[18:15]> for fn 6..11 only (567, 963); the second write adds to the
    // wrapped sum, unwrapped (626, 963).  Mode 5 (vc) wraps the same way (964).
    const sum = x02Sum(state, bundle);
    const second = x02Second(state, bundle, sum);
    // With w5[18] x02Common writes the first.
    const by_word = (w5 >> 18) & 1 == 1;
    state.sendTwoA(dest_a, if (by_word) null else sum, dest_b, second);
}

/// The multiply on s as it stood before the bundle.
fn execX02Mpy(gpa: std.mem.Allocator, state: *State, bundle: []const u32, s_pre: [16]u32) RunError!void {
    _ = gpa;
    if (bundle.len < 6) return RunError.UnknownForm;
    const dest_s: u32 = (bundle[2] >> 9) & 0xF;
    // w5[19] = 1: the w2 slot takes the w4 slot's X read instead of P
    // (fact 158, 161 / own-x02c6); the low half still lands (1929, kit 681).
    const reads_x = (bundle[5] >> 19) & 1 == 1;
    const plo_dest: u32 = (bundle[4] >> 7) & 0xF;
    // 1955, 2194: w5[20] = 1 gives the low half's slot the load's word: X with w5[14], else Y.
    const loads = (bundle[5] >> 20) & 1 == 1;
    const pair = try multiply(state, bundle, &s_pre, (dest_s != 0 and !reads_x) or (plo_dest != 0 and !loads));
    // 2145: the X word is the last one read where w5[10:9] reads none (739).
    const hi = if (reads_x) xSide(state, bundle) & M24 else pair.hi;
    const lo = if (loads) loadWord(state, bundle) & M24 else pair.lo;
    state.setS(dest_s, hi);
    state.setS(plo_dest, lo);
}

/// s<w2[12:9]> and s<w4[10:7]>: the shared multiplier (2191) of a = s<w2[4:1]> and b = s<w2[8:5]>, by w1[17:11], with
/// c = s<{w2[0], w1[31:29]}> and l = s0.
fn multiply(state: *const State, bundle: []const u32, s: *const [16]u32, wanted: bool) RunError!Pair {
    const w1 = bundle[1];
    const w2 = bundle[2];
    return y_store.multiply(state, s, .of(w1 >> 11), .{ (w2 >> 1) & 0xF, (w2 >> 5) & 0xF, (w2 & 1) << 3 | w1 >> 29, 0 }, wanted);
}

fn putPair(state: *State, hi: u32, lo: u32, v: i64) void {
    const w: u64 = @bitCast(sat48(v));
    state.setS(hi, @truncate((w >> 24) & M24));
    state.setS(lo, @truncate(w & M24));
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
    // 1892, 2194: w5[16] gives the slot the X word, whatever its code; the last one read where w5[10:9] reads none.
    if ((w5 >> 16) & 1 == 1) {
        state.setS(dest_s, xSide(state, bundle) & M24);
        return;
    }
    if (state.wide_read) |v| {
        state.setS(dest_s, v);
        return;
    }
    state.setS(dest_s, x02X3Value(bundle, s_pre));
}

/// Whether x02's third slot computes alu code `code` with m, #n as a one-syllable alu does:
/// the adder codes through the same alu_word (182, 549), 0x10 sub and the asr / asrrs / clear
/// codes with no modifiers (627, 628, 1165).
pub fn x3RunsAlu(code: u32, m: u32, n: u32) bool {
    if (code > 0x3F) return false;
    return switch (code) {
        0...5, 0x0B...0x0F, 0x3C, 0x3D, 0x3F => true,
        0x10, 6, 7, 32, 34 => m == 0 and n == 0,
        else => false,
    };
}

/// The third slot's alu_word value (182, 549), also the R slot's source with w5[31:30] = 10.
fn x02X3Value(bundle: []const u32, s: [16]u32) u32 {
    const w4 = bundle[4];
    const w5 = bundle[5];
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    const word: u32 = (code << 5) | (((w5 >> 6) & 7) << 23) | (((w5 >> 2) & 0xF) << 19);
    return aluWord(word, sx24(s[(w4 >> 22) & 0xF]), sx24(s[(w4 >> 26) & 0xF]));
}

/// x02's source with w5[31:30] = 10 (594, 1890): the third slot's value, written or not, and the ALU's (1927, 2025) where
/// w5[16] gives the slot itself the X word (kit 798).
fn x02RFromX3(state: *const State, bundle: []const u32) RunError!u32 {
    return state.wide_read orelse x02X3Value(bundle, state.s);
}

/// The w4 slot's X word.  739: w5[10:9] gates the read: 01 reads X memory; 00 / 10 / 11 (the store, 730) give xd.
fn xSide(state: *State, bundle: []const u32) u32 {
    if ((bundle[5] >> 9) & 3 != 1) return state.xd;
    return state.readX(state.xAddr((bundle[4] >> 17) & 0x1F)) orelse 0;
}

/// The word a load slot takes: X with w5[14], else Y (2151, 2194).
fn loadWord(state: *State, bundle: []const u32) u32 {
    return if ((bundle[5] >> 14) & 1 == 1) xSide(state, bundle) else x02YSide(state, bundle);
}

/// x02's w4 slot, s<w4[6:3]> <- by mode w4[13:11] (fact 186, 187, 191, 545, 548): 101
/// memory, X:[A<w4[21:17]>] when w5[14], else the Y side; 001 / 010 by the w5[29:28] override:
/// 00 #head[26:11] (sign-extended under 001), 10 x01's T[w1[10:7]] (a =
/// e<w3[30:27]>, y = R<w5[25:22]>, b = e<w3[26:23]>; fns 0-2 seen), 01 A<w3[4:0]> + 1 (010 only;
/// 001 OPEN), 11 the Y side (a fresh read sign-extended, 863).
fn execX02Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w4 = bundle[4];
    const w5 = bundle[5];
    const mode: u32 = (w4 >> 11) & 7;
    const dest_s: u32 = (w4 >> 3) & 0xF;
    const v: u32 = if (mode >= 3 and mode <= 5) blk: {
        // 1881, 2151, 2194 (kit 796): the load's word, << 8, << 7 or as it is.
        const word = loadWord(state, bundle);
        break :blk switch (mode) {
            3 => (word & 0xFFFF) << 8,
            4 => (word & 0xFFFF) << 7,
            else => word,
        };
    } else switch ((w5 >> 28) & 3) {
        // 1249: mode 1's head[26:11] lands sign-extended (head fffff802 gave 0xFFFFFF).
        // 2026 (kit 696): and mode 2 without its sign.
        0 => if (mode == 1) sx16To24((bundle[0] >> 11) & 0xFFFF) else (bundle[0] >> 11) & 0xFFFF,
        // 2194 (kit 800): the e / R slot's AGU.
        2 => if (mode == 1) sx16To24(try x02Agu(state, bundle) & 0xFFFF) else try x02Agu(state, bundle) & 0xFFFF,
        // 1978 (kit 688; 953's asrc): the A slot's sum.
        1 => x02Sum(state, bundle),
        // 863: the Y side lands sign-extended under mode 001, the last word read too (kit 798), and not under 010 (2105).
        else => if (mode == 1) sx16To24(x02YSide(state, bundle)) else x02YSide(state, bundle),
    };
    // Read into s0, the word reaches no other slot of the bundle: s0 stays 0 (fact 652).
    state.setS(dest_s, v);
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

test "p by w4[15:14] and the count beside it (1889, kits 657, 658)" {
    // p2 <- by w4[15:14]; e4 <- e6 - 1 runs with each; Y:[e3] odd, then even; A5 against R7.
    for ([_]struct { sel: u32, y: u32 = 0x0A03, e6: u32 = 0x1060, want: u8 }{
        .{ .sel = 0, .want = 1 },
        .{ .sel = 1, .want = 1 },
        .{ .sel = 1, .e6 = 1, .want = 0 },
        .{ .sel = 2, .want = 0 },
        .{ .sel = 2, .y = 0x0A02, .want = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1000;
        state.e[6] = c.e6;
        state.p[2] = 1 - c.want;
        try state.putY(testing.allocator, 0x1000, c.y);
        try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0, 2 << 13, 3 << 27 | 6 << 23, c.sel << 14 | 0x0800 | 2, 3 << 11 });
        try testing.expectEqual([2]u32{ c.want, c.e6 - 1 }, [2]u32{ state.p[2], state.e[4] });
    }
}

test "p by the third slot's low bit: 0x1C with m 3, # 1 is s1 & 1 (1927, kit 657)" {
    for ([_][2]u32{ .{ 0x123, 0 }, .{ 0x91, 0 }, .{ 0x1C, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.p[2] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x00000382, 0x00000300, 0x00004000, 0x70480000, 0x04008000, 0x864008C4 });
        try testing.expectEqual(c[1], state.p[2]);
    }
}

test "w5[31:30] picks the word R, e and A take (1890, kits 657, 658)" {
    for ([_]struct { src: u32, want: u32 }{ .{ .src = 0, .want = 0x0A03 }, .{ .src = 3, .want = 0x0123 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1000;
        try state.putY(testing.allocator, 0x1000, 0x0A03);
        const w5: u32 = c.src << 30 | 3 << 17 | 1 << 12;
        try executeBundle(testing.allocator, &state, &.{ 0x123 << 11 | 2, 5 << 3, 7 << 17, 3 << 27 | 9 << 19, 0x0800, w5 });
        try testing.expectEqual([3]u32{ c.want, c.want, c.want }, [3]u32{ state.r[9], state.e[5], state.readA(7) });
    }
}

test "w1[17:15] = 0 is a signed 48-bit product cut in two (1891, kit 658)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x400001;
    state.s[4] = 0xC00000;
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x00002000, 5 << 9 | 4 << 5 | 3 << 1, 0, 6 << 7, 0 });
    const p: i64 = 2 * @as(i64, 0x400001) * -0x400000;
    try testing.expectEqual([2]u32{ @truncate(@as(u64, @bitCast(p >> 24)) & M24), @truncate(@as(u64, @bitCast(p)) & M24) }, [2]u32{ state.s[5], state.s[6] });
}

test "fns 12 to 17 add the bit-reversed sum in the second A write (1758, 1892, kits 598, 601)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[3] = 0x200;
    state.a[13] = 0x1000;
    state.r[6] = 4;
    // A3 <- A3 + 1, A2 <- A13 + rev(A3 + 1) over R6 = 4 bits.
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0, 12 << 22 | 3 << 17, 6 << 15 | 2 << 10 | 13 << 5 | 3, 0x0800, 0 });
    try testing.expectEqual([2]u32{ 0x201, 0x1208 }, [2]u32{ state.readA(3), state.readA(2) });
    // 1932: a width past 10 reverses nothing.
    state.a[3] = 0x230;
    state.r[6] = 11;
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0, 12 << 22 | 3 << 17, 6 << 15 | 2 << 10 | 13 << 5 | 3, 0x0800, 0 });
    try testing.expectEqual(@as(u32, 0x1231), state.readA(2));
}

test "w5[16] with a read gives the third slot the X word (1892, kit 601)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[7] = 0x200;
    try state.putX(testing.allocator, 0x200, 0x0E0007);
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0, 0, 0, 2 << 30 | 7 << 17 | 0x0800, 1 << 16 | 1 << 9 | 1 });
    try testing.expectEqual(@as(u32, 0x0E0007), state.s[6]);
}

test "w2[31:27] jumps by w1[28:18] under the plain jmp's modes, on a p that reads set (1893, 2149)" {
    for ([_]struct { mode: u32, off: u32 = 5, want: ?i32 = null, arms: bool = false }{
        .{ .mode = 0 },
        .{ .mode = 1, .off = 0x7F0, .want = -16 },
        .{ .mode = 2 },
        .{ .mode = 8, .arms = true },
        .{ .mode = 17, .off = 0, .want = 0 },
        .{ .mode = 18 },
        .{ .mode = 20 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try executeBundle(testing.allocator, &state, &.{ 0x00000002, c.off << 18, c.mode << 27, 0, 0x0800, 0 });
        try testing.expectEqual(c.want, state.pending_jmp_offset);
        try testing.expectEqual(c.arms, state.arm_now);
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

test "x02 mode 6 writes {w1[2:0], head[31:11]}; the X store takes the old s (facts 971, 1980)" {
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

test "0x02's slots under w4[13:11] = 0 and 1: products, the third slot's OR, s and e writes (1929, kit 681)" {
    const Case = struct { word: u5, bit: u5, dest: enum { s, e }, reg: u4, want: u32 };
    for ([_]Case{
        .{ .word = 5, .bit = 0, .dest = .s, .reg = 4, .want = 0xBF237A },
        .{ .word = 5, .bit = 19, .dest = .s, .reg = 4, .want = 0xBF237A },
        .{ .word = 1, .bit = 5, .dest = .e, .reg = 4, .want = 0 },
        .{ .word = 4, .bit = 1, .dest = .e, .reg = 4, .want = 0 },
        .{ .word = 4, .bit = 6, .dest = .s, .reg = 8, .want = 0 },
        .{ .word = 4, .bit = 11, .dest = .s, .reg = 3, .want = 0x12340F },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = 0x123457;
        state.s[2] = 0x7FFE0B;
        state.s[8] = 0x823;
        state.e[4] = 0x1040;
        var word = [6]u32{ 0x00000002, 0x00002000, 3 << 9 | 2 << 5 | 1 << 1, 0, 4 << 7, 0 };
        word[c.word] |= @as(u32, 1) << c.bit;
        try executeBundle(testing.allocator, &state, &word);
        try testing.expectEqual(c.want, if (c.dest == .s) state.s[c.reg] else state.e[c.reg]);
    }
}

test "x02 mode 1 with w5[29:28] = 01 gives s4, R8 and A1 the A slot's sum (1978, kit 688)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x210);
    state.s[3] = 0x323;
    state.s[4] = 0x423;
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x0002A010, 0x00020086, 0x00400001, 0x00000820, 0x58020000 });
    try testing.expectEqual(@as(u32, 0x211), state.s[4]);
    try testing.expectEqual(@as(u32, 0x211), state.r[8]);
    try testing.expectEqual(@as(u32, 0x211), state.readA(1));
}

test "the A compare's 23 is A > R unsigned, and R >= 0 on A0 (1979, kits 657, 687)" {
    for ([_][4]u32{ .{ 10, 0x2A0, 0x3007, 0 }, .{ 10, 0x2A0, 0x29F, 1 }, .{ 10, 0, 0, 0 }, .{ 0, 0, 0x3007, 1 }, .{ 0, 0, 0x8000, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(c[0], c[1]);
        state.r[7] = c[2];
        try executeBundle(testing.allocator, &state, &.{ 0x00382802, 0x00000018, 0x05C46000, 0x18000000 | c[0], 0x0000C000, 0xC1E40800 });
        try testing.expectEqual(@as(u8, @intCast(c[3])), state.p[3]);
    }
}

test "0x02's p is 1 where the immediate w5[31:30] = 3 picks is even (2135, kit 638)" {
    for ([_]struct { head: u32, want: u8 }{ .{ .head = 0x000E0002, .want = 1 }, .{ .head = 0x000E0802, .want = 0 } }) |c| {
        var state = State{};
        defer state.deinit(std.testing.allocator);
        try bundle_zig.executeBundle(std.testing.allocator, &state, &.{ c.head, 0x40000020, 0x86D0E001, 0x00100000, 0x00108000, 0xC0860600 });
        try std.testing.expectEqual(c.want, state.p[7]);
    }
}

test "w4 mode 4 is the fresh Y word << 7 (2151, kit 745)" {
    for ([_]struct { w5: u32, want: u32 }{ .{ .w5 = 0, .want = 0 }, .{ .w5 = 1 << 12, .want = 0x0A07 << 7 }, .{ .w5 = 1 << 14, .want = 0x0123 << 7 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[7] = 0x40;
        state.xd = 0x040123;
        try state.putY(testing.allocator, 0x40, 0x0A07);
        try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x2000, 0, 0x38000000, 4 << 11 | 5 << 3, c.w5 });
        try testing.expectEqual(c.want, state.s[5]);
    }
}

test "w1[17:16] = 01 adds X to both operands as one 48-bit sum (2151, kit 745)" {
    var state = State{};
    state.xd_pre = 0xB5B5B5;
    state.s[1] = 0x123457;
    state.s[2] = 0x7FFE0B;
    const pair = try multiply(&state, &.{ 0x2, 0x12000, 2 << 5 | 1 << 1 }, &state.s, true);
    try testing.expectEqual([2]u32{ 0xC7E958, 0x35B30B }, [2]u32{ pair.hi, pair.lo });
}

test "w5[21] picks the A slot's second table and leaves A<w3[9:5]> out, but for fns 21 and 25 to 31 (2216, kits 845, 846)" {
    for ([_][3]u32{ // fn, A5, A8
        .{ 0, 0x386, 0x386 }, .{ 16, 0x385, 0x1C2 }, .{ 18, 0x5D, 0x5D },   .{ 21, 0x385, 0x6BE }, .{ 22, 0x5C, 0x5C }, .{ 23, 0x329, 0x329 }, .{ 24, 0x329, 0x329 },
        .{ 25, 0, 0x339 },    .{ 26, 0x385, 0x6BE }, .{ 28, 0x385, 0x6BE }, .{ 31, 0x385, 0x6BE },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(7, 0x385);
        state.setA(3, 0x339);
        state.r[4] = 0x5C;
        try executeBundle(testing.allocator, &state, &.{ 0x00000502, 0x00000010, c[0] << 22 | 0x000A0000, 0x00002067, 0x04022848, 0x81224350 });
        try testing.expectEqual([2]u32{ c[1], c[2] }, [2]u32{ state.a[5], state.a[8] });
    }
}
