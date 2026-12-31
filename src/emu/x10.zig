//! Low5 0x10: bcc, ystm, agu10r, ldi2, ealu and the X / Y pairs.

const std = @import("std");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;
const Ten = agu_zig.Ten;
const Slot = @import("alu_slot.zig").Slot;
const sMux = @import("s_mux.zig").sMux;
const Words = @import("s_mux.zig").Words;
const agu10bEval = agu_zig.agu10bEval;
const agu10IEval = agu_zig.agu10IEval;

const slot_zig = @import("alu_slot.zig");
const sReg = slot_zig.sReg;
const headAlu = slot_zig.headAlu;
const headFlag = slot_zig.headFlag;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;
const shiftM2 = alu_zig.shiftM2;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const bits = num_zig.bits;
const sx24 = num_zig.sx24;

const returnToLink = @import("scalar.zig").returnToLink;

const state_zig = @import("state.zig");
const yData = @import("y_store.zig").yData;
const RunError = state_zig.RunError;
const State = state_zig.State;
const sentTo = state_zig.sentTo;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

/// 0x10 with a class-010 second (2200, kits 815 and 816; takes in 109, 110, 514, 868, 890, 897, 1360, 1506, 1525, 1945, 1959 and 2010), every slot reading
/// first:
///   word = Y:[e<h[8:5]>] with S[17:16] = 2, else the last Y word; 3 stores s<S[15:12]> there
///   ten = fn h[20:17] of x = e<h[8:5]>, y = R<h[16:13]>, i = {S[11:0], h[31:28]}, S[20] its count bit
///   e<h[12:9]> <- the word with h[27], else ten; R<S[28:25]> <- ten with h[26], else the word
///   A<h[25:21]> <- the word; e<S[24:21]> <- ten's count, which names no e
/// S[19:18] = 0 arms the halt deadline (kits 650, 651): refused.
pub fn execYstm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    if ((sw >> 18) & 3 == 0) return RunError.UnknownForm;
    const x = state.e[bits(h, 8, 5)];
    const ten = Ten{ .fn_op = bits(h, 20, 17), .counts = (sw >> 20) & 1 == 1, .x = x, .y = state.r[bits(h, 16, 13)], .i = (sw & 0xFFF) << 4 | h >> 28 };
    const port = bits(sw, 17, 16);
    const word = if (port == 2) state.loadY(x) else state.yd;
    if (port == 3) state.putY(gpa, x, try yData(state, bits(sw, 15, 12), state.s[bits(sw, 15, 12)] & M24)) catch return RunError.OutOfMemory;
    state.sendE0(ten.count());
    state.setE(bits(h, 12, 9), if ((h >> 27) & 1 == 1) word else ten.value());
    state.setE(bits(sw, 24, 21), ten.count());
    state.setR(bits(sw, 28, 25), if ((h >> 26) & 1 == 1) ten.value() else word);
    if (bits(h, 25, 21) != 0) state.setA(bits(h, 25, 21), word & 0xFFFF);
}

