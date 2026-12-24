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

const state_zig = @import("state.zig");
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
            if (l.has(.x17_jump)) x17Jump(state, bundle);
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
                try routineWords(l, gpa, state, bundle);
                blockWords(l, state);
                groupLoop(l, state);
                try ringAndEscape(l, gpa, state);
            }
        }
    };
}

/// 1007 to 1009, 1283: an x17 with S2[31:24] = 0x61 also jumps to q + sx10(S2[23:14]) on p<S1[6:3]>.
fn x17Jump(state: *State, bundle: []const u32) void {
    const k: u32 = (bundle[1] >> 3) & 0xF;
    if (k != 0 and state.p[k] == 0) return;
    const f: u32 = (bundle[2] >> 14) & 0x3FF;
    state.pending_jmp_offset = @as(i32, @bitCast(f << 22)) >> 22;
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
    if (l.get(.is_x03_s2)) |v| {
        state.e[5] = v.e5;
        state.p[7] = @intFromBool(sx16(v.e5) > 0);
        state.e[2] = v.e2;
    }
    if (l.get(.is_x00_7)) |v| {
        state.e[5] = v.e5;
        state.p[3] = @intFromBool(sx16(v.e5) > 0);
        state.setA(7, v.a7);
        if (v.jump) state.pending_jmp_offset = 0xD;
    }
    if (l.get(.is_x18_e9)) |v| state.e[9] = v;
    if (l.has(.sets_p1)) state.p[1] = 1;
    if (l.get(.is_x02_e2)) |v| {
        state.e[3] = v.e3;
        put1748(state, 4, 5, v.m);
    }
}

/// 1595 to 1636: products, loads and counts.
fn products(l: *const Late(true), state: *State) void {
    if (l.has(.w0000000300000002)) state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[8])))) > 0);
    if (l.has(.w40000003)) state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[1])))) > 0);
    if (l.get(.p1614)) |v| v.apply(state);
    if (l.get(.w80600018_1612)) |v| state.s[3] = v;
    if (l.get(.w0000000200002000_1612)) |v| {
        put1748(state, 5, 4, v.m);
        state.e[2] = v.e2;
        state.p[1] = @intFromBool(sx16(v.e2) > 0);
    }
    if (l.get(.w00000003_1612)) |v| {
        put1748(state, 7, 6, v.m);
        state.e[3] = v.e3;
        state.setA(14, v.a14);
        state.setA(4, v.a4);
    }
    if (l.get(.w10003004_1612)) |v| {
        state.setA(9, v.a9);
        state.s[2] = v.s2;
    }
    if (l.get(.w0000000200000110_1612)) |v| state.e[2] = v;
    if (l.get(.w98f00004_1612)) |v| {
        state.s[2] = v.s2;
        state.e[3] = v.e3;
        state.e[1] = v.e1;
        state.setA(14, v.a14);
    }
    if (l.get(.w30f09064_1612)) |v| {
        state.e[3] = state.e[2];
        state.e[2] = v.e2;
        state.s[5] = v.s5;
        state.s[8] = v.s8;
    }
    if (l.get(.w00000003_1609)) |v| {
        put1748(state, 5, 6, v.m);
        state.setA(9, v.a9);
        state.e[1] = v.e1;
    }
    if (l.get(.s1_1606)) |v| state.s[1] = v;
    if (l.get(.s4_1606)) |v| state.s[4] = v;
    if (l.get(.a3_1605)) |v| state.setA(3, v);
    if (l.get(.e2_1596)) |v| state.e[2] = v;
    if (l.get(.a7_1595)) |v| state.setA(7, v);
}

/// 1552 to 1587 and 1756: the band loops' loads and flags.
fn bandLoads(l: *const Late(true), state: *State, bundle: []const u32) void {
    if (l.get(.p1clr)) |v| {
        state.p[1] = 0;
        state.r[3] = v.e1;
        state.e[9] = (v.e5 -% 1) & 0xFFFF;
    }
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
    if (l.get(.w4a)) |v| {
        state.setA(10, v.y);
        state.p[7] = v.p7;
    }
    if (l.has(.w50)) state.setA(12, (bundle[0] >> 5) & 0xFFFF);
    if (l.get(.e6w)) |v| {
        state.e[4] = v.e4;
        if (v.load) |ld| {
            state.e[3] = ld.e3;
            state.setA(12, ld.y);
            // 1585 (kits 437, 440): it jumps when p7 = 0 (p_k bisect: p7 alone fits all ten rows), to 940's
            // field q + {w2[0], w1[31:18]} = q + 0x11 (the landing unmeasured; ck48's route skips 40003089 ..
            // 9c000016 00000800 .. and reaches 4405db46).
            if (ld.p7 == 0) state.pending_jmp_offset = @intCast(((bundle[2] & 1) << 14) | ((bundle[1] >> 18) & 0x3FFF));
        } else state.p[7] = 1;
    }
    if (l.has(.c9)) {
        state.e[4] = (state.e[4] -% 1) & 0xFFFF;
        state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[4])))) > 0);
    }
    if (l.has(.eaf)) {
        state.setA(12, (bundle[0] >> 5) & 0xFFFF);
        state.e[8] = (state.e[8] +% 1) & 0xFFFF;
    }
}

