const std = @import("std");
const version = @import("build.zig.zon").version;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const clap_dep = b.dependency("clap", .{
        .target = target,
        .optimize = optimize,
    });
    const clap_mod = clap_dep.module("clap");

    // isa, asm, emu and host are public modules: a dependent package runs the assembler and
    // the emulator from its own tests (b.dependency("x17", ...).module("asm")).
    const isa_mod = b.addModule("isa", .{
        .root_source_file = b.path("src/isa.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = b.option(bool, "strip", "Strip debug info from the x17 binary"),
    });
    exe_mod.addImport("isa", isa_mod);

    const asm_mod = b.addModule("asm", .{
        .root_source_file = b.path("src/asm.zig"),
        .target = target,
        .optimize = optimize,
    });
    asm_mod.addImport("isa", isa_mod);
    exe_mod.addImport("asm", asm_mod);

    // Zig 0.17's self-hosted x86_64 backend miscompiles parts of the emulator (Linux debug
    // segfaults through a bad State pointer), so the exe and the test binaries that run it
    // build with LLVM.  The rest keep the default backend, far quicker to compile.
    // -Dllvm=true puts every artifact on LLVM.
    const all_llvm = b.option(bool, "llvm", "Build every artifact with LLVM") orelse false;
    const use_llvm: ?bool = if (all_llvm) true else null;
    const needs_llvm: ?bool = true;
    const exe = b.addExecutable(.{
        .name = "x17",
        .root_module = exe_mod,
        .use_llvm = needs_llvm,
    });
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.step.dependOn(b.getInstallStep());
    b.step("run", "Run x17").dependOn(&run.step);

    const emu_mod = b.addModule("emu", .{
        .root_source_file = b.path("src/emu.zig"),
        .target = target,
        .optimize = optimize,
    });
    emu_mod.addImport("isa", isa_mod);
    emu_mod.addImport("asm", asm_mod);

    const image_mod = b.addModule("image", .{
        .root_source_file = b.path("src/image.zig"),
        .target = target,
        .optimize = optimize,
    });
    image_mod.addImport("asm", asm_mod);

    const host_mod = b.addModule("host", .{
        .root_source_file = b.path("src/host.zig"),
        .target = target,
        .optimize = optimize,
    });
    host_mod.addImport("emu", emu_mod);
    host_mod.addImport("asm", asm_mod);

    // In-process playback (play.play) for dependents testing images under the host model.
    const play_mod = b.addModule("play", .{
        .root_source_file = b.path("src/play.zig"),
        .target = target,
        .optimize = optimize,
    });
    for ([_][]const u8{ "isa", "asm", "emu", "image", "host" }, [_]*std.Build.Module{ isa_mod, asm_mod, emu_mod, image_mod, host_mod }) |name, m|
        play_mod.addImport(name, m);

    exe_mod.addImport("clap", clap_mod);
    exe_mod.addOptions("options", versionOptions(b));
    exe_mod.addImport("image", image_mod);
    exe_mod.addImport("emu", emu_mod);
    exe_mod.addImport("host", host_mod);

    // Zig runs only the tests of a binary's root module.  Each public module is a root of its
    // own; the CLI root (main.zig) gathers dispatch, disasm, doc, fmt and the test-only suites.
    const test_step = b.step("test", "Run unit tests");
    for ([_]*std.Build.Module{ isa_mod, asm_mod, image_mod }) |m|
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m, .use_llvm = use_llvm })).step);
    for ([_]*std.Build.Module{ emu_mod, host_mod }) |m|
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m, .use_llvm = needs_llvm })).step);

    const cli_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    for ([_][]const u8{ "clap", "isa", "asm", "emu", "image", "host" }, [_]*std.Build.Module{ clap_mod, isa_mod, asm_mod, emu_mod, image_mod, host_mod }) |name, m|
        cli_mod.addImport(name, m);
    cli_mod.addOptions("options", versionOptions(b));
    for ([_][]const u8{ "docs/sm1/handbook.md", "README.md", "ARCHITECTURE.md", "ASSEMBLY.md", "PROBES.md", "docs/sm1/reference.md" }) |doc|
        cli_mod.addAnonymousImport(std.fs.path.basename(doc), .{ .root_source_file = b.path(doc) });
    // -Dtest-filter=<name>: run only the CLI-root tests whose name contains it (mutation checks).
    const test_filter = b.option([]const u8, "test-filter", "run only CLI-root tests matching this");
    const cli_filters: []const []const u8 = if (test_filter) |f| b.dupeStrings(&.{f}) else &.{};
    const cli_t = b.addTest(.{ .root_module = cli_mod, .filters = cli_filters, .use_llvm = needs_llvm });
    const cli_run = b.addRunArtifact(cli_t);
    // X17_COMPAT_PROG names an external program the compat test reads; rerun rather than cache.
    if (b.graph.environ_map.get("X17_COMPAT_PROG") != null or b.graph.environ_map.get("X17_COMPAT_IMAGE") != null)
        cli_run.has_side_effects = true;
    test_step.dependOn(&cli_run.step);

    // Comments and test names give a rule by its word and fact, never by a decoder's address.
    const names = b.addSystemCommand(&.{"sh"});
    names.addFileArg(b.path("probes/check_names.sh"));
    names.has_side_effects = true;
    test_step.dependOn(&names.step);
    b.step("test-lib", "Only the CLI-root tests (pair with -Dtest-filter)").dependOn(&cli_run.step);

    // The emulator as a device: include/x17.h, libx17.a (zig build lib) and its tests, one of them in C.
    const device_mod = b.addModule("device", .{ .root_source_file = b.path("src/device.zig"), .target = target, .optimize = optimize });
    device_mod.addImport("asm", asm_mod);
    device_mod.addImport("emu", emu_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = device_mod, .use_llvm = needs_llvm })).step);
    const c_mod = b.createModule(.{ .root_source_file = b.path("src/capi.zig"), .target = target, .optimize = optimize, .link_libc = true, .pic = true });
    c_mod.addImport("device", device_mod);
    const c_lib = b.addLibrary(.{ .name = "x17", .root_module = c_mod, .linkage = .static, .use_llvm = needs_llvm });
    c_lib.bundle_compiler_rt = true;
    c_lib.installHeader(b.path("include/x17.h"), "x17.h");
    b.step("lib", "Build libx17.a and x17.h for a machine emulator").dependOn(&b.addInstallArtifact(c_lib, .{}).step);
    const c_test_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    c_test_mod.addCSourceFile(.{ .file = b.path("src/capi_test.c"), .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" } });
    c_test_mod.linkLibrary(c_lib);
    test_step.dependOn(&b.addRunArtifact(b.addExecutable(.{ .name = "capi-test", .root_module = c_test_mod, .use_llvm = needs_llvm })).step);

    // examples/device.c, on the program x17 assembles from examples/device.sm.
    const assemble = b.addRunArtifact(exe);
    assemble.addArgs(&.{ "asm", "--format", "c" });
    assemble.addFileArg(b.path("examples/device.sm"));
    const generated = b.addWriteFiles();
    _ = generated.addCopyFile(assemble.captureStdOut(.{}), "program.h");
    const example_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    example_mod.addCSourceFile(.{ .file = b.path("examples/device.c"), .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" } });
    example_mod.addIncludePath(generated.getDirectory());
    example_mod.linkLibrary(c_lib);
    const example_run = b.addRunArtifact(b.addExecutable(.{ .name = "example-device", .root_module = example_mod, .use_llvm = needs_llvm }));
    // examples/unit-test's own tests; its build.zig is for a copy of the folder.
    const unit_mod = b.createModule(.{ .root_source_file = b.path("examples/unit-test/test.zig"), .target = target, .optimize = optimize });
    unit_mod.addImport("asm", asm_mod);
    unit_mod.addImport("emu", emu_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_mod, .use_llvm = needs_llvm })).step);

    b.step("example-device", "Run examples/device.c, x17 as a device in C").dependOn(&example_run.step);
    test_step.dependOn(&example_run.step);

    // zig build regress-device: the same set played through the device's registers and SRAM.
    const dev_play = b.createModule(.{ .root_source_file = b.path("src/device_play.zig"), .target = target, .optimize = optimize });
    for ([_][]const u8{ "asm", "image", "host", "device" }, [_]*std.Build.Module{ asm_mod, image_mod, host_mod, device_mod }) |name, m|
        dev_play.addImport(name, m);
    const dev_cmd = b.addSystemCommand(&.{"zsh"});
    dev_cmd.addFileArg(b.path("regress/run.sh"));
    dev_cmd.addArtifactArg(b.addExecutable(.{ .name = "device-play", .root_module = dev_play, .use_llvm = needs_llvm }));
    dev_cmd.has_side_effects = true;
    b.step("regress-device", "Run the decoder regression set through the device (use -Doptimize=ReleaseFast)").dependOn(&dev_cmd.step);

    // zig build regress: plays the decoder regression set (regress/: packets, configure args,
    // the decoders' images and the MD5 of each case's PCM) on its own ReleaseFast x17, whatever
    // -Doptimize says (a Debug x17 takes about 12 times as long, same output).
    // -Dregress-images=DIR plays other builds of the same decoders.
    const regress = b.step("regress", "Run the decoder regression set on a ReleaseFast x17");
    const cmd = b.addSystemCommand(&.{"zsh"});
    cmd.addFileArg(b.path("regress/run.sh"));
    cmd.addArtifactArg(x17Exe(b, target, .ReleaseFast));
    if (b.option([]const u8, "regress-images", "Decoder images the regression plays (default regress/images)")) |dir| cmd.addArg(dir);
    cmd.has_side_effects = true;
    regress.dependOn(&cmd.step);
}

