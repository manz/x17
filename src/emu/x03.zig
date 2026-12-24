//! Low5 0x03.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10IEval = agu_zig.agu10IEval;
const aguFlag = agu_zig.aguFlag;
const aguFlagImm = agu_zig.aguFlagImm;
const agu10qEval = agu_zig.agu10qEval;
const aguWraps = agu_zig.aguWraps;
const aguXrEval = agu_zig.aguXrEval;
const wrapOnce = agu_zig.wrapOnce;

const alu_zig = @import("alu.zig");
const adderM = alu_zig.adderM;
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const mac_zig = @import("mac.zig");
const Mac = mac_zig.Mac;
const mac48 = mac_zig.mac48;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const x00_zig = @import("x00.zig");
const cond646 = x00_zig.cond646;

const x02_zig = @import("x02.zig");
const mpyOperand = x02_zig.mpyOperand;

const x18_zig = @import("x18.zig");
const SWrite = x18_zig.SWrite;

/// 1860 (kit 648, one field at a time), every slot reading before any writes, two slots on one register writing
/// their OR:
///   ten = fn w1[10:7] of e<w3[30:27]>, R<w5[25:22]>: AGU10 with w5[20], else AGU10Q with q = e<w3[26:23]>
///   three = aguXrEval[w2[26:22]](A<w3[4:0]>, R<w5[25:22]>), fns 6 to 11 modulo R<w3[18:15]>, stepped8 with w5[8]
///   Y = Y:[e<w3[30:27]>] with w5[21], else yd; X = X:[A<{w1[2:0], h[31:30]}>] with w5[19:18] = 1, else xd
///   D by w5[31:30]: 0 Y, 1 the product's low half, 2 the ALU slot
///   e<w1[6:3]> <- D with w5[4], else ten
///   e<{w4[2:0], w3[31]}> <- the count: e<w3[26:23]> - 1 with w5[20] (another function in fns 12 to 15), else ten
///   p<w2[16:13]> <- by w4[15:14]: 0 set, 1 the count > 0 (signed), 2 D = 0, 3 three's compare
///   R<w3[22:19]> <- by w5[27:26]: 0 D, 1 ten, 2 three, 3 ten | three
///   A<w2[21:17]> <- D with w5[5], else three; A<w3[14:10]> <- three + (w5[8] ? #{w5[0], w4[31:17]} : A<w3[9:5]>)
///   s<w4[6:3]> <- by w4[13:11]: 0 and 7 zero, 1 / 2 the word of w5[29:28] (1 three, 2 ten, 3 Y) signed / not, 3
///     Y << 8, 4 Y << 7, 5 Y or X with w5[1]
///   s<h[18:15]> <- the ALU slot, or X with w5[3]; s<w2[12:9]> <- the product's high half, or X with w5[6];
///     s<w4[10:7]> <- its low half
///   X:[A<{w1[2:0], h[31:30]}>] <- s<{w2[0], w1[31:29]}> with w5[19:18] = 3; Y:[e<w3[30:27]>] <- s<w5[12:9]> with
///     w5[21] and w5[13] (902)
/// One source is not understood: s mode 6, w5[29:28] = 0 and w5[31:30] = 3 all read 0x1D00 in the kit; refused.
pub fn execX03(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const dst = Dests.of(bundle);
    // 1206 (inferred): a step from A0 right after a head immediate may read A0 as that immediate (649).
    if (dst.a != 0 and (w5 >> 5) & 1 == 0 and w3 & 0x1F == 0 and state.head_imm_last) return RunError.UnknownForm;
    const y_addr: u32 = state.e[(w3 >> 27) & 0xF];
    const y_store = (w5 >> 21) & 1 == 1 and (w5 >> 13) & 1 == 1;
    const x_addr: u32 = state.readA(((w1 & 7) << 2) | (bundle[0] >> 30));
    var v = try Values.of(state, bundle, y_addr, y_store);
    if ((w5 >> 18) & 3 == 1) v.x = (state.readX(x_addr) orelse 0) & M24;
    if (w5 >> 30 == 2 or (dst.alu != 0 and (w5 >> 3) & 1 == 0)) v.alu = try aluSlot(state, bundle);

    const count = if (dst.count | dst.p == 0) 0 else countOf(state, bundle, v.ten);
    const flag: bool = dst.p != 0 and switch ((w4 >> 14) & 3) {
        0 => true,
        1 => sx16(count) > 0,
        2 => (try v.d(state, bundle)) == 0,
        else => try threeFlag(state, bundle, v.three),
    };
    const e_val = if (dst.e != 0 and (w5 >> 4) & 1 == 1) try v.d(state, bundle) else v.ten;
    const r_val = if (dst.r == 0) 0 else switch ((w5 >> 26) & 3) {
        0 => try v.d(state, bundle),
        1 => v.ten,
        2 => v.three,
        else => v.ten | v.three,
    };
    const a_val = if (dst.a != 0 and (w5 >> 5) & 1 == 1) try v.d(state, bundle) else v.three;
    const a2_val = if (dst.a2 != 0) secondStep(state, bundle, v.three) else 0;
    const s_val = if (dst.s != 0) try sValue(bundle, v) else 0;
    const alu_val = if ((w5 >> 3) & 1 == 1) v.x else v.alu;
    const xf: u32 = (w5 >> 9) & 0xF;
    const hi: ?SWrite = if ((w5 >> 6) & 1 == 1) .{ .dest = (w2 >> 9) & 0xF, .value = v.x } else try productHigh(state, bundle, xf);
    // w5[7] cleared the low half beside yd = 0: what it selects is OPEN.
    if ((w5 >> 7) & 1 == 1 and (w4 >> 7) & 0xF != 0) return RunError.UnknownForm;
    const lo = try productLowSlot(state, bundle, xf);
    const x_word = state.s[((w2 & 1) << 3) | (w1 >> 29)] & M24;
    const y_word = state.s[(w5 >> 9) & 0xF] & 0xFFFF;

    try control(state, bundle, dst.p);
    if ((w5 >> 18) & 3 == 3) try state.putX(gpa, x_addr, x_word);
    if (y_store) state.putY(gpa, y_addr, y_word) catch return RunError.OutOfMemory;
    if ((w5 >> 21) & 1 == 1 and !y_store) state.yd = v.y;
    if (dst.p != 0) state.p[dst.p] = @intFromBool(flag);
    if (dst.e != 0) state.e[dst.e] = e_val;
    if (dst.count != 0) state.e[dst.count] = if (dst.count == dst.e) e_val | count else count;
    if (dst.r != 0) state.r[dst.r] = r_val;
    if (dst.a != 0) state.setA(dst.a, a_val);
    if (dst.a2 != 0) {
        state.setA(dst.a2, if (dst.a2 == dst.a) a_val | a2_val else a2_val);
        // 1201: an x03.agu pin of A31 is an address stx stores through.
        if (dst.a2 == 31) state.a31_by = .agu;
    }
    var put = SPut{ .state = state };
    put.word(dst.alu, alu_val);
    put.word(dst.s, s_val);
    if (hi) |w| put.word(w.dest, w.value);
    if (lo) |w| put.word(w.dest, w.value);
}

