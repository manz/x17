//! x17 CLI dispatcher.  Follows the shiro pattern: a Verb tree, each verb
//! parses its own flags with zig-clap, and `run(gpa, args, out)` walks the
//! tree and calls the matched handler.

const std = @import("std");
const clap = @import("clap");
const options = @import("options");
const isa = @import("isa");
const asm_mod = @import("asm");
const emu = @import("emu");
const image_mod = @import("image");
const disasm = @import("disasm.zig");
const fmt_mod = @import("fmt.zig");
const doc = @import("doc.zig");
const play_mod = @import("play.zig");
const export_mod = @import("export.zig");
const check_mod = @import("check.zig");
const classify = @import("classify.zig");
const host_mod = @import("host");

const Writer = std.Io.Writer;
const Handler = *const fn (gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) anyerror!void;

pub const Verb = struct {
    name: []const u8,
    help: []const u8,
    run: ?Handler = null,
    sub: ?[]const Verb = null,
};

// ---------------------------------------------------------------------------
// Verb tree
// ---------------------------------------------------------------------------

pub const top = [_]Verb{
    .{ .name = "asm", .help = "assemble a .sm file; prints hex syllables", .run = &cmdAsm },
    .{ .name = "image", .help = "assemble passes + host data into an x17 image (+ debug sidecar)", .run = &cmdImage },
    .{ .name = "run", .help = "assemble + execute a .sm file; prints s/Y state", .run = &cmdRun },
    .{ .name = "replay", .help = "run a kit's replay-list .bin from q0 to its halt; print its Y result halfwords", .run = &cmdReplay },
    .{ .name = "map", .help = "print the descriptor table an image, a source or a mode runs under, as map lines", .run = &cmdMap },
    .{ .name = "patch", .help = "copy an x17 image with a halt + 2 nops at a decoder q", .run = &cmdPatch },
    .{ .name = "export", .help = "x17 images, one per mode, as a host's run-list blob (MODE=IMAGE...)", .run = &cmdExport },
    .{ .name = "play", .help = "run an x17 image over a packet file through the host model; writes PCM", .run = &cmdPlay },
    .{ .name = "fmt", .help = "format .sm files in place (--check: report only)", .run = &cmdFmt },
    .{ .name = "check", .help = "replay measured frames (JSON lines) through the emulator; report agreement", .run = &cmdCheck },
    .{ .name = "disasm", .help = "decode syllables (hex arg or .bin file) to .sm", .run = &cmdDisasm },
    .{ .name = "forms", .help = "list known forms", .run = &cmdForms },
    .{ .name = "doc", .help = "print the SM1 instruction reference (--check <file>: diff only)", .run = &cmdDoc },
};

// ---------------------------------------------------------------------------
// Dispatcher
// ---------------------------------------------------------------------------

pub fn run(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    if (args.len == 0) return printHelp(&top, "x17", out);
    if (std.mem.eql(u8, args[0], "--version")) return out.print("x17 {s}\n", .{options.version});
    return dispatchInto(gpa, &top, args, "x17", out);
}

fn dispatchInto(
    gpa: std.mem.Allocator,
    verbs: []const Verb,
    args: []const []const u8,
    path: []const u8,
    out: *Writer,
) !void {
    const head = args[0];
    if (std.mem.eql(u8, head, "-h") or std.mem.eql(u8, head, "--help")) {
        return printHelp(verbs, path, out);
    }
    for (verbs) |v| {
        if (!std.mem.eql(u8, v.name, head)) continue;
        if (v.sub) |sub| {
            if (args.len == 1) return printHelp(sub, v.name, out);
            return dispatchInto(gpa, sub, args[1..], v.name, out);
        }
        if (v.run) |h| return h(gpa, args[1..], out);
        return error.NoHandler;
    }
    try out.print("x17: unknown verb '{s}'\n", .{head});
    try printHelp(verbs, path, out);
    return error.UnknownVerb;
}

fn printHelp(verbs: []const Verb, path: []const u8, out: *Writer) !void {
    try out.print("usage: {s} <verb> [args]\n\nverbs:\n", .{path});
    for (verbs) |v| {
        const marker: []const u8 = if (v.sub != null) "+" else " ";
        try out.print("  {s} {s:<8}  {s}\n", .{ marker, v.name, v.help });
    }
}

// ---------------------------------------------------------------------------
// clap plumbing
// ---------------------------------------------------------------------------

pub const SliceIter = struct {
    items: []const []const u8 = &.{},
    idx: usize = 0,
    pub fn next(self: *@This()) ?[]const u8 {
        if (self.idx >= self.items.len) return null;
        defer self.idx += 1;
        return self.items[self.idx];
    }
};

fn parseVerb(
    comptime params: []const clap.Param(clap.Help),
    gpa: std.mem.Allocator,
    args: []const []const u8,
    verb_name: []const u8,
    out: *Writer,
    iter: *SliceIter,
) !clap.ResultEx(clap.Help, params, clap.parsers.default) {
    // play's 37 flags pass clap's default comptime budget.
    @setEvalBranchQuota(4000);
    iter.* = .{ .items = args };
    var diag = clap.Diagnostic{};
    const parsed = clap.parseEx(
        clap.Help,
        params,
        clap.parsers.default,
        iter,
        .{ .diagnostic = &diag, .allocator = gpa },
    ) catch |err| {
        try out.print("{s}: ", .{verb_name});
        diag.report(out, err) catch {};
        try out.print("\ntry `{s} --help`\n", .{verb_name});
        return err;
    };
    return parsed;
}

// ---------------------------------------------------------------------------
// Verb: asm
// ---------------------------------------------------------------------------

fn readSource(gpa: std.mem.Allocator, path: []const u8) ![]u8 {
    return readFileMax(gpa, path, 1 * 1024 * 1024);
}

fn readFileMax(gpa: std.mem.Allocator, path: []const u8, max: usize) ![]u8 {
    const path_z = try gpa.allocSentinel(u8, path.len, 0);
    defer gpa.free(path_z);
    @memcpy(path_z[0..path.len], path);
    const fd = std.c.open(path_z, @bitCast(@as(i32, 0)), @as(std.c.mode_t, 0));
    if (fd < 0) return error.FileNotFound;
    defer _ = std.c.close(fd);
    var list: std.ArrayList(u8) = .empty;
    errdefer list.deinit(gpa);
    var buf: [4096]u8 = undefined;
    while (true) {
        const n = std.c.read(fd, &buf, buf.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        try list.appendSlice(gpa, buf[0..@intCast(n)]);
        if (list.items.len > max) return error.FileTooLarge;
    }
    return try list.toOwnedSlice(gpa);
}

fn renderFileError(fe: asm_mod.FileError, path: []const u8, out: *Writer) !void {
    var buf: [1024]u8 = undefined;
    const file = if (fe.file.len > 0) fe.file.get() else path;
    const n = asm_mod.renderDiagAt(&buf, file, fe.line, fe.lineText(), fe.diag);
    try out.writeAll(buf[0..n]);
    if (fe.call_line > 0) {
        try out.print("   = note: in macro '{s}', called at {s}:{d}\n", .{ fe.call_name.get(), fe.call_file.get(), fe.call_line });
    }
}

/// `.map` lines silicon takes but that overwrite each other or the program (fact 1191).
fn printMapWarnings(prog: *const asm_mod.Program, path: []const u8, out: *Writer) !void {
    for (prog.map_warnings) |w| try out.print("{s}:{d}: warning: {s}\n   = hint: {s}\n", .{ path, w.line, w.msg, w.hint });
}

fn loadInclude(ctx: ?*anyopaque, gpa: std.mem.Allocator, path: []const u8) anyerror!?[]u8 {
    _ = ctx;
    return readSource(gpa, path) catch |e| switch (e) {
        error.FileNotFound => null,
        else => e,
    };
}

fn assemblePath(gpa: std.mem.Allocator, src: []const u8, path: []const u8) !asm_mod.FileResult {
    return asm_mod.assembleFileWith(gpa, src, .{ .path = path, .loader = .{ .load = loadInclude } });
}

const asm_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 asm`
    \\-f, --format <str>       output format: hex (default), c, bin
    \\<str>                    source file path (.sm)
    \\
);

fn cmdAsm(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&asm_params, gpa, args, "asm", out, &iter);
    defer parsed.deinit();

    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 asm [--format hex|c|bin] <file.sm>\n");
        return;
    }
    if (parsed.positionals[0] == null) {
        try out.writeAll("asm: missing <file.sm>\n");
        return error.MissingFile;
    }
    const path = parsed.positionals[0].?;
    const format: []const u8 = parsed.args.format orelse "hex";

    const src = readSource(gpa, path) catch |e| {
        try out.print("asm: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
        return e;
    };
    defer gpa.free(src);

    const result = try assemblePath(gpa, src, path);
    const words = switch (result) {
        .ok => |w| w,
        .err => |fe| {
            try renderFileError(fe, path, out);
            return error.AssemblyFailed;
        },
    };
    defer gpa.free(words);

    if (std.mem.eql(u8, format, "hex")) {
        for (words) |w| try out.print("{x:0>8}\n", .{w});
    } else if (std.mem.eql(u8, format, "c")) {
        try out.writeAll("static const uint32_t program[] = {\n");
        for (words) |w| try out.print("    0x{x:0>8},\n", .{w});
        try out.writeAll("};\n");
    } else if (std.mem.eql(u8, format, "bin")) {
        for (words) |w| {
            var le: [4]u8 = undefined;
            std.mem.writeInt(u32, &le, w, .little);
            try out.writeAll(&le);
        }
    } else {
        try out.print("asm: unknown --format '{s}' (hex|c|bin)\n", .{format});
        return error.BadFormat;
    }
}

// ---------------------------------------------------------------------------
// Verb: image
// ---------------------------------------------------------------------------

const image_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 image`
    \\-o, --out <str>          image path (required)
    \\-g, --debug <str>        debug sidecar path (JSON)
    \\<str>                    source file path (.sm)
    \\
);

