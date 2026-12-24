//! `x17 export`: x17 images, one per configure mode, as a host's run-list blob: what a host
//! uploads into the engine's SRAM, pass by pass, through its CPU view.
//!
//! Blob, all u32 little-endian: a mode count M, M offsets from the blob's start (0: no image for
//! that mode), then each mode's run list.
//!
//! Run list: a count word, the init-pass count N, with bit 31 set when the x17i's 18 descriptor
//! words follow (`.map` lines, fact 1188) and bit 30 set when a u32 entry q follows them (the
//! decoder's first P row times 4, for a decoder below row 0x40: the host writes it to +0x988,
//! fact 770).  Then N init passes and the decoder pass.  A pass is a u32 run count, then runs: a
//! u32 CPU address, a u32 byte length | width << 28, then the bytes (u32 cells for width 4, u16
//! for width 2, unpadded).  A pass's data runs come in file order, then its P runs (P last, so P
//! wins where both share SRAM bytes, fact 1195): one run per lane per P section, lane l of row r
//! at 0x22020000 + l * 0x4000 + 4r.
//!
//! X, Y and param words go through the x17i's table when it carries one (X through entries
//! 2..9, Y and param through 10..17; a section crossing an entry's edge splits into one run per
//! entry).  Without one, the mode's CPU view: X word a at 0x22030000 + 4a (24-bit, a < 0x1C00,
//! fact 653), Y word a at 0x22038000 + 2a (16-bit, below the mode's Y top, fact 960), param
//! Y:0xFD80..0xFD93 at 0x2203FF00 + 2(a - 0xFD80) (decoder pass only, fact 758).
//!
//! Refused, since a bad upload wedges the engine: an init pass not at row 0 (763) or reaching the
//! decoder's first row (both stay resident); a later decoder P section below its first row; P
//! past row 0xFFF (771); a row loaded twice in one pass; no init pass (the +0x984 arm needs
//! one); a `.mode` that disagrees with the mode given.

const std = @import("std");
const image = @import("image");
const asm_mod = @import("asm");
const memmap = asm_mod.memmap;

pub const sram_cpu: u32 = 0x22020000;
pub const lane_stride: u32 = 0x4000;
pub const x_cpu: u32 = 0x22030000;
pub const y_cpu: u32 = 0x22038000;
pub const param_cpu: u32 = 0x2203FF00;
pub const param_base: u32 = 0xFD80;
pub const param_end: u32 = 0xFD94;
pub const x_words: u32 = 0x1C00;
pub const p_rows: u32 = 0x1000;
pub const decoder_row: u32 = 0x40;
pub const has_table: u32 = 1 << 31;
pub const has_entry: u32 = 1 << 30;
pub const max_modes: usize = 8;
/// Descriptor words in a map section (fact 1188).
pub const map_entries: usize = 18;

/// The top of a mode's 16-bit Y (fact 960, entry 10's last block + 1).
pub fn yTop(mode: u8) ?u32 {
    return switch (mode) {
        0 => 0x2E80,
        1 => 0x1780,
        3 => 0x2280,
        5 => 0x1600,
        else => null,
    };
}

/// Why an image was refused.
pub const Diag = struct {
    buf: [256]u8 = undefined,
    len: usize = 0,

    pub fn msg(d: *const Diag) []const u8 {
        return d.buf[0..d.len];
    }

    fn fail(d: *Diag, comptime f: []const u8, args: anytype) error{Refused} {
        d.len = if (std.fmt.bufPrint(&d.buf, f, args)) |m| m.len else |_| d.buf.len;
        return error.Refused;
    }
};

const Error = error{ Refused, OutOfMemory };

