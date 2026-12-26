//! Low5 0x19 with w3 class 000: the address units, the ALU slot, one X and one Y access (fact 1863).

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10IEval = agu_zig.agu10IEval;
const agu10qEval = agu_zig.agu10qEval;
const aguFlag = agu_zig.aguFlag;
const aguXrEval = agu_zig.aguXrEval;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;

const x03_zig = @import("x03.zig");
const SPut = x03_zig.SPut;

/// What the units and the two reads give, all taken before any write.
const Units = struct { ten: u32, count: u32, three: u32, flag: bool, x: u32, y: u32 };

/// 1863 (kit 649).  ten = fn w1[27:24] of x = e<w3[28:25]>, y = R<w3[14:11]> (AGU10 with w2[25], else AGU10Q with
/// q = e<w2[7:4]>); count = q - 1 with w2[25], else ten; three = fn w3[24:20] of A<w3[19:15]> and y.
fn units(state: *State, bundle: []const u32) RunError!Units {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const e_at = state.e[(w3 >> 25) & 0xF];
    const r = state.r[(w3 >> 11) & 0xF];
    const q = state.e[(w2 >> 4) & 0xF];
    const agu10 = (w2 >> 25) & 1 == 1;
    const ten = if (agu10) try agu10IEval((w1 >> 24) & 0xF, e_at, r, 0) else agu10qEval((w1 >> 24) & 0xF, e_at, r, q);
    const count = if (agu10) (q -% 1) & 0xFFFF else ten;
    const fn_op: u32 = (w3 >> 20) & 0x1F;
    const a_at = state.readA((w3 >> 15) & 0x1F);
    const three = aguXrEval(fn_op, a_at, r);
    // p by w3[0]: the count > 0, or three's compare (862 to 867, 1557).
    const flag = if (w3 & 1 == 0) sx16(count) > 0 else aguFlag(state, fn_op, (w3 >> 15) & 0x1F, r);
    if ((w2 >> 22) & 3 == 1) state.xd = (state.readX(state.readA((w2 >> 17) & 0x1F)) orelse 0) & M24;
    if ((w2 >> 26) & 1 == 1 and (w2 >> 16) & 1 == 0) state.yd = (state.getY(e_at) orelse 0) & M24;
    return .{ .ten = ten, .count = count, .three = three, .flag = flag, .x = state.xd, .y = state.yd };
}

/// The word the s slots read: X with w3[1], else Y.
fn readWord(bundle: []const u32, u: Units) u32 {
    return if ((bundle[3] >> 1) & 1 == 1) u.x else u.y;
}

/// s<h[24:21]> by w1[14:12]: 0 and 7 zero, 1 ten signed, 2 ten, 3 the read word << 8, 4 << 7, 5 as it is.  6 is OPEN: #h[20:5] in one word, 0 in another (640).
fn sWord(bundle: []const u32, u: Units) RunError!u32 {
    const word = readWord(bundle, u);
    return switch ((bundle[1] >> 12) & 7) {
        0, 7 => 0,
        1 => sx16To24(u.ten),
        2 => u.ten,
        3 => word << 8,
        4 => word << 7,
        5 => word,
        else => if (bundle[1] >> 29 == 0) 0 else (bundle[0] >> 5) & 0xFFFF,
    } & M24;
}

/// The ALU slot: code h[30:25], m w1[17:15], of s<w1[7:4]> and s<w3[6:3]>.
fn aluSlot(state: *const State, bundle: []const u32) RunError!u32 {
    const word = ((bundle[0] >> 25) & 0x3F) << 5 | ((bundle[1] >> 15) & 7) << 23;
    const a = sx24(state.s[(bundle[1] >> 4) & 0xF]);
    const b = sx24(state.s[(bundle[3] >> 3) & 0xF]);
    return (try aluWord(word, a, b)) orelse RunError.UnknownForm;
}