/// 1252 to 1394, 1793 and 1811: flags, immediates, stream reads and counts.
fn flagsAndCounts(l: *const Late(true), state: *State, bundle: []const u32) void {
    if (l.has(.x18_cnt)) state.p[1] = @intFromBool(sx16(state.e[1]) > 0);
    if (l.has(.x18_p4)) state.p[4] = 1;
    if (l.get(.p6_1793)) |v| state.p[6] = v;
    if (l.get(.p2_1811)) |v| state.p[2] = v;
    if (l.get(.not_p)) |v| state.s[(bundle[0] >> 21) & 0xF] = v;
    if (l.get(.s1_r1p3)) |v| {
        state.s[1] = v;
        state.a0_now = v;
        state.setA(16, v);
    }
    if (l.get(.x18_rep_b)) |v| {
        if (state.e11_dec_run > 0 and v > 1) {
            const extra: u32 = @intCast(v - 1);
            state.e[6] = (state.e[6] +% extra) & 0xFFFF;
            state.e[11] = (state.e[11] -% extra) & 0xFFFF;
        }
    }
    if (l.has(.x18_rep)) state.p[2] = @intFromBool(sx16(state.e[11]) > 0);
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
    if (l.get(.x04_1394)) |v| state.e[8] = (v +% 0x13BA) & 0xFFFF;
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
    if (l.get(.w00000019_a8)) |v| state.setA(8, (v +% 1) & M24);
    if (l.get(.x15_step)) |v| {
        const ei: u32 = (bundle[1] >> 13) & 0xF;
        if (v) |x| state.s[1] = x;
        state.e[ei] = (state.e[ei] -% 1) & 0xFFFF;
        state.p[(bundle[1] >> 25) & 0xF] = @intFromBool(sx16(state.e[ei]) > 0);
    }
    if (l.get(.w00000003_p7)) |v| state.p[7] = v;
    if (l.get(.w00000017_y)) |v| state.e[2] = v;
    if (l.get(.w10000019_y)) |v| state.e[2] = v;
}

