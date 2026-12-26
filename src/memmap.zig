//! sm1 memory maps (handbook chapter 12): the 18-word descriptor table the host writes before an
//! arm, the map lines a table is built from, and the configure modes as presets of those lines.
//!
//! A descriptor word (fact 1188):
//!
//!   [31] a      1: the entry is live
//!   [30] b      cell width: 1 = 2 bytes, 0 = 4 bytes
//!   [29] c      1: the entry is off
//!   [28:18]     base, in 0x100-byte units from the SRAM's start (host 0x22020000)
//!   [17:9]      last block, [8:0] first block; a block is 0x80 addresses
//!
//! Address `a` of a live entry lives at SRAM offset 0x100 * base + width * a (mod 128 KB).
//! Entries 2..9 map X and 10..17 map Y.  An address two live entries of its space cover stores
//! nowhere and reads 0.
//!
//! Entries 0 and 1 are P windows, the same word (fact 1195): with neither live the engine fetches
//! all of q0..0x7FFF; a live one fetches its blocks' q from q + 0x40 * base (mod 0x8000), b
//! ignored.  Outside every window, or under two, the fetch is undefined, and under a = 1 with
//! c = 1 nothing stores and the run never completes.
//!
//! Map lines take byuu's board format (bsnes's boards.bml, as a816.toml's `[map.N]`):
//!
//!   x address=0000-1fff base=0x10000
//!   y address=2e80-2eff base=0x1dd00 cells=4 entry=11
//!
//! `base` is the SRAM offset where the line's first address lands; left out, `compile` places
//! the line in free SRAM.  `cells` is 4 for X and 2 for Y unless given; `entry` is the next free
//! one of the line's space unless given.
//!
//! P, X and Y share one 128 KB SRAM (fact 1186), and x17 models it byte by byte under a table
//! (emu.Sram): a store writes its cell's bytes (fact 1191: 24 bits into a 4-byte cell, byte 3
//! kept; 16 bits into a 2-byte cell), and every line over those bytes sees them.  Lines that share
//! SRAM bytes, or land on the program's rows, are legal: `compile` warns and keeps them.

const std = @import("std");

pub const entries = 18;
pub const Table = [entries]u32;
pub const sram_bytes: u32 = 0x20000;
/// Addresses per block: entries cover whole blocks.
pub const block: u32 = 0x80;
/// Bytes of one P lane (0x1000 rows of 4 bytes); lane n starts at n * lane_bytes.
pub const lane_bytes: u32 = 0x4000;
pub const lanes: u32 = 4;
/// The host's ring and entry words sit at Y:0.. = SRAM 0x18000 (the host's protocol, chapter 11): a Y line
/// starting at address 0 with no base lands there.
pub const host_y_base: u32 = 0x18000;
/// Syllables P spans: q0..0x3FFF on SRAM 0..0xFFFF, q0x4000..0x7FFF on 0x10000..0x1FFFF, the same
/// lane layout in each half (fact 1195).
pub const p_syllables: u32 = 0x8000;
/// P bytes, 4 a syllable: a P line's base is one of them.
pub const p_bytes: u32 = 4 * p_syllables;
/// Most lines one map holds: 8 X entries and 8 Y entries.
pub const max_lines = 16;

pub const Space = enum {
    x,
    y,
    /// A P window (entries 0 and 1, fact 1195): addresses are syllables q, base the P byte
    /// offset (4 a syllable) LO is fetched from.
    p,

    pub fn firstEntry(s: Space) u8 {
        return switch (s) {
            .x => 2,
            .y => 10,
            .p => 0,
        };
    }
    pub fn lastEntry(s: Space) u8 {
        return switch (s) {
            .x => 9,
            .y => 17,
            .p => 1,
        };
    }
    pub fn name(s: Space) []const u8 {
        return switch (s) {
            .x => "X",
            .y => "Y",
            .p => "P",
        };
    }
    fn word(s: Space) []const u8 {
        return switch (s) {
            .x => "x",
            .y => "y",
            .p => "p",
        };
    }
};

/// One map line.
pub const Region = struct {
    space: Space,
    lo: u32,
    hi: u32,
    /// SRAM offset of `lo`; null until placed.
    base: ?u32 = null,
    /// 2 or 4; 0 takes the space's default (X 4, Y 2).
    cells: u8 = 0,
    entry: ?u8 = null,

    pub fn width(r: Region) u32 {
        return if (r.cells != 0) r.cells else if (r.space == .y) 2 else 4;
    }
    pub fn bytes(r: Region) u32 {
        return r.width() * (r.hi - r.lo + 1);
    }
    pub fn covers(r: Region, a: u32) bool {
        return a >= r.lo and a <= r.hi;
    }
};

/// Where the host keeps the parameter block: Y:0xFD80..0xFDFF at SRAM 0x1FF00, entry 12.
/// Every mode maps it; `compile` adds it to a map whose lines leave its block free.
pub const param = Region{ .space = .y, .lo = 0xFD80, .hi = 0xFDFF, .base = 0x1FF00, .entry = 12 };

