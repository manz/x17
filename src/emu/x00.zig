//! Low5 0x00 and 0x01: the seven-syllable bundles.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const agu10IEval = agu_zig.agu10IEval;
const agu10qEval = agu_zig.agu10qEval;
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;

const alu_zig = @import("alu.zig");
const ALU05 = alu_zig.ALU05;
const adderM = alu_zig.adderM;
const alu05Shift = alu_zig.alu05Shift;
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const empty_link = bundle_zig.empty_link;
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const roundShr = num_zig.roundShr;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const x03_zig = @import("x03.zig");
const productLow = x03_zig.productLow;

/// 0x10 with a class-100 second (fact 269, 283): the head is a 0x05
/// ALU word (a = s<head[14:11]>, b = s<head[29:26]>) written to R<w1[24:21]>.
const X01_OPS = [16][]const u8{ "a", "y", "b", "-a", "-y", "b+1", "a+y", "a-y", "0", "0", "y", "y", "y-b", "b-y", "y-b+1", "y-b-1" };

/// 0x01's w1[10:7] on the s slot's e path (fact 234): a = e<w4[8:5]>, b = e<w4[4:1]>.  Its y is OPEN.
fn x01Op(op: u32, a: u32, b: u32) RunError!u32 {
    if (std.mem.indexOfScalar(u8, X01_OPS[op & 0xF], 'y') != null) return RunError.UnknownForm;
    return agu10qEval(op, a, 0, b);
}

/// 0x00's address units (1855, kit 644).
const X00Units = struct {
    /// w1[10:7] of a = e<w4[8:5]>, y = R<w4[27:24]>: AGU10 with w5[3], else AGU10Q with q = e<w4[4:1]> (kit
    /// 645, all 16).  Read only by the slots that select it.
    ten: RunError!u32,
    /// aguXrEval[w2[31:27]](A<w3[9:5]>, R<w4[27:24]>).
    three: u32,
    /// e<w4[4:1]> - 1 with w5[3], else ten.
    count: RunError!u32,

    fn of(state: *const State, bundle: []const u32) X00Units {
        const w1 = bundle[1];
        const w4 = bundle[4];
        const a: u32 = state.e[(w4 >> 5) & 0xF];
        const b: u32 = state.e[(w4 >> 1) & 0xF];
        const y: u32 = state.r[(w4 >> 24) & 0xF];
        const counts = (bundle[5] >> 3) & 1 == 1;
        const ten = if (counts) agu10IEval((w1 >> 7) & 0xF, a, y, (bundle[0] >> 11) & 0xFFFF) else agu10qEval(w1 >> 7, a, y, b);
        return .{
            .ten = ten,
            .three = aguXrEval(bundle[2] >> 27, state.readA((bundle[3] >> 5) & 0x1F), y),
            .count = if (counts) (b -% 1) & 0xFFFF else ten,
        };
    }
};

/// 0x00's e, A and p writes (1855), values read before the bundle's writes:
///   e<w1[6:3]> <- D with w4[20], else ten
///   e<w4[12:9]> <- the count; both on one e write their OR
///   A<w3[24:20]> <- D with w4[21], else three; A<w3[19:15]> <- three + A<w3[14:10]> (x >> 1 in fn 16, three alone in fn 21)
///   p<w2[17:14]> <- by w5[31:30]: 0 set with ALU code 0 (kit 646) or w2[9:6] = 0 (9 clears
///   beside code 0x0E, 1427; the rest OPEN, no write), 1 the
///   count > 0 (signed), 2 D = 0, 3 three's compare (aguFlag)
const X00Beside = struct {
    e: u32 = 0,
    count: u32 = 0,
    a: u32,
    a2: u32,
    p: ?bool,

    fn of(state: *const State, bundle: []const u32, units: X00Units) RunError!X00Beside {
        const w4 = bundle[4];
        const w5 = bundle[5];
        const on_e = (bundle[1] >> 3) & 0xF != 0 and (w4 >> 20) & 1 == 1;
        const on_a = (bundle[3] >> 20) & 0x1F != 0 and (w4 >> 21) & 1 == 1;
        const d: u32 = if (on_e or on_a) try dValue(state, bundle) else 0;
        const flags = (bundle[2] >> 14) & 0xF != 0;
        const fn_a: u32 = bundle[2] >> 27;
        const z = state.readA((bundle[3] >> 10) & 0x1F);
        var r = X00Beside{
            .a = if (on_a) d else units.three,
            .a2 = switch (fn_a) {
                16 => ((state.readA((bundle[3] >> 5) & 0x1F) & 0xFFFF) >> 1) +% z,
                21 => units.three,
                else => units.three +% z,
            } & 0xFFFF,
            .p = if (!flags) null else switch (w5 >> 30) {
                0 => if ((bundle[0] >> 5) & 0x3F == 0) true else switch ((bundle[2] >> 6) & 0xF) {
                    0 => true,
                    9 => false,
                    else => null,
                },
                1 => sx16(try units.count) > 0,
                2 => (try dValue(state, bundle)) == 0,
                else => aguFlag(fn_a, state.readA((bundle[3] >> 5) & 0x1F), state.r[(w4 >> 24) & 0xF], units.three),
            },
        };
        if ((bundle[1] >> 3) & 0xF != 0) r.e = if ((w4 >> 20) & 1 == 1) d else try units.ten;
        if ((w4 >> 9) & 0xF != 0) r.count = try units.count;
        return r;
    }

    fn write(r: X00Beside, state: *State, bundle: []const u32) void {
        const w3 = bundle[3];
        const ed: u32 = (bundle[1] >> 3) & 0xF;
        const cd: u32 = (bundle[4] >> 9) & 0xF;
        if (ed != 0) state.e[ed] = r.e;
        if (cd != 0) state.e[cd] = if (cd == ed) r.e | r.count else r.count;
        if ((w3 >> 15) & 0x1F != 0) state.setA((w3 >> 15) & 0x1F, r.a2);
        if ((w3 >> 20) & 0x1F != 0) state.setA((w3 >> 20) & 0x1F, r.a);
        const pd: u32 = (bundle[2] >> 14) & 0xF;
        if (r.p) |v| if (pd != 0) {
            state.p[pd] = @intFromBool(v);
        };
    }
};

