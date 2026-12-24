//! One bundle: the noise-shaping words, the slots, then the writes a generic decode misses.  Also the
//! form table isa.classify names.

const std = @import("std");
const isa = @import("isa");
const testing = std.testing;

const noise_zig = @import("noise.zig");
const noiseShaping = noise_zig.noiseShaping;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const wordsEq = num_zig.wordsEq;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;
const execDld = scalar_zig.execDld;
const execLde = scalar_zig.execLde;
const execLdi = scalar_zig.execLdi;
const execLdy = scalar_zig.execLdy;
const execPlog = scalar_zig.execPlog;
const execPtst = scalar_zig.execPtst;
const execRli = scalar_zig.execRli;
const execRop = scalar_zig.execRop;
const execStx = scalar_zig.execStx;

const slots_zig = @import("slots.zig");
const executeSlots = slots_zig.executeSlots;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const x0e_zig = @import("x0e.zig");
const execLd0e = x0e_zig.execLd0e;

const x0f_zig = @import("x0f.zig");
const execStY = x0f_zig.execStY;

const x10_zig = @import("x10.zig");
const execAgu10r = x10_zig.execAgu10r;

const x11_zig = @import("x11.zig");
const execAlu11 = x11_zig.execAlu11;

const x17_zig = @import("x17.zig");
const execX17 = x17_zig.execX17;

const x19_zig = @import("x19.zig");
const execX19 = x19_zig.execX19;

/// Execute one bundle (1..7 syllables) against `state`.  Dispatches by
/// classifying the HEAD syllable with `isa.classify`.  Unknown or
/// not-yet-modelled forms return `UnknownForm` so the caller can tell.
/// isa.toml forms executeBundle serves by bit pattern before classify, or refuses (unmodelled).
const pattern_forms = [_][]const u8{ "bcc", "br", "jmp", "loop", "mv", "param", "pc14", "st1", "win32", "wr", "xst", "yagu", "ypair", "yrm", "ystm", "ytst", "zero" };

const Handler = *const fn (std.mem.Allocator, *State, []const u32) RunError!void;

/// A handler that reads only the head syllable.
fn onHead(comptime f: fn (std.mem.Allocator, *State, u32) RunError!void) Handler {
    return struct {
        fn run(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
            return f(gpa, state, bundle[0]);
        }
    }.run;
}

/// A head-only handler with no memory writes.
fn onHeadNoAlloc(comptime f: fn (*State, u32) RunError!void) Handler {
    return struct {
        fn run(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
            _ = gpa;
            return f(state, bundle[0]);
        }
    }.run;
}

/// named_forms resolved per isa.forms index once, so a slot dispatch is an array load, not a
/// string lookup.
pub const form_handlers: [isa.forms.len]?Handler = blk: {
    @setEvalBranchQuota(100000);
    var t: [isa.forms.len]?Handler = undefined;
    for (isa.forms, 0..) |f, i| t[i] = named_forms.get(f.name);
    break :blk t;
};

const named_forms = std.StaticStringMap(Handler).initComptime(.{
    .{ "ldi", onHead(execLdi) },
    .{ "rli", onHead(execRli) },
    .{ "rop", onHead(execRop) },
    .{ "lde", onHead(execLde) },
    .{ "ld0e", @as(Handler, execLd0e) },
    .{ "stx", onHead(execStx) },
    .{ "dld", onHeadNoAlloc(execDld) },
    .{ "ldy", onHead(execLdy) },
    .{ "ldy.r", onHead(execLdy) },
    .{ "ptst", onHead(execPtst) },
    .{ "plog", onHead(execPlog) },
    .{ "st.y", @as(Handler, execStY) },
    .{ "alu", onHead(execAlu) },
    .{ "x17", @as(Handler, execX17) },
    .{ "x19", @as(Handler, execX19) },
    .{ "alu11", @as(Handler, execAlu11) },
    .{ "agu10r", @as(Handler, execAgu10r) },
});

/// Where an x00 control 5 return lands with no call in flight (fact 1103).
pub const empty_link: usize = 0x2FB;

