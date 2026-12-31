//! The emulator's source files: classify reads their fact blocks, the source checks their text.
const std = @import("std");

pub const File = struct { path: []const u8, text: []const u8 };

pub const files = [_]File{
    .{ .path = "src/emu.zig", .text = @embedFile("emu.zig") },
    .{ .path = "src/emu/alu_flag.zig", .text = @embedFile("emu/alu_flag.zig") },
    .{ .path = "src/emu/alu_other.zig", .text = @embedFile("emu/alu_other.zig") },
    .{ .path = "src/emu/s_mux.zig", .text = @embedFile("emu/s_mux.zig") },
    .{ .path = "src/emu/alu_slot.zig", .text = @embedFile("emu/alu_slot.zig") },
    .{ .path = "src/emu/flags.zig", .text = @embedFile("emu/flags.zig") },
    .{ .path = "src/emu/mac.zig", .text = @embedFile("emu/mac.zig") },
    .{ .path = "src/emu/x16_agu.zig", .text = @embedFile("emu/x16_agu.zig") },
    .{ .path = "src/emu/x16_c0.zig", .text = @embedFile("emu/x16_c0.zig") },
    .{ .path = "src/emu/x16_c7.zig", .text = @embedFile("emu/x16_c7.zig") },
    .{ .path = "src/emu/x17_slots.zig", .text = @embedFile("emu/x17_slots.zig") },
    .{ .path = "src/emu/x19_loop.zig", .text = @embedFile("emu/x19_loop.zig") },
    .{ .path = "src/emu/mem.zig", .text = @embedFile("emu/mem.zig") },
    .{ .path = "src/emu/state.zig", .text = @embedFile("emu/state.zig") },
    .{ .path = "src/emu/x00_sum.zig", .text = @embedFile("emu/x00_sum.zig") },
    .{ .path = "src/emu/x0f.zig", .text = @embedFile("emu/x0f.zig") },
    .{ .path = "src/emu/bundle.zig", .text = @embedFile("emu/bundle.zig") },
    .{ .path = "src/emu/num.zig", .text = @embedFile("emu/num.zig") },
    .{ .path = "src/emu/noise.zig", .text = @embedFile("emu/noise.zig") },
    .{ .path = "src/emu/rows_test.zig", .text = @embedFile("emu/rows_test.zig") },
    .{ .path = "src/emu/rules.zig", .text = @embedFile("emu/rules.zig") },
    .{ .path = "src/emu/rules_short.zig", .text = @embedFile("emu/rules_short.zig") },
    .{ .path = "src/emu/rules_block.zig", .text = @embedFile("emu/rules_block.zig") },
    .{ .path = "src/emu/rules_words.zig", .text = @embedFile("emu/rules_words.zig") },
    .{ .path = "src/emu/rules_band.zig", .text = @embedFile("emu/rules_band.zig") },
    .{ .path = "src/emu/rules_beside.zig", .text = @embedFile("emu/rules_beside.zig") },
    .{ .path = "src/emu/slots.zig", .text = @embedFile("emu/slots.zig") },
    .{ .path = "src/emu/slots_x10.zig", .text = @embedFile("emu/slots_x10.zig") },
    .{ .path = "src/emu/slots_x00.zig", .text = @embedFile("emu/slots_x00.zig") },
    .{ .path = "src/emu/slots_head.zig", .text = @embedFile("emu/slots_head.zig") },
    .{ .path = "src/emu/slots_x16.zig", .text = @embedFile("emu/slots_x16.zig") },
    .{ .path = "src/emu/late.zig", .text = @embedFile("emu/late.zig") },
    .{ .path = "src/emu/x14.zig", .text = @embedFile("emu/x14.zig") },
    .{ .path = "src/emu/x02.zig", .text = @embedFile("emu/x02.zig") },
    .{ .path = "src/emu/x18.zig", .text = @embedFile("emu/x18.zig") },
    .{ .path = "src/emu/x03.zig", .text = @embedFile("emu/x03.zig") },
    .{ .path = "src/emu/x04.zig", .text = @embedFile("emu/x04.zig") },
    .{ .path = "src/emu/x00.zig", .text = @embedFile("emu/x00.zig") },
    .{ .path = "src/emu/x01.zig", .text = @embedFile("emu/x01.zig") },
    .{ .path = "src/emu/x10.zig", .text = @embedFile("emu/x10.zig") },
    .{ .path = "src/emu/x12.zig", .text = @embedFile("emu/x12.zig") },
    .{ .path = "src/emu/scalar.zig", .text = @embedFile("emu/scalar.zig") },
    .{ .path = "src/emu/x13.zig", .text = @embedFile("emu/x13.zig") },
    .{ .path = "src/emu/alu.zig", .text = @embedFile("emu/alu.zig") },
    .{ .path = "src/emu/x15.zig", .text = @embedFile("emu/x15.zig") },
    .{ .path = "src/emu/x16.zig", .text = @embedFile("emu/x16.zig") },
    .{ .path = "src/emu/agu.zig", .text = @embedFile("emu/agu.zig") },
    .{ .path = "src/emu/x11.zig", .text = @embedFile("emu/x11.zig") },
    .{ .path = "src/emu/x19.zig", .text = @embedFile("emu/x19.zig") },
    .{ .path = "src/emu/x19_units.zig", .text = @embedFile("emu/x19_units.zig") },
    .{ .path = "src/emu/s0_lanes.zig", .text = @embedFile("emu/s0_lanes.zig") },
    .{ .path = "src/emu/y_store.zig", .text = @embedFile("emu/y_store.zig") },
    .{ .path = "src/emu/leftover.zig", .text = @embedFile("emu/leftover.zig") },
    .{ .path = "src/emu/stream.zig", .text = @embedFile("emu/stream.zig") },
    .{ .path = "src/emu/x17.zig", .text = @embedFile("emu/x17.zig") },
    .{ .path = "src/emu/transform.zig", .text = @embedFile("emu/transform.zig") },
    .{ .path = "src/emu/run.zig", .text = @embedFile("emu/run.zig") },
    .{ .path = "src/emu/blocks.zig", .text = @embedFile("emu/blocks.zig") },
    .{ .path = "src/emu/a0_bus.zig", .text = @embedFile("emu/a0_bus.zig") },
    .{ .path = "src/emu/x0e.zig", .text = @embedFile("emu/x0e.zig") },
};

test "every file emu.zig imports is listed" {
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, files[0].text, '\n');
    while (lines.next()) |line| {
        const at = std.mem.indexOf(u8, line, "    _ = @import(\"") orelse continue;
        const name = line[at + "    _ = @import(\"".len .. std.mem.lastIndexOfScalar(u8, line, '"').?];
        n += 1;
        for (files) |f| {
            if (std.mem.eql(u8, f.path["src/".len..], name)) break;
        } else return error.FileNotListed;
    }
    try std.testing.expectEqual(files.len - 1, n);
}
