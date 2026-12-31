//! What a bundle sends s0 (2145, kits 736 and 744): a store from s0 right after it sees that word.  A bundle has up to four
//! ways into s; of those whose destination is s0 the store sees the first in this order: the s slot, the product's high
//! half, the ALU, the product's low half.  To learn its value the bundle runs on a copy of the machine with that
//! destination renamed to a register it leaves alone.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const slots_zig = @import("slots.zig");
const executeSlots = slots_zig.executeSlots;

const mac_zig = @import("mac.zig");

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const bits = num_zig.bits;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// A destination field: `width` bits of `word` from `lsb`, the rest of its four in the next word's low bits.
const Lane = struct {
    word: u3,
    lsb: u5,
    width: u3 = 4,
    /// The store never sees it: another way into s, always on s0, hides it.
    unseen: bool = false,

    fn dest(l: Lane, bundle: []const u32) u32 {
        const low = (bundle[l.word] >> l.lsb) & l.mask();
        return if (l.width == 4) low else low | (bundle[l.word + 1] << l.width) & 0xF;
    }

    fn rename(l: Lane, bundle: []u32, to: u32) void {
        bundle[l.word] |= (to & l.mask()) << l.lsb;
        if (l.width < 4) bundle[l.word + 1] |= to >> l.width;
    }

    fn mask(l: Lane) u32 {
        return (@as(u32, 1) << l.width) - 1;
    }
};

const head_s: Lane = .{ .word = 0, .lsb = 21 };
const load_s: Lane = .{ .word = 0, .lsb = 26 };

/// The lanes of a bundle in the store's order; empty where they are not known.
fn lanesOf(bundle: []const u32) []const Lane {
    const class = bundle[bundle.len - 1] >> 29;
    return switch (bundle[0] & 0x1F) {
        0x00, 0x01 => &.{ .{ .word = 6, .lsb = 12 }, .{ .word = 6, .lsb = 16 }, .{ .word = 6, .lsb = 4 }, .{ .word = 6, .lsb = 8 } },
        0x02, 0x04 => &.{ .{ .word = 4, .lsb = 3 }, .{ .word = 2, .lsb = 9 }, .{ .word = 4, .lsb = 30, .width = 2 }, .{ .word = 4, .lsb = 7 } },
        0x03 => &.{ .{ .word = 4, .lsb = 3 }, .{ .word = 2, .lsb = 9 }, .{ .word = 0, .lsb = 15 }, .{ .word = 4, .lsb = 7 } },
        0x07, 0x0A, 0x0B => &.{load_s},
        0x0F => if (class < 4) &.{head_s} else &.{},
        0x16 => if (class == 5) &.{ .{ .word = 1, .lsb = 9 }, .{ .word = 1, .lsb = 30, .width = 2 }, .{ .word = 0, .lsb = 15 } } else &.{},
        0x17 => switch (class) {
            0 => &.{ .{ .word = 2, .lsb = 10 }, .{ .word = 1, .lsb = 19 } },
            5 => &.{head_s},
            else => &.{},
        },
        0x18 => switch (class) {
            0 => &.{ head_s, .{ .word = 1, .lsb = 18, .unseen = true } },
            2 => &.{ head_s, .{ .word = 3, .lsb = 13 }, .{ .word = 1, .lsb = 8 }, .{ .word = 2, .lsb = 12 } },
            6 => &.{ head_s, .{ .word = 2, .lsb = 9 }, .{ .word = 1, .lsb = 8 }, .{ .word = 2, .lsb = 24 } },
            7 => &.{ head_s, .{ .word = 3, .lsb = 0 }, .{ .word = 1, .lsb = 8 }, .{ .word = 2, .lsb = 12 } }, // 2192
            else => &.{},
        },
        0x19 => if (class == 7) &.{ .{ .word = 2, .lsb = 10 }, .{ .word = 3, .lsb = 13 }, .{ .word = 2, .lsb = 28 }, .{ .word = 2, .lsb = 24 } } else &.{}, // 2192
        else => &.{},
    };
}

/// The word `bundle` sends s0, or null where x17 can't tell.  The machine is as the bundle finds it.
pub fn sentWord(gpa: std.mem.Allocator, state: *const State, bundle: []const u32) ?u32 {
    const lanes = lanesOf(bundle);
    if (lanes.len == 0) return null;
    var taken: u16 = 1;
    for (lanes) |l| taken |= @as(u16, 1) << @intCast(l.dest(bundle));
    for (lanes) |l| {
        if (l.dest(bundle) != 0) continue;
        if (l.unseen) return 0;
        if (bundle[0] & 0x1F == 0x0F and bundle[0] >> 29 == 1 and (bundle.len == 1 or bundle[1] & 1 == 0)) return null; // st.y's is not known
        var words: [8]u32 = undefined;
        @memcpy(words[0..bundle.len], bundle);
        const spare = @ctz(~taken);
        l.rename(&words, spare);
        return ranAlone(gpa, state, words[0..bundle.len], spare);
    }
    return restingWord(state, bundle);
}

/// With no lane on s0, 0x18 class 010 leaves the Y word its w1[28] read (one word), the others 0.
fn restingWord(state: *const State, bundle: []const u32) u32 {
    if (bundle[0] & 0x1F != 0x18 or bundle[3] >> 29 != 2) return 0;
    const reads = bits(bundle[1], 28, 28) == 1 and bits(bundle[2], 11, 11) == 0;
    return if (reads) (state.getY(state.e[bits(bundle[3], 28, 25)]) orelse 0) & M24 else 0;
}