pub fn executeBundle(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    // 1381: the delay slot of a taken c0400668 runs, but its e writes do not land (the loop's
    // stores kept walking from the body's e3 on silicon; the slot's e3 only showed after the
    // fall-through run of the same bundle).
    if (state.slot1381) {
        state.slot1381 = false;
        const e_keep = state.e;
        try executeSlots(gpa, state, bundle);
        state.e = e_keep;
    } else {
        const patch = noiseShaping(state, bundle);
        if (patch == null or !patch.?.own) try executeSlots(gpa, state, bundle);
        if (patch) |tp| {
            tp.apply(state);
            if (tp.x) |c| try state.putX(gpa, c.a, c.v & M24);
        }
    }
    try afterSlots(state, bundle);
    // 1202: a slot read an A that a call or return moved to a value not yet modelled.
    if (state.a_undef_read != null) {
        state.a_undef_read = null;
        return RunError.UndefinedA;
    }
}

/// Writes a generic decode misses, on top of its own (word-exact).
fn afterSlots(state: *State, bundle: []const u32) RunError!void {
    // 1467 (mk278): 00200017 50010003 a0000044 also writes A6 <- 0 (silicon's A6 0x880 at 9c000016 00150000
    // .. is 0 at 80485fac, so 04003008 takes the band path again).
    if (wordsEq(bundle, &.{ 0x00200017, 0x50010003, 0xA0000044 })) state.setA(6, 0);
    // 1772 (kit 604): 04406014 c2000510 / 04418014 c2000528, 04406014 c2000518 / 04418014 c2000510 and
    // 04406014 c2000518 / x14 04406014 / 04418014 c20005xx: A<w1[6:3]> <- A<h[29:26]> + R<h[16:13]> +
    // A<w1[11:8]> (A1 the band, R3 / R12 the channel, A5 the window).
    if (bundle.len == 2 and (bundle[0] == 0x04406014 or bundle[0] == 0x04418014) and bundle[1] & ~@as(u32, 0x78) == 0xC2000500)
        state.setA((bundle[1] >> 3) & 0xF, (state.readA((bundle[0] >> 26) & 0xF) +% state.r[(bundle[0] >> 13) & 0xF] +% state.readA(5)) & 0xFFFF);
    // 1774 (kit 563, ck154, ck155): 100031c1 4e54058a .. sets p9 (0 at 5ac0028a and 1 at 00000018 c0000005 ..
    // for the second channel, 0 -> 1 with p all clear in the kit).  The loaded Y:[e4] was nonzero every time:
    // a test on it is OPEN (kit 605).
    if (wordsEq(bundle, &.{ 0x100031C1, 0x4E54058A, 0x00024280, 0x80000003, 0x00000081, 0x00001800, 0x00000000 })) state.p[9] = 1;
    // 1776 (kit 606, ck160): 005001d9 0002a038 .. sets p3 (both frames, p all 0 or 1, and the route), and
    // 4c402b0b then goes on into the noise-shaping block.  What it compares, if anything, is OPEN.
    if (wordsEq(bundle, &.{ 0x005001D9, 0x0002A038, 0x330060A6, 0xDA000280 })) state.p[3] = 1;
    // 1515 (mk365): 04000019 00058c00 00000008 29d20000 writes p6.  1557 (kits 405 - 410): p6 <- (R2 >=
    // 0x400, signed 16-bit), read before the bundle: 0x3FF -> 0, 0x400 -> 1, 0x8000 / 0xFFFF -> 0; R12,
    // Y:[e4], X and e4 leave it alone.  Which fields name R2 and the bound is OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x04000019, 0x00058C00, 0x00000008, 0x29D20000 })) state.p[6] = @intFromBool(sx16(state.r[2]) >= 0x400);
    // 1517 (mk371): 1de00017 00000a90 a0000098 sets p9 from p all clear (0000000f a0202828's e5 is rimm's e
    // slot, 1522).
    if (wordsEq(bundle, &.{ 0x1DE00017, 0x00000A90, 0xA0000098 })) state.p[9] = 1;
    // 1488 (mk330, mk333, mk334's split): 18000019 00045000 00000008 27a00000 writes p8 <- R12 != 0 (only R12
    // of s / e / A / R moved it; 1, 0x7FFF, 0x8000, 0xFFFF set it, 0 cleared a preset 1).  Only that word.
    if (wordsEq(bundle, &.{ 0x18000019, 0x00045000, 0x00000008, 0x27A00000 }))
        state.p[8] = @intFromBool(state.r[12] & 0xFFFF != 0);
    // 1486 (mk329, mk331): 9c029c95 30004219 writes p8 <- p8 | p3 (p3 alone set gave p3 1, p8 1; p8 alone
    // left p3 0).  Only that word.
    if (wordsEq(bundle, &.{ 0x9C029C95, 0x30004219 })) state.p[8] |= state.p[3];
    // 1487 (mk330, mk331): 882151c1 00000541 0380c0c0 40000000 00000060 00001800 00000000 writes p3 <- p7 &
    // p8 (p3 alone cleared it; p7 and p8 set it; seed-independent).
    if (wordsEq(bundle, &.{ 0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0 }))
        state.p[3] = state.p[7] & state.p[8];
    // 1483 (mk318): three words on the way to 0x1F87 read stream bits beside their own writes: 4005d6b6
    // 00140000 e0370005 1 bit, 00a75c02 20000110 0 03000000 40021028 e0020604 2 bits, 889dfc17 28280501
    // 00200580 1 bit (getb8 after each: 0x24, 0x48, 0x24 on 12 34 56 ..).  Where 4005d6b6 00140000 ..'s bit
    // lands is OPEN: taken and dropped here.
    if (wordsEq(bundle, &.{ 0x4005D6B6, 0x00140000, 0xE0370005 })) {
        _ = streamBits(state, 1) orelse return;
    }
    if (wordsEq(bundle, &.{ 0x889DFC17, 0x28280501, 0x00200580 })) {
        // 1795 (kit 611): the window shape lands in s5 (0, 0, 1, 1 on streams of 00, 55, AA, FF).
        state.s[5] = streamBits(state, 1) orelse return;
    }
    if (wordsEq(bundle, &.{ 0x00A75C02, 0x20000110, 0, 0x03000000, 0x40021028, 0xE0020604 })) {
        // 1791 (kit 611): the window sequence lands in s1.
        state.s[1] = streamBits(state, 2) orelse return;
    }
    // 1480 (mk312 - mk314, getb8 stubs on packet 0): three words read one stream bit each beside their p
    // writes.  c0a294b4 42000043 writes p4 <- !bit and s5 <- bit (stream 00: p4 1, s5 0; ff: p4 0, s5 1);
    // 01764c02 00000118 00002000 01800000 00001028 e0020000 writes p1 <- !bit (00: 1, ff: 0); 4400040d reads
    // one bit too (A15 0x24 after it), read as p1 <- !bit by 01764c02 00000118 ..'s (OPEN: its polarity is
    // unmeasured).  No other p moved.
    if (wordsEq(bundle, &.{ 0xC0A294B4, 0x42000043 })) {
        const bit = streamBits(state, 1) orelse return;
        state.p[4] = @intFromBool(bit == 0);
        state.s[5] = bit;
    }
    if (wordsEq(bundle, &.{ 0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000 }) or
        wordsEq(bundle, &.{0x4400040D}))
    {
        const bit = streamBits(state, 1) orelse return;
        state.p[1] = @intFromBool(bit == 0);
    }
    // 1716 (kit 577): the same word with another p, 4800040d's p2 and 5400040d's p5 <- !bit.
    if (wordsEq(bundle, &.{0x4800040D}) or wordsEq(bundle, &.{0x5400040D})) {
        const bit = streamBits(state, 1) orelse return;
        state.p[(bundle[0] >> 26) & 0xF] = @intFromBool(bit == 0);
    }
    // 1478 (mk310, mk311): 1c029538 00000002 8500c0c0 60000009 writes p3 <- p8 & p10, not 921's p8 alone:
    // after 0x423 / 3fc00012 2e080008 / 3fc00012 34080020's tsts (p6 / p7 / p10 <- A15 != 0 / 1 / 4) and 1c05d835
    // 300039b2's p8 <- p6 & p7, p3 was clear for A15 0, 1 and 4 only.  921's kit left p10 at whatever an
    // earlier kit had (the frame sets no p).  That p10 is the second operand is inferred from those eight
    // rows.
    if (wordsEq(bundle, &.{ 0x1C029538, 0x00000002, 0x8500C0C0, 0x60000009 })) {
        state.p[3] = state.p[8] & state.p[10];
    }
    // 1476 (mk309): 0d5001c3 00240040 18190000 00000000 00000000 80008030 writes e8 <- s3 and A12 <- s3 (s3's
    // seed 0x323 in both, e8 0x2EBF or 0 before) beside p8 <- 1. That s3 is the source is inferred from the
    // seed (no other register held 0x323).
    if (wordsEq(bundle, &.{ 0x0D5001C3, 0x00240040, 0x18190000, 0, 0, 0x80008030 })) {
        state.e[8] = state.s[3] & 0xFFFF;
        state.setA(12, state.s[3] & 0xFFFF);
    }
    // 1468 (mk280, mk281): 0007f800 36400000 .. writes R3 <- e1 (e1 0x77, e2 0x66: 0x77; the old R3 does not
    // enter) on top of A1 <- 0xFF.  With p9 set its frame never came back: refused.
    if (wordsEq(bundle, &.{ 0x0007F800, 0x36400000, 0x00000000, 0x60100003, 0x90200020, 0x06200008, 0x00000000 })) {
        if (state.p[9] != 0) return RunError.UnknownForm;
        state.r[3] = state.e[1];
    }
}