const Out = struct {
    gpa: std.mem.Allocator,
    bytes: std.ArrayList(u8) = .empty,

    fn u32le(o: *Out, v: u32) !void {
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, v, .little);
        try o.bytes.appendSlice(o.gpa, &b);
    }

    fn u16le(o: *Out, v: u16) !void {
        var b: [2]u8 = undefined;
        std.mem.writeInt(u16, &b, v, .little);
        try o.bytes.appendSlice(o.gpa, &b);
    }

    /// One run: address, byte length | width << 28, the cells.
    fn run(o: *Out, addr: u32, width: u32, words: []const u32) !void {
        try o.u32le(addr);
        try o.u32le(@as(u32, @intCast(words.len * width)) | width << 28);
        for (words) |w| if (width == 4) try o.u32le(w) else try o.u16le(@intCast(w));
    }
};

const Pass = struct {
    id: u8,
    data: Out,
    p: Out,
    runs: u32 = 0,
    p_runs: u32 = 0,
    rows: std.AutoHashMapUnmanaged(u32, void) = .empty,
    top_row: ?u32 = null,

    fn deinit(p: *Pass) void {
        p.data.bytes.deinit(p.data.gpa);
        p.p.bytes.deinit(p.p.gpa);
        p.rows.deinit(p.data.gpa);
    }
};

fn passName(buf: []u8, id: u8) []const u8 {
    if (id == image.decoder_pass) return "decoder";
    return std.fmt.bufPrint(buf, "init pass {d}", .{id}) catch "init pass";
}

/// One x17i's run list for `mode` (caller frees).
pub fn runList(gpa: std.mem.Allocator, img: *const image.Image, mode: u8, d: *Diag) Error![]u8 {
    const table = try mapTable(img, mode, d);

    var passes: std.ArrayList(Pass) = .empty;
    defer {
        for (passes.items) |*p| p.deinit();
        passes.deinit(gpa);
    }
    var start: u32 = decoder_row;
    var nb: [32]u8 = undefined;
    for (img.sections, 0..) |s, i| {
        if (s.kind == .mode or s.kind == .map) {
            try headerSection(s, i, mode, d);
            continue;
        }
        const what = passName(&nb, s.pass);
        const pass = try passOf(gpa, &passes, s, what, d);
        if (s.kind == .p) {
            const first = pass.rows.count() == 0;
            if (s.pass == image.decoder_pass and first) start = s.addr;
            try pRuns(pass, s, what, first, start, d);
        } else if (table) |t| {
            if (s.kind == .param and s.pass != image.decoder_pass)
                return d.fail("{s}: param data outside the decoder pass", .{what});
            try placedRuns(pass, t, s, what, d);
        } else try presetRun(pass, s, what, mode, d);
    }

    var decoder: ?*Pass = null;
    var n_init: u32 = 0;
    for (passes.items) |*p| if (p.id == image.decoder_pass) {
        decoder = p;
    } else {
        n_init += 1;
    };
    const dec = decoder orelse return d.fail("no decoder pass", .{});
    if (n_init == 0) return d.fail("no init pass: the +0x984 arm needs one to answer it", .{});
    for (passes.items) |p| if (p.id != image.decoder_pass) if (p.top_row) |top| if (top >= start)
        return d.fail("init pass {d}: rows reach 0x{x}; the decoder starts at row 0x{x} and both stay resident, so an init pass stays below it", .{ p.id, top, start });

    return writeList(gpa, passes.items, dec, n_init, table, start);
}

/// The map table the image carries, if any; without one the mode's preset must be known.
fn mapTable(img: *const image.Image, mode: u8, d: *Diag) Error!?[]const u32 {
    var table: ?[]const u32 = null;
    var n_maps: usize = 0;
    for (img.sections) |s| if (s.kind == .map) {
        n_maps += 1;
        table = s.words;
    };
    if (n_maps > 1 or (table != null and table.?.len != map_entries))
        return d.fail("{d} map sections; one of {d} words is the format", .{ n_maps, map_entries });
    if (table == null and yTop(mode) == null)
        return d.fail("mode {d}: no Y map known (fact 960 has modes 0, 1, 3, 5) and no map section", .{mode});
    return table;
}