/// 1580, 1589, 1657 and 1673.
fn routineWords(l: *const Late(true), gpa: std.mem.Allocator, state: *State, bundle: []const u32) error{OutOfMemory}!void {
    if (l.get(.r444)) |v| {
        switch (v.k) {
            1 => {
                state.s[15] = v.r3 & M24;
                state.p[3] = 1;
            },
            2 => state.p[2] = 1,
            3 => {
                state.s[15] = 0x11C3;
                // ck52: e1 0x2EA5 before, 0x2E8D after (x17's generic wrote 0); e1 - 0x18 or a
                // constant 0x2E8D, OPEN (the dump frames do not show e1).
                state.e[1] = (v.e1 -% 0x18) & 0xFFFF;
                // 1797 (kit 612): p5 <- p5 AND p1 (window sequence 1's p1 = 0 clears it).
                state.p[5] = v.p[5] & v.p[1];
            },
            // 1592 (kits 449-451), 1797 (kit 612): 017519c0 00000088 .. also writes p3 <- p3 AND p5 (p3 alone
            // clear stayed clear, p5 alone set left it clear; no A, s, e or R the route holds at 0 mattered).
            4 => {
                state.s[15] = v.r5 & M24;
                state.p[3] = v.p[3] & v.p[5];
            },
            // 1590 (kit 445): 9c600018 00001007 ..'s x18 also clears s3 (both seeds, both p). 1593 (ck56, kit
            // 452), 1797 (kit 612): and writes p2 <- p2 AND p4 (p4 unchanged).
            5 => {
                state.s[3] = 0;
                state.p[2] = v.p[2] & v.p[4];
            },
            // 1590 (kit 445): 50144830 4416022c / 50344890 4016022c's bcc leave p1 .. p3 as they were (x17's
            // generic cleared them; from p all 1 silicon kept 1, ck51 / ck52 had p1 = p3 = 1 after them).
            6, 7 => {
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
    if (l.get(.w41bf928a)) |v| try state.putX(gpa, v[0], v[1]);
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
    if (l.get(.p1_1699)) |v| state.p[1] = v;
    if (l.get(.e2_1694)) |v| {
        state.e[2] = v;
        state.p[4] = @intFromBool(sx16(v) > 0);
    }
    if (l.get(.a10_1693)) |v| state.setA(10, v);
    if (l.get(.p3_1692)) |v| state.p[3] = v;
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
    if (l.get(.s11_1672)) |v| state.s[11] = @intCast(v);
    if (l.get(.a11_1671)) |v| state.setA(11, v);
    if (l.get(.e5_1669)) |v| state.e[5] = @intCast(v);
    if (l.get(.p1_1784)) |v| state.p[1] = v;
    if (l.get(.e1_1667)) |v| state.e[1] = @intCast(v);
    if (l.get(.e4_1666)) |v| state.e[4] = @intCast(v);
    if (l.get(.s6_1666)) |v| state.s[6] = v;
    if (l.has(.r1663)) state.r[2] = 0;
    if (l.get(.a1662)) |v| state.setA(1, v & 0xFFFF);
    if (l.has(.r1660)) state.r[6] = state.e[2] & 0xFFFF;
    if (l.get(.y1650)) |v| try state.putY(gpa, 0x2EC5, state.getY(v) orelse 0);
}

const LateRule = enum { y1650, r1660, a1662, r1663, s6_1666, e4_1666, e1_1667, p1_1784, e5_1669, a11_1671, s11_1672, p2_1677, w000001d6, w1c0278f4, e9_1691, p3_1692, a10_1693, e2_1694, p1_1699, a2_1704, w0000000200000110, pre1708, bit_1720, s2_1720, pre1715, pre1719, pre1722, pre1730, p8_1673, w41bf928a, d8, r444, s0, x02_mul, w10000019_y, w00000017_y, w00000003_p7, x15_step, w00000019_a8, w12227916, a8_1397, a0, cnt1374, x04_1394, rd1356, rd1813, rd1355, e1_imm, w1d201016, x02_31c, wc40289d6, e9_count, x18_rep, x18_rep_b, s1_r1p3, not_p, p2_1811, p6_1793, x18_p4, x18_cnt, eaf, c9, e6w, w50, w4a, w46, e9w, dc, cb, w08856819, w0a000019, p1clr, a7_1595, e2_1596, a3_1605, s4_1606, s1_1606, w00000003_1609, w30f09064_1612, w98f00004_1612, w0000000200000110_1612, w10003004_1612, w00000003_1612, w0000000200002000_1612, w80600018_1612, p1614, w40000003, w0000000300000002, x17_jump, is_x02_e2, sets_p1, is_x18_e9, is_x00_7, is_x03_s2, cnt1379, arm1379 };

/// What the word-exact rules read before the bundle ran, by rule.
const LateValues = struct {
    a10_1693: u32,
    a11_1671: u32,
    a1662: u32,
    a2_1704: u32,
    a3_1605: u32,
    a7_1595: u32,
    a8_1397: u32,
    bit_1720: struct { to: u32, bit: u32 },
    cb: struct { e4: u32, a12: u32, x: u32 },
    cnt1374: u32,
    dc: struct { max: u32, x: u32 },
    e1_1667: u32,
    e2_1596: u32,
    e2_1694: u32,
    e4_1666: u32,
    e5_1669: u32,
    e6w: struct { e4: u32, load: ?struct { y: u32, e3: u32, p7: u8 } = null },
    e9_1691: u32,
    is_x00_7: struct { e5: u32, a7: u32, jump: bool },
    is_x02_e2: struct { m: i64, e3: u32 },
    is_x03_s2: struct { e5: u32, e2: u32 },
    is_x18_e9: u32,
    not_p: u32,
    p1614: Patch1614,
    p1_1699: u8,
    p1_1784: u8,
    p1clr: struct { e1: u32, e5: u32 },
    p2_1677: bool,
    p2_1811: u8,
    p3_1692: u8,
    p6_1793: u8,
    pre1708: Pre1708,
    pre1715: Pre1715,
    pre1719: Pre1719,
    pre1722: Pre1722,
    pre1730: Pre1730,
    r444: struct { k: u8, r3: u32, r5: u32, e1: u32, p: [6]u8 },
    rd1355: u32,
    rd1356: u32,
    rd1813: u32,
    s11_1672: u32,
    s1_1606: u32,
    s1_r1p3: u32,
    s2_1720: u32,
    s4_1606: u32,
    s6_1666: u32,
    w0000000200000110: struct { e2: u32, a5: u32 },
    w0000000200000110_1612: u32,
    w0000000200002000_1612: struct { m: i64, e2: u32 },
    w00000003_1609: struct { m: i64, a9: u32, e1: u32 },
    w00000003_1612: struct { m: i64, e3: u32, a14: u32, a4: u32 },
    w00000003_p7: u8,
    w00000017_y: u32,
    w00000019_a8: u32,
    w08856819: struct { p7: u8, y: u32, e4: u32 },
    w0a000019: u32,
    w10000019_y: u32,
    w10003004_1612: struct { a9: u32, s2: u32 },
    w1d201016: u32,
    w30f09064_1612: struct { s5: u32, s8: u32, e2: u32 },
    w41bf928a: struct { u32, u32 },
    w46: u32,
    w4a: struct { y: u32, p7: u8 },
    w80600018_1612: u32,
    w98f00004_1612: struct { s2: u32, e3: u32, e1: u32, a14: u32 },
    x04_1394: u32,
    x15_step: ?u32,
    x18_rep_b: i64,
    y1650: u32,
};

test "a late store that runs out of memory fails the bundle" {
    for ([_][]const u32{ &.{0x41BF928A}, &.{ 0x20E5D8AF, 0x20E98024 } }) |w| {
        var state = State{};
        defer state.deinit(testing.allocator);
        var full = Late(true){};
        if (w.len == 1) full.put(.w41bf928a, .{ 0x11C4, 1 }) else full.put(.y1650, 0x2ED8);
        try testing.expectError(error.OutOfMemory, full.finish(testing.failing_allocator, &state, w));
    }
}
