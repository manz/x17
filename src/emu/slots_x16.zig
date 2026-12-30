//! The x16 to x19 bundles: the words measured whole, then the slots their classes select.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const bits = num_zig.bits;
const M24 = num_zig.M24;
const quarter1802 = num_zig.quarter1802;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const slots_zig = @import("slots.zig");
const byForm = slots_zig.byForm;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const transform_zig = @import("transform.zig");
const add1613 = transform_zig.add1613;
const hi1748 = transform_zig.hi1748;
const mul1748 = transform_zig.mul1748;
const pair1748 = transform_zig.pair1748;
const shift1757 = transform_zig.shift1757;

const execX16C0 = @import("x16_c0.zig").execX16C0;

const x16_zig = @import("x16.zig");
const execX16Agu100 = x16_zig.execX16Agu100;
const execX16Agu2 = x16_zig.execX16Agu2;
const execX16AguMul = x16_zig.execX16AguMul;
const execX16Agu = @import("x16_agu.zig").execX16Agu;
const execX16C7 = @import("x16_c7.zig").execX16C7;
const execX16HdMul = x16_zig.execX16HdMul;
const execX16Ld = x16_zig.execX16Ld;
const execX16Mul = x16_zig.execX16Mul;
const execX16Mul2 = x16_zig.execX16Mul2;
const execX16Sh = x16_zig.execX16Sh;
const execX16Xld = x16_zig.execX16Xld;
const execX16Xs = x16_zig.execX16Xs;
const x16Call = x16_zig.x16Call;
const x16Jump = x16_zig.x16Jump;

const sx11 = @import("num.zig").sx11;
const x18_zig = @import("x18.zig");
const execX18C0 = x18_zig.execX18C0;
const execX18C1 = x18_zig.execX18C1;
const execX18C2 = x18_zig.execX18C2;
const execX18C3 = x18_zig.execX18C3;
const execX18C4 = x18_zig.execX18C4;
const execX18C5 = x18_zig.execX18C5;
const execX18C7 = x18_zig.execX18C7;
const execX18Mpy = x18_zig.execX18Mpy;
const execX18Xrd = x18_zig.execX18Xrd;
const class6Slot = x18_zig.class6Slot;
const sReg = @import("alu_slot.zig").sReg;

/// The x16 bundles, by the second slot word's class.
pub fn runX16(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    if (bundle.len < 3) return byForm(gpa, state, bundle);
    const s1_class: u32 = bundle[1] >> 29;
    const s2_class: u32 = bundle[2] >> 29;
    // 1899: S1 class 001 with S2 class 110 is the MAC, not a call.
    const calls = (s2_class == 6 and s1_class != 1) or (s2_class == 4 and (bundle[1] >> 19) & 3 == 0);
    if ((bundle[1] >> 21) & 7 == 1 and calls) {
        // 1659: class 100's e<{S1[2:0], h[31]}> <- #h[20:5] runs beside the call too.
        const e_dest = (bundle[1] & 7) << 1 | bundle[0] >> 31;
        if (s2_class == 4 and e_dest != 0) state.setE(e_dest, (bundle[0] >> 5) & 0xFFFF);
        return x16Call(state, bundle);
    }
    switch (s2_class) {
        0b000 => {
            return execX16C0(state, bundle);
        },
        0b001 => {
            // head[25:11] carrying an ALU05 payload → x16.hd (head-ALU).
            const alu_dest: u32 = (head >> 15) & 0xF;
            if (alu_dest != 0) return execX16HdMul(gpa, state, bundle);
            return execX16Mul2(gpa, state, bundle);
        },
        0b010 => {
            return execX16Xs(state, bundle);
        },
        0b011 => return execX16Agu(state, bundle),
        0b100 => return execX16Agu100(state, bundle),
        0b101 => return execX16Agu2(state, bundle),
        0b110 => {
            const op = (bundle[2] >> 16) & 0x1F;
            if (op <= 7 or op == 0x11 or op == 0x15) return execX16Mul(gpa, state, bundle);
        },
        else => return execX16C7(gpa, state, bundle),
    }
    return byForm(gpa, state, bundle);
}

/// The x17 bundles.
pub fn runX17(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    return byForm(gpa, state, bundle);
}

/// The x18 bundles, by the last word's class.
pub fn runX18(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 4) return byForm(gpa, state, bundle);
    return switch (bundle[3] >> 29) {
        0b000 => execX18C0(gpa, state, bundle),
        0b001 => execX18C1(gpa, state, bundle),
        0b010 => execX18C2(gpa, state, bundle),
        0b011 => execX18C3(gpa, state, bundle),
        0b100 => execX18C4(gpa, state, bundle),
        0b101 => execX18C5(gpa, state, bundle),
        0b110 => x18Class6(gpa, state, bundle),
        else => execX18C7(gpa, state, bundle),
    };
}