pub fn execX10Alu(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    // 948: S1[15:14] = 00 also jumps q + 4 * S1[12:0] after two delay bundles (a measured word skips a loop;
    // own-x10alu0's halt sits in a delay slot). 1698 (kit 564): taken only with p<S1[20:17]> set (0a0001d0
    // 80a20017: p1, no other p matters); a field of 0 is unmeasured and taken as always.  A zero offset
    // jumps to the word itself (2167).  S1[30:28] != 0 does not jump. 1711: head[31:30] are the offset's low bits:
    // with them all 8 such words measured land on an instruction, 7 without; measured on cd41a8d0 800203b4
    // and 09d91bb0 820203a6 (kit 573).
    const s1 = bundle[1];
    const ps = (s1 >> 17) & 0xF;
    const taken = ps == 0 or state.p[ps] != 0;
    if ((s1 >> 29) & 3 == 0 and (s1 >> 14) & 3 == 0 and taken) state.pending_jmp_offset = @as(i32, @bitCast(((s1 & 0x1FFF) << 2 | h >> 30) << 17)) >> 17; // 1989
    // 1713 (kit 574): 00800410 with S1[15:14] = 01 reads one stream bit while p<S1[20:17]> is clear,
    // p<S1[28:25]> <- its negation (00800410 84044000 p2, 00800410 82024000 p1, 00800410 8a0a4000 p5); set,
    // it does nothing.
    // 1938 (kits 672, 689; replaces 1936 and the word rules of 1716 and 1722): with m 0 it reads h[22:19] + 1 bits
    // whatever p is, R<S1[24:21]> <- the bits and p<S1[28:25]> <- their value is 0 (the flag INFERRED past one bit).
    const m = (h >> 23) & 7;
    const n = (h >> 19) & 0xF;
    if ((h >> 5) & 0x3F == 0x20 and h & 0x3F07F800 == 0 and (m == 0 or m == 1 and n == 0)) {
        if (m == 1 and (s1 >> 14) & 3 == 1 and state.p[ps] != 0 and ps != 0) return;
        const v = streamBits(state, n + 1) orelse return;
        const rd = (s1 >> 21) & 0xF;
        if (m == 0 and rd != 0) state.setR(rd, v);
        if ((s1 >> 25) & 0xF != 0) state.p[(s1 >> 25) & 0xF] = @intFromBool(v == 0);
        return;
    }
    const dest: u32 = (bundle[1] >> 21) & 0xF;
    if ((h >> 5) & 0x3F == 0x3F and (h >> 23) & 7 == 2) {
        state.setR(dest, shiftM2((h >> 19) & 0xF, state.s[(h >> 11) & 0xF] & 0xFFFF, state.s[(h >> 26) & 0xF] & 0xFFFF));
        return;
    }
    // 1959 (kits 568 to 687; 1712 and 1898 were rows of it): p<S1[20:17]> steers the slot, whose flag p<S1[28:25]> takes.
    const flag = if ((s1 >> 25) & 0xF == 0) null else try headFlag(state, h, ps);
    const v = headAlu(state, h, ps);
    state.setR(dest, v & 0xFFFF);
    state.sendE0(v);
    if (flag) |f| state.p[(s1 >> 25) & 0xF] = @intFromBool(f);
    // 846: the head word's own s dest takes it too (s15 <- s12 << 2 measured).
    state.setS((h >> 15) & 0xF, v);
}

pub fn execBcc(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const s1 = bundle[1];
    // S[8:0] signed 9-bit, scaled by 4; pred S[18:15]; S[14] = 1 wedges.
    const off9: u32 = s1 & 0x1FF;
    const off_signed: i32 = if (off9 & 0x100 != 0)
        @as(i32, @bitCast(off9 | 0xFFFFFE00))
    else
        @as(i32, @intCast(off9));
    if (((s1 >> 14) & 1) != 0) return RunError.UnknownForm;
    const pred_idx: u32 = (s1 >> 15) & 0xF;
    // 846: the head is an ALU word into s<h[18:15]> (one falls through copying s15 into
    // s14); whether it also runs when the branch is taken is unmeasured.
    const h = bundle[0];
    const hd: u32 = (h >> 15) & 0xF;
    if (hd != 0) {
        const a: u32 = state.s[(h >> 11) & 0xF];
        const b: u32 = state.s[(h >> 26) & 0xF];
        state.setS(hd, aluWord(h, sx24(a), sx24(b)));
    }
    // p0 is always true (fact 111 / own-bcc-fwd).  1833: the target is q + 4 * S[8:0] + h[31:30], the
    // head's top bits being the offset's low two: ca0101d0 lands at - 3 * 4 + 3 and 8a0101d0 at + 2 (mk29),
    // 100091d0 at - 4 (mk364), 6c0441d0 at - 0xB (ck161), all with a wide first slot.  A head with 10
    // and offset 0 jumps to the next bundle: beside a back-jump to the same place it starts a loop
    // whose exit slots run once (ck179).
    const low: i32 = @intCast(h >> 30);
    if (pred_idx == 0 or state.p[pred_idx] != 0) state.pending_jmp_offset = off_signed * 4 + low;
}

