//! The address units' functions: AGU3, AGUA, AGU10 and their immediate forms.

const std = @import("std");
const testing = std.testing;

const num_zig = @import("num.zig");
const sx16 = num_zig.sx16;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const AGU10B_TAB = [16]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 2, 2, 1, 1, 1, 8, 9, 10 };

/// AGU10B (fact 120, S2[8] = 0): x, y, 0, -x, -y, 1, x+y, x-y, 0, 0,
/// y, y, y, -y, y+1, y-1.
const Agu10QOp = enum { x, y, q, neg_x, neg_y, q_inc, add, x_sub_y, zero, y_wrap, neg_y_wrap, y_wrap_inc, y_wrap_dec };

/// AGU10Q (fact 636), 16 of 16 measured; AGU10B (120) is this table with q = 0.  2070 (kit 698, y below, at and over q):
/// 12 to 15 are y, -y, y + 1 and y - 1 brought towards 0..q once (wrapQ).
const AGU10Q = [16]Agu10QOp{ .x, .y, .q, .neg_x, .neg_y, .q_inc, .add, .x_sub_y, .zero, .zero, .y, .y, .y_wrap, .neg_y_wrap, .y_wrap_inc, .y_wrap_dec };

/// 1903 (kit 662): the A a two- or three-syllable word's second one names beside the head, {S[3:0], h[31]}.
pub fn aDest(h: u32, s: u32) u32 {
    return (s & 0xF) << 1 | h >> 31;
}

/// v as a signed number, brought towards 0..q once: q added below 0, taken off from q on.
fn wrapQ(v: u32, q: u32) u32 {
    const signed = sx16(v);
    if (signed < 0) return v +% q;
    return if (signed >= q) v -% q else v;
}

pub fn agu10qEval(fn_op: u32, x: u32, y: u32, q: u32) u32 {
    const r: u32 = switch (AGU10Q[fn_op & 0xF]) {
        .x => x,
        .y => y,
        .q => q,
        .neg_x => 0 -% x,
        .neg_y => 0 -% y,
        .q_inc => q +% 1,
        .add => x +% y,
        .x_sub_y => x -% y,
        .zero => 0,
        .y_wrap => wrapQ(y, q),
        .neg_y_wrap => wrapQ(0 -% y, q),
        .y_wrap_inc => wrapQ(y +% 1, q),
        .y_wrap_dec => wrapQ(y -% 1, q),
    };
    return r & 0xFFFF;
}

pub fn agu10bEval(fn_op: u32, x: u32, y: u32) u32 {
    const r: u32 = switch (AGU10B_TAB[fn_op & 0xF]) {
        0 => x,
        1 => y,
        2 => 0,
        3 => 0 -% x,
        4 => 0 -% y,
        5 => 1,
        6 => x +% y,
        7 => x -% y,
        8 => 0 -% y,
        9 => y +% 1,
        else => y -% 1,
    };
    return r & 0xFFFF;
}

/// AGU10 with its immediate entries (fact 109, 341): 8 i, 10 y + i, 11 y - i.
pub fn agu10IEval(fn_op: u32, x: u32, y: u32, i: u32) RunError!u32 {
    return switch (fn_op & 0xF) {
        8 => i & 0xFFFF,
        10 => (y +% i) & 0xFFFF,
        11 => (y -% i) & 0xFFFF,
        else => agu10Eval(fn_op, x, y),
    };
}

/// AGU10Q with the same immediate entries (1856, kit 646).
pub fn agu10qIEval(fn_op: u32, x: u32, y: u32, q: u32, i: u32) u32 {
    return switch (fn_op & 0xF) {
        8 => i & 0xFFFF,
        10 => (y +% i) & 0xFFFF,
        11 => (y -% i) & 0xFFFF,
        else => agu10qEval(fn_op, x, y, q),
    };
}

// ---------------------------------------------------------------------------
// AGU10: address-generation ops indexed by a 4-bit FN field.  Ported from
// the Python ISA model (fact 109).  Values compute over (x, y) and wrap at
// 16 bits (the AGU is a 16-bit address unit, not a 24-bit ALU).
// ---------------------------------------------------------------------------

