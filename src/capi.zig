//! The C interface of include/x17.h.

const std = @import("std");
const device_zig = @import("device");
const Device = device_zig.Device;
const Sram = device_zig.Sram;

const gpa = std.heap.c_allocator;

const Status = extern struct {
    state: u32,
    irq: u32,
    q: u32,
    ran: u64,
    total: u64,
    reason: ?[*:0]const u8,
};

export fn x17_open(sram: ?*Sram, len: usize) ?*Device {
    const bytes = sram orelse return null;
    if (len != @sizeOf(Sram)) return null;
    const d = gpa.create(Device) catch return null;
    d.init(gpa, bytes);
    return d;
}

export fn x17_close(d: ?*Device) void {
    const dev = d orelse return;
    dev.deinit();
    gpa.destroy(dev);
}

export fn x17_reset(d: *Device) void {
    d.reset();
}

export fn x17_read(d: *const Device, off: u32) u32 {
    return d.read(off);
}

export fn x17_write(d: *Device, off: u32, value: u32) c_int {
    return @intFromBool(d.write(off, value));
}

export fn x17_queue(d: *Device, packet: ?[*]const u8, len: usize) c_int {
    const bytes: []const u8 = if (packet) |p| p[0..len] else &.{};
    d.queue(bytes) catch return 0;
    return 1;
}

export fn x17_run(d: *Device, max_bundles: u64, out: ?*Status) void {
    const ran = d.go(std.math.cast(usize, max_bundles) orelse std.math.maxInt(usize));
    if (out) |o| o.* = .{
        .state = @backingInt(d.phase),
        .irq = @intFromBool(d.irq()),
        .q = d.q,
        .ran = ran,
        .total = d.bundles,
        .reason = if (d.reason) |r| r.ptr else null,
    };
}