/// s writes of one bundle: two on one register leave their OR (kit 648).
pub const SPut = struct {
    state: *State,
    done: u16 = 0,

    pub fn word(self: *SPut, dest: u32, value: u32) void {
        if (dest == 0) return;
        const bit = @as(u16, 1) << @intCast(dest);
        self.state.s[dest] = if (self.done & bit != 0) self.state.s[dest] | value else value;
        self.done |= bit;
    }
};

const Dests = struct {
    alu: u32,
    e: u32,
    count: u32,
    p: u32,
    r: u32,
    a: u32,
    a2: u32,
    s: u32,

    fn of(bundle: []const u32) Dests {
        return .{
            .alu = (bundle[0] >> 15) & 0xF,
            .e = (bundle[1] >> 3) & 0xF,
            .count = ((bundle[4] & 7) << 1) | (bundle[3] >> 31),
            .p = (bundle[2] >> 13) & 0xF,
            .r = (bundle[3] >> 19) & 0xF,
            .a = (bundle[2] >> 17) & 0x1F,
            .a2 = (bundle[3] >> 10) & 0x1F,
            .s = (bundle[4] >> 3) & 0xF,
        };
    }
};

/// The words the slots select from.
const Values = struct {
    ten: u32,
    three: u32,
    y: u32,
    x: u32,
    alu: u32 = 0,
    y_store: bool,

    fn of(state: *const State, bundle: []const u32, y_addr: u32, y_store: bool) RunError!Values {
        const w3 = bundle[3];
        const w5 = bundle[5];
        const fn_op = bundle[1] >> 7;
        const r = state.r[(w5 >> 22) & 0xF];
        const x = state.e[(w3 >> 27) & 0xF];
        return .{
            .ten = if ((w5 >> 20) & 1 == 1) try agu10IEval(fn_op, x, r, 0) else agu10qEval(fn_op, x, r, state.e[(w3 >> 23) & 0xF]),
            .three = three(state, bundle, r),
            .y = if ((w5 >> 21) & 1 == 1 and !y_store) (state.getY(y_addr) orelse 0) & 0xFFFF else state.yd & 0xFFFF,
            .x = state.xd & M24,
            .y_store = y_store,
        };
    }

    fn d(v: Values, state: *const State, bundle: []const u32) RunError!u32 {
        return switch (bundle[5] >> 30) {
            // A bundle that stores Y read back 0x1101 (519): OPEN.
            0 => if (v.y_store) RunError.UnknownForm else v.y,
            1 => (try lowHalf(state, bundle, (bundle[5] >> 9) & 0xF)) & 0xFFFF,
            2 => v.alu & 0xFFFF,
            else => RunError.UnknownForm,
        };
    }
};