/// A placed line's descriptor word.
pub fn encode(r: Region) u32 {
    const w = r.width();
    const start = (r.base.? + sram_bytes - (w * r.lo) % sram_bytes) % sram_bytes;
    const b: u32 = if (w == 2) 0x4000_0000 else 0;
    return 0x8000_0000 | b | (start / 0x100) << 18 | (r.hi / block) << 9 | (r.lo / block);
}

pub const Entry = struct {
    live: bool,
    width: u32,
    /// SRAM offset of address 0.
    origin: u32,
    lo: u32,
    hi: u32,

    pub fn at(e: Entry, a: u32) u32 {
        return (e.origin + e.width * a) % sram_bytes;
    }
};

pub fn decode(w: u32) Entry {
    return .{
        .live = w >> 31 == 1 and (w >> 29) & 1 == 0,
        .width = if ((w >> 30) & 1 == 1) 2 else 4,
        .origin = ((w >> 18) & 0x7FF) * 0x100,
        .lo = (w & 0x1FF) * block,
        .hi = (((w >> 9) & 0x1FF) + 1) * block - 1,
    };
}

pub fn spaceOf(i: usize) ?Space {
    return if (i <= 1) .p else if (i <= 9) .x else if (i <= 17) .y else null;
}

/// The SRAM offset where `space`:`addr` lives, or null where no live entry covers it or two do.
pub fn resolve(t: *const Table, space: Space, addr: u32) ?u32 {
    return if (cell(t, space, addr)) |c| c.off else null;
}

/// Where the engine fetches syllable q from under a table's P windows (fact 1195).
pub const PFetch = union(enum) {
    /// The physical q (its bytes per `pSramByte`).
    at: u32,
    /// Live windows exist and none covers q: undefined (silicon ends or runs away).
    outside,
    /// Two windows cover q: the address drops and the program runs away.
    doubled,
    /// An entry with a = 1 and c = 1: fetch delivers nothing usable, nothing stores, the run never
    /// completes (the pc creeps some 18 syllables on).
    stopped,
};

pub fn pFetch(t: *const Table, q: u32) PFetch {
    var hit: ?u32 = null;
    var any = false;
    for (t[0..2]) |w| {
        if (w >> 31 == 1 and (w >> 29) & 1 == 1) return .stopped;
        const e = decode(w);
        if (!e.live) continue;
        any = true;
        if (q < e.lo or q > e.hi) continue;
        if (hit != null) return .doubled;
        hit = (q + e.origin / 4) % p_syllables;
    }
    return if (hit) |h| .{ .at = h } else if (any) .outside else .{ .at = q % p_syllables };
}

/// Whether entries 0 and 1 leave fetch as the stock table does: all of q0..0x7FFF, unmoved.
pub fn pStock(t: *const Table) bool {
    return t[0] >> 31 == 0 and t[1] >> 31 == 0;
}

/// The SRAM offset of physical syllable q's byte 0 (fact 1195; lane n of a half at +0x4000n,
/// row 2(q/8) + q%2).
pub fn pSramByte(q: u32) u32 {
    const h = q % 0x4000;
    const lane = (h / 2) % 4;
    const row = 2 * (h / 8) + h % 2;
    return 0x10000 * (q / 0x4000 % 2) + lane * lane_bytes + row * 4;
}

/// A table's live lines, in entry order (out must hold max_lines).
pub fn lines(t: *const Table, out: []Region) []Region {
    var n: usize = 0;
    for (t, 0..) |w, i| {
        const s = spaceOf(i) orelse continue;
        const e = decode(w);
        if (!e.live) continue;
        out[n] = if (s == .p)
            .{ .space = .p, .lo = e.lo, .hi = e.hi, .base = (e.origin + 4 * e.lo) % p_bytes, .entry = @intCast(i) }
        else
            .{ .space = s, .lo = e.lo, .hi = e.hi, .base = e.at(e.lo), .cells = @intCast(e.width), .entry = @intCast(i) };
        n += 1;
    }
    return out[0..n];
}

// ---------------------------------------------------------------------------
// Presets: the configure modes (facts 960, 961), as map lines.
// ---------------------------------------------------------------------------

