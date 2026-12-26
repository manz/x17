//! Tests of mix.sm: assemble it, set its inputs, run it, read its result.
const std = @import("std");
const assembler = @import("asm");
const emu = @import("emu");
const testing = std.testing;
const gpa = testing.allocator;

/// mix.sm on two samples.
fn mix(state: *emu.State, a: u16, b: u16) !u32 {
    const program = switch (try assembler.assembleFile(gpa, @embedFile("mix.sm"))) {
        .ok => |syllables| syllables,
        .err => return error.Assemble,
    };
    defer gpa.free(program);
    try state.y_mem.put(gpa, 0x40, a);
    try state.y_mem.put(gpa, 0x41, b);
    _ = try emu.runFrom(gpa, state, program, 0, 1000);
    // Without this, a program that hangs the iPod could pass.
    try testing.expect(state.halted);
    return state.getX(0x100) orelse error.NothingStored;
}

test "adds two samples" {
    var state: emu.State = .{};
    defer state.deinit(gpa);
    try testing.expectEqual(0x0777, try mix(&state, 0x0234, 0x0543));
}

test "adds negative samples: 24 bits, two's complement" {
    var state: emu.State = .{};
    defer state.deinit(gpa);
    try testing.expectEqual(0xFFFFFE, try mix(&state, 0xFFFF, 0xFFFF));
}

test "reads no memory it was not given, and expects no register to start at 0" {
    var unset: emu.UnsetReads = .{};
    var state: emu.State = .{};
    defer state.deinit(gpa);
    state.poisonWith(1);
    state.unset_reads = &unset;
    try testing.expectEqual(0x0003, try mix(&state, 1, 2));
    try testing.expectEqual(0, unset.x + unset.y);
}