fn three(state: *const State, bundle: []const u32, r: u32) u32 {
    const w3 = bundle[3];
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const x = state.readA(w3 & 0x1F);
    if ((bundle[5] >> 8) & 1 == 1 and fn_op >= 21) return stepped8(fn_op, x, r, immediate(bundle));
    const sum = aguXrEval(fn_op, x, r);
    return if (aguWraps(fn_op)) wrapOnce(state, sum, (w3 >> 15) & 0xF) else sum;
}

fn threeFlag(state: *const State, bundle: []const u32, step: u32) RunError!bool {
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const x = state.readA(bundle[3] & 0x1F);
    const r = state.r[(bundle[5] >> 22) & 0xF];
    if ((bundle[5] >> 8) & 1 == 1) return aguFlagImm(fn_op, x, r, step, immediate(bundle));
    return aguFlag(fn_op, x, r, step);
}

fn immediate(bundle: []const u32) u32 {
    return ((bundle[5] & 1) << 15) | (bundle[4] >> 17);
}

/// three's fns 21 to 31 with w5[8] (1225, 1842, kit 647).
fn stepped8(fn_op: u32, x: u32, r: u32, i: u32) u32 {
    return switch (fn_op) {
        22 => r,
        23, 24 => x -% r,
        25 => 0,
        else => x -% i,
    } & 0xFFFF;
}

/// A<w3[14:10]>: three plus z or the immediate; fn 16 halves x first, and the fns that already took it add none.
fn secondStep(state: *const State, bundle: []const u32, step: u32) u32 {
    const w3 = bundle[3];
    const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
    const imm = (bundle[5] >> 8) & 1 == 1;
    if (fn_op == 21 or (imm and fn_op >= 26)) return step;
    const base = if (fn_op == 16) (state.readA(w3 & 0x1F) & 0xFFFF) >> 1 else step;
    return (base +% if (imm) immediate(bundle) else state.readA((w3 >> 5) & 0x1F)) & 0xFFFF;
}