fn cmdImage(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&image_params, gpa, args, "image", out, &iter);
    defer parsed.deinit();
    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 image -o <out.x17i> [-g <out.json>] <file.sm>\n");
        return;
    }
    const path = parsed.positionals[0] orelse {
        try out.writeAll("image: missing <file.sm>\n");
        return error.MissingFile;
    };
    const out_path = parsed.args.out orelse {
        try out.writeAll("image: missing -o <out.x17i>\n");
        return error.MissingFile;
    };
    const src = readSource(gpa, path) catch |e| {
        try out.print("image: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
        return e;
    };
    defer gpa.free(src);
    var prog = switch (try asm_mod.assembleProgram(gpa, src, .{ .path = path, .loader = .{ .load = loadInclude } })) {
        .ok => |p| p,
        .err => |fe| {
            try renderFileError(fe, path, out);
            return error.AssemblyFailed;
        },
    };
    defer prog.deinit();
    try printMapWarnings(&prog, path, out);
    const bytes = try image_mod.write(gpa, &prog);
    defer gpa.free(bytes);
    try writeFile(gpa, out_path, bytes);
    if (parsed.args.debug) |dbg_path| {
        const j = try image_mod.debugJson(gpa, &prog);
        defer gpa.free(j);
        try writeFile(gpa, dbg_path, j);
    }
    for (prog.passes, 0..) |*pass, i| {
        try out.print("pass {d} {s}: rows 0x{x}..0x{x}, {d} syllables, {d} data blocks\n", .{ i, @tagName(pass.kind), pass.base_row, pass.endRow(), pass.syllables.len, pass.data.len });
    }
    if (prog.custom_map) {
        try out.writeAll("map:\n");
        try asm_mod.memmap.render(out, &prog.table.?);
    }
}

// ---------------------------------------------------------------------------
// Verb: map
// ---------------------------------------------------------------------------

const map_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 map`
    \\    --mode <usize>       a configure mode's preset (0, 1, 3 or 5) instead of a file
    \\<str>                    an image (.x17i) or a source (.sm)
    \\
);

fn cmdMap(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&map_params, gpa, args, "map", out, &iter);
    defer parsed.deinit();
    if (parsed.args.help != 0 or (parsed.args.mode == null and parsed.positionals[0] == null)) {
        try out.writeAll("usage: x17 map (--mode N | <file.x17i> | <file.sm>)\n");
        return;
    }
    const memmap = asm_mod.memmap;
    if (parsed.args.mode) |m| {
        const t = memmap.presetTable(std.math.cast(u8, m) orelse 0xFF) orelse {
            try out.print("map: no map for mode {d}; known modes are 0, 1, 3 and 5\n", .{m});
            return error.InvalidArgument;
        };
        try out.print("map: mode{d}\n", .{m});
        return memmap.render(out, &t);
    }
    const path = parsed.positionals[0].?;
    const bytes = readFileMax(gpa, path, 64 * 1024 * 1024) catch |e| {
        try out.print("map: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
        return e;
    };
    defer gpa.free(bytes);
    if (std.mem.startsWith(u8, bytes, image_mod.magic)) {
        var img = image_mod.parse(gpa, bytes) catch |e| {
            try out.print("map: '{s}' is not an x17 image: {s}\n", .{ path, @errorName(e) });
            return e;
        };
        defer img.deinit(gpa);
        const t = img.table() orelse {
            try out.print("map: '{s}' gives no map: X and Y run flat\n", .{path});
            return;
        };
        try out.print("map: {s}\n", .{path});
        return memmap.render(out, &t);
    }
    var prog = switch (try asm_mod.assembleProgram(gpa, bytes, .{ .path = path, .loader = .{ .load = loadInclude } })) {
        .ok => |p| p,
        .err => |fe| {
            try renderFileError(fe, path, out);
            return error.AssemblyFailed;
        },
    };
    defer prog.deinit();
    try printMapWarnings(&prog, path, out);
    const t = prog.table orelse {
        try out.print("map: '{s}' gives no map: X and Y run flat\n", .{path});
        return;
    };
    try out.print("map: {s}\n", .{path});
    try memmap.render(out, &t);
}

// ---------------------------------------------------------------------------
// Verb: patch
// ---------------------------------------------------------------------------

const patch_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 patch`
    \\    --halt-at <usize>    decoder q to overwrite with x17.halt + 2 nops (required)
    \\-o, --out <str>          patched image path (required)
    \\<str>                    source image (.x17i)
    \\
);

fn cmdPatch(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&patch_params, gpa, args, "patch", out, &iter);
    defer parsed.deinit();
    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 patch --halt-at Q -o <out.x17i> <in.x17i>\n");
        return;
    }
    const in_path = parsed.positionals[0] orelse return missing(out, "patch: missing <in.x17i>\n");
    const out_path = parsed.args.out orelse return missing(out, "patch: missing -o <out.x17i>\n");
    const q = parsed.args.@"halt-at" orelse return missing(out, "patch: missing --halt-at Q\n");
    const bytes = try readFileMax(gpa, in_path, 64 * 1024 * 1024);
    defer gpa.free(bytes);
    var img = try image_mod.parse(gpa, bytes);
    defer img.deinit(gpa);
    var old: [image_mod.halt_patch.len]u32 = undefined;
    image_mod.patchDecoder(&img, @intCast(q), &image_mod.halt_patch, &old) catch |e| {
        try out.print("patch: q 0x{x}..0x{x} is not all in the decoder pass\n", .{ q, q + old.len - 1 });
        return e;
    };
    const new = try image_mod.serialize(gpa, &img);
    defer gpa.free(new);
    try writeFile(gpa, out_path, new);
    try out.print("halt at q 0x{x}; replaced", .{q});
    for (old) |w| try out.print(" {x:0>8}", .{w});
    try out.writeAll("\n");
}

const export_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 export`
    \\-o, --out <str>          the blob to write (required)
    \\<str>...                 MODE=IMAGE.x17i, one per configure mode (0..7)
    \\
);

fn cmdExport(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&export_params, gpa, args, "export", out, &iter);
    defer parsed.deinit();
    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 export -o <out.bin> MODE=<image.x17i>...\n");
        return;
    }
    const out_path = parsed.args.out orelse return missing(out, "export: missing -o <out.bin>\n");
    if (parsed.positionals[0].len == 0) return missing(out, "export: missing MODE=<image.x17i>\n");
    var lists: [export_mod.max_modes]?[]u8 = @splat(null);
    defer for (lists) |l| if (l) |b| gpa.free(b);
    var n_modes: usize = 0;
    for (parsed.positionals[0]) |arg| {
        const eq = std.mem.indexOfScalar(u8, arg, '=') orelse {
            try out.print("export: '{s}': want MODE=<image.x17i>\n", .{arg});
            return error.InvalidArgument;
        };
        const mode = std.fmt.parseInt(u8, arg[0..eq], 10) catch 0xFF;
        if (mode >= export_mod.max_modes) {
            try out.print("export: '{s}': MODE is 0..{d}\n", .{ arg, export_mod.max_modes - 1 });
            return error.InvalidArgument;
        }
        if (lists[mode] != null) {
            try out.print("export: mode {d} given twice\n", .{mode});
            return error.InvalidArgument;
        }
        const path = arg[eq + 1 ..];
        const bytes = readFileMax(gpa, path, 64 * 1024 * 1024) catch |e| {
            try out.print("export: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
            return e;
        };
        defer gpa.free(bytes);
        var img = image_mod.parse(gpa, bytes) catch |e| {
            try out.print("export: '{s}' is not an x17 image: {s}\n", .{ path, @errorName(e) });
            return e;
        };
        defer img.deinit(gpa);
        var d: export_mod.Diag = .{};
        lists[mode] = export_mod.runList(gpa, &img, mode, &d) catch |e| {
            if (e == error.Refused) try out.print("export: '{s}': {s}\n", .{ path, d.msg() });
            return if (e == error.Refused) error.BadFormat else e;
        };
        n_modes = @max(n_modes, mode + 1);
    }
    var view: [export_mod.max_modes]?[]const u8 = undefined;
    for (lists[0..n_modes], 0..) |l, k| view[k] = l;
    const b = try export_mod.blob(gpa, view[0..n_modes]);
    defer gpa.free(b);
    try writeFile(gpa, out_path, b);
    try out.print("{d} bytes, modes", .{b.len});
    for (lists[0..n_modes], 0..) |l, k| if (l != null) try out.print(" {d}", .{k});
    try out.writeAll("\n");
}

fn missing(out: *Writer, msg: []const u8) !void {
    try out.writeAll(msg);
    return error.MissingFile;
}

// ---------------------------------------------------------------------------
// Verb: play
// ---------------------------------------------------------------------------

const play_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 play`
    \\-p, --packets <str>      packet file: u32 LE length + bytes, repeated (required)
    \\-o, --out <str>          PCM out: s16 LE as the host drained it (required)
    \\-r, --rate <usize>       sampling rate for the parameter block, default 44100
    \\-y, --y <str>...         ADDR=VALUE Y write after loading, before the first packet (hex ok)
    \\-x, --x <str>...         ADDR=VALUE X write (24-bit), as -y
    \\    --len-y <usize>      before each packet, write its byte length to Y at this address
    \\    --len-y-bits <usize> before each packet, write its length in bits to Y at this address
    \\    --preload-y <str>... BASE=FILE: FILE's u32 LE words to Y:BASE.. (16-bit), before -y
    \\    --preload-x <str>... BASE=FILE: FILE's u32 LE words to X:BASE.. (24-bit), before -x
    \\    --max-bundles <usize> bundle budget per packet, default 2^26
    \\    --trap-list          skip refused bundles as nops; rank them by hits (hints only)
    \\    --trace-sat          list every q where an alu sub saturated, with its hits
    \\    --trace <usize>      print the first N bundles run: changes, X / Y reads and writes
    \\    --trace-from <usize> with --trace: start at this packet (init passes not traced)
    \\    --stop-at <usize>    stop before the first decoder bundle at this q
    \\    --stop-skip <usize>  with --stop-at: run through this many arrivals first
    \\    --stop-after <usize> stop once this many bundles have run (init passes included)
    \\    --dump <str>         on a stop or trap, write the state (registers, X, Y) as JSON
    \\    --dump-after-packet <usize>  stop once packet N's run ended and its output was drained; --dump gets the state
    \\    --p-entry <usize>    p1..p15 at the start, bit k = p<k> (default 0; 0xFFFC = 803's state)
    \\    --packet-end-at <usize>  the q whose ctl 0x0F park ends a packet
    \\    --poison <usize>     start dirty: registers, p and unstored X / Y words read as junk from this seed
    \\    --poison-mem <usize> as --poison for X and Y only; the registers start clean
    \\    --leftover-y <str>...  BASE=FILE: u32 LE words left in Y:BASE.. before the first init pass loads (16-bit)
    \\    --leftover-x <str>...  BASE=FILE: as --leftover-y for X (24-bit)
    \\    --chain <usize>      play the image N times on one engine, each track reconfigured over the last one's state
    \\    --after <str>...     IMAGE=PACKETS: play this first, with its own map and the same --len-y; the image then starts on the SRAM and registers it left
    \\    --clear-p            with --after: the host zeroes P's first 64 KB between images, so only X and Y keep words
    \\    --unset-reads        count X / Y reads of words nothing stored, with the first address of each
    \\    --unset-list         with the count, list every such address, the q that read it and how often
    \\    --unset-stop         stop at the first such read, as at a trap
    \\    --mode <usize>       configure mode for the DSP's X / Y maps: 0, 1, 3 or 5 (default: the x17i's .map lines or .mode, else 0); outside it stores drop and loads read 0
    \\    --configure-arm      945's arming: one run at configure, packet 1 only queued, then one run per packet
    \\    --restart-each       every packet's run enters at the arm entry on its own packet; the --packet-end-at wait ends it
    \\    --warm-host <str>    a 64 KiB mode-0 host view of X and Y (0x22030000..) written before the first packet, before -x / -y
    \\    --warm-regs <str>    JSON {"regs": {"s1": .., "e2": .., "A3": .., "R4": .., "p": "p1..p15 bits"}} set before the first packet
    \\    --override-at <usize> with --override: apply it before the bundle at this decoder q runs
    \\    --override-skip <usize> with --override-at: run through this many arrivals first
    \\    --override <str>     JSON as --warm-regs, plus optional "x" / "y": {"ADDR": VALUE} words
    \\    --profile <usize>    print the decoder's hot list, N rows per table: packets, P use, functions, blocks, bundles
    \\    --slots <usize>      probe what each decoder bundle reads and writes; print N rows of nops to drop, delay slots to fill, pointer steps to carry and neighbours to pair
    \\    --coverage <usize>   class the decoder bundles run (MEASURED / GENERIC / UNKNOWN, as disasm on an image) and the whole pass's; list the first N unmeasured ones in run order
    \\    --debug <str>        sidecar for --profile and --slots labels and lines (default: the image path with .json)
    \\<str>                    image path (.x17i)
    \\
);

