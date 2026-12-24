//! How far each P bundle's decode is measured: MEASURED when every non-zero syllable of the
//! bundle is a word-exact literal of one fact block of the emulator (a block opens at a comment
//! that starts with a fact number, `// 1476 (mk309): ...`, and runs to the next one), UNKNOWN
//! when the emulator refuses it from a clean state, GENERIC otherwise (a family decode no kit
//! has checked on that word).
const std = @import("std");
const emu = @import("emu");

const sources = @import("emu_sources.zig").files;

pub const Kind = enum { measured, generic, unknown };

pub const Class = struct {
    kind: Kind,
    /// The fact block's label (its leading fact numbers) when measured.
    facts: []const u8 = "",
};

/// Literals too common to name a word (masks and sign bits).
const masks = [_]u32{ 0xFFFFFFFF, 0x00FFFFFF, 0x0000FFFF, 0x80000000, 0x7FFFFFFF, 0xFFFF0000 };

pub const Facts = struct {
    gpa: std.mem.Allocator,
    labels: std.ArrayList([]const u8) = .empty,
    /// word -> the first block naming it, chained through `next`.
    by_word: std.AutoHashMapUnmanaged(u32, std.ArrayList(u32)) = .empty,
    pairs: std.AutoHashMapUnmanaged(u64, void) = .empty,

    pub fn deinit(self: *Facts) void {
        self.labels.deinit(self.gpa);
        var it = self.by_word.valueIterator();
        while (it.next()) |l| l.deinit(self.gpa);
        self.by_word.deinit(self.gpa);
        self.pairs.deinit(self.gpa);
    }

    fn add(self: *Facts, word: u32, blk: u32) !void {
        for (masks) |m| if (word == m) return;
        const key = (@as(u64, word) << 32) | blk;
        if ((try self.pairs.getOrPut(self.gpa, key)).found_existing) return;
        const e = try self.by_word.getOrPut(self.gpa, word);
        if (!e.found_existing) e.value_ptr.* = .empty;
        try e.value_ptr.append(self.gpa, blk);
    }

    fn has(self: *const Facts, word: u32, blk: u32) bool {
        return self.pairs.contains((@as(u64, word) << 32) | blk);
    }

    /// The block whose literals cover every non-zero syllable of `bundle`, if any.
    pub fn block(self: *const Facts, bundle: []const u32) ?u32 {
        var lead: ?u32 = null;
        for (bundle) |w| if (w != 0) {
            lead = w;
            break;
        };
        const blocks = self.by_word.get(lead orelse return null) orelse return null;
        outer: for (blocks.items) |b| {
            for (bundle) |w| if (w != 0 and !self.has(w, b)) continue :outer;
            return b;
        }
        return null;
    }
};

/// The label of a fact comment (`1476`, `1110, 1111`), or null for any other line.
fn factLabel(line: []const u8) ?[]const u8 {
    const t = std.mem.trimStart(u8, line, " ");
    if (!std.mem.startsWith(u8, t, "// ")) return null;
    const body = t[3..];
    var n: usize = 0;
    while (n < body.len and std.ascii.isDigit(body[n])) n += 1;
    if (n < 3 or n > 4 or n == body.len) return null;
    if (body[n] != ' ' and body[n] != ',' and body[n] != ':' and body[n] != '(') return null;
    var end = n;
    while (end < body.len and body[end] != ':' and body[end] != '(') end += 1;
    return std.mem.trimEnd(u8, body[0..end], " ,");
}

/// Scan the emulator's code (comments and tests skipped) for its fact blocks' 8-digit literals.
pub fn build(gpa: std.mem.Allocator) !Facts {
    var texts: [sources.len][]const u8 = undefined;
    for (sources, &texts) |s, *t| t.* = s.text;
    return buildFrom(gpa, &texts);
}

fn buildFrom(gpa: std.mem.Allocator, texts: []const []const u8) !Facts {
    var f: Facts = .{ .gpa = gpa };
    errdefer f.deinit();
    var cur: ?u32 = null;
    for (texts) |text| try scan(gpa, &f, text, &cur);
    return f;
}

