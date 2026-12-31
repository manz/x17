//! The whole engine behind its registers, for a machine emulator: the host's SRAM, the register block, one input
//! stream, and a run that goes on in slices.  Offsets and values are the handbook's chapters 11 and 12.

const std = @import("std");
const asm_mod = @import("asm");
const memmap = asm_mod.memmap;
const emu = @import("emu");
const testing = std.testing;

pub const Sram = [memmap.sram_bytes]u8;

/// Register offsets from the block's base.
const Reg = struct {
    const stream_status = 0x114;
    const latch = 0x400;
    const latch_echo = 0x404;
    const latch_end = 0x45C;
    const table = 0x938;
    const table_end = table + 4 * memmap.entries;
    const arm_pass1 = 0x984;
    const entry = 0x988;
    const arm_packet = 0x98C;
    const status = 0xA98;
    const pc = 0xC10;
    const ack = 0xC48;
};

const status_done: u32 = 1 << 2;
const status_running: u32 = 1 << 26;
/// +0xA98 while a read waits for bytes (784).
const status_starved: u32 = 0x04C00206;

pub const Phase = enum(u32) {
    idle = 0,
    running = 1,
    /// A read past the queued bytes: `queue` lets it go on (784).
    waiting = 2,
    /// The engine stays running and never completes; only `reset` ends it.
    wedged = 3,
    /// x17 does not know what silicon does here: `reason` and `q` say where.  `reset` ends it.
    unknown = 4,
};

