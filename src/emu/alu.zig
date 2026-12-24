//! The ALU words: the class-05 / x17 ALU codes and the shifts they share.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;
const sx24FromU32 = num_zig.sx24FromU32;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const x17_zig = @import("x17.zig");
const xld_alu_open = x17_zig.xld_alu_open;

/// Code 0x3F under m2 (fact 269): #[22:21] = 00 is b, 01 is b << a, 1x
/// is b >> a; a left shift past the width gives 0, or 0xFFFF when #[20] = 1.
pub fn shiftM2(n: u32, a: u32, b: u32) u32 {
    return switch ((n >> 2) & 3) {
        0 => b,
        1 => if (a >= 16) (if ((n >> 1) & 1 == 1) 0xFFFF else 0) else (b << @intCast(a)) & 0xFFFF,
        else => if (a >= 16) 0 else b >> @intCast(a),
    };
}

/// ALU05 operation table, m = 0, s = 0 slice (fact 33 /
/// the Python ISA model).  Codes outside the measured set yield
/// UnknownForm so the gate harness flags them visibly.
pub fn alu05Base(code: u32, a: u32, b: u32) RunError!u32 {
    const am: u32 = a & M24;
    const bm: u32 = b & M24;
    return switch (code & 0x3F) {
        // add family
        0, 1, 2, 3, 4, 5, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x3C, 0x3D, 0x3F => (am +% bm) & M24,
        0x10, 0x11 => (am -% bm) & M24, // sub
        0x12, 0x13 => (bm -% am) & M24, // rsub
        0x14, 0x15 => (0 -% am -% bm -% 2) & M24, // nadd
        0x16, 0x17, 0x18, 0x19, 0x1D, 0x1E, 0x1F, 0x25 => (am ^ bm) & M24,
        0x1C => bm & M24, // xori (b is the immediate; m=0 passes through)
        0x20, 0x21, 0x22, 0x28, 0x29, 0x2E, 0x2F, 0x39, 0x3B => 0, // clr
        0x23, 0x24, 0x27, 0x2B => am, // mova
        0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38 => bm, // movb
        // Shift ops: a is the shift count (signed 24-bit), b is the value.
        // asr/asrrs treat b as signed; lsr unsigned.  Negative count shifts
        // left.  fact 33, the Python ISA model `shift`.
        0x26, 0x2A, 0x2C, 0x2D => blk: {
            // sel: sign of (sx24(a) + sx24(b)) picks a (>=0) or b.
            const as: i32 = if (am & 0x800000 != 0)
                @bitCast(am | 0xFF000000)
            else
                @intCast(am);
            const bs: i32 = if (bm & 0x800000 != 0)
                @bitCast(bm | 0xFF000000)
            else
                @intCast(bm);
            break :blk if (as + bs >= 0) am else bm;
        },
        0x06, 0x1A => alu05Shift(am, bm, .asr),
        0x07 => alu05Shift(am, bm, .asrrs),
        0x08, 0x1B, 0x3E => alu05Shift(am, bm, .lsr),
        else => return RunError.UnknownForm,
    };
}

const ShiftKind = enum { asr, asrrs, lsr };

pub fn alu05Shift(a: u32, b: u32, kind: ShiftKind) u32 {
    const n: i32 = if (a & 0x800000 != 0)
        @as(i32, @bitCast(a | 0xFF000000))
    else
        @as(i32, @intCast(a));
    const v_signed: i32 = if (kind == .lsr)
        @as(i32, @bitCast(b & 0xFFFFFF))
    else if (b & 0x800000 != 0)
        @as(i32, @bitCast(b | 0xFF000000))
    else
        @as(i32, @intCast(b));
    if (n < 0) {
        const shift: u5 = @intCast(@min(-n, 24));
        const shifted: i64 = @as(i64, v_signed) << shift;
        if (kind == .asrrs) {
            const sat: i64 = @max(-0x800000, @min(0x7FFFFF, shifted));
            return @as(u32, @bitCast(@as(i32, @intCast(sat)))) & M24;
        }
        return @as(u32, @bitCast(@as(i32, @truncate(shifted)))) & M24;
    }
    // 774: n >= 24 gives the sign (asr) or 0 (lsr; asrrs, whose half-up bias reaches 2^23).
    if (kind == .asrrs and n >= 24) return 0;
    var vv: i64 = v_signed;
    if (kind == .asrrs and n > 0) vv += @as(i64, 1) << @as(u6, @intCast(n - 1));
    const shift: u6 = @intCast(@min(n, 24));
    const shifted: i64 = vv >> shift;
    return @as(u32, @truncate(@as(u64, @bitCast(shifted)))) & M24;
}