fn parseYWrite(s: []const u8) ?host_mod.Param {
    const eq = std.mem.indexOfScalar(u8, s, '=') orelse return null;
    const a = std.fmt.parseInt(u32, s[0..eq], 0) catch return null;
    const v = std.fmt.parseInt(i32, s[eq + 1 ..], 0) catch return null;
    return .{ .addr = a, .value = @bitCast(v) };
}

/// `BASE=FILE`: FILE's little-endian u32 words become writes to BASE, BASE + 1, ...
/// `--warm-regs`: {"regs": {"s1": N, .., "e15": N, "A1": N, .., "R15": N, "p": "p1..p15 as 0/1"}}.
fn readWarmRegs(gpa: std.mem.Allocator, path: []const u8, list: *std.ArrayList(play_mod.RegSet), out: *Writer) !void {
    const bytes = readFileMax(gpa, path, 1024 * 1024) catch |e| {
        try out.print("play: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
        return e;
    };
    defer gpa.free(bytes);
    const parsed = std.json.parseFromSlice(std.json.Value, gpa, bytes, .{}) catch |e| {
        try out.print("play: --warm-regs '{s}' is not JSON\n", .{path});
        return e;
    };
    defer parsed.deinit();
    const regs = if (parsed.value == .object) parsed.value.object.get("regs") else null;
    const obj = if (regs) |r| (if (r == .object) r.object else null) else null;
    const o = obj orelse {
        try out.print("play: --warm-regs '{s}' has no \"regs\" object\n", .{path});
        return error.InvalidArgument;
    };
    var it = o.iterator();
    while (it.next()) |kv| {
        const name = kv.key_ptr.*;
        if (std.mem.eql(u8, name, "p")) {
            const bits = if (kv.value_ptr.* == .string) kv.value_ptr.string else return error.InvalidArgument;
            for (bits, 1..) |c, k| if (k < 16) try list.append(gpa, .{ .bank = 'p', .idx = @intCast(k), .value = @intFromBool(c == '1') });
            continue;
        }
        if (name.len < 2 or kv.value_ptr.* != .integer) {
            try out.print("play: --warm-regs: bad entry '{s}'\n", .{name});
            return error.InvalidArgument;
        }
        const bank = std.ascii.toLower(name[0]);
        const idx = std.fmt.parseInt(u8, name[1..], 10) catch return error.InvalidArgument;
        const limit: u8 = if (bank == 'a') 32 else 16;
        if (std.mem.indexOfScalar(u8, "sera", bank) == null or idx >= limit) {
            try out.print("play: --warm-regs: bad register '{s}'\n", .{name});
            return error.InvalidArgument;
        }
        try list.append(gpa, .{ .bank = bank, .idx = idx, .value = @intCast(kv.value_ptr.integer & 0xFFFFFF) });
    }
}

/// `--override`'s optional "x" / "y" objects: {"ADDR": VALUE}, ADDR decimal or 0x-hex.
fn readOverrideMem(gpa: std.mem.Allocator, path: []const u8, xs: *std.ArrayList(host_mod.Param), ys: *std.ArrayList(host_mod.Param), out: *Writer) !void {
    const bytes = try readFileMax(gpa, path, 64 * 1024 * 1024);
    defer gpa.free(bytes);
    const parsed = try std.json.parseFromSlice(std.json.Value, gpa, bytes, .{});
    defer parsed.deinit();
    if (parsed.value != .object) return;
    for ([_]struct { key: []const u8, list: *std.ArrayList(host_mod.Param) }{ .{ .key = "x", .list = xs }, .{ .key = "y", .list = ys } }) |m| {
        const v = parsed.value.object.get(m.key) orelse continue;
        if (v != .object) {
            try out.print("play: --override: \"{s}\" is not an object\n", .{m.key});
            return error.InvalidArgument;
        }
        var it = v.object.iterator();
        while (it.next()) |kv| {
            const addr = std.fmt.parseInt(u32, kv.key_ptr.*, 0) catch {
                try out.print("play: --override: bad address '{s}'\n", .{kv.key_ptr.*});
                return error.InvalidArgument;
            };
            if (kv.value_ptr.* != .integer) return error.InvalidArgument;
            try m.list.append(gpa, .{ .addr = addr, .value = @intCast(kv.value_ptr.integer & 0xFFFFFF) });
        }
    }
}

fn appendPreload(gpa: std.mem.Allocator, list: *std.ArrayList(host_mod.Param), s: []const u8, flag: []const u8, out: *Writer) !void {
    const eq = std.mem.indexOfScalar(u8, s, '=') orelse {
        try out.print("play: bad {s} '{s}', want BASE=FILE\n", .{ flag, s });
        return error.InvalidArgument;
    };
    const base = std.fmt.parseInt(u32, s[0..eq], 0) catch {
        try out.print("play: bad {s} base '{s}'\n", .{ flag, s[0..eq] });
        return error.InvalidArgument;
    };
    const bytes = readFileMax(gpa, s[eq + 1 ..], 16 * 1024 * 1024) catch |e| {
        try out.print("play: cannot read '{s}': {s}\n", .{ s[eq + 1 ..], @errorName(e) });
        return e;
    };
    defer gpa.free(bytes);
    if (bytes.len % 4 != 0) {
        try out.print("play: {s} '{s}' is not whole u32 words\n", .{ flag, s[eq + 1 ..] });
        return error.InvalidArgument;
    }
    try preloadWords(gpa, list, base, bytes);
}

fn preloadWords(gpa: std.mem.Allocator, list: *std.ArrayList(host_mod.Param), base: u32, bytes: []const u8) !void {
    var i: u32 = 0;
    while (i * 4 < bytes.len) : (i += 1) {
        const w = std.mem.readInt(u32, bytes[i * 4 ..][0..4], .little);
        try list.append(gpa, .{ .addr = base + i, .value = w });
    }
}

test "preload words land at base, base + 1, ... in file order" {
    const gpa = std.testing.allocator;
    var list: std.ArrayList(host_mod.Param) = .empty;
    defer list.deinit(gpa);
    try preloadWords(gpa, &list, 0x14EF, &.{ 0x0A, 0, 0, 0, 0x80, 0x08, 0, 0 });
    try std.testing.expectEqual(@as(usize, 2), list.items.len);
    try std.testing.expectEqual(host_mod.Param{ .addr = 0x14EF, .value = 0x0A }, list.items[0]);
    try std.testing.expectEqual(host_mod.Param{ .addr = 0x14F0, .value = 0x0880 }, list.items[1]);
}

fn cmdPlay(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&play_params, gpa, args, "play", out, &iter);
    defer parsed.deinit();
    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 play -p <packets> -o <out.pcm> [-r HZ] [-y ADDR=VAL]... [-x ADDR=VAL]... [--len-y ADDR] [--len-y-bits ADDR] [--preload-y BASE=FILE]... [--preload-x BASE=FILE]... [--max-bundles N] [--trap-list] [--trace-sat] [--trace N [--trace-from PKT]] [--stop-at Q [--stop-skip K] | --stop-after N | --dump-after-packet N] [--dump FILE] [--p-entry BITS] [--packet-end-at Q] [--poison SEED | --poison-mem SEED] [--leftover-y BASE=FILE]... [--leftover-x BASE=FILE]... [--mode M] [--chain N] [--after IMAGE=PACKETS]... [--clear-p] [--unset-reads] [--unset-list] [--unset-stop] [--configure-arm] [--restart-each] [--warm-host FILE] [--warm-regs FILE] [--override-at Q --override FILE [--override-skip K]] [--profile N] [--slots N] [--coverage N] [--debug FILE] <image.x17i>\n");
        return;
    }
    const img_path = parsed.positionals[0] orelse {
        try out.writeAll("play: missing <image.x17i>\n");
        return error.MissingFile;
    };
    const pkt_path = parsed.args.packets orelse {
        try out.writeAll("play: missing -p <packets>\n");
        return error.MissingFile;
    };
    const out_path = parsed.args.out orelse {
        try out.writeAll("play: missing -o <out.pcm>\n");
        return error.MissingFile;
    };
    if (parsed.args.slots != null and parsed.args.trace != null) {
        try out.writeAll("play: --slots and --trace both watch every bundle; use one\n");
        return error.InvalidArgument;
    }
    var in: PlayInputs = .{};
    defer in.deinit(gpa);
    try in.read(gpa, parsed.args, out);

    const img_bytes = readFileMax(gpa, img_path, 64 * 1024 * 1024) catch |e| {
        try out.print("play: cannot read '{s}': {s}\n", .{ img_path, @errorName(e) });
        return e;
    };
    defer gpa.free(img_bytes);
    var img = image_mod.parse(gpa, img_bytes) catch |e| {
        try out.print("play: '{s}' is not an x17 image: {s}\n", .{ img_path, @errorName(e) });
        return e;
    };
    defer img.deinit(gpa);
    const pkt_bytes = readFileMax(gpa, pkt_path, 1024 * 1024 * 1024) catch |e| {
        try out.print("play: cannot read '{s}': {s}\n", .{ pkt_path, @errorName(e) });
        return e;
    };
    defer gpa.free(pkt_bytes);
    const pkts = play_mod.packets(gpa, pkt_bytes) catch |e| {
        try out.print("play: '{s}': {s}\n", .{ pkt_path, @errorName(e) });
        return e;
    };
    defer gpa.free(pkts);

    const mode = try playMode(parsed.args.mode, &img, out);
    var tl: play_mod.TrapList = .{ .gpa = gpa };
    defer tl.deinit();
    var sl: play_mod.SatList = .{ .gpa = gpa };
    defer sl.deinit();
    var tracer: play_mod.Tracer = .{ .gpa = gpa, .out = out, .left = parsed.args.trace orelse 0, .from = parsed.args.@"trace-from" };
    defer tracer.deinit();
    var dump: std.Io.Writer.Allocating = .init(gpa);
    defer dump.deinit();
    var prof: play_mod.Profile = .{ .gpa = gpa };
    defer prof.deinit();
    var an: play_mod.slots.Analyzer = .{ .gpa = gpa };
    defer an.deinit();
    var unset_list: emu.UnsetList = .{ .gpa = gpa };
    defer unset_list.deinit();
    const list_unset = parsed.args.@"unset-list" != 0;
    const stop_unset = parsed.args.@"unset-stop" != 0;
    const want_unset = parsed.args.@"unset-reads" != 0 or list_unset or stop_unset;
    var unset: emu.UnsetReads = .{ .list = if (list_unset) &unset_list else null, .stop = stop_unset };
    const len_y = if (parsed.args.@"len-y") |a| std.math.cast(u32, a) orelse return error.InvalidArgument else null;
    const len_y_bits = if (parsed.args.@"len-y-bits") |a| std.math.cast(u32, a) orelse return error.InvalidArgument else null;
    const left = try playAfter(gpa, parsed.args.after, .{ .len_y = len_y, .len_y_bits = len_y_bits, .configure_arm = parsed.args.@"configure-arm" != 0 }, out);
    defer if (left) |l| gpa.destroy(l);
    if (parsed.args.@"clear-p" != 0) if (left) |l| @memset(l.sram[0..0x10000], 0);
    var res = try play_mod.play(gpa, &img, pkts, .{
        .rate_hz = @intCast(parsed.args.rate orelse 44100),
        .y_writes = in.y.items,
        .x_writes = in.x.items,
        .len_y = len_y,
        .len_y_bits = len_y_bits,
        .dump_after_packet = parsed.args.@"dump-after-packet",
        .max_bundles_packet = parsed.args.@"max-bundles" orelse 1 << 26,
        .trap_list = if (parsed.args.@"trap-list" != 0) &tl else null,
        .sat_list = if (parsed.args.@"trace-sat" != 0) &sl else null,
        .tracer = if (parsed.args.trace != null) &tracer else null,
        .stop_at = parsed.args.@"stop-at",
        .stop_skip = parsed.args.@"stop-skip" orelse 0,
        .stop_after = parsed.args.@"stop-after",
        .dump = if (parsed.args.dump != null) &dump.writer else null,
        .p_entry = @truncate(parsed.args.@"p-entry" orelse 0),
        .packet_end_at = parsed.args.@"packet-end-at",
        .chain = parsed.args.chain orelse 1,
        .mode = mode,
        .unset = if (want_unset) &unset else null,
        .after = left,
        .poison = if (parsed.args.poison) |v| @intCast(v) else null,
        .poison_mem = if (parsed.args.@"poison-mem") |v| @intCast(v) else null,
        .leftover_y = in.left_y.items,
        .leftover_x = in.left_x.items,
        .configure_arm = parsed.args.@"configure-arm" != 0,
        .restart_each = parsed.args.@"restart-each" != 0,
        .warm_regs = in.regs.items,
        .override_at = parsed.args.@"override-at",
        .override_skip = parsed.args.@"override-skip" orelse 0,
        .override_regs = in.ov_regs.items,
        .override_x = in.ov_x.items,
        .override_y = in.ov_y.items,
        .profile = if (parsed.args.profile != null or parsed.args.coverage != null) &prof else null,
        .slots = if (parsed.args.slots != null) &an else null,
    });
    defer res.deinit(gpa);
    try writeFile(gpa, out_path, std.mem.sliceAsBytes(res.pcm));
    try out.print("{d}/{d} packets, {d} bundles, {d} samples out, {d} stream waits\n", .{ res.packets, pkts.len * (parsed.args.chain orelse 1), res.bundles, res.pcm.len, res.waits });
    if (parsed.args.@"trap-list" != 0) try printTraps(gpa, out, &tl);
    if (parsed.args.@"trace-sat" != 0) try printSaturated(gpa, out, &sl);
    if (parsed.args.profile != null or parsed.args.slots != null) {
        var sc = try readSidecar(gpa, out, img_path, parsed.args.debug);
        defer sc.deinit(gpa);
        const v = if (sc.parsed) |p| p.value else null;
        if (parsed.args.profile) |n| try play_mod.writeProfile(gpa, out, &prof, &img, v, n);
        if (parsed.args.slots) |n| try play_mod.writeSlots(gpa, out, &an, &img, v, res.packets, n);
    }
    if (parsed.args.coverage) |n| try writeCoverage(gpa, out, &prof, &img, n);
    if (want_unset) try printUnset(out, unset);
    if (parsed.args.dump) |path| if (res.trap != null or res.dumped) try writeFile(gpa, path, dump.written());
    if (res.dumped) try out.print("stopped after packet {d}\n", .{parsed.args.@"dump-after-packet".?});
    if (play_mod.starved(&res)) {
        const fw = res.first_wait.?;
        try out.print("error: no packet produced output; every run ended waiting on the stream (packet {d} at q {d} (0x{x})); the program may need a host word, see --len-y / -y\n", .{ fw.packet, fw.q, fw.q });
        return error.NoOutput;
    }
    if (res.trap) |t| try printStop(out, t, (parsed.args.chain orelse 1) > 1);
}