/// 0x19 s/A slot AGU (fact 149; fn 4 from 164).  fn = w3[24:20].
pub fn agu3Eval(fn_op: u32, x: u32, y: u32, i: u32) u32 {
    const r: u32 = switch (fn_op & 0x1F) {
        0, 6, 12 => x +% 1,
        1, 7, 13 => x -% 1,
        2, 8, 14 => x +% y,
        3, 9, 15, 23, 24 => x -% y,
        4 => i -% x,
        10 => 0 -% x,
        5, 11, 16, 17 => x,
        18 => y +% 1,
        19 => y -% 1,
        20 => 0 -% y,
        22 => y,
        25 => i,
        21, 26, 27, 28, 29, 30, 31 => x -% i,
        else => unreachable,
    };
    return r & 0xFFFF;
}

/// Whether a word's second A write adds its other A to the sum: always, or by the function where the word picks the second table,
/// 0x00's w5[0] and 0x02's w5[21] (2216, kits 845 and 846).
pub fn addsOther(fn_op: u32, second_table: bool) bool {
    return !second_table or fn_op == 21 or fn_op >= 25;
}

/// 0x19 A-register AGU (fact 144; fn 4 from 164).  null = OPEN.
pub fn aguaEval(fn_op: u32, x: u32, i: u32) ?u32 {
    const r: u32 = switch (fn_op & 0x1F) {
        0, 6, 12 => x +% i +% 1,
        1, 7, 13 => x +% i -% 1,
        2, 3, 5, 8, 9, 11, 14, 15, 17, 23, 24 => x +% i,
        16 => ((x -% 1) >> 1) +% i,
        18 => i +% 1,
        19 => i -% 1,
        20, 22, 25 => i,
        21, 26, 27, 28, 29, 30, 31 => x -% i,
        4 => i -% x,
        else => return null,
    };
    return r & 0xFFFF;
}

/// AGU10 in the forms that carry an immediate i = #h[26:11] (fact 443, 540, 543, 2023).
pub const agu10ImmEval = agu10IEval;