fn countOf(state: *const State, bundle: []const u32, ten: u32) u32 {
    const w5 = bundle[5];
    if ((w5 >> 20) & 1 == 0) return ten;
    const q = state.e[(bundle[3] >> 23) & 0xF];
    const y = state.r[(w5 >> 22) & 0xF] & 0xFFFF;
    return switch ((bundle[1] >> 7) & 0xF) {
        12 => y,
        13 => ten,
        14 => y >> 1,
        15 => q +% (y >> 1),
        else => q -% 1,
    } & 0xFFFF;
}

fn sValue(bundle: []const u32, v: Values) RunError!u32 {
    const w5 = bundle[5];
    const mode: u32 = (bundle[4] >> 11) & 7;
    const takes_y = mode == 3 or mode == 4 or (mode == 5 and (w5 >> 1) & 1 == 0) or ((mode == 1 or mode == 2) and (w5 >> 28) & 3 == 3);
    if (takes_y and v.y_store) return RunError.UnknownForm;
    switch (mode) {
        0, 7 => return 0,
        1, 2 => {
            const word = switch ((w5 >> 28) & 3) {
                1 => v.three,
                // 519: fn 2 with e index 0 read 0x3422 here: OPEN.
                2 => if ((bundle[1] >> 7) & 0xF == 2 and w5 >> 20 & 1 == 0 and (bundle[3] >> 23) & 0xF == 0) return RunError.UnknownForm else v.ten,
                3 => v.y,
                else => return RunError.UnknownForm,
            } & 0xFFFF;
            return if (mode == 1) sx16To24(word) else word;
        },
        3 => return v.y << 8,
        4 => return v.y << 7,
        5 => return if ((w5 >> 1) & 1 == 1) v.x else v.y,
        else => return RunError.UnknownForm,
    }
}

/// The ALU slot: the head's class-05 fields, a = s<h[14:11]>, b = s<h[29:26]>.  Codes 0x14 and 0x23 read
/// cond646[h[22:19]] on p<w5[17:14]> as 0x00's do (INFERRED from 1855; 569, 570, 606 saw the bits matter).
fn aluSlot(state: *const State, bundle: []const u32) RunError!u32 {
    const h = bundle[0];
    const a = sx24(state.s[(h >> 11) & 0xF]);
    const b = sx24(state.s[(h >> 26) & 0xF]);
    const code: u32 = (h >> 5) & 0x3F;
    const k: u32 = (bundle[5] >> 14) & 0xF;
    if (k != 0 and (code == 0x14 or code == 0x23)) {
        const on = cond646((h >> 19) & 0xF, state.p[k] != 0);
        const t = adderM(@intCast((h >> 23) & 7), a, b, 0);
        const sum: i64 = if (on) t.x + t.y + t.c else if (code == 0x23) a else ~t.x + ~t.y + t.c;
        return @as(u32, @truncate(@as(u64, @bitCast(sum)))) & M24;
    }
    return (try aluWord(h, a, b)) orelse RunError.UnknownForm;
}

/// Jumps to q + sx11(w1[28:18]), two delay slots (329, 394, 679, 680, 682): w2[28:27] = 01 always; w2[28] = 1 on
/// p<w5[17:14]>, p0 reading 1, taken when it equals w2[27] | w2[29] (1337, 1619, 1806).  p is read before the
/// count writes it, so a loop on its own count sees it one pass late (675).
fn control(state: *State, bundle: []const u32, p_dest: u32) RunError!void {
    const w2 = bundle[2];
    const by_p = (w2 >> 28) & 1 == 1;
    const sense = ((w2 >> 27) | (w2 >> 29)) & 1 == 1;
    if (!by_p) {
        // w2[31:29] = 001 never came back (kit 648), 011 hung later beside w4 mode 5 (673); 902's 011 ran.
        const class = w2 >> 29;
        if (class == 1 or (class == 3 and (bundle[4] >> 11) & 7 == 5)) return RunError.UnknownForm;
        if ((w2 >> 27) & 1 == 0) return;
    }
    const k: u32 = (bundle[5] >> 14) & 0xF;
    const taken = !by_p or (k == 0 or state.p[k] != 0) == sense;
    if (by_p) state.shadow_jr = if (taken) .taken else .not_taken;
    if (!taken) return;
    const off = @as(i32, @bitCast(((bundle[1] >> 18) & 0x7FF) << 21)) >> 21;
    if (off == 0 and (!by_p or k != p_dest or k == 0)) return RunError.RunawayProgram;
    state.pending_jmp_offset = off;
}

