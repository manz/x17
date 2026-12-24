//! The writes a bundle makes after everything else it does.

const std = @import("std");
const testing = std.testing;

const blocks_zig = @import("blocks.zig");
const Pre1708 = blocks_zig.Pre1708;
const Pre1715 = blocks_zig.Pre1715;
const Pre1719 = blocks_zig.Pre1719;
const Pre1722 = blocks_zig.Pre1722;
const Pre1730 = blocks_zig.Pre1730;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;

const bundle_zig = @import("bundle.zig");
const scalar_zig = @import("scalar.zig");
const Jump = scalar_zig.Jump;
const jumpMode = scalar_zig.jumpMode;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const transform_zig = @import("transform.zig");
const Patch1614 = transform_zig.Patch1614;
const hi1748 = transform_zig.hi1748;
const put1748 = transform_zig.put1748;

/// The writes a bundle makes after everything else it does.  A rule adds itself where it reads its
/// values, and `finish` applies the ones added, last first, on every way out of the bundle.  Only the
/// full instance carries the word-exact rules' values.
pub fn Late(comptime full: bool) type {
    return struct {
        const Self = @This();
        set: std.EnumSet(LateRule) = .{},
        w000000020002a010: bool = false,
        x02_mul: u32 = undefined,
        v: if (full) LateValues else void = undefined,

        /// Adds a rule that needs no value.
        pub inline fn add(l: *Self, comptime rule: LateRule) void {
            l.set.insert(rule);
        }

        /// Adds a rule with what it read before the bundle ran.
        pub inline fn put(l: *Self, comptime rule: LateRule, v: @FieldType(LateValues, @tagName(rule))) void {
            l.set.insert(rule);
            @field(l.v, @tagName(rule)) = v;
        }

        inline fn has(l: *const Self, comptime rule: LateRule) bool {
            return l.set.contains(rule);
        }

        inline fn get(l: *const Self, comptime rule: LateRule) ?@FieldType(LateValues, @tagName(rule)) {
            return if (l.has(rule)) @field(l.v, @tagName(rule)) else null;
        }

        pub fn finish(l: *const Self, gpa: std.mem.Allocator, state: *State, bundle: []const u32) error{OutOfMemory}!void {
            if (l.has(.arm1379)) state.loop1379_count = (state.e[6] + 1) & 0xFFFF;
            if (l.has(.cnt1379)) {
                state.loop1379 = sx16(state.e[6]) > 0;
                state.loop1379_seen = true;
            }
            if (full) besideForms(l, state);
            if (l.has(.x17_jump)) class3Jump(state, bundle);
            if (full) {
                products(l, state);
                bandLoads(l, state, bundle);
                flagsAndCounts(l, state, bundle);
            }
            if (l.has(.a0)) state.setA(0, 0);
            if (full) stepsAndLoads(l, state, bundle);
            if (l.has(.x02_mul)) x02Product(state, bundle, l.x02_mul, l.w000000020002a010);
            if (l.has(.s0)) state.s[0] = 0;
            if (full) {
                routineWords(l, state, bundle);
                blockWords(l, state);
                groupLoop(l, state);
                try ringAndEscape(l, gpa, state);
            }
        }
    };
}

/// 1007 to 1009, 1283, 1844: a 0x16 or 0x17 bundle whose S2 is of class 3 also jumps to q + sx11(S2[24:14]) on
/// p<S1[6:3]> as it was before the bundle, always with that field 0.  An offset of 0 is no such jump: 648's stop
/// form has it.
pub fn class3Jumps(state: *const State, bundle: []const u32) bool {
    if (bundle.len != 3 or bundle[0] & 0x1E != 0x16 or bundle[2] >> 29 != 3) return false;
    const k: u32 = (bundle[1] >> 3) & 0xF;
    return (bundle[2] >> 14) & 0x7FF != 0 and (k == 0 or state.p[k] != 0);
}