test "every isa.toml form has a handler or a bit-pattern row" {
    for (isa.forms) |f| {
        const listed = for (pattern_forms) |n| {
            if (std.mem.eql(u8, n, f.name)) break true;
        } else false;
        if (named_forms.get(f.name) == null and !listed) {
            std.debug.print("form {s} has no handler\n", .{f.name});
            return error.TestUnexpectedResult;
        }
    }
}

test "0007f800 36400000 ..: R3 <- e1, A1 <- 0xFF (1468, mk280, mk281)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x77;
    state.e[2] = 0x66;
    state.r[3] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x0007F800, 0x36400000, 0x00000000, 0x60100003, 0x90200020, 0x06200008, 0x00000000 });
    try testing.expectEqual(@as(u32, 0x77), state.r[3]);
    try testing.expectEqual(@as(u32, 0xFF), state.readA(1));
}

test "c0a294b4 42000043 / 01764c02 00000118 .. / 4400040d read one stream bit into an inverted p (1480, mk313, mk314)" {
    for ([_]u8{ 0x00, 0xFF }) |byte| {
        const bit: u32 = byte & 1;
        var state = State{};
        defer state.deinit(testing.allocator);
        state.stream_on = true;
        try state.queueStream(testing.allocator, &.{byte});
        try executeBundle(testing.allocator, &state, &.{ 0xC0A294B4, 0x42000043 });
        try testing.expectEqual(@as(u8, @intCast(1 - bit)), state.p[4]);
        try testing.expectEqual(bit, state.s[5]);
        try executeBundle(testing.allocator, &state, &.{ 0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000 });
        try testing.expectEqual(@as(u8, @intCast(1 - bit)), state.p[1]);
        state.p[1] = @intCast(bit);
        try executeBundle(testing.allocator, &state, &.{0x4400040D});
        try testing.expectEqual(@as(u8, @intCast(1 - bit)), state.p[1]);
        try testing.expectEqual(@as(usize, 3), state.stream_bit);
    }
}

