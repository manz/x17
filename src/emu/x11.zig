//! Low5 0x11.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;

const Slot = @import("alu_slot.zig").Slot;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;

const M24 = @import("num.zig").M24;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

pub fn execAlu11(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    // 1959 (kit 687, two words with one second): class 101 loads s<S1[29:26]> <- X:[A<{S1[2:0], h[31:30]}>] in the AGU's
    // place, and class 100 with it (2034, kit 696).  Its other fields were 0.
    if (s1 >> 30 == 0b10) {
        if (s1 & 0x03FFFFF0 != 0) return RunError.UnknownForm;
        const loaded = (state.readX(state.readA((s1 & 7) << 2 | head >> 30)) orelse 0) & M24;
        if (!try headSlot(state, head, s1)) return;
        state.s[(s1 >> 26) & 0xF] = loaded;
        return;
    }
    const store_at = state.e[(s1 >> 21) & 0xF];
    const store_val = state.s[s1 & 0xF] & M24;
    if (!try headSlot(state, head, s1)) return;
    // 1993: h[31:30] = 11 stores s<S[3:0]> at Y:[e<S[24:21]>], both as the bundle found them.
    if (head >> 30 == 3) state.putY(gpa, store_at, try yData(state, s1 & 0xF, store_val)) catch return RunError.OutOfMemory;

    // AGU half.  dest_R == 0 AND dest_e == 0 means noop.
    const agu_dest_r: u32 = (s1 >> 25) & 0xF;
    const agu_dest_e: u32 = (s1 >> 9) & 0xF;
    if (agu_dest_r != 0 or agu_dest_e != 0) {
        const fn_op: u32 = (s1 >> 17) & 0xF;
        const x_idx: u32 = (s1 >> 21) & 0xF;
        const y_idx: u32 = (s1 >> 13) & 0xF;
        const x_val: u32 = if (x_idx == 0) 0 else state.e[x_idx];
        const y_val: u32 = if (y_idx == 0) 0 else state.r[y_idx];
        const v = try agu10Eval(fn_op, x_val, y_val);
        if (agu_dest_r != 0) state.r[agu_dest_r] = v;
        if (agu_dest_e != 0) state.e[agu_dest_e] = v;
    }
}

/// The ALU half, steered by p<S1[7:4]> (1959, kits 592 to 687; 1733's p2 was a row of it).  False while it waits for the
/// stream.
fn headSlot(state: *State, head: u32, s1: u32) RunError!bool {
    const dest: u32 = (head >> 15) & 0xF;
    const slot = Slot.ofHead(state, head, s1 >> 4);
    if (dest == 0 and !slot.streams()) return true;
    const v = try slot.value(state) orelse return false;
    if (dest != 0) state.s[dest] = v;
    return true;
}

/// jr2 (fact 302, 303, 617): the head is a 0x05 ALU word (head[31:30] inert) and the
/// bundle jumps unconditionally to q + sx15(w1[18:4]) after two delay slots; w1[20:19]
/// inert.  2011: w1[4], the odd bit, INFERRED from words whose targets then start an instruction.
pub fn execJr2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try execAlu(gpa, state, bundle[0]);
    state.pending_jmp_offset = @as(i32, @bitCast(((bundle[1] >> 4) & 0x7FFF) << 17)) >> 17;
}

test "jr2's offset has an odd bit, w1[4] (2011)" {
    for ([_]struct { w: [2]u32, off: i32 }{
        .{ .w = .{ 0x1402F1D1, 0x802F09F0 }, .off = -0xF61 },
        .{ .w = .{ 0x00018411, 0x802EFD20 }, .off = -0x102E },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try execJr2(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.off, state.pending_jmp_offset.?);
    }
}
