//! The writes a bundle makes after everything else it does.

const std = @import("std");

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

/// The writes a bundle makes after everything else it does.  A rule adds itself to `set` where it reads
/// its values, and `finish` applies the ones added, last first, on every way out of the bundle.  Only
/// the full instance carries the word-exact rules' values.
pub fn Late(comptime full: bool) type {
    return struct {
        const Self = @This();
        set: std.EnumSet(LateRule) = .{},
        w000000020002a010: bool = undefined,
        x02_mul: u32 = undefined,
        v: if (full) LateValues else void = undefined,

        pub fn finish(l: *const Self, gpa: std.mem.Allocator, state: *State, bundle: []const u32) void {
            if (l.set.contains(.arm1379)) {
                state.loop1379_count = (state.e[6] + 1) & 0xFFFF;
            }
            if (l.set.contains(.cnt1379)) {
                state.loop1379 = sx16(state.e[6]) > 0;
                state.loop1379_seen = true;
            }
            if (full and l.set.contains(.is_x03_s2)) {
                state.e[5] = (l.v.e5_pre -% 1) & 0xFFFF;
                state.p[7] = @intFromBool(sx16(state.e[5]) > 0);
                state.e[2] = l.v.e2_1559;
            }
            if (full and l.set.contains(.is_x00_7)) {
                state.e[5] = (l.v.e5_pre -% 1) & 0xFFFF;
                state.p[3] = @intFromBool(sx16(state.e[5]) > 0);
                state.setA(7, l.v.a7_c5e);
                if (l.v.w00004000_jump) state.pending_jmp_offset = 0xD;
            }
            if (full and l.set.contains(.is_x18_e9)) {
                state.e[9] = l.v.e9_1555;
            }
            if (full and l.set.contains(.sets_p1)) {
                state.p[1] = 1;
            }
            if (full and l.set.contains(.is_x02_e2)) {
                state.e[3] = l.v.r1_pre & 0xFFFF;
                put1748(state, 4, 5, l.v.m_1759);
            }
            if (l.set.contains(.x17_jump)) {
                const k: u32 = (bundle[1] >> 3) & 0xF;
                if (k == 0 or state.p[k] != 0) {
                    const f: u32 = (bundle[2] >> 14) & 0x3FF;
                    state.pending_jmp_offset = @as(i32, @bitCast(f << 22)) >> 22;
                }
            }
            if (full and l.set.contains(.w0000000300000002)) {
                state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[8])))) > 0);
            }
            if (full and l.set.contains(.w40000003)) {
                state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[1])))) > 0);
            }
            if (full and l.set.contains(.p1614)) {
                const pt = l.v.p1614;
                if (pt.s != 0) state.s[pt.s] = pt.sv;
                if (pt.s2 != 0) state.s[pt.s2] = pt.s2v;
                if (pt.s3 != 0) state.s[pt.s3] = pt.s3v;
                if (pt.a != 0) state.setA(pt.a, pt.av);
                if (pt.e != 0) state.e[pt.e] = pt.ev;
                if (pt.e2 != 0) state.e[pt.e2] = pt.e2v;
                if (pt.p != 0) state.p[pt.p] = pt.pv;
            }
            if (full and l.set.contains(.any_1612)) {
                if (l.v.w80600018_1612) {
                    state.s[3] = l.v.v_1612;
                } else if (l.v.w0000000200002000_1612) {
                    put1748(state, 5, 4, l.v.m_1748);
                    state.e[2] = (l.v.e2_1612 -% 1) & 0xFFFF;
                    state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
                } else if (l.v.w00000003_1612) {
                    put1748(state, 7, 6, l.v.m_1748);
                    state.e[3] = (l.v.e3_1612 +% 1) & 0xFFFF;
                    state.setA(14, (l.v.a14_1612 +% 1) & 0xFFFF);
                    state.setA(4, l.v.a4_1612);
                } else if (l.v.w10003004_1612) {
                    state.setA(9, l.v.v_1612);
                    state.s[2] = hi1748(l.v.m_1748);
                } else if (l.v.w0000000200000110_1612) {
                    state.e[2] = (l.v.e2_1612 +% 1) & 0xFFFF;
                } else if (l.v.w98f00004_1612) {
                    state.s[2] = l.v.v_1612;
                    state.e[3] = (l.v.r3_1612 +% 0x1E00) & 0xFFFF;
                    state.e[1] = l.v.e1_1612;
                    state.setA(14, l.v.a17_1612);
                } else {
                    state.e[3] = state.e[2];
                    state.e[2] = l.v.e2_1612;
                    state.s[5] = l.v.v_1612;
                    state.s[8] = l.v.s8_1612;
                }
            }
            if (full and l.set.contains(.w00000003_1609)) {
                put1748(state, 5, 6, l.v.m_1609);
                state.setA(9, l.v.a9_1609);
                state.e[1] = l.v.e1_1609;
            }
            if (full and l.set.contains(.s1_1606)) {
                state.s[1] = l.v.s1_1606_v;
            }
            if (full and l.set.contains(.s4_1606)) {
                state.s[4] = l.v.s4_1606_v;
            }
            if (full and l.set.contains(.a3_1605)) {
                state.setA(3, l.v.a3_1605_v);
            }
            if (full and l.set.contains(.e2_1596)) {
                state.e[2] = l.v.e4_1596;
            }
            if (full and l.set.contains(.a7_1595)) {
                state.setA(7, l.v.a1_1595);
            }
            if (full and l.set.contains(.p1clr)) {
                state.p[1] = 0;
                state.r[3] = l.v.p1clr_e1;
                state.e[9] = (l.v.p1clr_e5 -% 1) & 0xFFFF;
            }
            if (full and l.set.contains(.w0a000019)) {
                state.e[13] = l.v.w0a000019_y;
            }
            if (full and l.set.contains(.w08856819)) {
                state.p[7] = @intFromBool(l.v.w08856819_a4 < 4);
                state.s[7] = l.v.w08856819_y;
                state.e[4] = (l.v.w08856819_r1 +% 0x10AD) & 0xFFFF;
            }
            if (full and l.set.contains(.cb)) {
                state.e[4] = l.v.cb_e4;
                state.setA(12, l.v.cb_a12);
                state.s[5] = l.v.cb_x;
            }
            if (full and l.set.contains(.dc)) {
                state.s[5] = l.v.dc_max;
                state.s[3] = l.v.dc_x;
            }
            if (full and l.set.contains(.e9w)) {
                state.p[7] = 0;
            }
            if (full and l.set.contains(.w46)) {
                if (l.v.w46) {
                    state.r[3] = l.v.w4x_s5 & 0xFFFF;
                    state.setA(12, l.v.w4x_s5 & 0xFFFF);
                }
                if (l.v.w4a) {
                    state.setA(10, l.v.w4x_y);
                    state.p[7] = @intFromBool(l.v.w4x_a12 != 0);
                }
                if (l.v.w50) state.setA(12, (bundle[0] >> 5) & 0xFFFF);
            }
            if (full and l.set.contains(.e6w)) {
                state.e[4] = l.v.e4_ri;
                if (l.v.e6w) state.p[7] = 1;
                if (l.v.efw) {
                    state.e[3] = l.v.ef_e3;
                    state.setA(12, l.v.ef_y);
                    // 1585 (kits 437, 440): it jumps when p7 = 0 (p_k bisect: p7 alone fits all ten rows), to 940's
                    // field q + {w2[0], w1[31:18]} = q + 0x11 (the landing unmeasured; ck48's route skips 40003089 ..
                    // 9c000016 00000800 .. and reaches 4405db46).
                    if (l.v.ef_p7 == 0) state.pending_jmp_offset = @intCast(((bundle[2] & 1) << 14) | ((bundle[1] >> 18) & 0x3FFF));
                }
            }
            if (full and l.set.contains(.c9)) {
                state.e[4] = (state.e[4] -% 1) & 0xFFFF;
                state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[4])))) > 0);
            }
            if (full and l.set.contains(.eaf)) {
                state.setA(12, (bundle[0] >> 5) & 0xFFFF);
                state.e[8] = (state.e[8] +% 1) & 0xFFFF;
            }
            if (full and l.set.contains(.x18_cnt)) {
                state.p[1] = @intFromBool(sx16(state.e[1]) > 0);
            }
            if (full and l.set.contains(.x18_p4)) {
                state.p[4] = 1;
            }
            if (full and l.set.contains(.p6_1793)) {
                const v = l.v.p6_1793;
                state.p[6] = v;
            }
            if (full and l.set.contains(.p2_1811)) {
                const v = l.v.p2_1811;
                state.p[2] = v;
            }
            if (full and l.set.contains(.not_p)) {
                const v = l.v.not_p;
                state.s[(l.v.head >> 21) & 0xF] = v;
            }
            if (full and l.set.contains(.s1_r1p3)) {
                state.s[1] = l.v.s1_r1_v;
                state.a0_now = l.v.s1_r1_v;
                state.setA(16, l.v.s1_r1_v);
            }
            if (full and l.set.contains(.x18_rep_b)) {
                if (state.e11_dec_run > 0 and l.v.x18_rep_n > 1) {
                    const extra: u32 = @intCast(l.v.x18_rep_n - 1);
                    state.e[6] = (state.e[6] +% extra) & 0xFFFF;
                    state.e[11] = (state.e[11] -% extra) & 0xFFFF;
                }
            }
            if (full and l.set.contains(.x18_rep)) {
                state.p[2] = @intFromBool(sx16(state.e[11]) > 0);
            }
            if (full and l.set.contains(.e9_count)) {
                state.p[10] = @intFromBool(sx16(state.e[9]) > 0);
            }
            if (full and l.set.contains(.wc40289d6)) {
                state.e[1] = state.r[8] & 0xFFFF;
            }
            if (full and l.set.contains(.x02_31c)) {
                state.e[1] = state.r[4] & 0xFFFF;
            }
            if (full and l.set.contains(.w1d201016)) {
                state.s[5] = (l.v.s5_pre +% l.v.s9_pre) & M24;
            }
            if (full and l.set.contains(.e1_imm)) {
                state.e[(bundle[1] >> 20) & 0xF] = (l.v.head >> 5) & 0xFFFF;
            }
            if (full and l.set.contains(.rd1355)) {
                if (l.v.rd1355) {
                    state.s[2] = l.v.rd_v;
                } else if (l.v.rd1813) {
                    state.s[3] = l.v.rd_v;
                } else if (l.v.rd1356) {
                    // 1389 (mk162): s3 <- 1 whatever the bit (the #0x1), and p1 <- NOT the bit over the yagu's
                    // p1 <- 1 (00, FF, 6a streams; p1 seeded 0 and 1).  The one-bit cursor step is 1356's.
                    state.s[3] = 1;
                    state.p[1] = @intFromBool(l.v.rd_v == 0);
                }
            }
            if (full and l.set.contains(.x04_1394)) {
                state.e[8] = (l.v.r3_1394 +% 0x13BA) & 0xFFFF;
            }
            if (full and l.set.contains(.cnt1374)) {
                state.e[2 * (bundle[4] & 7) + (bundle[3] >> 31)] = l.v.cnt1374_v;
                const pd1375: u32 = (bundle[2] >> 13) & 0xF;
                if (pd1375 != 0) state.p[pd1375] = @intFromBool(sx16(l.v.cnt1374_v) > 0);
            }
            if (l.set.contains(.a0)) {
                state.setA(0, 0);
            }
            if (full and l.set.contains(.a8_1397)) {
                state.setA(8, l.v.a8_1397_v);
            }
            if (full and l.set.contains(.w12227916)) {
                state.e[5] = (bundle[0] >> 5) & 0xFFFF;
            }
            if (full and l.set.contains(.w00000019_a8)) {
                const a = l.v.w00000019_a8;
                state.setA(8, (a +% 1) & M24);
            }
            if (full and l.set.contains(.x15_step)) {
                const ei: u32 = (bundle[1] >> 13) & 0xF;
                if (l.v.w80000015_x) |v| state.s[1] = v;
                state.e[ei] = (state.e[ei] -% 1) & 0xFFFF;
                state.p[(bundle[1] >> 25) & 0xF] = @intFromBool(sx16(state.e[ei]) > 0);
            }
            if (full and l.set.contains(.w00000003_p7)) {
                const v = l.v.w00000003_p7;
                state.p[7] = v;
            }
            if (full and l.set.contains(.w00000017_y)) {
                const v = l.v.w00000017_y;
                state.e[2] = v;
            }
            if (full and l.set.contains(.w10000019_y)) {
                const v = l.v.w10000019_y;
                state.e[2] = v;
            }
            if (full and l.set.contains(.w000000020002a010)) {
                state.e[8] = (state.e[8] -% 1) & 0xFFFF;
            }
            if (l.set.contains(.x02_mul)) {
                const v = l.x02_mul;
                state.e[(bundle[1] >> 3) & 0xF] = v;
                const pd: u32 = (bundle[2] >> 13) & 0xF;
                // 1647 (ck107): 00000002 0002a010 ..'s p7 is its loop count's, p7 <- (new e8 > 0) signed 16-bit
                // (1622's form; w000000020002a010's e8 step runs first): the route's second 4405db06 call had s5 * s3 = 8 and e8 1
                // -> 0, and silicon left p7 0.  Its kit rows (e8 0x1080 -> 0x107F) fit either reading.
                if (pd != 0) state.p[pd] = if (l.w000000020002a010) @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[8])))) > 0) else @intFromBool(v != 0);
            }
            if (l.set.contains(.s0)) {
                state.s[0] = 0;
            }
            if (full and l.set.contains(.r444)) {
                switch (l.v.r444) {
                    1 => {
                        state.s[15] = l.v.r444_r3 & M24;
                        state.p[3] = 1;
                    },
                    2 => state.p[2] = 1,
                    3 => {
                        state.s[15] = 0x11C3;
                        // ck52: e1 0x2EA5 before, 0x2E8D after (x17's generic wrote 0); e1 - 0x18 or a
                        // constant 0x2E8D, OPEN (the dump frames do not show e1).
                        state.e[1] = (l.v.r444_e1 -% 0x18) & 0xFFFF;
                        // 1797 (kit 612): p5 <- p5 AND p1 (window sequence 1's p1 = 0 clears it).
                        state.p[5] = l.v.r444_p5 & l.v.r444_p[0];
                    },
                    // 1592 (kits 449-451), 1797 (kit 612): 017519c0 00000088 .. also writes p3 <- p3 AND p5 (p3 alone
                    // clear stayed clear, p5 alone set left it clear; no A, s, e or R the route holds at 0 mattered).
                    4 => {
                        state.s[15] = l.v.r444_r5 & M24;
                        state.p[3] = l.v.r444_p[2] & l.v.r444_p5;
                    },
                    // 1590 (kit 445): 9c600018 00001007 ..'s x18 also clears s3 (both seeds, both p). 1593 (ck56, kit
                    // 452), 1797 (kit 612): and writes p2 <- p2 AND p4 (p4 unchanged).
                    5 => {
                        state.s[3] = 0;
                        state.p[2] = l.v.r444_p[1] & l.v.r444_p4;
                    },
                    // 1590 (kit 445): 50144830 4416022c / 50344890 4016022c's bcc leave p1 .. p3 as they were (x17's
                    // generic cleared them; from p all 1 silicon kept 1, ck51 / ck52 had p1 = p3 = 1 after them).
                    6, 7 => {
                        state.p[1] = l.v.r444_p[0];
                        state.p[2] = l.v.r444_p[1];
                        state.p[3] = l.v.r444_p[2];
                    },
                    else => {},
                }
            }
            if (full and l.set.contains(.d8)) {
                if (state.p[7] != 0) {
                    state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
                }
            }
            if (full and l.set.contains(.w41bf928a)) {
                const r = l.v.w41bf928a;
                state.putX(gpa, r[0], r[1]) catch {};
            }
            if (full and l.set.contains(.p8_1673)) {
                state.p[8] = 1;
            }
            if (full and l.set.contains(.pre1730)) {
                const pre = l.v.pre1730;
                pre.apply(state);
            }
            if (full and l.set.contains(.pre1722)) {
                const pre = l.v.pre1722;
                pre.apply(state);
            }
            if (full and l.set.contains(.pre1719)) {
                const pre = l.v.pre1719;
                pre.apply(state);
            }
            if (full and l.set.contains(.pre1715)) {
                const pre = l.v.pre1715;
                pre.apply(state);
            }
            if (full and l.set.contains(.s2_1720)) {
                const v = l.v.s2_1720;
                state.s[2] = v;
            }
            if (full and l.set.contains(.bit_1720)) {
                switch (l.v.bit_1720) {
                    1 => state.r[3] = l.v.bitv_1720,
                    2 => state.s[4] = l.v.bitv_1720,
                    3 => state.r[5] = l.v.bitv_1720,
                    else => {},
                }
            }
            if (full and l.set.contains(.pre1708)) {
                const pre = l.v.pre1708;
                pre.apply(state);
            }
            if (full and l.set.contains(.w0000000200000110)) {
                state.e[2] = l.v.e2_1705;
                state.setA(5, l.v.a5_1705);
            }
            if (full and l.set.contains(.a2_1704)) {
                const v = l.v.a2_1704;
                state.setA(2, v);
            }
            if (full and l.set.contains(.p1_1699)) {
                const v = l.v.p1_1699;
                state.p[1] = v;
            }
            if (full and l.set.contains(.e2_1694)) {
                const v = l.v.e2_1694;
                state.e[2] = v;
                state.p[4] = @intFromBool(sx16(v) > 0);
            }
            if (full and l.set.contains(.a10_1693)) {
                const v = l.v.a10_1693;
                state.setA(10, v);
            }
            if (full and l.set.contains(.p3_1692)) {
                const v = l.v.p3_1692;
                state.p[3] = v;
            }
            if (full and l.set.contains(.e9_1691)) {
                const v = l.v.e9_1691;
                state.e[2] = v;
                state.e[9] = 0;
                state.p[3] = @intFromBool(sx16(v) > 0);
                state.s[3] = 0;
            }
            if (full and l.set.contains(.w1c0278f4)) {
                state.setA(8, 0x13C7);
            }
            if (full and l.set.contains(.w000001d6)) {
                state.p[3] = 0;
            }
            if (full and l.set.contains(.p2_1677)) {
                const v = l.v.p2_1677;
                state.p[2] = @intFromBool(v);
            }
            if (full and l.set.contains(.s11_1672)) {
                const v = l.v.s11_1672;
                state.s[11] = @intCast(v);
            }
            if (full and l.set.contains(.a11_1671)) {
                const v = l.v.a11_1671;
                state.setA(11, v);
            }
            if (full and l.set.contains(.e5_1669)) {
                const v = l.v.e5_1669;
                state.e[5] = @intCast(v);
            }
            if (full and l.set.contains(.p1_1784)) {
                const v = l.v.p1_1784;
                state.p[1] = v;
            }
            if (full and l.set.contains(.e1_1667)) {
                const v = l.v.e1_1667;
                state.e[1] = @intCast(v);
            }
            if (full and l.set.contains(.e4_1666)) {
                const v = l.v.e4_1666;
                state.e[4] = @intCast(v);
            }
            if (full and l.set.contains(.s6_1666)) {
                const v = l.v.s6_1666;
                state.s[6] = v;
            }
            if (full and l.set.contains(.r1663)) {
                state.r[2] = 0;
            }
            if (full and l.set.contains(.a1662)) {
                const v = l.v.a1662;
                state.setA(1, v & 0xFFFF);
            }
            if (full and l.set.contains(.r1660)) {
                state.r[6] = state.e[2] & 0xFFFF;
            }
            if (full and l.set.contains(.y1650)) {
                const a = l.v.y1650;
                state.putY(gpa, 0x2EC5, state.getY(a) orelse 0) catch {};
            }
        }
    };
}

