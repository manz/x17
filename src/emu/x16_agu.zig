//! 0x16 with a second slot word of class 011: an address-unit value into s and e, the 0x05 ALU, and a p.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10ImmEval = agu_zig.agu10ImmEval;

const alu_zig = @import("alu.zig");
const ALU05 = alu_zig.ALU05;
const alu05Eval = alu_zig.alu05Eval;
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const shl7 = num_zig.shl7;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const Write = struct { dest: u32, val: u32 };

/// 1895 (kits 657, 658; takes in 207, 895, 942): v is the address unit's value, x = e<{S2[2:0], S1[31]}>, y = R<h[30:27]>,
/// i = #h[26:11], the function S1[10:7].  Everything is read before the bundle writes.
///   S1[30:28] = 0: e<{S1[2:0], h[31]}> <- v; no s
///   S1[30:28] = 1: s<S2[6:3]> <- v, sign-extended, and e<{S1[2:0], h[31]}> <- v
///   S1[30:28] = 4, 5, 6: s<S2[6:3]> <- (Y:[x] << 7), Y:[x], i << 6, 16 bits each
///   s<S1[27:24]> <- the ALU (aluSlot); p<S2[10:7]> by v (flagOf)
pub fn execX16Agu(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest_s: u32 = (s2 >> 3) & 0xF;
    const dest_e: u32 = ((s1 & 7) << 1) | (h >> 31);
    const x: u32 = state.e[((s2 & 7) << 1) | (s1 >> 31)];
    const y: u32 = state.r[(h >> 27) & 0xF];
    const i: u32 = (h >> 11) & 0xFFFF;
    const mux: u32 = (s1 >> 28) & 7;
    if (mux == 0 and dest_s != 0) return RunError.UnknownForm;
    const v: u32 = switch (mux) {
        0 => try stepValue((s1 >> 7) & 0xF, x, y, i),
        1 => try agu10ImmEval((s1 >> 7) & 0xF, x, y, i),
        4 => shl7((state.getY(x) orelse 0) & 0xFFFF),
        5 => (state.getY(x) orelse 0) & 0xFFFF,
        6 => (i << 6) & 0xFFFF,
        // 488: 3 varies from run to run on silicon.
        else => return RunError.UnknownForm,
    };
    const alu = if ((s1 >> 24) & 0xF != 0) try aluSlot(state, bundle) else null;
    if (alu) |w| if (dest_s != 0 and dest_s == w.dest) return RunError.UnknownForm;
    if (dest_s != 0) state.s[dest_s] = if (mux == 1) sx16To24(v) else v;
    if (dest_e != 0 and mux <= 1) state.e[dest_e] = v;
    if (alu) |w| state.s[w.dest] = w.val;
    const flag_dest: u32 = (s2 >> 7) & 0xF;
    if (flag_dest != 0 and mux <= 1) if (flagOf(h, s1, v)) |f| {
        state.p[flag_dest] = f;
    };
}

/// AGU10 with the immediate, plus the functions measured beside no s: 2 gives 0, 8 the immediate, 11 y - i (895).
fn stepValue(fn_op: u32, x: u32, y: u32, i: u32) RunError!u32 {
    return switch (fn_op) {
        2 => 0,
        8 => i,
        11 => (y -% i) & 0xFFFF,
        6, 7, 10, 14 => try agu10ImmEval(fn_op, x, y, i),
        else => RunError.UnknownForm,
    };
}

/// 942, 1132, 1687, 1722: code h[10:5] = 0x0E with S1[23:20] = 10 sets p for v >= 0, with 9 it was clear for v > 0 (v < 0 is
/// INFERRED, and that both are v's sign).
fn flagOf(h: u32, s1: u32, v: u32) ?u8 {
    if ((h >> 5) & 0x3F != 0x0E) return null;
    return switch ((s1 >> 20) & 0xF) {
        9 => @intFromBool(sx16(v) < 0),
        10 => @intFromBool(sx16(v) >= 0),
        else => null,
    };
}

