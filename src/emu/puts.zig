//! The register writes of one bundle: two slots that write one register leave the OR of their values (kits 648, 654).

const std = @import("std");
const testing = std.testing;

const M24 = @import("num.zig").M24;
const state_zig = @import("state.zig");
const State = state_zig.State;

pub const Puts = struct {
    state: *State,
    s_done: u16 = 0,
    e_done: u16 = 0,
    r_done: u16 = 0,
    a_done: u32 = 0,

    pub fn s(self: *Puts, k: u32, v: u32) void {
        if (k != 0) self.state.s[k] = (v & M24) | earlier(u16, &self.s_done, k, self.state.s[k]);
    }

    pub fn e(self: *Puts, k: u32, v: u32) void {
        if (k != 0) self.state.e[k] = (v & 0xFFFF) | earlier(u16, &self.e_done, k, self.state.e[k]);
    }

    pub fn r(self: *Puts, k: u32, v: u32) void {
        if (k != 0) self.state.r[k] = (v & 0xFFFF) | earlier(u16, &self.r_done, k, self.state.r[k]);
    }

    pub fn a(self: *Puts, k: u32, v: u32) void {
        if (k != 0) self.state.setA(k, v | earlier(u32, &self.a_done, k, self.state.a[k]));
    }

    /// What this bundle already put in register k, else 0.
    fn earlier(comptime Mask: type, done: *Mask, k: u32, now: u32) u32 {
        const bit = @as(Mask, 1) << @intCast(k);
        defer done.* |= bit;
        return if (done.* & bit != 0) now else 0;
    }
};

test "two writes of one bundle leave their OR, and the first drops the old value" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x800000;
    state.e[2] = 0x8000;
    state.a[27] = 0x8000;
    var put = Puts{ .state = &state };
    put.s(8, 0x4088);
    put.s(8, 0x1346);
    put.e(2, 0x4088);
    put.e(2, 4);
    put.a(27, 1);
    put.a(27, 2);
    put.r(3, 5);
    put.r(0, 5);
    try testing.expectEqual([5]u32{ 0x53CE, 0x408C, 3, 5, 0 }, [5]u32{ state.s[8], state.e[2], state.a[27], state.r[3], state.r[0] });
}