/// 0x10 with a class-110 second (2200, kits 817 and 818; takes in 132, 766, 767 and 875): the ALU slot, code h[10:5], m S[13:11], n 0, a zero and
/// b s<S[21:18]>, into e<S[6:3]>; s<S[10:7]> <- by the load mux S[24:22] of #h[26:11], the last Y word and #{S[2:0], h[31:11]}.  With S[14] clear
/// the engine never finishes: refused.
pub fn execEalu(state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const h = bundle[0];
    const s1 = bundle[1];
    if ((s1 >> 14) & 1 == 0) return RunError.UnknownForm;
    const slot = Slot{ .code = bits(h, 10, 5), .m = bits(s1, 13, 11), .n = 0, .s = .{ 0, state.s[bits(s1, 21, 18)] & M24 }, .p = .{ true, true } };
    const v: u32 = try slot.value(state) orelse return;
    const words = Words{ .half = bits(h, 26, 11), .word = state.yd, .imm = bits(s1, 2, 0) << 21 | h >> 11 };
    const put = try sMux(state, bits(s1, 24, 22), slot, v, words) orelse return;
    state.setE(bits(s1, 6, 3), v & 0xFFFF);
    state.setS(bits(s1, 10, 7), put);
}

pub fn execYld10(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const low = try yldAlu(state, head, s1);
    const dest_s: u32 = (head >> 21) & 0xF;
    const src_e: u32 = (s1 >> 25) & 0xF;
    const addr: u32 = state.e[src_e];
    const v = (state.getY(addr) orelse 0) & M24;
    state.setS(dest_s, if ((s1 >> 22) & 3 == 1) sx16To24(v) else v); // 2105 (kit 731)
    // 844, 845: e<2*S[2:0] + head[31]> <- #head[20:5] beside the load (137's index rule;
    // e8 <- 0xFD83 seen).  Measured landing in e5 and e8.
    const dest_e: u32 = ((s1 & 7) << 1) | (head >> 31);
    state.setE(dest_e, (head >> 5) & 0xFFFF);
    if (low) |r| state.setS((s1 >> 3) & 0xF, r);
    state.yd = v; // 571
    state.sendE0(addr);
}

/// yld10's ALU slot (1861, 1945): s<S[6:3]> <- code h[30:25] of a = s<S[15:12]> and b = s<S[21:18]>, m S[11:9], the
/// low bit of # S[8]: min for code 0x2A's max (2014, kits 237 to 239, 657, 672, 687, 688).
fn yldAlu(state: *const State, head: u32, s1: u32) RunError!?u32 {
    if ((s1 >> 3) & 0xF == 0) return null;
    const s = [2]u32{ sReg(state, (s1 >> 12) & 0xF), sReg(state, (s1 >> 18) & 0xF) };
    return slot_zig.slotAlu((head >> 25) & 0x3F, (s1 >> 9) & 7, (s1 >> 8) & 1, true, s);
}

/// 0x10 with a class-011 second and S[18], which clear wedges (559, 1836).  2200 (kit 815; takes in 835, 876, 930, 1021, 1305, 1347,
/// 1885, 1959):
///   word = #h[20:5] with S[15], else Y:[e<S[28:25]>] with S[17:16] = 2, else the last Y word; into e<S[6:3]>, R<S[14:11]> and A<h[29:25]>
///   s<S[10:7]> <- the X word, X:[A<{S[2:0], h[31:30]}>] with S[21:20] = 2, else the last one
///   s<h[24:21]> <- by the load mux S[24:22] of #h[20:5] and the X word; it has no ALU slot, so 0 and 7 are 0
pub fn execPair(state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    if ((s1 >> 18) & 1 == 0) return RunError.UnknownForm;
    const imm = bits(head, 20, 5);
    const read = if (bits(s1, 17, 16) == 2) state.loadY(state.e[bits(s1, 28, 25)]) else state.yd;
    const word = if ((s1 >> 15) & 1 == 1) imm else read & 0xFFFF;
    if (bits(s1, 21, 20) == 2) state.latchX(state.xAddr((s1 & 7) << 2 | head >> 30));
    const x = state.xd;
    const mux = bits(s1, 24, 22);
    const put = if (mux == 0 or mux == 7) 0 else try sMux(state, mux, .{ .code = 0, .m = 0, .n = 0, .s = .{ 0, 0 }, .p = .{ true, true } }, null, .{ .half = imm, .word = x, .imm = imm }) orelse 0;
    state.setS(bits(head, 24, 21), put);
    state.setS(bits(s1, 10, 7), x);
    state.setR(bits(s1, 14, 11), word);
    state.setE(bits(s1, 6, 3), word);
    if (bits(head, 29, 25) != 0) state.setA(bits(head, 29, 25), word);
}