/// Class 110 (1968): the ALU slot and its flag, the multiply, s<h[24:21]> by w1[14:12] (5 X:[A<w2[21:17]>], 1, 2 and 6
/// #h[20:5]) or X:[A<w2[21:17]>] <- s<{w2[0], w1[31:29]}> (599), and A<{w1[3:0], h[31]}> <- #h[20:5] (345).  With
/// w3[0] = 0 it jumps to q + sx11(w1[28:18]), offset 0 too, on p<w2[31:28]> as it was, p0 always (178, 470, 1684, 2007, 2150:
/// the three bits above the offset name the stored s).
fn x18Class6(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const slot = class6Slot(state, bundle);
    const alu_dest = bits(w1, 11, 8);
    const p_dest = bits(w2, 16, 13);
    const dest_a = bits(w1, 3, 0) << 1 | h >> 31;
    const dest_s = bits(h, 24, 21);
    const mux = bits(w1, 14, 12);
    const alu = try slot.once(state, alu_dest != 0) orelse return;
    const flag: ?bool = if (p_dest == 0) null else try class6Flag(state, bundle, slot, alu) orelse return;
    const at = state.readA(bits(w2, 21, 17));
    const off = sx11(bits(w1, 28, 18));
    const jumps_on = bits(w2, 31, 28);
    if (bundle[3] & 1 == 0 and (jumps_on == 0 or state.p[jumps_on] == 1)) state.pending_jmp_offset = off;
    const stored = state.s[(w2 & 1) << 3 | w1 >> 29] & M24;
    // The multiply beside the X read reads xd before the read sets it (689).
    if (bits(w2, 12, 9) != 0 or bits(w2, 27, 24) != 0) try execX18Mpy(state, bundle);
    if (bits(w2, 23, 22) == 3) state.putX(gpa, at, stored) catch return RunError.OutOfMemory;
    if (mux == 5) try execX18Xrd(gpa, state, bundle) else if (dest_s != 0) {
        state.setS(dest_s, switch (mux) {
            // 2145: the ALU slot's flag negated.
            0 => @intFromBool(!(try slot.anyFlag(state, alu) orelse return)),
            1, 2, 6 => bits(h, 20, 5),
            else => return RunError.UnknownForm,
        });
    }
    // 2156 (kit 748): the X unit's read stays in the latch whether a slot takes it or not, as 2153's.
    if (mux != 5 and bits(w2, 23, 22) == 1) state.latchX(at);
    if (alu_dest != 0) state.setS(alu_dest, alu.?);
    if (flag) |on| state.p[p_dest] = @intFromBool(on);
    if (dest_a != 0) state.setA(dest_a, bits(h, 20, 5));
}

/// Class 110's p by w3[9:8]: 0 the ALU slot's flag; 1 set (470, three words; not understood); 2 whether the pair of the
/// multiply's operands, s<w2[4:1]> : s<w2[8:5]>, is at least the pair s<{w2[0], w1[31:29]}> : s<w3[13:10]>, unsigned (2065,
/// kit 696, one word; that equal pairs give 1 is INFERRED from its use).
fn class6Flag(state: *State, bundle: []const u32, slot: x18_zig.Slot, alu: ?u32) RunError!?bool {
    const w2 = bundle[2];
    const w3 = bundle[3];
    return switch (bits(w3, 9, 8)) {
        0 => slot.anyFlag(state, alu),
        2 => pairOf(state, bits(w2, 4, 1), bits(w2, 8, 5)) >= pairOf(state, (w2 & 1) << 3 | bundle[1] >> 29, bits(w3, 13, 10)),
        else => true,
    };
}

fn pairOf(state: *const State, hi: u32, lo: u32) u64 {
    return @as(u64, sReg(state, hi) & M24) << 24 | sReg(state, lo) & M24;
}

test "x16 00200016 42046001 zeroes s1 and writes A2 <- A1 + R1 (fact 1038)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.a[1] = 0x210;
    state.r[1] = 0x3001;
    state.a[2] = 0x220;
    try executeBundle(testing.allocator, &state, &.{ 0x00200016, 0x42046001, 0x40000080 });
    try testing.expectEqual(@as(u32, 0), state.s[1]);
    try testing.expectEqual(@as(u32, 0x3211), state.a[2]);
}

test "x16 with S1 01005000 loads s1 from X:[A3] under p1 clear (fact 1039)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00200016, 0x01005000, 0x01FFE638 };
    state.a[3] = 0x777;
    try state.putX(testing.allocator, 0x777, 0x5A3C);
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[1]);
    try testing.expectEqual(@as(u32, 0x777), state.a[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, -13), state.pending_jmp_offset); // 1767
}