const mode0 = [_]Region{
    .{ .space = .x, .lo = 0, .hi = 0x1BFF, .base = 0x10000, .entry = 2 },
    .{ .space = .y, .lo = 0, .hi = 0x2E7F, .base = 0x18000, .entry = 10 },
    .{ .space = .y, .lo = 0x2E80, .hi = 0x2EFF, .base = 0x1DD00, .cells = 4, .entry = 11 },
    param,
};
const mode1 = [_]Region{
    .{ .space = .x, .lo = 0, .hi = 0x11FF, .base = 0x10000, .entry = 2 },
    .{ .space = .y, .lo = 0, .hi = 0x177F, .base = 0x18000, .entry = 10 },
    .{ .space = .y, .lo = 0x1780, .hi = 0x187F, .base = 0x1AF00, .cells = 4, .entry = 11 },
    param,
};
const mode3 = [_]Region{
    .{ .space = .x, .lo = 0, .hi = 0x1FFF, .base = 0x10000, .entry = 2 },
    .{ .space = .x, .lo = 0x2000, .hi = 0x20FF, .base = 0x1E000, .entry = 3 },
    .{ .space = .y, .lo = 0, .hi = 0x227F, .base = 0x18000, .entry = 10 },
    .{ .space = .y, .lo = 0x2400, .hi = 0x267F, .base = 0x1C500, .cells = 4, .entry = 11 },
    param,
};
/// Decoded from the host's setup only; its map is unmeasured.
const mode5 = [_]Region{
    .{ .space = .x, .lo = 0, .hi = 0x37F, .base = 0x10000, .entry = 2 },
    .{ .space = .y, .lo = 0, .hi = 0x15FF, .base = 0x18000, .entry = 10 },
    .{ .space = .y, .lo = 0x2000, .hi = 0x20FF, .base = 0x1AC00, .cells = 4, .entry = 11 },
    param,
};

/// Where `space`:`addr` lives: its cell's SRAM offset and width, or null where no live entry
/// covers it or two do.
pub const Cell = struct { off: u32, width: u32 };

pub fn cell(t: *const Table, space: Space, addr: u32) ?Cell {
    if (addr > 0xFFFF) return null;
    var hit: ?Cell = null;
    for (space.firstEntry()..@as(usize, space.lastEntry()) + 1) |i| {
        const e = decode(t[i]);
        if (!e.live or addr < e.lo or addr > e.hi) continue;
        if (hit != null) return null;
        hit = .{ .off = e.at(addr), .width = e.width };
    }
    return hit;
}

/// Bytes a store writes into a cell (fact 1191): 3 of a 4-byte cell, both of a 2-byte cell.
pub fn storeBytes(width: u32) u32 {
    return if (width == 4) 3 else 2;
}

/// A configure mode's lines, or null for a mode the host has no table for.
pub fn preset(mode: u8) ?[]const Region {
    return switch (mode) {
        0 => &mode0,
        1 => &mode1,
        3 => &mode3,
        5 => &mode5,
        else => null,
    };
}

/// A configure mode's table.
pub fn presetTable(mode: u8) ?Table {
    const regs = preset(mode) orelse return null;
    var m: Map = .{};
    if (compile(regs, 0, &m)) |_| unreachable;
    return m.table;
}

// ---------------------------------------------------------------------------
// Map lines
// ---------------------------------------------------------------------------

/// A line that does not parse: `at` and `len` locate the bad text in the line.
pub const LineError = struct {
    at: usize,
    len: usize,
    msg: []const u8,
    hint: []const u8,
};

pub const LineResult = union(enum) { ok: Region, err: LineError };

fn lineErr(at: usize, len: usize, msg: []const u8, hint: []const u8) LineResult {
    return .{ .err = .{ .at = at, .len = @max(len, 1), .msg = msg, .hint = hint } };
}

fn parseNum(text: []const u8, hex_default: bool) ?u32 {
    if (text.len == 0) return null;
    if (std.mem.startsWith(u8, text, "0x") or std.mem.startsWith(u8, text, "0X"))
        return std.fmt.parseInt(u32, text[2..], 16) catch null;
    return std.fmt.parseInt(u32, text, if (hex_default) 16 else 10) catch null;
}