/// The multiplier (156, 185, 254, 603-605, 663, 701, 1860): 0x18's class 110 unit, a = s<w2[4:1]>, b = s<w2[8:5]>,
/// mode w1[13:11] of the table w1[16] picks.  w1[14] = 1 adds the pair {s<{w2[0], w1[31:29]}> : s<xf>}, 0 the one
/// register s<xf> on the high half, index 0 being xd << 8; w1[15] rounds the high half; w1[17] keeps the product
/// undoubled.
const Product = struct {
    m: Mac,
    /// The 48-bit accumulate of the running MAC (701), its low half carrying into the high one.
    acc: ?i64,

    fn of(state: *const State, bundle: []const u32, xf: u32) Product {
        const w1 = bundle[1];
        const w2 = bundle[2];
        const xi = ((w2 & 1) << 3) | (w1 >> 29);
        const integer = (w1 >> 17) & 1 == 1;
        const a = state.s[(w2 >> 1) & 0xF];
        const b = state.s[(w2 >> 5) & 0xF];
        const p: u64 = @as(u64, a & M24) * (b & M24);
        const latch = (state.xd << 8) & M24;
        const m = Mac{
            .integer = integer,
            .w21 = (w1 >> 14) & 1 == 1,
            .w22 = (w1 >> 15) & 1 == 1,
            .w23 = (w1 >> 16) & 1 == 1,
            .mode = (w1 >> 11) & 7,
            .a = a,
            .b = b,
            .p_lo = @truncate((if (integer) p else p << 1) & M24),
            .xi = if (xi == 0) latch else state.s[xi],
            .xf = if (xf == 0) latch else state.s[xf],
            .field = xf != 0,
        };
        const pair = m.w21 and !m.w23 and !integer and m.mode >= 4;
        // Index 0 is xd << 8 on the high half alone (kit 648).
        const x_lo = if (xf == 0) 0 else m.xf;
        return .{ .m = m, .acc = if (pair) mac48(m.mode, m.xi, x_lo, a, b) else null };
    }

    fn high(p: Product, state: *const State, bundle: []const u32) RunError!u32 {
        const m = p.m;
        if (p.acc) |acc| {
            const half: i64 = if (m.w22) 1 << 23 else 0;
            return @truncate(@as(u64, @bitCast(std.math.clamp(acc + half, -(1 << 47), (1 << 47) - 1) >> 24)) & M24);
        }
        if (m.integer) return if (m.mode == 0 and !m.w23) 0 else m.hiInteger(shifted(state, bundle)) catch |err| if (m.mode == 4) shifted(state, bundle) else err;
        return if (m.mode == 4 and !m.w23) m.product() else m.hiFraction();
    }

    fn low(p: Product) RunError!u32 {
        const m = p.m;
        if (p.acc) |acc| return @truncate(@as(u64, @bitCast(acc)) & M24);
        if (!m.w23 and m.mode == 0) return 0; // 1856
        return if (m.mode == 4 and !m.w23) m.p_lo else m.lo();
    }
};

/// The undoubled product >> 24 (185): b signed with w1[15], a with w1[15] != w1[16].
fn shifted(state: *const State, bundle: []const u32) u32 {
    const w1 = bundle[1];
    const b15 = (w1 >> 15) & 1 == 1;
    const b16 = (w1 >> 16) & 1 == 1;
    const p = mpyOperand(state.s[(bundle[2] >> 1) & 0xF], b15 != b16) * mpyOperand(state.s[(bundle[2] >> 5) & 0xF], b15);
    return @truncate(@as(u64, @bitCast(p >> 24)) & M24);
}