/// Checks a mode or map section; neither belongs to a pass.
fn headerSection(s: image.Section, i: usize, mode: u8, d: *Diag) Error!void {
    if (s.kind == .map) {
        if (s.pass != image.decoder_pass or s.addr != 0)
            return d.fail("section {d}: a map section is pass 0xFF, addr 0", .{i});
        return;
    }
    if (i != 0 or s.pass != image.decoder_pass or s.count != 0)
        return d.fail("section {d}: a mode section is first, pass 0xFF, count 0", .{i});
    if (s.addr != mode) return d.fail(".mode {d}, but the image is given as mode {d}", .{ s.addr, mode });
}

/// The pass section `s` belongs to, opened by its first P section, in load order.
fn passOf(gpa: std.mem.Allocator, passes: *std.ArrayList(Pass), s: image.Section, what: []const u8, d: *Diag) Error!*Pass {
    for (passes.items) |*p| if (p.id == s.pass) return p;
    if (s.kind != .p) return d.fail("{s}: data before its P section", .{what});
    if (passes.items.len > 0 and passes.items[passes.items.len - 1].id == image.decoder_pass)
        return d.fail("{s} after the decoder; the decoder loads last", .{what});
    if (s.pass != image.decoder_pass and s.pass != passes.items.len)
        return d.fail("{s} out of load order (expected init pass {d})", .{ what, passes.items.len });
    try passes.append(gpa, .{ .id = s.pass, .data = .{ .gpa = gpa }, .p = .{ .gpa = gpa } });
    return &passes.items[passes.items.len - 1];
}

/// The blob: flags and init count, the table and entry when they are not the defaults, then the
/// passes, the decoder last.
fn writeList(gpa: std.mem.Allocator, passes: []const Pass, dec: *const Pass, n_init: u32, table: ?[]const u32, start: u32) Error![]u8 {
    var o: Out = .{ .gpa = gpa };
    errdefer o.bytes.deinit(gpa);
    var flags: u32 = 0;
    if (table != null) flags |= has_table;
    if (start != decoder_row) flags |= has_entry;
    try o.u32le(n_init | flags);
    if (table) |t| for (t) |w| try o.u32le(w);
    if (start != decoder_row) try o.u32le(4 * start);
    for (passes) |p| if (p.id != image.decoder_pass) try emitPass(&o, &p);
    try emitPass(&o, dec);
    return o.bytes.toOwnedSlice(gpa);
}

fn emitPass(o: *Out, p: *const Pass) !void {
    try o.u32le(p.runs + p.p_runs);
    try o.bytes.appendSlice(o.gpa, p.data.bytes.items);
    try o.bytes.appendSlice(o.gpa, p.p.bytes.items);
}

fn pRuns(pass: *Pass, s: image.Section, what: []const u8, first: bool, start: u32, d: *Diag) Error!void {
    const rows = s.count;
    if (pass.id == image.decoder_pass and !first and s.addr < start)
        return d.fail("decoder P at row 0x{x}, below its entry row 0x{x}; the decoder stays at or above it", .{ s.addr, start });
    if (pass.id != image.decoder_pass and first and s.addr != 0)
        return d.fail("{s}: rows 0x{x}..0x{x}; an init pass loads at row 0 (763)", .{ what, s.addr, s.addr + rows -| 1 });
    if (s.addr + rows > p_rows)
        return d.fail("{s}: rows end at 0x{x}, past P's last row 0x{x} (771)", .{ what, s.addr + rows -| 1, p_rows - 1 });
    for (s.addr..s.addr + rows) |r| {
        const gop = try pass.rows.getOrPut(pass.data.gpa, @intCast(r));
        if (gop.found_existing) return d.fail("{s}: P rows 0x{x}.. loaded twice", .{ what, s.addr });
    }
    if (rows > 0) pass.top_row = @max(pass.top_row orelse 0, s.addr + rows - 1);
    for (0..4) |l| {
        try pass.p.u32le(sram_cpu + @as(u32, @intCast(l)) * lane_stride + 4 * s.addr);
        try pass.p.u32le(rows * 4 | 4 << 28);
        for (0..rows) |r| try pass.p.u32le(s.words[4 * r + l]);
        pass.p_runs += 1;
    }
}