test "1c029538 00000002 .. / 0x443: p3 <- p8 & p10; the x00 jumps + 0x15A4 on p3 (1478, mk310, mk311)" {
    for (0..4) |m| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[8] = @intCast(m & 1);
        state.p[10] = @intCast(m >> 1);
        try executeBundle(testing.allocator, &state, &.{ 0x1C029538, 0x00000002, 0x8500C0C0, 0x60000009 });
        try testing.expectEqual(@as(u8, @intFromBool(m == 3)), state.p[3]);
        state.pending_jmp_offset = null;
        try executeBundle(testing.allocator, &state, &.{ 0, 0x56900000, 0, 0x60000003, 0x30000061, 0x00000010, 0 });
        try testing.expectEqual(if (m == 3) @as(?i32, 0x15A4) else null, state.pending_jmp_offset);
    }
}

test "0d5001c3 00240040 ..: e8 <- s3, A12 <- s3, p8 <- 1 (1476, mk309)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x323;
    state.e[8] = 0x2EBF;
    try executeBundle(testing.allocator, &state, &.{ 0x0D5001C3, 0x00240040, 0x18190000, 0, 0, 0x80008030 });
    try testing.expectEqual(@as(u32, 0x323), state.e[8]);
    try testing.expectEqual(@as(u32, 0x323), state.readA(12));
    try testing.expectEqual(@as(u8, 1), state.p[8]);
}

