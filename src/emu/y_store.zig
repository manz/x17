//! What s0 gives as a store's data (2106, 2107) and as a multiply's operand (2192).

const std = @import("std");
const testing = std.testing;

const isa = @import("isa");
const executeBundle = @import("bundle.zig").executeBundle;
const mac_zig = @import("mac.zig");
const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// What a store from s0 finds: `latch`, the last X word read << 8; `sent`, what the bundle before sent to s0, 0 where it
/// sent nothing.  The bundle's class says which (2107): the `sent` ones have a second way into s, whose destination is s0
/// when unused.
const After = enum { latch, sent, open };

/// The word a Y store with source s<src> writes, `v` being s<src> as the bundle found it.  Measured on the one-syllable
/// store, 0x17 classes 011 and 111 and 0x16 class 111; INFERRED on the other units.
pub fn yData(state: *const State, src: u32, v: u32) RunError!u32 {
    return if (src != 0) v else (try s0Word(state)) & 0xFFFF;
}

/// The 24 bits a store from s0 writes; Y keeps the low 16 (2106, 2107, kits 735 and 736).
pub fn s0Word(state: *const State) RunError!u32 {
    const w = state.words_last;
    return switch (after(w)) {
        .latch => (state.xd_pre & 0xFFFF) << 8,
        .sent => immediate(w) orelse if (sendsResult(w)) state.s0_last orelse RunError.UnknownForm else 0,
        .open => RunError.UnknownForm,
    };
}

/// The shared multiplier on registers a, b, c and l of `s`.  s0 is 0 as a factor, and in the pair added, c or l, what the bundle
/// before sent to it (2192, 2193, kits 793 and 794).  Where that is not known the form is refused, unless it makes no difference
/// or nothing is `wanted`.
pub fn multiply(state: *const State, s: *const [16]u32, form: mac_zig.Form, k: [4]u32, wanted: bool) RunError!mac_zig.Pair {
    if (k[2] != 0 and k[3] != 0) return mac_zig.mac(form, terms(s, k, 0));
    if (s0Word(state)) |w| return mac_zig.mac(form, terms(s, k, w)) else |err| {
        const pair = mac_zig.mac(form, terms(s, k, 0));
        if (wanted and !std.meta.eql(pair, mac_zig.mac(form, terms(s, k, 0x2AAAAB)))) return err;
        return pair;
    }
}

fn terms(s: *const [16]u32, k: [4]u32, w: u32) mac_zig.Terms {
    const v = struct {
        fn of(r: *const [16]u32, i: u32, bus: u32) u32 {
            return if (i == 0) bus else r[i];
        }
    }.of;
    return .{ .a = v(s, k[0], 0), .b = v(s, k[1], 0), .c = v(s, k[2], w), .l = v(s, k[3], w) };
}

fn after(w: [4]u32) After {
    const c = w[0] & 0x1F;
    return switch (c) {
        0x05, 0x06, 0x0D => .latch,
        0x08 => if (w[0] >> 29 == 2 and (w[0] >> 9) & 3 == 3) .latch else .open,
        0x0C => if (isRli(w[0])) .sent else .latch, // ragu's latch: kit 794
        0x00...0x04, 0x07, 0x09, 0x0A, 0x0E => .sent,
        0x0B => load0b(w[0]),
        0x0F...0x15 => pick(c, w[1] >> 29),
        0x16, 0x17 => pick(c, w[2] >> 29),
        0x18, 0x19 => pick(c, w[3] >> 29),
        else => .open,
    };
}

/// 0x0B: the loads send, plog does not; the jumps are unmeasured.
fn load0b(w: u32) After {
    if (w >> 30 == 2) return .sent; // ldy.m
    const form = isa.classify(w) orelse return .open;
    if (std.mem.eql(u8, form.name, "plog")) return .latch;
    for ([_][]const u8{ "ldi", "ldi.k6", "ldy.m" }) |n| if (std.mem.eql(u8, form.name, n)) return .sent;
    return .open;
}

pub fn isRli(w: u32) bool {
    if (w & 0x1F != 0x0C) return false;
    const form = isa.classify(w) orelse return false;
    return std.mem.eql(u8, form.name, "rli");
}

/// By low5 0x0F to 0x19 and the last syllable's top three bits: l the latch, s sent, a dot unmeasured.
const by_class = [_]*const [8]u8{
    ".s...s..", // 0x0F
    ".slslsss", // 0x10
    ".l......", // 0x11
    ".s...l..", // 0x12
    ".l...l..", // 0x13
    "sss.s.s.", // 0x14
    ".s...s..", // 0x15
    "s.ssssss", // 0x16
    "slllssss", // 0x17
    "sls...ss", // 0x18
    "s.ss..ls", // 0x19
};

fn pick(low5: u32, class: u32) After {
    return switch (by_class[low5 - 0x0F][class]) {
        'l' => .latch,
        's' => .sent,
        else => .open,
    };
}

