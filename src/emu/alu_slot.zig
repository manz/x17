//! The ALU slot of a head that is a class-05 word, steered by the predicate its unit names.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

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
    return (try aluWord(code << 5 | m << 23 | (if (spent) 0 else n << 19), a, b)) orelse RunError.UnknownForm;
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
    if (ptstValue(code, m, sx24(s[0]), sx24(s[1]))) |v| return ptstRel(n, sx24(@as(u32, @bitCast(v)) & M24));
    return aluFlag(code, m, n, s, p);
}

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
    return aluFlag(code, (h >> 23) & 7, n, s, .{ true, pReads(state, k) });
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
