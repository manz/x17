//! Low5 0x18.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;
const agu10Eval = agu_zig.agu10Eval;
const agu10bEval = agu_zig.agu10bEval;
const agu3Eval = agu_zig.agu3Eval;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const roundShr = num_zig.roundShr;
const shl7 = num_zig.shl7;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const x00_zig = @import("x00.zig");
const cond646 = x00_zig.cond646;
const flagLogic = x00_zig.flagLogic;

const x02_zig = @import("x02.zig");

const mac_zig = @import("mac.zig");
const Mac = mac_zig.Mac;
const mac48 = mac_zig.mac48;

/// Class 001 (fact 199): R slot R<w3[10:7]> <- head[30] = 0:
/// AGU10B[w1[31:28]](x = e<w3[28:25]>, y = R<w3[14:11]>); head[30] = 1:
/// AGU3[w3[24:20]](x = A<w3[19:15]>, y = R<w3[14:11]>).  Y store (w1[19]
/// and w2[11]) of s<head[25:22]> at Y:[e<w3[28:25]>].  Then the multiply.
pub fn execX18C1(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    // 745, 1882 (kit 658): w1[26] = 0 arms the halt deadline, as class 000's w2[18].
    // Such a word also writes e<w1[30:27]> <- #h[20:5] (1901, kit 664; the e's field INFERRED from one word).
    const arms = (w1 >> 26) & 1 == 0;
    if (arms) state.arm_now = true;
    const xe_val: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.r[(w3 >> 11) & 0xF];
    const dest_r: u32 = (w3 >> 7) & 0xF;
    const r_val: u32 = if ((h >> 30) & 1 == 1)
        agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), y, 0)
    else
        agu10bEval((w1 >> 28) & 0xF, xe_val, y);
    const st_val: u32 = state.s[(h >> 22) & 0xF] & 0xFFFF;
    try execX18Q23(gpa, state, bundle); // may refuse, so before the store
    if ((w1 >> 19) & 1 == 1 and (w2 >> 11) & 1 == 1) {
        state.putY(gpa, xe_val, st_val) catch return RunError.OutOfMemory;
    }
    if (dest_r != 0) state.r[dest_r] = r_val;
    const e = (w1 >> 27) & 0xF;
    if (arms and e != 0) state.e[e] = (h >> 5) & 0xFFFF;
}

fn execX18Q23(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 4) return RunError.UnknownForm;
    const w2 = bundle[2];
    const w3 = bundle[3];
    const dest_s: u32 = (w2 >> 12) & 0xF;
    const a_s: u32 = (w2 >> 16) & 0xF;
    const b_s: u32 = (w2 >> 20) & 0xF;
    const mode: u32 = (w2 >> 28) & 0x7;
    if (dest_s == 0) return;
    // 745, 746: signed 24-bit operands; w3[0] = 1 rounds >> 23, 0 truncates (as class 010, 684);
    // w3[2:0] = 101 is >> 24.  747: 100 is unsigned 24 x unsigned 24 >> 24, truncated (class 100's).
    const rnd = w3 & 1 == 1;
    const unsigned = (w3 >> 2) & 1 == 1 and !rnd;
    const av: i64 = if (a_s == 0) 0 else if (unsigned) state.s[a_s] & M24 else sx24(state.s[a_s]);
    const bv: i64 = if (b_s == 0) 0 else if (unsigned) state.s[b_s] & M24 else sx24(state.s[b_s]);
    const prod: i64 = av * bv;
    const r: i64 = if ((w3 >> 2) & 1 == 1) prod >> 24 else if (rnd) roundShr(prod, 23) else prod >> 23;
    const v: u32 = switch (mode) {
        4 => @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24,
        else => return,
    };
    state.s[dest_s] = v;
}

/// The x18 class-110 p write (fact 469, 470, 471, 476): p<w2[16:13]> <- fn of
/// p<w3[17:14]>, picked by code h[28:25], op w1[17:15], f w3[28:25] and w3[9:8].  Measured:
/// w3[9:8] != 0 under op 0/2, and codes 0-10 under op 0, give 1; code 14 under op 0/2 maps f
/// 0, 4, 10-15 to 1, 1, 3, 8 to p, 2, 5 to !p, 6, 7, 9 to 0; code 11 under op 0/2 maps f 0, 1,
/// 5, 6, 12 to 1 and 2, 3, 9, 10 to 0; code 11 under op 1 a signed relation of two s (706).
/// Every other cell is refused.
pub fn x18PWrite(state: *State, bundle: []const u32) RunError!void {
    const dest: u32 = (bundle[2] >> 13) & 0xF;
    if (dest == 0) return;
    // 837: without the branch (w3[8] = 0) the write only lands while p<w2[31:28]> is set
    // (p0 reads 1: always).  With the branch that field is its predicate, and the write
    // lands with it clear (measured on p7 = 0).
    if ((bundle[3] >> 8) & 1 == 0 and state.p[bundle[2] >> 28] == 0) return;
    const w3 = bundle[3];
    const code: u32 = (bundle[0] >> 25) & 0xF;
    const op: u32 = (bundle[1] >> 15) & 7;
    const f: u32 = (w3 >> 25) & 0xF;
    const p: u8 = state.p[(w3 >> 14) & 0xF];
    const op02 = op == 0 or op == 2;
    const v: u8 = blk: {
        if (op02 and (w3 >> 8) & 3 != 0) break :blk 1;
        if (op == 0 and code <= 10) break :blk 1;
        if (op02 and code == 14) break :blk switch (f) {
            0, 4, 10...15 => 1,
            1, 3, 8 => p,
            2, 5 => @intFromBool(p == 0),
            else => 0,
        };
        // 706: op 1 (the subtract compare) under code 11 relates a = s<w3[6:3]> and
        // b = s<w1[7:4]>, signed, by w3[26:25]: 00 !=, 01 ==, 10 <=, 11 >=.  Measured with
        // w3[28:27] = 01 and w3[9:8] = 0 only.
        if (op == 1 and code == 11) {
            if ((w3 >> 27) & 3 != 1 or (w3 >> 8) & 3 != 0) return RunError.UnknownForm;
            const a = sx24(state.s[(w3 >> 3) & 0xF]);
            const b = sx24(state.s[(bundle[1] >> 4) & 0xF]);
            break :blk @intFromBool(switch ((w3 >> 25) & 3) {
                0 => a != b,
                1 => a == b,
                2 => a <= b,
                else => a >= b,
            });
        }
        if (op02 and code == 11) break :blk switch (f) {
            0, 1, 5, 6, 12 => 1,
            2, 3, 9, 10 => 0,
            else => return RunError.UnknownForm,
        };
        return RunError.UnknownForm;
    };
    state.p[dest] = v;
}

pub fn execX18Mpy(state: *State, bundle: []const u32) RunError!void {
    const w2 = bundle[2];
    const a_s: u32 = (w2 >> 1) & 0xF;
    const b_s: u32 = (w2 >> 5) & 0xF;
    const lo_dest: u32 = (w2 >> 24) & 0xF;
    const hi_dest: u32 = (w2 >> 9) & 0xF;
    const w3 = bundle[3];
    const integer = (w3 >> 24) & 1 == 1;
    // Integer mode (w3[24] = 1): low half is P & 0xFFFF per fact 167;
    // the measured 0x4001 * 0x6003 = 0x18012003 shows low = 0x2003.  High
    // half is P >> 24.
    // w3[24] = 0 doubles the product first (fact 469: 0x123 * 0x123 gave lo 0x9592,
    // hi 0); only a hi of 0 is measured there.
    const prod: u64 = @as(u64, state.s[a_s] & M24) * (state.s[b_s] & M24);
    const pp: u64 = if (integer) prod else prod << 1;
    // The hi output follows the mode w3[20:18] (687, 689) over acc[47:24]: 0 zero, 1 a + X,
    // 2 a - X, 3 ~X (never rounded), 4 P, 5 P + X, 6 P - X, 7 X - P; 16 bits wide.  X is
    // picked by w3[21] and w3[13:10] below (711-714).
    const mode: u32 = (w3 >> 18) & 7;
    const w21 = (w3 >> 21) & 1 == 1;
    const w23 = (w3 >> 23) & 1 == 1;
    // The X terms (711-718).  Index X: s<{w2[0], w1[31:29]}> (599's store index, 715); field
    // X: s<w3[13:10]>.  Either one at 0 is s0, the incoming xd latch << 8 (709, 716, 717).
    // hi takes the index X under w3[21] = 1 and the field X under w3[21] = 0 (711), except
    // mode 3, which takes the index X either way (718; 712's field-blind 0x0001).  lo takes
    // the field X.  hi terms sit at acc[47:24] (a, X) beside P = 2ab; lo terms are 24-bit (b,
    // X) beside P mod 2^24.
    const x_reg: u32 = (w3 >> 10) & 0xF;
    const xs_idx: u32 = ((w2 & 1) << 3) | (bundle[1] >> 29);
    const p_only = mode == 4 and !w23;
    const uses_x = (hi_dest != 0 or lo_dest != 0) and !p_only;
    if (uses_x and (xs_idx == 0 or x_reg == 0) and state.xd > 0xFFFF) return RunError.UnknownForm;
    const m: Mac = .{
        .integer = integer,
        .w21 = w21,
        .w22 = (w3 >> 22) & 1 == 1,
        .w23 = w23,
        .mode = mode,
        .a = state.s[a_s],
        .b = state.s[b_s],
        // 24 bits, unmasked (fact 663, doubled mode: 2P = 0x2AC00 reads 0x02AC00); 167 and 469
        // read [15:0] only. Integer mode taken as P mod 2^24 like x02's (655).
        .p_lo = @truncate(pp & M24),
        .xi = if (xs_idx == 0) (state.xd << 8) & M24 else state.s[xs_idx],
        .xf = if (x_reg == 0) (state.xd << 8) & M24 else state.s[x_reg],
        .field = x_reg != 0,
    };
    const lo: u32 = if (lo_dest == 0 or p_only) m.p_lo else try m.lo();
    const hi: u32 = if (hi_dest == 0) 0 else if (p_only) try m.product() else (if (integer) try m.hiInteger(try m.product()) else m.hiFraction()) & 0xFFFF;
    if (lo_dest != 0) state.s[lo_dest] = lo;
    if (hi_dest != 0) state.s[hi_dest] = hi;
}