/// The version in build.zig.zon, for `x17 --version`.
fn versionOptions(b: *std.Build) *std.Build.Step.Options {
    const options = b.addOptions();
    options.addOption([]const u8, "version", version);
    return options;
}

/// x17 built on its own module graph at `optimize`, for the regress step.
fn x17Exe(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Step.Compile {
    const mod = struct {
        fn at(bb: *std.Build, path: []const u8, t: std.Build.ResolvedTarget, o: std.builtin.OptimizeMode) *std.Build.Module {
            return bb.createModule(.{ .root_source_file = bb.path(path), .target = t, .optimize = o });
        }
    }.at;
    const isa = mod(b, "src/isa.zig", target, optimize);
    const asm_m = mod(b, "src/asm.zig", target, optimize);
    asm_m.addImport("isa", isa);
    const emu = mod(b, "src/emu.zig", target, optimize);
    emu.addImport("isa", isa);
    emu.addImport("asm", asm_m);
    const image = mod(b, "src/image.zig", target, optimize);
    image.addImport("asm", asm_m);
    const host = mod(b, "src/host.zig", target, optimize);
    host.addImport("emu", emu);
    host.addImport("asm", asm_m);
    const main = b.createModule(.{ .root_source_file = b.path("src/main.zig"), .target = target, .optimize = optimize, .link_libc = true });
    const clap = b.dependency("clap", .{ .target = target, .optimize = optimize }).module("clap");
    for ([_][]const u8{ "clap", "isa", "asm", "emu", "image", "host" }, [_]*std.Build.Module{ clap, isa, asm_m, emu, image, host }) |name, m|
        main.addImport(name, m);
    main.addOptions("options", versionOptions(b));
    return b.addExecutable(.{ .name = "x17", .root_module = main, .use_llvm = true });
}
