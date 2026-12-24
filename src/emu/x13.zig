//! Low5 0x13.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const agu3Eval = agu_zig.agu3Eval;
const aguWraps = agu_zig.aguWraps;
const wrapOnce = agu_zig.wrapOnce;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const roundShr = num_zig.roundShr;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// S class 101, reads before writes: the ALU slot, s<h[18:15]> <- code h[10:5] of s<h[14:11]> and s<h[22:19]>,
/// which leaves the slot no # field (own-x13st); with S[19] a multiply, s<S[14:11]> <- round(s<S[6:3]> * s<{S[2:0], h[31]}> / 2^23) over 24-bit operands (128, 697);
/// with S[16:15] = 3 a store, X:[A<h[30:26]>] <- s<S[28:25]> (535), the multiply or not (1865, INFERRED).  Refused: S[18:17],
/// S[23:22], S[10:7] (unmodelled), S[16:15] = 1 / 2, one s for both writes.
pub fn execX13Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    // 1944 (kits 657, 688): s<S[10:7]> <- the product's low 24 bits, doubled unless S[23] is set.
    const low_dest: u32 = (sw >> 7) & 0xF;
    const whole = (sw >> 23) & 1 == 1;
    if ((sw >> 17) & 3 != 0 or (sw >> 22) & 1 != 0) return RunError.UnknownForm;
    const store: bool = switch ((sw >> 15) & 3) {
        0 => false,
        3 => true,
        else => return RunError.UnknownForm,
    };
    const dest: u32 = if ((sw >> 19) & 1 == 1) (sw >> 11) & 0xF else 0;
    const alu_dest: u32 = (h >> 15) & 0xF;
    if (dest != 0 and (whole or dest == alu_dest or dest == low_dest)) return RunError.UnknownForm;
    if (low_dest != 0 and low_dest == alu_dest) return RunError.UnknownForm;
    // 24x24 operands (697: 0x400000 * 0x400000 gives 0x200000).
    const prod: i64 = @as(i64, sx24(state.s[(sw >> 3) & 0xF])) * sx24(state.s[2 * (sw & 7) + (h >> 31)]);
    const alu_v: ?u32 = if (alu_dest == 0) null else try aluWord(h & ~@as(u32, 0xF << 19), sx24(state.s[(h >> 11) & 0xF]), sx24(state.s[(h >> 19) & 0xF])) orelse
        return RunError.UnknownForm;
    if (store) state.putX(gpa, state.readA((h >> 26) & 0x1F), state.s[(sw >> 25) & 0xF] & M24) catch return RunError.OutOfMemory;
    if (dest != 0) state.s[dest] = @truncate(@as(u64, @bitCast(roundShr(prod, 23))) & M24);
    if (low_dest != 0) state.s[low_dest] = @truncate(@as(u64, @bitCast(if (whole) prod else prod << 1)) & M24);
    if (alu_v) |v| state.s[alu_dest] = v;
}

pub fn execX13Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_e: u32 = (s1 >> 9) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const dest_r: u32 = (s1 >> 25) & 0xF;
    const x_e: u32 = (s1 >> 21) & 0xF;
    const y_r: u32 = (s1 >> 13) & 0xF;
    const fn_op: u32 = (s1 >> 17) & 0xF;
    // 1373: x is read before the bundle's e write (0005da93 284cc500: e2 <- #0x2ED4 and R4 <- e2 +
    // R6 took the old e2 = 0 on silicon, not 0x2ED4).
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    const v = try agu10Eval(fn_op, x_val, y_val);
    // 1850 (kit 637): A<{S[3:0], h[31]}> <- AGU3 fn h[25:21] of A<h[30:26]> and R<S[16:13]> (10a07ff3 2c038305: A10 <-
    // A4; 14429ed3 2000ee07: A14 <- A5 + R7).
    const dest_a: u32 = 2 * (s1 & 0xF) + (head >> 31);
    // 1960 (kit 687): R<S[7:4]> wraps it.
    const fn_a: u32 = (head >> 21) & 0x1F;
    const sum = agu3Eval(fn_a, state.readA((head >> 26) & 0x1F), y_val, 0);
    if (dest_a != 0) state.setA(dest_a, if (aguWraps(fn_a)) wrapOnce(state, sum, (s1 >> 4) & 0xF) else sum);
    if (dest_e != 0) state.e[dest_e] = imm;
    if (dest_r != 0) state.r[dest_r] = v;
}

test "a class-001 x13 moves an A register beside its R and e writes (1850)" {
    for ([_]struct { w: [2]u32, a10: u32 = 0x240, r6: u32 = 0x300C }{
        .{ .w = .{ 0x10A07FF3, 0x2C038305 } },
        .{ .w = .{ 0x10807FF3, 0x2C038305 }, .a10 = 0xFDC0 },
        .{ .w = .{ 0x10E07FF3, 0x2C038305 }, .a10 = 0x23F },
        .{ .w = .{ 0x14A07FF3, 0x2C038305 }, .a10 = 0x250 },
        .{ .w = .{ 0x10A07FF3, 0x2C018305 }, .r6 = 0 },
        .{ .w = .{ 0x10A07FF3, 0x2C078305 }, .r6 = 0x300D },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(4, 0x240);
        state.setA(5, 0x250);
        state.r[12] = 0x300C;
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual([3]u32{ c.a10, c.r6, 0x3FF }, [3]u32{ state.readA(10), state.r[6], state.e[1] });
    }
}

test "a class-101 x13 stores X beside its sum, no multiply needed (1865)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(10, 0x240);
    state.s[2] = 0xCB;
    state.s[4] = 0x80;
    state.s[10] = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x282151D3, 0xA4018000 });
    try testing.expectEqual([2]?u32{ 0xCB, 0x83 }, [2]?u32{ state.getX(0x240), state.s[2] });
}