/// 1873: a 0x17 bundle whose S2 is of class 2 jumps to the same q + sx11(S2[24:14]) by S2[13:9], the plain jmp's
/// mode, on p<{S2[0], S1[31:29]}> as it was before the bundle, a selector of 0 reading as set (kit 652: 0 to 3
/// and 12 to 31, and every p).  Modes 4 to 11 do something else and are refused.
pub fn class2Jumps(state: *const State, bundle: []const u32) RunError!?Jump {
    if (bundle.len != 3 or bundle[0] & 0x1F != 0x17 or bundle[2] >> 29 != 2) return null;
    if ((bundle[2] >> 14) & 0x7FF == 0) return null;
    const k: u32 = (bundle[2] & 1) << 3 | bundle[1] >> 29;
    return jumpMode((bundle[2] >> 9) & 0x1F, k == 0 or state.p[k] != 0) orelse RunError.UnknownForm;
}

fn class3Jump(state: *State, bundle: []const u32) void {
    const f: u32 = (bundle[2] >> 14) & 0x7FF;
    state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
}

/// 1566, 1569: x02's product into e<w1[6:3]> and its p<w2[16:13]>; `count` is w000000020002a010, whose e8
/// steps first.
fn x02Product(state: *State, bundle: []const u32, v: u32, count: bool) void {
    if (count) state.e[8] = (state.e[8] -% 1) & 0xFFFF;
    state.e[(bundle[1] >> 3) & 0xF] = v;
    const pd: u32 = (bundle[2] >> 13) & 0xF;
    // 1647 (ck107): 00000002 0002a010 ..'s p7 is its loop count's, p7 <- (new e8 > 0) signed 16-bit
    // (1622's form; w000000020002a010's e8 step runs first): the route's second 4405db06 call had s5 * s3 = 8 and e8 1
    // -> 0, and silicon left p7 0.  Its kit rows (e8 0x1080 -> 0x107F) fit either reading.
    if (pd != 0) state.p[pd] = @intFromBool(if (count) sx16(state.e[8]) > 0 else v != 0);
}

/// The counts, flags and products over a form's own writes.
fn besideForms(l: *const Late(true), state: *State) void {
    if (l.has(.sets_p1)) state.p[1] = 1;
    if (l.get(.is_x02_e2)) |v| {
        state.e[3] = v.e3;
        put1748(state, 4, 5, v.m);
    }
}

/// 1595 to 1636: products, loads and counts.
fn products(l: *const Late(true), state: *State) void {
    if (l.get(.p1614)) |v| v.apply(state);
    if (l.get(.w80600018_1612)) |v| state.s[3] = v;
    if (l.get(.w0000000200002000_1612)) |v| {
        put1748(state, 5, 4, v.m);
        state.e[2] = v.e2;
        state.p[1] = @intFromBool(sx16(v.e2) > 0);
    }
    if (l.get(.w0000000200000110_1612)) |v| state.e[2] = v;
    if (l.get(.s1_1606)) |v| state.s[1] = v;
    if (l.get(.s4_1606)) |v| state.s[4] = v;
}

/// 1552 to 1587 and 1756: the band loops' loads and flags.
fn bandLoads(l: *const Late(true), state: *State, bundle: []const u32) void {
    if (l.get(.w0a000019)) |v| state.e[13] = v;
    if (l.get(.w08856819)) |v| {
        state.p[7] = v.p7;
        state.s[7] = v.y;
        state.e[4] = v.e4;
    }
    if (l.get(.cb)) |v| {
        state.e[4] = v.e4;
        state.setA(12, v.a12);
        state.s[5] = v.x;
    }
    if (l.get(.dc)) |v| {
        state.s[5] = v.max;
        state.s[3] = v.x;
    }
    if (l.has(.e9w)) state.p[7] = 0;
    if (l.get(.w46)) |v| {
        state.r[3] = v;
        state.setA(12, v);
    }
    if (l.has(.w50)) state.setA(12, (bundle[0] >> 5) & 0xFFFF);
    if (l.get(.e6w)) |v| {
        state.e[4] = v;
        state.p[7] = 1;
    }
    if (l.has(.eaf)) {
        state.setA(12, (bundle[0] >> 5) & 0xFFFF);
        state.e[8] = (state.e[8] +% 1) & 0xFFFF;
    }
}

