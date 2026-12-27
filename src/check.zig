//! `x17 check`: replay measured bundles through the emulator and compare.
//!
//! Input is JSON lines, one frame each: a bundle's words, the state before it ran and the
//! state silicon read back after it.  Every register or word the frame leaves out (or sets to
//! null) is unknown: the bundle runs twice from two different poison seeds, and an output that
//! moves between them depends on something unmeasured, so it is reported as such and not
//! compared.  A frame line:
//!
//!   {"q":"0x100","words":["0xca62468b"],"frame":"straight",
//!    "pre":{"s":[...16],"e":[...16],"r":[...16],"a":[...32],"p":[...16]},
//!    "post":{...same...},"known":{"s":"lo16"},
//!    "x_pre":{"0x200":5},"y_pre":{},"x_post":{},"y_post":{"0x80":7},
//!    "jump":null,"result":"done"}
//!
//! Values are JSON integers or "0x" strings.  `known` narrows a bank's compare mask ("lo16":
//! only the low 16 bits were read back).  `jump`, when present, is the taken offset in
//! syllables (null: fell through).  `clobbered` lists registers whose pre value the probe
//! overwrote before the bundle ran; they count as unmeasured.  A frame whose `result` is not
//! "done" is skipped.

const std = @import("std");
const emu = @import("emu");

const Writer = std.Io.Writer;
const Value = std.json.Value;

pub const Outcome = enum { agree, disagree, refused, skipped, bad };

pub const Summary = struct {
    agree: usize = 0,
    disagree: usize = 0,
    refused: usize = 0,
    skipped: usize = 0,
    bad: usize = 0,

    fn add(self: *Summary, o: Outcome) void {
        switch (o) {
            .agree => self.agree += 1,
            .disagree => self.disagree += 1,
            .refused => self.refused += 1,
            .skipped => self.skipped += 1,
            .bad => self.bad += 1,
        }
    }
};

const seeds = [2]u64{ 0x5EED_0001, 0x5EED_0002 };

const Bank = enum { s, e, r, a, p };
const banks = [_]Bank{ .s, .e, .r, .a, .p };

fn bankWidth(b: Bank) usize {
    return if (b == .a) 32 else 16;
}

fn fullMask(b: Bank) u32 {
    return switch (b) {
        .s => 0xFFFFFF,
        .e, .r, .a => 0xFFFF,
        .p => 1,
    };
}

fn getReg(st: *const emu.State, b: Bank, i: usize) u32 {
    return switch (b) {
        .s => st.s[i],
        .e => st.e[i],
        .r => st.r[i],
        .a => st.readA(i),
        .p => st.p[i],
    };
}

fn setReg(st: *emu.State, b: Bank, i: usize, v: u32) void {
    switch (b) {
        .s => st.s[i] = v & 0xFFFFFF,
        .e => st.e[i] = v & 0xFFFF,
        .r => st.r[i] = v & 0xFFFF,
        .a => st.a[i] = v & 0xFFFF,
        .p => st.p[i] = @intCast(v & 1),
    }
}

/// An integer or a "0x.." / decimal string; null for JSON null or anything else.
fn num(v: Value) ?u32 {
    return switch (v) {
        .integer => |i| if (i >= 0 and i <= 0xFFFFFFFF) @intCast(i) else null,
        .string => |s| parseNum(s),
        else => null,
    };
}

fn parseNum(s: []const u8) ?u32 {
    if (std.mem.startsWith(u8, s, "0x") or std.mem.startsWith(u8, s, "0X"))
        return std.fmt.parseInt(u32, s[2..], 16) catch null;
    return std.fmt.parseInt(u32, s, 10) catch null;
}

/// A bundle word: hex with or without "0x", or a JSON integer.
fn wordNum(v: Value) ?u32 {
    if (v == .string) {
        const s = v.string;
        const digits = if (std.mem.startsWith(u8, s, "0x") or std.mem.startsWith(u8, s, "0X")) s[2..] else s;
        return std.fmt.parseInt(u32, digits, 16) catch null;
    }
    return num(v);
}

