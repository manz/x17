//! Low5 0x0E: ld0e, psel and the 0x0E moves.

const std = @import("std");
const testing = std.testing;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;
const aluWordOv = alu_zig.aluWordOv;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const shl7 = num_zig.shl7;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const agu_zig = @import("agu.zig");
const aDest = agu_zig.aDest;

const x00_zig = @import("x00.zig");
const x01Xori = x00_zig.x01Xori;

const x16_zig = @import("x16.zig");
const x16AluOp = x16_zig.x16AluOp;

/// low5 0x0E, head[31] = 0, code != 0x23 (fact 221): s<S[11:8]> <-
/// ALU05[head[30:25]](a = s<S[7:4]>, b = s<S[31:28]>), m = S[17:15]; and
/// s<head[24:21]> <- mux S[14:12]: c / # / # / D[7:0]<<8 / (D<<7)[15:0] / D / # /
/// the ALU result, # = head[20:5], D = X:[A<xi>], c = execPtest's value.
pub fn execX0E(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    // S[18] = 0 hung every run with the engine cycling q..q+4 (63 of 63, two passes; the
    // measured rows all have S[18] = 1): refused.
    if ((sw >> 18) & 1 == 0) return RunError.UnknownForm;
    const mux: u32 = (sw >> 12) & 7;
    const alu_dest: u32 = (sw >> 8) & 0xF;
    const alu_val: u32 = if (alu_dest == 0 and mux != 7) 0 else blk: {
        // 1341 (mk110): code 9 (addi) takes its # from S[23:20] (8 - s7 at m 5: 0x100 gave
        // 0xFFFF08); 1898 (kit 657): the shifts of codes 0 to 5 too (code 3, m 2, # 3).
        const code: u32 = (h >> 25) & 0x3F;
        const imm4: u32 = if (code <= 5 or code == 9) (sw >> 20) & 0xF else 0;
        const word: u32 = (code << 5) | (((sw >> 15) & 7) << 23) | (imm4 << 19);
        // 1241: x0e's ALU equals the one-syllable alu's for every code at m = 0 (63 codes).
        break :blk (try aluWordOv(word, sx24(state.s[(sw >> 4) & 0xF]), sx24(state.s[(sw >> 28) & 0xF]), true)) orelse return RunError.UnknownForm;
    };
    const imm: u32 = (h >> 5) & 0xFFFF;
    const hd: u32 = (h >> 21) & 0xF;
    const d: u32 = if (mux >= 3 and mux <= 5) blk: {
        const xi = state.x16_xi orelse return RunError.UnknownForm;
        break :blk state.readX(state.readA(xi & 0x1F)) orelse 0;
    } else 0;
    const hv: u32 = switch (mux) {
        0 => blk: {
            const pv: u8 = state.p[(sw >> 24) & 0xF];
            break :blk switch ((sw >> 21) & 7) {
                0 => if (pv == 0) 1 else 0,
                1 => pv,
                // 972: 7 gives 0 with p10 clear or set.
                7 => 0,
                else => return RunError.UnknownForm,
            };
        },
        // 1255: mux 1's immediate is sign-extended (0xFFFF -> 0xFFFFFF, 0x8435 -> 0xFF8435);
        // 2 and 6 are taken the same way, unmeasured past bit 15.
        1, 2, 6 => sx16To24(imm),
        3 => (d & 0xFF) << 8,
        4 => shl7(d),
        5 => d,
        else => alu_val,
    };
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
    if (hd != 0) state.s[hd] = hv;
    // 1309: ld0e's A load runs here too, A<2 * S[3:0] + head[31]> = A<2 * S[3:0]> <- #head[20:5]
    // (ld0e's 4n + 1 + 2 * S[0] with head[31] = 1): 1d0083ae 04040006 loads A12 <- 0x41D.  A0 is unmeasured.
    const a_idx = try aDest(h, sw);
    if (a_idx != 0) state.setA(a_idx, imm);
}