test "x16 44029536 loads A4 with its immediate (fact 1041)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[4] = 0x240;
    try executeBundle(testing.allocator, &state, &.{ 0x44029536, 0x00040052, 0xE1A70019 });
    try testing.expectEqual(@as(u32, 0x14A9), state.a[4]);
}

test "x18 8e000018 steps e6 and e3 with old values first (fact 1054)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[4] = 0x423;
    state.s[8] = 0x823;
    state.e[3] = 0x1030;
    state.e[6] = 0x1060;
    state.a[15] = 0x2F0;
    try executeBundle(testing.allocator, &state, &.{ 0x8E000018, 0x42250831, 0x28110635, 0xEC0781D2 });
    try testing.expectEqual(@as(u32, 0x423), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1061), state.e[2]);
    try testing.expectEqual(@as(u32, 0x102F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x2F1), state.a[3]);
}

test "x18 0e000018 copies s6 into s2 and shifts s4 into s8 (facts 1059, 1757)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[6] = 0x623;
    state.s[3] = 0xFFFFFD;
    state.s[4] = 0x100;
    try executeBundle(testing.allocator, &state, &.{ 0x0E000018, 0x6804E800, 0x00040001, 0x81044118 });
    try testing.expectEqual(@as(u32, 0x623), state.s[2]);
    try testing.expectEqual(@as(u32, 0x800), state.s[8]);
}

test "x19 10a28819 jumps +0x123B loading e6, 10000016 jumps -5 on p2 with e2 - R2 (facts 1127-1131)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[6] = 0x1060;
    state.r[2] = 0x3002;
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(?i32, 0x123B), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x4453), state.e[6]); // 1127's seeded frame: R2 + 0x1451
    var z = State{};
    defer z.deinit(testing.allocator);
    try executeBundle(testing.allocator, &z, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(u32, 0x1451), z.e[6]); // 1321
    var b = State{};
    defer b.deinit(testing.allocator);
    b.e[2] = 0x1020;
    b.r[2] = 0x1234;
    for (1..16) |k| b.p[k] = @intFromBool(k != 2);
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, null), b.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0xFDEC), b.e[2]);
    b.p[2] = 1;
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, -5), b.pending_jmp_offset);
}

test "3801e017 steps R7 down 0x3C and jumps back 4 on p2 (facts 1134, 1135)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[7] = 0x3007;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(u32, 0x2FCB), state.r[7]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(?i32, -4), state.pending_jmp_offset);
}

test "c0400668 changes nothing and 00000016 54640000 clears e6 and R7 (facts 1125, 1126)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{0xC0400668});
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
    try testing.expectEqual(@as(u32, 0), state.e[6]);
    try testing.expectEqual(@as(u32, 0), state.r[7]);
    try testing.expectEqual(@as(u32, 0x1050), state.e[5]);
    try testing.expectEqual(@as(u32, 0x3008), state.r[8]);
}

test "00000016 01181848 80012800 clears R3 and nothing else (00000016 01181848 .., 1398)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.s[k] = 0x100 * @as(u32, @intCast(k)) + 0x23;
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.setA(k, 0x200 + 0x10 * @as(u32, @intCast(k)));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
        state.p[k] = @intCast(k & 1);
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(u32, 0), state.r[3]);
    var want = before.r;
    want[3] = 0;
    try testing.expectEqual(want, state.r);
    try testing.expectEqual(before.s, state.s);
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(before.p, state.p);
    try testing.expectEqual(before.readA(12), state.readA(12));
}

test "00000016 01181848 80012800 jumps to q + 0x94 on p9 (00000016 01181848 .., 1399)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, 0x94), state.pending_jmp_offset);
}

test "00000016 54640000 4002e740 sets p1 and moves no other p (1388, mk161)" {
    for ([_]u8{ 0, 1 }) |p| {
        for ([_]u32{ 0x13CE, 0, 0x8000 }) |e6| {
            var state = State{};
            defer state.deinit(testing.allocator);
            for (1..16) |k| state.p[k] = p;
            state.e[6] = e6;
            state.r[7] = 0x3007;
            try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
            var want: [16]u8 = @splat(p);
            want[0] = 1;
            want[1] = 1;
            try testing.expectEqual(want, state.p);
            try testing.expectEqual(@as(u32, 0), state.e[6]);
        }
    }
}