/// 0x00's D (595, 550's rule): w5[4] = 1 a fresh Y:[e<w4[8:5]>] (setting yd), 0 yd.
fn x00D(state: *const State, w4: u32, w5: u32, yd_new: *?u32) u32 {
    if ((w5 >> 4) & 1 == 0) return state.yd & 0xFFFF;
    const ri: u32 = (w4 >> 5) & 0xF;
    const v = (state.getY(if (ri == 0) 0 else state.e[ri]) orelse 0) & 0xFFFF;
    yd_new.* = v;
    return v;
}

/// The 7-word 0x00 bundle and 0x01 (head[29] inert), slots latched then
/// written (fact 227-230, 234, 241-244, 286):
/// s slot s<w6[15:12]> <- mux w6[3:1] (0 / sub / sub / D << 8 / D << 7 / D / #head[26:11] / 0),
///   sub-mux w5[24:23] (#imm / 1 / the w1[10:7] op / D), D = x00D (595, 724);
/// Y store Y:[e<w4[8:5]>] <- s<w4[16:13]>, X store X:[A<w2[22:18]>] <- sx24 s<w2[13:10]>,
///   enabled by w5[5:4] / w5[2:1] = 11 on 0x00 and 8 bits higher on 0x01;
/// ALU slot s<w6[7:4]> <- ALU05[head[10:5]](s<w6[23:20]>, s<w2[5:2]>), shift w2[9:6], m w5[29:27] (725);
/// MAC slot s<w6[11:8]> <- w4[23] = 1: xd (w4[17] = 1); else acc[15:0],
///   acc = mode w1[13:11]({s<w2[13:10]> : X_lo}, 2 s<w6[27:24]> s<w6[31:28]>),
///   X_lo = sx24 s<w4[15:13]>, or xd << 8 when w4[15:13] = 0 (755);
/// multiply s<w6[19:16]> <- mode w1[13:11](X = s<w2[13:10]>, P = s*s >> 23 (24 if w1[17])
///   rounded when w1[15] = 1);
/// control w3[4:0]: jr +w1[25:18], ja w1[25:18], two delay slots.
/// The 0x01 ALU slot s<w6[7:4]> (fact 498-500): w5[3:2] = 0x is the class-05 adder,
/// alu_word with a = s<w6[23:20]>, b = s<w2[5:2]>, m = w5[29:27], shift w2[9:6]; w4[19] inert.
/// w5[3:2] = 10 (source OPEN) and 11 (yd, not modelled) are refused, as are non-add codes with
/// a or m set.
fn x01Alu(state: *const State, h: u32, w2: u32, w5: u32, w6: u32) RunError!u32 {
    if ((w5 >> 3) & 1 == 1) return RunError.UnknownForm;
    const code: u32 = (h >> 5) & 0x3F;
    const a_idx: u32 = (w6 >> 20) & 0xF;
    const m: u32 = (w5 >> 27) & 7;
    const b: i64 = sx24(state.s[(w2 >> 2) & 0xF]);
    const i: i64 = (w2 >> 6) & 0xF;
    if (code == 0x1C) return x01Xori(m, b, i);
    if (code == 0x06) return x01Asr(m, b, i, sx24(state.s[a_idx]));
    return adderSlot(state, code, w2, a_idx, m);
}

/// The 0x00 / 0x01 class-05 slot over a = s<a_idx>, b = s<w2[5:2]>, shift w2[9:6], m (499, 725):
/// adder codes take a and m; other codes with a or m set are OPEN, refused.
fn adderSlot(state: *const State, code: u32, w2: u32, a_idx: u32, m: u32) RunError!u32 {
    const adder = switch (ALU05[code]) {
        .add, .addi, .sub => true,
        else => false,
    };
    if (!adder and (a_idx != 0 or m != 0)) return RunError.UnknownForm;
    const word: u32 = (code << 5) | (((w2 >> 6) & 0xF) << 19) | (m << 23);
    return (try aluWord(word, sx24(state.s[a_idx]), sx24(state.s[(w2 >> 2) & 0xF]))) orelse RunError.UnknownForm;
}

/// 0x01 slot xori (fact 502): m over b and i = w2[9:6], a ignored.  m5 counts the
/// redundant sign bits at 24 bits (24 for 0, 23 for -1).
pub fn x01Xori(m: u32, b: i64, i: i64) RunError!u32 {
    const r: i64 = switch (m) {
        0 => b ^ i,
        1 => ~(b ^ i),
        2 => b | i,
        3 => b & i,
        4 => ~i,
        5 => blk: {
            // norm(-1) = 23, norm(-2) = 22 (667 follow-up)
            if (b == 0) break :blk 24;
            const v: u32 = @intCast((if (b < 0) ~b else b) & M24);
            break :blk @as(i64, @clz(v)) - 9;
        },
        6 => i,
        7 => if (b < 0) b else i,
        else => unreachable,
    };
    return @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
}

/// 0x01 slot asr (fact 503-504, 506): ADDER_M[m](x = i, y = b) >> s<a>, arithmetic,
/// a < 0 shifting left; m7 is |b| (i ignored).  Counts >= 24 shift everything out; a left
/// shift past 24 bits wraps (measured on a positive value; negative overflow and counts below
/// -23 are refused, as are sums past 24 bits and |-2^23|).
fn x01Asr(m: u32, b: i64, i: i64, a: i32) RunError!u32 {
    if (a < -23) return RunError.UnknownForm;
    const v: i64 = if (m == 7) blk: {
        if (b == -0x800000) return RunError.UnknownForm;
        break :blk if (b < 0) -b else b;
    } else blk: {
        const t = adderM(@intCast(m), i, b, 0);
        break :blk t.x + t.y + t.c;
    };
    if (v < -0x800000 or v > 0x7FFFFF) return RunError.UnknownForm;
    if (a >= 0) return @as(u32, @truncate(@as(u64, @bitCast(v >> @intCast(@min(a, 24)))))) & M24;
    const r: i64 = v << @intCast(-a);
    if (v < 0 and r < -0x800000) return RunError.UnknownForm;
    return @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
}