/// What rli and 0x10's lds send s0: the immediate, 0 where another register takes it.  Null in other bundles, and where
/// bit 15 is set (whether X gets it signed is OPEN).
fn immediate(w: [4]u32) ?u32 {
    const lds = w[0] & 0x1F == 0x10 and (w[1] >> 29 == 1 or (w[1] >> 29 == 5 and (w[1] >> 18) & 1 == 1));
    if (!lds and !isRli(w[0])) return null;
    if ((w[0] >> 21) & 0xF != 0) return 0;
    const i = (w[0] >> 5) & 0xFFFF;
    return if (i < 0x8000) i else null;
}

/// Whether the bundle may have sent s0 a result that is not 0: s0_lanes.zig then says which (2145).
fn sendsResult(w: [4]u32) bool {
    return switch (w[0] & 0x1F) {
        // x03.tap0 with s0 as its multiplicand, w2[4:1]: a load whose product is 0 (709, 1175)
        0x03 => !(w[0] == 0x40000003 and w[1] & ~@as(u32, 0xF) == 0x6000 and w[2] & 0x1E == 0),
        0x00...0x02, 0x04, 0x07, 0x0B, 0x0C => true,
        // ldy and ldy.r: s<h[29:26]>; an X store sends nothing (735)
        0x0A => if (isa.classify(w[0])) |f| (w[0] >> 26) & 0xF == 0 and !std.mem.eql(u8, f.name, "stx") else true,
        // class 101 sends nothing, whatever s its head names (736)
        0x0F => w[1] >> 31 == 0,
        0x10 => w[1] >> 29 == 1 or w[1] >> 29 == 5,
        // class 000 sent 0 with neither s<h[24:21]> nor its ALU's s<h[18:15]> on s0 (2192); else its word is not known
        0x16 => w[2] >> 29 == 5 or (w[2] >> 29 == 0 and ((w[0] >> 21) & 0xF == 0 or (w[0] >> 15) & 0xF == 0)),
        // class 000: s<S2[13:10]> and s<S1[22:19]>
        0x17 => w[2] >> 29 == 5 or (w[2] >> 29 == 0 and ((w[2] >> 10) & 0xF == 0 or (w[1] >> 19) & 0xF == 0)),
        0x19 => w[3] >> 29 == 7,
        // x18.mpy sends nothing (735)
        0x18 => !(w[0] == 0x18 and w[1] == 0 and w[3] == 0xC1500001),
        else => false,
    };
}

fn stored(before: []const u32, nops: usize) !?u32 {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.xd = 0xE0004;
    state.e[7] = 0x1070;
    try state.putY(testing.allocator, 0x1070, 0x1234);
    state.setA(5, 0x250);
    try state.putX(testing.allocator, 0x250, 0xE0005);
    if (before.len != 0) try executeBundle(testing.allocator, &state, before);
    for (0..nops) |_| try executeBundle(testing.allocator, &state, &.{0x40000005});
    try executeBundle(testing.allocator, &state, &.{0x400006E8});
    return state.getY(0x1070);
}

test "a Y store from s0 writes the last X word read << 8, or 0 right after a load (2106, kit 735)" {
    const load_x = [_]u32{ 0x00000017, 0xA002A000, 0xC0006400 };
    try testing.expectEqual(0x400, try stored(&.{}, 0));
    try testing.expectEqual(0x400, try stored(&.{0x4C049025}, 0)); // alu
    try testing.expectEqual(0x400, try stored(&.{0x600468A6}, 0)); // lde
    try testing.expectEqual(0x400, try stored(&.{0x41068AC6}, 0)); // lda
    try testing.expectEqual(0, try stored(&load_x, 0));
    try testing.expectEqual(0x500, try stored(&load_x, 1));
    try testing.expectEqual(0, try stored(&.{ 0x00000018, 0x00000000, 0x09000042, 0xC1500001 }, 0));
}

test "a store from s0 finds the latch or 0 by the class of the bundle before it (2107, kit 736)" {
    const latch = [_][]const u32{ &.{ 0xCD018071, 0x20200001 }, &.{0x000D39CB}, &.{0x51E55BCD}, &.{ 0x9C000012, 0xA9B3ED13 } };
    for (latch) |w| try testing.expectEqual(0x400, try stored(w, 0));
    try testing.expectEqual(0, try stored(&.{ 0x809D1455, 0xA1600100 }, 0));
}

test "a store from s0 right after a load into s0 writes the word (2107, 2145)" {
    // ldy.r s0, e7, R13
    try testing.expectEqual(0x1234, try stored(&.{0x434002EA}, 0));
}

test "a store from s0 right after rli or lds into s0 writes the immediate (2107)" {
    try testing.expectEqual(0x540, try stored(&.{0x0A00A80C}, 0));
    try testing.expectEqual(0x431, try stored(&.{ 0x26008630, 0x3AB80000 }, 0));
    try testing.expectEqual(0x14CC, try stored(&.{ 0x48029990, 0xA8866C6D }, 0));
    // rli R13, s4, #0x21
    try testing.expectEqual(0, try stored(&.{0x6A80042C}, 0));
}
