//! The ALU words: the class-05 / x17 ALU codes and the shifts they share.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const lsl24 = num_zig.lsl24;
const lsr24 = num_zig.lsr24;
const M24 = num_zig.M24;
const rshRound = num_zig.rshRound;
const satShl = num_zig.satShl;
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

/// How many bits below b's sign repeat it: 23 for 0 and -1 (INFERRED), 0 where bit 22 differs.
fn signRun(b: i32) i64 {
    return @clz(bits(b ^ (b >> 31)) & M24) - 9;
}

/// XOR_M: for xor at code 0x16 with s = 0, [25:23] = m picks the combiner.
/// Entry 5 is OPEN in the Python model.  Returns null for OPEN.
pub fn xorM(m: u8, a: u32, b: u32) ?u32 {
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

/// 1209: the class-05 alu's sub (code 0x10) saturates on signed 24-bit overflow at m 0 (four
/// rows), m 1 and m 5 (one row each); add wraps. Sub overflow anywhere else is
/// unmeasured: refused.
fn subOverflow(code: u8, m: u8, r: i64) RunError!?u32 {
    if (r >= -0x800000 and r <= 0x7FFFFF) return null;
    if (code != 0x10 or !(m == 0 or m == 1 or m == 5)) return RunError.UnknownForm;
    return if (r < 0) 0x800000 else 0x7FFFFF;
}

/// 1947: the modified forms known from x16's class-100 slot (517, 581-591), whose cells are this word with m = S2[3:1]
/// and # = {S2[0], S1[31:29]}.  null for the rest.
fn aluMod(code: u8, m: u8, n: u8, a: i32, b: i32) RunError!?u32 {
    const high = n & 8 != 0;
    const low = n & 7;
    const v: i64 = switch (code) {
        // The adder's sum of #[2:0] and b, << a with #[3] (saturating), else >> a: 6 truncating, 7 rounded, 8 logical.
        // m was measured in 0x01's slot (503) and here (588).
        0x06, 0x07, 0x08 => blk: {
            if (n == 0 and (m == 0 or m == 2)) return null;
            // 696: code 6 under a small # does something else.
            if (code == 0x06 and low != 0) return null;
            const t = adderM(m, low, b, 0);
            break :blk try shiftSum(code, high, t.x + t.y + t.c, a);
        },
        // b - a under m, which acts on a's complement (563, 564, 583).
        0x12, 0x13 => switch (m) {
            // 2101 (kit 729): 0x12 saturates here too.
            0 => if (n == 0) return null else if (code == 0x12) std.math.clamp(@as(i64, b) - a, -0x800000, 0x7FFFFF) else @as(i64, b) - a,
            1 => @as(i64, a) + b + 1,
            2 => b,
            3 => @as(i64, b) - 1,
            4 => @as(i64, b) + 1,
            5 => ~(@as(i64, a) + b),
            6 => ~@as(i64, b),
            else => return null,
        },
        // Fact 502's table of a and b, << #.
        0x16, 0x17 => if (n == 0 and (m == 0 or code == 0x16)) return null else try satShl(sx24(xorM(m, bits(a), bits(b)) orelse return null), n),
        // The same of # and b, << a with #[3], else >> a logical.
        0x18 => if (n == 0 and m == 0) return null else sx24(xorM(m, bits(a), bits(b)) orelse return null) >> @intCast(n),
        0x1B => blk: {
            if (!high and m != 1 and m != 3) return null;
            const x = sx24(xorM(m, bits(b), low) orelse return null);
            if (!high) break :blk try lsr24(x, a);
            if (a < 0 or a >= 0x20) return RunError.UnknownForm;
            break :blk try satShl(x, a);
        },
        0x19 => if ((n == 0 and m == 0) or m == 5) return null else sx24(xorM(m, bits(a), bits(b)) orelse return null) >> @intCast(n),
        // 1227: codes 0x1D, 0x1F, 0x27 and 0x2B under m 7 give a negative b, else a.
        // 2051 (kit 696): 0x1F under m 5 counts b's bits that repeat its sign.
        0x1D, 0x1E, 0x1F, 0x25 => if (code == 0x1F and m == 5 and n == 0) signRun(b) else if (m == 7 and b < 0 and (code == 0x1D or code == 0x1F)) b else if (n == 0 and m == 0) return null else sx24(xorM(m, bits(a), bits(b)) orelse return null),
        0x26, 0x2A => selects(m, a, b),
        0x2C => try satShl(selects(m, a, b), n),
        0x2D => try rshRound(selects(m, a, b), n, false),
        // #[3] makes the compare signed (586, one word: INFERRED).
        0x27, 0x2B => if (m == 7 and b < 0) b else if (high) selects(m, a, b) else selectsUnsigned(m, bits(a), bits(b)),
        0x28 => selects(m, n, b),
        0x29 => selectsUnsigned(m, n, bits(b)),
        0x21 => 0,
        // 2101 (kit 729): b's sign shifted by a, left with #[3], the other way for a negative a.  Measured past the width only.
        0x2E => if (m != 0 or @abs(a) < 24) return null else if ((a < 0) == high) b >> 31 else 0,
        0x38 => if (m == 0) b else return null,
        0x2F, 0x3B => if (m > 3 or (code == 0x2F and low != 0 and m > 1)) return null else 0,
        // 644: # 2 gives a.  Not understood.
        0x3C => if (n == 2 and m > 1 and m != 5 and m != 7) a else return null,
        // b, shifted by # at m 2 and 6.
        // 1229: only 0x31 saturates.
        0x30, 0x31, 0x32 => if (n == 0 or m > 6 or m == 4 or m == 5) return null else if (m & 2 == 0 or m == 3) b else if (code == 0x31) try satShl(b, n) else sx24(bits(b) << @intCast(n)),
        0x33, 0x34, 0x35 => if (m > 6 or m == 4 or m == 5) return null else if (m & 2 == 0 or m == 3) b else switch (code) {
            0x34 => try rshRound(b, n, false),
            0x35 => bits(b) >> @intCast(n), // 1231: logical
            else => b >> @intCast(n),
        },
        // 1229: logical at m 6, and rounded with 0x3E.
        0x3A => if (m == 6) bits(b) >> @intCast(n) else if (m >= 5) b >> @intCast(n) else try satShl(b, n),
        0x3E => if (m == 6) (@as(i64, bits(b)) + (@as(i64, 1) << @intCast(n) >> 1)) >> @intCast(n) else if (m >= 5) b >> @intCast(n) else return null,
        0x37 => if (n & 7 != 0) return null else switch (m) {
            0 => b,
            1 => if (a < 0 or a >= 0x20) return RunError.UnknownForm else try satShl(b, a),
            2 => if (a < 0) return RunError.UnknownForm else try rshRound(b, a, b < 0 and a >= 15),
            else => return null,
        },
        // The adder's sum >> a, logical (269 has m 2's other #).
        // 2057 (kit 696): << a under # 4.
        0x3F => blk: {
            const t = adderM(m, a, b, 0);
            if (n == 4) break :blk try lsl24(t.x + t.y + t.c, a);
            if (n != 8) return null;
            break :blk try lsr24(t.x + t.y + t.c, a);
        },
        else => return null,
    };
    return @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24;
}

fn shiftSum(code: u8, left: bool, sum: i64, a: i32) RunError!i64 {
    // 970, 971: code 6 wraps, loses everything from 24 on, and a negative a turns either direction round.
    if (code == 0x06) {
        const by: i64 = if (left) a else -@as(i64, a);
        return if (by >= 24) 0 else if (by >= 0) sum << @intCast(by) else sum >> @intCast(@min(-by, 63));
    }
    // 2066 (kit 696): code 8 loses what it shifts out, where 7 saturates.
    if (left and code == 0x08) return lsl24(sum, a);
    if (left or a < 0) {
        const by = if (left) a else -a;
        // 2040 (kit 696): code 7 turns round too (two words, both past the word's width).
        if (by < 0) return if (code == 0x07) rshRound(sum, -@as(i64, by), false) else RunError.UnknownForm;
        return satShl(sum, by);
    }
    return switch (code) {
        0x07 => rshRound(sum, a, sum < 0 and a >= 15),
        else => lsr24(sum, a),
    };
}

/// 728, 779, 870, 1443, 1878, 1956: b while the adder's sum of x and b is negative, else x: the lesser at m 1, the
/// greater at m 5.
pub fn selects(m: u8, x: i32, b: i32) i32 {
    const t = adderM(m, x, b, 0);
    return if (t.x + t.y + t.c < 0) b else x;
}

/// The same on unsigned operands, a carry out picking b too (870, 1241); the m but 0 and 1 INFERRED.
fn selectsUnsigned(m: u8, x: u32, b: u32) i64 {
    const t = adderM(m, @intCast(x), @intCast(b), 0);
    const sum = t.x + t.y + t.c;
    return if (sum < 0 or sum > M24) b else x;
}

fn bits(v: i32) u32 {
    return @as(u32, @bitCast(v)) & M24;
}

/// the Python ISA model's `alu_word`: one class-05 word with its [25:19]
/// modifiers resolved.  Returns null for cases the Python model marks OPEN (clr with
/// modifiers), and `RunError.UnknownForm` for a (code, m, s) triple no rule
/// in the Python model covers either.
pub fn aluWord(h: u32, a_s: i32, b_s: i32) RunError!?u32 {
    const code: u8 = @intCast((h >> 5) & 0x3F);
    const m: u8 = @intCast((h >> 23) & 0x7);
    const s_mod: u8 = @intCast((h >> 19) & 0xF);
    const op = ALU05[code];
    const a24: u32 = @as(u32, @bitCast(a_s)) & M24;
    const b24: u32 = @as(u32, @bitCast(b_s)) & M24;

    if (try aluMod(code, m, s_mod, a_s, b_s)) |v| return v;
    // m == 0 and s == 0: fall through to the base ALU05 eval.
    if (m == 0 and s_mod == 0) {
        return aluPlain(code, op, a_s, b_s);
    }
    // clr with modifiers: 0x22 writes 0 for every m and # (775), 0x20 too (877: m 0, # 7, and
    // flips of m, # and b), 0x2F under m 1 (kit 649); the other clr codes are OPEN.
    if (op == .clr) return if (code == 0x22 or code == 0x20 or (code == 0x2F and m == 1 and s_mod == 0)) 0 else null;
    // mova/asr/asrrs/lsr with s == 0: modifier m is ignored.
    if ((op == .mova or op == .asr or op == .asrrs or op == .lsr) and s_mod == 0) {
        return alu05Eval(op, a_s, b_s);
    }
    // 1641, 1895: code 1's shifted sum saturates (kit 678 on 0x05 and 0x15, both signs).
    // At every m (1963, kit 687's 24-bit operands: m 2 on four units).
    if (code == 1 and s_mod != 0) {
        const t = adderM(m, a_s, b_s, 0);
        return @truncate(@as(u64, @bitCast(try satShl(t.x + t.y + t.c, s_mod))) & M24);
    }
    // adder family: add / addi / sub-with-s=0.
    if (op == .add or op == .addi or (op == .sub and s_mod == 0)) {
        return aluAdd(code, op, m, s_mod, a_s, b_s);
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
fn aluPlain(code: u8, op: AluOp, a_s: i32, b_s: i32) RunError!?u32 {
    // 1241 (x0e kit, 24-bit operands, alu and x0e alike): add codes 0x01, 0x04, 0x0C, 0x0F,
    // 0x3C saturate (0x7FFFFF + 1 = 0x7FFFFF) where the other add codes wrap; 0x12 (b - a)
    // and 0x14 (~a + ~b) saturate, 0x11, 0x13 and 0x15 wrap.
    {
        const wide: ?i64 = switch (code) {
            0x01, 0x04, 0x0C, 0x0F, 0x3C => @as(i64, a_s) + b_s,
            0x12 => @as(i64, b_s) - a_s,
            0x14 => -@as(i64, a_s) - b_s - 2,
            else => null,
        };
        if (wide) |r| return @as(u32, @bitCast(@as(i32, @intCast(@max(-0x800000, @min(0x7FFFFF, r)))))) & M24;
        if (code == 0x11) return @as(u32, @bitCast(@as(i32, @truncate(@as(i64, a_s) - b_s)))) & M24;
    }
    // 1241: 0x2E gave -1 for b < 0, one point: refused until the sign rule is measured.
    if (b_s < 0 and code == 0x2E) return RunError.UnknownForm;
    if (op == .sub) {
        if (try subOverflow(code, 0, @as(i64, a_s) - @as(i64, b_s))) |v| return v;
    }
    return alu05Eval(op, a_s, b_s);
}

/// The adder family with a modifier, and the shifts by # of codes 0-5.
fn aluAdd(code: u8, op: AluOp, m: u8, s_mod: u8, a_s: i32, b_s: i32) RunError!?u32 {
    const x0: i64 = if (op == .addi) s_mod else a_s;
    // Python: sx24(y & M24) if y >= 0 else y. Here we feed ~b.
    const y0: i64 = if (op == .sub) ~@as(i64, b_s) else b_s;
    const c0: i64 = @intFromBool(op == .sub);
    // 641: sub under m 7 is -b, or b + 1 where b is negative.
    if (op == .sub and m & 7 == 7) return bits(if (b_s < 0) b_s + 1 else -b_s);
    const t = adderM(m, x0, y0, c0);
    var r: i64 = t.x + t.y + t.c;
    if (op == .sub) {
        if (try subOverflow(code, m, r)) |v| return v;
    }
    // 1226: 0 - b under code 0x3D is -2^23 for every negative b.  Not understood.
    if (code == 0x3D and m == 6 and b_s < 0) return 0x800000;
    if (op == .add and code <= 2) {
        r = r << @as(u6, @intCast(s_mod & 0x3F));
    } else if (op == .add and code <= 5) {
        // The whole sum shifts, past 24 bits too.
        if (code == 4 and s_mod != 0) r += @as(i64, 1) << @as(u6, @intCast(s_mod - 1));
        // 1970 (kit 687): code 5 is the logical one.
        r = (if (code == 5) r & M24 else r) >> @as(u6, @intCast(s_mod));
    }
    // 1241: these codes' result saturates, under every m (1226, 1231, 1863); 0x07 and 0x0A at m 7 (1231).
    switch (code) {
        0x04, 0x0C, 0x0F, 0x3C => r = std.math.clamp(r, -0x800000, 0x7FFFFF),
        0x07, 0x0A => if (m == 7) {
            r = @min(r, 0x7FFFFF);
        },
        else => {},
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
