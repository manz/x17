//! x17 disassembler: bytes -> .sm source line(s).
//!
//! Given a bundle (1..7 syllables), walk the form and operand tables and
//! write a human-readable mnemonic with operands.  Single-syllable forms
//! dispatch via `isa.classify`; x17 bundles pick a sub-form by matching
//! S1/S2 class bits against the entries in `isa.subforms`.
//!
//! This is the reverse of the assembler's data-driven encoding: every
//! field read here comes from the same `Operand` table the assembler uses
//! to pack bits, so round-trip (assemble -> disasm) is byte-exact for any
//! form whose operand rows are complete.

const std = @import("std");
const isa = @import("isa");

pub const DisasmError = error{
    UnknownForm,
    BundleTooShort,
    BufferTooSmall,
};

/// Room for any line `disasmBundle` writes: a wide word with every bit set, written as its parts, is the longest.
pub const LINE_MAX = 512;

/// Disassemble one bundle into `out`; returns bytes written.  The written
/// text does NOT include a trailing newline so callers can decide.
///
/// A word that has a shape in wide.txt goes as its parts when no name says all of its bits.
pub fn disasmBundle(out: []u8, bundle: []const u32) DisasmError!usize {
    const shape = isa.wide.match(bundle) orelse return disasmNamed(out, bundle);
    if (disasmNamed(out, bundle)) |n| {
        if (comesBack(out[0..n], bundle)) return n;
    } else |_| {}
    return writeParts(out, shape, bundle);
}

fn comesBack(line: []const u8, bundle: []const u32) bool {
    return switch (asm_mod.assembleOneResult(line)) {
        .ok => |b| std.mem.eql(u32, b.slice(), bundle),
        else => false,
    };
}

fn disasmNamed(out: []u8, bundle: []const u32) DisasmError!usize {
    if (bundle.len == 0) return DisasmError.BundleTooShort;

    // Try a multi-syllable sub-form first: matchSubForm is strict enough
    // that a mismatch is not a false negative (it compares ALL non-operand
    // bits).  Fall through to the single-syllable form classifier only
    // when no sub-form claims the bundle AND the low5 is known to carry a
    // single-syllable form.
    if (bundle.len >= 2) {
        if (isa.matchSubForm(bundle)) |sf| return writeFormLine(out, sf.name, isa.operandsFor(sf.name), bundle);
        // S1[22:20] = 010 on a continue-shape x17: the 000 form plus `.stop`.
        if (bundle.len >= 3 and bundle[0] & 0x1F == 0x17 and bundle[1] & (7 << 20) == isa.STOP_ROW) {
            var b3 = [3]u32{ bundle[0], bundle[1] & ~isa.STOP_ROW, bundle[2] };
            if (isa.matchSubForm(&b3)) |sf| if (isa.stopCapable(sf)) {
                var name_buf: [64]u8 = undefined;
                const name = std.fmt.bufPrint(&name_buf, "{s}.stop", .{sf.name}) catch return DisasmError.BufferTooSmall;
                return writeFormLine(out, name, isa.operandsFor(sf.name), &b3);
            };
        }
    }

    // Any low5 we know is multi-syllable must have matched a sub-form above;
    // if it did not, the bundle is unknown.  Keeps us from printing a 1-syll
    // line for a partial x17/x19/alu11 bundle.
    const low5: u8 = @intCast(bundle[0] & 0x1F);
    if (low5 == 0x17 or low5 == 0x19 or low5 == 0x11) return DisasmError.UnknownForm;

    const f = isa.classify(bundle[0]) orelse {
        // One-word sub-forms (lde.hi, lde.arm) live in subforms.txt, not the form table.
        if (isa.matchSubForm(bundle[0..1])) |sf| if (sf.syllables == 1)
            return writeFormLine(out, sf.name, isa.operandsFor(sf.name), bundle[0..1]);
        return DisasmError.UnknownForm;
    };
    // lde with e index 0 is the A load (fact 829).
    if (std.mem.eql(u8, f.name, "lde") and (bundle[0] >> 26) & 0xF == 0)
        return writeFormLine(out, "lda", isa.operandsFor("lda"), bundle[0..1]);
    const ops = isa.operandsFor(f.name);
    // Bits the form's text can't carry: a one-word sub-form may name the word exactly (ldi.k6).
    const fixed = isa.nonOperandMask(ops, 0);
    if (bundle[0] & fixed != f.value & fixed) if (isa.matchSubForm(bundle[0..1])) |sf|
        return writeFormLine(out, sf.name, isa.operandsFor(sf.name), bundle[0..1]);
    return writeFormLine(out, f.name, ops, bundle);
}