/// An alu_word (op, m, #s) triple a slot has measured OPEN.
pub const AluTriple = struct { op: AluOp, m: u32, s: u32 };

/// Whether alu_word `word` (code [10:5], m [25:23], #s [22:19]) is on a slot's OPEN list.
pub fn aluOpen(open: []const AluTriple, word: u32) bool {
    for (open) |t| {
        if (ALU05[(word >> 5) & 0x3F] == t.op and (word >> 23) & 7 == t.m and (word >> 19) & 0xF == t.s) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// ALU05: the 64-entry class-05 ALU table shared across many sm1 forms.
// Ported from the Python ISA model (fact 66+).
// ---------------------------------------------------------------------------

/// Op name for each of the 64 class-05 codes, as decoded in emu.py's ALU05.
pub const AluOp = enum {
    add,
    addi,
    sub,
    rsub,
    nadd,
    xor_op,
    xori,
    clr,
    mova,
    movb,
    shli,
    asr,
    asrrs,
    lsr,
    sel,
};

pub const ALU05: [64]AluOp = blk: {
    var t: [64]AluOp = @splat(AluOp.add); // default; overwritten below
    // "add" codes
    for ([_]u8{ 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f, 0x3c, 0x3d, 0x3f }) |c| t[c] = .add;
    t[0x09] = .addi;
    t[0x0a] = .addi;
    t[0x10] = .sub;
    t[0x11] = .sub;
    t[0x12] = .rsub;
    t[0x13] = .rsub;
    t[0x14] = .nadd;
    t[0x15] = .nadd;
    // xor family
    for ([_]u8{ 0x16, 0x17, 0x18, 0x19, 0x1d, 0x1e, 0x1f, 0x25 }) |c| t[c] = .xor_op;
    t[0x1c] = .xori;
    // clr
    for ([_]u8{ 0x20, 0x21, 0x22, 0x28, 0x29, 0x2e, 0x2f, 0x39, 0x3b }) |c| t[c] = .clr;
    // mova
    for ([_]u8{ 0x23, 0x24, 0x27, 0x2b }) |c| t[c] = .mova;
    // movb
    for ([_]u8{ 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38 }) |c| t[c] = .movb;
    t[0x3a] = .shli;
    t[0x06] = .asr;
    t[0x1a] = .asr;
    t[0x07] = .asrrs;
    t[0x08] = .lsr;
    t[0x1b] = .lsr;
    t[0x3e] = .lsr;
    // sel
    for ([_]u8{ 0x26, 0x2a, 0x2c, 0x2d }) |c| t[c] = .sel;
    break :blk t;
};

/// Evaluate an ALU05 op with no m/s modifiers (adder-m == 0, shift-s == 0).
/// Mirrors the Python ISA model's `alu05()` with the shift ops dispatched through
/// `aluShift`.  Returns the 24-bit wrapped result.
pub fn alu05Eval(op: AluOp, a_s: i32, b_s: i32) u32 {
    const a24: u32 = @as(u32, @bitCast(a_s)) & M24;
    const b24: u32 = @as(u32, @bitCast(b_s)) & M24;
    return switch (op) {
        .add => @as(u32, @bitCast(@as(i32, @truncate(@as(i64, a_s) + @as(i64, b_s))))) & M24,
        .addi => b24, // immediate forms handled by callers that know `s`; raw base is b
        .sub => @as(u32, @bitCast(@as(i32, @truncate(@as(i64, a_s) - @as(i64, b_s))))) & M24,
        .rsub => @as(u32, @bitCast(@as(i32, @truncate(@as(i64, b_s) - @as(i64, a_s))))) & M24,
        .nadd => @as(u32, @bitCast(@as(i32, @truncate(-@as(i64, a_s) - @as(i64, b_s) - 2)))) & M24,
        .xor_op => (a24 ^ b24) & M24,
        .xori, .shli => b24, // immediate: result is the imm field; wraps through callers w/ `s`
        .mova => a24,
        .movb => b24,
        .clr => 0,
        .sel => if (@as(i64, a_s) + @as(i64, b_s) >= 0) a24 else b24,
        .asr, .asrrs, .lsr => aluShift(op, a_s, b_s),
    };
}

fn aluShift(op: AluOp, a_s: i32, b_s: i32) u32 {
    // the Python model\'s shift(): n = sx24(a); v = (b & M24) if lsr else sx24(b).
    const n: i32 = a_s;
    const v: i64 = if (op == .lsr) @as(i64, @as(u32, @bitCast(b_s)) & M24) else @as(i64, b_s);
    if (n < 0) {
        // 24 already moves every bit out, and keeps the saturated form inside 64 bits.
        const amount: u6 = @intCast(@min(@as(i32, -n), 24));
        const shifted: i64 = v << amount;
        if (op == .asrrs) {
            const sat: i64 = @max(@as(i64, -0x800000), @min(@as(i64, 0x7FFFFF), shifted));
            return @as(u32, @bitCast(@as(i32, @truncate(sat)))) & M24;
        }
        return @as(u32, @bitCast(@as(i32, @truncate(shifted)))) & M24;
    }
    // Past 48 every 24-bit value shifts to 0, rounding term included.
    const amount: u6 = @intCast(@min(n, 48));
    var vv: i64 = v;
    if (op == .asrrs and amount != 0) vv += @as(i64, 1) << (amount - 1);
    const result: i64 = vv >> amount;
    return @as(u32, @bitCast(@as(i32, @truncate(result)))) & M24;
}

// ADDER_M table rewrites the (x, y, c) tuple fed into x + y + c, per the Python model
// emu.py.  7 entries; [25:23] of the ALU word picks one.  Returned fields
// are 24-bit signed ints (as i64 because ~x can grow by a bit).
const AdderTuple = struct { x: i64, y: i64, c: i64 };

pub fn adderM(m: u8, x: i64, y: i64, c: i64) AdderTuple {
    return switch (m & 7) {
        0 => .{ .x = x, .y = y, .c = c },
        1 => .{ .x = ~x, .y = y, .c = 1 },
        2 => .{ .x = 0, .y = y, .c = c },
        3 => .{ .x = 0, .y = y, .c = 1 },
        4 => .{ .x = -1, .y = y, .c = c },
        5 => .{ .x = x, .y = ~y, .c = 1 },
        6 => .{ .x = 0, .y = ~y, .c = 1 },
        // 238, measured with a negative b after 594: |y| for add (c = 0); sub is refused upstream.
        7 => .{ .x = 0, .y = if (y < 0) -y else y, .c = 0 },
        else => unreachable,
    };
}

/// XOR_M: for xor at code 0x16 with s = 0, [25:23] = m picks the combiner.
/// Entry 5 is OPEN in the Python model.  Returns null for OPEN.
fn xorM(m: u8, a: u32, b: u32) ?u32 {
    return switch (m & 7) {
        0 => (a ^ b) & M24,
        1 => (~(a ^ b)) & M24,
        2 => (a | b) & M24,
        3 => (a & b) & M24,
        4 => (~a) & M24,
        5 => null,
        6 => a & M24,
        7 => a & M24,
        else => unreachable,
    };
}

/// the Python ISA model's `alu_word`: one class-05 word with its [25:19]
/// modifiers resolved.  Returns null for cases the Python model marks OPEN (clr with
/// modifiers), and `RunError.UnknownForm` for a (code, m, s) triple no rule
/// in the Python model covers either.
pub fn aluWord(h: u32, a_s: i32, b_s: i32) RunError!?u32 {
    return aluWordOv(h, a_s, b_s, false);
}

/// 1209: the class-05 alu's sub (code 0x10) saturates on signed 24-bit overflow at m 0 (four
/// rows), m 1 and m 5 (one row each); add wraps. Sub overflow anywhere else, or on another
/// unit (alu_sat false), is unmeasured: refused.
fn subOverflow(code: u8, m: u8, r: i64, alu_sat: bool) RunError!?u32 {
    if (r >= -0x800000 and r <= 0x7FFFFF) return null;
    if (!alu_sat or code != 0x10 or !(m == 0 or m == 1 or m == 5)) return RunError.UnknownForm;
    return if (r < 0) 0x800000 else 0x7FFFFF;
}

pub fn aluWordOv(h: u32, a_s: i32, b_s: i32, alu_sat: bool) RunError!?u32 {
    const code: u8 = @intCast((h >> 5) & 0x3F);
    const m: u8 = @intCast((h >> 23) & 0x7);
    const s_mod: u8 = @intCast((h >> 19) & 0xF);
    const op = ALU05[code];
    const a24: u32 = @as(u32, @bitCast(a_s)) & M24;
    const b24: u32 = @as(u32, @bitCast(b_s)) & M24;

    // m == 0 and s == 0: fall through to the base ALU05 eval.
    if (m == 0 and s_mod == 0) {
        return aluPlain(code, op, a_s, b_s, alu_sat);
    }
    if (code == 0x28 or code == 0x29) return aluMove(h, code, m, s_mod, b24);
    // 870: code 0x2B with m = 1, # = 0 is the unsigned 24-bit min of a and b.
    if (code == 0x2B and m == 1 and s_mod == 0) return @min(a24, b24);
    // 1443: code 0x2A likewise signed (its loop leaves the least of a run; INFERRED for a single one).
    if (code == 0x2A and m == 1 and s_mod == 0) return @as(u32, @bitCast(@min(a_s, b_s))) & M24;
    // 1878 (kits 599, 609, 613): and the signed max with m = 5.
    if (code == 0x2A and m == 5 and s_mod == 0) return @as(u32, @bitCast(@max(a_s, b_s))) & M24;
    // clr with modifiers: 0x22 writes 0 for every m and # (775), 0x20 too (877: m 0, # 7, and
    // flips of m, # and b), 0x2F under m 1 (kit 649); the other clr codes are OPEN.
    if (op == .clr) return if (code == 0x22 or code == 0x20 or (code == 0x2F and m == 1 and s_mod == 0)) 0 else null;
    // mova/asr/asrrs/lsr with s == 0: modifier m is ignored.
    if ((op == .mova or op == .asr or op == .asrrs or op == .lsr) and s_mod == 0) {
        return alu05Eval(op, a_s, b_s);
    }
    // 1641, 1895: code 1's shifted sum saturates (kit 678 on 0x05 and 0x15, both signs).
    if (alu_sat and code == 1 and m == 0 and s_mod != 0) {
        const sum = (@as(i64, a_s) + b_s) << @as(u6, @intCast(s_mod));
        return @as(u32, @bitCast(@as(i32, @intCast(std.math.clamp(sum, -0x800000, 0x7FFFFF))))) & M24;
    }
    // adder family: add / addi / sub-with-s=0.
    if (op == .add or op == .addi or (op == .sub and s_mod == 0)) {
        return aluAdd(code, op, m, s_mod, a_s, b_s, alu_sat);
    }
    if (m == 0 and op == .xori) return (b24 ^ s_mod) & M24;
    // 970: code 0x19 m5 # 0 is the leading-zero count of the 24-bit b (0x223 14, 0x100 15,
    // 0x4000 9, 8 20, -1 0); 971: b = 0 gives 24.
    if (code == 0x19 and m == 5 and s_mod == 0) return if (b24 == 0) 24 else @as(u32, @clz(b24)) - 8;
    // 970: code 6 m2 # 8 shifts b left by a (a = 4, 8 and 0x223 measured); 971: a < 0 shifts
    // b right by -a (a = -4: 0x1234 gives 0x123), keeping its sign (1749).
    if (code == 6 and m == 2 and s_mod == 8) {
        if (a_s < 0) return @as(u32, @bitCast(b_s >> @intCast(@min(-a_s, 31)))) & M24;
        return if (a_s >= 24) 0 else (b24 << @intCast(a_s)) & M24;
    }
    // 966: xori m3 is b & # (s3 0x323, # 7 gave 3), 502's table; the other m are unmeasured here.
    if (m == 3 and op == .xori) return b24 & s_mod;
    if (m == 0 and op == .shli) return (b24 << @as(u5, @intCast(s_mod & 0x1F))) & M24;
    if (m == 0 and code == 0x30) return b24;
    // xor at code 0x16 or 0x1F with the right m/s.
    if ((s_mod == 0 and code == 0x16) or (code == 0x1F and m >= 1 and m <= 4 and s_mod == 0)) {
        return xorM(m, a24, b24);
    }
    return RunError.UnknownForm;
}

/// The alu word with no modifier: m 0, # 0.
fn aluPlain(code: u8, op: AluOp, a_s: i32, b_s: i32, alu_sat: bool) RunError!?u32 {
    // 1241 (x0e kit, 24-bit operands, alu and x0e alike): add codes 0x01, 0x04, 0x0C, 0x0F,
    // 0x3C saturate (0x7FFFFF + 1 = 0x7FFFFF) where the other add codes wrap; 0x12 (b - a)
    // and 0x14 (~a + ~b) saturate, 0x11, 0x13 and 0x15 wrap.
    if (alu_sat) {
        const wide: ?i64 = switch (code) {
            0x01, 0x04, 0x0C, 0x0F, 0x3C => @as(i64, a_s) + b_s,
            0x12 => @as(i64, b_s) - a_s,
            0x14 => -@as(i64, a_s) - b_s - 2,
            else => null,
        };
        if (wide) |r| return @as(u32, @bitCast(@as(i32, @intCast(@max(-0x800000, @min(0x7FFFFF, r)))))) & M24;
        if (code == 0x11) return @as(u32, @bitCast(@as(i32, @truncate(@as(i64, a_s) - b_s)))) & M24;
    }
    // 1241: with b < 0, 0x27 / 0x2B gave b (not a), 0x28 gave b and 0x2E -1 (not 0), one
    // point each (a = 0x1234, b = -0x567): refused until the sign rule is measured.
    if (b_s < 0 and (code == 0x27 or code == 0x2B or code == 0x28 or code == 0x2E)) return RunError.UnknownForm;
    if (op == .sub) {
        if (try subOverflow(code, 0, @as(i64, a_s) - @as(i64, b_s), alu_sat)) |v| return v;
    }
    return alu05Eval(op, a_s, b_s);
}

/// 779: code 0x28 is a move, not a clear (0x29 INFERRED the same); a is inert, # is
/// [22:19] zero-extended.  m 5/6: d <- s<b> (# when b's index is 0); m 1/4: d <- #
/// (0 when b's index is 0); m 0/2/3/7: d <- #.
fn aluMove(h: u32, code: u8, m: u8, s_mod: u8, b24: u32) u32 {
    const b_zero = (h >> 26) & 0xF == 0;
    return switch (m) {
        // 870, 871: code 0x28 m 5 is the signed max of # and b (# = 0: a clamp at 0).
        5 => if (b_zero) s_mod else if (code == 0x28) @intCast(@max(@as(i32, s_mod), sx24(b24)) & M24) else b24,
        6 => if (b_zero) s_mod else b24,
        1, 4 => if (b_zero) 0 else s_mod,
        else => s_mod,
    };
}

/// The adder family with a modifier, and the shifts by # of codes 0-5.
fn aluAdd(code: u8, op: AluOp, m: u8, s_mod: u8, a_s: i32, b_s: i32, alu_sat: bool) RunError!?u32 {
    const x0: i64 = if (op == .addi) s_mod else a_s;
    // Python: sx24(y & M24) if y >= 0 else y. Here we feed ~b.
    const y0: i64 = if (op == .sub) ~@as(i64, b_s) else b_s;
    const c0: i64 = @intFromBool(op == .sub);
    // sub with m 7 fits neither |~b| nor the carry-kept form (measured after 594): OPEN.
    if (op == .sub and m & 7 == 7) return RunError.UnknownForm;
    const t = adderM(m, x0, y0, c0);
    var r: i64 = t.x + t.y + t.c;
    if (op == .sub) {
        if (try subOverflow(code, m, r, alu_sat)) |v| return v;
    }
    // 1863: code 0x0F saturates under m as it does without (1241): b - a both ways in kit 598.
    if (alu_sat and code == 0x0F and s_mod == 0) r = std.math.clamp(r, -0x800000, 0x7FFFFF);
    if (op == .add and code <= 2) {
        r = r << @as(u6, @intCast(s_mod & 0x3F));
    } else if (op == .add and code <= 5) {
        const lo: u32 = @as(u32, @bitCast(@as(i32, @truncate(r)))) & M24;
        var lo_s: i64 = sx24FromU32(lo);
        if (code == 4 and s_mod != 0) lo_s += @as(i64, 1) << @as(u6, @intCast(s_mod - 1));
        r = lo_s >> @as(u6, @intCast(s_mod & 0x3F));
    }
    return @as(u32, @bitCast(@as(i32, @truncate(r)))) & M24;
}

test "aluWord parity: m=0 s=0 matches alu05Eval" {
    // add with no modifiers: word h encodes code=0 at [10:5], m/s both 0.
    // a=0x100, b=0x200 -> 0x300.
    const h: u32 = 0 << 5;
    const r = (try aluWord(h, 0x100, 0x200)).?;
    try testing.expectEqual(@as(u32, 0x300), r);
}

test "aluWord: add with m=2 (x=0) yields y + c = b" {
    // code=0 (add), m=2, s=0: adderM(2) -> (0, b, 0); result = b.
    // h fields: m at [25:23]. m=2 -> bits [25:23]=010, byte = (2 << 23).
    const h: u32 = (2 << 23); // code=0, s=0
    const r = (try aluWord(h, 0x100, 0x200)).?;
    try testing.expectEqual(@as(u32, 0x200), r);
}

test "aluWord: add with s=3 code<=2 shifts left" {
    // code=0 (add), m=0, s=3: result = (a + b) << 3.
    // s at [22:19], s=3 -> bits [22:19]=0011, byte = (3 << 19).
    const h: u32 = (3 << 19); // code=0, m=0
    const r = (try aluWord(h, 0x100, 0x200)).?;
    try testing.expectEqual(@as(u32, 0x1800), r);
}

test "aluWord: clr with modifiers is OPEN (null)" {
    // code 0x21 is clr; m=1 -> OPEN (0x20 and 0x22 are measured: 0, 775 / 877).
    const h: u32 = (0x21 << 5) | (1 << 23);
    const r = try aluWord(h, 0x100, 0x200);
    try testing.expect(r == null);
}

test "aluWord: xori at m=0, s=5 xors immediate" {
    // code 0x1C = xori; m=0, s=5 -> result = b ^ 5.
    const h: u32 = (0x1C << 5) | (5 << 19);
    const r = (try aluWord(h, 0, 0x00F)).?;
    try testing.expectEqual(@as(u32, 0x0A), r);
}

test "aluWord: shli at m=0, s=4 shifts immediate" {
    // code 0x3A = shli; result = b << s.
    const h: u32 = (0x3A << 5) | (4 << 19);
    const r = (try aluWord(h, 0, 0x3)).?;
    try testing.expectEqual(@as(u32, 0x30), r);
}

test "aluShift: counts past 48 shift every value to 0 without overflow" {
    for ([_]i32{ 0x7FFFFF, 1, 0, -1, -0x800000 }) |v| {
        for ([_]i32{ 48, 64, 65, 0x7FFFFF }) |n| {
            try testing.expectEqual(@as(u32, 0), aluShift(.asrrs, n, v));
            try testing.expectEqual(@as(u32, if (v < 0) M24 else 0), aluShift(.asr, n, v));
        }
    }
}

test "aluOpen matches op, m and #s together" {
    const add_m5_12: u32 = (5 << 23) | (12 << 19) | (0x01 << 5);
    try testing.expect(aluOpen(&xld_alu_open, add_m5_12));
    try testing.expect(aluOpen(&xld_alu_open, (add_m5_12 & ~@as(u32, 0x3F << 5)) | (0x0e << 5))); // another add code
    try testing.expect(!aluOpen(&xld_alu_open, add_m5_12 ^ (1 << 19)));
    try testing.expect(!aluOpen(&xld_alu_open, add_m5_12 ^ (1 << 23)));
    try testing.expect(!aluOpen(&xld_alu_open, (add_m5_12 & ~@as(u32, 0x3F << 5)) | (0x10 << 5))); // sub
}

test "class-05 xori m3 is b & # (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &.{0x4db98385});
    try testing.expectEqual(@as(u32, 3), state.s[3]);
}

test "class-05 code 0x19 m5 counts leading zeros; code 6 m2 #8 shifts left (fact 970)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_][2]u32{ .{ 0x223, 14 }, .{ 0x100, 15 }, .{ 0x4000, 9 }, .{ 0xFFFFFF, 0 }, .{ 8, 20 } }) |c| {
        state.s[2] = c[0];
        try executeBundle(testing.allocator, &state, &.{0x4a810325});
        try testing.expectEqual(c[1], state.s[2]);
    }
    const h: u32 = 0xc54090d9; // x19mac head: s1 <- s1 << s2
    try testing.expectEqual(@as(?u32, 0x012340), try aluWord(h, 4, 0x1234));
    try testing.expectEqual(@as(?u32, 0xFFF000), try aluWord(h, 4, -0x100));
    try testing.expectEqual(@as(?u32, 0), try aluWord(h, 0x223, 0x123));
}

test "clz of 0 is 24; a negative count shifts right (fact 971)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0;
    try executeBundle(testing.allocator, &state, &.{0x4a810325});
    try testing.expectEqual(@as(u32, 24), state.s[2]);
    try testing.expectEqual(@as(?u32, 0x123), try aluWord(0xc54090d9, -4, 0x1234));
}
