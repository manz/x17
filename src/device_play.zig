//! Plays a packet file on the device of device.zig, doing by registers and SRAM bytes what a machine emulator's guest
//! does: `zig build regress-device` checks its PCM against the same MD5s as `x17 play`.
//!
//!   device-play play --mode N [-y ADDR=VALUE].. -p PACKETS -o OUT IMAGE

const std = @import("std");
const asm_mod = @import("asm");
const memmap = asm_mod.memmap;
const layout = asm_mod.layout;
const image = @import("image");
const host_mod = @import("host");
const device_zig = @import("device");

/// A prime well under a packet's bundles, so slices end everywhere in a program, delay slots included.
const slice = 997;
const ring = host_mod.Map{};

const Args = struct {
    mode: u8 = 0,
    ys: std.ArrayList([2]u32) = .empty,
    packets: []const u8 = "",
    out: []const u8 = "",
    image: []const u8 = "",
};

const Player = struct {
    dev: device_zig.Device = undefined,
    sram: device_zig.Sram = @splat(0),
    table: memmap.Table,
    slot: u32 = 0,
    packets: usize = 0,
    pcm: std.ArrayList(u8) = .empty,

    fn at(self: *Player, sp: memmap.Space, addr: u32, comptime T: type) ?*[@sizeOf(T)]u8 {
        const c = memmap.cell(&self.table, sp, addr) orelse return null;
        return self.sram[c.off..][0..@sizeOf(T)];
    }

    fn getY(self: *Player, addr: u32) u32 {
        return std.mem.readInt(u16, self.at(.y, addr, u16) orelse return 0, .little);
    }

    fn putY(self: *Player, addr: u32, v: u32) void {
        std.mem.writeInt(u16, self.at(.y, addr, u16) orelse return, @truncate(v), .little);
    }

    fn load(self: *Player, img: *const image.Image, pass: u8) void {
        for (img.sections) |s| if (s.pass == pass) switch (s.kind) {
            .p => for (0..s.count) |r| for (0..layout.lanes) |l| {
                const q = layout.qOf(s.addr + @as(u32, @intCast(r)), @intCast(l));
                std.mem.writeInt(u32, self.sram[memmap.pSramByte(q)..][0..4], s.words[r * layout.lanes + l], .little);
            },
            .x => for (s.words, 0..) |w, k| {
                if (self.at(.x, s.addr + @as(u32, @intCast(k)), u32)) |b| std.mem.writeInt(u32, b, w & 0xFFFFFF, .little);
            },
            .y, .param => for (s.words, 0..) |w, k| self.putY(s.addr + @as(u32, @intCast(k)), w),
            .mode, .map => {},
        };
    }

    /// Run in slices until the engine stops running; the packets of the set end or wait.
    fn settle(self: *Player) !void {
        while (self.dev.phase == .running) _ = self.dev.go(slice);
        if (self.dev.phase == .idle or self.dev.phase == .waiting) return;
        std.debug.print("{s} at q {x}: {s}\n", .{ @tagName(self.dev.phase), self.dev.q, self.dev.reason orelse "" });
        return error.Stopped;
    }

    /// The parameter block as the host leaves it (host.zig).
    fn params(self: *Player) void {
        for (0..host_mod.param_words) |k| self.putY(ring.param + @as(u32, @intCast(k)), host_mod.param_fill);
        self.putY(ring.param, host_mod.param_fill | 7);
        self.putY(ring.param + 3, host_mod.rateIndex(44100));
    }

    fn init(self: *Player, img: *const image.Image) !void {
        var last: ?u8 = null;
        for (img.sections) |s| {
            if (s.pass == image.decoder_pass or s.pass == last) continue;
            last = s.pass;
            self.load(img, s.pass);
            _ = self.dev.write(0x984, 1);
            try self.settle();
            _ = self.dev.write(0xC48, 4);
        }
        self.load(img, image.decoder_pass);
        _ = self.dev.write(0x988, @intCast(img.decoderEntry()));
    }

    fn packet(self: *Player, gpa: std.mem.Allocator, bytes: []const u8) !void {
        // A host may send the packet before the arm or after it: every other one each way.
        const arm_first = self.packets % 2 == 1;
        self.packets += 1;
        if (!arm_first) try self.dev.queue(bytes);
        _ = self.dev.write(0x98C, 1);
        if (arm_first) {
            _ = self.dev.go(slice);
            try self.dev.queue(bytes);
        }
        try self.settle();
        if (self.dev.phase != .idle) return;
        if (!self.dev.irq() or self.dev.read(0xA98) != 4) return error.NoInterrupt;
        _ = self.dev.write(0xC48, 4);
        if (self.getY(ring.status) & 1 != 0) try self.drain(gpa);
    }

    fn drain(self: *Player, gpa: std.mem.Allocator) !void {
        const slots = self.getY(ring.entry_table + 1);
        const units = self.getY(ring.entry_table + 2);
        while (true) {
            const owned = ring.entry_table + 5 + 2 * self.slot;
            if (self.getY(owned) == 0) return;
            const len = self.getY(owned + 1);
            if (slots == 0 or len > units) return error.BadRing;
            for (0..len) |k| {
                var b: [2]u8 = undefined;
                std.mem.writeInt(u16, &b, @intCast(self.getY(ring.pcm + self.slot * units + @as(u32, @intCast(k)))), .little);
                try self.pcm.appendSlice(gpa, &b);
            }
            self.putY(owned, 0);
            self.slot = (self.slot + 1) % slots;
        }
    }
};

