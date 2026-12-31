//! The mux of the s slot, the same three bits on every unit that has the slot beside an ALU (2198, kit 807).

const std = @import("std");
const testing = std.testing;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16To24 = num_zig.sx16To24;

const Slot = @import("alu_slot.zig").Slot;
const other_zig = @import("alu_other.zig");

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// What a unit puts on the mux: `half` is 16 bits (an address sum, an immediate or a Y word), `word` the X or Y word read,
/// or the last one, and `imm` its immediate.
pub const Words = struct { half: u32, word: u32, imm: u32 };

/// 0 the ALU slot's flag negated, 1 `half` signed, 2 `half`, 3 `word` << 8, 4 its low 16 bits << 7 (884), 5 as it is, 6 `imm`, 7 the ALU slot's
/// other half.  `alu` is the slot's value where it was taken, which one on the stream must be: it is read once a bundle.
/// Null while the stream has too few bits.
pub fn sMux(state: *State, mux: u32, slot: Slot, alu: ?u32, w: Words) RunError!?u32 {
    return switch (@as(u3, @truncate(mux))) {
        0 => @intFromBool(!(try slot.anyFlag(state, alu) orelse return null)),
        1 => sx16To24(w.half),
        2 => w.half & 0xFFFF,
        3 => (w.word << 8) & M24,
        4 => (w.word & 0xFFFF) << 7,
        5 => w.word & M24,
        6 => w.imm & M24,
        7 => if (alu != null and slot.streams()) other_zig.besideStream(slot) else other_zig.otherHalf(slot, state),
    };
}

test "the s slot's mux (2198, kit 807)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const slot: Slot = .{ .code = 2, .m = 5, .n = 12, .s = .{ 0x18C4E7, 0xE90A37 }, .p = .{ true, true } };
    const w: Words = .{ .half = 0x8D05, .word = 0x0E0008, .imm = 0x1477 };
    for ([_]u32{ 1, 0xFF8D05, 0x8D05, 0x000800, 0x000400, 0x0E0008, 0x1477, 0x0012FB }, 0..) |want, mux| {
        try testing.expectEqual(@as(?u32, want), try sMux(&state, @intCast(mux), slot, null, w));
    }
}
