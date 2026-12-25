//! The shapes and parts of the wide words' `{ a | b }` syntax, from wide.txt.

const std = @import("std");
const isa = @import("isa.zig");

pub const Range = struct { syll: u8, hi: u5, lo: u5, inverted: bool = false };

pub const Field = struct {
    name: []const u8,
    kind: isa.OperandKind,
    ranges: [3]Range = undefined,
    n: u8 = 0,

    pub fn width(f: *const Field) u8 {
        var w: u8 = 0;
        for (f.ranges[0..f.n]) |r| w += @as(u8, r.hi - r.lo) + 1;
        return w;
    }

    pub fn get(f: *const Field, words: []const u32) u32 {
        var v: u32 = 0;
        for (f.ranges[0..f.n]) |r| {
            const w = if (r.inverted) ~words[r.syll] else words[r.syll];
            v = v << (r.hi - r.lo + 1) | (w & maskOf(r)) >> r.lo;
        }
        return v;
    }

    pub fn put(f: *const Field, words: []u32, value: u32) void {
        var rest = value;
        var i: usize = f.n;
        while (i > 0) {
            i -= 1;
            const r = f.ranges[i];
            const part = if (r.inverted) ~rest else rest;
            words[r.syll] = (words[r.syll] & ~maskOf(r)) | (part << r.lo & maskOf(r));
            rest >>= r.hi - r.lo + 1;
        }
    }

    /// The field as a one-word operand, for the assembler's own checks and messages.
    pub fn operand(f: *const Field, part: []const u8) isa.Operand {
        return .{ .form = part, .name = f.name, .kind = f.kind, .lo = 0, .hi = f.width() - 1 };
    }
};

fn maskOf(r: Range) u32 {
    return @as(u32, 0xFFFF_FFFF) >> (31 - (r.hi - r.lo)) << r.lo;
}

pub const Part = struct {
    name: []const u8,
    fields: [12]Field = undefined,
    n: u8 = 0,

    pub fn list(p: *const Part) []const Field {
        return p.fields[0..p.n];
    }

    /// How many operands the text needs: those after the last one that is not 0 are left out.
    pub fn used(p: *const Part, words: []const u32) usize {
        var i: usize = p.n;
        while (i > 0 and p.fields[i - 1].get(words) == 0) i -= 1;
        return i;
    }
};

pub const Shape = struct {
    name: []const u8,
    syllables: u8,
    base: [isa.MAX_BUNDLE_SYLLABLES]u32 = @splat(0),
    fixed: [isa.MAX_BUNDLE_SYLLABLES]u32 = @splat(0),
    parts: [16]Part = undefined,
    n: u8 = 0,

    pub fn list(s: *const Shape) []const Part {
        return s.parts[0..s.n];
    }

    pub fn part(s: *const Shape, name: []const u8) ?*const Part {
        for (s.parts[0..s.n]) |*p| if (std.mem.eql(u8, p.name, name)) return p;
        return null;
    }

    fn matches(s: *const Shape, words: []const u32) bool {
        if (words.len != s.syllables) return false;
        for (words, s.fixed[0..words.len], s.base[0..words.len]) |w, mask, want| if (w & mask != want & mask) return false;
        return true;
    }

    /// The bits of syllable `i` that belong to a part.
    pub fn owned(s: *const Shape, i: usize) u32 {
        var mask: u32 = 0;
        for (s.list()) |*p| for (p.list()) |*f| for (f.ranges[0..f.n]) |r| {
            if (r.syll == i) mask |= maskOf(r);
        };
        return mask;
    }

    /// The bits of syllable `i` that no part has and that differ from their usual value.
    pub fn odd(s: *const Shape, words: []const u32, i: usize) u32 {
        return (words[i] ^ s.base[i]) & ~(s.owned(i) | s.fixed[i]);
    }

    /// The word with every part left out.
    pub fn empty(s: *const Shape) [isa.MAX_BUNDLE_SYLLABLES]u32 {
        var words = s.base;
        for (s.list()) |*p| for (p.list()) |*f| f.put(&words, 0);
        return words;
    }
};