/// 1252 to 1394, 1793 and 1811: flags, immediates, stream reads and counts.
fn flagsAndCounts(l: *const Late(true), state: *State, bundle: []const u32) void {
    if (l.get(.not_p)) |v| state.s[(bundle[0] >> 21) & 0xF] = v;
    if (l.get(.s1_r1p3)) |v| {
        state.s[1] = v;
        state.a0_now = v;
        state.setA(16, v);
    }
    if (l.has(.e9_count)) state.p[10] = @intFromBool(sx16(state.e[9]) > 0);
    if (l.has(.wc40289d6)) state.e[1] = state.r[8] & 0xFFFF;
    if (l.has(.x02_31c)) state.e[1] = state.r[4] & 0xFFFF;
    if (l.get(.w1d201016)) |v| state.s[5] = v;
    if (l.has(.e1_imm)) state.e[(bundle[1] >> 20) & 0xF] = (bundle[0] >> 5) & 0xFFFF;
    if (l.get(.rd1355)) |v| state.s[2] = v;
    if (l.get(.rd1813)) |v| state.s[3] = v;
    if (l.get(.rd1356)) |v| {
        // 1389 (mk162): s3 <- 1 whatever the bit (the #0x1), and p1 <- NOT the bit over the yagu's
        // p1 <- 1 (00, FF, 6a streams; p1 seeded 0 and 1).  The one-bit cursor step is 1356's.
        state.s[3] = 1;
        state.p[1] = @intFromBool(v == 0);
    }
    if (l.get(.cnt1374)) |v| {
        state.e[2 * (bundle[4] & 7) + (bundle[3] >> 31)] = v;
        const pd: u32 = (bundle[2] >> 13) & 0xF; // 1375
        if (pd != 0) state.p[pd] = @intFromBool(sx16(v) > 0);
    }
}

/// 1397, 1567 to 1572: steps and loads after the generic handler.
fn stepsAndLoads(l: *const Late(true), state: *State, bundle: []const u32) void {
    if (l.get(.a8_1397)) |v| state.setA(8, v);
    if (l.has(.w12227916)) state.e[5] = (bundle[0] >> 5) & 0xFFFF;
    if (l.get(.x15_step)) |v| {
        const ei: u32 = (bundle[1] >> 13) & 0xF;
        if (v) |x| state.s[1] = x;
        state.e[ei] = (state.e[ei] -% 1) & 0xFFFF;
        state.p[(bundle[1] >> 25) & 0xF] = @intFromBool(sx16(state.e[ei]) > 0);
    }
    if (l.get(.w00000017_y)) |v| state.e[2] = v;
    if (l.get(.w10000019_y)) |v| state.e[2] = v;
}

/// 1580, 1589 and 1673.
fn routineWords(l: *const Late(true), state: *State, bundle: []const u32) void {
    if (l.get(.r444)) |v| {
        switch (v.k) {
            1 => {
                state.s[15] = 0x11C3;
                // ck52: e1 0x2EA5 before, 0x2E8D after (x17's generic wrote 0); e1 - 0x18 or a
                // constant 0x2E8D, OPEN (the dump frames do not show e1).
                state.e[1] = (v.e1 -% 0x18) & 0xFFFF;
                // 1797 (kit 612): p5 <- p5 AND p1 (window sequence 1's p1 = 0 clears it).
                state.p[5] = v.p[5] & v.p[1];
            },
            // 1592 (kits 449-451), 1797 (kit 612): 017519c0 00000088 .. also writes p3 <- p3 AND p5 (p3 alone
            // clear stayed clear, p5 alone set left it clear; no A, s, e or R the route holds at 0 mattered).
            2 => {
                state.s[15] = v.r5 & M24;
                state.p[3] = v.p[3] & v.p[5];
            },
            // 1590 (kit 445): 9c600018 00001007 ..'s x18 also clears s3 (both seeds, both p). 1593 (ck56, kit
            // 452), 1797 (kit 612): and writes p2 <- p2 AND p4 (p4 unchanged).
            3 => {
                state.s[3] = 0;
                state.p[2] = v.p[2] & v.p[4];
            },
            // 1590 (kit 445): 50144830 4416022c / 50344890 4016022c's bcc leave p1 .. p3 as they were (x17's
            // generic cleared them; from p all 1 silicon kept 1, ck51 / ck52 had p1 = p3 = 1 after them).
            4, 5 => {
                state.p[1] = v.p[1];
                state.p[2] = v.p[2];
                state.p[3] = v.p[3];
            },
            else => {},
        }
    }
    if (l.has(.d8)) {
        if (state.p[7] != 0) {
            state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
        }
    }
    if (l.has(.p8_1673)) state.p[8] = 1;
}