pub const Device = struct {
    gpa: std.mem.Allocator,
    state: emu.State = .{},
    run: ?emu.Run = null,
    phase: Phase = .idle,
    reason: ?[:0]const u8 = null,
    /// Where an engine that is not idle stands.
    q: u32 = 0,
    entry: u32 = 0,
    done: bool = false,
    /// Writing 1 to +0x400 during a run latches it until a reset (1194).
    latched: bool = false,
    bundles: u64 = 0,
    /// The stream holds bytes queued for the next arm.
    fresh: bool = false,

    /// In place: the run under way points at `self.state`.
    pub fn init(self: *Device, gpa: std.mem.Allocator, sram: *Sram) void {
        self.* = .{ .gpa = gpa };
        self.state.live = sram;
        self.state.map = @splat(0);
        self.state.resume_after_wait = true; // 986: measured runs go past S1[22:20] = 010 stops
    }

    pub fn deinit(self: *Device) void {
        self.state.deinit(self.gpa);
    }

    /// An engine reset: ends a run, a wait or a wedge, and drops the stream and a yield (1194, 1196).  The registers
    /// and the descriptor table stay (the table 1864), and so do the X latch and the link register, which outlive even a
    /// host's whole configure (2153, 2157).
    pub fn reset(self: *Device) void {
        const old = self.state;
        self.state = .{ .live = old.live, .map = old.map, .s = old.s, .e = old.e, .r = old.r, .a = old.a, .p = old.p, .v = old.v, .z = old.z, .xd = old.xd, .link_left = old.link_left, .links = old.links, .resume_after_wait = true };
        self.state.stream = old.stream;
        self.state.stream.clearRetainingCapacity();
        self.* = .{ .gpa = self.gpa, .state = self.state, .entry = self.entry, .bundles = self.bundles };
    }

    /// The interrupt line's level: high from a completion to its acknowledge.
    pub fn irq(self: *const Device) bool {
        return self.done;
    }

    pub fn read(self: *const Device, off: u32) u32 {
        return switch (off) {
            // 1864: the descriptors still to be taken, not the bytes unread; `queue` takes them all at once.
            Reg.stream_status => 0,
            Reg.latch => if (self.latched) 2 else 0,
            Reg.latch_echo => if (self.latched) 0x140 else if (self.busy()) 0x100 else 0,
            Reg.table...Reg.table_end - 1 => self.state.map.?[(off - Reg.table) / 4],
            Reg.entry => self.entry,
            Reg.status => self.status(),
            Reg.pc => if (self.busy()) 1 << 16 | (self.q & 0xFFFF) else 0,
            else => 0,
        };
    }

    /// False where the register is not modelled: the write does nothing.
    pub fn write(self: *Device, off: u32, value: u32) bool {
        switch (off) {
            Reg.latch...Reg.latch_end => {
                if (off == Reg.latch and value == 1 and self.busy()) self.latched = true;
            },
            Reg.table...Reg.table_end - 1 => self.state.map.?[(off - Reg.table) / 4] = value,
            Reg.entry => self.entry = value & 0x7FFF,
            Reg.arm_pass1 => self.arm(.pass1),
            Reg.arm_packet => self.arm(.{ .decode = self.entry }),
            Reg.ack => {
                if (value & status_done != 0) self.done = false;
            },
            else => return false,
        }
        return true;
    }

    /// The bytes a descriptor chain at +0x100 names, before the arm or after it.  A waiting read goes on, from the new
    /// bytes' start (784).
    pub fn queue(self: *Device, packet: []const u8) error{OutOfMemory}!void {
        if (self.phase == .waiting) self.dropStream();
        try self.state.queueStream(self.gpa, packet);
        if (self.phase == .waiting) self.enter(self.q);
    }

    fn dropStream(self: *Device) void {
        self.state.stream.clearRetainingCapacity();
        self.state.stream_bit = 0;
        self.state.stream_held_to = 0;
        self.state.stream_skipped = 0;
        self.state.stream_back_end = 0;
    }

    /// Run at most `max_bundles` more; returns how many ran.
    pub fn go(self: *Device, max_bundles: usize) usize {
        if (self.phase != .running) return 0;
        const r = &self.run.?;
        const before = r.bundles;
        const ended = r.until(before +| max_bundles) catch |e| {
            self.fail(e);
            return self.count(r.bundles - before);
        };
        if (ended) |total| {
            self.finish();
            return self.count(total - before);
        }
        self.q = @intCast(r.i);
        return self.count(r.bundles - before);
    }

    fn count(self: *Device, n: usize) usize {
        self.bundles += n;
        return n;
    }

    fn busy(self: *const Device) bool {
        return self.phase != .idle;
    }

    fn status(self: *const Device) u32 {
        const engine: u32 = switch (self.phase) {
            .idle => 0,
            .running, .wedged, .unknown => status_running,
            .waiting => status_starved,
        };
        return engine | if (self.done) status_done else 0;
    }

    /// An arm; a running engine takes none (1254).
    fn arm(self: *Device, kind: emu.Arm) void {
        if (self.phase != .idle) return;
        const q = emu.armEntry(&self.state, &.{}, kind) catch |e| return self.fail(e);
        self.enter(@intCast(q));
    }

    fn enter(self: *Device, q: u32) void {
        self.state.cur_lane = 0;
        self.q = q;
        self.run = emu.Run.begin(self.gpa, &self.state, &.{}, q);
        self.phase = if (self.run == null) .wedged else .running;
        self.reason = if (self.run == null) "NoFetch" else null;
    }

    fn finish(self: *Device) void {
        self.q = @intCast(self.state.spin_at orelse self.state.pc);
        if (self.state.stream_starved) {
            self.phase = .waiting;
        } else if (self.state.halted and self.state.spin_at == null) {
            self.phase = .idle;
            self.done = true;
        } else {
            self.phase = .wedged;
            self.reason = "NoCompletion";
        }
    }

    fn fail(self: *Device, e: emu.RunError) void {
        if (self.run) |*r| self.q = @intCast(r.i);
        self.reason = @errorName(e);
        self.phase = switch (e) {
            error.HaltDeadline, error.NeverEnds, error.NoFetch, error.RunawayProgram => .wedged,
            else => .unknown,
        };
    }
};

/// A device over `sram` with mode 0's table and `prog` at q0.
fn testDevice(d: *Device, sram: *Sram, prog: []const u32) void {
    @memset(sram, 0);
    d.init(testing.allocator, sram);
    d.state.map = memmap.presetTable(0).?;
    for (prog, 0..) |w, q| std.mem.writeInt(u32, sram[memmap.pSramByte(@intCast(q))..][0..4], w, .little);
}

test "an instruction x17 doesn't know stops the device at its q with a reason, until a reset" {
    var sram: Sram = undefined;
    var d: Device = undefined;
    // nop, then 0x19 with w1[19:18] = 0 (1863).
    testDevice(&d, &sram, &.{ 0x40000005, 0x80A00019, 0x00300003, 0x20000250, 0x08023080 });
    defer d.deinit();
    try testing.expect(d.write(Reg.arm_packet, 1));
    try testing.expectEqual(@as(usize, 1), d.go(100));
    try testing.expectEqual(Phase.unknown, d.phase);
    try testing.expectEqual(@as(u32, 1), d.q);
    try testing.expectEqualStrings("UnknownForm", d.reason.?);
    try testing.expect(!d.irq());
    d.state.xd = 0x0E000F;
    d.state.link_left = 0x166;
    d.reset();
    try testing.expectEqual(Phase.idle, d.phase);
    try testing.expectEqual(0x0E000F, d.state.xd);
    try testing.expectEqual(0x166, d.state.link_left);
}