/// One map line, `x address=0000-1fff [base=0x10000] [cells=4] [entry=2]`.  Addresses are hex as
/// in byuu's format (a 0x prefix is accepted); base, cells and entry are decimal unless 0x.
pub fn parseLine(text: []const u8) LineResult {
    var it = std.mem.tokenizeAny(u8, text, " \t");
    const head = it.next() orelse return lineErr(0, text.len, "empty map line", "write: x address=0000-1fff base=0x10000");
    const head_at = @intFromPtr(head.ptr) - @intFromPtr(text.ptr);
    const space: Space = if (std.ascii.eqlIgnoreCase(head, "x"))
        .x
    else if (std.ascii.eqlIgnoreCase(head, "y"))
        .y
    else if (std.ascii.eqlIgnoreCase(head, "p"))
        .p
    else
        return lineErr(head_at, head.len, "a map line starts with its space", "'x', 'y' or 'p' (a P window, fact 1195)");
    var r: Region = .{ .space = space, .lo = 0, .hi = 0 };
    var have_address = false;
    while (it.next()) |tok| {
        const at = @intFromPtr(tok.ptr) - @intFromPtr(text.ptr);
        const eq = std.mem.indexOfScalar(u8, tok, '=') orelse
            return lineErr(at, tok.len, "expected key=value", "keys: address, base, cells, entry");
        const key = tok[0..eq];
        const val = tok[eq + 1 ..];
        const val_at = at + eq + 1;
        if (std.mem.eql(u8, key, "address")) {
            const dash = std.mem.indexOfScalar(u8, val, '-') orelse
                return lineErr(val_at, val.len, "address is a range", "address=LO-HI in hex, e.g. address=0000-1fff");
            r.lo = parseNum(val[0..dash], true) orelse return lineErr(val_at, dash, "bad address", "addresses are hex, 0000..ffff");
            r.hi = parseNum(val[dash + 1 ..], true) orelse return lineErr(val_at + dash + 1, val.len - dash - 1, "bad address", "addresses are hex, 0000..ffff");
            have_address = true;
        } else if (std.mem.eql(u8, key, "base")) {
            r.base = parseNum(val, false) orelse return lineErr(val_at, val.len, "bad base", "base is an SRAM byte offset, e.g. base=0x10000");
        } else if (std.mem.eql(u8, key, "cells")) {
            if (space == .p) return lineErr(at, tok.len, "P lines take no cells", "a P window fetches whole syllables; its b bit is ignored (fact 1195)");
            const c = parseNum(val, false) orelse 0;
            if (c != 2 and c != 4) return lineErr(val_at, val.len, "cells is 2 or 4", "bytes per address: Y defaults to 2, X to 4 (fact 1188)");
            r.cells = @intCast(c);
        } else if (std.mem.eql(u8, key, "entry")) {
            const e = parseNum(val, false) orelse 0xFF;
            if (e > 17) return lineErr(val_at, val.len, "no such entry", "entries are 0..1 for P, 2..9 for X, 10..17 for Y");
            r.entry = @intCast(e);
        } else return lineErr(at, eq, "unknown key", "keys: address, base, cells, entry");
    }
    if (!have_address) return lineErr(head_at, text.len - head_at, "map line without an address", "add address=LO-HI, e.g. address=0000-1fff");
    return .{ .ok = r };
}

// ---------------------------------------------------------------------------
// Compiling lines into a table
// ---------------------------------------------------------------------------

pub const Map = struct {
    table: Table = @splat(0),
    lines: [max_lines]Region = undefined,
    n: usize = 0,
    /// Whether the parameter block line was added by compile.
    added_param: bool = false,
    /// Legal maps silicon runs, but whose lines overwrite each other or the program.
    warnings: [max_lines]Problem = undefined,
    n_warnings: usize = 0,

    pub fn warned(m: *const Map) []const Problem {
        return m.warnings[0..m.n_warnings];
    }

    fn warn(m: *Map, p: Problem) void {
        if (m.n_warnings < max_lines) {
            m.warnings[m.n_warnings] = p;
            m.n_warnings += 1;
        }
    }

    pub fn slice(m: *const Map) []const Region {
        return m.lines[0..m.n];
    }
};

pub const Problem = struct {
    /// The line at fault, an index into compile's `regs` (null: the parameter block compile added).
    line: ?usize,
    /// The line it collides with, same indexing, when there is one.
    other: ?usize = null,
    msg: []const u8,
    hint: []const u8,
    /// For collisions with the program: its last P row, with the four zero rows.
    p_row: u32 = 0,
};

fn overlapping(a_lo: u32, a_n: u32, b_lo: u32, b_n: u32) bool {
    return a_lo < b_lo + b_n and b_lo < a_lo + a_n;
}

/// Bytes of lane `l % 4` the program holds, in the SRAM's first half for l < 4 and its second
/// for l >= 4 (fact 1195): rows 0..p_rows-1, 4 bytes a row, rows 0x1000 on in the second half.
fn programSpan(l: u32, p_rows: u32) [2]u32 {
    const rows_in: u32 = if (l < lanes) @min(p_rows, 0x1000) else p_rows -| 0x1000;
    return .{ (l / lanes) * 0x10000 + (l % lanes) * lane_bytes, 4 * rows_in };
}

/// Build a table from map lines.  `p_rows` is how many P rows the program holds (0..p_rows-1 in
/// every lane, its zero rows included).  Lines without a base are placed: a Y line from address 0
/// at host_y_base, the rest first-fit in free SRAM from 0x10000 up, then from 0.  Returns null and
/// fills `out`, or the first problem.
pub fn compile(regs: []const Region, p_rows: u32, out: *Map) ?Problem {
    out.* = .{};
    if (regs.len > max_lines) return .{ .line = max_lines, .msg = "more lines than the table has entries", .hint = "2 P lines (entries 0..1), 8 X lines (2..9) and 8 Y lines (10..17)" };
    for (regs, 0..) |r, i| {
        if (lineProblem(r, i)) |pr| return pr;
        for (regs[0..i], 0..) |o, j| if (o.space == r.space and o.lo <= r.hi and r.lo <= o.hi)
            return .{ .line = i, .other = j, .msg = "two lines map the same addresses", .hint = "silicon drops every store to an address two entries cover (fact 1188)" };
        out.lines[i] = r;
    }
    out.n = regs.len;

    if (mapParam(regs, out)) |pr| return pr;
    if (numberEntries(out)) |pr| return pr;
    if (place(out, p_rows)) |pr| return pr;
    for (out.slice()) |r| out.table[r.entry.?] = encode(r);
    return null;
}