fn execX18Rimm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const e_hi: u32 = w2 & 1;
    const e_lo: u32 = (w1 >> 29) & 0x7;
    const dest_e: u32 = ((e_hi << 3) | e_lo) & 0xF;
    const op: u32 = (w2 >> 25) & 0x7;
    const imm: u32 = (w2 >> 8) & 0xFFFF;
    const r_src: u32 = (w3 >> 11) & 0xF;
    const r_val: u32 = if (r_src == 0) 0 else state.r[r_src];
    const v: u32 = switch (op) {
        0 => imm,
        2 => (r_val +% imm) & 0xFFFF, // R + i
        else => return RunError.UnknownForm,
    };
    if (dest_e != 0) state.e[dest_e] = v;
}

pub fn execX18Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w2 = bundle[2];
    const dest_s: u32 = (head >> 21) & 0xF;
    const src_a: u32 = (w2 >> 17) & 0x1F;
    const a_val: u32 = if (src_a == 0) 0 else state.readA(src_a);
    // The X read returns all 24 bits (693, revising 692's 16-bit reading).
    const v: u32 = state.readX(a_val) orelse 0;
    if (dest_s != 0) state.s[dest_s] = v;
}

/// The x18 class 011/111 ALU slot (fact 168, 206): op w1[17:15] over
/// a = s<w2[5:2]>, b = s<w1[7:4]>.  Op 0 is only measured as pass (179).
pub const SWrite = struct { dest: u32, value: u32 };

/// The class-110 ALU2 slot (fact 527): s<w1[11:8]> <- op w1[17:15] of a = s<w3[6:3]>,
/// b = s<w1[7:4]>.  Op 0 under head[30:25] = 0x04 is the rounded shift (a + b + 2^(n-1)) >> n,
/// n = w3[28:25] (n = 0 a plain add); 0x09 and 0x0F the plain add.  Other codes, other ops
/// and a sum outside 24 bits are refused.
pub fn x18Alu110(state: *const State, bundle: []const u32) RunError!?SWrite {
    const w1 = bundle[1];
    const w3 = bundle[3];
    const dest: u32 = (w1 >> 8) & 0xF;
    if (dest == 0) return null;
    if ((w1 >> 15) & 7 != 0) return RunError.UnknownForm;
    const n: u6 = switch ((bundle[0] >> 25) & 0x3F) {
        0x04 => @intCast((w3 >> 25) & 0xF),
        0x09, 0x0F => 0,
        else => return RunError.UnknownForm,
    };
    const sum: i64 = @as(i64, sx24(state.s[(w3 >> 3) & 0xF])) + sx24(state.s[(w1 >> 4) & 0xF]);
    if (sum >= 1 << 23 or sum < -(1 << 23)) return RunError.UnknownForm;
    return .{ .dest = dest, .value = @as(u32, @truncate(@as(u64, @bitCast(roundShr(sum, n))))) & M24 };
}

fn x18SlotAlu(op: u32, a: u32, b: u32) RunError!u32 {
    return switch (op) {
        // 491: op 0 adds b (168's "pass" had b = s0).
        0 => (a +% b) & M24,
        2 => a & M24,
        1 => (a -% b) & M24,
        3 => (a +% 1) & M24,
        5 => (b -% a) & M24,
        7 => @intCast(@abs(sx16(a)) & M24),
        else => RunError.UnknownForm,
    };
}

/// x18 class 011 table B (641): head code 0x10 with n = w2[9:6] outside X18C3_ALU_N.
fn x18C3TableB(op: u32, a: u32, b: u32) RunError!u32 {
    return switch (op) {
        0 => (b -% a) & M24,
        1 => ~(a +% b) & M24,
        2, 3 => (0 -% a) & M24,
        4 => ~a & M24,
        5 => (a +% b +% 1) & M24,
        6 => (a +% 1) & M24,
        // a < 0 at 16 or 24 bits is not separated: refuse where the two disagree.
        7 => if ((sx16(a) < 0) != (sx24(a) < 0)) RunError.UnknownForm else if (sx24(a) < 0) (a +% 1) & M24 else (0 -% a) & M24,
        else => unreachable,
    };
}

/// The slot ALU as class 011 runs it: ops 4 (a - 1) and 6 (-a, from a's low 16 bits, like op 7's
/// abs) are measured there (643 follow-up, fact 641 rows); class 111 still refuses them.
fn x18C3SlotAlu(op: u32, a: u32, b: u32) RunError!u32 {
    return switch (op) {
        4 => (a -% 1) & M24,
        6 => @as(u32, @truncate(@as(u64, @bitCast(-sx16(a))))) & M24,
        // |a| over 24 bits, wrapping at -2^23: abs(0x800000) = 0x800000 (708).
        7 => @intCast(@abs(sx24(a)) & M24),
        else => x18SlotAlu(op, a, b),
    };
}

/// shr / rshr / lsr by a register count (644): b >= 0 shifts right (arithmetic, rounded, or
/// logical over 24 bits), b < 0 shifts left by -b.  Counts are measured over |b| <= 12 (644,
/// 645); any other b is refused, as is a left shift past 24 bits.
const X18C3ShiftKind = enum { shr, rshr, lsr };
fn x18C3ShiftBy(kind: X18C3ShiftKind, v: u32, b: u32) RunError!u32 {
    const k = sx24(b);
    if (k < -12 or k > 12) return RunError.UnknownForm;
    if (k < 0) return x18C3Shl(v, @intCast(-k));
    return switch (kind) {
        .shr => x18C3Shr(v, @intCast(k)),
        .rshr => x18C3Rnd(v, @intCast(k)),
        .lsr => (v & M24) >> @intCast(k),
    };
}

/// 0x36 / 0x37 / 0x38's register-count shift kinds (645).
const X18C3_SHIFT_36 = [3]X18C3ShiftKind{ .shr, .rshr, .lsr };

/// rot24(v, b): rotate the 24-bit value left by b, right for b < 0 (645, |b| <= 12).
fn x18C3Rot(v: u32, b: u32) RunError!u32 {
    const k = sx24(b);
    if (k < -12 or k > 12) return RunError.UnknownForm;
    const l: u5 = @intCast(@mod(k, 24));
    const x = v & M24;
    if (l == 0) return x;
    return ((x << l) | (x >> @intCast(24 - @as(u6, l)))) & M24;
}

/// Ops 2/3/4 min, op 6 max, signed 24-bit (644).
fn x18C3MinMax(op: u32, x: u32, y: u32) u32 {
    const lo = sx24(x) < sx24(y);
    return (if ((op == 6) != lo) x else y) & M24;
}

/// Code 0x26's "min" (op 2) gives a when a < 0 and "max" (op 6) gives a when a > 0, otherwise b
/// (951: b never moves the choice).  The comparand, 0 or a register that held 0, is OPEN.
fn x18C3SignSel(op: u32, a: u32, b: u32) u32 {
    const sa = sx24(a);
    return (if (if (op == 6) sa > 0 else sa < 0) a else b) & M24;
}