fn spaceName(k: image.SectionKind) []const u8 {
    return switch (k) {
        .x => "X",
        .y => "Y",
        else => "param Y",
    };
}

fn checkWidth(s: image.Section, what: []const u8, bits: u5, d: *Diag) Error!void {
    for (s.words) |w| if (w >> bits != 0)
        return d.fail("{s}: {s}:0x{x}: a word wider than {d} bits", .{ what, if (s.kind == .x) "X" else "Y", s.addr, bits });
}

/// X / Y / param words through the x17i's own table: each word under exactly one live entry.
fn placedRuns(pass: *Pass, table: []const u32, s: image.Section, what: []const u8, d: *Diag) Error!void {
    const first: usize, const last: usize = if (s.kind == .x) .{ 2, 10 } else .{ 10, 18 };
    try checkWidth(s, what, if (s.kind == .x) 24 else 16, d);
    var i: u32 = 0;
    while (i < s.words.len) {
        const a = s.addr + i;
        var hits: usize = 0;
        var hit: memmap.Entry = undefined;
        for (table[first..last]) |w| {
            const e = memmap.decode(w);
            if (e.live and e.lo <= a and a <= e.hi) {
                hits += 1;
                hit = e;
            }
        }
        if (hits != 1)
            return d.fail("{s}: {s}:0x{x} is covered by {d} live entries of the x17i's table, not 1", .{ what, if (s.kind == .x) "X" else "Y", a, hits });
        const n: u32 = @min(@as(u32, @intCast(s.words.len)) - i, hit.hi - a + 1);
        const off = hit.at(a);
        if (off + hit.width * n > memmap.sram_bytes)
            return d.fail("{s}: {s}:0x{x}..0x{x} wraps past the SRAM's end", .{ what, if (s.kind == .x) "X" else "Y", a, a + n - 1 });
        try pass.data.run(sram_cpu + off, hit.width, s.words[i .. i + n]);
        pass.runs += 1;
        i += n;
    }
}

/// X / Y / param words through the mode's CPU view.
fn presetRun(pass: *Pass, s: image.Section, what: []const u8, mode: u8, d: *Diag) Error!void {
    const lo: u32, const hi: u32, const bits: u5, const cpu: u32, const width: u32 = switch (s.kind) {
        .x => .{ 0, x_words, 24, x_cpu +% 4 *% s.addr, 4 },
        .y => .{ 0, yTop(mode).?, 16, y_cpu +% 2 *% s.addr, 2 },
        else => blk: {
            if (pass.id != image.decoder_pass) return d.fail("{s}: param data outside the decoder pass", .{what});
            break :blk .{ param_base, param_end, 16, param_cpu +% 2 *% (s.addr -% param_base), 2 };
        },
    };
    if (s.addr < lo or s.addr + s.count > hi)
        return d.fail("{s}: {s}:0x{x}..0x{x} outside 0x{x}..0x{x} (mode {d})", .{ what, spaceName(s.kind), s.addr, s.addr + s.count -| 1, lo, hi - 1, mode });
    for (s.words) |w| if (w >> bits != 0)
        return d.fail("{s}: {s}:0x{x}: a word wider than {d} bits", .{ what, spaceName(s.kind), s.addr, bits });
    try pass.data.run(cpu, width, s.words);
    pass.runs += 1;
}