/// What is wrong with one line on its own.
fn lineProblem(r: Region, i: usize) ?Problem {
    if (r.lo > r.hi) return .{ .line = i, .msg = "address range runs backwards", .hint = "address=LO-HI with LO <= HI" };
    if (r.space == .p and r.hi >= p_syllables) return .{ .line = i, .msg = "syllable past q0x7FFF", .hint = "P spans q0..0x7FFF (fact 1195)" };
    if (r.hi > 0xFFFF) return .{ .line = i, .msg = "address past 0xFFFF", .hint = "the last-block field reaches block 0x1FF, address 0xFFFF" };
    if (r.lo % block != 0 or (r.hi + 1) % block != 0)
        return .{ .line = i, .msg = "range does not cover whole blocks", .hint = "an entry maps 0x80-address blocks: LO a multiple of 0x80, HI one below" };
    if (r.entry) |e| if (e < r.space.firstEntry() or e > r.space.lastEntry())
        return .{ .line = i, .msg = switch (r.space) {
            .x => "X lines take entries 2..9",
            .y => "Y lines take entries 10..17",
            .p => "P lines take entries 0..1",
        }, .hint = "entries 0..1 are P windows, 2..9 X, 10..17 Y (facts 1188, 1195)" };
    if (r.base) |b| {
        if (b % 0x100 != 0) return .{ .line = i, .msg = "base not a multiple of 0x100", .hint = "the descriptor holds the base in 0x100-byte units" };
        if (r.space == .p) {
            if (b >= p_bytes) return .{ .line = i, .msg = "base past P's 0x20000 bytes", .hint = "a P base is 4 * the syllable LO is fetched from, below 0x20000" };
        } else if (b + r.bytes() > sram_bytes) return .{ .line = i, .msg = "line runs past the 128 KB SRAM", .hint = "it would wrap onto P's lane 0; lower its base or its range" };
    }
    return null;
}

/// The parameter block, unless a line already maps some of it.
fn mapParam(regs: []const Region, out: *Map) ?Problem {
    var param_free = true;
    for (regs) |r| if (r.space == .y and r.lo <= param.hi and param.lo <= r.hi) {
        param_free = false;
    };
    if (param_free) {
        if (out.n == max_lines) return .{ .line = null, .msg = "no entry left for the parameter block", .hint = "Y:0xFD80..0xFDFF needs a Y entry; free one" };
        var p = param;
        for (regs) |r| if (r.entry == 12) {
            p.entry = null;
        };
        out.lines[out.n] = p;
        out.n += 1;
        out.added_param = true;
    }
    return null;
}

/// Entries: explicit ones first, then the lowest free of each space.
fn numberEntries(out: *Map) ?Problem {
    var taken: [entries]?usize = @splat(null);
    for (out.slice(), 0..) |r, i| if (r.entry) |e| {
        if (taken[e]) |j| return .{ .line = idx(out, i), .other = idx(out, j), .msg = "entry given twice", .hint = "each line takes its own entry; leave entry= out to number them" };
        taken[e] = i;
    };
    for (out.lines[0..out.n], 0..) |*r, i| if (r.entry == null) {
        var e = r.space.firstEntry();
        while (e <= r.space.lastEntry() and taken[e] != null) e += 1;
        if (e > r.space.lastEntry())
            return .{ .line = idx(out, i), .msg = switch (r.space) {
                .x => "no X entry left",
                .y => "no Y entry left",
                .p => "no P entry left",
            }, .hint = "X and Y have 8 entries each, P 2; merge adjacent lines" };
        r.entry = e;
        taken[e] = i;
    };
    return null;
}

/// Gives every line without a base its place in SRAM.
fn place(out: *Map, p_rows: u32) ?Problem {
    // A P window without a base fetches where it lies; P lines hold no SRAM of their own.
    for (out.lines[0..out.n]) |*r| if (r.space == .p and r.base == null) {
        r.base = 4 * r.lo;
    };
    // Placement: given bases first, then the host ring's, then first fit.
    for (out.slice(), 0..) |r, i| if (r.space != .p) if (r.base) |b| if (collision(out, i, b, r.bytes(), p_rows, true)) |pr| out.warn(pr);
    for (out.lines[0..out.n], 0..) |*r, i| if (r.base == null and r.space == .y and r.lo == 0) {
        if (collision(out, i, host_y_base, r.bytes(), p_rows, false)) |pr| {
            var q = pr;
            q.hint = "a Y line from address 0 holds the host's ring at SRAM 0x18000; give it a base";
            out.warn(q);
        }
        r.base = host_y_base;
    };
    for (out.lines[0..out.n], 0..) |*r, i| if (r.base == null) {
        r.base = firstFit(out, i, r.bytes(), p_rows) orelse return .{ .line = idx(out, i), .msg = "no free SRAM holds this line", .hint = "the program and the other lines leave no gap this size; shrink a line" };
    };
    return null;
}