fn disasmX17(out: []u8, bundle: []const u32) DisasmError!usize {
    if (bundle.len < 3) return DisasmError.BundleTooShort;
    const sf = isa.matchSubForm(bundle) orelse return DisasmError.UnknownForm;
    const ops = isa.operandsFor(sf.name);
    return writeFormLine(out, sf.name, ops, bundle);
}

/// A wide word as its parts, those with a bit set; the bits no part has come last, as `bits`, where they are not the usual ones.
fn writeParts(out: []u8, shape: *const isa.wide.Shape, bundle: []const u32) DisasmError!usize {
    var w = std.Io.Writer.fixed(out);
    parts(&w, shape, bundle) catch return DisasmError.BufferTooSmall;
    return w.end;
}

fn parts(w: *std.Io.Writer, shape: *const isa.wide.Shape, bundle: []const u32) !void {
    try w.print("{s} {{", .{shape.name});
    var sep: []const u8 = " ";
    for (shape.list()) |*p| {
        const n = p.used(bundle);
        if (n == 0) continue;
        try w.print("{s}{s}", .{ sep, p.name });
        for (p.list()[0..n], 0..) |*f, i| {
            var buf: [16]u8 = undefined;
            const len = formatOperand(&buf, f.operand(p.name), f.get(bundle));
            try w.print("{s}{s}", .{ if (i == 0) " " else ", ", buf[0..len] });
        }
        sep = " | ";
    }
    var rest: [isa.MAX_BUNDLE_SYLLABLES]u32 = undefined;
    var n: usize = 0;
    for (0..bundle.len) |i| {
        rest[i] = shape.odd(bundle, i);
        if (rest[i] != 0) n = i + 1;
    }
    if (n != 0) try w.print("{s}bits", .{sep});
    for (rest[0..n], 0..) |v, i| try w.print("{s}#0x{x}", .{ if (i == 0) " " else ", ", v });
    try w.writeAll(" }");
}

fn writeFormLine(
    out: []u8,
    name: []const u8,
    ops: []const isa.Operand,
    bundle: []const u32,
) DisasmError!usize {
    var cur: usize = 0;
    cur += printTo(out[cur..], "{s}", .{name});
    var shown: usize = 0;
    for (ops) |op| {
        if (op.isTie()) continue;
        if (op.isOptional() and op.syll < bundle.len and op.valueIn(bundle) == 0) continue;
        const sep: []const u8 = if (shown == 0) " " else ", ";
        shown += 1;
        cur += printTo(out[cur..], "{s}", .{sep});
        if (op.syll >= bundle.len) return DisasmError.BundleTooShort;
        const word = bundle[op.syll];
        const field = (word >> @as(u5, @intCast(op.lo))) & ((@as(u32, 1) << @as(u5, @intCast(op.width()))) - 1);
        // a4: the field is the index's top bits, head[31:30] its low two (fact 651)
        cur += if (op.kind == .a4)
            printTo(out[cur..], "#{d}", .{(field << 2) | (bundle[0] >> 30)})
        else if (op.kind == .eh)
            printTo(out[cur..], "e{d}", .{(field << 1) | (bundle[0] >> 31)})
        else if (op.kind == .ec)
            printTo(out[cur..], "e{d}", .{(field << 1) | (bundle[3] >> 31)})
        else
            formatOperand(out[cur..], op, field);
    }
    // e0 as a Y address is no register (fact 466, 468): say so where it is read.
    if (std.mem.eql(u8, name, "st.wr") and bundle.len >= 2 and (bundle[1] >> 17) & 0xF == 0)
        cur += printTo(out[cur..], "{s}", .{" ; e0 = the previous word's h[20:5], not a register"});
    return cur;
}

fn formatOperand(out: []u8, op: isa.Operand, field: u32) usize {
    return switch (op.kind) {
        .s => printTo(out, "s{d}", .{field}),
        .e => printTo(out, "e{d}", .{field}),
        .e8 => printTo(out, "e{d}", .{field + 8}),
        .r_reg => printTo(out, "R{d}", .{field}),
        .a_reg => printTo(out, "A{d}", .{field}),
        .p => printTo(out, "p{d}", .{field}),
        .imm, .rel, .relu, .rel4 => printTo(out, "#0x{x}", .{field}),
        .dest_ldi => blk: {
            if (field >= 16 and field <= 31) {
                break :blk printTo(out, "s{d}", .{field - 16});
            }
            break :blk printTo(out, "#0x{x}", .{field}); // raw for OPEN slots
        },
        .y_addr => printTo(out, "Y:0x{x}", .{field}),
        .a4 => printTo(out, "#{d}", .{field}), // only via writeFormLine, which adds head[31:30]
        .eh => printTo(out, "e{d}", .{field}), // only via writeFormLine, which adds head[31]
        .ec => printTo(out, "e{d}", .{field}), // only via writeFormLine, which adds w3[31]
    };
}

