//! The ALU slot of a head that is a class-05 word, steered by the predicate its unit names.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const aluRest = @import("alu_rest.zig").aluRest;

const flags_zig = @import("flags.zig");
const aluFlag = flags_zig.aluFlag;
const plog = flags_zig.plog;
const pReads = flags_zig.pReads;
const ptstRel = flags_zig.ptstRel;
const ptstValue = flags_zig.ptstValue;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx24 = num_zig.sx24;

const x00_zig = @import("x00.zig");
const cond646 = x00_zig.cond646;
const condAluOn = x00_zig.condAluOn;
const x01Xori = x00_zig.x01Xori;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;
const code22Streams = stream_zig.code22Streams;
const streamCode22 = stream_zig.streamCode22;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// Code of a and b under m and #: the steered codes on cond646[#] of p, 0x1C on # itself, the rest as the plain word.
pub fn slotAlu(code: u32, m: u32, n: u32, p: bool, s: [2]u32) RunError!u32 {
    return slotAluOn(code, m, n, cond646(n, p), s);
}

/// Whether a steered code adds: # names plog's function of the slot's two predicates, and it adds while that is false
/// (1966, kit 687 on 0x17).  cond646 is the same table with the first one set.
pub fn steers(n: u32, p: [2]bool) bool {
    return !plog(n, p[0], p[1]);
}

/// slotAlu with the condition known.
pub fn slotAluOn(code: u32, m: u32, n: u32, on: bool, s: [2]u32) RunError!u32 {
    const a = sx24(s[0]);
    const b = sx24(s[1]);
    if (code == 0x1C) return x01Xori(m, b, n);
    if (condAluOn(code, m, on, a, b)) |v| return v;
    // The condition is spent: what is left is the plain word.
    const spent = code == 0x10 or code == 0x11;
    const plain = aluWord(code << 5 | m << 23 | (if (spent) 0 else n << 19), a, b) catch |e| switch (e) {
        RunError.UnknownForm => null,
        else => return e,
    };
    return plain orelse (try aluRest(code, m, n, on, a, b)) orelse RunError.UnknownForm;
}

/// p<k> as a condition: p0 reads 1.
pub const pOn = pReads;

/// Code h[10:5] of a = s<h[14:11]> and b = s<h[29:26]>, m h[25:23], # h[22:19], steered by p<k>.
pub fn headAlu(state: *const State, h: u32, k: u32) RunError!u32 {
    return headAluB(state, h, h >> 26, k);
}

/// The same with b = s<b_reg>.
pub fn headAluB(state: *const State, h: u32, b_reg: u32, k: u32) RunError!u32 {
    const s = [2]u32{ state.s[(h >> 11) & 0xF], state.s[b_reg & 0xF] };
    return slotAlu((h >> 5) & 0x3F, (h >> 23) & 7, (h >> 19) & 0xF, pOn(state, k), s);
}

/// aluFlag on the difference wrapped to 24 bits, as kit 687's overflowing words read it on 0x16 and 0x17 (1964, 1965).
pub fn slotFlag(code: u32, m: u32, n: u32, s: [2]u32, p: [2]bool) ?bool {
    // 743: 0x0D's value is unsigned, and is not wrapped.
    if (code != 0x0D) if (ptstValue(code, m, sx24(s[0]), sx24(s[1]))) |v| return ptstRel(n, sx24(@as(u32, @bitCast(v)) & M24));
    return aluFlag(code, m, n, s, p);
}

/// s<k>, s0 reading 0 (fact 70).
pub fn sReg(state: *const State, k: u32) u32 {
    return if (k == 0) 0 else state.s[k];
}

/// 1986: works the stream once for a bundle whose slot is read more than once or has no destination, leaving the value
/// in wide_read.  False for a stream with too few bits.
pub fn takeStream(state: *State, k: Slot) RunError!bool {
    state.wide_read = if (k.streams(state)) try k.value(state) orelse return false else null;
    return true;
}

