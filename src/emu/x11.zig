//! Low5 0x11.

const std = @import("std");

const agu_zig = @import("agu.zig");
const agu10Eval = agu_zig.agu10Eval;

const alu_zig = @import("alu.zig");
const aluWord = alu_zig.aluWord;
const ALU05 = alu_zig.ALU05;
const alu05Eval = alu_zig.alu05Eval;

const num_zig = @import("num.zig");
const sx24 = num_zig.sx24;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

pub fn execAlu11(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];

    // ALU half.  Zero dest_s means "no write" per the measured programs.
    const alu_dest: u32 = (head >> 15) & 0xF;
    if (alu_dest != 0) {
        const a_idx: u32 = (head >> 11) & 0xF;
        const b_idx: u32 = (head >> 26) & 0xF;
        const code: u32 = (head >> 5) & 0x3F;
        const a_val: u32 = if (a_idx == 0) 0 else state.s[a_idx];
        const b_val: u32 = if (b_idx == 0) 0 else state.s[b_idx];
        const op = ALU05[code];
        // 1733 (kit 592): op 0x11 at m 2 # 7 negates on p2 clear alone, else copies (09390231 s2, 09398231
        // s3).
        const keep = head & 0x03F807E0 == 0x01380220 and state.p[2] != 0;
        state.s[alu_dest] = if (keep) b_val else if (head & 0x03F80000 == 0)
            alu05Eval(op, sx24(a_val), sx24(b_val))
        else // 1898 (kit 657): m and # are the 0x05 ALU's; where it has no rule for them, the plain op as before (OPEN).
            (aluWord(head, sx24(a_val), sx24(b_val)) catch null) orelse alu05Eval(op, sx24(a_val), sx24(b_val));
    }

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

/// jr2 (fact 302, 303, 617): the head is a 0x05 ALU word (head[31:30] inert) and the
/// bundle jumps unconditionally to q + 2 * sx14(w1[18:5]) after two delay slots; w1[20:19]
/// inert.
pub fn execJr2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try execAlu(gpa, state, bundle[0]);
    const off: i32 = @as(i32, @bitCast(((bundle[1] >> 5) & 0x3FFF) << 18)) >> 18;
    state.pending_jmp_offset = 2 * off;
}