fn field(obj: Value, name: []const u8) ?Value {
    if (obj != .object) return null;
    return obj.object.get(name);
}

fn bankMask(frame: Value, b: Bank) u32 {
    const known = field(frame, "known") orelse return fullMask(b);
    const k = field(known, @tagName(b)) orelse return fullMask(b);
    if (k == .string and std.mem.eql(u8, k.string, "lo16")) return fullMask(b) & 0xFFFF;
    return fullMask(b);
}

/// Whether the frame's `clobbered` list (e.g. ["s9","e1","R6"]) names this register: the probe
/// overwrote it after reading it, so the bundle ran on something else and its pre value is unknown.
fn clobbered(frame: Value, b: Bank, i: usize) bool {
    const list = field(frame, "clobbered") orelse return false;
    if (list != .array) return false;
    for (list.array.items) |item| {
        if (item != .string or item.string.len < 2) continue;
        const name = item.string;
        const bank: ?Bank = switch (std.ascii.toLower(name[0])) {
            's' => .s,
            'e' => .e,
            'r' => .r,
            'a' => .a,
            'p' => .p,
            else => null,
        };
        if (bank != b) continue;
        const k = std.fmt.parseInt(usize, name[1..], 10) catch continue;
        if (k == i) return true;
    }
    return false;
}

/// Poisoned state with the frame's measured pre values and memory on top.
fn buildState(gpa: std.mem.Allocator, frame: Value, q: usize, seed: u64) !emu.State {
    var st = emu.State{};
    errdefer st.deinit(gpa);
    st.poisonWith(seed);
    st.pc = q;
    if (field(frame, "pre")) |pre| for (banks) |b| {
        const arr = field(pre, @tagName(b)) orelse continue;
        if (arr != .array) continue;
        for (arr.array.items, 0..) |item, i| {
            if (i >= bankWidth(b)) break;
            if (clobbered(frame, b, i)) continue;
            if (num(item)) |v| setReg(&st, b, i, v);
        }
    };
    st.s[0] = 0;
    st.p[0] = 1;
    try putMem(gpa, &st, frame, "x_pre", .x);
    try putMem(gpa, &st, frame, "y_pre", .y);
    return st;
}

const Space = enum { x, y };

fn putMem(gpa: std.mem.Allocator, st: *emu.State, frame: Value, name: []const u8, space: Space) !void {
    const m = field(frame, name) orelse return;
    if (m != .object) return;
    var it = m.object.iterator();
    while (it.next()) |kv| {
        const addr = parseNum(kv.key_ptr.*) orelse continue;
        const v = num(kv.value_ptr.*) orelse continue;
        switch (space) {
            .x => try st.putX(gpa, addr, v),
            .y => try st.putY(gpa, addr, v),
        }
    }
}

fn words(gpa: std.mem.Allocator, frame: Value) ![]u32 {
    const arr = field(frame, "words") orelse return error.NoWords;
    if (arr != .array or arr.array.items.len == 0) return error.NoWords;
    const out = try gpa.alloc(u32, arr.array.items.len);
    errdefer gpa.free(out);
    for (arr.array.items, 0..) |item, i| out[i] = wordNum(item) orelse return error.NoWords;
    return out;
}

/// Writes one report line for the frame and returns its outcome.
pub fn checkFrame(gpa: std.mem.Allocator, frame: Value, out: *Writer) !Outcome {
    const q: usize = if (field(frame, "q")) |v| num(v) orelse 0 else 0;
    const name: []const u8 = if (field(frame, "frame")) |v| (if (v == .string) v.string else "-") else "-";
    try out.print("0x{x} {s}: ", .{ q, name });
    if (field(frame, "result")) |r| {
        if (r != .string or !std.mem.eql(u8, r.string, "done")) {
            try out.writeAll("skipped (silicon did not complete)\n");
            return .skipped;
        }
    }
    const ws = words(gpa, frame) catch {
        try out.writeAll("bad frame: no words\n");
        return .bad;
    };
    defer gpa.free(ws);

    var runs: [2]emu.State = undefined;
    var n_built: usize = 0;
    defer for (runs[0..n_built]) |*st| st.deinit(gpa);
    for (seeds, 0..) |seed, k| {
        runs[k] = try buildState(gpa, frame, q, seed);
        n_built += 1;
        emu.executeBundle(gpa, &runs[k], ws) catch |e| {
            try out.print("refused ({s})\n", .{@errorName(e)});
            return .refused;
        };
    }
    return compare(frame, &runs, out);
}