/// 0x00's asr (727, 731, 732): ADDER_M[m](x = w2[8:6], y = b) >> s<a>, 696's class-05 asr
/// (left shifts truncated, right arithmetic); w2[9] negates the count, as w5[5] does on x02.
/// Every m measured (732, 754).
fn x00Asr(count: u32, b: i64, m: u32, n: u32) RunError!u32 {
    const t = adderM(@intCast(m), n & 7, b, 0);
    const v: i64 = t.x + t.y + t.c;
    if (v < -0x800000 or v > 0x7FFFFF) return RunError.UnknownForm;
    const c: u32 = if (n & 8 != 0) (0 -% count) & M24 else count & M24;
    return alu05Shift(c, @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24, .asr);
}

/// Fact 646's condition code n over one predicate p: 0 / 1 / 3 when !p, 2 / 5 / 7 when p,
/// 6 / 9 always, the rest never.  0x00's codes 0x14 / 0x23 read it on p<w2[17:14]> (749, 751, 1855), x18 class
/// 011's S codes on p3 (752).
pub fn cond646(n: u32, p: bool) bool {
    return switch (n) {
        0, 1, 3 => !p,
        2, 5, 7 => p,
        6, 9 => true,
        else => false,
    };
}

/// The 0x00 class-05 slot (725, 727-729, 732): 0x01's a = s<w6[23:20]> and m = w5[29:27], n = w2[9:6].
/// 0x14 adds; 0x23 adds unshifted for n in {0, 1, 3, 9} and is a for n in {2, 4, 8, 15};
/// 0x14 splits on n too (732); 0x06 is x00Asr; 0x26 selects b when ADDER_M[m](a, b) < 0, else a.
/// Unmeasured corners refused.
fn x00Alu(state: *const State, bundle: []const u32) RunError!u32 {
    const h = bundle[0];
    const w2 = bundle[2];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const pk: u32 = (w2 >> 14) & 0xF;
    const q = pk == 0 or state.p[pk] != 0;
    const code: u32 = (h >> 5) & 0x3F;
    const a_idx: u32 = (w6 >> 20) & 0xF;
    const m: u32 = (w5 >> 27) & 7;
    const n: u32 = (w2 >> 6) & 0xF;
    const a: i64 = sx24(state.s[a_idx]);
    const b: i64 = sx24(state.s[(w2 >> 2) & 0xF]);
    return switch (code) {
        0x06 => x00Asr(state.s[a_idx], b, m, n),
        // 1787: A5 <- s3 & 3 through D (00000380 ccc80000 ..), 0x01's table.
        0x1C => x01Xori(m, b, n),
        // 727, 732, 749, 750: never shifts; (x, y, c) = ADDER_M[m](a, b): n in {0, 1, 3, 6, 9}
        // (646's condition table read false) x + y + c, other n ~x + ~y + c.
        0x14 => blk: {
            const t = adderM(@intCast(m), a, b, 0);
            const r: i64 = if (cond646(n, q)) t.x + t.y + t.c else ~t.x + ~t.y + t.c;
            break :blk @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
        },
        // 729, 749: never shifts; the same n split, the other result a.
        0x23 => if (cond646(n, q)) adderSlot(state, 0, w2 & ~@as(u32, 0xF << 6), a_idx, m) else @as(u32, @truncate(@as(u64, @bitCast(a)))) & M24,
        // 728, 753: select on the adder's sign, every m; n and p4 ignored.
        0x26 => blk: {
            const t = adderM(@intCast(m), a, b, 0);
            const sum: i64 = t.x + t.y + t.c;
            if (sum < -0x800000 or sum > 0x7FFFFF) break :blk RunError.UnknownForm;
            break :blk @as(u32, @truncate(@as(u64, @bitCast(if (sum < 0) b else a)))) & M24;
        },
        else => adderSlot(state, code, w2, a_idx, m),
    };
}

fn x01Table(state: *const State, h: u32, w4: u32, w5: u32, op: u32, imm: u32) RunError!u32 {
    const y: u32 = state.r[(h >> 27) & 0xF];
    if (op == 10) return (y +% imm) & 0xFFFF;
    if (op == 11) return (y -% imm) & 0xFFFF;
    if ((w5 >> 11) & 1 == 1) return if (op == 8) imm else try agu10Eval(op, state.e[(w4 >> 5) & 0xF], y);
    return x01Op(op, state.e[(w4 >> 5) & 0xF], state.e[(w4 >> 1) & 0xF]);
}