/// s<w2[12:9]> <- the high half; `xf` is the pair's low register.
pub fn productHigh(state: *const State, bundle: []const u32, xf: u32) RunError!?SWrite {
    const dest: u32 = (bundle[2] >> 9) & 0xF;
    return if (dest == 0) null else .{ .dest = dest, .value = try Product.of(state, bundle, xf).high(state, bundle) };
}

/// s<w4[10:7]> <- the low half, all 24 bits (663).
pub fn productLowSlot(state: *const State, bundle: []const u32, xf: u32) RunError!?SWrite {
    const dest: u32 = (bundle[4] >> 7) & 0xF;
    return if (dest == 0) null else .{ .dest = dest, .value = try lowHalf(state, bundle, xf) };
}

pub fn lowHalf(state: *const State, bundle: []const u32, xf: u32) RunError!u32 {
    return Product.of(state, bundle, xf).low();
}

/// The multiply's low half as an R slot reads it (fact 516, 522): (a * b)[15:0], the
/// product doubled first unless w1[17].
pub fn productLow(a: u32, b: u32, w1: u32) u32 {
    const prod: u64 = @bitCast(@as(i64, sx24(a)) * sx24(b));
    const sh: u6 = if ((w1 >> 17) & 1 == 1) 0 else 1;
    return @truncate((prod << sh) & 0xFFFF);
}

test "x03's Y load beside w5[29:28] = 3 is signed in w4 mode 1, unsigned in mode 2 (fact 1844)" {
    for ([_][3]u32{ .{ 0xFFDA, 0xFFFFDA, 0x00FFDA }, .{ 0x8000, 0xFF8000, 0x008000 }, .{ 0x7FFF, 0x007FFF, 0x007FFF } }) |c| {
        for ([_]u32{ 0x01004835, 0x01005035 }, c[1..3]) |w4, want| {
            var state = State{};
            defer state.deinit(testing.allocator);
            state.e[10] = 0x1700;
            try state.putY(testing.allocator, 0x1700, c[0]);
            try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000170, 0x0140A000, 0x57001405, w4, 0x30300100 });
            try testing.expectEqual(want, state.s[6]);
        }
    }
}

test "x03's tap carries a rounded product, an A step and an e sum (facts 1842, 1843)" {
    // Kit 629: s8 <- round(s11 * s8), A2 <- A1 - 2, e6 <- e2 + R1.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x000823;
    state.s[11] = 0x000B23;
    state.e[2] = 0x1020;
    state.r[1] = 0x3001;
    state.setA(1, 0x210);
    state.setA(3, 0x230);
    try executeBundle(testing.allocator, &state, &.{ 0xC0000003, 0x0000A330, 0x05441116, 0x10000001, 0x00042858, 0x00540102 });
    try testing.expectEqual(@as(u32, 1), state.s[8]);
    try testing.expectEqual(@as(u32, 0x20E), state.readA(2));
    try testing.expectEqual(@as(u32, 0x4021), state.e[6]);
}

test "x03's A steps run beside w4 mode 0 with w5[8] (fact 1842)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(10, 0x2A0);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00200000, 0x19460000, 0x0000140A, 0x00800000, 0x00004100 });
    try testing.expectEqual(@as(u32, 0x2A0), state.readA(3));
    try testing.expectEqual(@as(u32, 0x2E0), state.readA(5));
}

test "x03.acp's A0 base right after a head immediate refuses (1206)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const lde = try asm_mod.assembleOne("lde e6, #0x120");
    const acp = try asm_mod.assembleOne("x03.acp A5, A0, e6, #0");
    const acp_y = try asm_mod.assembleOne("x03.acp A5, A0, e6, #1");
    try executeBundle(testing.allocator, &state, lde.slice());
    try executeBundle(testing.allocator, &state, acp_y.slice());
    try executeBundle(testing.allocator, &state, lde.slice());
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, acp.slice()));
    try executeBundle(testing.allocator, &state, (try asm_mod.assembleOne("alu s0, s0, s0, #0")).slice());
    try executeBundle(testing.allocator, &state, acp.slice());
}