/// x18 class 011 unary ops 2/3/4/6 under the 45 codes 641-643 left (644).  Null for codes this
/// table does not cover.  #n is the immediate n; S = {2, 5, 6, 7, 9}.  The fit covers n = 0..2,
/// so n > 2 is refused except where a code selects on S.  Op 7 runs only under 0x09-0x0F.
fn x18C3Unary644(code: u32, op: u32, n: u32, a: u32, b: u32, p3: bool) RunError!?u32 {
    const covered = switch (code) {
        0x06...0x0F, 0x12...0x15, 0x1A...0x22, 0x24...0x2F, 0x36...0x39, 0x3B...0x3F => true,
        else => false,
    };
    if (!covered) return null;
    if (op == 7 and !(code >= 0x09 and code <= 0x0F)) return RunError.UnknownForm;
    const uses_s = switch (code) {
        0x12...0x15, 0x24, 0x25 => true,
        else => false,
    };
    // 1880 (kits 625, 658): code 0x1C takes the whole #n; op 3 at n = 3 measured, a & 3.
    if (n > 2 and !uses_s and code != 0x1C) return RunError.UnknownForm;
    const in_s = cond646(n, p3);
    const logic_imm = x18C3Logic(op, a, n);
    const logic_b = x18C3Logic(op, a, b);
    const pick_imm = if (op == 6) a & M24 else n; // 0x29 / 0x2F: #n for ops 2/3/4, a for 6
    return switch (code) {
        0x06 => try x18C3ShiftBy(.shr, try x18C3SlotAlu(op, a, b), b),
        0x07 => try x18C3ShiftBy(.rshr, try x18C3SlotAlu(op, a, b), b),
        0x08 => if (op == 6) RunError.UnknownForm else try x18C3ShiftBy(.lsr, try x18C3SlotAlu(op, a, b), b),
        0x09...0x0F => try x18C3SlotAlu(op, a, b),
        0x12, 0x13 => if (in_s) try x18C3SlotAlu(op, a, b) else (switch (op) {
            2 => a,
            3 => a -% 1,
            4 => a +% 1,
            else => ~a,
        }) & M24,
        0x14, 0x15 => if (in_s) try x18C3SlotAlu(op, a, b) else (switch (op) {
            2 => ~(a +% 1),
            3, 4 => ~a,
            else => a,
        }) & M24,
        0x1A => try x18C3ShiftBy(.shr, logic_imm, b),
        0x1B => try x18C3ShiftBy(.lsr, logic_imm, b),
        0x1C => logic_imm,
        0x1D...0x1F => logic_b,
        0x20, 0x22 => 0,
        0x21 => if (op == 4) RunError.UnknownForm else 0,
        0x24 => if (in_s) try x18C3SlotAlu(op, a, b) else b & M24,
        0x25 => if (in_s) a & M24 else logic_b,
        // 951: code 0x26 ops 2 / 6 select on a's sign, not a compare with b.
        0x26 => if (op == 2 or op == 6) x18C3SignSel(op, a, b) else x18C3MinMax(op, a, b),
        0x2A => x18C3MinMax(op, a, b),
        0x27, 0x2B => if (op == 6) a & M24 else b & M24,
        0x28 => x18C3MinMax(op, a, n),
        0x29 => pick_imm,
        0x2C => try x18C3Shl(x18C3MinMax(op, a, b), n),
        0x2D => if (n == 0) x18C3MinMax(op, a, b) else try x18C3Rnd(x18C3MinMax(op, a, b), n),
        0x2E => try x18C3ShiftBy(.shr, x18C3MinMax(op, a, n), b),
        0x2F => try x18C3ShiftBy(.lsr, pick_imm, b),
        0x3B => if (op == 4) b & M24 else 0,
        0x3C => if (n <= 1) try x18C3SlotAlu(op, a, b) else if (n == 2) b & M24 else RunError.UnknownForm,
        0x3D, 0x3F => if (n <= 1) try x18C3SlotAlu(op, a, b) else RunError.UnknownForm,
        0x3E => if (op == 4) try x18C3Shr(a, n) else RunError.UnknownForm,
        // 0x36...0x39.
        else => try x18C3ByB(code, op, n, a, b),
    };
}

/// a | b, a & b, ~b, or b for the other ops.
fn x18C3Logic(op: u32, a: u32, b: u32) u32 {
    return switch (op) {
        2 => a | b,
        3 => a & b,
        4 => ~b,
        else => b,
    } & M24;
}

/// Codes 0x36-0x39: a shifted or rotated by b, or by its negative.
fn x18C3ByB(code: u32, op: u32, n: u32, a: u32, b: u32) RunError!u32 {
    if (code == 0x39) {
        // 645: 0x39, n < 2 shlz for every op; n = 2 asrz for op 3, lsrz for the others.
        const k = sx24(b);
        if (k < -12 or k > 12) return RunError.UnknownForm;
        if (n < 2) return if (k < 0) 0 else try x18C3Shl(a, @intCast(k));
        if (op == 3) return if (k < 0) (if (sx24(a) < 0) M24 else 0) else try x18C3Shr(a, @intCast(k));
        return if (k < 0) 0 else (a & M24) >> @intCast(k);
    }
    return switch (op) {
        2 => try x18C3ShiftBy(X18C3_SHIFT_36[code - 0x36], a, b),
        // 645: op 3 at n = 2 shifts left by b (0x37 rounding the reverse shift); n < 2 gives a.
        3 => if (n < 2) a & M24 else try x18C3ShiftBy(if (code == 0x37) .rshr else .shr, a, (0 -% b) & M24),
        4 => if (n < 2) a & M24 else try x18C3ShiftBy(X18C3_SHIFT_36[code - 0x36], a, b),
        // 645: op 6 rotates the 24-bit value by b; 0x36 / 0x37 rotate a | (a < 0).
        else => try x18C3Rot(if (code != 0x38 and sx24(a) < 0) a | 1 else a, b),
    };
}

/// v << n at 24 bits; a result past 24 bits is unmeasured and refused.
fn x18C3Shl(v: u32, n: u32) RunError!u32 {
    const r = @as(i64, sx24(v)) << @intCast(n);
    if (r >= 1 << 23 or r < -(1 << 23)) return RunError.UnknownForm;
    return @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
}

/// v >> n, arithmetic (floor), at 24 bits.
fn x18C3Shr(v: u32, n: u32) RunError!u32 {
    return @as(u32, @truncate(@as(u64, @bitCast(@as(i64, sx24(v)) >> @intCast(n))))) & M24;
}

/// (a + 2^(n-1)) >> n, n >= 1 (643, code 0x34); a sum past 24 bits is unmeasured and refused.
fn x18C3Rnd(a: u32, n: u32) RunError!u32 {
    const sum = @as(i64, sx24(a)) + (@as(i64, 1) << @intCast(n - 1));
    if (sum >= 1 << 23) return RunError.UnknownForm;
    return @as(u32, @truncate(@as(u64, @bitCast(sum >> @intCast(n))))) & M24;
}

/// The n values (w2[9:6]) under which head codes 0x10 and 0x23 run the slot ALU (641).
/// The class-011 slot value (641, correcting 361; 752): head code head[30:25] 0x10 and 0x23 run the
/// slot ALU when n = w2[9:6]'s 646 condition holds on p3 (641's {2, 5, 6, 7, 9} was p3 = 1);
/// otherwise table B (0x10) or b (0x23).  Unary ops (w1[17:15] 2, 3, 4, 6, 7) under codes 0x00-0x02 shift the result left
/// by n, under 0x03-0x05 right, arithmetic (642, correcting 361's pre-shift of a).  Under
/// 0x16-0x19, 0x30-0x35 and 0x3A (643) unary ops give LOGIC {2: a|b, 3: a&b, 4: ~b, 6/7: b}
/// << n (0x16/0x17) or >> n (0x18/0x19); a << n / a (0x30-0x32), a >> n / a (0x33, 0x35),
/// rounded a >> n / a (0x34) for ops 2/6/7 / 3/4; 0x3A a << n for ops 2/3, a >> n for 4/6/7.
/// Any other n != 0 is refused (370 measures it only as a shift on binary ops).
fn x18C3Value(h: u32, w1: u32, w2: u32, a: u32, b: u32, p3: bool) RunError!u32 {
    const op = (w1 >> 15) & 7;
    const n = (w2 >> 6) & 0xF;
    const code = (h >> 25) & 0x3F;
    if (op == 7 and b & M24 == 0) {
        if (try x18C3Abs(code, n, a)) |v| return v;
    }
    return switch (code) {
        // 777: 0x0E op 0 is a + b at every n; n only picks 776's p write.
        0x0E => if (op == 0) x18C3SlotAlu(op, a, b) else if (n != 0) RunError.UnknownForm else x18C3SlotAlu(op, a, b),
        // 644: 0x11 runs as 0x10.
        0x10, 0x11 => if (cond646(n, p3)) x18C3SlotAlu(op, a, b) else x18C3TableB(op, a, b),
        // 1897 (kit 657): op 2 gave b, 0x123 against a = 0x223, with the condition set too; b or the lower is OPEN.
        0x23 => if (cond646(n, p3) and op != 2) x18C3SlotAlu(op, a, b) else b & M24,
        // 710: 0 for every op (measured at n = 0 and 2).
        0x22 => if (n <= 2) 0 else RunError.UnknownForm,
        else => {
            const unary = op == 2 or op == 3 or op == 4 or op == 6 or op == 7;
            if (unary) if (try x18C3Unary(code, op, n, a, b, p3)) |v| return v;
            return if (n != 0) RunError.UnknownForm else x18C3SlotAlu(op, a, b);
        },
    };
}