/// s<k> after `words` alone; its stores do not land.
fn ranAlone(gpa: std.mem.Allocator, state: *const State, words: []const u32, k: u32) ?u32 {
    var copy = state.*;
    copy.dry = true;
    copy.read_log = null;
    copy.unset_reads = null;
    copy.on_sat = null;
    copy.wrote = .{ .on = true };
    executeSlots(gpa, &copy, words) catch return null;
    if (copy.stream_starved) return null;
    // A slot that writes nothing sends 0.
    return if ((copy.wrote.s >> @intCast(k)) & 1 == 1) copy.s[k] else 0;
}

/// Whether the bundle starting with these words may read s0's bus: where it says no, the word sent is not worked out.
pub inline fn readsBus(w: *const [6]u32) bool {
    return storesS0(w) or addsS0(w);
}

/// 2192: whether the bundle's multiply adds s0.
fn addsS0(w: *const [6]u32) bool {
    const c = (w[2] & 1) << 3 | w[1] >> 29;
    return switch (w[0] & 0x1F) {
        0x02 => mac_zig.addsS0(w[1] >> 11, c, 0),
        0x03 => mac_zig.addsS0(w[1] >> 11, c, bits(w[5], 12, 9)),
        0x16 => switch (w[2] >> 29) {
            1 => mac_zig.addsS0(bits(w[0], 29, 26) | w[0] >> 30 << 4 | (w[1] & 1) << 6, bits(w[1], 25, 22), 0),
            6 => mac_zig.addsS0(w[2] >> 14, c, bits(w[1], 27, 24)),
            else => false,
        },
        0x18 => switch (w[3] >> 29) {
            4 => mac_zig.addsS0(w[1] >> 11, bits(w[1], 31, 28), bits(w[2], 3, 0)),
            6 => mac_zig.addsS0(bits(w[3], 24, 18), c, bits(w[3], 13, 10)),
            7 => mac_zig.addsS0(bits(w[3], 10, 4), bits(w[1], 31, 28), bits(w[2], 3, 0)),
            else => false,
        },
        else => false,
    };
}

/// Whether the bundle starting with these words may store from s0.
pub inline fn storesS0(w: *const [6]u32) bool {
    const h = w[0];
    return switch (h & 0x1F) {
        0x00 => bits(w[2], 13, 10) == 0 and bits(w[5], 2, 1) == 3,
        0x01 => bits(w[4], 16, 13) == 0 and bits(w[5], 13, 12) == 3,
        0x03 => bits(w[5], 12, 9) == 0 and w[5] & 0x202000 == 0x202000,
        0x04 => bits(w[5], 12, 9) == 0 and w[5] & 0x2002000 == 0x2002000,
        0x02 => bits(w[5], 13, 12) == 3 or (w[2] & 1 == 0 and w[1] >> 29 == 0 and bits(w[5], 10, 9) == 3),
        0x08 => bits(h, 25, 22) == 0,
        0x0A => bits(h, 19, 16) == 0,
        0x10 => bits(w[1], 15, 12) == 0 or bits(w[1], 24, 21) == 0,
        0x11 => h >> 30 == 3 and w[1] & 0xF == 0,
        0x12 => bits(w[1], 7, 4) == 0 and w[1] & 0x500 == 0x500,
        0x15 => bits(w[1], 24, 21) == 0 and bits(w[1], 16, 15) == 3,
        0x16 => w[2] & 0xF == 0 and w[2] >> 29 == 7,
        0x17 => switch (w[2] >> 29) {
            3 => bits(w[2], 12, 11) == 3 and w[2] & 1 == 0 and w[1] >> 29 == 0,
            7 => w[2] & 0x1F == 0x18 and w[1] >> 31 == 0,
            else => false,
        },
        0x18 => switch (w[3] >> 29) {
            0 => w[2] & 0x80010080 == 0x00010080 and w[3] & 7 == 0,
            1 => bits(h, 25, 22) == 0 and bits(w[1], 19, 19) == 1 and bits(w[2], 11, 11) == 1,
            4 => w[2] & 0x60000F == 0x600000,
            else => false,
        },
        0x19 => w[2] & 0xF == 0 or bits(w[3], 6, 3) == 0 or (w[2] & 1 == 0 and w[1] >> 29 == 0),
        else => false,
    };
}

fn sent(state: *const State, words: []const u32) ?u32 {
    return sentWord(testing.allocator, state, words);
}

test "a store from s0 sees the first lane on s0: s slot, high half, ALU, low half (2145, kit 744)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x400000;
    state.s[3] = 0x000123;
    // 0x02: s3 * s2, both halves and the ALU slot on s0, then the high half to s1, then the ALU slot to s4 too.
    const high = [_]u32{ 0x00000002, 0x0000A000, 0x00000046, 0, 0x00000808, 0 };
    var ws = high;
    try testing.expectEqual(0x92, sent(&state, &ws));
    ws[2] |= 1 << 9;
    try testing.expectEqual(0, sent(&state, &ws));
    ws[5] |= 1;
    try testing.expectEqual(0x800000, sent(&state, &ws));
    ws[4] |= 5 << 7;
    try testing.expectEqual(0, sent(&state, &ws));
}

test "asking what a bundle sends s0 leaves the machine alone (2145)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1070;
    try state.putY(testing.allocator, 0x1070, 0x1234);
    try testing.expectEqual(0x1234, sent(&state, &.{0x4340022A}));
    try testing.expectEqual(0x1070, state.e[1]);
    try testing.expectEqual(0, state.yd);
    try executeBundle(testing.allocator, &state, &.{0x4340022A});
    try testing.expectEqual(0x1234, state.yd);
}