/// 0x19 with w3 class 000: reads first, then
///   e<w1[23:20]> <- w2[24] ? #h[20:5] : ten; e<w2[11:8]> <- count; R<w3[10:7]> <- w2[31] ? three : ten;
///   A<{w1[3:0], h[31]}> <- w3[2] ? #h[20:5] : three; p<w2[30:27]> <- the flag;
///   s<h[24:21]> by sWord, s<w1[11:8]> <- the ALU slot, s<w2[15:12]> <- the read word (2008; writes to one s are ORed);
///   X:[A<w2[21:17]>] <- s<w1[31:28]> with w2[23:22] = 3; Y:[e<w3[28:25]>] <- s<w2[3:0]> with w2[26] and w2[16].
/// w1[19:18] = 0 leaves the program (kit 649's three rows), a branch by its look: refused.  2 also arms a stop: alone,
/// 28 syllables ran after the word and no more, while a longer program went on past it (1336).  x17 runs on.
pub fn execX19Units(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    if ((w1 >> 18) & 3 == 0) return RunError.UnknownForm;
    const u = try units(state, bundle);
    const imm = (h >> 5) & 0xFFFF;
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const alu = if (alu_dest != 0) try aluSlot(state, bundle) else 0;
    const s_word = try sWord(bundle, u);
    const x_at = state.readA((w2 >> 17) & 0x1F);
    const y_at = state.e[(w3 >> 25) & 0xF];
    if ((w2 >> 22) & 3 == 3) state.putX(gpa, x_at, state.s[w1 >> 28] & M24) catch return RunError.OutOfMemory;
    if ((w2 >> 26) & 1 == 1 and (w2 >> 16) & 1 == 1) state.putY(gpa, y_at, try yData(state, w2 & 0xF, state.s[w2 & 0xF] & M24)) catch return RunError.OutOfMemory;

    var put = SPut{ .state = state };
    put.word((h >> 21) & 0xF, s_word);
    put.word(alu_dest, alu);
    put.word((w2 >> 12) & 0xF, readWord(bundle, u));
    const e_dest: u32 = (w1 >> 20) & 0xF;
    const count_dest: u32 = (w2 >> 8) & 0xF;
    const e_word = if ((w2 >> 24) & 1 == 1) imm else u.ten;
    if (e_dest != 0) state.e[e_dest] = e_word;
    if (count_dest != 0) state.e[count_dest] = if (count_dest == e_dest) e_word | u.count else u.count;
    const r_dest: u32 = (w3 >> 7) & 0xF;
    if (r_dest != 0) state.r[r_dest] = if (w2 >> 31 == 1) u.three else u.ten;
    const a_dest: u32 = (w1 & 0xF) << 1 | h >> 31;
    if (a_dest != 0) state.setA(a_dest, if ((w3 >> 2) & 1 == 1) imm else u.three);
    const p_dest: u32 = (w2 >> 27) & 0xF;
    if (p_dest != 0) state.p[p_dest] = @intFromBool(u.flag);
}

/// Kit 649's frame: e<k> 0x1000 + 0x10 k, R<k> 0x3000 + k, A<k> 0x200 + 0x10 k, s<k> 0x100 k + 0x23, Y:[e<k>] 0xA00 + k.
fn kit649(state: *State) !void {
    for (1..16) |i| {
        const k: u32 = @intCast(i);
        state.e[k] = 0x1000 + 0x10 * k;
        state.r[k] = 0x3000 + k;
        state.setA(k, 0x200 + 0x10 * k);
        state.s[k] = 0x100 * k + 0x23;
        try state.putY(testing.allocator, state.e[k], 0xA00 + k);
    }
}