const LateRule = enum { y1650, r1660, a1662, r1663, s6_1666, e4_1666, e1_1667, p1_1784, e5_1669, a11_1671, s11_1672, p2_1677, w000001d6, w1c0278f4, e9_1691, p3_1692, a10_1693, e2_1694, p1_1699, a2_1704, w0000000200000110, pre1708, bit_1720, s2_1720, pre1715, pre1719, pre1722, pre1730, p8_1673, w41bf928a, d8, r444, s0, x02_mul, w000000020002a010, w10000019_y, w00000017_y, w00000003_p7, x15_step, w00000019_a8, w12227916, a8_1397, a0, cnt1374, x04_1394, rd1355, e1_imm, w1d201016, x02_31c, wc40289d6, e9_count, x18_rep, x18_rep_b, s1_r1p3, not_p, p2_1811, p6_1793, x18_p4, x18_cnt, eaf, c9, e6w, w46, e9w, dc, cb, w08856819, w0a000019, p1clr, a7_1595, e2_1596, a3_1605, s4_1606, s1_1606, w00000003_1609, any_1612, p1614, w40000003, w0000000300000002, x17_jump, is_x02_e2, sets_p1, is_x18_e9, is_x00_7, is_x03_s2, cnt1379, arm1379 };

/// What the word-exact rules read before the bundle ran.
const LateValues = struct {
    a10_1693: u32 = undefined,
    a11_1671: u32 = undefined,
    a14_1612: u32 = undefined,
    a1662: u32 = undefined,
    a17_1612: u32 = undefined,
    a1_1595: u32 = undefined,
    a2_1704: u32 = undefined,
    a3_1605_v: u32 = undefined,
    a4_1612: u32 = undefined,
    a5_1705: u32 = undefined,
    a7_c5e: u32 = undefined,
    a8_1397_v: u32 = undefined,
    a9_1609: u32 = undefined,
    bit_1720: u32 = undefined,
    bitv_1720: u32 = undefined,
    cb_a12: u32 = undefined,
    cb_e4: u32 = undefined,
    cb_x: u32 = undefined,
    cnt1374_v: u32 = undefined,
    dc_max: u32 = undefined,
    dc_x: u32 = undefined,
    e1_1609: u32 = undefined,
    e1_1612: u32 = undefined,
    e1_1667: u32 = undefined,
    e2_1559: u32 = undefined,
    e2_1612: u32 = undefined,
    e2_1694: u32 = undefined,
    e2_1705: u32 = undefined,
    e3_1612: u32 = undefined,
    e4_1596: u32 = undefined,
    e4_1666: u32 = undefined,
    e4_ri: u32 = undefined,
    e5_1669: u32 = undefined,
    e5_pre: u32 = undefined,
    e6w: bool = undefined,
    e9_1555: u32 = undefined,
    e9_1691: u32 = undefined,
    ef_e3: u32 = undefined,
    ef_p7: u8 = undefined,
    ef_y: u32 = undefined,
    efw: bool = undefined,
    head: u32 = undefined,
    m_1609: i64 = undefined,
    m_1748: i64 = undefined,
    m_1759: i64 = undefined,
    not_p: u32 = undefined,
    p1614: Patch1614 = undefined,
    p1_1699: u8 = undefined,
    p1_1784: u8 = undefined,
    p1clr_e1: u32 = undefined,
    p1clr_e5: u32 = undefined,
    p2_1677: bool = undefined,
    p2_1811: u8 = undefined,
    p3_1692: u8 = undefined,
    p6_1793: u8 = undefined,
    pre1708: Pre1708 = undefined,
    pre1715: Pre1715 = undefined,
    pre1719: Pre1719 = undefined,
    pre1722: Pre1722 = undefined,
    pre1730: Pre1730 = undefined,
    r1_pre: u32 = undefined,
    r3_1394: u32 = undefined,
    r3_1612: u32 = undefined,
    r444: u8 = undefined,
    r444_e1: u32 = undefined,
    r444_p: [3]u8 = undefined,
    r444_p4: u8 = undefined,
    r444_p5: u8 = undefined,
    r444_r3: u32 = undefined,
    r444_r5: u32 = undefined,
    rd1355: bool = undefined,
    rd1356: bool = undefined,
    rd1813: bool = undefined,
    rd_v: u32 = undefined,
    s11_1672: u32 = undefined,
    s1_1606_v: u32 = undefined,
    s1_r1_v: u32 = undefined,
    s2_1720: u32 = undefined,
    s4_1606_v: u32 = undefined,
    s5_pre: u32 = undefined,
    s6_1666: u32 = undefined,
    s8_1612: u32 = undefined,
    s9_pre: u32 = undefined,
    v_1612: u32 = undefined,
    w0000000200000110_1612: bool = undefined,
    w0000000200002000_1612: bool = undefined,
    w00000003_1612: bool = undefined,
    w00000003_p7: u8 = undefined,
    w00000017_y: u32 = undefined,
    w00000019_a8: u32 = undefined,
    w00004000_jump: bool = undefined,
    w08856819_a4: i32 = undefined,
    w08856819_r1: u32 = undefined,
    w08856819_y: u32 = undefined,
    w0a000019_y: u32 = undefined,
    w10000019_y: u32 = undefined,
    w10003004_1612: bool = undefined,
    w41bf928a: [2]u32 = undefined,
    w46: bool = undefined,
    w4a: bool = undefined,
    w4x_a12: u32 = undefined,
    w4x_s5: u32 = undefined,
    w4x_y: u32 = undefined,
    w50: bool = undefined,
    w80000015_x: ?u32 = undefined,
    w80600018_1612: bool = undefined,
    w98f00004_1612: bool = undefined,
    x18_rep_n: i64 = undefined,
    y1650: u32 = undefined,
};
