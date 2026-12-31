//! 0x17's slots by S2 class (1965, kits 657 to 688).  Everything is read before the bundle writes.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;
const agu10IEval = agu_zig.agu10IEval;
const agu10ImmEval = agu_zig.agu10ImmEval;
const agu10qIEval = agu_zig.agu10qIEval;
const agu10qEval = agu_zig.agu10qEval;
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;

const alu_slot_zig = @import("alu_slot.zig");
const pOn = alu_slot_zig.pOn;
const sReg = alu_slot_zig.sReg;
const Slot = alu_slot_zig.Slot;
const alu_zig = @import("alu.zig");

const flags_zig = @import("flags.zig");
const aluFlag = @import("alu_flag.zig").aluFlag;

const num_zig = @import("num.zig");
const bits = num_zig.bits;
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

const x19_zig = @import("x19.zig");
const rCond = x19_zig.rCond;

/// e<k> as the count reads it: e0 is 0, not the word the bundle before latched (2104, kit 732).
fn eReg(state: *const State, k: u32) u32 {
    return if (k == 0) 0 else state.e[k];
}

fn yStored(state: *const State, k: u32) RunError!u32 {
    return yData(state, k, state.s[k] & M24);
}

fn setP(state: *State, k: u32, v: ?bool) void {
    if (v) |on| if (k != 0) {
        state.p[k] = @intFromBool(on);
    };
}

fn yWord(state: *State, a: u32) u32 {
    return state.loadY(a);
}

/// S2 class 000:
///   v = fn S1[10:7] of x = e<S2[24:21]>, y = R<h[30:27]>, i = #h[26:11], into e<{S1[2:0], h[31]}> and R<S1[14:11]>:
///     AGU10 with S1[29], else AGU10Q with q the count's source (2098, kits 726 to 728)
///   s<S2[13:10]> by S2[9:7], signed 16 bits: 0, 1, 4 and 5 v, 3 Y:[x], 2, 6 and 7 zero (2103, kits 730 to 732)
///   s<S1[22:19]> <- the ALU: code h[10:5], m S2[16:14], # S1[26:23], s<S1[18:15]>, s<S2[28:25]>, steered by p<S1[6:3]>
///   e<S2[5:2]> <- e<{S2[1:0], S1[31:30]}> - 1 with S1[29], else v; v + i under fn 12 to 15 (2098), but counting
///     R >> 1 + i under 14 and that e + (R >> 1) under 15 (2143)
///   p<S2[20:17]> <- that count > 0 with S2[6], else the ALU's flag
pub fn class0(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const x = state.e[bits(s2, 24, 21)];
    const fn_op = bits(s1, 10, 7);
    const y = state.r[bits(h, 30, 27)];
    const i = bits(h, 26, 11);
    const src = eReg(state, bits(s2, 1, 0) << 2 | s1 >> 30);
    const counts = (s1 >> 29) & 1 == 1;
    const v = if (counts) try agu10IEval(fn_op, x, y, i) else agu10qIEval(fn_op, x, y, src, i);
    const slot: Slot = .{
        .code = bits(h, 10, 5),
        .m = bits(s2, 16, 14),
        .n = bits(s1, 26, 23),
        .s = .{ sReg(state, bits(s1, 18, 15)), sReg(state, bits(s2, 28, 25)) },
        .p = .{ true, pOn(state, bits(s1, 6, 3)) },
    };
    const s_dest = bits(s2, 13, 10);
    const s_val: u32 = if (s_dest == 0) 0 else switch (bits(s2, 9, 7)) {
        0, 1, 4, 5 => sx16To24(v),
        3 => sx16To24(yWord(state, x)),
        else => 0,
    };
    const halves = counts and fn_op >= 14; // 2143
    const count = if (halves) (agu_zig.countStep(fn_op, src, y, v) +% if (fn_op == 14) i else 0) & 0xFFFF else (src -% 1) & 0xFFFF;
    const e_dest = bits(s2, 5, 2);
    const p_dest = bits(s2, 20, 17);
    // 2102 (kit 729): with S1[27] = 0 and p<S1[6:3]> set only x17.cont came back.
    if ((s1 >> 27) & 1 == 0 and s1 >> 16 != 0x3100 and slot.p[1]) return RunError.UnknownForm;
    const flag: ?bool = if (p_dest == 0) null else if ((s2 >> 6) & 1 != 1) slot.flag() else if (halves) agu_zig.countFlag(fn_op, y, count) else sx16(count) > 0;
    const alu_dest = bits(s1, 22, 19);
    const alu = try slot.once(state, alu_dest != 0) orelse return;
    state.setS(alu_dest, alu orelse 0);
    state.setS(s_dest, s_val);
    state.setE(bits(s1, 2, 0) << 1 | h >> 31, v);
    state.setR(bits(s1, 14, 11), v);
    state.setE(e_dest, if (halves) count else if (fn_op >= 12) (v +% i) & 0xFFFF else if (counts) count else v);
    setP(state, p_dest, flag);
}