/// The blob: mode count, offsets, run lists (`lists[m]` null: no image for mode m).
pub fn blob(gpa: std.mem.Allocator, lists: []const ?[]const u8) ![]u8 {
    var o: Out = .{ .gpa = gpa };
    errdefer o.bytes.deinit(gpa);
    const head: u32 = @intCast(4 + 4 * lists.len);
    try o.u32le(@intCast(lists.len));
    var at: u32 = head;
    for (lists) |l| if (l) |b| {
        try o.u32le(at);
        at += @intCast(b.len);
    } else try o.u32le(0);
    for (lists) |l| if (l) |b| try o.bytes.appendSlice(gpa, b);
    return o.bytes.toOwnedSlice(gpa);
}

// ---------------------------------------------------------------------------
// Tests: the smallest legal image (one init pass, a decoder, one P row each) plus the section
// under test.
// ---------------------------------------------------------------------------

const testing = std.testing;
const zeros: [4]u32 = @splat(0);
const ones: [4]u32 = @splat(1);

fn sec(kind: image.SectionKind, pass: u8, addr: u32, words: []const u32) image.Section {
    return .{ .kind = kind, .pass = pass, .addr = addr, .count = if (kind == .p) @intCast(words.len / 4) else if (kind == .mode) 0 else @intCast(words.len), .words = words };
}

fn imageOf(secs: []const image.Section) image.Image {
    return .{ .sections = @constCast(secs), .words = &.{} };
}

fn listOf(secs: []const image.Section, mode: u8) ![]u8 {
    var d: Diag = .{};
    const im = imageOf(secs);
    return runList(testing.allocator, &im, mode, &d);
}

fn refusal(secs: []const image.Section, mode: u8, want: []const u8) !void {
    var d: Diag = .{};
    const im = imageOf(secs);
    try testing.expectError(error.Refused, runList(testing.allocator, &im, mode, &d));
    if (std.mem.indexOf(u8, d.msg(), want) == null) {
        std.debug.print("refusal: {s}\n", .{d.msg()});
        return error.TestUnexpectedResult;
    }
}

const dp = image.decoder_pass;
const base = [_]image.Section{ sec(.p, 0, 0, &zeros), sec(.p, dp, decoder_row, &zeros) };

fn word(b: []const u8, i: usize) u32 {
    return std.mem.readInt(u32, b[4 * i ..][0..4], .little);
}

fn has(b: []const u8, v: u32) bool {
    var w: [4]u8 = undefined;
    std.mem.writeInt(u32, &w, v, .little);
    return std.mem.indexOf(u8, b, &w) != null;
}

test "export: a .mode that agrees is taken, one that disagrees refused" {
    const l = try listOf(&.{ sec(.mode, dp, 3, &.{}), base[0], base[1] }, 3);
    testing.allocator.free(l);
    try refusal(&.{ sec(.mode, dp, 0, &.{}), base[0], base[1] }, 3, "mode 3");
}

test "export: Y stays inside the mode's range (fact 960)" {
    const y = [_]u32{0x1234};
    const l0 = try listOf(&.{ base[0], base[1], sec(.y, dp, 0x2E7F, &y) }, 0);
    testing.allocator.free(l0);
    const l3 = try listOf(&.{ base[0], base[1], sec(.y, dp, 0x227F, &y) }, 3);
    testing.allocator.free(l3);
    try refusal(&.{ base[0], base[1], sec(.y, dp, 0x2280, &y) }, 3, "outside");
    try refusal(&base, 2, "no Y map");
}

const opus_map = [_]u32{ 0, 0, 0x84007E00, 0x85809040, 0, 0, 0, 0, 0, 0, 0xC600BE00, 0, 0xC013F7FB, 0, 0, 0, 0, 0 };

