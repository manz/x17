//! The ALU slot of a head that is a class-05 word, steered by the predicate its unit names.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const flags_zig = @import("flags.zig");
const aluFlag = flags_zig.aluFlag;
const pReads = flags_zig.pReads;

const num_zig = @import("num.zig");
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
    const a = sx24(s[0]);
    const b = sx24(s[1]);
    if (code == 0x1C) return x01Xori(m, b, n);
    if (condAluOn(code, m, cond646(n, p), a, b)) |v| return v;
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