/// A zero head over 0xB5B5B5B5 syllables, the paint a halt's shadow runs (1233, 1234), in
/// normal flow (1237: four seed sets, two passes each).  With the paint's fields:
///   s<w6[19:16]> <- s<w4[16:13]> + round(2 a b / 2^24), a = s<w6[27:24]>, b = s<w6[31:28]>
///   s<w6[7:4]> <- -s<w2[5:2]> << w2[9:6], and e<w1[6:3]> <- its low 16 bits (before yd)
///   e<w4[12:9]>, R<{w4[0], w3[31:29]}>, A<w3[19:15]> <- R<w4[27:24]>
///   Y:[e<w4[8:5]>] <- s<w4[16:13]> low 16 (x00's Y store slot)
/// The MAC dest w6[11:8] and the s-slot dest w6[15:12] write 0 (single-bit flips), and here
/// share their dests with the two writes above, which land.  Both s results are ORed with yd's
/// 16 bits (1240); 1239's post-halt +1 was the flag read's yd, not the halt.
fn execX00Painted(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w6 = bundle[6];
    const a: i64 = sx24(state.s[(w6 >> 24) & 0xF]);
    const b: i64 = sx24(state.s[(w6 >> 28) & 0xF]);
    const hi: i64 = sx24(state.s[(w4 >> 13) & 0xF]);
    // 1240: both results OR in yd's 16 bits (0 from reset, then the last Y read).
    const yd: u32 = state.yd & 0xFFFF;
    const mpy: u32 = @truncate(@as(u64, @bitCast(hi + ((2 * a * b + (1 << 23)) >> 24))) | yd);
    const neg: i64 = -@as(i64, sx24(state.s[(w2 >> 2) & 0xF]));
    const alu_raw: u32 = @truncate(@as(u64, @bitCast(neg << @intCast((w2 >> 6) & 0xF))));
    const alu: u32 = alu_raw | yd;
    const y: u32 = state.r[(w4 >> 24) & 0xF];
    const y_addr: u32 = state.e[(w4 >> 5) & 0xF];
    const y_val: u32 = state.s[(w4 >> 13) & 0xF] & 0xFFFF;
    state.s[(w6 >> 8) & 0xF] = 0;
    state.s[(w6 >> 12) & 0xF] = 0;
    state.s[(w6 >> 16) & 0xF] = mpy & M24;
    state.s[(w6 >> 4) & 0xF] = alu & M24;
    // 1240: e<w1[6:3]> takes the result before yd's OR (0xB740 for every yd).
    state.e[(w1 >> 3) & 0xF] = alu_raw & 0xFFFF;
    state.e[(w4 >> 9) & 0xF] = y;
    state.r[((w4 & 1) << 3) | (w3 >> 29)] = y;
    state.setA((w3 >> 15) & 0x1F, y);
    state.putY(gpa, y_addr, y_val) catch return RunError.OutOfMemory;
}

pub fn execX00(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const x01 = (h & 0x1F) == 0x01;
    if (h == 0 and std.mem.allEqual(u32, bundle[1..7], 0xB5B5B5B5)) return execX00Painted(gpa, state, bundle);
    // 0x01 also writes e<w4[12:9]>, value OPEN (fact 669): refused when nonzero.
    if (x01 and (w4 >> 9) & 0xF != 0) return RunError.UnknownForm;
    const r_y_pre: u32 = state.r[(h >> 27) & 0xF];
    const a_lane_src: u32 = state.readA((w3 >> 5) & 0x1F);
    const units: ?X00Units = if (x01) null else .of(state, bundle);
    const beside: ?X00Beside = if (units) |u| try .of(state, bundle, u) else null;

    const s_dest: u32 = (w6 >> 12) & 0xF;
    var yd_new: ?u32 = null;
    const s_val: u32 = if (s_dest == 0) 0 else try sValue(state, bundle, &yd_new);

    const ye: u5 = if (x01) 12 else 4;
    const xe: u5 = if (x01) 9 else 1;
    const y_on = (w5 >> ye) & 3 == 3;
    const x_on = (w5 >> xe) & 3 == 3;
    const y_addr: u32 = state.e[(w4 >> 5) & 0xF];
    const y_val: u32 = state.s[(w4 >> 13) & 0xF] & 0xFFFF;
    const x_addr: u32 = state.readA((w2 >> 18) & 0x1F);
    const x_src: u32 = (w2 >> 10) & 0xF;
    const x_val: u32 = if (x01 and x_src == 0) (state.xd << 8) & M24 else state.s[x_src] & M24;

    const alu_dest: u32 = (w6 >> 4) & 0xF;
    const alu_val: u32 = if (alu_dest == 0) 0 else if (x01) try x01Alu(state, h, w2, w5, w6) else blk: {
        if ((w4 >> 19) & 1 == 1) return RunError.UnknownForm;
        break :blk try x00Alu(state, bundle);
    };

    const mac_dest: u32 = (w6 >> 8) & 0xF;
    const mac_val: u32 = if (mac_dest == 0) 0 else try macValue(state, bundle, x_addr);
    const mpy_dest: u32 = (w6 >> 16) & 0xF;
    const mpy_val: u32 = if (mpy_dest == 0) 0 else try mpyValue(state, bundle);

    try control(state, bundle);

    const r_dest: u32 = ((w4 & 1) << 3) | (w3 >> 29);
    const r_val: u32 = if (r_dest == 0) 0 else try rValue(state, bundle, units);

    if (y_on) try state.putY(gpa, y_addr, y_val);
    if (x_on) try state.putX(gpa, x_addr, x_val);
    if (r_dest != 0) state.r[r_dest] = r_val;
    if (x01) x01Words(state, bundle, r_dest, r_val, r_y_pre, a_lane_src);
    // 842: this selector makes the rest of the run execute each bundle twice.
    if (!x01 and (w2 >> 14) & 0xF == 1 and (w4 >> 1) & 0xF == 2 and (w5 >> 3) & 1 == 1) state.x00_double = true;
    if (beside) |b| b.write(state, bundle);
    if (yd_new) |v| state.yd = v;
    if (s_dest != 0) state.s[s_dest] = s_val;
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
    if (mac_dest != 0) state.s[mac_dest] = mac_val;
    if (mpy_dest != 0) state.s[mpy_dest] = mpy_val;
}