/// What the host writes before and beside the packets, as the command line gives it.
const PlayInputs = struct {
    y: std.ArrayList(host_mod.Param) = .empty,
    x: std.ArrayList(host_mod.Param) = .empty,
    left_y: std.ArrayList(host_mod.Param) = .empty,
    left_x: std.ArrayList(host_mod.Param) = .empty,
    ov_y: std.ArrayList(host_mod.Param) = .empty,
    ov_x: std.ArrayList(host_mod.Param) = .empty,
    ov_regs: std.ArrayList(play_mod.RegSet) = .empty,
    regs: std.ArrayList(play_mod.RegSet) = .empty,

    fn deinit(in: *PlayInputs, gpa: std.mem.Allocator) void {
        for ([_]*std.ArrayList(host_mod.Param){ &in.y, &in.x, &in.left_y, &in.left_x, &in.ov_y, &in.ov_x }) |l| l.deinit(gpa);
        in.ov_regs.deinit(gpa);
        in.regs.deinit(gpa);
    }

    fn read(in: *PlayInputs, gpa: std.mem.Allocator, args: anytype, out: *Writer) !void {
        if (args.@"warm-host") |path| {
            const bytes = readFileMax(gpa, path, 0x10000) catch |e| {
                try out.print("play: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
                return e;
            };
            defer gpa.free(bytes);
            play_mod.mode0HostWrites(gpa, bytes, &in.y, &in.x) catch |e| {
                try out.print("play: --warm-host '{s}' is not a 64 KiB host view\n", .{path});
                return e;
            };
        }
        if (args.@"warm-regs") |path| try readWarmRegs(gpa, path, &in.regs, out);
        if (args.override) |path| {
            try readWarmRegs(gpa, path, &in.ov_regs, out);
            try readOverrideMem(gpa, path, &in.ov_x, &in.ov_y, out);
        }
        if ((args.override != null) != (args.@"override-at" != null)) {
            try out.writeAll("play: --override and --override-at go together\n");
            return error.InvalidArgument;
        }
        for (args.@"preload-y") |s| try appendPreload(gpa, &in.y, s, "--preload-y", out);
        for (args.y) |s| try in.y.append(gpa, parseYWrite(s) orelse {
            try out.print("play: bad -y '{s}', want ADDR=VALUE\n", .{s});
            return error.InvalidArgument;
        });

        for (args.@"leftover-y") |s| try appendPreload(gpa, &in.left_y, s, "--leftover-y", out);
        for (args.@"leftover-x") |s| try appendPreload(gpa, &in.left_x, s, "--leftover-x", out);
        for (args.@"preload-x") |s| try appendPreload(gpa, &in.x, s, "--preload-x", out);
        for (args.x) |s| try in.x.append(gpa, parseYWrite(s) orelse {
            try out.print("play: bad -x '{s}', want ADDR=VALUE\n", .{s});
            return error.InvalidArgument;
        });
    }
};

/// The mode whose map the run uses; null when the image carries its own.
fn playMode(given: ?usize, img: *const image_mod.Image, out: *Writer) !?u8 {
    const img_mode = img.mode();
    if (img.hasMap() and given != null) {
        try out.print("play: --mode {d} but the image carries its own map ('.map' lines)\n", .{given.?});
        return error.InvalidArgument;
    }
    const mode: ?u8 = if (img.hasMap()) null else if (given) |m| std.math.cast(u8, m) orelse 0xFF else img_mode orelse 0;
    if (mode) |md| {
        if (host_mod.modeTable(md) == null) {
            try out.print("play: no map for mode {d}; known modes are 0, 1, 3 and 5\n", .{given orelse md});
            return error.InvalidArgument;
        }
        if (img_mode) |im| if (im != md) {
            try out.print("play: --mode {d} but the image is built for mode {d}\n", .{ md, im });
            return error.InvalidArgument;
        };
    }
    return mode;
}

fn printTraps(gpa: std.mem.Allocator, out: *Writer, tl: *play_mod.TrapList) !void {
    const ranked = try tl.ranked(gpa);
    defer gpa.free(ranked);
    try out.print("{d} refused forms skipped{s}:\n", .{ ranked.len, if (tl.oom) " (list incomplete: out of memory)" else "" });
    for (ranked) |e| {
        try out.print("  {d:>10} hits  first q {d} (0x{x}):", .{ e.hits, e.first_pc, e.first_pc });
        for (e.syllables[0..e.n]) |w| try out.print(" {x:0>8}", .{w});
        try out.writeAll("\n");
    }
}

fn printSaturated(gpa: std.mem.Allocator, out: *Writer, sl: *play_mod.SatList) !void {
    const qs = try sl.sorted(gpa);
    defer gpa.free(qs);
    try out.print("{d} q where an alu sub saturated{s}:\n", .{ qs.len, if (sl.oom) " (list incomplete: out of memory)" else "" });
    for (qs) |e| try out.print("  q {d} (0x{x}): {d} hits\n", .{ e[0], e[0], e[1] });
}

fn printUnset(out: *Writer, unset: emu.UnsetReads) !void {
    try out.print("unset reads: X {d}", .{unset.x});
    if (unset.first_x) |a| try out.print(" (first 0x{x})", .{a});
    try out.print(", Y {d}", .{unset.y});
    if (unset.first_y) |a| try out.print(" (first 0x{x})", .{a});
    try out.writeAll("\n");
    const l = unset.list orelse return;
    for (l.reads.keys(), l.reads.values()) |k, n| try out.print("  {s}:0x{x:0>4} at q {d} (0x{x}): {d}\n", .{ if (k.bank == .x) "X" else "Y", k.addr, k.pc, k.pc, n });
    if (l.lost != 0) try out.print("  and {d} more reads not listed: out of memory\n", .{l.lost});
}

/// Play the `--after` images in turn, each on what the one before left.
fn playAfter(gpa: std.mem.Allocator, specs: []const []const u8, host: play_mod.Options, out: *Writer) !?*emu.Leftover {
    if (specs.len == 0) return null;
    var last: ?*emu.Leftover = null;
    errdefer if (last) |l| gpa.destroy(l);
    for (specs) |spec| {
        const eq = std.mem.lastIndexOfScalar(u8, spec, '=') orelse {
            try out.print("play: --after wants IMAGE=PACKETS, not '{s}'\n", .{spec});
            return error.InvalidArgument;
        };
        const img_bytes = try readFileMax(gpa, spec[0..eq], 64 * 1024 * 1024);
        defer gpa.free(img_bytes);
        var img = try image_mod.parse(gpa, img_bytes);
        defer img.deinit(gpa);
        const pkt_bytes = try readFileMax(gpa, spec[eq + 1 ..], 1024 * 1024 * 1024);
        defer gpa.free(pkt_bytes);
        const pkts = try play_mod.packets(gpa, pkt_bytes);
        defer gpa.free(pkts);
        const next = try gpa.create(emu.Leftover);
        errdefer gpa.destroy(next);
        var opts = host;
        opts.mode = try playMode(null, &img, out);
        opts.after = last;
        opts.leave = next;
        var res = try play_mod.play(gpa, &img, pkts, opts);
        defer res.deinit(gpa);
        try out.print("after {s}: {d}/{d} packets, {d} samples out, {d} stream waits\n", .{ spec[0..eq], res.packets, pkts.len, res.pcm.len, res.waits });
        if (res.trap) |t| try printStop(out, t, false);
        if (last) |l| gpa.destroy(l);
        last = next;
    }
    return last;
}

/// Where the run stopped short: a breakpoint, or a trap, which is an error.
fn printStop(out: *Writer, t: play_mod.Trap, tracks: bool) !void {
    if (tracks) try out.print("track {d}: ", .{t.track});
    if (t.err == error.Breakpoint) {
        if (t.packet) |i| try out.print("stopped in packet {d}", .{i}) else try out.print("stopped in init pass {d}", .{t.pass});
        try out.print(" before q {d} (0x{x})\n", .{ t.pc, t.pc });
        return;
    }
    if (t.packet) |i| try out.print("trap: {s} in packet {d}", .{ @errorName(t.err), i }) else try out.print("trap: {s} in init pass {d}", .{ @errorName(t.err), t.pass });
    try out.print(" at q {d} (0x{x}):", .{ t.pc, t.pc });
    for (t.syllables[0..t.n_syllables]) |w| try out.print(" {x:0>8}", .{w});
    var buf: [disasm.LINE_MAX]u8 = undefined;
    const n = disasm.disasmBundle(&buf, t.syllables[0..t.n_syllables]) catch 0;
    try out.print("\n  {s}\n", .{if (n == 0) "?" else buf[0..n]});
    return error.Trapped;
}

/// The x17i's debug sidecar, for labels and lines.  An explicit --debug that cannot be read is
/// an error; the default path (the x17i path, with .json) is optional.
const Sidecar = struct {
    bytes: ?[]u8 = null,
    parsed: ?std.json.Parsed(std.json.Value) = null,

    fn deinit(self: *Sidecar, gpa: std.mem.Allocator) void {
        if (self.parsed) |*p| p.deinit();
        if (self.bytes) |b| gpa.free(b);
    }
};

fn readSidecar(gpa: std.mem.Allocator, out: *Writer, img_path: []const u8, debug: ?[]const u8) !Sidecar {
    const stem = if (std.mem.endsWith(u8, img_path, ".x17i")) img_path[0 .. img_path.len - 5] else img_path;
    const default_path = try std.fmt.allocPrint(gpa, "{s}.json", .{stem});
    defer gpa.free(default_path);
    var sc: Sidecar = .{};
    errdefer sc.deinit(gpa);
    sc.bytes = readFileMax(gpa, debug orelse default_path, 256 * 1024 * 1024) catch |e| blk: {
        if (debug != null) {
            try out.print("play: cannot read sidecar '{s}': {s}\n", .{ debug.?, @errorName(e) });
            return e;
        }
        break :blk null;
    };
    if (sc.bytes) |b| sc.parsed = std.json.parseFromSlice(std.json.Value, gpa, b, .{}) catch |e| {
        try out.print("play: sidecar '{s}' is not JSON: {s}\n", .{ debug orelse default_path, @errorName(e) });
        return e;
    };
    return sc;
}

// ---------------------------------------------------------------------------
// Verb: fmt
// ---------------------------------------------------------------------------

const fmt_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 fmt`
    \\    --check              list files that would change; change nothing
    \\<str>...                 source files (.sm)
    \\
);

fn cmdFmt(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&fmt_params, gpa, args, "fmt", out, &iter);
    defer parsed.deinit();

    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 fmt [--check] <file.sm>...\n");
        return;
    }
    const paths = parsed.positionals[0];
    if (paths.len == 0) {
        try out.writeAll("fmt: missing <file.sm>\n");
        return error.MissingFile;
    }
    const check = parsed.args.check != 0;
    var unformatted = false;
    for (paths) |path| {
        if (try fmtOne(gpa, path, check, out)) unformatted = true;
    }
    if (check and unformatted) return error.Unformatted;
}

const ImageBytes = union(enum) { ok: []u8, err: asm_mod.FileError };

/// A source's image bytes (caller frees), or the error that stops it assembling.
fn imageBytes(gpa: std.mem.Allocator, src: []const u8, path: []const u8) !ImageBytes {
    var prog = switch (try asm_mod.assembleProgram(gpa, src, .{ .path = path, .loader = .{ .load = loadInclude } })) {
        .ok => |p| p,
        .err => |fe| return .{ .err = fe },
    };
    defer prog.deinit();
    return .{ .ok = try image_mod.write(gpa, &prog) };
}

/// Formats one file; returns whether it was (or would be) changed.  Refuses
/// to write a result that assembles to different bytes.
fn fmtOne(gpa: std.mem.Allocator, path: []const u8, check: bool, out: *Writer) !bool {
    const src = readSource(gpa, path) catch |e| {
        try out.print("fmt: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
        return e;
    };
    defer gpa.free(src);
    const formatted = try fmt_mod.format(gpa, src);
    defer gpa.free(formatted);
    if (std.mem.eql(u8, src, formatted)) return false;

    // Compare whole images, so passes and host data are checked as well as code.
    const before = switch (try imageBytes(gpa, src, path)) {
        .ok => |w| w,
        .err => |fe| {
            try renderFileError(fe, path, out);
            try out.print("fmt: '{s}' does not assemble; left as it is\n", .{path});
            return error.AssemblyFailed;
        },
    };
    defer gpa.free(before);
    const after = switch (try imageBytes(gpa, formatted, path)) {
        .ok => |w| w,
        .err => |fe| {
            try renderFileError(fe, path, out);
            try out.print("fmt: bug: the formatted '{s}' no longer assembles; left as it is\n", .{path});
            return error.FormatChangedBytes;
        },
    };
    defer gpa.free(after);
    if (!std.mem.eql(u8, before, after)) {
        try out.print("fmt: bug: formatting '{s}' changes its bytes; left as it is\n", .{path});
        return error.FormatChangedBytes;
    }
    if (check) {
        try out.print("{s}\n", .{path});
        return true;
    }
    try writeFile(gpa, path, formatted);
    try out.print("formatted {s}\n", .{path});
    return true;
}

fn writeFile(gpa: std.mem.Allocator, path: []const u8, bytes: []const u8) !void {
    const path_z = try gpa.allocSentinel(u8, path.len, 0);
    @memcpy(path_z[0..path.len], path);
    defer gpa.free(path_z);
    const fd = std.c.open(path_z, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, @as(std.c.mode_t, 0o644));
    if (fd < 0) return error.WriteFailed;
    defer _ = std.c.close(fd);
    var done: usize = 0;
    while (done < bytes.len) {
        const n = std.c.write(fd, bytes[done..].ptr, bytes.len - done);
        if (n <= 0) return error.WriteFailed;
        done += @intCast(n);
    }
}

// ---------------------------------------------------------------------------
// Verb: run
// ---------------------------------------------------------------------------

const replay_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 replay`
    \\--steps <usize>          bundle budget; past it the run is a timeout (default 200000)
    \\--read <usize>           halfwords to print from Y:0x700 (default 138)
    \\--stream <str>           bytes the bit reader serves once the kit enables it (sm1run -s)
    \\--limit                  the host gave the stream's length: reads past its bits stop (2091)
    \\--after <str>...         run this .bin first; the kit starts on the memory, registers and program words it left
    \\--twice                  run the kit two times with no init passes between: the second run finds the flags the first left (2166)
    \\--boot                   the first kit after a boot, which finds p15 set (2159)
    \\--poison <usize>         start dirty: registers and unstored X / Y words read as junk from this seed; a cell that changes with it reads something the kit never set
    \\--fill <str>             the byte every memory cell nothing stored holds, as a host that clears it leaves (0xB5)
    \\--link <str>            where a return with no call open lands: a program address an earlier run left (2110)
    \\--xd <str>              the last X word read before the kit starts (2153)
    \\<str>                    replay-list .bin (kitlib.program's output)
    \\
);

/// A replay list (u32 run count; per run u32 address, u32 4 * rows | 4 << 28, then the rows) as
/// a q-indexed program: lane l of the program SRAM at 0x22020000 + 0x4000 l (q 0..), of X / Y's
/// at 0x22030000 + 0x4000 l (q 0x4000..), row r = q's lane pair 2 (q / 8) + q % 2.
pub fn replayProgram(gpa: std.mem.Allocator, bytes: []const u8) ![]u32 {
    const Run = struct { q0: usize, lane: usize, rows: []const u8 };
    if (bytes.len < 4) return error.BadFormat;
    const n = std.mem.readInt(u32, bytes[0..4], .little);
    var runs: std.ArrayList(Run) = .empty;
    defer runs.deinit(gpa);
    var at: usize = 4;
    var end: usize = 0;
    for (0..n) |_| {
        if (at + 8 > bytes.len) return error.BadFormat;
        const addr = std.mem.readInt(u32, bytes[at..][0..4], .little);
        const len: usize = std.mem.readInt(u32, bytes[at + 4 ..][0..4], .little) & 0x0FFFFFFF;
        at += 8;
        if (at + len > bytes.len or len % 4 != 0) return error.BadFormat;
        const base: u32 = if (addr >= 0x22030000) 0x22030000 else 0x22020000;
        if (addr < 0x22020000 or addr % 8 != 0 or (addr - base) / 0x4000 > 3) return error.BadFormat;
        const r: Run = .{ .q0 = (if (base == 0x22030000) @as(usize, 0x4000) else 0) + (addr - base) % 0x4000, .lane = (addr - base) / 0x4000, .rows = bytes[at..][0..len] };
        const rows = len / 4;
        if (rows != 0) end = @max(end, r.q0 + ((rows - 1) / 2) * 8 + r.lane * 2 + (rows - 1) % 2 + 1);
        try runs.append(gpa, r);
        at += len;
    }
    const prog = try gpa.alloc(u32, end);
    @memset(prog, 0);
    for (runs.items) |r| for (0..r.rows.len / 4) |row| {
        prog[r.q0 + (row / 2) * 8 + r.lane * 2 + row % 2] = std.mem.readInt(u32, r.rows[row * 4 ..][0..4], .little);
    };
    return prog;
}

fn cmdReplay(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&replay_params, gpa, args, "replay", out, &iter);
    defer parsed.deinit();
    const path = parsed.positionals[0] orelse {
        try out.writeAll("usage: x17 replay [--steps N] [--read N] [--stream FILE] [--limit] [--after KIT.bin]... [--twice] [--boot] [--poison SEED] [--fill BYTE] [--link Q] [--xd WORD] <kit.bin>\n");
        return;
    };
    const steps = parsed.args.steps orelse 200000;
    const read: u32 = @intCast(parsed.args.read orelse 138);
    var kit: Replay = .{};
    defer kit.deinit(gpa);
    if (parsed.args.poison) |seed| kit.state.poisonWith(seed);
    if (parsed.args.fill) |b| kit.state.fill = try std.fmt.parseInt(u8, b, 0);
    for (parsed.args.after) |before| {
        try kit.load(gpa, before, null);
        kit.run(gpa, steps) catch |e| try out.print("after {s}: {s} at q 0x{x}\n", .{ before, @errorName(e), kit.state.pc });
    }
    try kit.load(gpa, path, parsed.args.stream);
    if (parsed.args.limit != 0) kit.state.limitStream();
    if (parsed.args.link) |q| {
        kit.state.link_left = try std.fmt.parseInt(usize, q, 0);
        kit.state.links[7] = kit.state.link_left;
    }
    if (parsed.args.xd) |x| kit.state.xd = try std.fmt.parseInt(u24, x, 0);
    if (parsed.args.boot != 0) kit.state.p[15] = 1;
    if (parsed.args.twice != 0) try kit.again(gpa, steps);
    for (0..read) |i| _ = kit.state.y_mem.remove(readout + @as(u32, @intCast(i)));
    kit.run(gpa, steps) catch |e| {
        if (e == error.RunawayProgram) std.debug.print("out of steps at q 0x{x}\n", .{kit.state.pc});
        if (e == error.RunawayProgram) try out.writeAll("timeout\n") else try out.print("error {s} at q 0x{x}\n", .{ @errorName(e), kit.state.pc });
        return;
    };
    for (0..read) |i| {
        if (i != 0) try out.writeByte(' ');
        if (kit.state.peekY(readout + @as(u32, @intCast(i)))) |v| try out.print("{x:0>4}", .{v & 0xFFFF}) else try out.writeAll("----");
    }
    try out.writeByte('\n');
    if (kit.state.silent_stop) std.debug.print("{s}\n", .{no_completion});
}

