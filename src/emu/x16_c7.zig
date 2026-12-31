//! 0x16 with a second slot word of class 111: one X read or Y read, the ALU, an e, an A and two stores.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16To24 = num_zig.sx16To24;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

const slot_zig = @import("alu_slot.zig");
const Slot = slot_zig.Slot;
const sReg = slot_zig.sReg;

const x16_zig = @import("x16.zig");

/// 1894 (kits 657, 658, 90, 116, 214, 778, 840, 855, 879, 1385, 1738, 1743): everything is read before the bundle writes.
///   s<h[24:21]>    <- by S1[14:12] (loadValue)
///   s<S1[11:8]>    <- v, the ALU (aluValue)
///   e<S1[23:20]>   <- S2[20] = 1: #h[20:5] with S2[17], else v; S2[20] = 0: AGU10[S1[27:24]](e<S2[24:21]>) (2128)
///   A<{S1[3:0], h[31]}> <- #h[20:5] with S2[17], else v
///   X:[A<S2[12:8]>] <- s<S1[31:28]> with S2[14:13] = 11
///   Y:[e<S2[24:21]>] <- s<S2[3:0]> with S2[18] and S2[16]
pub fn execX16C7(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const imm: u32 = (h >> 5) & 0xFFFF;
    const picks_imm = (s2 >> 17) & 1 == 1;
    const e_steps = (s2 >> 20) & 1 == 0;
    const s_dest: u32 = (s1 >> 8) & 0xF;
    const e_dest: u32 = (s1 >> 20) & 0xF;
    const a_dest: u32 = ((s1 & 0xF) << 1) | (h >> 31);
    if ((s1 >> 18) & 1 == 0) state.arm_now = true;
    const load_dest: u32 = (h >> 21) & 0xF;
    const load = if (load_dest != 0) try loadValue(state, bundle) else 0;
    // 1483, 1986: the slot works the stream even when nothing keeps the value.
    const taken: ?u32 = try commonSlot(state, bundle).once(state, false) orelse return;
    const uses_alu = s_dest != 0 or (!picks_imm and (a_dest != 0 or (e_dest != 0 and !e_steps)));
    const v: u32 = if (uses_alu) taken orelse try aluValue(state, bundle) else 0;
    const word: u32 = if (picks_imm) imm else v & 0xFFFF;
    const at_e: u32 = state.e[(s2 >> 21) & 0xF];
    const e_val: u32 = if (!e_steps) word else try sentTo(e_dest, agu10Eval((s1 >> 24) & 0xF, at_e, 0));
    const x_val: u32 = state.s[(s1 >> 28) & 0xF] & M24;
    const y_val: u32 = state.s[s2 & 0xF] & M24;
    if ((s2 >> 13) & 3 == 3) state.putX(gpa, state.readA((s2 >> 8) & 0x1F), x_val) catch return RunError.OutOfMemory;
    if ((s2 >> 18) & 1 == 1 and (s2 >> 16) & 1 == 1) state.putY(gpa, at_e, try yData(state, s2 & 0xF, y_val)) catch return RunError.OutOfMemory;
    state.setS(s_dest, v & M24);
    state.setS(load_dest, load);
    state.setE(e_dest, e_val);
    if (!e_steps) state.sendE0(try sentTo(0, agu10Eval((s1 >> 24) & 0xF, at_e, 0)));
    if (a_dest != 0) state.setA(a_dest, word);
}