test "1400000f a0002000 / 00200017 50010003 ..: A10 <- 0, A6 <- 0 (1466, 1467, mk278)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(10, 0x2A0);
    state.setA(6, 0x880);
    try executeBundle(testing.allocator, &state, &.{ 0x1400000F, 0xA0002000 });
    try testing.expectEqual(@as(u32, 0), state.readA(10));
    try executeBundle(testing.allocator, &state, &.{ 0x00200017, 0x50010003, 0xA0000044 });
    try testing.expectEqual(@as(u32, 0), state.readA(6));
}

test "100031c1 4e54058a .. sets p9 (1774)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[4] = 0x12A6;
    try state.putY(testing.allocator, 0x12A6, 1);
    try executeBundle(testing.allocator, &state, &.{ 0x100031C1, 0x4E54058A, 0x00024280, 0x80000003, 0x00000081, 0x00001800, 0x00000000 });
    try testing.expectEqual(@as(u8, 1), state.p[9]);
}

test "00000003 00000000 .. sets p7, 9c029c95 30004219 ORs p3 into p8, 882151c1 00000541 .. writes p3 <- p7 & p8 (1485-1487)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120 });
    try testing.expectEqual(@as(u8, 1), state.p[7]);
    for ([_][4]u8{ .{ 0, 0, 0, 0 }, .{ 1, 0, 0, 0 }, .{ 0, 1, 0, 1 }, .{ 1, 1, 0, 1 }, .{ 1, 0, 1, 1 } }) |c| {
        // p7, p8, p3 in; p3 out after 9c029c95 30004219 then 882151c1 00000541 ...
        state.p[7] = c[0];
        state.p[8] = c[1];
        state.p[3] = c[2];
        try executeBundle(testing.allocator, &state, &.{ 0x9C029C95, 0x30004219 });
        try executeBundle(testing.allocator, &state, &.{ 0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0 });
        try testing.expectEqual(c[3] & c[0], state.p[3]);
    }
}

test "18000019 00045000 .. writes p8 <- R12 != 0 (1488)" {
    for ([_][3]u32{ .{ 0, 1, 0 }, .{ 1, 0, 1 }, .{ 0x8000, 0, 1 }, .{ 0xFFFF, 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[12] = c[0];
        state.p[8] = @intCast(c[1]);
        try executeBundle(testing.allocator, &state, &.{ 0x18000019, 0x00045000, 0x00000008, 0x27A00000 });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[8]);
    }
}

test "00a75c02 20000110 .. reads the window sequence into s1 (fact 1791, kit 611)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0x00, 0 }, .{ 0x55, 1 }, .{ 0xAA, 2 }, .{ 0xFF, 3 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.stream_on = true;
        try state.stream.append(gpa, @intCast(c[0]));
        state.s[1] = 0x123;
        try executeBundle(gpa, &state, &.{ 0x00A75C02, 0x20000110, 0x00000000, 0x03000000, 0x40021028, 0xE0020604 });
        try testing.expectEqual(c[1], state.s[1]);
    }
}

test "889dfc17 28280501 .. reads the window shape into s5 (fact 1795, kit 611)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0x7F, 0 }, .{ 0x80, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.stream_on = true;
        try state.stream.append(gpa, @intCast(c[0]));
        try executeBundle(gpa, &state, &.{ 0x889DFC17, 0x28280501, 0x00200580 });
        try testing.expectEqual(c[1], state.s[5]);
    }
}
