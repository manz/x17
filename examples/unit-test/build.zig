const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const x17 = b.dependency("x17", .{ .target = target, .optimize = optimize });
    const mod = b.createModule(.{ .root_source_file = b.path("test.zig"), .target = target, .optimize = optimize });
    mod.addImport("asm", x17.module("asm"));
    mod.addImport("emu", x17.module("emu"));
    // x17's emulator needs the LLVM backend on x86_64.
    const tests = b.addTest(.{ .root_module = mod, .use_llvm = true });
    b.step("test", "Run mix.sm in the emulator").dependOn(&b.addRunArtifact(tests).step);
}