/// S2 class 001:
///   s<S1[22:19]> <- the ALU: code S1[28:23], m S1[14:12], # S1[11:8], s<S1[18:15]>, s<S2[28:25]>, steered by
///   p<{S2[0], S1[31:29]}>
///   A<{S1[3:0], h[31]}> and R<S2[8:5]> <- #h[20:5]
///   p<S1[7:4]> <- cond h[24:21] of R<S2[4:1]> - A<h[30:26]>, 16 bits (878, 1020, 1918)
/// It jumps as class 010 does (INFERRED from one word, whose jump left the kit).
pub fn class1(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const slot: Slot = .{
        .code = bits(s1, 28, 23),
        .m = bits(s1, 14, 12),
        .n = bits(s1, 11, 8),
        .s = .{ sReg(state, bits(s1, 18, 15)), sReg(state, bits(s2, 28, 25)) },
        .p = .{ true, pOn(state, (s2 & 1) << 3 | s1 >> 29) },
    };
    const alu_dest = bits(s1, 22, 19);
    const alu = try slot.once(state, alu_dest != 0) orelse return;
    const a_dest = aDest(h, s1);
    const p_val = rCond(bits(h, 24, 21), (state.r[bits(s2, 4, 1)] -% state.readA(bits(h, 30, 26))) & 0xFFFF);
    state.setS(alu_dest, alu orelse 0);
    if (a_dest != 0) state.setA(a_dest, bits(h, 20, 5));
    state.setR(bits(s2, 8, 5), bits(h, 20, 5));
    setP(state, bits(s1, 7, 4), p_val);
}

/// S2 class 010:
///   v = the function S1[27:24] of x = e<S1[8:5]>, y = R<S2[4:1]>: AGU10 with S1[28], AGU10B without (one word)
///   w = agu_xr h[26:22] of A<h[31:28]> and the same R, into A<h[19:15]>
///   s<S1[23:20]> <- v, sign-extended; R<S2[8:5]> <- w with h[20], else v
///   e<S1[19:16]> <- v, or with h[27] the ALU's code h[10:5] of s<S2[28:25]> under m S1[11:9] (0, 1 and 5 read an operand not found)
///   e<S1[15:12]> <- e<S1[4:1]> - 1, or v where that names e0
///   p<h[14:11]> <- the compare beside w with h[21], else what e<S1[15:12]> takes > 0 (1722, 2085)
/// Its jump is x17ModeJump (1873).
pub fn class2(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const x = state.e[bits(s1, 8, 5)];
    const y = state.r[bits(s2, 4, 1)];
    const fn_v = bits(s1, 27, 24);
    const v = if ((s1 >> 28) & 1 == 1) try agu10ImmEval(fn_v, x, y, 0) else agu10qEval(fn_v, x, y, 0);
    const fn_w = bits(h, 26, 22);
    const a = state.readA(h >> 28);
    const w = aguXrEval(fn_w, a, y);
    const counted = if (bits(s1, 4, 1) == 0 and (s1 >> 28) & 1 == 0) v else state.countDown(bits(s1, 4, 1));
    const e_dest = bits(s1, 19, 16);
    const m = bits(s1, 11, 9);
    const takes_alu = (h >> 27) & 1 == 1;
    if (takes_alu and (m < 2 or m == 5)) return RunError.UnknownForm;
    const e_val = if (takes_alu) alu_zig.alu(bits(h, 10, 5), m, 0, .{ true, false }, .{ 0, sReg(state, bits(s2, 28, 25)) }) else v;
    const flag = switch (bits(h, 21, 20)) {
        0, 1 => sx16(counted) > 0,
        else => aguFlag(state, fn_w, h >> 28, y),
    };
    state.setS(bits(s1, 23, 20), sx16To24(v));
    state.setE(e_dest, e_val);
    state.setE(bits(s1, 15, 12), counted);
    state.setR(bits(s2, 8, 5), if ((h >> 20) & 1 == 1) w else v);
    if (bits(h, 19, 15) != 0) state.setA(bits(h, 19, 15), w);
    setP(state, bits(h, 14, 11), flag);
}