fn compare(frame: Value, runs: *const [2]emu.State, out: *Writer) !Outcome {
    var diffs: usize = 0;
    var unmeasured: usize = 0;
    if (field(frame, "post")) |post| for (banks) |b| {
        const arr = field(post, @tagName(b)) orelse continue;
        if (arr != .array) continue;
        const mask = bankMask(frame, b);
        for (arr.array.items, 0..) |item, i| {
            if (i >= bankWidth(b)) break;
            const want = (num(item) orelse continue) & mask;
            const got0 = getReg(&runs[0], b, i) & mask;
            const got1 = getReg(&runs[1], b, i) & mask;
            if (got0 != got1) {
                unmeasured += 1;
                try out.print("{s}{d}=? ", .{ @tagName(b), i });
            } else if (got0 != want) {
                diffs += 1;
                try out.print("{s}{d} x17=0x{x} silicon=0x{x} ", .{ @tagName(b), i, got0, want });
            }
        }
    };
    diffs += try compareMem(frame, "x_post", .x, runs, &unmeasured, out);
    diffs += try compareMem(frame, "y_post", .y, runs, &unmeasured, out);
    if (field(frame, "jump")) |j| {
        const want: ?i32 = switch (j) {
            .integer => |i| @intCast(i),
            else => null,
        };
        const got = runs[0].pending_jmp_offset;
        if (!std.meta.eql(want, got)) {
            diffs += 1;
            try out.print("jump x17={?d} silicon={?d} ", .{ got, want });
        }
    }
    if (diffs > 0) {
        try out.writeAll("DISAGREE\n");
        return .disagree;
    }
    if (unmeasured > 0) try out.writeAll("(? = depends on unmeasured state) ");
    try out.writeAll("agree\n");
    return .agree;
}

fn compareMem(frame: Value, name: []const u8, space: Space, runs: *const [2]emu.State, unmeasured: *usize, out: *Writer) !usize {
    const m = field(frame, name) orelse return 0;
    if (m != .object) return 0;
    var diffs: usize = 0;
    var it = m.object.iterator();
    while (it.next()) |kv| {
        const addr = parseNum(kv.key_ptr.*) orelse continue;
        const want = num(kv.value_ptr.*) orelse continue;
        var got: [2]?u32 = undefined;
        for (runs, 0..) |*st, k| got[k] = if (space == .x) st.getX(addr) else st.getY(addr);
        const tag: []const u8 = if (space == .x) "X" else "Y";
        if (!std.meta.eql(got[0], got[1])) {
            unmeasured.* += 1;
            try out.print("{s}:0x{x}=? ", .{ tag, addr });
        } else if (got[0] != want) {
            diffs += 1;
            try out.print("{s}:0x{x} x17={?x} silicon=0x{x} ", .{ tag, addr, got[0], want });
        }
    }
    return diffs;
}

/// Checks every non-blank line of `text`; a line that does not parse counts as bad.
pub fn checkAll(gpa: std.mem.Allocator, text: []const u8, out: *Writer) !Summary {
    var sum: Summary = .{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0) continue;
        var parsed = std.json.parseFromSlice(Value, gpa, line, .{}) catch {
            try out.writeAll("bad frame: not JSON\n");
            sum.add(.bad);
            continue;
        };
        defer parsed.deinit();
        sum.add(try checkFrame(gpa, parsed.value, out));
    }
    try out.print("{d} agree, {d} disagree, {d} refused, {d} skipped, {d} bad\n", .{ sum.agree, sum.disagree, sum.refused, sum.skipped, sum.bad });
    return sum;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;