/// 1227: op 7 with b = 0, whatever n (0, 1, 3, 7 measured): |a|, 0 or a by code.
/// 1231: by sign and n (0, 1, 4, 9): |a| shifted, saturated |a|, min(a, 0), #n and the
/// right shifts, measured at a = +-0x123456, 0x800000, 0x7FFFFF, +-1.
fn x18C3Abs(code: u32, n: u32, a: u32) RunError!?u32 {
    const sa: i64 = sx24(a);
    const mag: i64 = @intCast(@abs(sa));
    const sat_mag: i64 = @min(mag, (1 << 23) - 1);
    const nn: u6 = @intCast(n);
    const half: i64 = if (n == 0) 0 else @as(i64, 1) << @intCast(n - 1);
    const v: ?i64 = switch (code) {
        0x06, 0x08, 0x09, 0x0B, 0x0D, 0x0E, 0x3D, 0x3F => mag,
        0x17, 0x19, 0x1E, 0x20, 0x21, 0x22, 0x26, 0x2A, 0x2C, 0x2D, 0x3B => 0,
        0x36...0x39 => sa,
        0x00, 0x02 => mag << nn,
        0x01 => @min(mag << nn, (1 << 23) - 1),
        0x03 => mag >> nn,
        0x04 => (sat_mag + half) >> nn,
        0x07, 0x0A, 0x0C, 0x0F, 0x3C => sat_mag,
        0x1D, 0x1F, 0x27, 0x2B => @min(sa, 0),
        0x28 => n,
        0x33, 0x3A => sa >> nn,
        0x34 => (sa + half) >> nn,
        0x35 => @as(i64, a & M24) >> nn,
        // 1228 / 1231: with a < 0 these disagree with 641-644 (0x10 at a = 0x800000, n = 9
        // gave 0x7FFFFF) and fit no rule yet: refused.
        0x05, 0x10, 0x11, 0x16, 0x18 => if (sa < 0) return RunError.UnknownForm else null,
        else => null,
    };
    const x = v orelse return null;
    return @truncate(@as(u64, @bitCast(x)) & M24);
}

/// The unary ops by head code; null where no table covers the code.
fn x18C3Unary(code: u32, op: u32, n: u32, a: u32, b: u32, p3: bool) RunError!?u32 {
    const shifting = op == 2 or op == 6 or op == 7; // 0x30-0x35: ops 3 / 4 give a
    return switch (code) {
        // 642: codes 0x00-0x02 shift the result left by n, 0x03-0x05 right (floor).
        0x00...0x02 => try x18C3Shl(try x18C3SlotAlu(op, a, b), n),
        0x03...0x05 => try x18C3Shr(try x18C3SlotAlu(op, a, b), n),
        // 643: the logic ops, shifted.
        0x16, 0x17 => try x18C3Shl(x18C3Logic(op, a, b), n),
        0x18, 0x19 => try x18C3Shr(x18C3Logic(op, a, b), n),
        0x30...0x32 => if (shifting) try x18C3Shl(a, n) else a & M24,
        0x33, 0x35 => if (shifting) try x18C3Shr(a, n) else a & M24,
        0x34 => if (!shifting or n == 0) a & M24 else try x18C3Rnd(a, n),
        0x3A => if (op == 2 or op == 3) try x18C3Shl(a, n) else try x18C3Shr(a, n),
        else => try x18C3Unary644(code, op, n, a, b, p3),
    };
}

/// Class 011 (fact 168, 179, 200, 206, 683): the slot result goes to
/// s<w1[11:8]> and R<w3[10:7]> (#head[20:5] when w3[3] = 1, 688), and p<w2[17:14]> <- cond head[28:25] of it.
/// Conds 0 (true), 11 (v <= 0) and 13 (v == 0) are measured (743); other conds leave p alone.
/// w3[0] = 0 is the branch form (178, 179): the datapath runs alongside, and if p<w2[31:28]>
/// (p0 always), read before this bundle's own p write, control goes to q + sx15({w2[0],
/// w1[31:18]}) after two delay slots.  w3[1] = 1 there wedges.
pub fn execX18C3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    if (w3 & 1 == 0) {
        if ((w3 >> 1) & 1 == 1) return RunError.UnknownForm;
        const c: u32 = w2 >> 28;
        const taken = c == 0 or state.p[c] != 0;
        try x18C3Slots(gpa, state, bundle);
        if (taken) {
            const f15: u32 = ((w2 & 1) << 14) | (w1 >> 18);
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        return;
    }
    return x18C3Slots(gpa, state, bundle);
}

fn x18C3Slots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const a: u32 = state.s[(w2 >> 2) & 0xF];
    const b: u32 = state.s[(w1 >> 4) & 0xF];
    // 1897: the condition's p is w2[31:28], 3 in 752's word (INFERRED; 776's and reads the same field).
    const sel: u32 = w2 >> 28;
    const v = try x18C3Value(h, w1, w2, a, b, sel == 0 or state.p[sel] != 0);
    const dest_s: u32 = (w1 >> 8) & 0xF;
    // The head's load slot (own-x18b and siblings, 645 note): s<head[24:21]> <- Y:[e<w3[28:25]>].
    // Only words below 0x8000 were loaded (sign unmeasured), and a dest shared with the slot's
    // dest or operands has no measured order: refuse those.
    // The source mux w1[14:12] (683, 369): 000 delivers 0, 001/010/101 the Y read, 110 the
    // immediate head[20:5]; 011, 100, 111 are OPEN, and so is e1 under 010/101.
    const ld_dest: u32 = (h >> 21) & 0xF;
    const cond = if ((h >> 25) & 0x3F == 0x0E) flagFn(state, w2, w3) else try x18C3Cond(h, w1, w2, v, b, if (state.unset_reads) |u| &u.open_p else null);
    var ld_val: u32 = 0;
    if (ld_dest != 0) {
        switch ((w1 >> 12) & 7) {
            // 850: mux 000 delivers the complement of the slot's p condition (683's 0 had it
            // true); where the condition is unmeasured, 683's 0.
            0 => ld_val = if (cond) |bit| @intFromBool(!bit) else 0,
            1, 2, 5 => |m| {
                if (m != 1 and (w3 >> 25) & 0xF == 1) return RunError.UnknownForm;
                ld_val = state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0;
                if (ld_val & 0x8000 != 0) return RunError.UnknownForm;
            },
            6 => ld_val = (h >> 5) & 0xFFFF,
            else => return RunError.UnknownForm,
        }
        if (ld_dest == dest_s or ld_dest == (w2 >> 2) & 0xF or ld_dest == (w1 >> 4) & 0xF) return RunError.UnknownForm;
    }
    // w3[3] = 1 writes #head[20:5] to the R dest instead of the result (688, revising 683),
    // and to the A dest (849).
    const w3_imm = (w3 >> 3) & 1 == 1;
    const r_val: u32 = if (w3_imm) (h >> 5) & 0xFFFF else v & 0xFFFF;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    // The result also lands in A<2 * w1[3:0] + head[31]> (fact 345): measured with the and
    // (A2 <- s12 & s11). A31 is not a plain register (649): refused.
    const dest_a: u32 = ((w1 & 0xF) << 1) | (h >> 31);
    if (dest_a == 31) return RunError.UnknownForm;
    // 885: with w3[5:4] = 11 and w2[22] = 0, X:[A<w2[21:18]>] <- s<w2[13:10]>, both read
    // before this bundle's writes; w2[23] is inert.  The A field is 4 bits: w2[22] is the enable.
    if ((w3 >> 4) & 3 == 3 and (w2 >> 22) & 1 == 0) {
        const st_a: u32 = (w2 >> 18) & 0xF;
        state.putX(gpa, state.readA(st_a), state.s[(w2 >> 10) & 0xF] & M24) catch return RunError.OutOfMemory;
    }
    if (dest_s != 0) state.s[dest_s] = v;
    if (ld_dest != 0) state.s[ld_dest] = ld_val;
    if (dest_r != 0) state.r[dest_r] = r_val;
    if (dest_a != 0) state.setA(dest_a, if (w3_imm) (h >> 5) & 0xFFFF else v);
    if (cond) |bit| {
        const pd: u32 = (w2 >> 14) & 0xF;
        // p0 reads 1 (682): cond 0's true into p0 changes nothing; other p0 writes are unmeasured.
        if (pd != 0) state.p[pd] = @intFromBool(bit) else if ((h >> 25) & 0xF != 0) return RunError.UnknownForm;
    }
}