/// S2 class 011:
///   v = AGU10[S1[10:7]](x = e<S1[18:15]>, y = R<h[30:27]>, i = #h[26:11])
///   S2[12:11] = 10 loads Y:[x], 11 stores s<{S2[0], S1[31:29]}> there; without a load the Y word is the last one read
///   T = the ALU: code h[10:5], m S2[10:8], # S1[26:23], s<S2[7:4]>, s<S2[28:25]>, steered by p<S1[6:3]>
///   s<S1[22:19]> <- T
///   e<{S1[2:0], h[31]}> <- v with S2[3] = 0, else T with S2[1], else the Y word
///   R<S1[14:11]> <- by S2[2:1]: 0 the Y word, 1 T, 2 and 3 v
/// S1[27] = 0 makes it a jump: class3Jumps.
pub fn class3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const x = state.e[bits(s1, 18, 15)];
    const slot: Slot = .{
        .code = bits(h, 10, 5),
        .m = bits(s2, 10, 8),
        .n = bits(s1, 26, 23),
        .s = .{ sReg(state, bits(s2, 7, 4)), sReg(state, bits(s2, 28, 25)) },
        .p = .{ true, pOn(state, bits(s1, 6, 3)) },
    };
    const mode = bits(s2, 3, 1);
    const e_dest = bits(s1, 2, 0) << 1 | h >> 31;
    const r_dest = bits(s1, 14, 11);
    const alu_dest = bits(s1, 22, 19);
    const e_alu = mode & 5 == 5;
    const r_alu = mode & 3 == 1;
    const v = try agu10IEval(bits(s1, 10, 7), x, state.r[bits(h, 30, 27)], bits(h, 26, 11));
    const used = alu_dest != 0 or (e_alu and e_dest != 0) or (r_alu and r_dest != 0);
    const t = try slot.once(state, used) orelse return orelse 0;
    const port = bits(s2, 12, 11);
    if (port == 2) _ = yWord(state, x);
    if (port == 3) state.putY(gpa, x, try yStored(state, (s2 & 1) << 3 | s1 >> 29)) catch return RunError.OutOfMemory;
    state.setS(alu_dest, t);
    state.setE(e_dest, if (mode < 4) v else if (e_alu) t else state.yd);
    if (mode >= 4) state.sendE0(v) else state.sendIdleCount();
    state.setR(r_dest, if (r_alu) t else if (mode & 2 != 0) v else state.yd);
}