const asm_mod = @import("asm");

fn runText(text: []const u8) !struct { sum: Summary, log: []u8 } {
    var buf: Writer.Allocating = .init(testing.allocator);
    errdefer buf.deinit();
    const sum = try checkAll(testing.allocator, text, &buf.writer);
    return .{ .sum = sum, .log = try buf.toOwnedSlice() };
}

fn ldiFrame(comptime post_s3: []const u8) []const u8 {
    return "{\"q\":\"0x100\",\"words\":[\"0xca62468b\"],\"frame\":\"t\",\"pre\":{},\"post\":{\"s\":[0,0,0," ++ post_s3 ++ "]},\"result\":\"done\"}";
}

test "the frame word is ldi s3, #0x1234" {
    const w = try asm_mod.assembleOne("ldi s3, #0x1234");
    try testing.expectEqual(@as(u32, 0xca62468b), w.slice()[0]);
}

test "check agrees with a matching post state and ignores unmeasured registers" {
    const r = try runText(ldiFrame("\"0x1234\""));
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.agree);
    try testing.expectEqual(@as(usize, 0), r.sum.disagree);
}

test "check reports a disagreeing register with both values" {
    const r = try runText(ldiFrame("\"0x1235\""));
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.disagree);
    try testing.expect(std.mem.indexOf(u8, r.log, "s3 x17=0x1234 silicon=0x1235") != null);
}

test "check marks outputs that depend on unmeasured state instead of comparing them" {
    // s1 is never written by the ldi, so with no pre value it is poison and differs per seed.
    const r = try runText("{\"words\":[\"0xca62468b\"],\"post\":{\"s\":[0,5]},\"result\":\"done\"}");
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.agree);
    try testing.expect(std.mem.indexOf(u8, r.log, "s1=?") != null);
}

test "check compares only the low 16 bits when known says lo16" {
    const r = try runText("{\"words\":[\"0xca62468b\"],\"pre\":{\"s\":[0,0,0,0,7]},\"post\":{\"s\":[0,0,0,\"0xff1234\",7]},\"known\":{\"s\":\"lo16\"},\"result\":\"done\"}");
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.agree);
}

test "check counts refused bundles, skipped frames and bad lines" {
    const r = try runText(
        \\{"words":["0xffffffff"],"result":"done"}
        \\{"words":["0xca62468b"],"result":"timeout"}
        \\not json
        \\{"result":"done"}
    );
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.refused);
    try testing.expectEqual(@as(usize, 1), r.sum.skipped);
    try testing.expectEqual(@as(usize, 2), r.sum.bad);
}

test "check reads bundle words as hex without a 0x prefix" {
    const r = try runText("{\"words\":[\"ca62468b\"],\"post\":{\"s\":[0,0,0,\"0x1234\"]},\"result\":\"done\"}");
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.agree);
}

test "check treats clobbered pre registers as unmeasured" {
    // alu s4 <- s3 + s3: with s3 clobbered, s4 depends on unmeasured state and is not compared.
    const w = try asm_mod.assembleOne("alu s4, s3, s3, #0");
    var buf: [256]u8 = undefined;
    const line = try std.fmt.bufPrint(&buf, "{{\"words\":[\"{x}\"],\"pre\":{{\"s\":[0,0,0,1]}},\"post\":{{\"s\":[0,0,0,1,99]}},\"clobbered\":[\"s3\"],\"result\":\"done\"}}", .{w.slice()[0]});
    const r = try runText(line);
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.agree);
    try testing.expect(std.mem.indexOf(u8, r.log, "s4=?") != null);
}

test "check compares memory writes and the jump" {
    const r = try runText("{\"words\":[\"0xca62468b\"],\"y_pre\":{\"0x80\":7},\"y_post\":{\"0x80\":8},\"jump\":null,\"result\":\"done\"}");
    defer testing.allocator.free(r.log);
    try testing.expectEqual(@as(usize, 1), r.sum.disagree);
    try testing.expect(std.mem.indexOf(u8, r.log, "Y:0x80 x17=7 silicon=0x8") != null);
}