/// An ALU slot's fields: code, m and #, the two operands, and the predicates that steer it.
pub const Slot = struct {
    code: u32,
    m: u32,
    n: u32,
    s: [2]u32,
    p: [2]bool,

    /// A head that is a class-05 word: code h[10:5], m h[25:23], # h[22:19], a s<h[14:11]>, b s<h[29:26]>, steered by p<k>.
    pub fn ofHead(state: *const State, h: u32, k: u32) Slot {
        return .{
            .code = (h >> 5) & 0x3F,
            .m = (h >> 23) & 7,
            .n = (h >> 19) & 0xF,
            .s = .{ sReg(state, (h >> 11) & 0xF), sReg(state, (h >> 26) & 0xF) },
            .p = .{ true, pReads(state, k) },
        };
    }

    /// Whether the slot works the stream, which it does with or without a destination (1986).  Only a control register's
    /// write does with the stream off.
    pub fn streams(k: Slot, state: *const State) bool {
        if (k.code == 0x22 and code22Streams(k.m, k.n)) return state.stream_on or k.m == 2;
        return (k.code == 0x20 or k.code == 0x21) and state.stream_on;
    }

    /// 0x16's two head forms: ofHead with b = s<S2[28:25]>, steered by p<S1[8:5]>.
    pub fn ofHead16(state: *const State, bundle: []const u32) Slot {
        var k = ofHead(state, bundle[0], bundle[1] >> 5);
        k.s[1] = sReg(state, (bundle[2] >> 25) & 0xF);
        return k;
    }

    /// Code 0x20 takes the stream's next # + 1 bits, and under m 1 only while the steering predicate is clear; code 0x22
    /// reads it by a; code 0x21 takes the next a bits while # adds (steers), else 0 and no bit (2005: an escape's extra
    /// bits need it; the kits ran it with the stream off, where it gives 0); the rest is the ALU's.  null while the stream has too few bits.
    pub fn value(k: Slot, state: *State) RunError!?u32 {
        if (!k.streams(state)) return try slotAluOn(k.code, k.m, k.n, steers(k.n, k.p), k.s);
        if (k.code == 0x22) return streamCode22(state, k.m, k.n, k.s);
        if (k.code == 0x21) return if (steers(k.n, k.p)) streamCode22(state, 0, 1, k.s) else 0;
        if (k.m == 1 and k.p[1]) return 0;
        return streamBits(state, k.n + 1);
    }

    /// The slot's value where something takes it, or where it works the stream: that happens once a bundle whatever takes
    /// the result (1986).  The outer null is a stream with too few bits.
    pub fn once(k: Slot, state: *State, used: bool) RunError!??u32 {
        if (!used and !k.streams(state)) return @as(?u32, null);
        return try k.value(state) orelse return null;
    }

    /// The flag of the wrapped difference; class 111 reads the whole one (one overflowing word each).
    pub fn flag(k: Slot) ?bool {
        return slotFlag(k.code, k.m, k.n, k.s, k.p);
    }

    pub fn wholeFlag(k: Slot) ?bool {
        return aluFlag(k.code, k.m, k.n, k.s, k.p);
    }

    /// 0x18's flag: every code writes one (1953).  Code 0x20's is 1 when the bits it reads are 0.  `known` is the slot's
    /// value where it was taken already: the stream is read once.  null for a stream without bits.
    pub fn anyFlag(k: Slot, state: *State, known: ?u32) RunError!?bool {
        const a = k.s[0] & M24;
        if (k.code == 0x20) return (known orelse try k.value(state) orelse return null) == 0;
        // 1221: the and is not compared with 0 here while a is not 0 (three rows).  Not understood.
        if (k.code == 0x1D and k.m == 3 and k.n == 0 and a != 0) return true;
        if (k.flag()) |on| return on;
        // 2021 (kit 696): code 0x1F's is its logic being 0, seen under # 0.
        if (k.code == 0x1F and k.n == 0) return (known orelse try k.value(state) orelse return null) == 0;
        if (k.n != 0 or a != 0) return true;
        // 743, 776: the codes below 0x10 under # 0 on b alone.  Not understood: 1953 has them at 1.
        return switch (k.code) {
            0x02, 0x05, 0x08 => sx24(known orelse try k.value(state) orelse return null) >= 0,
            0x0C => sx24(known orelse try k.value(state) orelse return null) <= 0,
            else => true,
        };
    }

    /// Whether the code's value depends on the predicates.
    pub fn readsP(k: Slot) bool {
        return switch (k.code) {
            0x10...0x15, 0x21, 0x23...0x25 => true,
            0x20 => k.m == 1,
            else => false,
        };
    }
};

test "cond646 is plog with its first predicate set, negated (1966)" {
    for (0..16) |n| for ([_]bool{ false, true }) |p| {
        try testing.expectEqual(cond646(@intCast(n), p), steers(@intCast(n), .{ true, p }));
    };
}

/// The slot's flag, plog's second operand being p<k>.  Which field names the first is OPEN: of the functions that read
/// it none is measured, and they are refused.  null for the codes that make no flag.
pub fn headFlag(state: *const State, h: u32, k: u32) RunError!?bool {
    const code = (h >> 5) & 0x3F;
    const n = (h >> 19) & 0xF;
    if (code == 0x0E and n < 9 and n != 7) return RunError.UnknownForm;
    const s = [2]u32{ state.s[(h >> 11) & 0xF], state.s[(h >> 26) & 0xF] };
    // 2037 (kit 696): of the wrapped difference here too.
    return slotFlag(code, (h >> 23) & 7, n, s, .{ true, pReads(state, k) });
}

test "a steered head keeps a while its condition fails and adds while it holds (1942, kit 687)" {
    for ([_]struct { h: u32, k: u4, p: u8, v: u32 }{
        .{ .h = 0x05808C70, .k = 6, .p = 0, .v = 0x124 },
        .{ .h = 0x05808C70, .k = 6, .p = 1, .v = 0x123 },
        .{ .h = 0x1D022471, .k = 2, .p = 0, .v = 0x723 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |i| state.s[i] = 0x100 * @as(u32, @intCast(i)) + 0x23;
        state.p[c.k] = c.p;
        try testing.expectEqual(c.v, try headAlu(&state, c.h, c.k));
    }
}

test "code 0x21 takes a stream bits while # adds, else none (2005)" {
    for ([_]struct { p: u8, v: u32, at: usize }{ .{ .p = 0, .v = 0xA, .at = 4 }, .{ .p = 1, .v = 0, .at = 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try state.queueStream(testing.allocator, &.{ 0xA5, 0x5A });
        state.stream_on = true;
        const k = Slot{ .code = 0x21, .m = 0, .n = 3, .s = .{ 4, 0 }, .p = .{ true, c.p != 0 } };
        try testing.expectEqual(@as(?u32, c.v), try k.value(&state));
        try testing.expectEqual(c.at, state.stream_bit);
    }
}