/// Code 0x0E's p<w2[17:14]> (1915, kits 565, 657, 674): 0x00's flag functions (1899), n = w2[9:6].  n 0 is the AGU's
/// compare, aguFlag[w3[24:20]](A<w3[19:15]>, R<w3[14:11]>); the others take a = p<w2[26:23]> and b = p<w2[31:28]>, where
/// p0 reads 1.  1, 2, 5, 6 and 8 were read with both set only (776).
fn flagFn(state: *const State, w2: u32, w3: u32) bool {
    const n: u32 = (w2 >> 6) & 0xF;
    const a = pSet(state, (w2 >> 23) & 0xF);
    const b = pSet(state, w2 >> 28);
    const x = state.readA((w3 >> 15) & 0x1F);
    const r = state.r[(w3 >> 11) & 0xF];
    const fn_op: u32 = (w3 >> 20) & 0x1F;
    if (n == 0) return aguFlag(fn_op, x, r, aguXrEval(fn_op, x, r));
    if (flagLogic(n, a, b)) |f| return f;
    return switch (n) {
        1, 8 => a and b,
        2, 5, 6 => false,
        else => true,
    };
}

fn pSet(state: *const State, k: u32) bool {
    return k == 0 or state.p[k] != 0;
}

/// The class-011 p<w2[17:14]> write, cond = head[28:25] (the code's low bits).  Codes below
/// 0x10 always write (776), 0x0E by flagFn; the others,
/// at n = 0 with b = s0, 2 / 5 / 8 v >= 0, 11 / 12 v <= 0, 13 v == 0, the rest 1.  With n != 0
/// or b != s0 b enters the compare (OPEN): p is left alone, as 743 left the unmeasured conds,
/// so the measured value rows (641-644) keep running.  Codes 0x10 up keep 743: cond 0 true,
/// 11 v <= 0, 13 v == 0, others leave p alone; 13 with b != s0 writes 1 while b != 0, whatever
/// v (1221: and / or, code 0x1D); b = 0 there is OPEN.  null: no write.
fn x18C3Cond(h: u32, w1: u32, w2: u32, v: u32, b: u32, open_p: ?*u64) RunError!?bool {
    const code: u32 = (h >> 25) & 0x3F;
    const cond: u32 = code & 0xF;
    const n: u32 = (w2 >> 6) & 0xF;
    const sv = sx16(v);
    if (code < 0x10) {
        if (n != 0 or (w1 >> 4) & 0xF != 0) {
            if (open_p) |c| c.* += 1;
            return null;
        }
        return switch (cond) {
            2, 5, 8 => sv >= 0,
            11, 12 => sv <= 0,
            13 => sv == 0,
            else => true,
        };
    }
    if (cond == 13 and (w1 >> 4) & 0xF != 0) {
        if (b & M24 != 0) return true;
        if (open_p) |c| c.* += 1;
        return null;
    }
    return switch (cond) {
        0 => true,
        11 => sv <= 0,
        13 => sv == 0,
        else => null,
    };
}

/// Class 111 (fact 174, 202, 203, 206).  40-bit MAC: P =
/// s<w2[27:24]> * s<w2[31:28]> << 1 (16-bit signed), X = s<w1[31:28]> in
/// bits 39:24 plus sx16 s<w2[3:0]> as bits 23:0; mode w3[6:4] combines them,
/// hi acc[39:24] -> s<w3[3:0]>, lo acc[15:0] -> s<w2[15:12]>.  ALU slot:
/// s<w1[11:8]> <- op w1[17:15] of a = s<w2[19:16]>, b = s<w1[7:4]>, then
/// shifted by w3[14:11] (head[27] = 1: right, rounding; 0: left).  Y store
/// (w2[22:21] = 11) of s<w2[3:0]> at Y:[e<w3[28:25]>].  Inputs latch first.
pub fn execX18C7(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const hi_dest: u32 = w3 & 0xF;
    const lo_dest: u32 = (w2 >> 12) & 0xF;
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    if (dest_a == 31) return RunError.UnknownForm;
    const a_val: u32 = if ((w2 >> 23) & 1 == 1) (h >> 5) & 0xFFFF else x18RSlot(state, w3);
    const x_lo_raw: u32 = state.s[w2 & 0xF] & 0xFFFF;
    const st_val: u32 = x_lo_raw;
    const xs_dest: u32 = (h >> 21) & 0xF;
    var yd_new: ?u32 = null;
    const xs_val: u32 = if (xs_dest == 0) 0 else try x18C7X(state, h, w1, w2, w3, &yd_new);
    const mac_on = hi_dest != 0 or lo_dest != 0;
    const mode: u32 = (w3 >> 4) & 7;
    const mac48_on = mode == 5;
    const acc: i64 = if (mac_on) try x18C7Acc(state, w1, w2, mode) else 0;
    // w3[8] rounds the high write half toward +inf on the final sum, every mode (601 and
    // after); the low write is the unrounded acc (665).
    // 1217: on the 48-bit acc the rounding saturates rather than wraps (7FFFFF FFFFFF stays).
    const acc_hi: i64 = if ((w3 >> 8) & 1 == 0) acc else if (mac48_on) @min(acc + (1 << 23), (@as(i64, 1) << 47) - 1) else acc + (1 << 23);
    var alu_v: u32 = 0;
    if (alu_dest != 0) {
        const r = try x18SlotAlu((w1 >> 15) & 7, state.s[(w2 >> 16) & 0xF], state.s[(w1 >> 4) & 0xF]);
        const n: u5 = @intCast((w3 >> 11) & 0xF);
        alu_v = if ((h >> 27) & 1 == 1) blk: {
            break :blk @truncate(@as(u64, @bitCast(roundShr(sx24(r), n))) & 0xFFFF);
        } else (r << n) & 0xFFFF;
    }
    const acc_u: u64 = @bitCast(acc);
    const hi_u: u64 = @bitCast(acc_hi);
    // The e slot (703): e<w1[23:20]> <- AGU10[w1[27:24]](e<w3[28:25]>); fn 2 (+1) measured.
    const dest_e: u32 = (w1 >> 20) & 0xF;
    if (dest_e != 0 and (w1 >> 24) & 0xF != 2) return RunError.UnknownForm;
    if ((w2 >> 21) & 3 == 3) {
        state.putY(gpa, state.e[(w3 >> 25) & 0xF], st_val) catch return RunError.OutOfMemory;
    }
    if (xs_dest != 0) state.s[xs_dest] = xs_val;
    if (yd_new) |v| state.yd = v;
    if (dest_e != 0) state.e[dest_e] = (state.e[(w3 >> 25) & 0xF] +% 1) & 0xFFFF;
    if (hi_dest != 0) state.s[hi_dest] = @truncate((hi_u >> 24) & (if (mac48_on) M24 else 0xFFFF));
    if (lo_dest != 0) state.s[lo_dest] = @truncate(acc_u & (if (mac48_on) M24 else 0xFFFF));
    if (alu_dest != 0) state.s[alu_dest] = alu_v;
    // 344: A<2*w1[3:0] + head[31]> <- #head[20:5] when w2[23] = 1, else the AGU3 sum.
    if (dest_a != 0) state.setA(dest_a, a_val);
}

/// X slot s<head[24:21]>: muxes 1, 2 and 6 the immediate head[20:5] (175); 3, 4 and 5 lanes
/// of Y:[e<w3[28:25]>] (486: Y[7:0] << 8, (Y << 7)[15:0], Y) when w2[22:21] = 01.  Other
/// w2[22:21]: mux 3 takes yd[7:0] << 8 (597), muxes 4 / 5 are OPEN.
/// The muxes 3-5 fresh read sets yd to the raw word (after 597); only yd[7:0] is measured,
/// the rest follows x00.
fn x18C7X(state: *State, h: u32, w1: u32, w2: u32, w3: u32, yd_new: *?u32) RunError!u32 {
    const fresh = (w2 >> 21) & 3 == 1;
    const lane = (w1 >> 12) & 7;
    if (fresh and lane >= 3 and lane <= 5) yd_new.* = (state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0) & 0xFFFF;
    const y: u32 = if (fresh) (state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0) & 0xFFFF else state.yd & 0xFFFF;
    return switch (lane) {
        1, 2, 6 => (h >> 5) & 0xFFFF,
        3 => (y << 8) & M24,
        4 => if (fresh) shl7(y) else return RunError.UnknownForm,
        5 => if (fresh) y else return RunError.UnknownForm,
        else => return RunError.UnknownForm,
    };
}

