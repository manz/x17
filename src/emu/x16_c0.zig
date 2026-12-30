//! 0x16 with a second slot word of class 000: an X load, the 0x05 ALU, an A and a jump, each by its own field.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;

const slot_zig = @import("alu_slot.zig");
const Slot = slot_zig.Slot;
const sReg = slot_zig.sReg;
const pOn = slot_zig.pOn;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// 1962 (kits 657 to 688; takes in 91, 115, 217, 404, 431, 917, 1039, 1271, 1303, 1339, 1343, 1573).  Reads first.
///   s<S1[31:28]> <- X:[A<xi>], xi = S2[8:4] with S2[3], else the last one latched
///   s<h[24:21]> <- word (S1[14:12])
///   s<S1[11:8]> <- code h[30:25] of a = s<S1[7:4]>, b = s<S2[28:25]>, m S1[17:15], # S1[23:20], steered by p<S1[27:24]>
///   A<{S1[3:0], h[31]}> <- #h[20:5]
///   a jump to q + sx15(S2[23:9]) after two delay bundles, on p<S1[27:24]>, p0 reading 1
pub fn execX16C0(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if (s2 & 4 != 0) return RunError.UnknownForm;
    if ((s2 >> 3) & 1 == 1) state.x16_xi = (s2 >> 4) & 0x1F;
    const p_on = pOn(state, s1 >> 24);
    const load_dest = s1 >> 28;
    const load = if (load_dest != 0) try xWord(state) else 0;
    const word_dest = (h >> 21) & 0xF;
    const word_val = if (word_dest != 0) try word(state, h, s1) else 0;
    const alu_dest = (s1 >> 8) & 0xF;
    const slot: Slot = .{
        .code = (h >> 25) & 0x3F,
        .m = (s1 >> 15) & 7,
        .n = (s1 >> 20) & 0xF,
        .s = .{ sReg(state, (s1 >> 4) & 0xF), sReg(state, (s2 >> 25) & 0xF) },
        .p = .{ true, p_on },
    };
    const alu = try slot.once(state, alu_dest != 0) orelse return orelse 0;
    const a_dest = aDest(h, s1);
    const off = (s2 >> 9) & 0x7FFF;
    // 1573: a zero offset jumps to itself under a named p; under p0 it is no jump, nor with S1[18] set (2084, kits 719,
    // 720).  What S1[18] does to another offset is unmeasured.
    const named = (s1 >> 24) & 0xF != 0 and (s1 >> 25) & 3 != 3 and (s1 >> 18) & 1 == 0;
    if (p_on and (off != 0 or named)) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
    state.setS(load_dest, load);
    state.setS(word_dest, word_val);
    state.setS(alu_dest, alu);
    if (a_dest != 0) state.setA(a_dest, (h >> 5) & 0xFFFF);
}

fn xWord(state: *State) RunError!u32 {
    const xi = state.x16_xi orelse return state.xd & M24;
    return (state.readX(if (xi == 0) 0 else state.readA(xi)) orelse 0) & M24;
}

/// S1[14:12]: 1 and 7 0, 2 the last Y word, 3 the X word << 8, 4 the X word << 7, 5 the X word, 6 #h[20:5].  The X word is the
/// one loaded, or without a load the last one (2144, kit 719).
fn word(state: *State, h: u32, s1: u32) RunError!u32 {
    return switch ((s1 >> 12) & 7) {
        2 => state.yd,
        3 => (try xWord(state) << 8) & M24,
        4 => (try xWord(state) << 7) & M24,
        5 => try xWord(state),
        6 => (h >> 5) & 0xFFFF,
        1, 7 => 0,
        else => RunError.UnknownForm,
    };
}

test "class 000 loads, adds, writes an A and jumps by separate fields (1962, kits 687 and 688)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |i| state.s[i] = 0x100 * @as(u32, @intCast(i)) + 0x23;
    state.setA(2, 0x220);
    try state.putX(testing.allocator, 0x220, 0xE0002);
    try execX16C0(&state, &.{ 0x1E400016, 0x04005880, 0x05FFCE28 });
    try testing.expectEqual([2]u32{ 0xE0002, 0xA46 }, [2]u32{ state.s[2], state.s[8] });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[4] = 1;
    try execX16C0(&state, &.{ 0x1E400016, 0x04005880, 0x05FFCE28 });
    try testing.expectEqual(@as(?i32, -25), state.pending_jmp_offset);
}

test "class 000 with offset 0 jumps to itself unless S1[18] is set (2084, kits 719, 720)" {
    for ([_]u32{ 0x01005000, 0x01045000 }, [_]?i32{ 0, null }) |s1, want| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[1] = 1;
        try execX16C0(&state, &.{ 0x00200016, s1, 0x00000078 });
        try testing.expectEqual(want, state.pending_jmp_offset);
    }
}

test "class 000's X word and ALU value into one s are ORed (2084, kit 720)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(7, 0x270);
    try state.putX(testing.allocator, 0x270, 0xE0007);
    try @import("bundle.zig").executeBundle(testing.allocator, &state, &.{ 0x00200016, 0x01005100, 0x00000078 });
    try testing.expectEqual(@as(u32, 0xE0007), state.s[1]);
}

test "class 000's s word: 0, the X word << 7, and the last X word without a load (2144, kit 719)" {
    for ([_][3]u32{ .{ 0x01051B51, 0x16000038, 0 }, .{ 0x01054B51, 0x16000038, 0x180 }, .{ 0x01055B51, 0x16000030, 0xE0007 } }) |c| {
        var state = State{ .xd = 0xE0007 };
        defer state.deinit(testing.allocator);
        state.setA(3, 0x230);
        try state.putX(testing.allocator, 0x230, 0xE0003);
        try execX16C0(&state, &.{ 0xC6A08F36, c[0], c[1] });
        try testing.expectEqual(c[2], state.s[5]);
    }
}