/// IMM10_SECONDS of class 001 (fact 74 pass 100); the class-011 ones decode elsewhere.
const LDI2_IMM10_SECONDS = [_]u32{ 0x20040000, 0x20400000, 0x20440000, 0x22463000 };

pub fn execLdi2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const sw = bundle[1];
    // 634: h[31:30] = 00 and a second with S[20:19] = 11, S[18:0] = 0, or one of the class-001
    // IMM10_SECONDS (74 pass 100: no extra write).  Other seconds wedge or are OPEN.  Whether
    // the A load runs with an IMM10 second is unmeasured: A<h[29:25]> != 0 refused there.
    // 1910 covers 966, 1396 and 1632: with S[14] = 1 the bundle also jumps to q + {S[13:0], h[31:30]}, signed, after
    // two delay slots, beside the store or not; forward too (2019, kit 696).
    // 2061 (INFERRED from two words, which wedged when run with no call open): S[18:14] = 5 is the plain jmp's mode 5, a return.
    const returns = (sw >> 14) & 0x1F == 5;
    const jumps = (sw >> 14) & 1 == 1;
    if (head >> 30 != 0 and !jumps) return RunError.UnknownForm;
    // 1247: S[15] = 1 beside the store second (S[16] = 0) stores and runs on; S[16:15] = 11
    // stores, then stops the run with completion like a halt (two shadow bundles assumed, as
    // the halt's); S[16:15] = 10 wedges (refused below).
    const low: u32 = if (returns) sw & 0x180000 else if (jumps) sw & 0x1F8000 else sw & 0x1FFFFF;
    const store = low == 0x180000 or low == 0x188000 or low == 0x198000;
    if (low == 0x198000) state.end_pending = true;
    if (!store) {
        // 914, 966: without the store S[28:15] is 0 (p<S[18:15]> other than p0 is unmeasured); S[14] = 0 fell through
        // with S[13:0] = 4, the one word measured.
        if (std.mem.indexOfScalar(u32, &LDI2_IMM10_SECONDS, sw) == null) {
            if (sw & 0x1FFF_8000 != 0 and !returns) return RunError.UnknownForm;
            if (!jumps and sw != 0x20000004) return RunError.UnknownForm;
        } else if ((head >> 25) & 0x1F != 0) return RunError.UnknownForm;
    }
    if (returns) try returnToLink(state) else if (jumps) state.pending_jmp_offset = @as(i16, @bitCast(@as(u16, @truncate(sw << 2 | head >> 30))));
    const imm: u32 = (head >> 5) & 0xFFFF;
    // Y:[e<S[28:25]>] <- s<S[24:21]>, s read before the head's write (fact 89, 634).
    if (store) {
        const v: u32 = try yData(state, (sw >> 21) & 0xF, state.s[(sw >> 21) & 0xF] & M24);
        state.putY(gpa, state.e[(sw >> 25) & 0xF], v) catch return RunError.OutOfMemory;
    }
    // s<h[24:21]> <- sx16 #, and A<h[29:25]> <- # (634).  A0 is skipped: INFERRED, A0 reads 0
    // elsewhere and a write there is unmeasured.
    const dest_s: u32 = (head >> 21) & 0xF;
    const dest_a: u32 = (head >> 25) & 0x1F;
    state.setS(dest_s, sx16To24(imm));
    if (dest_a != 0) state.setA(dest_a, imm);
}