/// S2 class 100, beside its jump (S1[24:20]) and its count (S1[17]):
///   v = the function S2[28:25] of x = e<S2[7:4]>, y = R<{S2[1:0], S1[31:30]}>, q = e<S2[19:16]>: AGU10 with S1[17],
///   AGU10Q without
///   w = agu_xr S2[24:20] of A<S1[29:25]> and the same R, into A<h[29:25]>
///   e<S2[11:8]> <- #h[20:5] with S1[18], else v
///   s<h[24:21]> by S2[3:2]: 0 #h[20:5], 1 w, 2 v, its sign dropped with S1[19] (2045, kit 696; the bit INFERRED from three words)
pub fn class4(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const x = state.e[bits(s2, 7, 4)];
    const y = state.r[bits(s2, 1, 0) << 2 | s1 >> 30];
    const fn_v = bits(s2, 28, 25);
    const imm = bits(h, 20, 5);
    const counts = (s1 >> 17) & 1 == 1;
    const v = if (counts) try agu10ImmEval(fn_v, x, y, 0) else agu10qEval(fn_v, x, y, state.counterE(bits(s2, 19, 16)));
    const w = aguXrEval(bits(s2, 24, 20), state.readA(bits(s1, 29, 25)), y);
    const s_dest = bits(h, 24, 21);
    const s_val: u32 = if (s_dest == 0) 0 else switch (bits(s2, 3, 2)) {
        0 => imm,
        1 => w,
        2 => if ((s1 >> 19) & 1 == 0) sx16To24(v) else v & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    state.setE(bits(s2, 11, 8), if ((s1 >> 18) & 1 == 1) imm else v);
    if ((s1 >> 18) & 1 == 1) state.sendE0(v);
    state.setS(s_dest, s_val);
    if (bits(h, 29, 25) != 0) state.setA(bits(h, 29, 25), w);
}

/// S2 class 101's p<S1[7:4]> (1967): the flag of code h[30:25], m S1[14:12], # S1[11:8], b s<S2[28:25]>.  Where it
/// reads a and its predicates is not known: refused.  The outer null is a stream without bits.
pub fn class5Flag(state: *State, bundle: []const u32) RunError!??bool {
    const s1 = bundle[1];
    const code = bits(bundle[0], 30, 25);
    const m = bits(s1, 14, 12);
    // Its a field is not known.
    if (code != 0x0E and code != 0x20 and (m == 0 or m == 1 or m == 5)) return RunError.UnknownForm;
    // 2145: -b under # 6 is not at or below 0; the other # are OPEN.
    if (code == 0x0D and m == 6) return if (bits(s1, 11, 8) == 6) false else RunError.UnknownForm;
    return flagOfB(state, code, m, bits(s1, 11, 8), 0, sReg(state, bits(bundle[2], 28, 25)));
}

/// S2 class 110's p<S1[7:4]> beside no count (1967): the flag of the head's code, m, # and a (2037), b s<S2[28:25]>.
pub fn class6Flag(state: *State, bundle: []const u32) RunError!??bool {
    const h = bundle[0];
    return flagOfB(state, bits(h, 10, 5), bits(h, 25, 23), bits(h, 22, 19), sReg(state, bits(h, 14, 11)), sReg(state, bits(bundle[2], 28, 25)));
}

fn flagOfB(state: *State, code: u32, m: u32, n: u32, a: u32, b: u32) RunError!??bool {
    if (code == 0x20) {
        const slot: Slot = .{ .code = code, .m = m, .n = n, .s = .{ 0, b }, .p = .{ true, true } };
        return @as(?bool, (try slot.value(state) orelse return null) == 0);
    }
    if (code == 0x0E and n < 9) return RunError.UnknownForm;
    return @as(?bool, aluFlag(code, m, n, .{ a, b }, .{ true, true }) orelse return RunError.UnknownForm);
}

/// S2 class 111:
///   T = the ALU: code h[10:5], m S1[13:11], # S1[23:20], s<S1[19:16]>, s<S2[28:25]>, steered by p<S2[12:9]> and p<S2[8:5]>
///   s<S1[27:24]>, e<S1[6:3]> and R<S2[16:13]> <- T; p<S2[20:17]> <- its flag
///   S2[4:3] = 01 loads Y:[e<S2[24:21]>], 11 stores s<{S2[2:0], S1[31]}> there
///   s<S1[10:7]> by S1[30:28]: 0 the flag's complement, 1 and 2 the loaded word signed and not, 6 #h[26:11] (1999)
pub fn class7(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const slot: Slot = .{
        .code = bits(h, 10, 5),
        .m = bits(s1, 13, 11),
        .n = bits(s1, 23, 20),
        .s = .{ sReg(state, bits(s1, 19, 16)), sReg(state, bits(s2, 28, 25)) },
        .p = .{ pOn(state, bits(s2, 12, 9)), pOn(state, bits(s2, 8, 5)) },
    };
    const t_dest = bits(s1, 27, 24);
    const e_dest = bits(s1, 6, 3);
    const r_dest = bits(s2, 16, 13);
    const p_dest = bits(s2, 20, 17);
    const s_dest = bits(s1, 10, 7);
    const port = bits(s2, 4, 3);
    const alu = try slot.once(state, t_dest | e_dest | r_dest != 0) orelse return;
    const pointer = state.e[bits(s2, 24, 21)];
    const t = alu orelse if (e_dest == 0) slot.idle(state) else 0;
    const mux = bits(s1, 30, 28);
    const flag: ?bool = if (p_dest == 0 and (s_dest == 0 or mux != 0)) null else class7Flag(slot, alu);
    const s_val: u32 = if (s_dest == 0) 0 else switch (mux) {
        0 => @intFromBool(!(flag orelse return RunError.UnknownForm)),
        1 => sx16To24(yWord(state, state.e[bits(s2, 24, 21)])),
        2 => yWord(state, state.e[bits(s2, 24, 21)]),
        6 => wideImm(h),
        else => return RunError.UnknownForm,
    };
    if (port == 3) state.putY(gpa, state.e[bits(s2, 24, 21)], try yStored(state, bits(s2, 2, 0) << 1 | s1 >> 31)) catch return RunError.OutOfMemory;
    if (port == 1) _ = yWord(state, state.e[bits(s2, 24, 21)]);
    state.setS(t_dest, t);
    state.setE(e_dest, t);
    state.sendE0(pointer);
    state.setR(r_dest, t);
    state.setS(s_dest, s_val);
    setP(state, p_dest, flag);
}

/// 2050 (kits 687, 696): #h[31:11], 21 bits signed, as 0x00's mux 6 takes it too.
pub fn wideImm(h: u32) u32 {
    return @as(u32, @bitCast(@as(i32, @bitCast(h)) >> 11)) & M24;
}

/// The slot's own; code 0x20's is 1 when the bits it reads are 0; 1897's code 0x3B under m 6 is a >= 0.
fn class7Flag(slot: Slot, alu: ?u32) ?bool {
    if (slot.streams()) return alu.? == 0;
    if (slot.code == 0x3B and slot.m == 6) return sx24(slot.s[0]) >= 0;
    return slot.wholeFlag();
}

test "class 000's s takes the 16-bit step signed, and its count reads e0 as 0 (2103, 2104, kit 732)" {
    for (0..2) |mux| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[12] = 0xFFFF;
        state.e[0] = 0x167E;
        state.p[15] = @intCast(1 - mux);
        try class0(&state, &.{ 0xE74C11D7, 0x28002D03, 0x001E1000 | @as(u32, @intCast(mux)) << 6 });
        try testing.expectEqual([4]u32{ 0xFFE981, 0xE981, 0xE981, @intCast(1 - mux) }, [4]u32{ state.s[4], state.e[7], state.r[5], state.p[15] });
    }
}