/// s5 by `mux`, A7 <- three, e3 and R1 <- ten, e2 the count, p4; x = e4 or A4, y = R6, q = e5, no ALU slot.
fn word649(fn_ten: u32, fn_three: u32, mux: u32, w2: u32, w3: u32) [4]u32 {
    return .{ 1 << 31 | 5 << 21 | 0x1234 << 5 | 0x19, fn_ten << 24 | 3 << 20 | 1 << 18 | mux << 12 | 3, 4 << 27 | 2 << 8 | 5 << 4 | w2, 4 << 25 | fn_three << 20 | 4 << 15 | 6 << 11 | 1 << 7 | w3 };
}

test "x19's e, R and count slots: ten, and the stepped count with w2[25] (1863, kit 649)" {
    for ([_][3]u32{ .{ 0, 0, 0x1040 }, .{ 2, 0, 0x1050 }, .{ 2, 1, 0x1041 }, .{ 4, 0, 0xCFFA }, .{ 4, 1, 0x103F }, .{ 6, 0, 0x4046 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit649(&state);
        try executeBundle(testing.allocator, &state, &word649(c[0], 5, 2, c[1] << 25, 0));
        const count: u32 = if (c[1] == 1) 0x104F else c[2];
        try testing.expectEqual([5]u32{ c[2], c[2], c[2], count, @intFromBool(sx16(count) > 0) }, [5]u32{ state.e[3], state.r[1], state.s[5], state.e[2], state.p[4] });
    }
}

test "x19's A slot takes three, or the immediate with w3[2] (1863, kit 649)" {
    for ([_][3]u32{ .{ 0, 0, 0x241 }, .{ 1, 0, 0x23F }, .{ 2, 0, 0x3246 }, .{ 4, 0, 0xFDC0 }, .{ 16, 0, 0x240 }, .{ 16, 4, 0x1234 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit649(&state);
        try executeBundle(testing.allocator, &state, &word649(0, c[0], 0, 0, c[1]));
        try testing.expectEqual(c[2], state.readA(7));
    }
}

test "x19's p is the count's sign with w3[0] = 0, three's compare with 1 (862, 1863)" {
    for ([_][3]u32{ .{ 0x1050, 0, 1 }, .{ 1, 0, 0 }, .{ 1, 1, 1 }, .{ 0x1050, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit649(&state);
        state.e[5] = c[0];
        try executeBundle(testing.allocator, &state, &word649(0, 22, 0, 1 << 25, c[1]));
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[4]);
    }
}

test "x19's s mux shifts the word it reads by 8, 7 or 0 (1863, kit 649)" {
    for ([_][2]u32{ .{ 0, 0 }, .{ 3, 0xA0400 }, .{ 4, 0x50200 }, .{ 5, 0xA04 }, .{ 7, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try kit649(&state);
        try executeBundle(testing.allocator, &state, &word649(0, 0, c[0], 1 << 26, 0));
        try testing.expectEqual(c[1], state.s[5]);
    }
}

test "x19 with w1[19:18] = 0 leaves the program: refused (1863, kit 649)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    var word = word649(0, 0, 0, 0, 0);
    word[1] &= ~@as(u32, 3 << 18);
    try testing.expectError(error.UnknownForm, executeBundle(testing.allocator, &state, &word));
}

test "x19's ALU slot saturates: s11 <- s3 - s15 (1863, kit 598)" {
    for ([_][3]u32{ .{ 0x7FFFFF, 0xF00000, 0x7FFFFF }, .{ 0x800000, 1, 0x800000 }, .{ 0x500, 0x300, 0x200 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[3] = c[0];
        state.s[15] = c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x1E000019, 0x00048BF0, 0x00000000, 0x00000018 });
        try testing.expectEqual(c[2], state.s[11]);
    }
}

test "x19's s<w2[15:12]> takes the X word with w3[1] (2008, kit 687)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(12, 0x2C0);
    try state.putX(testing.allocator, 0x2C0, 0xE000C);
    try executeBundle(testing.allocator, &state, &.{ 0x000252D9, 0x00140000, 0x05594008, 0x02000002 });
    try testing.expectEqual(@as(u32, 0xE000C), state.s[4]);
}
