//! Low5 0x04.

const std = @import("std");

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const wordsEq = num_zig.wordsEq;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;

const x03_zig = @import("x03.zig");
const productLow = x03_zig.productLow;

pub fn execX04Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const rsel: u32 = (w5 >> 26) & 3;
    const yd: u32 = (state.getY(state.e[(w3 >> 27) & 0xF]) orelse 0) & 0xFFFF;
    const r_y_pre: u32 = state.r[(head >> 27) & 0xF];
    const e_ctr_src: u32 = state.e[(w3 >> 23) & 0xF];
    const p3_pre = state.p[3];
    const dest_r: u32 = (w3 >> 19) & 0xF;
    const r_val: u32 = if (dest_r == 0) 0 else switch (rsel) {
        // fact 522: w5[30] = 1 in mode w1[13:11] = 4 routes the low half of
        // s<w2[8:5]> * s<w2[4:1]> (doubled unless w1[17]); otherwise the Y read.
        0 => blk: {
            if ((w5 >> 30) & 1 == 0 or (w1 >> 11) & 7 != 4) break :blk yd;
            if ((w5 >> 25) & 1 == 1) return RunError.UnknownForm;
            break :blk productLow(state.s[(w2 >> 5) & 0xF], state.s[(w2 >> 1) & 0xF], w1);
        },
        1 => blk: {
            const y: u32 = state.r[(head >> 27) & 0xF];
            const i: u32 = (head >> 11) & 0xFFFF;
            break :blk switch ((w1 >> 7) & 0xF) {
                10 => (y +% i) & 0xFFFF,
                11 => (y -% i) & 0xFFFF,
                else => return RunError.UnknownForm,
            };
        },
        else => return RunError.UnknownForm,
    };
    // 940: w2[31:27] = 00010 jumps q + sx15({w2[0], w1[31:18]}) after two delay bundles, unconditionally as
    // far as measured (a measured one lands q + 0x60; w2[28] = 0 runs on).  own-x04xst's 00011 does not jump.
    // Its other slots also write e1 (OPEN, unmodelled). 1685 (kit 558): 88001804 01800518 10000000 08200000
    // 00000000 03000000 jumps only with p3 clear (w1[5:3] = 3, 946's field: INFERRED), no other p entering.
    // Only that word.
    const w88001804 = head == 0x88001804 and w1 == 0x01800518 and w2 == 0x10000000 and w3 == 0x08200000 and w4 == 0 and w5 == 0x03000000;
    if (w2 >> 27 == 0b00010 and !(w88001804 and state.p[3] != 0)) {
        const f15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
        state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
    }
    const dest_s: u32 = (w4 >> 3) & 0xF;
    const xst = (w5 >> 22) & 3 == 3;
    const x_addr: u32 = state.readA((w4 >> 17) & 0x1F);
    const x_val: u32 = state.s[((w2 & 1) << 3) | (w1 >> 29)] & M24;
    if (xst) state.putX(gpa, x_addr, x_val) catch return RunError.OutOfMemory;
    if (dest_r != 0) state.r[dest_r] = r_val;
    // 1353 (mk122, mk123): 30a72404 00a0051a 10000000 08300000 80000838 3300001d (the 940 jump
    // form) writes e4 <- R<head[30:27]> + #head[26:11] (R6 = 0 / 0x100 gave 0x14E4 / 0x15E4) and
    // leaves its Y address e1 alone (1311's e write does not run there).  Which field names e4 is
    // OPEN.  Only that word.
    const w30a72404 = head == 0x30A72404 and w1 == 0x00A0051A and w2 == 0x10000000 and w3 == 0x08300000 and w4 == 0x80000838 and w5 == 0x3300001D;
    // 1354 (mk126, mk127): that word also reads the next 8 stream bits into s6 (FF / 00 / 12 34..
    // gave 0xFF / 0 / 0x12; the word alone, without its slots or landing).  Which fields give the
    // count and the s is OPEN.  Like getb, too few bits queued waits (784).
    if (w30a72404) state.s[6] = streamBits(state, 8) orelse return;
    if (dest_s != 0 and rsel == 0) {
        state.s[dest_s] = yd;
        // 1311 (mk73): the address e takes the loaded word too: e4 <- Y:[e4] beside s7 (V = 0x700
        // and 0x12A6 both gave e4 = 0x1357; e6 untouched).  Measured with w3[30:27] = 4.
        if (!w30a72404) state.e[(w3 >> 27) & 0xF] = yd;
    }
    if (w30a72404) state.e[4] = (r_y_pre +% ((head >> 11) & 0xFFFF)) & 0xFFFF;
    // 1361 (mk132): 10004004 00000582 00100000 20000000 00000839 32060000 writes e2 <-
    // R<head[30:27]> - #head[26:11] (w1[10:7] = 11, the "y - i" row: R2 0x500 gave 0x4F8, a
    // longer program's 0x12A6 gave 0x129E) beside its s7 / e4 <- Y:[e4] (1526's e slot).
    // 1362 (mk133): it also loads A8 <- that Y word (0x4321 from Y:[e4]); 1353's jump word, with
    // the same w4[11:8] = 8 but w4[0] = 0, leaves A8.  Which field enables it is OPEN.
    if (head == 0x10004004 and w1 == 0x00000582 and w2 == 0x00100000 and w3 == 0x20000000 and w4 == 0x00000839 and w5 == 0x32060000) {
        state.setA(8, yd);
    }
    // 1526: x03's e counter (349, 915): e<{w4[2:0], w3[31]}> <- e<w3[26:23]> - 1 and p<w2[16:13]> <- (new e >
    // 0, signed 16 bits) (88004804 00000581 ..: e5 2 -> 1 sets p6; e5 0x1050 / 0x8A0 in kit 375). The e slot
    // below lands after it (1361's counter dest is its e2, which took R2 - 8).
    const ec_dest: u32 = ((w4 & 7) << 1) | (w3 >> 31);
    if (ec_dest != 0) {
        const e_new: u32 = (e_ctr_src -% 1) & 0xFFFF;
        state.e[ec_dest] = e_new;
        const pd: u32 = (w2 >> 13) & 0xF;
        if (pd != 0) state.p[pd] = @intFromBool(sx16(e_new) > 0);
    }
    // 1690 (kit 560): 20950004 60300519 78106000 01200008 00104003 05c00000 and 20002004 6018051b 18106000
    // 83000008 00104005 01c00000, with 00000003 60000002 .. a pipelined fill: both step the store's A8 by 1,
    // jump q + w1[23:18] (0xC / 6) after two slots with the counter's p3 set before the word, and their R + #
    // goes to e<{w1[2:0], h[31]}> (e2 / e6; 1353's e4 fits), not e<w5[27:24]>.  Only those words.
    const w20950004 = wordsEq(bundle, &.{ 0x20950004, 0x60300519, 0x78106000, 0x01200008, 0x00104003, 0x05C00000 });
    const w20002004 = wordsEq(bundle, &.{ 0x20002004, 0x6018051B, 0x18106000, 0x83000008, 0x00104005, 0x01C00000 });
    if (w20950004 or w20002004) {
        state.setA(8, (x_addr +% 1) & 0xFFFF);
        if (p3_pre != 0) state.pending_jmp_offset = if (w20950004) 0xC else 6;
    }
    // 1696 (ck138): 88001804 01800518 ..'s R<head[30:27]> + #head[26:11] = R1 + 3 goes to e<{w1[2:0], h[31]}>
    // = e1, 1690's field, jump taken or not: 41400628 then stores the group count at Y:0x13C5.
    if (w88001804) state.e[1] = (r_y_pre +% ((head >> 11) & 0xFFFF)) & 0xFFFF;
    // 1526 (ck10, mk375): off the 940 jump form, w1[10:7] = 10 / 11 writes e<w5[27:24]> <- R<head[30:27]> +/-
    // #head[26:11] (1361's e2 <- R2 - 8; 88004804 00000581 ..'s e3 <- R1 - 9: 0x2FF8, 0x1108, 0x10B1 on the
    // route), both with w1[13:11] = 0.  The field is INFERRED from those two words: 88001804 01800518 .. (a
    // 940 jump word) and 189dd004 0002a504 .. (1394, w1[13:11] = 4, w5[27:24] = 1) wrote no e there; 1353's
    // jump word has its own row above.
    const fn_e = (w1 >> 7) & 0xF;
    const e_slot: u32 = if (w20950004 or w20002004) ((w1 & 7) << 1) | (head >> 31) else (w5 >> 24) & 0xF;
    if (w2 >> 27 != 0b00010 and (w1 >> 11) & 7 == 0 and (fn_e == 10 or fn_e == 11) and e_slot != 0) {
        const i: u32 = (head >> 11) & 0xFFFF;
        state.e[e_slot] = (if (fn_e == 10) r_y_pre +% i else r_y_pre -% i) & 0xFFFF;
    }
}
