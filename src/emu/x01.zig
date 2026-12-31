//! 0x01's address units (1870, kits 650, 651): what the seven-word bundle writes to e, R, A and p beside its s slots.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10IEval = agu_zig.agu10IEval;
const agu3Eval = agu_zig.agu3Eval;
const aguFlagImm = agu_zig.aguFlagImm;
const aguaEval = agu_zig.aguaEval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const sx16 = num_zig.sx16;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

const x00_zig = @import("x00.zig");
const dValue = x00_zig.dValue;
const setsP = x00_zig.setsP;
const x01Table = x00_zig.x01Table;

/// The units' values, read before the bundle's writes.  x = A<w3[9:5]>, i = {w5[0], w4[31:17]}, fn = w2[31:27].
pub const X01Units = struct {
    /// Row w1[10:7] over e<w4[8:5]>, R<h[30:27]> and #h[26:11].
    ten: RunError!u32,
    /// x19's A slot: agu3 of x and i; its register operand is INFERRED to be R<h[30:27]>.
    three: u32,
    /// The count of e<w4[4:1]> with w5[11], else ten; fn 15 adds half the R to it (2143, kit 650), 14 gives half the R + # (2145).
    count: RunError!u32,

    pub fn of(state: *const State, bundle: []const u32) X01Units {
        const h = bundle[0];
        const w4 = bundle[4];
        const fn_e = (bundle[1] >> 7) & 0xF;
        const imm = (h >> 11) & 0xFFFF;
        const ten = switch (fn_e) {
            // 320, 969: AGU10's with w5[11] clear too, not 234's table.
            0, 8, 10, 11, 14 => agu10IEval(fn_e, state.e[(w4 >> 5) & 0xF], state.r[(h >> 27) & 0xF], imm),
            else => x01Table(state, h, w4, bundle[5], fn_e, imm),
        };
        const q = state.counterE((w4 >> 1) & 0xF);
        const y = state.r[(h >> 27) & 0xF];
        const counted: u32 = switch (fn_e) {
            // 2145, 2152 (kit 746): the immediate on top.
            12, 14 => (agu_zig.countStep(fn_e, q, y, 0) +% imm) & 0xFFFF,
            13 => ((ten catch 0) +% imm) & 0xFFFF,
            15 => agu_zig.countStep(15, q, y, 0),
            else => (q -% 1) & 0xFFFF,
        };
        return .{
            .ten = ten,
            .three = agu3Eval(bundle[2] >> 27, xOf(state, bundle), state.r[(h >> 27) & 0xF], if ((bundle[5] >> 8) & 1 == 1) immOf(bundle) else 0), // 2145
            .count = if ((bundle[5] >> 11) & 1 == 1) counted else ten,
        };
    }

    /// R<{w4[0], w3[31:29]}> by w5[22:21]: D, ten, three, or ten and three on one bus.
    pub fn rValue(u: X01Units, state: *State, bundle: []const u32) RunError!u32 {
        return switch ((bundle[5] >> 21) & 3) {
            0 => dValue(state, bundle),
            1 => u.ten,
            2 => u.three,
            else => (try u.ten) | u.three,
        };
    }
};

/// 2082 (kits 707, 717): x19's sum with R<h[30:27]> in it: 2 is x + R + i, 3 x - R + i, 10 i - x.  16 is (x >> 1) + i
/// here, for an even x.
fn aguaOfThree(fn_a: u32, x: u32, y: u32, i: u32) ?u32 {
    return switch (fn_a) {
        16 => ((x >> 1) +% i) & 0xFFFF,
        2, 8, 14, 3, 9, 15, 10, 18, 19, 20, 22, 23, 24 => (agu3Eval(fn_a, x, y, i) +% i) & 0xFFFF,
        else => aguaEval(fn_a, x, i),
    };
}

fn xOf(state: *const State, bundle: []const u32) u32 {
    return state.readA((bundle[3] >> 5) & 0x1F);
}

fn immOf(bundle: []const u32) u32 {
    return (bundle[5] & 1) << 15 | bundle[4] >> 17;
}

