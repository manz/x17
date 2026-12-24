//! Word-exact rules of the short windows' filters and band loops.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const alu05Eval = @import("alu.zig").alu05Eval;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;
const sx16To24 = num_zig.sx16To24;
const wordsEq = num_zig.wordsEq;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

/// True when a rule has run the whole bundle.
pub fn shortWindows(state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    // 1831 (INFERRED from 1818's head): 00018411 802efd20 reads 1 stream bit into s3 too, beside its jump
    // back to a3ee60b2 36780000.
    if (state.stream_on and wordsEq(bundle, &.{ 0x00018411, 0x802EFD20 }))
        late.put(.flag_1831, streamBits(state, 1) orelse return true);
    if (band1837(state, bundle)) |b| {
        if (b.whole) {
            b.apply(state);
            return true;
        }
        late.put(.band_1837, b);
    }
    return false;
}

/// 1837 (kits 625, 627, 628): a run of words, the words with no generic form or whose generic form misses a
/// write. `whole` ones do nothing else; the others add to their generic form.
pub const Band1837 = struct {
    whole: bool = false,
    s: ?[2]u32 = null,
    e: ?[2]u32 = null,
    r: ?[2]u32 = null,
    a: ?[2]u32 = null,
    p: ?[2]u32 = null,
    jump: ?i32 = null,

    pub fn apply(b: Band1837, state: *State) void {
        if (b.s) |w| state.s[w[0]] = w[1] & M24;
        if (b.e) |w| state.e[w[0]] = w[1] & 0xFFFF;
        if (b.r) |w| state.r[w[0]] = w[1] & 0xFFFF;
        if (b.a) |w| state.setA(w[0], w[1] & 0xFFFF);
        if (b.p) |w| state.p[w[0]] = @intCast(w[1]);
        if (b.jump) |off| state.pending_jmp_offset = off;
    }
};

fn negated1920(state: *const State, bundle: []const u32) u32 {
    const flip = (state.p[2] != 0) != (state.p[(bundle[1] >> 5) & 0xF] != 0);
    return if (flip) (0 -% state.s[2]) & M24 else state.s[2] & M24;
}