fn parseArgs(gpa: std.mem.Allocator, argv: []const [:0]const u8) !Args {
    var a: Args = .{};
    var i: usize = 2;
    while (i < argv.len) : (i += 1) {
        const s = argv[i];
        if (s[0] != '-') {
            a.image = s;
            continue;
        }
        i += 1;
        if (i == argv.len) return error.Usage;
        const v = argv[i];
        if (std.mem.eql(u8, s, "--mode")) {
            a.mode = try std.fmt.parseInt(u8, v, 0);
        } else if (std.mem.eql(u8, s, "-y")) {
            const eq = std.mem.indexOfScalar(u8, v, '=') orelse return error.Usage;
            try a.ys.append(gpa, .{ try std.fmt.parseInt(u32, v[0..eq], 0), try std.fmt.parseInt(u32, v[eq + 1 ..], 0) });
        } else if (std.mem.eql(u8, s, "-p")) {
            a.packets = v;
        } else if (std.mem.eql(u8, s, "-o")) {
            a.out = v;
        } else return error.Usage;
    }
    return a;
}

pub fn main(proc: std.process.Init) !void {
    const gpa = proc.arena.allocator();
    const args = try parseArgs(gpa, try proc.minimal.args.toSlice(gpa));
    const cwd = std.Io.Dir.cwd();
    const img = try image.parse(gpa, try cwd.readFileAlloc(proc.io, args.image, gpa, .unlimited));
    const bytes = try cwd.readFileAlloc(proc.io, args.packets, gpa, .unlimited);

    const p = try gpa.create(Player);
    p.* = .{ .table = host_mod.modeTable(args.mode) orelse return error.Usage };
    p.dev.init(gpa, &p.sram);
    defer p.dev.deinit();
    for (p.table, 0..) |w, k| _ = p.dev.write(0x938 + 4 * @as(u32, @intCast(k)), w);
    p.params();
    try p.init(&img);
    for (args.ys.items) |y| p.putY(y[0], y[1]);

    var at: usize = 0;
    while (at + 4 <= bytes.len) {
        const n = std.mem.readInt(u32, bytes[at..][0..4], .little);
        if (n > bytes.len - at - 4) return error.BadPacketFile;
        try p.packet(gpa, bytes[at + 4 ..][0..n]);
        at += 4 + n;
    }
    try cwd.writeFile(proc.io, .{ .sub_path = args.out, .data = p.pcm.items });
}