/// Where a kit leaves its results in Y.
const readout = 0x700;

/// The engine as `x17 replay` runs kits on it, one after another.
const Replay = struct {
    state: emu.State = .{},
    prog: []u32 = &.{},

    fn deinit(self: *Replay, gpa: std.mem.Allocator) void {
        self.state.deinit(gpa);
        gpa.free(self.prog);
    }

    /// Load a kit over what the last one left: memory, registers, and the program words it does not cover.
    fn load(self: *Replay, gpa: std.mem.Allocator, path: []const u8, stream: ?[]const u8) !void {
        const bytes = try readFileMax(gpa, path, 64 * 1024 * 1024);
        defer gpa.free(bytes);
        const next = try replayProgram(gpa, bytes);
        defer gpa.free(next);
        const prog = try gpa.alloc(u32, @max(next.len, self.prog.len));
        @memcpy(prog[0..next.len], next);
        if (self.prog.len > next.len) @memcpy(prog[next.len..], self.prog[next.len..]);
        gpa.free(self.prog);
        self.prog = prog;
        try self.fresh(gpa);
        const sp = stream orelse return;
        const data = try readFileMax(gpa, sp, 64 * 1024 * 1024);
        defer gpa.free(data);
        try self.state.stream.appendSlice(gpa, data);
    }

    /// A new run's state on the old memory and registers.  The host that ran the kits runs its init passes before each one, and
    /// a kit then finds p2 set, the other flags clear and the Y latch at 0 (2159, 2166).
    fn fresh(self: *Replay, gpa: std.mem.Allocator) !void {
        var next: emu.State = .{};
        inline for (emu.Leftover.kept ++ .{ "x_mem", "y_mem", "poison", "fill" }) |f| std.mem.swap(@FieldType(emu.State, f), &@field(next, f), &@field(self.state, f));
        next.p = .{ 1, 0, 1 } ++ @as([13]u8, @splat(0));
        self.state.deinit(gpa);
        self.state = next;
    }

    /// Run to the halt, ready to be armed again with no init passes between: the flags stay (2166).
    fn again(self: *Replay, gpa: std.mem.Allocator, steps: usize) !void {
        try self.run(gpa, steps);
        const flags = self.state.p;
        const stream = self.state.stream;
        self.state.stream = .empty;
        try self.fresh(gpa);
        self.state.p = flags;
        self.state.stream = stream;
    }

    fn run(self: *Replay, gpa: std.mem.Allocator, steps: usize) !void {
        _ = try emu.runFrom(gpa, &self.state, self.prog, 0, steps);
    }
};