/// The first free SRAM for line `i`'s `n` bytes, from 0x10000 up, then from 0.
fn firstFit(out: *const Map, i: usize, n: u32, p_rows: u32) ?u32 {
    var start: u32 = 0x10000;
    var k: u32 = 0;
    while (k < sram_bytes / 0x100) : (k += 1) {
        if (sramFreeAll(out, i, start, n, p_rows)) return start;
        start = (start + 0x100) % sram_bytes;
    }
    return null;
}

fn idx(m: *const Map, i: usize) ?usize {
    return if (m.added_param and i == m.n - 1) null else i;
}

fn sramFreeAll(m: *const Map, self_i: usize, start: u32, n: u32, p_rows: u32) bool {
    if (start + n > sram_bytes) return false;
    for (0..2 * lanes) |l| {
        const p = programSpan(@intCast(l), p_rows);
        if (p[1] != 0 and overlapping(start, n, p[0], p[1])) return false;
    }
    for (m.slice(), 0..) |o, j| {
        if (j == self_i or o.space == .p) continue;
        if (o.base) |b| if (overlapping(start, n, b, o.bytes())) return false;
    }
    return true;
}

/// Whether line i at [start, start+n) hits the program or another placed line.  `before`: only
/// lines ahead of it (the given-base pass, so each pair is reported once, from the later line).
fn collision(m: *const Map, i: usize, start: u32, n: u32, p_rows: u32, before: bool) ?Problem {
    for (0..2 * lanes) |l| {
        const p = programSpan(@intCast(l), p_rows);
        if (p[1] != 0 and overlapping(start, n, p[0], p[1]))
            return .{ .line = idx(m, i), .msg = "line lands on the program's P rows", .hint = "a store there rewrites code, seen 21 syllables on (fact 1191); move its base past the program's rows if that is not meant", .p_row = p_rows -| 1 };
    }
    for (m.slice(), 0..) |o, j| {
        if (j == i or (before and j > i) or o.space == .p) continue;
        if (o.base) |b| if (overlapping(start, n, b, o.bytes()))
            return .{ .line = idx(m, i), .other = idx(m, j), .msg = "two lines share SRAM bytes", .hint = "a store through one changes what the other reads (facts 1186, 1191); move a base if that is not meant" };
    }
    return null;
}

/// Write a table as `.map` lines a source can take back, each with its word and host range.
pub fn render(w_: *std.Io.Writer, t: *const Table) !void {
    var buf: [max_lines]Region = undefined;
    for (lines(t, &buf)) |r| {
        if (r.space == .p) {
            try w_.print(".map p address={x:0>4}-{x:0>4} base=0x{x:0>5} entry={d}  ; {X:0>8}, fetched from q{x:0>4}\n", .{
                r.lo, r.hi, r.base.?, r.entry.?, t[r.entry.?], r.base.? / 4,
            });
            continue;
        }
        const host = 0x2202_0000 + r.base.?;
        try w_.print(".map {s} address={x:0>4}-{x:0>4} base=0x{x:0>5} cells={d} entry={d}  ; {X:0>8}, host 0x{x:0>8}..0x{x:0>8}\n", .{
            r.space.word(), r.lo, r.hi, r.base.?, r.width(), r.entry.?, t[r.entry.?], host, host + r.bytes() - 1,
        });
    }
    for (t[0..2], 0..) |w, i| if (w >> 31 == 1 and (w >> 29) & 1 == 1)
        try w_.print("; entry {d} = {X:0>8}: a and c set, nothing stores and the run never completes (fact 1195)\n", .{ i, w });
}

// ---------------------------------------------------------------------------
// Tests: every word and placement below is measured on silicon (facts 960, 961, 1188, 1190).
// ---------------------------------------------------------------------------

const testing = std.testing;

test "the presets compile to the tables the host writes (960, 961)" {
    const want = [_]struct { mode: u8, w: [4]u32 }{
        .{ .mode = 0, .w = .{ 0x84006E00, 0, 0xC600B800, 0x848CBA5D } },
        .{ .mode = 1, .w = .{ 0x84004600, 0, 0xC6005C00, 0x8544602F } },
        .{ .mode = 3, .w = .{ 0x84007E00, 0x85808240, 0xC6008800, 0x84D49848 } },
        .{ .mode = 5, .w = .{ 0x84000C00, 0, 0xC6005600, 0x84B08240 } },
    };
    for (want) |c| {
        const t = presetTable(c.mode).?;
        try testing.expectEqual(c.w[0], t[2]);
        try testing.expectEqual(c.w[1], t[3]);
        try testing.expectEqual(c.w[2], t[10]);
        try testing.expectEqual(c.w[3], t[11]);
        try testing.expectEqual(@as(u32, 0xC013F7FB), t[12]);
        try testing.expect(pStock(&t));
    }
    try testing.expectEqual(@as(?Table, null), presetTable(2));
}