/// The accumulator the class-111 MAC writes, by mode w3[6:4].
fn x18C7Acc(state: *const State, w1: u32, w2: u32, mode: u32) RunError!i64 {
    // 1213: s0 as the accumulator's hi or lo input is not 0 on silicon: a macf from s0, s0
    // added W * (2^24 + 1) with W = (b << 8) mod 2^24 (163 of 169 rows; the source of the bus
    // value is open). Refused for every mode that reads the accumulator input. With a register
    // holding 0 for hi, a low from anywhere (ldi + alu included) matches the model (1214; 1208
    // and 1211's offsets were this).
    if (mode != 4 and ((w1 >> 28) & 0xF == 0 or w2 & 0xF == 0)) return RunError.UnknownForm;
    // Mode 5: the 701 running MAC, 24-bit operands and a 48-bit acc, floored (w3[8] = 0) or
    // rounded (w3[8] = 1, 1217: hi = sat48(acc + 2^23) >> 24 at full 24-bit operands).
    if (mode == 5) return mac48(5, state.s[(w1 >> 28) & 0xF], state.s[w2 & 0xF], state.s[(w2 >> 24) & 0xF], state.s[(w2 >> 28) & 0xF]);
    // a and b are measured at 16-bit magnitudes only (665): wider values refused.
    const a_v: i64 = sx24(state.s[(w2 >> 24) & 0xF]);
    const b_v: i64 = sx24(state.s[(w2 >> 28) & 0xF]);
    if (a_v < -0x8000 or a_v > 0x7FFF or b_v < -0x8000 or b_v > 0x7FFF) return RunError.UnknownForm;
    const p: i64 = a_v * b_v * 2;
    // Mode 5's X_lo is the 24-bit register unsigned, and its low output acc mod 2^24, so
    // (hi, lo) fed back chain exactly with w3[8] = 0 (665, 668). The other modes keep 203's
    // 16-bit readings: X_lo sign-extended from 16, taken unsigned at 24.
    const x_lo: i64 = sx16To24(state.s[w2 & 0xF] & 0xFFFF);
    const x: i64 = (@as(i64, state.s[(w1 >> 28) & 0xF] & 0xFFFF) << 24) + x_lo;
    return switch (mode) {
        3 => x,
        4 => p,
        6 => p - x,
        7 => x - p,
        else => return RunError.UnknownForm,
    };
}

/// The class 010/101 R slot (fact 194, 195):
/// R<w3[10:7]> <- AGU3[w3[24:20]](x = A<w3[19:15]>, y = R<w3[14:11]>).
fn x18RSlot(state: *const State, w3: u32) u32 {
    return agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), state.r[(w3 >> 11) & 0xF], 0);
}

/// Class 010 (fact 176, 194, 267): X slot s<head[24:21]> by mux
/// w1[14:12] (001 = e<w3[28:25]>, 110 = #head[20:5]); e AGU
/// e<w1[23:20]> <- AGU10[w1[27:24]](e<w3[28:25]>) when w1[29] = 1; R slot;
/// and the multiply when w2[30:28] = 4.  Inputs latch before writes.
pub fn execX18C2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const x_e_val: u32 = state.e[(w3 >> 25) & 0xF];
    const dest_s: u32 = (h >> 21) & 0xF;
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    // Mux 011 (685, 686): w1[28] = 1 reads Y:[e<w3[28:25]>] and sets yd to it; w1[28] = 0 takes
    // yd.  Either way the slot gets [7:0] << 8, class 111's mux-3 rule (597).
    const fresh3 = (w1 >> 12) & 7 == 3 and (w1 >> 28) & 1 == 1;
    const y3: u32 = if (fresh3) (state.getY(x_e_val) orelse 0) & 0xFFFF else state.yd & 0xFFFF;
    const xs_val: u32 = if (dest_s == 0) 0 else switch ((w1 >> 12) & 7) {
        1 => x_e_val,
        3 => (y3 << 8) & M24,
        6 => (h >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    // 1540 (kit 389, 1052): w1[30] = 1 moves the e AGU: e<w1[23:20]> <- #head[20:5], R<w3[10:7]> <-
    // AGU10[w1[27:24]](e<w3[28:25]>, R<w3[14:11]>), and A<w2[9:5]> <- A<w2[4:0]> + the AGU3 sum (00028a38
    // 66740000 ..: e7 <- 0x1451, R7 <- e7 + R2, A5 <- A6 + A5 + R2 under two seed sets; 80829df8 50243007
    // 0600018d 4cc78000: e2 <- 0x14EF, A12 <- A13 + A15 + 1).
    // 1887 (kits 586, 658): without w1[30] the AGU takes the same R<w3[14:11]>.  R<w3[10:7]> takes its result with
    // w1[18:16] = 4, the A slot's sum with 0 or 5.
    const imm_e = (w1 >> 30) & 1 == 1;
    const y_r_val: u32 = state.r[(w3 >> 11) & 0xF];
    const e_val: u32 = if (dest_e == 0) 0 else if (imm_e) (h >> 5) & 0xFFFF else blk: {
        if ((w1 >> 29) & 1 == 0) return RunError.UnknownForm;
        break :blk try agu10Eval((w1 >> 24) & 0xF, x_e_val, y_r_val);
    };
    // w2[27:24] != 0 can offset the R write (598: 1, 6 and F measured, no rule yet): OPEN.
    if (dest_r != 0 and (w2 >> 24) & 0xF != 0) return RunError.UnknownForm;
    const sum3: u32 = x18RSlot(state, w3);
    const r_val: u32 = if ((w1 >> 16) & 7 == 4 and dest_r != 0) try agu10Eval((w1 >> 24) & 0xF, x_e_val, y_r_val) else sum3;
    const dest_a2: u32 = if (imm_e) (w2 >> 5) & 0x1F else 0;
    const a2_val: u32 = (state.readA(w2 & 0x1F) +% sum3) & 0xFFFF;
    if (((w2 >> 28) & 7) == 4) try execX18Q23(gpa, state, bundle);
    if (dest_s != 0) state.s[dest_s] = xs_val;
    if (fresh3 and dest_s != 0) state.yd = y3;
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_r != 0) state.r[dest_r] = r_val;
    // 353: A<2*w1[3:0] + head[31]> <- #head[20:5] when w1[31] = 1, else the R slot sum.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    if (dest_a != 0) state.setA(dest_a, if (w1 >> 31 == 1) (h >> 5) & 0xFFFF else sum3);
    if (dest_a2 != 0) state.setA(dest_a2, a2_val);
}

/// Class 101 (fact 195): the rimm e slot, class 010's R slot (its sum also lands
/// in A<2*w1[3:0] + head[31]>, fact 955), and an X slot s<head[24:21]> whose mux
/// 001 is the R slot's value.
///
/// Also the ALU word slot (fact 237): s<w1[11:8]> <- ALU05 code
/// head[30:25], m w1[17:15], # w2[7:4] over a = s<w1[7:4]>, b = s<w3[6:3]>;
/// and the branch (201): w2[30:29] = 00 jumps sext(w1[28:18]) words when
/// p<{w3[2:0], w2[31]}> is set.  Other w2[30:29] values are measured only
/// as not branching.
pub fn execX18C5(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const r_val: u32 = x18RSlot(state, w3);
    const dest_s: u32 = (h >> 21) & 0xF;
    // 1897: w1[14:12] = 6 is #h[20:5].
    const s_val: u32 = switch ((w1 >> 12) & 7) {
        1 => r_val,
        6 => (h >> 5) & 0xFFFF,
        else => if (dest_s != 0) return RunError.UnknownForm else 0,
    };
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const alu_val: ?u32 = if (alu_dest == 0) null else blk: {
        const word: u32 = (((h >> 25) & 0x3F) << 5) | (((w1 >> 15) & 7) << 23) | (((w2 >> 4) & 0xF) << 19);
        break :blk try aluWord(word, sx24(state.s[(w1 >> 4) & 0xF]), sx24(state.s[(w3 >> 3) & 0xF]));
    };
    try execX18Rimm(gpa, state, bundle);
    const dest_r: u32 = (w3 >> 7) & 0xF;
    if (dest_r != 0) state.r[dest_r] = r_val;
    // 955: A<2*w1[3:0] + head[31]> also gets the R slot's sum; index 0 unmeasured.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    if (dest_a != 0) state.setA(dest_a, r_val);
    if (dest_s != 0) state.s[dest_s] = s_val;
    if (alu_dest != 0) state.s[alu_dest] = alu_val orelse return RunError.UnknownForm;
    if ((w2 >> 29) & 3 == 0 and state.p[(((w3 & 7) << 1) | (w2 >> 31)) & 0xF] == 1) {
        const off11: u32 = (w1 >> 18) & 0x7FF;
        state.pending_jmp_offset = if (off11 & 0x400 != 0)
            @as(i32, @bitCast(off11 | 0xFFFFF800))
        else
            @as(i32, @intCast(off11));
    }
}

