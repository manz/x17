//! What a Y store writes when its data field names s0 (2106, kit 735).

const std = @import("std");
const testing = std.testing;

const isa = @import("isa");
const executeBundle = @import("bundle.zig").executeBundle;
const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const After = enum { latch, zero, open };

/// The word a Y store with source s<src> writes, `v` being s<src> as the bundle found it.  s0 is the X latch << 8, the last
/// X word read, even in an earlier run; or 0 right after a bundle that loads an s or stores X.  Any other bundle before it
/// is unmeasured and refused.  Measured on the one-syllable store, 0x17 classes 011 and 111 and 0x16 class 111; INFERRED
/// on the other units.
pub fn yData(state: *const State, src: u32, v: u32) RunError!u32 {
    if (src != 0) return v;
    return switch (after(state.words_last)) {
        .latch => (state.xd_pre & 0xFFFF) << 8,
        .zero => 0,
        .open => RunError.UnknownForm,
    };
}

fn after(w: [3]u32) After {
    const top = w[0] >> 29;
    switch (w[0] & 0x1F) {
        // lda and lde
        0x06 => return if (top == 2 or top == 3) .latch else .open,
        // the one-syllable Y store
        0x08 => return if (top == 2 and (w[0] >> 9) & 3 == 3) .latch else .open,
        // class 000's load slot and class 110's
        0x17 => return if ((w[2] >> 29 == 0 or w[2] >> 29 == 6) and (w[2] >> 10) & 0xF != 0) .zero else .open,
        // x18.mpy
        0x18 => return if (w[0] == 0x18 and w[1] == 0) .zero else .open,
        else => {},
    }
    const form = isa.classify(w[0]) orelse return .open;
    if (std.mem.eql(u8, form.name, "alu")) return .latch;
    for ([_][]const u8{ "ldy", "ldi", "stx" }) |n| if (std.mem.eql(u8, form.name, n)) return .zero;
    return .open;
}

fn stored(before: []const u32, nops: usize) !?u32 {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.xd = 0xE0004;
    state.e[7] = 0x1070;
    state.setA(5, 0x250);
    try state.putX(testing.allocator, 0x250, 0xE0005);
    if (before.len != 0) try executeBundle(testing.allocator, &state, before);
    for (0..nops) |_| try executeBundle(testing.allocator, &state, &.{0x40000005});
    try executeBundle(testing.allocator, &state, &.{0x400006E8});
    return state.getY(0x1070);
}

test "a Y store from s0 writes the last X word read << 8, or 0 right after a load (2106, kit 735)" {
    const load_x = [_]u32{ 0x00000017, 0xA002A000, 0xC0006400 };
    try testing.expectEqual(0x400, try stored(&.{}, 0));
    try testing.expectEqual(0x400, try stored(&.{0x4C049025}, 0)); // alu
    try testing.expectEqual(0x400, try stored(&.{0x600468A6}, 0)); // lde
    try testing.expectEqual(0x400, try stored(&.{0x41068AC6}, 0)); // lda
    try testing.expectEqual(0, try stored(&load_x, 0));
    try testing.expectEqual(0x500, try stored(&load_x, 1));
    try testing.expectEqual(0, try stored(&.{ 0x00000018, 0x00000000, 0x09000042, 0xC1500001 }, 0));
}

test "a Y store from s0 right after an unmeasured bundle is refused (2106)" {
    try testing.expectError(error.UnknownForm, stored(&.{ 0x600029D7, 0x28036500, 0x6000F804 }, 0));
}