/// Kit 648's frame: e<k> 0x1000 + 0x10 k, R<k> 0x3000 + k, A<k> 0x200 + 0x10 k, s<k> 0x100 k + 0x23, Y:[e<k>] 0xA00 + k.
fn kit648(state: *State) !void {
    for (1..16) |i| {
        const k: u32 = @intCast(i);
        state.e[k] = 0x1000 + 0x10 * k;
        state.r[k] = 0x3000 + k;
        state.setA(k, 0x200 + 0x10 * k);
        state.s[k] = 0x100 * k + 0x23;
        try state.putY(testing.allocator, state.e[k], 0xA00 + k);
    }
}

/// An 0x03 word of kit 648: e3 and R1 <- ten or by `w5`, A7 <- three, e2 the count, p3; x = e4 or A4, y = R6, q = e5.
fn word648(fn_ten: u32, fn_three: u32, p_mode: u32, w5: u32) [6]u32 {
    return .{ 5 << 26 | 7 << 15 | 4 << 11 | 3, fn_ten << 7 | 3 << 3, fn_three << 22 | 7 << 17 | 3 << 13, 4 << 27 | 5 << 23 | 1 << 19 | 9 << 10 | 11 << 5 | 4, p_mode << 14 | 1, w5 | 6 << 22 };
}

test "x03's e, R and count slots: ten, and the stepped count with w5[20] (1860, kit 648)" {
    for ([_][3]u32{ .{ 0, 0, 0x1040 }, .{ 1, 0, 0x3006 }, .{ 2, 0, 0x1050 }, .{ 2, 1, 0x1041 }, .{ 4, 0, 0xCFFA }, .{ 4, 1, 0x103F }, .{ 5, 0, 0x1051 }, .{ 5, 1, 0x3005 }, .{ 6, 0, 0x4046 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit648(&state);
        try executeBundle(testing.allocator, &state, &word648(c[0], 5, 1, 1 << 26 | c[1] << 20));
        const count: u32 = if (c[1] == 1) 0x104F else c[2];
        try testing.expectEqual([4]u32{ c[2], c[2], count, @intFromBool(sx16(count) > 0) }, [4]u32{ state.e[3], state.r[1], state.e[2], state.p[3] });
    }
}

test "x03's A slots: three, and three + A<w3[9:5]> (1860, kit 648)" {
    for ([_][2]u32{ .{ 2, 0x3246 }, .{ 4, 0xFDC0 }, .{ 22, 0x3006 }, .{ 26, 0x3006 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit648(&state);
        try executeBundle(testing.allocator, &state, &word648(0, c[0], 0, 2 << 26));
        try testing.expectEqual([3]u32{ c[1], (c[1] + 0x2B0) & 0xFFFF, c[1] }, [3]u32{ state.readA(7), state.readA(9), state.r[1] });
    }
}

test "x03's D, the ALU slot here, goes where w5[5:4] send it; R takes D, ten, three or both (1860, kit 648)" {
    const Row = struct { mux: u32, r: u32, want: [3]u32 };
    for ([_]Row{
        .{ .mux = 0, .r = 0, .want = .{ 0x4046, 0x946, 0x240 } },
        .{ .mux = 1, .r = 0, .want = .{ 0x946, 0x946, 0x240 } },
        .{ .mux = 2, .r = 0, .want = .{ 0x4046, 0x946, 0x946 } },
        .{ .mux = 3, .r = 0, .want = .{ 0x946, 0x946, 0x946 } },
        .{ .mux = 0, .r = 1, .want = .{ 0x4046, 0x4046, 0x240 } },
        .{ .mux = 0, .r = 2, .want = .{ 0x4046, 0x240, 0x240 } },
        .{ .mux = 0, .r = 3, .want = .{ 0x4046, 0x4246, 0x240 } },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit648(&state);
        try executeBundle(testing.allocator, &state, &word648(6, 5, 0, 2 << 30 | c.r << 26 | c.mux << 4));
        try testing.expectEqual(c.want, [3]u32{ state.e[3], state.r[1], state.readA(7) });
        try testing.expectEqual(@as(u32, 0x946), state.s[7]);
    }
}
