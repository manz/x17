//! The slots of a bundle: the word-exact rules, then the decode by the head's low 5 bits.

const std = @import("std");
const isa = @import("isa");

const bundle_zig = @import("bundle.zig");
const form_handlers = bundle_zig.form_handlers;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const num_zig = @import("num.zig");
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const rules_zig = @import("rules.zig");
const bandWords = rules_zig.bandWords;
const beforeAll = rules_zig.beforeAll;
const besideSlots = rules_zig.besideSlots;
const callWords = rules_zig.callWords;
const loopWords = rules_zig.loopWords;
const ruleBundle = rules_zig.ruleBundle;

const slots_head_zig = @import("slots_head.zig");
const run05 = slots_head_zig.run05;
const run06 = slots_head_zig.run06;
const run07 = slots_head_zig.run07;
const run08 = slots_head_zig.run08;
const run0A = slots_head_zig.run0A;
const run0B = slots_head_zig.run0B;
const run0C = slots_head_zig.run0C;
const run0D = slots_head_zig.run0D;
const run0E = slots_head_zig.run0E;
const run0F = slots_head_zig.run0F;
const run11 = slots_head_zig.run11;
const run13 = slots_head_zig.run13;

const slots_x00_zig = @import("slots_x00.zig");
const runX00 = slots_x00_zig.runX00;
const runX02 = slots_x00_zig.runX02;
const runX03 = slots_x00_zig.runX03;
const runX04 = slots_x00_zig.runX04;

const slots_x10_zig = @import("slots_x10.zig");
const runX10 = slots_x10_zig.runX10;
const runX12 = slots_x10_zig.runX12;
const runX14 = slots_x10_zig.runX14;
const runX15 = slots_x10_zig.runX15;

const slots_x16_zig = @import("slots_x16.zig");
const runX16 = slots_x16_zig.runX16;
const runX17 = slots_x16_zig.runX17;
const runX18 = slots_x16_zig.runX18;
const runX19 = slots_x16_zig.runX19;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// The word-exact rules key on a bundle's first word (and second, where they fix one): a bundle
/// no rule names runs executeSlotsImpl's lean instance, the rules_*.zig rules compiled out (same
/// result, those rules being false for it).  A new word-exact rule goes in one of those files with
/// its key in ruleBundle; a test checks every such condition's key.
pub fn executeSlots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (ruleBundle(bundle)) return executeSlotsImpl(true, gpa, state, bundle);
    return executeSlotsImpl(false, gpa, state, bundle);
}

pub fn executeSlotsImpl(comptime full: bool, gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    var late: Late(full) = .{};
    // Inlined, the ordinary bundle's few values stay in registers.
    const ran = @call(if (full) .never_inline else .always_inline, runSlots, .{ full, gpa, state, bundle, &late });
    // The late writes land on every way out, a refused bundle's included.
    const landed = late.finish(gpa, state, bundle);
    try ran;
    return landed;
}

fn runSlots(comptime full: bool, gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(full)) RunError!void {
    if (full and try beforeAll(gpa, state, bundle, late)) return;
    // s0 always reads 0 and a write to it is discarded (fact 438).
    late.add(.s0);
    if (bundle.len == 0) return;
    if (full and try callWords(gpa, state, bundle)) return;
    if (x02Mul(state, bundle)) |v| {
        late.add(.x02_mul);
        late.x02_mul = v;
        // 1565 (kit 365, ck38): x02 00000002 0002a010 0000e0a6 1c000000 0000480c 70021800 also steps e8 down by
        // one (0x1080 -> 0x107F, 0x900 -> 0x8FF), after the generic handler; its s1 and e2 loads read unwritten
        // cells there (OPEN).  Only that word.
        if (full) late.w000000020002a010 = wordsEq(bundle, &.{ 0x00000002, 0x0002A010, 0x0000E0A6, 0x1C000000, 0x0000480C, 0x70021800 });
    }
    if (full and try loopWords(gpa, state, bundle, late)) return;
    // 1411 (mk192, mk193): after 00000003 00300120 .. entered with p9 set, 990281e3 a0000119 ..'s loop only
    // completes on silicon when 1e000019 500d0603 ..'s bundle follows (990281e3 a0000119 .. then nops never
    // reaches the readout).
    if (state.w990281e3_needs_1e000019) {
        state.w990281e3_needs_1e000019 = false;
        if (!wordsEq(bundle, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 })) return RunError.UnknownForm;
    }
    // 1477 (every kit's out_a readout, kits 158 - 309): k << 28 | 01500017 40000000 400000c0
    // copies R6 <- A<head[31:28]> (A_k's seeds 0x200 + 0x10 k read back through s10 <- R6 for
    // k = 1 .. 15).  k = 0 is unmeasured.
    if (bundle.len == 3 and bundle[0] & 0x0FFFFFFF == 0x01500017 and bundle[0] >> 28 != 0 and bundle[1] == 0x40000000 and bundle[2] == 0x400000C0) {
        state.r[6] = state.readA(bundle[0] >> 28) & 0xFFFF;
        return;
    }
    if (full and try bandWords(gpa, state, bundle, late)) return;
    // A0 reads 0 and writes to it have no visible effect, like R0 (silicon probe
    // 2026-11-06: lda A0 then a readback gives 0; an x19mac A0 source reads 0).
    state.setA(0, 0);
    late.add(.a0);
    startSlots(state);
    if (bundle.len == 3 and bundle[0] & 0x1F == 0x17 and bundle[2] >> 24 == 0x61) late.add(.x17_jump);
    if (full and try besideSlots(gpa, state, bundle, late)) return;
    // 1379: the e6 count of c0400668's loop, and the word that arms its pass count (mk155).
    if (wordsEq(bundle, &.{ 0x00000018, 0x88C00050, 0x800380D9, 0x06000000 })) late.add(.cnt1379);
    if (wordsEq(bundle, &.{ 0x00023A97, 0x0086CA00, 0x80030300 })) late.add(.arm1379);
    return bySlots(gpa, state, bundle);
}