/// What the host sees of a stop such as a second halt right behind the first.
const no_completion = "the engine stopped without completion: a host would wait forever";

test "replay --after keeps memory and registers, and starts the stream and link afresh" {
    const gpa = std.testing.allocator;
    var kit: Replay = .{};
    defer kit.deinit(gpa);
    try kit.state.putX(gpa, 5, 0x123456);
    try kit.state.putY(gpa, 6, 0x77);
    kit.state.a[17] = 5;
    kit.state.p[15] = 1;
    try kit.state.pushLink(0x40);
    kit.state.link_left = 0x44;
    try kit.state.stream.appendSlice(gpa, "old");
    kit.state.poison = 7;
    kit.state.fill = 0xB5;
    try kit.fresh(gpa);
    try std.testing.expectEqual(@as(?u32, 0xB5B5B5), kit.state.getX(9));
    try std.testing.expectEqual(@as(?u32, 0xB5B5), kit.state.getY(9));
    try std.testing.expectEqual(@as(?u64, 7), kit.state.poison);
    try std.testing.expectEqual(@as(?u32, 0x123456), kit.state.getX(5));
    try std.testing.expectEqual(@as(?u32, 0x77), kit.state.getY(6));
    try std.testing.expectEqual(@as(u32, 5), kit.state.a[17]);
    try std.testing.expectEqual(0, kit.state.p[15]); // 2159
    try std.testing.expectEqual(@as(?usize, null), kit.state.link());
    try std.testing.expectEqual(@as(?usize, 0x44), kit.state.link_left);
    try std.testing.expectEqual(@as(usize, 0), kit.state.stream.items.len);
}