/// AGU10 on a unit without an immediate, which counts as 0: 8 gives 0, 10 and 11 y (2198, kit 813).
pub fn agu10Eval(fn_op: u32, x: u32, y: u32) RunError!u32 {
    const xw: u32 = x & 0xFFFF;
    const yw: u32 = y & 0xFFFF;
    const r: u32 = switch (fn_op & 0xF) {
        0 => xw,
        1 => yw,
        2 => (xw +% 1) & 0xFFFF,
        3 => (yw +% 1) & 0xFFFF,
        4 => (xw -% 1) & 0xFFFF,
        5 => (yw -% 1) & 0xFFFF,
        6 => (xw +% yw) & 0xFFFF,
        7 => (xw -% yw) & 0xFFFF,
        8 => 0,
        9 => 0,
        10, 11, 12, 14, 15 => yw,
        13 => (xw +% yw) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    return r;
}

/// What the count slot takes beside AGU10's fn, from its own e (`q`) and the R (`y`): q - 1, but in fns 12 to 15 y, `ten`,
/// y >> 1 and q + (y >> 1) (1860 on 0x03; 2143 on 0x01 and 0x17).
pub fn countStep(fn_op: u32, q: u32, y: u32, ten: u32) u32 {
    const half = (y & 0xFFFF) >> 1;
    return switch (fn_op & 0xF) {
        12 => y,
        13 => ten,
        14 => half,
        15 => q +% half,
        else => q -% 1,
    } & 0xFFFF;
}

/// An address unit whose word has a count bit (2200): set, `value` is AGU10 of x and y; clear, AGU10Q with the counter's q, which is 0 on a
/// word that names none.  `count` is what the count slot takes: with the bit countStep, without it the value again.  An immediate goes in
/// at functions 8, 10 and 11, and is added to the count under 12 to 15, but for 15's with the bit.
pub const Ten = struct {
    fn_op: u32,
    counts: bool,
    x: u32,
    y: u32,
    q: u32 = 0,
    i: u32 = 0,

    pub fn value(t: Ten) u32 {
        if (!t.counts) return agu10qIEval(t.fn_op, t.x, t.y, t.q, t.i);
        return agu10IEval(t.fn_op, t.x, t.y, t.i) catch unreachable; // four bits name a function
    }

    pub fn count(t: Ten) u32 {
        const v = if (t.counts) countStep(t.fn_op, t.q, t.y, t.value()) else t.value();
        const fn_op = t.fn_op & 0xF;
        return if (fn_op < 12 or t.counts and fn_op == 15) v else (v +% t.i) & 0xFFFF;
    }

    pub fn flag(t: Ten) bool {
        return if (t.counts) countFlag(t.fn_op, t.y, t.count()) else sx16(t.count()) > 0;
    }
};

test "the two tables of an address unit with a count bit (2200, kit 815)" {
    const base: Ten = .{ .fn_op = 0, .counts = false, .x = 0x860, .y = 0x1155, .q = 0x8E0 };
    for ([_]struct { fn_op: u32, off: u32, on: u32, count: u32 }{
        .{ .fn_op = 2, .off = 0x8E0, .on = 0x861, .count = 0x8DF },
        .{ .fn_op = 3, .off = 0xF7A0, .on = 0x1156, .count = 0x8DF },
        .{ .fn_op = 5, .off = 0x8E1, .on = 0x1154, .count = 0x8DF },
        .{ .fn_op = 13, .off = 0xF78B, .on = 0x19B5, .count = 0x19B5 },
        .{ .fn_op = 14, .off = 0x876, .on = 0x1155, .count = 0x8AA },
        .{ .fn_op = 15, .off = 0x874, .on = 0x1155, .count = 0x118A },
    }) |c| {
        var t = base;
        t.fn_op = c.fn_op;
        try testing.expectEqual([2]u32{ c.off, c.off }, [2]u32{ t.value(), t.count() });
        t.counts = true;
        try testing.expectEqual([2]u32{ c.on, c.count }, [2]u32{ t.value(), t.count() });
    }
    const imm: Ten = .{ .fn_op = 12, .counts = false, .x = 0x860, .y = 0x1155, .i = 0x77 };
    try testing.expectEqual([2]u32{ 0x1155, 0x11CC }, [2]u32{ imm.value(), imm.count() });
}

/// The flag of that count: > 0 (signed), but for fns 14 and 15, whose half shifts a bit of R out: set on a 0 (2197, kit 804).
pub fn countFlag(fn_op: u32, y: u32, count: u32) bool {
    return if (fn_op & 0xF >= 14) y & 1 == 0 else sx16(count) > 0;
}

test "the count's flag is R even under functions 14 and 15 (2197, kit 804)" {
    try testing.expect(!countFlag(14, 0x1177, countStep(14, 0x8E0, 0x1177, 0)));
    try testing.expect(countFlag(15, 0x1166, countStep(15, 0x8E0, 0x1166, 0)));
    try testing.expect(countFlag(12, 0x1177, 0x1177) and !countFlag(12, 0x1177, 0x8001));
}

/// agu_xr (fact 338, 385): the x19mac A slot and the 0x0C R form.
/// agu_xr's once-only wrap (fact 566-568): with M = R<k>, a sum >= M becomes sum - M and
/// a negative one (16-bit signed) sum + M.  k = 0 (no wrap) needs no case: R0 reads 0.
/// agu_xr's sum wraps for fn 6..11 only, on x02 (963, 964) and x16alu (964).
pub fn aguWraps(fn_op: u32) bool {
    return fn_op >= 6 and fn_op <= 11;
}

/// 1758 (kits 598, 601): a with its low `width` bits reversed.  1932 (kit 686): widths 0 to 10 reverse,
/// 11 and up (every one to 18, then up to 0xFFFF) reverse nothing.
pub fn rev1758(a: u32, width: u32) u32 {
    const n = width & 0xFFFF;
    if (n > 10) return a;
    if (n == 0) return a;
    const w: u5 = @intCast(n);
    const mask = (@as(u32, 1) << w) - 1;
    return (a & ~mask) | (@bitReverse(a & mask) >> @intCast(32 - @as(u6, w)));
}

/// What the A AGU's second write adds to: the sum, its low R<k> bits reversed in fns 12 to 15, 17 (1758, 1892) and
/// 21 (2003: rows with R<k> past 10 show x alone, and a 32-point transform needs the reversal).
pub fn reversedStep(state: *const State, fn_op: u32, sum: u32, k: u32) u32 {
    return switch (fn_op) {
        12...15, 17, 21 => rev1758(sum, state.r[k]),
        else => sum,
    };
}

/// agu_xr's once-only modulo (566-568).
pub fn wrapOnce(state: *const State, sum: u32, k: u32) u32 {
    const m: u32 = state.r[k];
    if (sum & 0x8000 != 0) return (sum +% m) & 0xFFFF;
    return if (sum >= m) (sum -% m) & 0xFFFF else sum;
}

/// A<k> as the compare sees it: A0 is its own latch, not the bus an X address reads (1326, 2207).
fn aguX(state: *const State, k: u32) u32 {
    return (if (k == 0) state.a0_compared else state.readA(k)) & 0xFFFF;
}

/// The compare the A AGU makes beside aguXrEval's result, on A<k> and r, signed 16 bits (378, 1230, 1564): fns 0 to 21
/// result > 0 (16 tests the bit it shifts out), 22 r > 0, 25 to 27 r < 0, != 0, == 0, 28 to 31 r <, >=, !=, == A<k>.  23
/// and 24 are A<k> > r and A<k> <= r, unsigned, but r >= 0 and r <= 0 on A0 (1979, kits 632, 657, 687).
pub fn aguFlag(state: *const State, fn_op: u32, k: u32, r: u32) bool {
    const x = aguX(state, k);
    const rs = sx16(r & 0xFFFF);
    const xs = sx16(x);
    return switch (fn_op & 0x1F) {
        16 => x & 1 == 0,
        22 => rs > 0,
        23 => if (k == 0) rs >= 0 else x > r & 0xFFFF,
        24 => if (k == 0) rs <= 0 else x <= r & 0xFFFF,
        25 => rs < 0,
        26 => rs != 0,
        27 => rs == 0,
        28 => rs < xs,
        29 => rs >= xs,
        30 => rs != xs,
        31 => rs == xs,
        else => sx16(aguXrEval(fn_op, x, r) & 0xFFFF) > 0,
    };
}

/// The same compare where the bundle has a constant (1974; 375 with r 0, kit 632 with r and i): 21 is A<k> - i > 0, 25 i > 0,
/// and 26 to 31 A<k> >=, <, >, <=, !=, == i.
pub fn aguFlagImm(state: *const State, fn_op: u32, k: u32, r: u32, i: u32) bool {
    const x = aguX(state, k);
    const xs = sx16(x & 0xFFFF);
    const is = sx16(i & 0xFFFF);
    return switch (fn_op & 0x1F) {
        21 => sx16((x -% i) & 0xFFFF) > 0,
        25 => is > 0,
        26 => xs >= is,
        27 => xs < is,
        28 => xs > is,
        29 => xs <= is,
        30 => xs != is,
        31 => xs == is,
        else => aguFlag(state, fn_op, k, r),
    };
}

pub fn aguXrEval(fn_op: u32, x: u32, r: u32) u32 {
    const v: u32 = switch (fn_op & 0x1F) {
        16, 17, 21 => x,
        18 => r +% 1,
        19 => r -% 1,
        20 => 0 -% r,
        22, 23, 24, 25, 26, 27 => r,
        28, 29, 30, 31 => x -% r,
        else => switch ((fn_op & 0xF) % 6) {
            0 => x +% 1,
            1 => x -% 1,
            2 => x +% r,
            3 => x -% r,
            4 => 0 -% x,
            else => x,
        },
    };
    return v & 0xFFFF;
}

test "AGU10Q's fns 12 to 15 wrap y once by q (636, 2013, 2070)" {
    for ([_]struct { y: u32, q: u32, want: [4]u32 }{
        .{ .y = 0x3006, .q = 0x1060, .want = .{ 0x1FA6, 0xE05A, 0x1FA7, 0x1FA5 } },
        .{ .y = 0x1F, .q = 0x23F, .want = .{ 0x1F, 0x220, 0x20, 0x1E } },
        .{ .y = 0, .q = 0x1090, .want = .{ 0, 0, 1, 0x108F } },
        .{ .y = 0x108F, .q = 0x1090, .want = .{ 0x108F, 1, 0, 0x108E } },
        .{ .y = 0x1091, .q = 0x1090, .want = .{ 1, 0xFFFF, 2, 0 } },
        .{ .y = 0x23F, .q = 0x23F, .want = .{ 0, 0, 1, 0x23E } },
    }) |c| {
        for (c.want, 12..) |v, op| try testing.expectEqual(v, agu10qEval(@intCast(op), 0x1040, c.y, c.q));
    }
}

test "a second A write's fn 21 reverses the low R<k> bits, others do not (2003)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[3] = 5;
    try testing.expectEqual([3]u32{ 0x130, 0x121, 0x121 }, [3]u32{
        reversedStep(&state, 21, 0x121, 3), reversedStep(&state, 21, 0x121, 0), reversedStep(&state, 2, 0x121, 3),
    });
}

test "a compare on A0 behind a ptst takes 0, not the ptst's h[20:5] (2207, kit 786)" {
    var state = State{};
    defer state.deinit(std.testing.allocator);
    const executeBundle = @import("bundle.zig").executeBundle;
    try executeBundle(std.testing.allocator, &state, &.{0x5801016D});
    try executeBundle(std.testing.allocator, &state, &.{ 0x18DFB2B8, 0x06A834A2, 0x00000A00, 0x2CB01058 });
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @intCast(state.p[6])));
}