fn band1837(state: *State, bundle: []const u32) ?Band1837 {
    const x3 = struct {
        fn at(st: *State, a: u32) u32 {
            return (st.readX(st.readA(a)) orelse 0) & M24;
        }
    }.at;
    if (wordsEq(bundle, &.{ 0x070201D7, 0x00B02500, 0xC2200000 })) return .{ .s = .{ 4, 0 -% state.s[1] }, .a = .{ 2, state.readA(1) +% state.readA(5) +% state.r[12] } };
    if (wordsEq(bundle, &.{ 0xB8000018, 0x00998004, 0xB00000C8, 0x60000000 }) or wordsEq(bundle, &.{ 0xB8000018, 0x00998004, 0x500000C8, 0x60000000 })) return .{ .whole = true, .a = .{ 9, state.s[2] & 3 }, .jump = if (state.p[bundle[2] >> 28] != 0) 0x26 else null };
    if (wordsEq(bundle, &.{ 0x04000017, 0x20CEA500, 0xC0204801 })) return .{ .a = .{ 3, state.readA(1) +% state.readA(5) +% state.r[3] } };
    if (wordsEq(bundle, &.{ 0x4400A1D5, 0xA1600502 })) return .{ .s = .{ 10, x3(state, 9) } };
    // s10 <- s10 >> s4, rounded, as the loop behind it shifts the rest; e<{S1[2:0], h[31]}> <- #h[20:5].
    if (wordsEq(bundle, &.{ 0x0E007FF6, 0x15000007, 0x94000044 }) or wordsEq(bundle, &.{ 0x8E007FF6, 0x15000003, 0x94000044 }))
        return .{ .whole = true, .s = .{ 10, alu05Eval(.asrrs, sx24(state.s[4]), sx24(state.s[10])) }, .e = .{ (bundle[1] & 7) << 1 | bundle[0] >> 31, 0x3FF } };
    if (wordsEq(bundle, &.{ 0x290520F5, 0xB60F7000 }) or wordsEq(bundle, &.{ 0x290520F5, 0xAA0F7000 })) {
        const n = (state.e[14] -% 1) & 0xFFFF;
        return .{ .e = .{ 14, n }, .p = .{ (bundle[1] >> 25) & 0xF, @intFromBool(sx16(n) > 0) } };
    }
    if (wordsEq(bundle, &.{ 0x1C027930, 0xE01C40BF })) return .{ .whole = true, .s = .{ 7, state.s[4] +% state.s[7] }, .e = .{ 14, 0x13C9 } };
    if (wordsEq(bundle, &.{ 0x00827937, 0x40060000, 0x8E000EEA }))
        return .{ .whole = true, .s = .{ 4, sx16To24(state.e[14] -% state.r[9]) }, .e = .{ 14, 0x13C9 } };
    // 1920 (kit 675): s2 <- -s2 where p2 and p<S1[8:5]> differ.  Which field names p2 is open.
    if (wordsEq(bundle, &.{ 0x01110236, 0x1E9C20A0, 0xA5800500 }) or wordsEq(bundle, &.{ 0x01110236, 0x1E9C2020, 0xA5800500 }))
        return .{ .s = .{ 2, negated1920(state, bundle) }, .e = .{ 10, state.e[12] -% state.r[7] } };
    if (wordsEq(bundle, &.{ 0x01110236, 0x00002020, 0xA4000400 })) return .{ .s = .{ 2, negated1920(state, bundle) } };
    if (wordsEq(bundle, &.{ 0x8C000017, 0x7802A021, 0xC00A5280 }) or wordsEq(bundle, &.{ 0x8C000017, 0x7802A011, 0xC00A5280 })) {
        const n = (state.e[10] -% 1) & 0xFFFF;
        const a3 = state.readA(3);
        return .{ .whole = true, .s = .{ 4, x3(state, 3) }, .e = .{ 10, n }, .a = .{ 3, a3 +% 1 }, .p = .{ (bundle[1] >> 4) & 0xF, @intFromBool(sx16(n) > 0) } };
    }
    return null;
}

test "01110236 .. negates s2 where p2 and p<S1[8:5]> differ (1920, kit 675)" {
    for ([_][3]u32{ .{ 0, 0, 0x5000 }, .{ 1, 0, 0xFFB000 }, .{ 0, 1, 0xFFB000 }, .{ 1, 1, 0x5000 } }) |c| {
        for ([_]struct { k: u4, w: [3]u32 }{
            .{ .k = 5, .w = .{ 0x01110236, 0x1E9C20A0, 0xA5800500 } },
            .{ .k = 1, .w = .{ 0x01110236, 0x1E9C2020, 0xA5800500 } },
            .{ .k = 1, .w = .{ 0x01110236, 0x00002020, 0xA4000400 } },
        }) |r| {
            var state = State{};
            defer state.deinit(testing.allocator);
            state.s[2] = 0x5000;
            state.p[2] = @intCast(c[0]);
            state.p[r.k] = @intCast(c[1]);
            try executeBundle(testing.allocator, &state, &r.w);
            try testing.expectEqual(c[2], state.s[2]);
        }
    }
}

test "00a01176 18242000 a3452100 sets p2 where s1 and s2 differ (1920, kit 675)" {
    for ([_][3]u32{ .{ 14, 14, 0 }, .{ 15, 14, 1 }, .{ 13, 14, 1 }, .{ 14, 15, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.s[2] = c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x00A01176, 0x18242000, 0xA3452100 });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[2]);
    }
}

test "0x16's code 7 is the rounding shift, left for a negative count (1917, kit 675)" {
    for ([_][3]u32{ .{ 0x123456, 4, 0x012345 }, .{ 0xFECF98, 4, 0xFFECFA }, .{ 0x001234, 0xFFFFFC, 0x012340 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[10] = c[0];
        state.s[4] = c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x0E007FF6, 0x15000007, 0x94000044 });
        try testing.expectEqual(c[2], state.s[10]);
    }
}