test "replay --twice keeps the flags of the first run, and the stream (2166)" {
    const gpa = std.testing.allocator;
    // x18.pset p5, then a halt and its two slots.
    const prog = [_]u32{ 0x1C000018, 0, 0x0000A022, 0xC0114001, 0x40000005, 0x00000017, 0x31308000, 0xA0000000, 0x40000005, 0x40000005 };
    var kit: Replay = .{ .prog = try gpa.dupe(u32, &prog) };
    defer kit.deinit(gpa);
    try kit.state.stream.appendSlice(gpa, "bits");
    try kit.again(gpa, 100);
    try std.testing.expectEqual(1, kit.state.p[5]);
    try std.testing.expectEqualStrings("bits", kit.state.stream.items);
}

test "replayProgram lays a replay list's lanes back into q order" {
    const gpa = std.testing.allocator;
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    const put = struct {
        fn f(b: *std.ArrayList(u8), a: std.mem.Allocator, v: u32) !void {
            var w: [4]u8 = undefined;
            std.mem.writeInt(u32, &w, v, .little);
            try b.appendSlice(a, &w);
        }
    }.f;
    try put(&bytes, gpa, 2);
    try put(&bytes, gpa, 0x22020000);
    try put(&bytes, gpa, 12 | 4 << 28);
    for ([_]u32{ 10, 11, 18 }) |v| try put(&bytes, gpa, v);
    try put(&bytes, gpa, 0x22024000);
    try put(&bytes, gpa, 8 | 4 << 28);
    for ([_]u32{ 12, 13 }) |v| try put(&bytes, gpa, v);
    const prog = try replayProgram(gpa, bytes.items);
    defer gpa.free(prog);
    try std.testing.expectEqualSlices(u32, &.{ 10, 11, 12, 13, 0, 0, 0, 0, 18 }, prog);
}