/// 1708 to 1730: the runs of words in blocks.zig.
fn blockWords(l: *const Late(true), state: *State) void {
    if (l.get(.pre1730)) |v| v.apply(state);
    if (l.get(.pre1722)) |v| v.apply(state);
    if (l.get(.pre1719)) |v| v.apply(state);
    if (l.get(.pre1715)) |v| v.apply(state);
    if (l.get(.s2_1720)) |v| state.s[2] = v;
    if (l.get(.bit_1720)) |v| {
        switch (v.to) {
            1 => state.r[3] = v.bit,
            2 => state.s[4] = v.bit,
            else => state.r[5] = v.bit,
        }
    }
    if (l.get(.pre1708)) |v| v.apply(state);
}

/// 1677 to 1705: the group loop's registers and flags.
fn groupLoop(l: *const Late(true), state: *State) void {
    if (l.get(.w0000000200000110)) |v| {
        state.e[2] = v.e2;
        state.setA(5, v.a5);
    }
    if (l.get(.a2_1704)) |v| state.setA(2, v);
    if (l.get(.e9_1691)) |v| {
        state.e[2] = v;
        state.e[9] = 0;
        state.p[3] = @intFromBool(sx16(v) > 0);
        state.s[3] = 0;
    }
    if (l.has(.w1c0278f4)) state.setA(8, 0x13C7);
    if (l.has(.w000001d6)) state.p[3] = 0;
    if (l.get(.p2_1677)) |v| state.p[2] = @intFromBool(v);
}

/// 1650 to 1672 and 1784: the output ring's and the escape's.
fn ringAndEscape(l: *const Late(true), gpa: std.mem.Allocator, state: *State) error{OutOfMemory}!void {
    if (l.get(.a11_1671)) |v| state.setA(11, v);
    if (l.get(.e5_1669)) |v| state.e[5] = @intCast(v);
    if (l.get(.e1_1667)) |v| state.e[1] = @intCast(v);
    if (l.get(.e4_1666)) |v| state.e[4] = @intCast(v);
    if (l.get(.s6_1666)) |v| state.s[6] = v;
    if (l.get(.a1662)) |v| state.setA(1, v & 0xFFFF);
    if (l.has(.r1660)) state.r[6] = state.e[2] & 0xFFFF;
    if (l.get(.y1650)) |v| try state.putY(gpa, 0x2EC5, state.getY(v) orelse 0);
}

const LateRule = enum { y1650, r1660, a1662, s6_1666, e4_1666, e1_1667, e5_1669, a11_1671, p2_1677, w000001d6, w1c0278f4, e9_1691, a2_1704, w0000000200000110, pre1708, bit_1720, s2_1720, pre1715, pre1719, pre1722, pre1730, p8_1673, d8, r444, s0, x02_mul, w10000019_y, w00000017_y, x15_step, w12227916, a8_1397, a0, cnt1374, rd1356, rd1813, rd1355, e1_imm, w1d201016, x02_31c, wc40289d6, e9_count, s1_r1p3, not_p, eaf, e6w, w50, w46, e9w, dc, cb, w08856819, w0a000019, s4_1606, s1_1606, w0000000200000110_1612, w0000000200002000_1612, w80600018_1612, p1614, x17_jump, is_x02_e2, sets_p1, cnt1379, arm1379 };