pub fn byName(name: []const u8) ?*const Shape {
    for (shapes) |*s| if (std.mem.eql(u8, s.name, name)) return s;
    return null;
}

pub fn match(words: []const u32) ?*const Shape {
    for (shapes) |*s| if (s.matches(words)) return s;
    return null;
}

pub const shapes: []const Shape = blk: {
    @setEvalBranchQuota(8_000_000);
    const text = @embedFile("wide.txt");
    var out: [128]Shape = undefined;
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        var cols = std.mem.tokenizeAny(u8, line, "\t ");
        if (line[0] == '\t') {
            const s = &out[n - 1];
            s.parts[s.n] = parsePart(&cols);
            s.n += 1;
        } else {
            out[n] = parseShape(&cols);
            n += 1;
        }
    }
    const final = out[0..n].*;
    break :blk &final;
};

const Columns = std.mem.TokenIterator(u8, .any);

fn parseShape(comptime cols: *Columns) Shape {
    var s: Shape = .{ .name = cols.next().?, .syllables = number(cols.next().?) };
    s.base[0] = number(cols.next().?);
    s.fixed[0] = 0x1F;
    while (cols.next()) |c| {
        const eq = std.mem.indexOfAny(u8, c, "=:").?;
        const r = parseRange(c[0..eq]);
        if (c[eq] == '=') s.fixed[r.syll] |= maskOf(r);
        s.base[r.syll] |= @as(u32, number(c[eq + 1 ..])) << r.lo;
    }
    return s;
}

fn parsePart(comptime cols: *Columns) Part {
    var p: Part = .{ .name = cols.next().? };
    while (cols.next()) |c| {
        const eq = std.mem.indexOfScalar(u8, c, '=').?;
        var f: Field = .{ .name = c[1..eq], .kind = switch (c[0]) {
            's' => .s,
            'e' => .e,
            'R' => .r_reg,
            'A' => .a_reg,
            'p' => .p,
            '#' => .imm,
            '@' => .rel,
            '+' => .relu,
            else => @compileError("wide.txt: unknown kind in " ++ c),
        } };
        var ranges = std.mem.splitScalar(u8, c[eq + 1 ..], ',');
        while (ranges.next()) |r| {
            f.ranges[f.n] = parseRange(r);
            f.n += 1;
        }
        p.fields[p.n] = f;
        p.n += 1;
    }
    return p;
}

fn parseRange(comptime text: []const u8) Range {
    const inverted = text[0] == '~';
    const t = if (inverted) text[1..] else text;
    const dot = std.mem.indexOfScalar(u8, t, '.').?;
    const at = t[dot + 1 ..];
    const dash = std.mem.indexOfScalar(u8, at, '-');
    const hi = number(at[0 .. dash orelse at.len]);
    return .{
        .syll = if (t[0] == 'h') 0 else number(t[1..dot]),
        .hi = hi,
        .lo = if (dash) |d| number(at[d + 1 ..]) else hi,
        .inverted = inverted,
    };
}

fn number(comptime text: []const u8) comptime_int {
    return std.fmt.parseInt(u32, text, 0) catch @compileError("wide.txt: not a number: " ++ text);
}

test "no bit belongs to two parts, or to a part and the shape" {
    for (shapes) |*s| {
        var seen = s.fixed;
        for (s.list()) |*p| for (p.list()) |*f| for (f.ranges[0..f.n]) |r| {
            errdefer std.debug.print("{s} {s} syllable {d} [{d}:{d}]\n", .{ s.name, p.name, r.syll, r.hi, r.lo });
            try std.testing.expectEqual(0, seen[r.syll] & maskOf(r));
            seen[r.syll] |= maskOf(r);
        };
    }
}