/// The latches one bundle hands the next.
inline fn startSlots(state: *State) void {
    state.a0_prev = state.a0_now;
    state.a0_now = 0;
    state.xd_pre = state.xd;
    state.x_read_last = state.x_read_now;
    state.x_read_now = false;
    state.head_imm_last = state.head_imm_now;
    state.head_imm_now = false;
    state.x_store_last = state.x_store_now;
    state.x_store_now = false;
}

/// 1566 (kits 365, 411 - 413): x02's w1 / w2 carry x19mac's multiply.  With op w1[13:11] = 4 and w1[17] =
/// 1, e<w1[6:3]> <- low16(s<w2[8:5]> * s<w2[4:1]>), read before the bundle's writes (00000002 0002a010 ..:
/// e2 <- s5 * s3, 0x1CC9 / 0x521 from two seed sets).
/// 1569 (kits 360, 365, 413, ck37, ck38): its p<w2[16:13]> is (product != 0), not 1: every kit row
/// (nonzero s5 * s3) set 00000002 0002a010 ..'s p7, the route's zero product left it 0 at 000254d3 23000d00
/// and 2bad8cd2 30580000.
inline fn x02Mul(state: *const State, bundle: []const u32) ?u32 {
    if (bundle.len != 6 or bundle[0] & 0x1F != 2 or (bundle[1] >> 11) & 7 != 4 or (bundle[1] >> 17) & 1 != 1 or (bundle[1] >> 3) & 0xF == 0) return null;
    const xs: u32 = (bundle[2] >> 5) & 0xF;
    const ys: u32 = (bundle[2] >> 1) & 0xF;
    const x: i64 = if (xs == 0) 0 else sx24(state.s[xs]);
    const y: i64 = if (ys == 0) 0 else sx24(state.s[ys]);
    return @as(u32, @truncate(@as(u64, @bitCast(x * y)))) & 0xFFFF;
}

/// The bundle by its head's low 5 bits: the words measured whole, then the measured slots.
fn bySlots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    return switch (@as(u5, @truncate(bundle[0]))) {
        0x00, 0x01 => runX00(gpa, state, bundle),
        0x02 => runX02(gpa, state, bundle),
        0x03 => runX03(gpa, state, bundle),
        0x04 => runX04(gpa, state, bundle),
        0x05 => run05(gpa, state, bundle),
        0x06 => run06(gpa, state, bundle),
        0x07 => run07(gpa, state, bundle),
        0x08 => run08(gpa, state, bundle),
        0x0A => run0A(gpa, state, bundle),
        0x0B => run0B(gpa, state, bundle),
        0x0C => run0C(gpa, state, bundle),
        0x0D => run0D(gpa, state, bundle),
        0x0E => run0E(gpa, state, bundle),
        0x0F => run0F(gpa, state, bundle),
        0x10 => runX10(gpa, state, bundle),
        0x11 => run11(gpa, state, bundle),
        0x12 => runX12(gpa, state, bundle),
        0x13 => run13(gpa, state, bundle),
        0x14 => runX14(gpa, state, bundle),
        0x15 => runX15(gpa, state, bundle),
        0x16 => runX16(gpa, state, bundle),
        0x17 => runX17(gpa, state, bundle),
        0x18 => runX18(gpa, state, bundle),
        0x19 => runX19(gpa, state, bundle),
        else => byForm(gpa, state, bundle),
    };
}

/// The bundle by the form isa.classify gives its head.
pub fn byForm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const f = isa.classify(bundle[0]) orelse return RunError.UnknownForm;
    const fi = (@intFromPtr(f) - @intFromPtr(isa.forms.ptr)) / @sizeOf(isa.Form);
    const run = form_handlers[fi] orelse return RunError.UnknownForm;
    return run(gpa, state, bundle);
}