test "export: an x17i's own map follows the flagged count and places X through it" {
    const x = [_]u32{ 0x111111, 0x222222 };
    const l = try listOf(&.{ base[0], base[1], sec(.x, dp, 0x1FFF, &x), sec(.map, dp, 0, &opus_map) }, 7);
    defer testing.allocator.free(l);
    try testing.expectEqual(@as(u32, 1 | has_table), word(l, 0));
    for (opus_map, 1..) |w, k| try testing.expectEqual(w, word(l, k));
    // X:0x1FFF at SRAM 0x10000 + 4 * 0x1FFF, X:0x2000 at 0x1E000: two runs.
    try testing.expect(has(l, sram_cpu + 0x10000 + 4 * 0x1FFF));
    try testing.expect(has(l, sram_cpu + 0x1E000));
    try refusal(&.{ base[0], base[1], sec(.y, dp, 0x3000, &.{1}), sec(.map, dp, 0, &opus_map) }, 7, "0 live entries");
    try refusal(&.{ base[0], base[1], sec(.map, dp, 0, opus_map[0..17]) }, 7, "map sections");
}

test "export: sparse P, rows loaded twice, P after the pass's data" {
    const twos: [8]u32 = @splat(2);
    const s1 = [_]image.Section{ base[0], sec(.p, dp, decoder_row, &ones), sec(.p, dp, 0x80, &twos) };
    const l = try listOf(&s1, 0);
    defer testing.allocator.free(l);
    try testing.expect(has(l, sram_cpu + 4 * 0x80));
    try refusal(&.{ base[0], sec(.p, dp, decoder_row, &ones), sec(.p, dp, decoder_row, &twos) }, 0, "loaded twice");
    try refusal(&.{ base[0], sec(.p, dp, decoder_row, &ones), sec(.p, dp, 0x3F, &zeros) }, 0, "stays at or above");
    const s2 = [_]image.Section{ base[0], sec(.p, dp, decoder_row, &ones), sec(.y, dp, 0x10, &.{0x1234}) };
    const l2 = try listOf(&s2, 0);
    defer testing.allocator.free(l2);
    var yw: [4]u8 = undefined;
    var pw: [4]u8 = undefined;
    std.mem.writeInt(u32, &yw, y_cpu + 2 * 0x10, .little);
    std.mem.writeInt(u32, &pw, sram_cpu + 4 * decoder_row, .little);
    try testing.expect(std.mem.indexOf(u8, l2, &yw).? < std.mem.indexOf(u8, l2, &pw).?);
}

test "export: a decoder below row 0x40 carries its entry q, after the map when both" {
    const l = try listOf(&base, 0);
    defer testing.allocator.free(l);
    try testing.expectEqual(@as(u32, 1), word(l, 0));
    const init4: [16]u32 = @splat(0);
    const low = try listOf(&.{ sec(.p, 0, 0, &init4), sec(.p, dp, 6, &ones) }, 0);
    defer testing.allocator.free(low);
    try testing.expectEqual(@as(u32, 1 | has_entry), word(low, 0));
    try testing.expectEqual(@as(u32, 24), word(low, 1));
    const both = try listOf(&.{ sec(.p, 0, 0, &init4), sec(.p, dp, 6, &ones), sec(.map, dp, 0, &opus_map) }, 7);
    defer testing.allocator.free(both);
    try testing.expectEqual(@as(u32, 1 | has_table | has_entry), word(both, 0));
    try testing.expectEqual(@as(u32, 24), word(both, 1 + map_entries));
    const init7: [28]u32 = @splat(0);
    try refusal(&.{ sec(.p, 0, 0, &init7), sec(.p, dp, 6, &ones) }, 0, "stays below");
}

test "export: the blob is a mode count, offsets (0: none) and the run lists" {
    const a = [_]u8{ 1, 2, 3, 4 };
    const b = [_]u8{ 5, 6, 7, 8, 9, 10, 11, 12 };
    const out = try blob(testing.allocator, &.{ &a, null, &b });
    defer testing.allocator.free(out);
    try testing.expectEqual(@as(u32, 3), word(out, 0));
    try testing.expectEqual(@as(u32, 16), word(out, 1));
    try testing.expectEqual(@as(u32, 0), word(out, 2));
    try testing.expectEqual(@as(u32, 20), word(out, 3));
    try testing.expectEqualSlices(u8, &(a ++ b), out[16..]);
}