/// The s slot: s<w6[15:12]> by mux w6[3:1] and sub-mux w5[24:23].  A fresh Y read through sub-mux 11
/// sets yd (after 595), committed with the writes.
fn sValue(state: *State, bundle: []const u32, yd_new: *?u32) RunError!u32 {
    const h = bundle[0];
    const w1 = bundle[1];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const x01 = h & 0x1F == 0x01;
    const imm: u32 = (h >> 11) & 0xFFFF;
    const src: u32 = (w6 >> 1) & 7;
    const sub: u32 = (w5 >> 23) & 3;
    const op: u32 = (w1 >> 7) & 0xF;
    if (x01 and op != 2 and !(sub == 2 and (src == 1 or src == 2))) return RunError.UnknownForm;
    const sub_val: u32 = switch (sub) {
        0 => imm,
        1 => 1,
        // 0x01 (508, 509): rows 10/11 are y + i, y - i (y = R<head[30:27]>, i = head[26:11]).
        // The rest is w5[11] = 1: AGU10 (x = e<w4[8:5]>), 0: 234's table (512).
        2 => if (x01) try x01Table(state, h, w4, w5, op, imm) else try X00Units.of(state, bundle).ten,
        3 => if (x01) return RunError.UnknownForm else x00D(state, w4, w5, yd_new),
        else => unreachable,
    };
    return switch (src) {
        0, 7 => 0,
        // 726, 729: sub-mux D sign-extends on mux 1, zero-extends on mux 2.
        1 => if (sub == 3 or (sub == 2 and !x01)) sx16To24(sub_val) else sub_val,
        2 => sub_val,
        // 724, 726: muxes 3/4/5 ignore w5[24:23]; 3 = D << 8, 4 = zx(D) << 7, 5 = zx(D).
        3, 4, 5 => blk2: {
            if (x01) return RunError.UnknownForm;
            const d = x00D(state, w4, w5, yd_new);
            break :blk2 switch (src) {
                3 => (d << 8) & M24,
                4 => d << 7,
                else => d,
            };
        },
        6 => imm,
        else => unreachable,
    };
}

/// A multiplier operand (1238): 0x00 multiplies full 24-bit operands (x00.mac, 0x3456AB x 0xD63C1F); 0x01
/// is measured inside 16 bits only.
fn factor(state: *const State, x01: bool, k: u32) i64 {
    const v = state.s[k & 0xF];
    return if (x01) sx16(v) else sx24(v);
}

/// The MAC row's s<w6[11:8]>, or the X word or xd in its place (w4[23]).
fn macValue(state: *State, bundle: []const u32, x_addr: u32) RunError!u32 {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w4 = bundle[4];
    const w6 = bundle[6];
    const x01 = h & 0x1F == 0x01;
    const mode: u32 = (w1 >> 11) & 7;
    const xs: i64 = sx24(state.s[(w2 >> 10) & 0xF]);
    const pa = factor(state, x01, w6 >> 24);
    const pb = factor(state, x01, w6 >> 28);
    if ((w4 >> 23) & 1 == 1) {
        // 1234: partly painted words land here; the full paint runs as execX00Painted
        // (1237), and the rest of this MAC row stays refused.
        if ((w4 >> 17) & 1 == 0) return RunError.UnknownForm;
        // 1524 (mk378, mk379, ck11): with w4[31] set, the word X:[A<w2[22:18]>] the bundle reads, 24 bits
        // (00000000 204c0008 .. s7 <- X:[A4]: 0x316240, 0xC50A40 from seeded X; w4[20] clear alike); with
        // w4[31] clear, xd (own-x00xd; 00000000 00000000 ..'s jump word, s4 = 4 on the route).  Kit 379's
        // w4[31]-clear 00000000 204c0008 .. jumped out of the kit, so the split rests on those words.
        if ((w4 >> 31) & 1 == 1) return (state.readX(x_addr) orelse 0) & M24;
        return state.xd & 0xFFFF;
    }
    if (mode == 0) return 0;
    // 755: w4[15:13] = 0 reads X_lo = xd << 8, not s0.
    const xl: u32 = (w4 >> 13) & 7;
    const x_lo: u32 = if (xl == 0) (state.xd << 8) & M24 else state.s[xl];
    const x40: i64 = (xs << 24) + sx24(x_lo);
    const p2: i64 = 2 * pa * pb;
    const acc: i64 = switch (mode) {
        3 => x40,
        // 1238: 0x00 mode 4 is the product alone.
        4 => if (x01) return RunError.UnknownForm else p2,
        5 => x40 + p2,
        6 => p2 - x40,
        7 => x40 - p2,
        else => return RunError.UnknownForm,
    };
    // 1238: 0x00's low half is 24 bits (0x5DB92, 0xFC246E); 0x01's is measured at 16.
    return @truncate(@as(u64, @bitCast(acc)) & if (x01) @as(u64, 0xFFFF) else M24);
}

/// The multiply row's s<w6[19:16]>.
fn mpyValue(state: *State, bundle: []const u32) RunError!u32 {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const x01 = h & 0x1F == 0x01;
    const mode: u32 = (w1 >> 11) & 7;
    const xs: i64 = sx24(state.s[(w2 >> 10) & 0xF]);
    const pa = factor(state, x01, w6 >> 24);
    const pb = factor(state, x01, w6 >> 28);
    // 0x00 mode 0 with w4[22] (316's swap; 550): a memory word instead of the product,
    // X:[A<w2[22:18]>] (408's address, read by the bundle itself) when w4[18] = 0, else
    // Y:[e<w4[8:5]>] with w5[4]; yd (w5[4] = 0) is unmeasured.
    if (!x01 and mode == 0 and (w4 >> 22) & 1 == 1) {
        if ((w4 >> 18) & 1 == 0) return state.readX(state.readA((w2 >> 18) & 0x1F)) orelse 0;
        if ((w5 >> 4) & 1 == 0) return RunError.UnknownForm;
        return (state.getY(state.e[(w4 >> 5) & 0xF]) orelse 0) & 0xFFFF;
    }
    // 762: 0x00 mode 0 without w4[22] writes 0; product and X unused.
    if (!x01 and mode == 0) return 0;
    // 0x01 mode 4 (496, 507): rnd(a * b >> 23), X ignored, w4[22] inert; measured with
    // w1[17:14] = 0010 and operands inside 16 bits only.
    if (x01 and mode == 4) {
        if ((w1 >> 14) & 0xF != 0b0010) return RunError.UnknownForm;
        if (sx24(state.s[(w6 >> 24) & 0xF]) != pa or sx24(state.s[(w6 >> 28) & 0xF]) != pb)
            return RunError.UnknownForm;
        return @truncate(@as(u64, @bitCast(roundShr(pa * pb, 23))) & M24);
    }
    if ((w1 >> 14) & 1 == 0) return RunError.UnknownForm;
    const sh: u6 = if ((w1 >> 17) & 1 == 1) 24 else 23;
    const bias: i64 = if ((w1 >> 15) & 1 == 1) @as(i64, 1) << (sh - 1) else 0;
    const p: i64 = (pa * pb + bias) >> sh;
    const r: i64 = switch (mode) {
        3 => xs,
        4 => if (x01) return RunError.UnknownForm else p,
        5 => xs + p,
        6 => p - xs,
        7 => xs - p,
        else => return RunError.UnknownForm,
    };
    return @truncate(@as(u64, @bitCast(r)) & M24);
}