/// Class 000 (fact 169, 177, 180, 205, 266), inputs latched before writes:
/// one e AGU, fn w1[29:26], x = e<w3[28:25]>, y = e<{w2[1:0], w1[31:30]}>, w2[15]
/// picking the table; e<w1[25:22]> <- it; s<head[24:21]> and s<w1[21:18]> <- X mux
/// w1[17:15] (0 / - / the AGU / - / - / X:[A<w2[12:8]>] when w2[14:13] = 01, else
/// xd / #head[20:5] / 0); Y store (w2[7], w2[16]) of s<{w3[2:0], w2[31]}> at Y:[x]; second e
/// slot e<w2[5:2]> <- y - 1, and p<w1[7:4]> <- (that > 0, signed); w2[17] = 0
/// is a branch (x18Branch).  A<2*w1[3:0] + head[31]> <- #head[20:5] (w2[30] = 1) or
/// AGU3 over A and R (fact 351, 352, 956).
pub fn execX18C0(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const x: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.e[((w2 & 3) << 2) | ((w1 >> 30) & 3)];
    const f: u32 = (w1 >> 26) & 0xF;
    // 1539 (census t1): fn 6 on this table is x + R<w3[14:11]>: 00400018 19c28000 0002a500 0e003800 wrote e7
    // <- e7 + R7 under both seed sets (x alone where R reads 0).
    const ry: u32 = state.r[(w3 >> 11) & 0xF];
    const eop: u32 = (if ((w2 >> 15) & 1 == 1) switch (f) {
        6 => x +% ry,
        // 1886 (kit 657): 81000018 dec28032 .. e11 <- e6 - R2.
        7 => x -% ry,
        0, 13 => x,
        2 => x +% 1,
        3 => 1,
        4 => x -% 1,
        5 => 0xFFFF,
        else => 0,
    } else switch (f) {
        0, 6, 7 => x,
        2 => y,
        3 => 0 -% x,
        5 => y +% 1,
        14 => 1,
        15 => y -% 1,
        else => 0,
    }) & 0xFFFF;
    const dest_e: u32 = (w1 >> 22) & 0xF;
    const dest_s: u32 = (h >> 21) & 0xF;
    const dest_s2: u32 = (w1 >> 18) & 0xF;
    const src: u32 = if (dest_s == 0 and dest_s2 == 0) 0 else switch ((w1 >> 15) & 7) {
        0, 1, 7 => 0,
        2 => eop,
        // 1853 (kit 638): the immediate, not sign-extended; what the second s slot takes beside it is OPEN.
        6 => if (dest_s2 == 0) (h >> 5) & 0xFFFF else return RunError.UnknownForm,
        5 => if ((w2 >> 13) & 3 == 1) state.readX(state.readA((w2 >> 8) & 0x1F)) orelse 0 else state.xd_pre,
        else => return RunError.UnknownForm,
    };
    const st_val: u32 = state.s[((w3 & 7) << 1) | (w2 >> 31)] & 0xFFFF;
    const dest_e2: u32 = (w2 >> 2) & 0xF;
    // 1853 (kits 638 - 640): the count; with w2[15] = 0 it writes 0, and the flag is then !w2[6].
    const counts = (w2 >> 15) & 1 == 1;
    const count: u32 = if (counts) (y -% 1) & 0xFFFF else 0;
    const dest_p: u32 = (w1 >> 4) & 0xF;
    const flag = if (counts) sx16(count) > 0 else (w2 >> 6) & 1 == 0;
    if ((w2 >> 17) & 1 == 0) try x18Branch(state, bundle);
    if ((w2 >> 7) & 1 == 1 and (w2 >> 16) & 1 == 1) {
        state.putY(gpa, x, st_val) catch return RunError.OutOfMemory;
    }
    // 351, 352, 956: A<2*w1[3:0] + head[31]> <- #head[20:5] when w2[30] = 1, else
    // AGU3[w3[24:20]](A<w3[19:15]>, R<w3[14:11]>).  Index 0 unmeasured.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    const a_val: u32 = if ((w2 >> 30) & 1 == 1) (h >> 5) & 0xFFFF else x18RSlot(state, w3) & 0xFFFF;
    if (dest_e != 0) state.e[dest_e] = eop;
    if (dest_s != 0) state.s[dest_s] = src;
    if (dest_s2 != 0) state.s[dest_s2] = src;
    if (dest_e2 != 0) state.e[dest_e2] = count;
    if (dest_p != 0) state.p[dest_p] = @intFromBool(flag);
    if (dest_a != 0) state.setA(dest_a, a_val);
}

/// 1854 (kits 638 - 642): class 000 with w2[17] = 0.  w2[18] = 0 is a branch, q + sx11(w2[29:19]) on the old p<w3[10:7]>
/// after two slots.  w2[18] = 1 opens a loop on p<w1[7:4]>: the branches that follow run no slots, until one falls through.
fn x18Branch(state: *State, bundle: []const u32) RunError!void {
    const w2 = bundle[2];
    if ((w2 >> 18) & 1 == 1) {
        state.loop_mode = true;
        state.loop_p[1] = state.p;
        return;
    }
    const p: u32 = (bundle[3] >> 7) & 0xF;
    const off = @as(i32, @bitCast((w2 >> 19) << 21)) >> 21;
    // 1862: a branch without slots is decided a bundle early: it does not see what the bundle before it wrote (INFERRED
    // from a loop that a count of n in that bundle runs n + 1 times).
    const flag = if (state.loop_mode) state.loop_p[0][p] else state.p[p];
    if (p != 0 and flag == 0) {
        state.loop_mode = false;
        return;
    }
    // On p0 a word that jumps to itself never ends (485, 487).
    if (p == 0 and off == 0) return RunError.UnknownForm;
    state.pending_jmp_offset = off;
    state.jump_no_slot = state.loop_mode;
}

/// Class 100 (fact 172, 196-198, 204), slots latched then written:
/// e slot e<w2[11:8]> <- e<w2[7:4]> -1 (w2[20] = 1) or +1; Y store
/// (w2[22:21] = 11) of s<w2[3:0]> at Y:[e<w3[28:25]>]; R slot
/// R<{w3[2:0], w2[31]}> <- AGU10[w1[10:7]](e<w3[28:25]>, R<w2[26:23]>) with
/// w2[20] = 1 (the other table is unmeasured); multiply s<w3[16:13]> and s<w2[15:12]> <- the
/// halves of s<w3[20:17]> * s<w3[24:21]>, mode w1[13:11] = 4 (0x02's); shift
/// s<w1[27:24]> <- s<w2[19:16]> by w1[23:20] (head[27] = 1: right,
/// rounding); X slot s<head[24:21]> <- Y:[e<w3[28:25]>] << 8 when
/// w2[22:21] = 01 and w3[12:10] = 011.
pub fn execX18C4(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const xe_val: u32 = state.e[(w3 >> 25) & 0xF];
    const ysel: u32 = (w2 >> 21) & 3;
    const st_val: u32 = state.s[w2 & 0xF] & 0xFFFF;
    const dest_e: u32 = (w2 >> 8) & 0xF;
    const src_e_val: u32 = state.e[(w2 >> 4) & 0xF];
    const e_val: u32 = if ((w2 >> 20) & 1 == 1) (src_e_val -% 1) & 0xFFFF else (src_e_val +% 1) & 0xFFFF;
    const dest_r: u32 = ((w3 & 7) << 1) | (w2 >> 31);
    // 1888 (kit 658): the R slot's value also goes to e<{w1[2:0], h[31]}>, and the count to p<w2[30:27]>.
    const dest_e2: u32 = ((w1 & 7) << 1) | (h >> 31);
    const dest_p: u32 = (w2 >> 27) & 0xF;
    const r_val: u32 = if (dest_r == 0 and dest_e2 == 0) 0 else blk: {
        if ((w2 >> 20) & 1 == 0) return RunError.UnknownForm;
        break :blk try agu10Eval((w1 >> 7) & 0xF, xe_val, state.r[(w2 >> 23) & 0xF]);
    };
    const dest_m: u32 = (w3 >> 13) & 0xF;
    const dest_lo: u32 = (w2 >> 12) & 0xF;
    // 197, 1904 (kit 593): 0x02's multiplier, both halves.
    const pair: x02_zig.Pair = if (dest_m == 0 and dest_lo == 0) .{ .hi = 0, .lo = 0 } else blk: {
        if (((w1 >> 11) & 7) != 4) return RunError.UnknownForm;
        break :blk try x02_zig.multiply(state, w1, (w3 >> 17) & 0xF, (w3 >> 21) & 0xF);
    };
    const dest_sh: u32 = (w1 >> 24) & 0xF;
    const sh_val: u32 = if (dest_sh == 0) 0 else blk: {
        const src: u32 = state.s[(w2 >> 16) & 0xF];
        const n: u5 = @intCast((w1 >> 20) & 0xF);
        if ((h >> 27) & 1 == 1) {
            break :blk @truncate(@as(u64, @bitCast(roundShr(sx24(src), n))) & 0xFFFF);
        }
        break :blk (src << n) & 0xFFFF;
    };
    const dest_x: u32 = (h >> 21) & 0xF;
    const x_val: u32 = if (dest_x == 0) 0 else blk: {
        if (ysel != 1 or ((w3 >> 10) & 7) != 3) return RunError.UnknownForm;
        break :blk ((state.getY(xe_val) orelse 0) << 8) & M24;
    };
    if (ysel == 3) state.putY(gpa, xe_val, st_val) catch return RunError.OutOfMemory;
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_r != 0) state.r[dest_r] = r_val;
    if (dest_e2 != 0) state.e[dest_e2] = r_val;
    if (dest_p != 0) state.p[dest_p] = @intFromBool(sx16(e_val) > 0);
    if (dest_m != 0) state.s[dest_m] = pair.hi;
    if (dest_lo != 0) state.s[dest_lo] = pair.lo;
    if (dest_sh != 0) state.s[dest_sh] = sh_val;
    if (dest_x != 0) state.s[dest_x] = x_val;
}