pub fn execAgu10r(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];

    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const y_base: u32 = (head >> 27) & 0x3;
    const dest_r: u32 = (s1 >> 21) & 0xF;
    const x_idx: u32 = (s1 >> 25) & 0xF;
    const fn_op: u32 = (s1 >> 1) & 0xF;

    state.setS(dest_s, imm);

    const x_val: u32 = state.e[x_idx];
    // 1559 (kit 411, mk382): y is R<h[28:25]> (a4000010 aa46000c R2, e8600110 af46000c R4, 12600210 b4f6000c
    // R9; R<4 * h[28:27]> read R8 for 12600210 b4f6000c).
    _ = y_base;
    const y_idx: u32 = (head >> 25) & 0xF;
    // 1734 (kits 411, 586, 593) merges 1272, 1320, 1530, 1559 and 1731.  The sum goes to e<S[0], h[31:29]>
    // (a4000010 aa46000c: e5; a0000010 b626d2c9: e13) and to R<S[24:21]> when S[20] = 1 (12600210 b4f6000c);
    // with S[20] = 0 that R takes #h[20:5]. Beside it e<S[16:13]> <- e<S[8:5]> - 1 and p<S[12:9]> <- (the
    // result > 0, s16).
    const y_val: u32 = state.r[y_idx];
    const count_from: u32 = (s1 >> 5) & 0xF;
    const dest_e: u32 = (s1 & 1) << 3 | head >> 29;
    // 1959, 2200 (kit 815): S[17] picks the table and what the count slot takes.
    const ten = Ten{ .fn_op = fn_op, .counts = (s1 >> 17) & 1 == 1, .x = x_val, .y = y_val, .q = state.counterE(count_from) };
    state.setE(dest_e, ten.value());
    state.setR(dest_r, if ((s1 >> 20) & 1 == 0) imm else ten.value());
    const count_p: u32 = (s1 >> 9) & 0xF;
    if (count_p != 0 and (count_from != 0 or !ten.counts)) state.p[count_p] = @intFromBool(ten.flag());
    state.setE((s1 >> 13) & 0xF, ten.count());
}

test "ldi2 class-001 second branches 4 * sext14(S[13:0]) when S[14] = 1 (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x08029590, 0x20007a1c });
    try testing.expectEqual(@as(?i32, -0x1790), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x14AC), state.a[4]);
    var b = State{};
    defer b.deinit(testing.allocator);
    try executeBundle(testing.allocator, &b, &.{ 0x08029590, 0x20007ffe });
    try testing.expectEqual(@as(?i32, -8), b.pending_jmp_offset);
    var c = State{};
    defer c.deinit(testing.allocator);
    try executeBundle(testing.allocator, &c, &.{ 0x08029590, 0x20000004 });
    try testing.expectEqual(@as(?i32, null), c.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x14AC), c.a[4]);
}

test "0x10's class-011 pair loads R<S[14:11]> (fact 1021)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x108E;
    try state.putY(testing.allocator, 0x108E, 4);
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64460800 });
    try testing.expectEqual(@as(u32, 4), state.r[1]);
    try testing.expectEqual(@as(u32, 0), state.r[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64461000 });
    try testing.expectEqual(@as(u32, 4), state.r[2]);
}

test "0x10's class-011 pair writes s<h[24:21]> <- #h[20:5] (fact 1023)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0xFFFF;
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64460800 });
    try testing.expectEqual(@as(u32, 1), state.s[1]);
}

test "a bcc lands q - 3 on p2: head bit 30 adds 1 (facts 1069, 1078)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x478081D0, 0x000101FF });
    try testing.expectEqual(@as(?i32, -3), state.pending_jmp_offset);
}

test "0x10's stream read takes h[22:19] + 1 bits whatever p is (1938)" {
    // The word, whether p2 is set, the bits it took and R<S1[24:21]>.
    const rows = [_]struct { w: [2]u32, r: u4, v: u32, bits: usize }{
        .{ .w = .{ 0x00000410, 0x80C04000 }, .r = 6, .v = 1, .bits = 1 },
        .{ .w = .{ 0x00080410, 0x80804000 }, .r = 4, .v = 2, .bits = 2 },
        .{ .w = .{ 0x00180410, 0x81004000 }, .r = 8, .v = 9, .bits = 4 },
        .{ .w = .{ 0x40000410, 0x84040003 }, .r = 0, .v = 0, .bits = 1 },
    };
    for (rows) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        @memset(&state.p, p);
        state.stream_on = true;
        try state.stream.appendSlice(testing.allocator, &.{ 0x92, 0x34 });
        try executeBundle(testing.allocator, &state, &c.w);
        try testing.expectEqual(c.v, state.r[c.r]);
        try testing.expectEqual(c.bits, state.stream_bit);
    };
}

test "0x10 class 001 with S[18:14] = 5 returns past the call, keeping its A load (2061)" {
    const gpa = testing.allocator;
    var state = State{ .pc = 0x100 };
    defer state.deinit(gpa);
    try state.pushLink(0x40);
    try executeBundle(gpa, &state, &.{ 0x02000010 | 0x123 << 5, 0x20014000 });
    try testing.expectEqual(@as(u32, 0x123), state.readA(1));
    try testing.expectEqual(@as(?i32, 0x40 - 0x100), state.pending_jmp_offset);
    try testing.expectEqual(null, state.link());
}