/// Control w3[4:0]: jumps, calls, returns, the END and the parks.
fn control(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const x01 = h & 0x1F == 0x01;
    const ctl: u32 = w3 & 0x1F;
    switch (ctl) {
        // q + sx15({w2[0], w1[31:18]}), two delay slots, no link (575, retracting 572-574).
        // 772 (retracting 578's hidden state): condition c = w4[31:28] tests p<c> (p0 reads 1),
        // measured under control 3 only; other controls keep c = 0.
        1, 3, 0xE, 0x11, 0x13, 0x16, 0x17 => {
            // 946: 0x01 reads its condition from w1[5:3] (w4 inert), same sense as 0x00; indices
            // 4 and 5 are unmeasured on 0x01: refused.
            const c: u32 = if (x01) (w1 >> 3) & 7 else w4 >> 28;
            if (x01 and ctl == 3 and (c == 4 or c == 5)) return RunError.UnknownForm;
            // 882: ctl 1 jumps whatever c holds.
            if (c != 0 and ctl != 3 and ctl != 1) return RunError.UnknownForm;
            const f15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
            if (ctl == 1 or state.p[c] != 0) state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        },
        // 881: 0x00 ctl 2 is the same relative jump taken when p<w4[31:28]> is 0 (p0 reads 1,
        // never taken); delay slots and any link are unmeasured, run as ctl 1/3's.
        // 946: 0x01 takes c from w1[5:3] (4 and 5 refused), same sense.
        2 => {
            const f15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
            const c: u32 = if (x01) (w1 >> 3) & 7 else w4 >> 28;
            if (x01 and (c == 4 or c == 5)) return RunError.UnknownForm;
            if (state.p[c] == 0) state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        },
        // 888: a call: two delay bundles, then the target; 911's return comes back after the
        // delay bundles.  1042: a call with a link still open replaces it (one link register:
        // a call taken after another's leaves the first return point unrun); a call in
        // another's delay bundles stays refused.
        4 => {
            if (state.call_pending) return RunError.UnknownForm;
            // 888, 926, 928: it lands at the arm's base + w1[31:18].
            const target: usize = state.call_base + ((w1 >> 18) & 0x3FFF);
            state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
            state.call_pending = true;
            state.call_pending_moves = true;
        },
        // 911: 0x00 control 5 under a call returns to the link after two delay bundles.  1103:
        // the return empties the link, and a return with the link empty lands at absolute
        // 0x2FB (a second return after a call, a return with no call, after an engine reset;
        // A and e seeds do not move it).
        5 => if (!x01) returns(state),
        // 759: 0x00 END: two delay slots run, then the normal halt; target fields inert, no link.
        6, 7 => {
            if (x01) return RunError.UnknownForm;
            state.end_pending = true;
        },
        // 315 (768, retracting 761): 0x08 / 0x0D fall through and park the next arm.  A bare 0x08
        // in an otherwise empty bundle wedged (230): refused.
        8, 0xD => {
            if (x01) return RunError.UnknownForm;
            if (w1 | w2 | w4 | w5 | w6 | (h & ~@as(u32, 0x1F)) | (w3 & ~@as(u32, 0x1F)) == 0) return RunError.UnknownForm;
            state.next_arm_parks = true;
        },
        // 1857 (kit 646, 1534): control 3's jump, taken on p<w4[31:28]> set, that also arms the halt deadline.
        // Alone it stops 32 syllables on (987's park, the signature of 0x18's arming word), so a flat run
        // refuses it.  Play runs it, but for the one at packet_end_at, which ends the packet as ctl 6's END.
        0xF => {
            if (x01) return RunError.UnknownForm;
            const c: u32 = w4 >> 28;
            if (state.p[c] == 0 and c != 0) return;
            if (!state.resume_after_wait) return RunError.UnknownForm;
            if (state.packet_end_at == state.pc) {
                state.end_pending = true;
                return;
            }
            const f15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        },
        0, 0xC, 0x18, 0x10, 0x12, 0x14, 0x15, 0x19, 0x1A, 0x1C => {},
        else => return RunError.UnknownForm,
    }
}

/// 911's return.
fn returns(state: *State) void {
    const back: usize = state.link orelse empty_link;
    state.pending_jmp_offset = @as(i32, @intCast(back)) - @as(i32, @intCast(state.pc));
    state.link = null;
    state.call_pending_moves = true;
}

