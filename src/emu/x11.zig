//! Low5 0x11.

const std = @import("std");

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;

const headAlu = @import("alu_slot.zig").headAlu;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;

const M24 = @import("num.zig").M24;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const streamBits = @import("stream.zig").streamBits;

pub fn execAlu11(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    // 1959 (kit 687, two words with one second): class 101 loads s<S1[29:26]> <- X:[A<{S1[2:0], h[31:30]}>] in the AGU's
    // place.  Its other fields were 0.
    if (s1 >> 29 == 0b101) {
        if (s1 & 0x03FFFFF0 != 0) return RunError.UnknownForm;
        const loaded = (state.readX(state.readA((s1 & 7) << 2 | head >> 30)) orelse 0) & M24;
        if (!try headSlot(state, head, s1)) return;
        state.s[(s1 >> 26) & 0xF] = loaded;
        return;
    }
    if (!try headSlot(state, head, s1)) return;

    // AGU half.  dest_R == 0 AND dest_e == 0 means noop.
    const agu_dest_r: u32 = (s1 >> 25) & 0xF;
    const agu_dest_e: u32 = (s1 >> 9) & 0xF;
    if (agu_dest_r != 0 or agu_dest_e != 0) {
        const fn_op: u32 = (s1 >> 17) & 0xF;
        const x_idx: u32 = (s1 >> 21) & 0xF;
        const y_idx: u32 = (s1 >> 13) & 0xF;
        const x_val: u32 = if (x_idx == 0) 0 else state.e[x_idx];
        const y_val: u32 = if (y_idx == 0) 0 else state.r[y_idx];
        const v = try agu10Eval(fn_op, x_val, y_val);
        if (agu_dest_r != 0) state.r[agu_dest_r] = v;
        if (agu_dest_e != 0) state.e[agu_dest_e] = v;
    }
}

/// The ALU half.  1959 (kits 592 to 687; 1733's p2 was a row of it): p<S1[7:4]> steers it, and code 0x20 at m 0 reads
/// # + 1 stream bits.  False while it waits for them.
fn headSlot(state: *State, head: u32, s1: u32) RunError!bool {
    const alu_dest: u32 = (head >> 15) & 0xF;
    if (alu_dest == 0) return true;
    const reads = head & 0x3F87FFE0 == (alu_dest << 15 | 0x20 << 5);
    state.s[alu_dest] = if (reads) streamBits(state, ((head >> 19) & 0xF) + 1) orelse return false else try headAlu(state, head, (s1 >> 4) & 0xF);
    return true;
}

/// jr2 (fact 302, 303, 617): the head is a 0x05 ALU word (head[31:30] inert) and the
/// bundle jumps unconditionally to q + 2 * sx14(w1[18:5]) after two delay slots; w1[20:19]
/// inert.
pub fn execJr2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try execAlu(gpa, state, bundle[0]);
    const off: i32 = @as(i32, @bitCast(((bundle[1] >> 5) & 0x3FFF) << 18)) >> 18;
    state.pending_jmp_offset = 2 * off;
}
