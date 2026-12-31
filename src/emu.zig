//! x17 Zig emulator, v0.
//!
//! Built to be the CI oracle for the assembler: assemble a program, run it
//! here, diff against the probes' measured Y writes.  Follows the Python
//! model (the Python ISA model) on measured rules but starts fresh
//! on the general shape so isa.toml stays the source of truth.
//!
//! This file is the public face; the code is in emu/.  A run goes run.zig (sequencer) ->
//! bundle.zig (one bundle) -> slots.zig (the word-exact rules, then the decode by the head's
//! low 5 bits) -> x00.zig .. x19.zig and scalar.zig (the forms).

const state = @import("emu/state.zig");
pub const State = state.State;
pub const Sram = state.Sram;
pub const PPatch = state.PPatch;
pub const fetch_ahead = state.fetch_ahead;
pub const UnsetReads = state.UnsetReads;
pub const UnsetList = state.UnsetList;
pub const Leftover = @import("emu/leftover.zig").Leftover;
pub const BundlePhase = state.BundlePhase;
pub const Override = state.Override;
pub const BundleHook = state.BundleHook;
pub const ReadLog = state.ReadLog;
pub const WriteLog = state.WriteLog;
pub const RunError = state.RunError;

const mem = @import("emu/mem.zig");
pub const Mem = mem.Mem;

const bundle = @import("emu/bundle.zig");
pub const executeBundle = bundle.executeBundle;

const run = @import("emu/run.zig");
pub const runLinear = run.runLinear;
pub const UnknownHook = run.UnknownHook;
pub const Arm = run.Arm;
pub const arm = run.arm;
pub const armEntry = run.armEntry;
pub const Run = run.Run;
pub const runFrom = run.runFrom;
pub const bundleLen = run.bundleLen;

const alu = @import("emu/alu.zig");
pub const aluWord = alu.aluWord;

const num = @import("emu/num.zig");
pub const roundShr = num.roundShr;
pub const shift23 = num.shift23;

const x02 = @import("emu/x02.zig");
pub const x3RunsAlu = x02.x3RunsAlu;

const x16 = @import("emu/x16.zig");
pub const x16AluForTest = x16.postAlu;

test {
    _ = @import("emu/alu_flag.zig");
    _ = @import("emu/alu_other.zig");
    _ = @import("emu/s_mux.zig");
    _ = @import("emu/alu_slot.zig");
    _ = @import("emu/flags.zig");
    _ = @import("emu/mac.zig");
    _ = @import("emu/x16_agu.zig");
    _ = @import("emu/x16_c0.zig");
    _ = @import("emu/x16_c7.zig");
    _ = @import("emu/x17_slots.zig");
    _ = @import("emu/x19_loop.zig");
    _ = @import("emu/agu.zig");
    _ = @import("emu/a0_bus.zig");
    _ = @import("emu/alu.zig");
    _ = @import("emu/blocks.zig");
    _ = @import("emu/bundle.zig");
    _ = @import("emu/late.zig");
    _ = @import("emu/mem.zig");
    _ = @import("emu/noise.zig");
    _ = @import("emu/num.zig");
    _ = @import("emu/run.zig");
    _ = @import("emu/scalar.zig");
    _ = @import("emu/rows_test.zig");
    _ = @import("emu/rules.zig");
    _ = @import("emu/rules_block.zig");
    _ = @import("emu/rules_short.zig");
    _ = @import("emu/rules_words.zig");
    _ = @import("emu/rules_band.zig");
    _ = @import("emu/rules_beside.zig");
    _ = @import("emu/slots.zig");
    _ = @import("emu/slots_head.zig");
    _ = @import("emu/slots_x00.zig");
    _ = @import("emu/slots_x10.zig");
    _ = @import("emu/slots_x16.zig");
    _ = @import("emu/state.zig");
    _ = @import("emu/stream.zig");
    _ = @import("emu/transform.zig");
    _ = @import("emu/x00.zig");
    _ = @import("emu/x01.zig");
    _ = @import("emu/x02.zig");
    _ = @import("emu/x03.zig");
    _ = @import("emu/x04.zig");
    _ = @import("emu/x0e.zig");
    _ = @import("emu/x00_sum.zig");
    _ = @import("emu/x0f.zig");
    _ = @import("emu/x10.zig");
    _ = @import("emu/x11.zig");
    _ = @import("emu/x12.zig");
    _ = @import("emu/x13.zig");
    _ = @import("emu/x14.zig");
    _ = @import("emu/x15.zig");
    _ = @import("emu/x16.zig");
    _ = @import("emu/x17.zig");
    _ = @import("emu/x18.zig");
    _ = @import("emu/x19.zig");
    _ = @import("emu/x19_units.zig");
    _ = @import("emu/s0_lanes.zig");
    _ = @import("emu/y_store.zig");
    _ = @import("emu/leftover.zig");
}