test "a running engine takes no arm, and the latch at +0x400 only sets during a run (1194, 1254)" {
    var sram: Sram = undefined;
    var d: Device = undefined;
    testDevice(&d, &sram, &.{ 0x00000010, 0, 0x40000005, 0x40000005 }); // bcc p0, itself
    defer d.deinit();
    _ = d.write(Reg.latch, 1);
    try testing.expectEqual(@as(u32, 0), d.read(Reg.latch));
    _ = d.write(Reg.arm_packet, 1);
    _ = d.go(5);
    const q = d.q;
    _ = d.write(Reg.arm_packet, 1);
    try testing.expectEqual(q, d.q);
    _ = d.write(Reg.latch, 1);
    try testing.expectEqual([2]u32{ 2, 0x140 }, [2]u32{ d.read(Reg.latch), d.read(Reg.latch_echo) });
    d.reset();
    try testing.expectEqual(@as(u32, 0), d.read(Reg.latch));
}

test "a store over P just ahead runs old within fetch-ahead, new past it (1191c)" {
    // X:0x100 <- s2 through a table that puts X on P: X:a is SRAM byte 4 a.
    for ([_]struct { q: u32, old: bool }{ .{ .q = 8, .old = true }, .{ .q = 40, .old = false } }) |c| {
        var sram: Sram = undefined;
        var d: Device = undefined;
        var prog: [64]u32 = @splat(0x40000005);
        prog[c.q] = 0xCA42468B; // ldi s2, #0x1234
        @memcpy(prog[50..53], &[_]u32{ 0x00000017, 0x31308000, 0xA0000000 });
        prog[0] = 0x4032380A; // stx A7, s2
        testDevice(&d, &sram, &prog);
        defer d.deinit();
        d.state.map = .{ 0, 0, 0x8001FE00 } ++ @as([15]u32, @splat(0));
        d.state.setA(7, memmap.pSramByte(c.q) / 4);
        d.state.s[2] = 5; // over ldi's low 24 bits: byte 3 stays, a form that leaves s2 alone or an unknown one
        _ = d.write(Reg.arm_packet, 1);
        _ = d.go(100);
        try testing.expectEqual(c.old, d.state.s[2] == 0x1234);
        try testing.expectEqual(@as(u32, 0xCA000005), std.mem.readInt(u32, sram[memmap.pSramByte(c.q)..][0..4], .little));
    }
}

test "an arm keeps the last packet's unread bits, before the new packet comes or after (2079, kits 708, 709)" {
    // Turn the stream on, A15 <- 4 bits, halt.
    const prog = [_]u32{ 0xCB80002B, 0xCBC0008B, 0xC400000E, 0xE02500C0, 0xC0000016, 0x00040007, 0xE0000030, 0x00000017, 0x31308000, 0xA0000000 };
    for ([_]bool{ false, true }) |arm_first| {
        var sram: Sram = undefined;
        var d: Device = undefined;
        testDevice(&d, &sram, &prog);
        defer d.deinit();
        for ([_][]const u8{ &.{ 0xDE, 0xAD }, &.{ 0x5A, 0x77 } }, [_]u32{ 0xD, 0xE }) |packet, want| {
            if (!arm_first) try d.queue(packet);
            _ = d.write(Reg.arm_packet, 0); // the value doesn't matter
            if (arm_first) try d.queue(packet);
            _ = d.go(100);
            try testing.expectEqual(Phase.idle, d.phase);
            try testing.expectEqual(want, d.state.a[15]);
            try testing.expectEqual(@as(u32, 0), d.read(Reg.stream_status)); // bits unread
        }
    }
}

test "bytes queued in two calls before an arm are one packet" {
    var sram: Sram = undefined;
    var d: Device = undefined;
    testDevice(&d, &sram, &.{});
    defer d.deinit();
    try d.queue("ab");
    try d.queue("c");
    try testing.expectEqualStrings("abc", d.state.stream.items);
}