/// S1[14:12]: 0 and 7 give 0, 1 the Y word signed, 2 the Y word, 3 the Y word << 8, 5 the X word with S2[19] (at A<S2[12:8]>, latched
/// with S2[13]) or the Y word with S2[18], 6 #h[20:5].  A Y word loaded in a word of S1 class 000 sets yd (521, 571); mux 1 signs it there too (2105, kit 731).
fn loadValue(state: *State, bundle: []const u32) RunError!u32 {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const mux: u32 = (s1 >> 12) & 7;
    const plain = s1 >> 29 == 0;
    const y: u32 = if (mux >= 1 and mux <= 3 or mux == 5 and (s2 >> 18) & 3 == 1) state.loadY(state.e[(s2 >> 21) & 0xF]) else (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & M24;
    switch (mux) {
        0, 7 => return 0,
        1 => {
            if (!plain) return sx16To24(y);
            if ((s2 >> 18) & 3 != 1) return RunError.UnknownForm;
            state.yd = y;
            return sx16To24(y);
        },
        2 => return y,
        3 => return if (plain) RunError.UnknownForm else (y << 8) & M24,
        5 => {
            if ((s2 >> 19) & 1 == 0) {
                if ((s2 >> 18) & 1 == 0) return RunError.UnknownForm;
                state.yd = y;
                return y;
            }
            if ((s2 >> 13) & 1 == 1) state.x16_xi = (s2 >> 8) & 0x1F;
            const at = state.x16_xi orelse return RunError.UnknownForm;
            if (at == 0) return RunError.UnknownForm;
            return (state.readX(state.readA(at & 0x1F)) orelse 0) & M24;
        },
        6 => return (bundle[0] >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    }
}

/// The ALU slot's fields: code h[30:25], m S1[17:15], # S2[7:4], a s<S1[7:4]>, b s<S2[28:25]>.  What steers it is not known.
fn commonSlot(state: *const State, bundle: []const u32) Slot {
    const s2 = bundle[2];
    return .{
        .code = (bundle[0] >> 25) & 0x3F,
        .m = (bundle[1] >> 15) & 7,
        .n = (s2 >> 4) & 0xF,
        .s = .{ sReg(state, (bundle[1] >> 4) & 0xF), sReg(state, (s2 >> 25) & 0xF) },
        .p = .{ true, true },
    };
}

/// The class-111 ALU word where it leaves the stream alone; codes 0x20 to 0x22 give 0 under m 0 then.
/// S1[18] = 0 arms the halt deadline (116's "ops 0 to 3 wedge"; 1902, kits 658, 664): the op is S1[17:15] either way.
fn aluValue(state: *State, bundle: []const u32) RunError!u32 {
    const s1 = bundle[1] | 1 << 18;
    const s2 = bundle[2];
    const code: u32 = (bundle[0] >> 25) & 0x3F;
    const n: u32 = (s2 >> 4) & 0xF;
    const a = state.s[(s2 >> 25) & 0xF];
    if (code >= 0x20 and code <= 0x22 and (s1 >> 15) & 0xF == 8) return 0;
    // 431, 1743: code 0x1C with op 5 and S1[15] = 1 masks a with n.
    if (code == 0x1C and (s1 >> 15) & 0xF == 0xB) return a & n;
    return try x16_zig.x16PostValue(state, code, s1, s2);
}

test "0x16 class 111 (1894): S2[20] and S2[17] pick what e and A take" {
    const gpa = testing.allocator;
    const Case = struct { w: [3]u32, e: u4 = 0, ev: u32 = 0, a: u5 = 0, av: u32 = 0 };
    for ([_]Case{
        .{ .w = .{ 0x00229516, 0x10041002, 0xE0E66400 }, .a = 4, .av = 0x14A8 }, // #h[20:5]
        .{ .w = .{ 0x00200016, 0x04E45000, 0xE148A200 }, .e = 14, .ev = 0x109F }, // e10 - 1
        .{ .w = .{ 0x00E00016, 0x02145000, 0xE028A400 }, .e = 1, .ev = 0x1011 }, // e1 + 1
        .{ .w = .{ 0x9C023036, 0x00750303, 0xE6E28000 }, .e = 7, .ev = 0x1070, .a = 7, .av = 0x1181 }, // e7 kept
        .{ .w = .{ 0x1C000016, 0x00150008, 0xFC100000 }, .e = 1, .ev = 0xE23, .a = 16, .av = 0xE23 }, // s14
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        for (1..16) |k| {
            state.e[k] = @intCast(0x1000 + 0x10 * k);
            state.s[k] = @intCast(0x100 * k + 0x23);
        }
        try executeBundle(gpa, &state, &c.w);
        if (c.e != 0) try testing.expectEqual(c.ev, state.e[c.e]);
        if (c.a != 0) try testing.expectEqual(c.av, state.readA(c.a));
    }
}

test "0x16 class 111 takes the stream's next bits with code 0x20 under m 0 (2129, kit 672)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.queueStream(testing.allocator, &.{ 0x12, 0x34 });
    state.stream_on = true;
    try executeBundle(testing.allocator, &state, &.{ 0x40800236, 0x00046200, 0xE0250034 });
    try testing.expectEqual([3]u32{ 1, 0x11, 4 }, [3]u32{ state.s[2], state.s[4], @intCast(state.stream_bit) });
}

test "0x16 class 111 (1894): the ALU's shift reaches s and e" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[4] = 0x423;
    try executeBundle(gpa, &state, &.{ 0x06021156, 0x30250300, 0xE8126130 });
    try testing.expectEqual(@as(u32, 0x84), state.s[3]);
}

test "0x16 class 111 with S1[18] = 0 runs its ALU and arms the halt deadline (1902, kits 658, 664)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[7] = 0x723;
    try executeBundle(gpa, &state, &.{ 0x06E00056, 0x00396000, 0xEE100080 });
    try testing.expect(state.arm_now);
    try testing.expectEqual([2]u32{ 7, 2 }, [2]u32{ state.e[3], state.s[7] });
}