test "00000019 c5d80000 jumps back 0xE8A on p1 (1975) and 80000019 60004200 sets e1 <- e4 - 1, p6 <- A11 <= 0 (facts 1119, 1492, 1970)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 });
    try testing.expectEqual(@as(?i32, -0xE8A), state.pending_jmp_offset);
    var b = State{};
    defer b.deinit(testing.allocator);
    for (1..16) |k| b.p[k] = 1;
    b.e[1] = 0x1010;
    b.e[4] = 0x1040;
    b.setA(11, 0x2B0);
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0x103F), b.e[1]);
    b.e[4] = 0;
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0xFFFF), b.e[1]);
    for (1..16) |k| try testing.expectEqual(@as(u8, if (k == 6) 0 else 1), b.p[k]);
    b.setA(11, 0);
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u8, 1), b.p[6]);
}

test "80025416 jumps +32 on p3 alone and writes e3 <- 0x12A0 (facts 1114, 1491)" {
    for ([_]struct { mask: u16, taken: bool }{
        .{ .mask = 1 << 3, .taken = true },
        .{ .mask = 0b1110, .taken = true },
        .{ .mask = 1 << 1, .taken = false },
        .{ .mask = 1 << 2, .taken = false },
        .{ .mask = (1 << 5) | (1 << 9), .taken = false },
        .{ .mask = (1 << 14) | (1 << 15), .taken = false },
        .{ .mask = 0, .taken = false },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| state.p[k] = @intCast((c.mask >> @intCast(k)) & 1);
        state.pc = 0xC51;
        try executeBundle(testing.allocator, &state, &.{ 0x80025416, 0x01180019, 0x80004000 });
        try testing.expectEqual(if (c.taken) @as(?i32, 32) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x12A0), state.e[3]);
    }
}

test "00200018 40030030 counts e5 down into p3 and clears s1 (fact 1113)" {
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.s[1] = 0x77;
        try executeBundle(testing.allocator, &state, &.{ 0x00200018, 0x40030030, 0x00028055, 0x00000000 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0), state.s[1]);
    }
}

test "00000396 copies e5 into s2, flips s3 bit 0 and jumps on p1 (facts 1065, 1084)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00000396, 0x93100008, 0x6609E012 };
    state.e[5] = 0x1050;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1050), state.s[2]);
    try testing.expectEqual(@as(u32, 0x322), state.s[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.s[3] = 0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 1), state.s[3]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x27), state.pending_jmp_offset);
}

test "x18 80a00018 clears s5 and copies e6 and A5 (fact 1066)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    state.e[6] = 0x1060;
    state.a[5] = 0x250;
    try executeBundle(testing.allocator, &state, &.{ 0x80A00018, 0x01430001, 0x00028000, 0x0C528000 });
    try testing.expectEqual(@as(u32, 0), state.s[5]);
    try testing.expectEqual(@as(u32, 0x1060), state.e[5]);
    try testing.expectEqual(@as(u32, 0x250), state.a[3]);
}

test "an x16 loads s8 through A13 (fact 1073)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[13] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x01000016, 0x01005000, 0x01FFFCD8 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[8]);
}

test "an x16 loads s3 through A1 like 1073's s8 through A13 (facts 1073, 1076)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[1] = 0x777;
    state.s[8] = 0x823;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[3]);
    try testing.expectEqual(@as(u32, 0x823), state.s[8]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(?i32, -2), state.pending_jmp_offset); // 1767
}

test "x18 1e200018 accumulates on s12, adds s7 + s10 and loads s1 through A8 (facts 1075, 1752)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[7] = 0x823;
    state.s[10] = 0x923;
    state.s[12] = 0xC23;
    state.a[8] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x1E200018, 0x80005AA0, 0x00500E2B, 0xC0742C39 });
    try testing.expectEqual(@as(u32, 0xC23), state.s[7]);
    try testing.expectEqual(@as(u32, 0x1146), state.s[10]);
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[1]);
}

test "0x18 class 110 with w3[0] = 0 and offset 0 jumps to itself, with w3[0] = 1 it runs on (2150, kit 744)" {
    for ([_]?i32{ 0, null }, 0..) |want, on| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try executeBundle(testing.allocator, &state, &.{ 0x1EC01818, 0x00005771, 0x004413E2, 0xC0500048 | @as(u32, @intCast(on)) });
        try testing.expectEqual(want, state.pending_jmp_offset);
    }
}

test "0x18 class 110 jumps q - 0x4D on p1 beside its X store (2007, kits 688, 695)" {
    for ([_]?i32{ null, -0x4D }, 0..) |want, p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.a[11] = 0x2B0;
        state.p[1] = @intCast(p);
        try executeBundle(testing.allocator, &state, &.{ 0x1E000C18, 0x5ECC8DB1, 0x10D604DA, 0xC0500028 });
        try testing.expectEqual(want, state.pending_jmp_offset);
    }
}