/// The 0x05 ALU's word in S1 (592): s<S1[27:24]> <- code h[10:5] of a = s<S1[19:16]>, b = s<S2[28:25]>, m = S1[13:11],
/// n = S1[23:20].  Code 0x20 with m 0 reads the stream's next n + 1 bits instead (1355, 1710, 1720, 1813).  Null while the
/// stream has too few.
fn aluSlot(state: *State, bundle: []const u32) RunError!?Write {
    const s1 = bundle[1];
    const dest: u32 = (s1 >> 24) & 0xF;
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    const m: u32 = (s1 >> 11) & 7;
    const n: u32 = (s1 >> 20) & 0xF;
    if (code == 0x20) {
        if (m != 0 or !state.stream_on) return .{ .dest = dest, .val = 0 };
        return .{ .dest = dest, .val = streamBits(state, n + 1) orelse return null };
    }
    const a = sx24(state.s[(s1 >> 16) & 0xF]);
    const b = sx24(state.s[(bundle[2] >> 25) & 0xF]);
    // 1895: m 7 lets p<S1[6:3]> decide code 0x33's shift: b >> n, else b.
    if (code == 0x33 and m == 7) {
        const shift: u5 = if (state.p[(s1 >> 3) & 0xF] != 0) @intCast(n) else 0;
        return .{ .dest = dest, .val = @as(u32, @bitCast(b >> shift)) & M24 };
    }
    // 1641, 1895: code 1's shifted sum saturates; that the negative side does too is INFERRED.
    if (code == 1 and m == 0 and n != 0) {
        const sum = (@as(i64, a) + b) << @as(u6, @intCast(n));
        const sat: i32 = @intCast(std.math.clamp(sum, -0x800000, 0x7FFFFF));
        return .{ .dest = dest, .val = @as(u32, @bitCast(sat)) & M24 };
    }
    // m 2 left the other operations as they are at m 0 (592).
    if (m == 2 and n == 0 and ALU05[code] != .add and ALU05[code] != .sub) return .{ .dest = dest, .val = alu05Eval(ALU05[code], a, b) };
    const word: u32 = (code << 5) | (n << 19) | (m << 23);
    return .{ .dest = dest, .val = (try aluWord(word, a, b)) orelse return RunError.UnknownForm };
}

test "0x16 class 011 (1895): one value goes to s and e, the ALU shifts" {
    const gpa = testing.allocator;
    for ([_]struct { w: [3]u32, p: u8 = 0, s: [2]u32, sv: u32, e: u32 = 0, ev: u32 = 0 }{
        .{ .w = .{ 0x489E7676, 0x04107D0F, 0x68002000 }, .p = 0, .s = .{ 4, 4 }, .sv = 0x423, .e = 14, .ev = 0x43D7 },
        .{ .w = .{ 0x489E7676, 0x04107D0F, 0x68002000 }, .p = 1, .s = .{ 4, 4 }, .sv = 0x211, .e = 14, .ev = 0x43D7 },
        .{ .w = .{ 0x4801F076, 0x11105500, 0x62002010 }, .s = .{ 1, 2 }, .sv = 0x91 },
        .{ .w = .{ 0x00000036, 0x96674000, 0x6C002039 }, .s = .{ 6, 7 }, .sv = 0x35180 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        for (1..16) |k| {
            state.s[k] = @intCast(0x100 * k + 0x23);
            state.r[k] = @intCast(0x3000 + k);
            state.e[k] = @intCast(0x1000 + 0x10 * k);
            state.p[k] = c.p;
        }
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(c.sv, state.s[c.s[0]]);
        if (c.e != 0) try testing.expectEqual(c.ev, state.e[c.e]);
        if (c.s[1] == 2) try testing.expectEqual(@as(u32, 0x3047), state.s[2]);
        if (c.s[1] == 7) try testing.expectEqual(@as(u32, 0x1030), state.s[7]);
    }
}