/// Adds the fact blocks of one file; `cur` is the open block, which runs on into the next file.
fn scan(gpa: std.mem.Allocator, f: *Facts, text: []const u8, cur: *?u32) !void {
    var in_test = false;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (in_test) {
            if (std.mem.eql(u8, line, "}")) in_test = false;
            continue;
        }
        if (std.mem.startsWith(u8, line, "test \"")) {
            in_test = true;
            cur.* = null;
            continue;
        }
        if (factLabel(line)) |label| {
            try f.labels.append(gpa, label);
            cur.* = @intCast(f.labels.items.len - 1);
            continue;
        }
        const b = cur.* orelse continue;
        const code = if (std.mem.indexOf(u8, line, "//")) |i| line[0..i] else line;
        var i: usize = 0;
        while (i + 10 <= code.len) : (i += 1) {
            if (code[i] != '0' or (code[i + 1] != 'x' and code[i + 1] != 'X')) continue;
            if (i > 0 and std.ascii.isAlphanumeric(code[i - 1])) continue;
            const digits = code[i + 2 .. i + 10];
            if (i + 10 < code.len and (std.ascii.isHex(code[i + 10]) or code[i + 10] == '_')) continue;
            const w = std.fmt.parseInt(u32, digits, 16) catch continue;
            try f.add(w, b);
            i += 9;
        }
    }
}

pub fn classify(gpa: std.mem.Allocator, facts: *const Facts, bundle: []const u32) Class {
    if (facts.block(bundle)) |b| return .{ .kind = .measured, .facts = facts.labels.items[b] };
    var state = emu.State{};
    defer state.deinit(gpa);
    emu.executeBundle(gpa, &state, bundle) catch |e| if (e == error.UnknownForm) return .{ .kind = .unknown };
    return .{ .kind = .generic };
}

pub const Tally = struct {
    measured: usize = 0,
    generic: usize = 0,
    unknown: usize = 0,

    pub fn add(self: *Tally, k: Kind) void {
        switch (k) {
            .measured => self.measured += 1,
            .generic => self.generic += 1,
            .unknown => self.unknown += 1,
        }
    }

    pub fn total(self: Tally) usize {
        return self.measured + self.generic + self.unknown;
    }

    pub fn write(self: Tally, w: *std.Io.Writer, what: []const u8) !void {
        const n = self.total();
        const pc = struct {
            fn f(a: usize, b: usize) f64 {
                return if (b == 0) 0 else 100.0 * @as(f64, @floatFromInt(a)) / @as(f64, @floatFromInt(b));
            }
        }.f;
        try w.print("{s}: {d} bundles, {d} measured ({d:.1}%), {d} generic, {d} unknown\n", .{ what, n, self.measured, pc(self.measured, n), self.generic, self.unknown });
    }
};

test "fact blocks own their code literals, not their tests" {
    const text =
        \\    // 1476 (mk309): 0d5001c3 00240040 ..
        \\    if (std.mem.eql(u32, bundle, &.{ 0x0D5001C3, 0x00240040, 0, 0x80008030 })) {}
        \\    // continuation, no number
        \\    if (head == 0x618000EB) {} // 0x11111111 in a comment
        \\    // 1110, 1111: another
        \\    if (head == 0x40008003 and w & 0xFFFFFFFF == 0) {}
        \\test "x" {
        \\    _ = 0x22222222;
        \\}
        \\
    ;
    var f = try buildFrom(std.testing.allocator, &.{text});
    defer f.deinit();
    try std.testing.expectEqualStrings("1476", f.labels.items[f.block(&.{ 0x0D5001C3, 0x00240040, 0, 0x80008030 }).?]);
    try std.testing.expectEqual(@as(?u32, 0), f.block(&.{0x618000EB}));
    try std.testing.expectEqualStrings("1110, 1111", f.labels.items[f.block(&.{0x40008003}).?]);
    try std.testing.expectEqual(@as(?u32, null), f.block(&.{0x11111111}));
    try std.testing.expectEqual(@as(?u32, null), f.block(&.{0x22222222}));
    try std.testing.expectEqual(@as(?u32, null), f.block(&.{ 0x0D5001C3, 0x12345678 }));
    try std.testing.expectEqual(@as(?u32, null), f.block(&.{0xFFFFFFFF}));
}