/// The 0x01 R slot (fact 320, 321, 425, 505): R<{w4[0], w3[31:29]}> <- w5[21] = 1:
/// AGU10[w1[10:7]](y = R<head[30:27]>, i = head[26:11]), fns 8 (i), 10 (y+i), 11 (y-i) and
/// 14 (y) measured; w5[21] = 0: Y:[e<w4[8:5]>], Y:[0] at index 0.  Reads before this
/// bundle's writes.  0x00 has the same slot (516) and three more sources: w5[26:25] = 11 the
/// immediate, 10 zero, and w5[25] = 1 in mode 4 the low 16 bits of s<w6[27:24]> *
/// s<w6[31:28]>, doubled unless w1[17].  On 0x01 the product route holds too (522); the
/// immediate and zero bits read Y there (505; OPEN).
fn rValue(state: *State, bundle: []const u32, units: ?X00Units) RunError!u32 {
    const h = bundle[0];
    const w5 = bundle[5];
    if (units) |u| return switch ((w5 >> 21) & 3) {
        0 => dValue(state, bundle),
        1 => try u.ten,
        2 => u.three,
        else => RunError.UnknownForm,
    };
    if ((w5 >> 21) & 1 == 0) return dValue(state, bundle);
    const imm: u32 = (h >> 11) & 0xFFFF;
    const y: u32 = state.r[(h >> 27) & 0xF];
    return switch ((bundle[1] >> 7) & 0xF) {
        0 => state.e[(bundle[4] >> 5) & 0xF] & 0xFFFF,
        8 => imm,
        10 => (y +% imm) & 0xFFFF,
        11 => (y -% imm) & 0xFFFF,
        14 => y & 0xFFFF,
        else => RunError.UnknownForm,
    };
}

/// The word 0x00 shares between its R, e and A slots, D: #head[26:11], the ALU's result, a product, a fresh Y
/// or yd.
fn dValue(state: *const State, bundle: []const u32) RunError!u32 {
    const h = bundle[0];
    const w1 = bundle[1];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const x01 = h & 0x1F == 0x01;
    const sel: u32 = (w5 >> 25) & 3;
    if (sel == 3 and !x01) return (h >> 11) & 0xFFFF;
    // 1240, 1667, 1855: the ALU slot's result, whatever its dest; 0 with every ALU field 0.
    if (sel == 2 and !x01) return try x00Alu(state, bundle) & 0xFFFF;
    if (sel == 1 and (w1 >> 11) & 7 == 4) return productLow(state.s[(w6 >> 24) & 0xF], state.s[(w6 >> 28) & 0xF], w1);
    // 0x00 with w5[4] = 0 reads yd, the last Y read, not a fresh word (550).
    if (!x01 and (w5 >> 4) & 1 == 0) return state.yd & 0xFFFF;
    const ri: u32 = (w4 >> 5) & 0xF;
    return (state.getY(if (ri == 0) 0 else state.e[ri]) orelse 0) & 0xFFFF;
}

/// What some x01 words write beside their R slot, over the bundle's other writes.
fn x01Words(state: *State, bundle: []const u32, r_dest: u32, r_val: u32, r_y_pre: u32, a_lane_src: u32) void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const x01 = h & 0x1F == 0x01;
    const imm: u32 = (h >> 11) & 0xFFFF;
    // 1333: 889e1001 00000500 f000c000 20000100 00000000 c0200900 00000000 (an x01) also writes
    // e1 with the value it writes R1 (silicon e1 0x2EBF -> 0x13C2 beside R1 0 -> 0x13C2).  Its
    // e fields (w4[12:9], w1[6:3]) are 0: which field names e1 is OPEN.  Only that word.
    if (r_dest != 0 and wordsEq(bundle, &.{ 0x889E1001, 0x00000500, 0xF000C000, 0x20000100, 0x00000000, 0xC0200900, 0x00000000 })) {
        state.e[r_dest] = r_val;
        // 1683 (kits 558, 559): it also writes p3 <- (A8 != 0) (889e1001 00000500 ..: the window_sequence
        // 0x4ED read; A8 0 .. 4, 0x280, 0xFFFF).
        state.p[3] = @intFromBool(state.readA(8) != 0);
    }
    // 1370: 989e59c1 00000502 a8010280 c0500020 00b40000 00200900 00000000 also writes e5 with the
    // value it writes R6 (silicon e5 0x80 -> 0x13CB beside R6 0 -> 0x13CB).  Which field names e5
    // is OPEN (1333's sibling landed in e1 beside R1).  Only that word.
    if (wordsEq(bundle, &.{ 0x989E59C1, 0x00000502, 0xA8010280, 0xC0500020, 0x00B40000, 0x00200900, 0x00000000 })) state.e[5] = r_val & 0xFFFF;
    // 1371 (mk148, mk149): that word also runs an A lane: A<w3[24:20]> <- A<w3[9:5]> - w4[23:17]
    // (A1 0x210 / 0x300 / 0x68 gave 0x1B6 / 0x2A6 / 0xE; i 0x5B, source A2 and destination A6 moved
    // as their fields).  Measured on that word with those three fields varied only.
    if (h == 0x989E59C1 and w1 == 0x00000502 and w2 == 0xA8010280 and w3 & ~@as(u32, 0x01F003E0) == 0xC0000000 and
        w4 & ~@as(u32, 0x00FE0000) == 0 and w5 == 0x00200900 and w6 == 0)
    {
        const ad: u32 = (w3 >> 20) & 0x1F;
        if (ad != 0) state.setA(ad, (a_lane_src -% ((w4 >> 17) & 0x7F)) & 0xFFFF);
    }
    // 1359 (mk130): 100031c1 4e54058a 00024280 80000003 00000081 00001800 00000000 (an x01 whose R slot loads
    // R12 <- Y:[e4]) also writes its Y address e<w4[8:5]> = e4 <- R<head[30:27]> - #head[26:11] (w1[10:7] =
    // 11, 508's y - i): R2 0x3002 gave 0x2FFC / 0x2FF2 for # = 6 / 0x10, and a longer program's R2 0x12A6
    // gave 0x12A0.  Only that word, any #. 1529 (census t1, kit 381): every x01 Y-read R slot (w5[21] = 0)
    // with w1[10:7] = 10 / 11 does: 882151c1 00000541 0380c0c0 40000000 00000060 00001800 00000000 writes e3
    // <- R1 + 0x42A (0x342B from gen.py's R1; on the route 0x14E4, where e0f42670 42160030 then reads the
    // 0x480 silicon shows).  Index 0 writes nothing.
    const fn_y = (w1 >> 7) & 0xF;
    if (x01 and r_dest != 0 and (w5 >> 21) & 1 == 0 and (fn_y == 10 or fn_y == 11) and (w4 >> 5) & 0xF != 0)
        state.e[(w4 >> 5) & 0xF] = (if (fn_y == 10) r_y_pre +% imm else r_y_pre -% imm) & 0xFFFF;
}