/// psel, low5 0x0E with head[30:25] = 0x23 (fact 126, 152): s<S[11:8]> <- c ? r : b with
/// c = p<S[27:24]> (S[21] = 0 inverts) and r = X16_ALU(a = s<S[31:28]>, b = s<S[7:4]>); and
/// shape A's head write (531), s<head[24:21]> <- mux S[14:12]: 0 zero (152), 1/2/6
/// #head[20:5]; the other muxes are OPEN and refused.
pub fn execPsel(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const h = bundle[0];
    const s1 = bundle[1];
    const hv: u32 = switch ((s1 >> 12) & 7) {
        0 => 0,
        1, 2, 6 => (h >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    const raw: u8 = state.p[(s1 >> 24) & 0xF];
    const pv: u8 = if ((s1 >> 21) & 1 == 1) raw else @as(u8, 1) -% raw;
    const b_val: u32 = state.s[(s1 >> 4) & 0xF] & M24;
    const r = try x16AluOp(s1, state.s[(s1 >> 28) & 0xF] & M24, b_val);
    state.s[(s1 >> 8) & 0xF] = if (pv != 0) r & M24 else b_val;
    state.s[(h >> 21) & 0xF] = hv;
    // 1903 (kit 662): ld0e's A load runs here too.
    const a_idx = try aDest(h, s1);
    if (a_idx != 0) state.setA(a_idx, (h >> 5) & 0xFFFF);
}

pub fn execLd0e(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const addr: u32 = (head >> 5) & 0xFFFF;
    // psel shape A's layout (607, replacing 333's s <- 0).  ALU word s<S[11:8]> <- a = s<S[7:4]>
    // op b = s<S[31:28]>, code head[30:25], m S[17:15]: measured codes 14 (m 0 / 2), 22, 51, 6
    // at m 0; 16-21 / 35 / 36 read a + b (569's override set) and the rest are OPEN.
    const alu_dest: u32 = (s1 >> 8) & 0xF;
    // 783: code 0x22 at m 2 over a = s12, b = s14 enables the stream when s12 = 1 and s14 has
    // bit 2 set and bits 1:0 clear; other values leave it off.  s14 with bits 2:1 = 11 starts
    // elsewhere, other operand registers and the ALU result are unmeasured: refused.
    if ((head >> 25) & 0x3F == 0x22 and (s1 >> 15) & 7 == 2) {
        if ((s1 >> 4) & 0xF != 12 or s1 >> 28 != 14 or alu_dest != 0) return RunError.UnknownForm;
        const a12: u32 = state.s[12] & M24;
        const w00000d40: u32 = state.s[14] & M24;
        if (a12 == 1 and w00000d40 & 4 != 0) switch (w00000d40 & 3) {
            0 => state.stream_on = true,
            2 => return RunError.UnknownForm,
            else => {},
        };
    }
    const alu_val: u32 = if (alu_dest == 0) 0 else blk: {
        const code: u32 = (head >> 25) & 0x3F;
        const m: u32 = (s1 >> 15) & 7;
        // 913: code 0x1C is 502's xori table on b and a small i: S[20] and S[21] are i's bits 0
        // and 1, bit 2 read 1 with S[19:18] = 01 (its source is OPEN).  Measured m 1 / 2 / 3 / 7.
        // 968: code 3 m 2 with S[21:18] = 1101 gives b >> 3 (0x923 -> 0x124; b < 0 unmeasured).
        if (code == 3 and m == 2 and (s1 >> 18) & 0xF == 0xD) {
            const b: u32 = state.s[(s1 >> 28) & 0xF] & M24;
            if (b & 0x800000 != 0) return RunError.UnknownForm;
            break :blk b >> 3;
        }
        // 966: code 9 (addi) m 5 with S[21:18] = 0001 gives 8 - b (b = 0x923, 0x100, -5).
        if (code == 9 and m == 5 and (s1 >> 18) & 0xF == 1) break :blk @as(u32, @bitCast(8 - sx24(state.s[(s1 >> 28) & 0xF]))) & M24;
        if (code == 0x1C) {
            if ((s1 >> 18) & 3 != 1 or !(m == 1 or m == 2 or m == 3 or m == 7)) return RunError.UnknownForm;
            const i: i64 = 4 | ((s1 >> 20) & 3);
            break :blk try x01Xori(m, sx24(state.s[(s1 >> 28) & 0xF]), i);
        }
        const ok = (code == 14 and (m == 0 or m == 2)) or ((code == 22 or code == 51 or code == 6) and m == 0);
        if (!ok) return RunError.UnknownForm;
        const word: u32 = (code << 5) | (m << 23);
        break :blk (try aluWord(word, sx24(state.s[(s1 >> 4) & 0xF]), sx24(state.s[(s1 >> 28) & 0xF]))) orelse return RunError.UnknownForm;
    };
    // Head write s<head[24:21]> by mux S[14:12]: 1 / 6 #head[20:5]; 0 the cond on p<S[27:24]>
    // (p0 reads 1) by modifier S[23:21]: 0 !p, 1 p, 2 0, 3 1 (608; 4-7 OPEN); the rest OPEN.
    const hv: u32 = if (dest_s == 0) 0 else switch ((s1 >> 12) & 7) {
        1, 6 => addr,
        0 => blk: {
            const pi: u32 = (s1 >> 24) & 0xF;
            const pv: u32 = @intFromBool(state.p[pi] != 0);
            break :blk switch ((s1 >> 21) & 7) {
                0 => pv ^ 1,
                1 => pv,
                2 => 0,
                3 => 1,
                else => return RunError.UnknownForm,
            };
        },
        else => return RunError.UnknownForm,
    };
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
    if (dest_s != 0) state.s[dest_s] = hv;
    // op[0] = s1[0] adds 2 (fact 287): A<4n + 1 + 2*op[0]>.
    const n: u32 = (s1 >> 1) & 0x7;
    const a_idx: u32 = (4 * n + 1 + 2 * (s1 & 1)) & 0x1F;
    state.setA(a_idx, addr);
}

test "ld0e code 0x1C: s9 <- s9 & 7, A11 <- 0x18B1 (fact 913)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 });
    try testing.expectEqual(@as(u32, 3), state.s[9]);
    try testing.expectEqual(@as(u32, 0x18B1), state.a[11]);
    // m 2 (S[15] flipped): s9 | 7.
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 ^ (1 << 15) });
    try testing.expectEqual(@as(u32, 0x927), state.s[9]);
    // S[21] flipped: i = 5.
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 ^ (1 << 21) });
    try testing.expectEqual(@as(u32, 1), state.s[9]);
}

test "ld0e code 9 m5: s9 <- 8 - s9, s3 <- 0, A15 <- 0 (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x323;
    state.s[9] = 0x923;
    state.a[15] = 0x2F0;
    try executeBundle(testing.allocator, &state, &.{ 0x9260000e, 0x9086e907 });
    try testing.expectEqual(@as(u32, 0xFFF6E5), state.s[9]);
    try testing.expectEqual(@as(u32, 0), state.s[3]);
    try testing.expectEqual(@as(u32, 0), state.a[15]);
}

test "ld0e code 3 m2: s3 <- s9 >> 3 (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0x8602688e, 0x90350307 });
    try testing.expectEqual(@as(u32, 0x124), state.s[3]);
    try testing.expectEqual(@as(u32, 0x1344), state.a[15]);
}
