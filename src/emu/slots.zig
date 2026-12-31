//! The slots of a bundle: the word-exact rules, then the decode by the head's low 5 bits.

const std = @import("std");
const isa = @import("isa");

const bundle_zig = @import("bundle.zig");
const form_handlers = bundle_zig.form_handlers;

const late_zig = @import("late.zig");
const Late = late_zig.Late;
const x17ModeJump = late_zig.x17ModeJump;
const class3Jumps = late_zig.class3Jumps;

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
    if (class3Jumps(state, bundle)) late.add(.x17_jump);
    if (try x17ModeJump(state, bundle)) |jump| {
        if (jump.taken) late.add(.x17_jump);
        state.arm_now = jump.arms;
    }
    if (bundle.len != 0) {
        keepWords(state, bundle);
        stepA0(state, bundle[0]);
    }
    if (full and try beforeAll(gpa, state, bundle, late)) return;
    // s0 always reads 0 and a write to it is discarded (fact 438).
    late.add(.s0);
    if (bundle.len == 0) return;
    if (full and try callWords(state, bundle)) return;
    if (full and try loopWords(gpa, state, bundle, late)) return;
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
    if (full and try besideSlots(gpa, state, bundle, late)) return;
    // 1379: the e6 count of c0400668's loop, and the word that arms its pass count (mk155).
    if (wordsEq(bundle, &.{ 0x00000018, 0x88C00050, 0x800380D9, 0x06000000 })) late.add(.cnt1379);
    if (wordsEq(bundle, &.{ 0x00023A97, 0x0086CA00, 0x80030300 })) late.add(.arm1379);
    return bySlots(gpa, state, bundle);
}

inline fn keepWords(state: *State, bundle: []const u32) void {
    state.words_last = state.words_now;
    state.words_now = .{ bundle[0], if (bundle.len > 1) bundle[1] else 0, if (bundle.len > 2) bundle[2] else 0, if (bundle.len > 3) bundle[3] else 0 };
}

/// The A0 bus moves on with every bundle.  It carries h[20:5], a number there or not (2206, 2207); the A AGU of 0x12, ldy, stx
/// and lda put something else on it as they run.
inline fn stepA0(state: *State, head: u32) void {
    state.a0_prev = state.a0_now;
    state.a0_known = state.a0_fed;
    state.a0_fed = false;
    state.a0_now = 0;
    state.a0_compared = state.a0_compared_now;
    state.a0_compared_now = 0;
    if (carriesField(head)) state.feedA0(head >> 5);
}

/// The words measured to leave h[20:5] there (2207, kits 833 and 835); for the others it is OPEN.
inline fn carriesField(head: u32) bool {
    return switch (@as(u5, @truncate(head))) {
        0x05, 0x08, 0x0D, 0x0F, 0x12 => true,
        0x06 => (head >> 26) & 0xF != 0 or (head >> 21) & 0x1F == 0, // lda of another A leaves something else
        0x0B => head >> 30 == 3, // ldi
        else => false,
    };
}

/// The latches one bundle hands the next.
inline fn startSlots(state: *State) void {
    state.xd_pre = state.xd;
    state.x_read_last = state.x_read_now;
    state.x_read_now = false;
    state.head_imm_last = state.head_imm_now;
    state.head_imm_now = false;
    state.x_store_last = state.x_store_now;
    state.x_store_now = false;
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
        0x19 => byForm(gpa, state, bundle),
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