test "x00 call's R slot fn 0 reads e<w4[8:5]> (fact 969)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x00a55000, 0x7dbc0000, 0x00000000, 0xc1000004, 0x00200020, 0x07200008, 0x00006002 });
    try testing.expectEqual(@as(u32, 0x1010), state.r[6]);
    try testing.expectEqual(@as(u32, 0x1010), state.s[6] & 0xFFFF);
}

test "x00 ctl 0x0F falls through on p clear; in play it jumps, or ends the packet at packet_end_at (987, 1857)" {
    const b = [_]u32{ 0x00A55800, 0x00500000, 0x00443800, 0x00D0000F, 0xD021A020, 0x06000036, 0x00000000 };
    var off = State{};
    defer off.deinit(testing.allocator);
    try executeBundle(testing.allocator, &off, &b);
    try testing.expect(!off.end_pending);
    var on = State{};
    defer on.deinit(testing.allocator);
    on.p[13] = 1;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &on, &b));
    on.resume_after_wait = true;
    try executeBundle(testing.allocator, &on, &b);
    try testing.expect(!on.end_pending);
    try testing.expectEqual(@as(?i32, 0x14), on.pending_jmp_offset);
    on.packet_end_at = on.pc;
    try executeBundle(testing.allocator, &on, &b);
    try testing.expect(on.end_pending);
}

/// The kits' frame: e_k = 0x1000 + 0x10 k, R_k = 0x3000 + k, A_k = 0x200 + 0x10 k, s_k = 0x100 k + 0x23.
fn kitFrame(state: *State) void {
    for (1..16) |k| {
        const n: u32 = @intCast(k);
        state.e[k] = 0x1000 + 0x10 * n;
        state.r[k] = 0x3000 + n;
        state.setA(k, 0x200 + 0x10 * n);
        state.s[k] = 0x100 * n + 0x23;
    }
}

test "x00's e, R and count slots take AGU10Q, y from w4[27:24] (1855, kit 645)" {
    const want = [16]u32{ 0x1040, 0x3006, 0x1060, 0xEFC0, 0xCFFA, 0x1061, 0x4046, 0xE03A, 0, 0, 0x3006, 0x3006, 0x1FA6, 0xE05A, 0x1FA7, 0x1FA5 };
    for (want, 0..) |v, i| {
        const op: u32 = @intCast(i);
        var state = State{};
        defer state.deinit(testing.allocator);
        kitFrame(&state);
        // hy = 5 in the head changes nothing; e3, R1 and e2 (p3 its sign) take the same word.
        try executeBundle(testing.allocator, &state, &.{ 0x28091800, op << 7 | 3 << 3, 3 << 14, 1 << 29, 6 << 24 | 2 << 9 | 4 << 5 | 6 << 1, 1 << 30 | 1 << 21, 0 });
        try testing.expectEqual([4]u32{ v, v, v, @intFromBool(sx16(v) > 0) }, [4]u32{ state.e[3], state.r[1], state.e[2], state.p[3] });
    }
}

test "x00's second A dest adds A<w3[14:10]> (1855, kit 645)" {
    for ([_][3]u32{ .{ 0, 0x241, 0x4F1 }, .{ 2, 0x3246, 0x34F6 }, .{ 16, 0x240, 0x3D0 }, .{ 21, 0x240, 0x240 }, .{ 22, 0x3006, 0x32B6 }, .{ 30, 0xD23A, 0xD4EA } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        kitFrame(&state);
        try executeBundle(testing.allocator, &state, &.{ 0, 0, c[0] << 27, 1 << 29 | 7 << 20 | 9 << 15 | 11 << 10 | 4 << 5, 6 << 24, 2 << 21, 0 });
        try testing.expectEqual([3]u32{ c[1], c[2], c[1] }, [3]u32{ state.readA(7), state.readA(9), state.r[1] });
    }
}

test "x00's p write by w5[31:30] (1855, kit 645)" {
    const Row = struct { mode: u32, down: u32 = 0, r: u32 = 0, imm: u32 = 0, e: u32 = 0, p: u8 };
    for ([_]Row{
        .{ .mode = 0, .p = 1 },
        .{ .mode = 0, .down = 1, .p = 1 },
        .{ .mode = 1, .down = 1, .p = 0 },
        .{ .mode = 1, .down = 1, .e = 6, .p = 1 },
        .{ .mode = 2, .p = 1 },
        .{ .mode = 2, .imm = 0x123, .r = 6, .e = 6, .p = 0 },
        .{ .mode = 3, .imm = 0x123, .e = 6, .p = 0 },
        .{ .mode = 3, .r = 6, .p = 1 },
    }) |c| {
        for ([_]u8{ 0, 1 }) |before| {
            var state = State{};
            defer state.deinit(testing.allocator);
            kitFrame(&state);
            state.p[3] = before;
            try executeBundle(testing.allocator, &state, &.{ c.imm << 11, 0, 22 << 27 | 3 << 14, 0, c.r << 24 | c.e << 1, c.mode << 30 | 3 << 25 | c.down << 3, 0 });
            try testing.expectEqual(c.p, state.p[3]);
        }
    }
}
