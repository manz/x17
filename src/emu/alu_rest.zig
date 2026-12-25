//! Cells of the ALU that alu.zig's rules leave out, measured on 0x18's class 011 (642 to 645, 1227, 1231) and read here
//! as every unit's: the ALU is one block (1968).  a and b are the slot's; b is the one the unary ops work on.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const adderM = alu_zig.adderM;
const selects = alu_zig.selects;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const shift23 = num_zig.shift23;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;

/// Code under m and # of a and b, with its condition; null where nothing is measured.
pub fn aluRest(code: u32, m: u32, n: u32, on: bool, a: i32, b: i32) RunError!?u32 {
    const v: i64 = switch (code) {
        0x06 => try shiftBy(.asr, try summed(m, @intCast(n & 7), b), if (n & 8 != 0) -a else a),
        0x07, 0x08 => if (n > 2 and a != 0) return null else try shiftBy(KINDS[code - 0x06], adder(m, b) orelse return null, a),
        0x16, 0x17 => try shl(logic(m, a, b) orelse return null, n),
        0x18, 0x19 => (logic(m, a, b) orelse return null) >> @intCast(n),
        // The logic of # and b, by a.
        0x1A, 0x1B => if (n > 2 or m == 7) return null else blk: {
            const v = logic(m, @intCast(n), b) orelse return null;
            break :blk try shiftBy(if (code == 0x1A) .asr else .lsr, v, a);
        },
        0x1D, 0x1E, 0x1F => if (m == 7) @min(b, 0) else logic(m, a, b) orelse return null,
        0x2E => if (n > 2 and m != 6) return null else switch (m) {
            2, 3, 4, 6 => try shiftBy(.asr, selects(@intCast(m), @intCast(n), b), a), // 1229
            else => return null,
        },
        0x2F => switch (m) {
            2, 3, 4 => if (n > 2) return null else try shiftBy(.lsr, @intCast(n), a),
            6 => try shiftBy(.lsr, b, a),
            else => return null,
        },
        0x30, 0x31, 0x32 => if (m < 2 or m == 5) return null else if (m == 3 or m == 4) b else try shl(b, n),
        0x33, 0x35 => if (m < 2 or m == 5) return null else if (m == 3 or m == 4) b else if (code == 0x33) b >> @intCast(n) else (@as(u32, @bitCast(b)) & M24) >> @intCast(n),
        0x34 => if (m < 2 or m == 5) return null else if (m == 3 or m == 4) b else rounded(b, @intCast(n)),
        0x36, 0x37, 0x38 => try turned(code, m, on, a, b) orelse return null,
        0x39 => try zeroed(m, on, a, b) orelse return null,
        0x3B => if (n > 2 and m != 6) return null else switch (m) {
            2, 3, 6, 7 => 0,
            4 => a,
            else => return null,
        },
        0x3E => if (m == 4 and n < 3) b >> @intCast(n) else return null,
        else => return null,
    };
    return @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24;
}

const Kind = enum { asr, asrrs, lsr };
const KINDS = [3]Kind{ .asr, .asrrs, .lsr };

/// The adder's m on b alone.
fn adder(m: u32, b: i32) ?i32 {
    return switch (m) {
        2 => b,
        3 => b + 1,
        4 => b - 1,
        6 => -b,
        7 => @intCast(@abs(b)),
        else => null,
    };
}

/// 502, 732, 754: code 0x06 shifts the adder's sum of #[2:0] and b; #[3] negates its count.
fn summed(m: u32, i: i32, b: i32) RunError!i32 {
    const t = adderM(@intCast(m), i, b, 0);
    const v: i64 = t.x + t.y + t.c;
    return if (v < -0x800000 or v > 0x7FFFFF) RunError.UnknownForm else @intCast(v);
}

/// 643: a | b, a & b, ~a, and a for m 6 and 7.
fn logic(m: u32, a: i32, b: i32) ?i32 {
    return switch (m) {
        2 => a | b,
        3 => a & b,
        4 => ~a,
        6, 7 => a,
        else => null,
    };
}

/// v by a register's count: right, or left where it is negative; only the rounded kind saturates there (698, 699).  A
/// count past the word leaves nothing (515, 1226).
fn shiftBy(kind: Kind, v: i32, by: i32) RunError!i64 {
    if (kind == .asrrs) return shift23(v, -@as(i64, by));
    if (by < 0) return if (by <= -24) 0 else @as(i64, v) << @intCast(-by);
    const n: u5 = @intCast(@min(by, 24));
    return if (kind == .asr) v >> n else @as(i64, @as(u32, @bitCast(v)) & M24) >> n;
}

/// A left shift past 24 bits is not measured here.
fn shl(v: i32, n: u32) RunError!i64 {
    const r = @as(i64, v) << @intCast(n);
    return if (r >= 1 << 23 or r < -(1 << 23)) RunError.UnknownForm else r;
}

fn rounded(v: i32, n: u5) i64 {
    return if (n == 0) v else (@as(i64, v) + (@as(i64, 1) << (n - 1))) >> n;
}

/// 645, 646, 699, 1970: b shifted by a at m 2; steered at m 3 (by -a) and m 4 (by a), where b is left as it is while the
/// condition is off; turned left by a at m 6, with codes 0x36 and 0x37 b | 1 where it is negative.
fn turned(code: u32, m: u32, on: bool, a: i32, b: i32) RunError!?i64 {
    const kind = KINDS[code - 0x36];
    return switch (m) {
        2 => try shiftBy(kind, b, a),
        3 => if (on) try shiftBy(kind, b, -a) else b,
        4 => if (on) try shiftBy(kind, b, a) else b,
        6 => try rotated(if (code != 0x38 and b < 0) b | 1 else b, a),
        7 => if (a == 0) b else null,
        else => null,
    };
}

fn rotated(v: i32, by: i32) RunError!i64 {
    if (by <= -24 or by >= 24) return RunError.UnknownForm;
    const l: u5 = @intCast(@mod(by, 24));
    const x = @as(u32, @bitCast(v)) & M24;
    return if (l == 0) x else ((x << l) | (x >> (24 - l))) & M24;
}

/// 645, 1226, code 0x39: b >> a while the condition is on, arithmetic at m 3, else b << a; a negative a leaves nothing
/// but the sign.
fn zeroed(m: u32, on: bool, a: i32, b: i32) RunError!?i64 {
    if (m < 2 or m == 5) return null;
    if (m == 7) return if (a == 0) b else null;
    if (!on) return if (a < 0) 0 else try shiftBy(.lsr, b, -a);
    if (a < 0) return if (m == 3 and b < 0) -1 else 0;
    return try shiftBy(if (m == 3) .asr else .lsr, b, a);
}