test "resolve lands where silicon put the marks (1188, 1190)" {
    const m0 = presetTable(0).?;
    try testing.expectEqual(@as(?u32, 0x1DD00), resolve(&m0, .y, 0x2E80));
    try testing.expectEqual(@as(?u32, 0x1DEFC), resolve(&m0, .y, 0x2EFF));
    try testing.expectEqual(@as(?u32, 0x1FF20), resolve(&m0, .y, 0xFD90));
    try testing.expectEqual(@as(?u32, null), resolve(&m0, .y, 0x2F00));
    const m3 = presetTable(3).?;
    try testing.expectEqual(@as(?u32, 0x1C500), resolve(&m3, .y, 0x2400));
    try testing.expectEqual(@as(?u32, 0x1C4FE), resolve(&m3, .y, 0x227F));
    try testing.expectEqual(@as(?u32, 0x17FFC), resolve(&m3, .x, 0x1FFF));
    try testing.expectEqual(@as(?u32, 0x1E000), resolve(&m3, .x, 0x2000));
    // A wide entry 10 over entry 12's block: Y:0xFD90 stores nowhere.
    var t = m0;
    t[10] = 0xC003FE00;
    try testing.expectEqual(@as(?u32, null), resolve(&t, .y, 0xFD90));
    // Flag c set, or a cleared: the entry is off; b cleared: 4-byte cells.
    t = m0;
    t[10] = 0xE600B800;
    try testing.expectEqual(@as(?u32, null), resolve(&t, .y, 0x100));
    t[10] = 0x8600B800;
    try testing.expectEqual(@as(?u32, 0x18400), resolve(&t, .y, 0x100));
}

test "the mono Opus lines compile to fact 1190's words" {
    const regs = [_]Region{
        (parseLine("x address=0000-1fff base=0x10000").ok),
        (parseLine("x address=2000-247f base=0x1d000").ok),
        (parseLine("y address=0000-25ff").ok),
    };
    var m: Map = .{};
    try testing.expectEqual(@as(?Problem, null), compile(&regs, 0x1000, &m));
    try testing.expectEqual(@as(u32, 0x84007E00), m.table[2]);
    try testing.expectEqual(@as(u32, 0x85409040), m.table[3]);
    try testing.expectEqual(@as(u32, 0xC6009600), m.table[10]);
    try testing.expectEqual(@as(u32, 0xC013F7FB), m.table[12]);
    try testing.expectEqual(@as(u32, 0), m.table[11]);
}

test "compile places a line without a base in free SRAM, past the program" {
    const regs = [_]Region{
        parseLine("y address=0000-25ff").ok,
        parseLine("x address=0000-247f").ok,
    };
    var m: Map = .{};
    // A short program (0x200 rows) leaves each lane's top free; X goes first fit from 0x10000.
    try testing.expectEqual(@as(?Problem, null), compile(&regs, 0x200, &m));
    try testing.expectEqual(@as(?u32, 0x18000), m.lines[0].base);
    // 0x9200 bytes fit nowhere above 0x10000 beside Y; the first gap is P lane 3's spare rows on.
    try testing.expectEqual(@as(?u32, 0xC800), m.lines[1].base);
    try testing.expectEqual(@as(?u32, 0xC800), resolve(&m.table, .x, 0));
}

test "compile warns about lines sharing SRAM or the program's rows, and keeps them (1191)" {
    var m: Map = .{};
    const warns = [_]struct { regs: []const Region, msg: []const u8 }{
        .{ .regs = &.{ parseLine("x address=0000-247f base=0x10000").ok, parseLine("y address=0000-00ff").ok }, .msg = "two lines share SRAM bytes" },
        .{ .regs = &.{parseLine("y address=0000-0fff base=0x400").ok}, .msg = "line lands on the program's P rows" },
    };
    for (warns) |c| {
        try testing.expectEqual(@as(?Problem, null), compile(c.regs, 0x1000, &m));
        try testing.expectEqual(@as(usize, 1), m.warned().len);
        try testing.expectEqualStrings(c.msg, m.warned()[0].msg);
    }
    try testing.expectEqual(@as(?u32, 0x400), resolve(&m.table, .y, 0));
}

test "compile refuses what no table can say" {
    var m: Map = .{};
    const cases = [_]struct { regs: []const Region, msg: []const u8 }{
        .{ .regs = &.{ parseLine("y address=0000-0fff").ok, parseLine("y address=0f80-10ff").ok }, .msg = "two lines map the same addresses" },
        .{ .regs = &.{parseLine("y address=0010-00ff").ok}, .msg = "range does not cover whole blocks" },
        .{ .regs = &.{parseLine("x address=0000-007f entry=10").ok}, .msg = "X lines take entries 2..9" },
        .{ .regs = &.{parseLine("x address=0000-007f base=0x1ff00").ok}, .msg = "line runs past the 128 KB SRAM" },
    };
    for (cases) |c| {
        const p = compile(c.regs, 0x1000, &m) orelse return error.TestExpectedProblem;
        try testing.expectEqualStrings(c.msg, p.msg);
    }
    // A Y line over the parameter block replaces it rather than colliding.
    const wide = [_]Region{parseLine("y address=fd80-fdff base=0x1ff00").ok};
    try testing.expectEqual(@as(?Problem, null), compile(&wide, 0, &m));
    try testing.expect(!m.added_param);
}