const run_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 run`
    \\-l, --lane <usize>       which lane to run (0..3), default 0
    \\    --v <usize>          initial value for this lane's V register
    \\    --steps <usize>      stop after N bundles and print the state there (word = pc)
    \\    --profile <usize>    print the N bundles run most often, with their words and text
    \\<str>                    source file path (.sm)
    \\
);

fn cmdRun(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&run_params, gpa, args, "run", out, &iter);
    defer parsed.deinit();

    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 run [--lane N] [--v K] [--steps N] [--profile N] <file.sm>\n");
        return;
    }
    if (parsed.positionals[0] == null) {
        try out.writeAll("run: missing <file.sm>\n");
        return error.MissingFile;
    }
    const path = parsed.positionals[0].?;
    const lane: u8 = @intCast(parsed.args.lane orelse 0);
    const v_init: u32 = @intCast(parsed.args.v orelse 0);

    const src = try readSource(gpa, path);
    defer gpa.free(src);

    var sites: std.ArrayList(asm_mod.Site) = .empty;
    defer sites.deinit(gpa);
    const result = try asm_mod.assembleFileWith(gpa, src, .{
        .path = path,
        .loader = .{ .load = loadInclude },
        .sites = if (parsed.args.profile != null) &sites else null,
    });
    const words = switch (result) {
        .ok => |w| w,
        .err => |fe| {
            try renderFileError(fe, path, out);
            return error.AssemblyFailed;
        },
    };
    defer gpa.free(words);

    var state = emu.State{};
    defer state.deinit(gpa);
    state.cur_lane = lane & 0x3;
    state.v[lane & 0x3] = v_init;
    const profile: ?[]u64 = if (parsed.args.profile != null) try gpa.alloc(u64, words.len) else null;
    defer if (profile) |p| gpa.free(p);
    if (profile) |p| @memset(p, 0);
    state.profile = profile;

    // Codec programs loop: allow a long run (a runaway still stops at the cap).  --steps stops
    // early on purpose, to compare against a probe at that point on silicon.
    const steps = parsed.args.steps;
    const bundles = emu.runFrom(gpa, &state, words, 0, steps orelse 1 << 24) catch |e| switch (e) {
        error.RunawayProgram => if (steps) |n| blk: {
            try out.print("stopped after {d} bundles; next bundle at word {d}\n", .{ n, state.pc });
            break :blk n;
        } else return e,
        else => return e,
    };

    try out.print("ran {d} bundles on lane {d} (V[{d}] init = 0x{x})\n\n", .{
        bundles, lane, lane, v_init,
    });
    if (state.silent_stop) try out.print("{s}\n\n", .{no_completion});

    if (profile) |p| try printProfile(gpa, out, words, sites.items, p, parsed.args.profile.?);

    try printBank(out, "s regs", "s", &state.s);
    try printBank(out, "e regs", "e", &state.e);
    try printBank(out, "R regs", "R", &state.r);
    try printBank(out, "A regs", "A", &state.readAs());
    try printMemory(gpa, out, "Y mem", "Y", &state.y_mem);
    try printMemory(gpa, out, "X mem", "X", &state.x_mem);
}

/// The `top` bundles run most often: count, share of the run, word index, disassembly. Nops
/// (`alu s0, s0, s0`) show as such, so unfilled delay slots stand out.
fn printProfile(gpa: std.mem.Allocator, out: *Writer, words: []const u32, sites: []const asm_mod.Site, profile: []const u64, n_top: usize) !void {
    var idx: std.ArrayList(usize) = .empty;
    defer idx.deinit(gpa);
    var total: u64 = 0;
    for (profile, 0..) |c, i| if (c != 0) {
        total += c;
        try idx.append(gpa, i);
    };
    const Ctx = struct {
        p: []const u64,
        fn more(ctx: @This(), a: usize, b: usize) bool {
            return ctx.p[a] > ctx.p[b] or (ctx.p[a] == ctx.p[b] and a < b);
        }
    };
    std.mem.sort(usize, idx.items, Ctx{ .p = profile }, Ctx.more);
    try out.print("profile: {d} bundles\n", .{total});
    for (idx.items[0..@min(n_top, idx.items.len)]) |i| {
        const len = emu.bundleLen(words[i]) orelse 1;
        var buf: [disasm.LINE_MAX]u8 = undefined;
        const n = disasm.disasmBundle(&buf, words[i..@min(words.len, i + len)]) catch 0;
        const pct = 100.0 * @as(f64, @floatFromInt(profile[i])) / @as(f64, @floatFromInt(@max(total, 1)));
        try out.print("  {d:>9} {d:>5.1}%  @{d:<5} {s}\n", .{ profile[i], pct, i, if (n == 0) "?" else buf[0..n] });
        if (siteAt(sites, i)) |st| {
            try out.print("{s:>26}{s}:{d}", .{ "", std.fs.path.basename(st.file.get()), st.line });
            if (st.call_line != 0) try out.print(" (from {s}:{d})", .{ std.fs.path.basename(st.call_file.get()), st.call_line });
            try out.print("  {s}\n", .{st.text.get()});
        }
    }
    try out.writeAll("\n");
}

fn siteAt(sites: []const asm_mod.Site, pc: usize) ?*const asm_mod.Site {
    var lo: usize = 0;
    var hi: usize = sites.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (sites[mid].pc < pc) lo = mid + 1 else hi = mid;
    }
    return if (lo < sites.len and sites[lo].pc == pc) &sites[lo] else null;
}

fn printBank(out: *Writer, label: []const u8, prefix: []const u8, regs: []const u32) !void {
    var any = false;
    for (regs, 0..) |val, idx| {
        if (val == 0) continue;
        if (!any) {
            try out.print("{s}:\n", .{label});
            any = true;
        }
        try out.print("  {s}{d:<2} = 0x{x:0>6}\n", .{ prefix, idx, val });
    }
    if (!any) try out.print("{s}: all zero\n", .{label});
}

fn printMemory(
    gpa: std.mem.Allocator,
    out: *Writer,
    label: []const u8,
    prefix: []const u8,
    mem: *const emu.Mem,
) !void {
    if (mem.count() == 0) {
        try out.print("{s}: no writes\n", .{label});
        return;
    }
    try out.print("{s} ({d} writes):\n", .{ label, mem.count() });
    // Every write, sorted: a codec run writes thousands, and a partial dump hides them.
    const keys = try gpa.alloc(u32, mem.count());
    defer gpa.free(keys);
    var n: usize = 0;
    var kit = mem.keyIterator();
    while (kit.next()) |k| : (n += 1) keys[n] = k.*;
    std.mem.sort(u32, keys, {}, std.sort.asc(u32));
    for (keys) |k| {
        const v = mem.get(k).?;
        try out.print("  {s}:0x{x:<4} = 0x{x:0>6}\n", .{ prefix, k, v });
    }
}

// ---------------------------------------------------------------------------
// Verb: disasm
// ---------------------------------------------------------------------------

const disasm_params = clap.parseParamsComptime(
    \\-h, --help               show help for `x17 disasm`
    \\-s, --summary            with an image: print only the class counts
    \\<str>...                 one or more hex syllables, OR a single .bin / .x17i path
    \\
);

fn parseHexU32(s: []const u8) ?u32 {
    const t = if (std.mem.startsWith(u8, s, "0x") or std.mem.startsWith(u8, s, "0X")) s[2..] else s;
    return std.fmt.parseInt(u32, t, 16) catch null;
}

fn cmdDisasm(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&disasm_params, gpa, args, "disasm", out, &iter);
    defer parsed.deinit();

    if (parsed.args.help != 0) {
        try out.writeAll(
            \\usage:
            \\  x17 disasm <hex> [<hex> ...]    one or more u32 syllables (hex)
            \\  x17 disasm <file.bin>           little-endian u32 syllable stream
            \\  x17 disasm [-s] <image.x17i>    the decoder pass, each bundle MEASURED / GENERIC / UNKNOWN
            \\
        );
        return;
    }
    if (parsed.positionals[0].len == 0) {
        try out.writeAll("disasm: need at least one <hex> syllable or <file.bin>\n");
        return error.MissingFile;
    }

    // If exactly one arg and it parses as a path (exists on disk) and not
    // as a plain hex u32, treat it as a .bin file.  Otherwise each arg is a
    // hex syllable.
    const rest = parsed.positionals[0];
    var words: []u32 = undefined;
    var words_owned = false;

    if (rest.len == 1 and parseHexU32(rest[0]) == null) {
        const buf = readSource(gpa, rest[0]) catch |e| {
            try out.print("disasm: cannot read '{s}': {s}\n", .{ rest[0], @errorName(e) });
            return e;
        };
        defer gpa.free(buf);
        if (std.mem.startsWith(u8, buf, image_mod.magic)) return disasmImage(gpa, buf, parsed.args.summary != 0, out);
        if (buf.len % 4 != 0) {
            try out.print("disasm: '{s}' is not a multiple of 4 bytes ({d} bytes)\n", .{ rest[0], buf.len });
            return error.BadFormat;
        }
        const n = buf.len / 4;
        const w = try gpa.alloc(u32, n);
        for (0..n) |i| w[i] = std.mem.readInt(u32, buf[i * 4 ..][0..4], .little);
        words = w;
        words_owned = true;
    } else {
        const w = try gpa.alloc(u32, rest.len);
        for (rest, 0..) |arg, i| {
            w[i] = parseHexU32(arg) orelse {
                gpa.free(w);
                try out.print("disasm: '{s}' is not a hex u32\n", .{arg});
                return error.BadFormat;
            };
        }
        words = w;
        words_owned = true;
    }
    defer if (words_owned) gpa.free(words);

    // Walk bundle by bundle using the same length rule the emu uses.
    var i: usize = 0;
    while (i < words.len) {
        const head = words[i];
        const len = emu.bundleLen(head) orelse 1;
        const end = @min(i + len, words.len);
        const slice = words[i..end];
        var line_buf: [disasm.LINE_MAX]u8 = undefined;
        const n = disasm.disasmBundle(&line_buf, slice) catch |e| {
            try out.print("; disasm failed at syllable {d}: {s}\n", .{ i, @errorName(e) });
            try out.print("0x{x:0>8}\n", .{head});
            i += 1;
            continue;
        };
        try out.writeAll(line_buf[0..n]);
        try out.writeByte('\n');
        i = end;
    }
}

/// The classes of the decoder bundles a profiled run reached, the whole pass's, and the first `n`
/// unmeasured bundles in the order they first ran: the next kit targets.
fn writeCoverage(gpa: std.mem.Allocator, out: *Writer, pf: *const play_mod.Profile, img: *const image_mod.Image, n: usize) !void {
    const len = asm_mod.layout.lanes * asm_mod.layout.p_rows;
    const prog = try gpa.alloc(u32, len);
    defer gpa.free(prog);
    @memset(prog, 0);
    for (img.sections) |sec| if (sec.kind == .p and sec.pass == image_mod.decoder_pass) image_mod.placeRows(prog, sec);
    var facts = try classify.build(gpa);
    defer facts.deinit();
    const Hit = struct { first: u64, q: usize, kind: classify.Kind };
    var hits: std.ArrayList(Hit) = .empty;
    defer hits.deinit(gpa);
    var tally: classify.Tally = .{};
    for (pf.counts, 0..) |c, q| if (c != 0 and q < len) {
        const slice = prog[q..@min(q + (emu.bundleLen(prog[q]) orelse 1), len)];
        const k = classify.classify(gpa, &facts, slice).kind;
        tally.add(k);
        if (k != .measured) try hits.append(gpa, .{ .first = pf.first[q], .q = q, .kind = k });
    };
    try tally.write(out, "path");
    std.mem.sort(Hit, hits.items, {}, struct {
        fn lt(_: void, a: Hit, b: Hit) bool {
            return a.first < b.first;
        }
    }.lt);
    for (hits.items[0..@min(n, hits.items.len)]) |h| {
        try out.print("  0x{x:0>4} {s:<8} first at bundle {d}, {d} runs:", .{ h.q, @tagName(h.kind), h.first, pf.counts[h.q] });
        for (prog[h.q..@min(h.q + (emu.bundleLen(prog[h.q]) orelse 1), len)]) |w| try out.print(" {x:0>8}", .{w});
        try out.writeByte('\n');
    }
    var all: classify.Tally = .{};
    var placed = try gpa.alloc(bool, len);
    defer gpa.free(placed);
    @memset(placed, false);
    for (img.sections) |sec| if (sec.kind == .p and sec.pass == image_mod.decoder_pass) {
        for (0..sec.count) |r| for (0..asm_mod.layout.lanes) |l| {
            placed[asm_mod.layout.qOf(sec.addr + @as(u32, @intCast(r)), @intCast(l))] = true;
        };
    };
    var q: usize = 0;
    while (q < len) {
        if (!placed[q]) {
            q += 1;
            continue;
        }
        const slice = prog[q..@min(q + (emu.bundleLen(prog[q]) orelse 1), len)];
        all.add(classify.classify(gpa, &facts, slice).kind);
        q += slice.len;
    }
    try all.write(out, "image");
}

/// Every bundle of the decoder pass, classed (classify.zig), then the counts.
fn disasmImage(gpa: std.mem.Allocator, bytes: []const u8, summary: bool, out: *Writer) !void {
    var img = try image_mod.parse(gpa, bytes);
    defer img.deinit(gpa);
    const n = asm_mod.layout.lanes * asm_mod.layout.p_rows;
    const prog = try gpa.alloc(u32, n);
    defer gpa.free(prog);
    @memset(prog, 0);
    const placed = try gpa.alloc(bool, n);
    defer gpa.free(placed);
    @memset(placed, false);
    for (img.sections) |sec| if (sec.kind == .p and sec.pass == image_mod.decoder_pass) {
        image_mod.placeRows(prog, sec);
        for (0..sec.count) |r| for (0..asm_mod.layout.lanes) |l| {
            placed[asm_mod.layout.qOf(sec.addr + @as(u32, @intCast(r)), @intCast(l))] = true;
        };
    };
    var facts = try classify.build(gpa);
    defer facts.deinit();
    var tally: classify.Tally = .{};
    var q: usize = 0;
    while (q < n) {
        if (!placed[q]) {
            q += 1;
            continue;
        }
        const len = emu.bundleLen(prog[q]) orelse 1;
        const slice = prog[q..@min(q + len, n)];
        const c = classify.classify(gpa, &facts, slice);
        tally.add(c.kind);
        if (!summary) {
            try out.print("0x{x:0>4} {s:<8} {s:<12}", .{ q, @tagName(c.kind), c.facts });
            for (slice) |w| try out.print(" {x:0>8}", .{w});
            var line_buf: [disasm.LINE_MAX]u8 = undefined;
            if (disasm.disasmBundle(&line_buf, slice)) |k| try out.print("  {s}", .{line_buf[0..k]}) else |_| {}
            try out.writeByte('\n');
        }
        q += slice.len;
    }
    try tally.write(out, "image");
}

// ---------------------------------------------------------------------------
// Verb: forms
// ---------------------------------------------------------------------------

const check_params = clap.parseParamsComptime(
    \\-h, --help               show this help
    \\<str>
    \\
);

fn cmdCheck(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&check_params, gpa, args, "check", out, &iter);
    defer parsed.deinit();
    if (parsed.args.help != 0 or parsed.positionals[0] == null) {
        try out.writeAll("usage: x17 check <frames.jsonl>\n");
        return;
    }
    const path = parsed.positionals[0].?;
    const text = readFileMax(gpa, path, 256 * 1024 * 1024) catch |e| {
        try out.print("check: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
        return e;
    };
    defer gpa.free(text);
    const sum = try check_mod.checkAll(gpa, text, out);
    if (sum.disagree > 0 or sum.bad > 0) return error.Disagree;
}

fn cmdForms(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    _ = gpa;
    _ = args;
    try out.print("forms ({d}):\n", .{isa.forms.len});
    for (isa.forms) |f| {
        try out.print("  {s: <8}  mask=0x{x:0>8}  value=0x{x:0>8}\n", .{ f.name, f.mask, f.value });
    }
    try out.print("\nsub-forms ({d}):\n", .{isa.subforms.len});
    for (isa.subforms) |sf| {
        try out.print("  {s: <10}  {d}sy  base[0]=0x{x:0>8}\n", .{ sf.name, sf.syllables, sf.base[0] });
    }
}

const doc_params = clap.parseParamsComptime(
    \\-h, --help               show this help
    \\    --check <str>        compare with a checked-in reference; change nothing
    \\
);

fn cmdDoc(gpa: std.mem.Allocator, args: []const []const u8, out: *Writer) !void {
    var iter: SliceIter = .{};
    var parsed = try parseVerb(&doc_params, gpa, args, "doc", out, &iter);
    defer parsed.deinit();
    if (parsed.args.help != 0) {
        try out.writeAll("usage: x17 doc [--check docs/sm1/reference.md]\n");
        return;
    }
    const path = parsed.args.check orelse return doc.render(out);
    var buf: Writer.Allocating = .init(gpa);
    defer buf.deinit();
    try doc.render(&buf.writer);
    const have = readSource(gpa, path) catch |e| {
        try out.print("doc: cannot read '{s}': {s}\n", .{ path, @errorName(e) });
        return error.MissingFile;
    };
    defer gpa.free(have);
    if (!std.mem.eql(u8, have, buf.written())) {
        try out.print("doc: {s} is stale; regenerate with `x17 doc > {s}`\n", .{ path, path });
        return error.Unformatted;
    }
}