/// The writes:
///   e<{w1[2:0], h[31]}> <- D with w5[4], else ten; e<w4[12:9]> <- the count
///   A<w3[24:20]> <- D with w5[5], else three
///   A<w3[19:15]> <- x19's A AGU of x and i, plus its R (2082), with w5[8], else three + A<w3[14:10]> (INFERRED from 0x00's)
///   p<w2[17:14]> <- by w5[31:30]: 0 as 0x00's, 1 the count's flag, 3 x against i; 2 is OPEN, no write
pub const X01Beside = struct {
    e: u32,
    count: u32,
    a: u32,
    a2: u32,
    p: ?bool,

    pub fn of(state: *const State, bundle: []const u32, units: X01Units) RunError!X01Beside {
        const w3 = bundle[3];
        const w5 = bundle[5];
        const fn_a = bundle[2] >> 27;
        const x = xOf(state, bundle);
        const i = immOf(bundle);
        const e_dest = eDest(bundle);
        const on_e = (w5 >> 4) & 1 == 1;
        const on_a = (w5 >> 5) & 1 == 1;
        return .{
            .e = try sentTo(e_dest, if (on_e) dValue(state, bundle) else units.ten),
            .count = try sentTo((bundle[4] >> 9) & 0xF, units.count),
            .a = if ((w3 >> 20) & 0x1F != 0 and on_a) try dValue(state, bundle) else units.three,
            .a2 = if ((w3 >> 15) & 0x1F == 0)
                0
            else if ((w5 >> 8) & 1 == 1)
                aguaOfThree(fn_a, x, state.r[(bundle[0] >> 27) & 0xF], i) orelse return RunError.UnknownForm
            else
                (units.three +% state.readA((w3 >> 10) & 0x1F)) & 0xFFFF,
            .p = if ((bundle[2] >> 14) & 0xF == 0) null else switch (w5 >> 30) {
                0 => setsP(state, bundle),
                1 => if ((w5 >> 11) & 1 == 1)
                    agu_zig.countFlag((bundle[1] >> 7) & 0xF, state.r[(bundle[0] >> 27) & 0xF], try units.count)
                else
                    sx16(try units.count) > 0,
                2 => (try dValue(state, bundle)) & 1 == 0, // as 0x00's, 0 alone measured (kit 775)
                3 => aguFlagImm(state, fn_a, (bundle[3] >> 5) & 0x1F, state.r[(bundle[0] >> 27) & 0xF], i),
                else => null,
            },
        };
    }

    fn eDest(bundle: []const u32) u32 {
        return (bundle[1] & 7) << 1 | bundle[0] >> 31;
    }

    pub fn write(b: X01Beside, state: *State, bundle: []const u32) void {
        const w3 = bundle[3];
        const e_dest = eDest(bundle);
        const count_dest = (bundle[4] >> 9) & 0xF;
        state.setE(e_dest, b.e);
        state.setE(count_dest, b.count);
        if ((w3 >> 15) & 0x1F != 0) state.setA((w3 >> 15) & 0x1F, b.a2);
        if ((w3 >> 20) & 0x1F != 0) state.setA((w3 >> 20) & 0x1F, b.a);
        if (b.p) |v| state.p[(bundle[2] >> 14) & 0xF] = @intFromBool(v);
    }
};

test "0x01 counts, sums and compares beside its s slots (fact 1870)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[6] = 0x1060;
    state.r[5] = 0x3005;
    state.setA(7, 0x270);
    state.s[8] = 0x823;
    state.s[11] = 0xB23;
    try executeBundle(gpa, &state, &.{ 0x28001001, 0x0000A580, 0x2800C000, 0xA00100E0, 0x00FE0C0C, 0x40200900, 0xB8080000 });
    try testing.expectEqual(@as(u32, 0x105F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x3003), state.r[5]);
    try testing.expectEqual(@as(u32, 0x2EF), state.readA(2));
    try testing.expectEqual(@as(u32, 1), state.s[8]);
    try testing.expectEqual(@as(u8, 1), state.p[3]);
    // w5[22:21] = 11 puts both on the bus.
    state.r[5] = 0x3005;
    try executeBundle(gpa, &state, &.{ 0x28001001, 0x0000A580, 0x2800C000, 0xA00100E0, 0x00FE0C0C, 0x40600900, 0xB8080000 });
    try testing.expectEqual(@as(u32, 0x3273), state.r[5]);
}

test "0x01's A slot takes the ALU's result: A9 <- s2 & 3 (1926, kit 657)" {
    for ([_][2]u32{ .{ 0x223, 3 }, .{ 0x111, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[2] = c[0];
        try executeBundle(testing.allocator, &state, &.{ 0x30001B81, 0x00000587, 0x280000C8, 0x00918060, 0x2F520000, 0x1C000920, 0x00000000 });
        try testing.expectEqual(c[1], state.readA(9));
    }
}

test "0x01's second A sum adds the R too (2082, kits 707, 717)" {
    for ([_][2]u32{ .{ 2, 0x383E }, .{ 0, 0x839 }, .{ 3, 0xD832 }, .{ 23, 0xD832 }, .{ 10, 0x2F8 }, .{ 16, 0x6E8 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(10, 0x2A0);
        state.r[6] = 0x3006;
        const word = [_]u32{ 0x30000001, 0x299EA032, c[0] << 27, 0xC0038143, 0x0B300080, 0x02200910, 0x96000000 };
        try executeBundle(testing.allocator, &state, &word);
        try testing.expectEqual(c[1], state.readA(7));
    }
}