pub fn execX18Br(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 4) return RunError.UnknownForm;
    const w1 = bundle[1];
    const w2 = bundle[2];
    const pred_idx: u32 = (w2 >> 28) & 0xF;
    // sext({w2[0], w1[31:18]}) in words (syllables) from the branch bundle
    // (fact 178: 00200000 = +8, FFE00000 with w2[0] = 1 = -8).
    const off15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
    const sx: i32 = if (off15 & 0x4000 != 0)
        @as(i32, @bitCast(off15 | 0xFFFF8000))
    else
        @as(i32, @intCast(off15));
    if (pred_idx != 0 and state.p[pred_idx] == 1) {
        state.pending_jmp_offset = sx;
    }
}

pub fn execX18Imm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 4) return RunError.UnknownForm;
    const head = bundle[0];
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    if (dest_s != 0) state.s[dest_s] = imm;
}

test "x18 class 011 branch form: q + sx15({w2[0], w1[31:18]}) on the old p (fact 178, 179)" {
    const b = [_]u32{ 0x01229558, 0xff901002, 0x60000003, 0x7a000048 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &b);
    try testing.expectEqual(@as(?i32, -28), state.pending_jmp_offset);
    var off = State{};
    defer off.deinit(testing.allocator);
    try executeBundle(testing.allocator, &off, &b);
    try testing.expectEqual(@as(?i32, null), off.pending_jmp_offset);
}

test "x18.macf takes an external low with a zeroed hi register as modelled (1214)" {
    const m = try asm_mod.assembleOne("x18.macf s3, #5, s1, s2, s15, s5, s13");
    var st = State{};
    defer st.deinit(testing.allocator);
    st.s[5] = 0x800000;
    try executeBundle(testing.allocator, &st, m.slice());
    try testing.expectEqual(@as(u32, 0), st.s[3]);
    try testing.expectEqual(@as(u32, 0x800000), st.s[13]);
}

test "x18.macf refuses s0 as its hi or lo input (1213)" {
    for ([_][]const u8{ "x18.macf s3, #5, s1, s2, s0, s0, s13", "x18.macf s3, #5, s1, s2, s0, s6, s13", "x18.macf s3, #5, s1, s2, s4, s0, s13" }) |src| {
        const m = try asm_mod.assembleOne(src);
        var st = State{};
        defer st.deinit(testing.allocator);
        st.s[1] = 3;
        st.s[2] = 0x100;
        try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &st, m.slice()));
    }
}

/// An A register's step, two syllables.
fn markA(comptime n: u32) [2]u32 {
    return .{ (n & 1) << 31 | n << 26 | 0x12, 0xA0000000 | n >> 1 };
}

test "x18 class 000 branches on the old p, two slots behind it, none in an open loop (1854)" {
    const run_zig = @import("run.zig");
    const end = [_]u32{ 0x40000005, 0x40000005, 0x00000017, 0x31308000, 0xA0000000 };
    const marks = markA(5) ++ markA(6) ++ markA(7) ++ markA(9);
    const back = [_]u32{ 0x20000012, 0xAF1040A4, 0x01400018, 0x00028005, 0x3FF02A00, 0x00050380 };
    const Row = struct { w: []const u32, p7: u8 = 1, e8: u32 = 5, a: [5]u32 };
    for ([_]Row{
        // The passes A10 counts, then the runs of the four markers behind the word (kits 639 - 641).
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00308062, 0x00050380 } ++ marks), .a = .{ 1, 1, 2, 1, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00508062, 0x00050380 } ++ marks), .a = .{ 1, 1, 1, 0, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00508062, 0x00050380 } ++ marks), .p7 = 0, .a = .{ 1, 1, 1, 1, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00528062, 0x00050380 } ++ marks), .a = .{ 1, 1, 1, 1, 1 } },
        .{ .w = &([_]u32{ 0x00000018, 0x00030075, 0x00008062, 0x00050380 } ++ marks), .e8 = 4, .a = .{ 5, 5, 5, 1, 1 } },
        .{ .w = &(back ++ marks), .e8 = 4, .a = .{ 4, 4, 4, 1, 1 } },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[7] = c.p7;
        state.e[8] = c.e8;
        for ([_]u32{ 5, 6, 7, 9, 10 }) |k| state.setA(k, 0x100);
        const prog = try std.mem.concat(testing.allocator, u32, &.{ c.w, &end });
        defer testing.allocator.free(prog);
        _ = try run_zig.runFrom(testing.allocator, &state, prog, 0, 200);
        var got: [5]u32 = undefined;
        for (&got, [_]u32{ 10, 5, 6, 7, 9 }) |*g, k| g.* = state.readA(k) - 0x100;
        try testing.expectEqual(c.a, got);
    }
    // Opened by w2[18] the same loop runs no slots, and once more: its branch reads p7 a bundle late.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 4;
    state.loop_mode = true;
    state.p[7] = 1;
    for ([_]u32{ 5, 10 }) |k| state.setA(k, 0x100);
    _ = try run_zig.runFrom(testing.allocator, &state, &(back ++ marks ++ end), 0, 200);
    try testing.expectEqual([3]u32{ 5, 1, 0 }, [3]u32{ state.readA(10) - 0x100, state.readA(5) - 0x100, @intFromBool(state.loop_mode) });
}

test "class 011's code 0x1C masks a with #n and jumps (1880, kits 625, 658)" {
    for ([_]struct { w: [4]u32, a: u5, p: u4, off: i32 }{
        .{ .w = .{ 0xB8000018, 0x008D8001, 0x500000C8, 0x60000000 }, .a = 3, .p = 5, .off = 0x23 },
        .{ .w = .{ 0xB8000018, 0x00998004, 0xB00000C8, 0x60000000 }, .a = 9, .p = 11, .off = 0x26 },
    }) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[2] = 0x223;
        state.p[c.p] = p;
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(@as(u32, 3), state.readA(c.a));
        try testing.expectEqual(if (p == 1) @as(?i32, c.off) else null, state.pending_jmp_offset);
    };
}

test "class 001 with w1[26] = 0 multiplies and arms the halt deadline (1882, kit 658)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x04000418, 0x08000000, 0x40B88000, 0x20000001 });
    try testing.expect(state.arm_now);
    try testing.expectEqual(@as(u32, 0x20), state.e[1]); // 1901
}

test "class 100 copies its R value to an e and its count to a p (1888, kit 658)" {
    for ([_]u32{ 1, 2 }) |count| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[1] = 0x1000;
        state.e[2] = count;
        state.r[4] = 0x20;
        state.p[3] = @intFromBool(count == 1);
        // e6 <- e2 - 1, p3 <- e6 > 0, R9 and e5 <- one AGU10 value.
        const w = [4]u32{ 0x80000018, 2 | 4 << 16, @as(u32, 1) << 31 | 3 << 27 | 4 << 23 | 1 << 20 | 2 << 4 | 6, 0x80000004 };
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(state.r[9], state.e[5]);
        try testing.expectEqual(@as(u8, @intFromBool(count == 2)), state.p[3]);
    }
}

test "a refused x18 class 111 stores nothing" {
    // w2[22:21] = 11 stores s<..> at Y:[e1]; the e slot's fn 3 is unmeasured.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1100;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x00000018, 0x03200000, 3 << 21, 0xE2000000 }));
    try testing.expectEqual(@as(?u32, null), state.getY(0x1100));
}

test "class 100's multiply keeps both halves of the 48-bit product (1904)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[6] = 0x1060;
    try state.putY(gpa, 0x1060, 0xCD59);
    state.s[1] = 0xCD6900;
    state.s[3] = 0x200001;
    const p: u64 = @bitCast(2 * @as(i64, @as(i32, 0xCD6900) - 0x1000000) * 0x200001);
    try executeBundle(gpa, &state, &.{ 0x00400018, 0x00042080, 0x01303000, 0x8C622C01 });
    const want = [3]u32{ @truncate((p >> 24) & 0xFFFFFF), 0xCD5900, @truncate(p & 0xFFFFFF) };
    try testing.expectEqual(want, [3]u32{ state.s[1], state.s[2], state.s[3] });
}

test "class 010's multiply is signed, as class 001's (1912)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0xFFF781;
    state.s[2] = 0x75F400;
    try executeBundle(testing.allocator, &state, &.{ 0x00000018, 0x22040003, 0x40212000, 0x44030181 });
    try testing.expectEqual(@as(u32, 0xFFF82C), state.s[2]);
}

test "class 011's code 0x0E with n = 0 sets p to the AGU's compare (1915, kit 674)" {
    for ([_][3]u32{ .{ 7, 14, 0 }, .{ 14, 14, 1 }, .{ 0x3007, 0x2A0, 1 }, .{ 7, 0x2A0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[2] = 0x1F;
        state.r[7] = c[0];
        state.setA(10, c[1]);
        try executeBundle(testing.allocator, &state, &.{ 0x1C000018, 0x00010001, 0x00004008, 0x61D53E85 });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
        try testing.expectEqual([2]u32{ 0x1F, 0x1F }, [2]u32{ state.r[13], state.readA(2) });
    }
}