test "parseLine points at the bad text" {
    const r = parseLine("y address=0000-25ff cells=3");
    try testing.expectEqual(@as(usize, 26), r.err.at);
    try testing.expectEqualStrings("cells is 2 or 4", r.err.msg);
    try testing.expectEqualStrings("a map line starts with its space", parseLine("z address=0-1").err.msg);
    try testing.expectEqualStrings("unknown key", parseLine("x adress=0000-007f").err.msg);
}

test "P windows: entries 0 and 1 move fetch by base, cover whole blocks, union (1195)" {
    var t: Table = @splat(0);
    try testing.expectEqual(PFetch{ .at = 0x7FFF }, pFetch(&t, 0x7FFF));
    t[0] = 0x8000_0000 | 0x80 << 18 | 0x3F << 9; // q0..0x1FFF from q0x2000
    try testing.expectEqual(PFetch{ .at = 0x2000 }, pFetch(&t, 0));
    try testing.expectEqual(PFetch{ .at = 0x3FFF }, pFetch(&t, 0x1FFF));
    try testing.expectEqual(PFetch.outside, pFetch(&t, 0x2000));
    t[1] = 0x8000_0000 | 0x200 << 18 | 0x40 << 9 | 0x3F; // q0x1F80..0x207F, base wraps to itself
    try testing.expectEqual(PFetch{ .at = 0x2000 }, pFetch(&t, 0x2000));
    try testing.expectEqual(PFetch.doubled, pFetch(&t, 0x1F80));
    t[1] = 0xA000_0000;
    try testing.expectEqual(PFetch.stopped, pFetch(&t, 0x2000));
    // The upper half repeats the lane layout at 0x10000: q0x4040 is X:0x10 under mode 0.
    try testing.expectEqual(@as(u32, 0x100), pSramByte(0x100));
    try testing.expectEqual(@as(u32, 0x10040), pSramByte(0x4040));
    try testing.expectEqual(@as(u32, 0x14040), pSramByte(0x4042));
}

test "p lines compile to P windows, render back, and hold no SRAM (1195)" {
    var m: Map = .{};
    const regs = [_]Region{
        parseLine("p address=0000-1fff base=0x8000").ok,
        parseLine("p address=4000-407f").ok,
        parseLine("x address=0000-1bff base=0x10000").ok,
    };
    try testing.expectEqual(@as(?Problem, null), compile(&regs, 0x1000, &m));
    try testing.expectEqual(@as(usize, 0), m.warned().len);
    try testing.expectEqual(@as(u32, 0x8000_0000 | 0x80 << 18 | 0x3F << 9), m.table[0]);
    try testing.expectEqual(@as(u32, 0x8000_0000 | 0x80 << 9 | 0x80), m.table[1]);
    try testing.expectEqual(PFetch{ .at = 0x2000 }, pFetch(&m.table, 0));
    try testing.expectEqual(PFetch{ .at = 0x4000 }, pFetch(&m.table, 0x4000));
    try testing.expectEqual(PFetch.outside, pFetch(&m.table, 0x2000));
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try render(&out.writer, &m.table);
    try testing.expect(std.mem.startsWith(u8, out.written(),
        \\.map p address=0000-1fff base=0x08000 entry=0  ; 82007E00, fetched from q2000
        \\.map p address=4000-407f base=0x10000 entry=1  ; 80010080, fetched from q4000
        \\
    ));
    // A base that wraps past q0x7FFF is legal: q0x6000.. from 0x18000 runs q0..
    try testing.expectEqual(@as(?Problem, null), compile(&.{parseLine("p address=6000-7fff base=0x18000").ok}, 0, &m));
    try testing.expectEqual(PFetch{ .at = 0x6000 }, pFetch(&m.table, 0x6000));
    const bad = [_]struct { line: []const u8, msg: []const u8 }{
        .{ .line = "p address=0000-007f entry=2", .msg = "P lines take entries 0..1" },
        .{ .line = "p address=8000-807f", .msg = "syllable past q0x7FFF" },
        .{ .line = "p address=0000-007f base=0x20000", .msg = "base past P's 0x20000 bytes" },
    };
    for (bad) |c| {
        const p = compile(&.{parseLine(c.line).ok}, 0, &m) orelse return error.TestExpectedProblem;
        try testing.expectEqualStrings(c.msg, p.msg);
    }
    try testing.expectEqualStrings("P lines take no cells", parseLine("p address=0000-007f cells=2").err.msg);
}