test "class 111 with S1[30:28] = 0 loads s with the flag's complement (1999, kit 695)" {
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[14] = 0x711;
        state.s[15] = 0x791;
        state.e[7] = 0xD07;
        state.p[5] = p;
        try class7(testing.allocator, &state, &.{ 0x000001D7, 0x80005738, 0xFCE000BF });
        try testing.expectEqual([3]?u32{ 1 - p, 0x711, 0x791 }, [3]?u32{ state.s[14], state.e[7], state.getY(0xD07) });
    }
}

test "class 010's flag follows the count's own register, whatever h[20] (2085)" {
    for ([_]u32{ 0xE0901017, 0xE0801017 }) |h| for ([_]u32{ 2, 1, 0 }, [_]u8{ 1, 0, 0 }) |e, want| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = e;
        state.e[10] = 0x1301;
        state.p[2] = 1 - want;
        try class2(&state, &.{ h, 0x160E3146, 0x400000A2 });
        try testing.expectEqual(want, state.p[2]);
        try testing.expectEqual((e -% 1) & 0xFFFF, state.e[3]);
    };
}

test "class 000's counting fns 14 and 15 halve the R (2143, kit 727)" {
    for ([_][2]u32{ .{ 0x28000703, 0x1857 }, .{ 0x28000783, 0x2842 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[7] = 0x1070;
        state.e[4] = 0x1040;
        state.r[5] = 0x3005;
        try class0(&state, &.{ 0x2802A817, c[0], 0x00E00021 });
        try testing.expectEqual([2]u32{ 0x3005, c[1] }, [2]u32{ state.e[6], state.e[8] });
    }
}