/// What the word-exact rules read before the bundle ran, by rule.
const LateValues = struct {
    a11_1671: u32,
    a1662: u32,
    a2_1704: u32,
    a8_1397: u32,
    bit_1720: struct { to: u32, bit: u32 },
    cb: struct { e4: u32, a12: u32, x: u32 },
    cnt1374: u32,
    dc: struct { max: u32, x: u32 },
    e1_1667: u32,
    e4_1666: u32,
    e5_1669: u32,
    e6w: u32,
    e9_1691: u32,
    is_x02_e2: struct { m: i64, e3: u32 },
    not_p: u32,
    p1614: Patch1614,
    p2_1677: bool,
    pre1708: Pre1708,
    pre1715: Pre1715,
    pre1719: Pre1719,
    pre1722: Pre1722,
    pre1730: Pre1730,
    r444: struct { k: u8, r3: u32, r5: u32, e1: u32, p: [6]u8 },
    rd1355: u32,
    rd1356: u32,
    rd1813: u32,
    s1_1606: u32,
    s1_r1p3: u32,
    s2_1720: u32,
    s4_1606: u32,
    s6_1666: u32,
    w0000000200000110: struct { e2: u32, a5: u32 },
    w0000000200000110_1612: u32,
    w0000000200002000_1612: struct { m: i64, e2: u32 },
    w00000017_y: u32,
    w08856819: struct { p7: u8, y: u32, e4: u32 },
    w0a000019: u32,
    w10000019_y: u32,
    w1d201016: u32,
    w46: u32,
    w80600018_1612: u32,
    x15_step: ?u32,
    y1650: u32,
};

test "a late store that runs out of memory fails the bundle" {
    var state = State{};
    defer state.deinit(testing.allocator);
    var full = Late(true){};
    full.put(.y1650, 0x2ED8);
    try testing.expectError(error.OutOfMemory, full.finish(testing.failing_allocator, &state, &.{ 0x20E5D8AF, 0x20E98024 }));
}

test "0x17 class 2 jumps by S2[13:9] on {S2[0], S1[31:29]} (fact 1873)" {
    const Case = struct { w: [3]u32, p: usize, off: i32, clear: bool, set: bool };
    for ([_]Case{
        .{ .w = .{ 0x00000817, 0x30004008, 0x4001C400 }, .p = 1, .off = 7, .clear = true, .set = false }, // mode 2
        .{ .w = .{ 0x00000017, 0xA600C1E0, 0x4003860A }, .p = 5, .off = 0x0E, .clear = false, .set = true }, // 3
        .{ .w = .{ 0x50810017, 0x20000000, 0x41FE860E }, .p = 1, .off = -6, .clear = false, .set = true }, // 3
        .{ .w = .{ 0x00000017, 0x56000180, 0x400598EA }, .p = 2, .off = 0x16, .clear = true, .set = false }, // 12
        .{ .w = .{ 0x00000017, 0x320601A0, 0x4004DF40 }, .p = 1, .off = 0x13, .clear = false, .set = true }, // 15
        .{ .w = .{ 0x00000017, 0x760701A0, 0x41FE2C1D }, .p = 11, .off = -8, .clear = false, .set = true }, // 22
    }) |c| for ([_]bool{ c.clear, c.set }, 0..) |want, p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[c.p] = @intCast(p);
        try bundle_zig.executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(if (want) c.off else null, state.pending_jmp_offset);
    };
    var state = State{};
    try testing.expectEqual(@as(?Jump, null), try class2Jumps(&state, &.{ 0x00000017, 0x36030080, 0x40002C06 })); // no offset
    for (4..12) |mode| {
        const w = [_]u32{ 0x00000017, 0x56000180, 0x400400EA | @as(u32, @intCast(mode)) << 9 };
        try testing.expectError(RunError.UnknownForm, class2Jumps(&state, &w));
    }
    try testing.expect((try class2Jumps(&state, &.{ 0x00000017, 0x16000180, 0x400406EA })).?.taken); // no p named
}
