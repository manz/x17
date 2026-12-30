//! What a finished run leaves the next image: the SRAM's bytes, the registers and the read latches.

const std = @import("std");
const testing = std.testing;

const asm_mod = @import("asm");
const memmap = asm_mod.memmap;
const layout = asm_mod.layout;
const state_zig = @import("state.zig");
const State = state_zig.State;

pub const Leftover = struct {
    /// The registers and latches a run leaves the next one.  The flags and the Y latch start at 0 (2159, kit 749).
    pub const kept = .{ "s", "e", "r", "a", "v", "z", "xd", "link_left" };

    sram: [memmap.sram_bytes]u8,
    regs: State,

    /// `st` ran under a map over the program `prog`.  Bytes nothing wrote keep what `st` itself found there.
    pub fn take(self: *Leftover, st: *const State, prog: []const u32) void {
        const t = &st.map.?;
        for (&self.sram, 0..) |*b, o| b.* = @intCast(st.unsetByte(@intCast(o)));
        if (st.p_rows) |rows| for (0..prog.len) |q| {
            const o = memmap.pSramByte(@intCast(q));
            if (!rows.isSet(o % 0x10000 % memmap.lane_bytes / 4 + o / 0x10000 * 0x1000)) continue;
            const w = if (st.p_patches.get(@intCast(q))) |pp| pp.value else prog[q];
            std.mem.writeInt(u32, self.sram[o..][0..4], w, .little);
        };
        for ([_]memmap.Space{ .x, .y }) |sp| {
            var it = (if (sp == .x) &st.x_mem else &st.y_mem).iterator();
            while (it.next()) |e| {
                const c = memmap.cell(t, sp, e.key_ptr.*) orelse continue;
                for (0..memmap.storeBytes(c.width)) |k| self.sram[(c.off + k) % memmap.sram_bytes] = @truncate(e.value_ptr.* >> @intCast(8 * k));
            }
        }
        if (st.sram) |sr| for (&self.sram, sr.bytes, 0..) |*b, v, o| {
            if (sr.written.isSet(o)) b.* = v;
        };
        self.regs = .{};
        inline for (kept) |f| @field(self.regs, f) = @field(st, f);
    }

    /// Start `st` on it.  The bytes stay here: `self` outlives the run.
    pub fn give(self: *const Leftover, st: *State) void {
        st.left = &self.sram;
        inline for (kept) |f| @field(st, f) = @field(self.regs, f);
    }
};

test "a second image reads the bytes the first left, through its own map" {
    const gpa = testing.allocator;
    var a: State = .{ .map = memmap.presetTable(0).? };
    defer a.deinit(gpa);
    try a.putX(gpa, 3, 0x123456);
    a.e[4] = 0x77;
    var l: Leftover = undefined;
    l.take(&a, &.{});

    var t = memmap.presetTable(0).?;
    t[13] = memmap.encode(.{ .space = .y, .lo = 0x8000, .hi = 0x807F, .base = 0x10000 });
    var b: State = .{ .map = t };
    defer b.deinit(gpa);
    l.give(&b);
    var unset: state_zig.UnsetReads = .{};
    b.unset_reads = &unset;
    try testing.expectEqual(0x3456, b.getY(0x8006));
    try testing.expectEqual(0x123456, b.getX(3));
    try testing.expectEqual(0x77, b.e[4]);
    try testing.expectEqual(2, unset.x + unset.y);
    // Half the X word stored through Y: the first run still holds the rest.
    try b.putY(gpa, 0x8006, 0xBEEF);
    try testing.expectEqual(0x12BEEF, b.getX(3));
    try testing.expectEqual(2, unset.x);
    try b.putX(gpa, 3, 1);
    try testing.expectEqual(1, b.getX(3));
    try testing.expectEqual(2, unset.x);
}

test "P rows the host never loaded are not set" {
    const gpa = testing.allocator;
    const prog = try gpa.alloc(u32, 0x8000);
    defer gpa.free(prog);
    @memset(prog, 0);
    var st: State = .{ .map = memmap.presetTable(0).?, .poison = 5 };
    defer st.deinit(gpa);
    var unset: state_zig.UnsetReads = .{};
    st.unset_reads = &unset;
    // X:0 is SRAM byte 0x10000, row 0x1000 of lane 0.
    st.hostLoadedP(prog, 0x40, 1);
    _ = st.getX(0);
    try testing.expectEqual(1, unset.x);
    st.hostLoadedP(prog, 0x1000, 1);
    try testing.expectEqual(0, st.getX(0));
    try testing.expectEqual(1, unset.x);
}