fn printTo(out: []u8, comptime fmt: []const u8, args: anytype) usize {
    const w = std.fmt.bufPrint(out, fmt, args) catch return 0;
    return w.len;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;
const asm_mod = @import("asm");

fn roundTrip(src: []const u8) ![]const u8 {
    const b = try asm_mod.assembleOne(src);
    var buf: [128]u8 = undefined;
    const n = try disasmBundle(&buf, b.slice());
    // Persist into a static via dupeZ-like trick: leak ok for tests.
    const out = try testing.allocator.dupe(u8, buf[0..n]);
    return out;
}

test "the x02 A-step forms take an optional trailing #k at w3[18:15] (567)" {
    try testing.expectError(error.AssemblyFailed, asm_mod.assembleOne("x02.aa A2, A1, R2, #0x2, A3, A4, #0x1"));
    _ = try asm_mod.assembleOne("x02.vc s0, A0, A2, A3, A1, s0, s0, s0, s0, #0x0, #0x0, #0x0, s0, s0, #0x0, #0x0, #0x0, #0x8, R2, A4, #0x1");
    for ([_][2][]const u8{
        .{ "x02.aa A2, A1, R2, #0x8, A3, A4, #0x5", "x02.aa A2, A1, R2, #0x8, A3, A4" },
    }) |k| {
        const with = try asm_mod.assembleOne(k[0]);
        const without = try asm_mod.assembleOne(k[1]);
        try testing.expectEqual(without.slice()[3] | 5 << 15, with.slice()[3]);
        for (k) |src| {
            const s = try roundTrip(src);
            defer testing.allocator.free(s);
            try testing.expectEqualStrings(src, s);
        }
    }
}

test "the mode-5 x02 forms take an optional trailing add source at w3[9:5] (962)" {
    const src = "x02.vc s0, A0, A2, A3, A1, s0, s0, s0, s0, #0x0, #0x0, #0x0, s0, s0, #0x0, #0x0, #0x0, #0x2, R2, A4";
    const with = try asm_mod.assembleOne(src);
    const without = try asm_mod.assembleOne(src[0 .. src.len - 4]);
    try testing.expectEqual(without.slice()[3] | 4 << 5, with.slice()[3]);
    const s = try roundTrip(src);
    defer testing.allocator.free(s);
    try testing.expectEqualStrings(src, s);
}

test "disasm rli" {
    const s = try roundTrip("rli R3, s5, #0x1234");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("rli R3, s5, #0x1234", s);
}

test "disasm ldi" {
    const s = try roundTrip("ldi s0, #0x1234");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("ldi s0, #0x1234", s);
}

test "disasm st.y" {
    const s = try roundTrip("st.y Y:0x200");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("st.y Y:0x200", s);
}

test "disasm alu" {
    const s = try roundTrip("alu s7, s2, s9, #0x16");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("alu s7, s2, s9, #0x16", s);
}

test "disasm x17.halt" {
    const s = try roundTrip("x17.halt");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.halt", s);
}

test "disasm x17.imm" {
    const s = try roundTrip("x17.imm s5, #0xBEE");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.imm s5, #0xbee", s);
}

test "disasm x17.alu" {
    const s = try roundTrip("x17.alu s1, s8, s2, #0, #3");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.alu s1, s8, s2, #0x0, #0x3", s);
}

test "disasm x17.agu" {
    const s = try roundTrip("x17.agu R5, e3, R2, #2");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.agu R5, e3, R2, #0x2", s);
}

test "disasm x17.e" {
    const s = try roundTrip("x17.e e5, s5, e9, e5, #0x0704");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.e e5, s5, e9, e5, #0x704", s);
}

test "disasm x17.ld" {
    const s = try roundTrip("x17.ld s5, s4, #2, e8, #1");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.ld s5, s4, #0x2, e8, #0x1", s);
}

test "disasm x17.alu05" {
    const s = try roundTrip("x17.alu05 s5, s3, s5, #0");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.alu05 s5, s3, s5, #0x0", s);
}

test "disasm x17.mve" {
    const s = try roundTrip("x17.mve e5, s4");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.mve e5, s4", s);
}

test "disasm x17.rsub" {
    const s = try roundTrip("x17.rsub s5, s3, #0xA, #5, #0");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.rsub s5, s3, #0xa, #0x5, #0x0", s);
}

test "disasm x17.xpm" {
    const s = try roundTrip("x17.xpm s5, #1");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("x17.xpm s5, #0x1", s);
}

test "disasm unknown bundle" {
    const bytes = [_]u32{0x1234_5678}; // low5 = 0x18, not in any form
    var buf: [64]u8 = undefined;
    try testing.expectError(DisasmError.UnknownForm, disasmBundle(&buf, &bytes));
}

test "disasm st.wr through e0 says e0 is no register" {
    const s = try roundTrip("st.wr #0x40, e0, s1");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("st.wr #0x40, e0, s1 ; e0 = the previous word's h[20:5], not a register", s);
}

test "disasm pc14 and x18.pnot round-trip silicon gate words" {
    const a = try roundTrip("pc14 p13, s7, #0xb, #0xc, #0x2, s7, #0x0, #0x14a3");
    defer testing.allocator.free(a);
    try testing.expectEqualStrings("pc14 p13, s7, #0xb, #0xc, #0x2, s7, #0x0, #0x14a3", a);
    const b = try roundTrip("x18.pnot p1, p5");
    defer testing.allocator.free(b);
    try testing.expectEqualStrings("x18.pnot p1, p5", b);
}

test "disasm prints the generic .stop suffix" {
    const a = try roundTrip("x17.ms.stop s0, #0x0, s5, e3, #0x1, #0x3, #0x0, R2, #0x1");
    defer testing.allocator.free(a);
    try testing.expectEqualStrings("x17.ms.stop s0, #0x0, s5, e3, #0x1, #0x3, #0x0, R2, #0x1", a);
    const b = try roundTrip("x17.sty.stop e5, #0x3, #0x0");
    defer testing.allocator.free(b);
    try testing.expectEqualStrings("x17.sty.stop e5, #0x3, #0x0", b);
}

test "a form with an operand on S1[22:20] takes no .stop" {
    try testing.expectError(error.AssemblyFailed, asm_mod.assembleOne("x17.ld.stop s1, e2"));
}

test "disasm one-word sub-forms" {
    const s = try roundTrip("lde.hi e2, #0x300");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("lde.hi e2, #0x300", s);
}

test "disasm lda round-trips the lde A form (829)" {
    const s = try roundTrip("lda A13, #0x14A0");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("lda A13, #0x14a0", s);
    const t = try roundTrip("lda A30, #0x1");
    defer testing.allocator.free(t);
    try testing.expectEqualStrings("lda A30, #0x1", t);
}

test "disasm lde.arm prints e8..e15" {
    const s = try roundTrip("lde.arm e11, #0x740");
    defer testing.allocator.free(s);
    try testing.expectEqualStrings("lde.arm e11, #0x740", s);
}

test "x19.xrd disassembles for every k & 3 (head[31:30] is part of the index, 651)" {
    var buf: [64]u8 = undefined;
    for ([_]u32{ 4, 5, 6, 7 }) |k| {
        var src: [32]u8 = undefined;
        const b = try asm_mod.assembleOne(try std.fmt.bufPrint(&src, "x19.xrd s3, #{d}", .{k}));
        const n = try disasmBundle(&buf, b.slice());
        var want: [32]u8 = undefined;
        try testing.expectEqualStrings(try std.fmt.bufPrint(&want, "x19.xrd s3, #{d}", .{k}), buf[0..n]);
    }
}

test "x17.styi disassembles with its post-increment target (658)" {
    var buf: [64]u8 = undefined;
    for ([_][]const u8{ "x17.styi e3, #0x3, #0x0, e12", "x17.styi e9, #0x5, #0x1, e9" }) |line| {
        const b = try asm_mod.assembleOne(line);
        const n = try disasmBundle(&buf, b.slice());
        try testing.expectEqualStrings(line, buf[0..n]);
    }
}

test "x03.tap round-trips, and a word whose tied fields disagree is not a tap" {
    const t = try roundTrip("x03.tap s3, #5, s7, s12, s11");
    defer testing.allocator.free(t);
    try testing.expectEqualStrings("x03.tap s3, #5, s7, s12, s11", t);
    var b = try asm_mod.assembleOne("x03.tap s3, #5, s7, s12, s11");
    b.words[5] ^= 1 << 9; // the fed-back lo is no longer sLo
    var buf: [128]u8 = undefined;
    if (disasmBundle(&buf, b.slice())) |n| {
        try testing.expect(!std.mem.startsWith(u8, buf[0..n], "x03.tap"));
    } else |_| {}
}

test "x18.ytap round-trips" {
    const t = try roundTrip("x18.ytap s3, e5, s7, s12, s11");
    defer testing.allocator.free(t);
    try testing.expectEqualStrings("x18.ytap s3, e5, s7, s12, s11", t);
}

test "x03.tapalu and x03.tapjrc round-trip (1238, 1216)" {
    for ([_][]const u8{ "x03.tapalu s3, #5, s7, s12, s11, s5, s6, s8, #0xe", "x03.tapjrc s3, #5, s7, s12, s11, p5, #0x1, #0x9, p14, e15" }) |line| {
        const t = try roundTrip(line);
        defer testing.allocator.free(t);
        try testing.expectEqualStrings(line, t);
    }
}

test "one-word 0x0B: every bit of a jmp, plog, ldi or ldy.m survives its text" {
    for ([_]struct { u32, []const u8 }{
        .{ 0x6040014B, "jmp #0x2, #0x8, #0xa" },
        .{ 0x340BD1CB, "plog p10, p0, p13, #0x7, #0xe" },
        .{ 0x0C1BD1CB, "plog p10, p0, p3, #0x7, #0xe, #0x1" },
        .{ 0xCA20012B, "ldi s1, #0x9" },
        .{ 0xD220012B, "ldi.k2 s1, #0x9" },
        .{ 0xF3A0002B, "ldi.k6 s13, #0x1" },
        .{ 0x8011200B, "aset0b s0, e0" },
        .{ 0xAB59BBAB, "ldy.m s10, R13, A19, e13, e13" },
        .{ 0x8030202B, "ldy.m s0, R0, A0, e0, e1, #0x1" },
    }) |c| {
        var buf: [64]u8 = undefined;
        const n = try disasmBundle(&buf, &.{c[0]});
        try testing.expectEqualStrings(c[1], buf[0..n]);
        const back = try asm_mod.assembleOne(c[1]);
        try testing.expectEqualSlices(u32, &.{c[0]}, back.slice());
    }
}

test "a wide word written as its parts assembles to the same bits, whatever they are" {
    var prng = std.Random.DefaultPrng.init(17);
    const random = prng.random();
    for (isa.wide.shapes) |*shape| for (0..200) |_| {
        var words: [isa.MAX_BUNDLE_SYLLABLES]u32 = undefined;
        const bundle = words[0..shape.syllables];
        for (bundle, 0..) |*w, i| w.* = (random.int(u32) & ~shape.fixed[i]) | (shape.base[i] & shape.fixed[i]);
        var buf: [1024]u8 = undefined;
        const n = try writeParts(&buf, shape, bundle);
        errdefer std.debug.print("{s}\n", .{buf[0..n]});
        const got = switch (asm_mod.assembleOneResult(buf[0..n])) {
            .ok => |b| b,
            .err => return error.DoesNotAssemble,
        };
        try std.testing.expectEqualSlices(u32, bundle, got.words[0..got.len]);
    };
}

test "a multiply beside a load of its own operand goes as parts (1167)" {
    const bundle = [_]u32{ 0x00000002, 0x0000A000, 0x00061170, 0x00000003, 0x00062858, 0x00004200 };
    var buf: [512]u8 = undefined;
    const n = try disasmBundle(&buf, &bundle);
    try std.testing.expect(std.mem.startsWith(u8, buf[0..n], "x02 {"));
    const got = asm_mod.assembleOneResult(buf[0..n]).ok;
    try std.testing.expectEqualSlices(u32, &bundle, got.words[0..got.len]);
}

test "x16.st2 and x16.mac take any s (0x16 goes by its S2 class alone)" {
    for ([_][3]u32{ .{ 0x16, 0x90040000, 0xE0256D0D }, .{ 0x16, 0x67D40000, 0xC003FDBE } }) |bundle| {
        var buf: [256]u8 = undefined;
        const n = try disasmBundle(&buf, &bundle);
        const got = asm_mod.assembleOneResult(buf[0..n]).ok;
        try std.testing.expectEqualSlices(u32, &bundle, got.words[0..got.len]);
    }
}

test "every wide word with all its bits set fits a line and comes back" {
    for (isa.wide.shapes) |*shape| {
        var words: [isa.MAX_BUNDLE_SYLLABLES]u32 = undefined;
        for (&words, shape.fixed, shape.base) |*w, fixed, base| w.* = ~fixed | (base & fixed);
        const bundle = words[0..shape.syllables];
        var buf: [LINE_MAX]u8 = undefined;
        errdefer std.debug.print("{s}\n", .{shape.name});
        const n = try disasmBundle(&buf, bundle);
        const got = asm_mod.assembleOneResult(buf[0..n]).ok;
        try std.testing.expectEqualSlices(u32, bundle, got.words[0..got.len]);
    }
}
