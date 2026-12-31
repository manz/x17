//! `x17 play`: run an x17 image the way the host does on silicon.  Each init pass is loaded and
//! armed at q0 in load order; then the decoder pass is loaded and every packet goes through
//! host.zig with the decode entry at the decoder's first q, q256 by default (fact 770).  P memory persists across passes, as on
//! silicon: a pass overwrites only its own rows.  An unmodelled form stops the run with its pc
//! and syllables (`Trap`) instead of guessing.
//!
//! Packet file: a u32 little-endian length, then that many bytes, repeated to the end.

const std = @import("std");
const emu = @import("emu");
const host_mod = @import("host");
const image = @import("image");
const asm_mod = @import("asm");
const disasm = @import("disasm.zig");
pub const slots = @import("slots.zig");

/// Decode-arm entry (fact 770) for a decoder at row 0x40; `.pass decoder, ROW` moves it
/// (Image.decoderEntry).
pub const decode_entry: usize = 256;

pub const Options = struct {
    rate_hz: u32 = 44100,
    /// Y words written once after the image is loaded, before the first packet (the per-track
    /// configure words a host writes).
    y_writes: []const host_mod.Param = &.{},
    /// X words written with the Y words (24-bit).
    x_writes: []const host_mod.Param = &.{},
    /// Y word the host sets to each packet's byte length before that packet goes in (a
    /// program whose host contract passes the length per packet).
    len_y: ?u32 = null,
    /// As len_y, with the length in bits (bytes * 8).
    len_y_bits: ?u32 = null,
    /// Stop once this packet's run has ended and its output was drained, before the next
    /// packet; the state goes to `dump` as at a stop.
    dump_after_packet: ?usize = null,
    max_bundles_init: usize = 1 << 20,
    max_bundles_packet: usize = 1 << 26,
    /// Skip refused bundles as nops and count them here instead of trapping.
    trap_list: ?*TrapList = null,
    /// Count, by q, the bundles whose alu sub saturated (1209).
    sat_list: ?*SatList = null,
    /// Print the first bundles run, with what each changed and read.
    tracer: ?*Tracer = null,
    /// Stop before the first decoder bundle at this q (`error.Breakpoint`).
    stop_at: ?usize = null,
    /// Arrivals at stop_at to run through first: K stops on the (K+1)-th.
    stop_skip: u64 = 0,
    /// Stop once this many bundles have run, init passes included.
    stop_after: ?u64 = null,
    /// When the run stops short (a stop or a trap), the state goes here as JSON.
    dump: ?*std.Io.Writer = null,
    /// p1..p15 before the first init pass, bit k = p<k> (bit 0 ignored: p0 reads 1).  Power-on
    /// p is unknown; silicon reads p1 = 0, p2..p15 = 1 after an init pass (803), so a caller
    /// matching that passes 0xFFFC.
    p_entry: u16 = 0,
    /// The q whose x00 ctl 0x0F park ends a packet (990); null resumes every park.
    packet_end_at: ?usize = null,
    /// The configure mode whose map the DSP sees (fact 960); null takes the x17i's table (its
    /// `.map` lines or `.mode`), and with neither X and Y stay flat.
    mode: ?u8 = null,
    /// When set, start from a dirty engine (State.poisonWith); a nonzero p_entry still sets p.
    poison: ?u64 = null,
    /// As poison for X and Y only: words nothing stored read as junk from this seed, the
    /// registers start clean.
    poison_mem: ?u64 = null,
    /// X / Y words a previous image left in the SRAM: written before the first init pass loads,
    /// so the x17i's own data and P rows replace them where they overlap.
    leftover_y: []const host_mod.Param = &.{},
    leftover_x: []const host_mod.Param = &.{},
    /// `--after`: start on the SRAM and registers another run left.
    after: ?*const emu.Leftover = null,
    /// Where this run leaves its own when it ends (it needs a map).
    leave: ?*emu.Leftover = null,
    /// Fact 945's arming: configure arms one decoder run before any packet is queued, feed 1
    /// arms nothing (it queues its bytes and, 947, resumes that run if it parked on the
    /// stream), and feed N >= 2 arms one run.  Off: one run per packet.
    configure_arm: bool = false,
    /// 1109: every packet's run enters at the arm entry on its own packet; the wait at
    /// packet_end_at ends a packet instead of parking the run for the next one.
    restart_each: bool = false,
    /// Registers set after the X / Y writes, before the first packet: a warm engine's state
    /// (fact 1109: a packet's run inherits the last one's registers).
    warm_regs: []const RegSet = &.{},
    /// `--override-at`: at this decoder q's (override_skip + 1)-th arrival, before it runs, set
    /// these registers and X / Y words (to restart a comparison from a measured state).
    override_at: ?usize = null,
    override_skip: u64 = 0,
    override_regs: []const RegSet = &.{},
    override_x: []const host_mod.Param = &.{},
    override_y: []const host_mod.Param = &.{},
    /// Play the image this many times on one engine: each later track reconfigures the host
    /// and reruns the init passes on the state the last track left (silicon resets only P,
    /// the x17i's X / Y sections and the stream enable, fact 958).
    chain: usize = 1,
    /// When set, X / Y reads of words nothing stored (by the image, the host or a store) are
    /// counted here.
    unset: ?*emu.UnsetReads = null,
    /// Count the decoder's bundles by q and by packet (init passes are not counted).
    profile: ?*Profile = null,
    /// Probe the decoder's bundles for what they read and write, for the slot-fill report.
    slots: ?*slots.Analyzer = null,
};

/// Where a play run spent its decoder bundles: per q (`counts`, indexed like the program) and
/// per packet run, the configure run (945) apart.
pub const Profile = struct {
    gpa: std.mem.Allocator,
    counts: []u64 = &.{},
    /// bundles_total at each q's first run (0: never ran).
    first: []u64 = &.{},
    per_packet: std.ArrayList(u64) = .empty,
    configure: u64 = 0,

    pub fn deinit(self: *Profile) void {
        self.gpa.free(self.counts);
        self.gpa.free(self.first);
        self.per_packet.deinit(self.gpa);
    }

    fn attach(self: *Profile, state: *emu.State, len: usize) !void {
        self.counts = try self.gpa.alloc(u64, len);
        @memset(self.counts, 0);
        state.profile = self.counts;
        self.first = try self.gpa.alloc(u64, len);
        @memset(self.first, 0);
        state.profile_first = self.first;
    }
};

/// The state as one JSON object: where the run stopped, the register files, and every X and Y
/// word written so far, by address.
pub fn writeDump(gpa: std.mem.Allocator, w: *std.Io.Writer, st: *const emu.State, t: Trap) !void {
    try writeState(gpa, w, st, @errorName(t.err), t.pass, t.packet, t.pc);
}

fn writeState(gpa: std.mem.Allocator, w: *std.Io.Writer, st: *const emu.State, stop: []const u8, pass: u8, packet: ?usize, q: usize) !void {
    try w.print("{{\"stop\":\"{s}\",\"pass\":{d},\"packet\":", .{ stop, pass });
    if (packet) |i| try w.print("{d}", .{i}) else try w.writeAll("null");
    try w.print(",\"q\":{d},\"bundles\":{d}", .{ q, st.bundles_total });
    try jsonArray(w, "s", &st.s);
    try jsonArray(w, "e", &st.e);
    try jsonArray(w, "R", &st.r);
    try jsonArray(w, "A", &st.readAs());
    try jsonArray(w, "p", &st.p);
    try writeFlow(w, st);
    try jsonMem(gpa, w, "x", &st.x_mem);
    try jsonMem(gpa, w, "y", &st.y_mem);
    try w.writeAll("}\n");
}

/// Call, return and loop state, to compare control flow with silicon's halts.
fn writeFlow(w: *std.Io.Writer, st: *const emu.State) !void {
    try w.print(",\"flow\":{{\"call4_base\":{d},\"call_base\":{d},\"call_pending\":{},\"link\":", .{ st.call4_base, st.call_base, st.call_pending });
    if (st.link) |l| try w.print("{d}", .{l}) else try w.writeAll("null");
    try w.print(",\"loop1379\":{},\"loop1379_count\":{d},\"loop_mode\":{}}}", .{ st.loop1379, st.loop1379_count, st.loop_mode });
}

fn jsonArray(w: *std.Io.Writer, name: []const u8, vals: anytype) !void {
    try w.print(",\"{s}\":[", .{name});
    for (vals, 0..) |v, k| try w.print("{s}{d}", .{ if (k == 0) "" else ",", v });
    try w.writeAll("]");
}

fn jsonMem(gpa: std.mem.Allocator, w: *std.Io.Writer, name: []const u8, mem: *const emu.Mem) !void {
    var addrs: std.ArrayList(u32) = .empty;
    defer addrs.deinit(gpa);
    var it = mem.keyIterator();
    while (it.next()) |k| try addrs.append(gpa, k.*);
    std.mem.sort(u32, addrs.items, {}, std.sort.asc(u32));
    try w.print(",\"{s}\":{{", .{name});
    for (addrs.items, 0..) |a, k| try w.print("{s}\"{d}\":{d}", .{ if (k == 0) "" else ",", a, mem.get(a).? });
    try w.writeAll("}");
}

/// One line per bundle run for the first `left` bundles (from packet `from` on, when set):
/// where it ran, its syllables and disasm, then the registers and predicates it changed and
/// its X / Y reads and writes.
pub const Tracer = struct {
    const Regs = struct { s: [16]u32, e: [16]u32, r: [16]u32, a: [32]u32, p: [16]u8, v: [4]u32 };
    const Write = struct { addr: u32, old: ?u32, new: u32 };

    gpa: std.mem.Allocator,
    out: *std.Io.Writer,
    left: usize,
    /// When set, init passes and packets before this one are not traced.
    from: ?usize = null,
    /// Set by play: the packet being fed, null in an init pass.
    packet: ?usize = null,
    pass: u8 = 0,
    state: *emu.State = undefined,
    log: emu.ReadLog = .{},
    wlog: emu.WriteLog = .{},
    regs: Regs = undefined,
    /// The stream bit position before the bundle.
    bit: usize = 0,
    /// The pending jump and the call link before the bundle: a change is printed.
    jmp: ?i32 = null,
    link: ?usize = null,
    /// A write or allocation failed; the trace is cut short.
    failed: bool = false,

    pub fn deinit(_: *Tracer) void {}

    fn attach(self: *Tracer, state: *emu.State) void {
        self.state = state;
        state.on_bundle = .{ .ctx = self, .f = hook };
    }

    fn regsOf(st: *const emu.State) Regs {
        return .{ .s = st.s, .e = st.e, .r = st.r, .a = st.readAs(), .p = st.p, .v = st.v };
    }

    fn active(self: *const Tracer) bool {
        if (self.left == 0 or self.failed) return false;
        const f = self.from orelse return true;
        const i = self.packet orelse return false;
        return i >= f;
    }

    fn hook(ctx: *anyopaque, phase: emu.BundlePhase, pc: usize, bundle: []const u32) void {
        const self: *Tracer = @ptrCast(@alignCast(ctx));
        if (!self.active()) {
            self.state.read_log = null;
            self.state.write_log = null;
            return;
        }
        switch (phase) {
            .before => {
                self.regs = regsOf(self.state);
                self.bit = self.state.stream_bit;
                self.jmp = self.state.pending_jmp_offset;
                self.link = self.state.link;
                self.log = .{};
                self.wlog = .{};
                self.state.read_log = &self.log;
                self.state.write_log = &self.wlog;
            },
            .after => {
                self.state.read_log = null;
                self.state.write_log = null;
                self.after(pc, bundle) catch {
                    self.failed = true;
                };
                self.left -= 1;
            },
        }
    }

    fn after(self: *Tracer, pc: usize, bundle: []const u32) !void {
        const w = self.out;
        if (self.packet) |i| try w.print("pkt {d}", .{i}) else try w.print("pass {d}", .{self.pass});
        try w.print(" q 0x{x}:", .{pc});
        for (bundle) |x| try w.print(" {x:0>8}", .{x});
        var buf: [disasm.LINE_MAX]u8 = undefined;
        const n = disasm.disasmBundle(&buf, bundle) catch 0;
        try w.print("  {s}\n", .{if (n == 0) "?" else buf[0..n]});
        var detail: std.Io.Writer.Allocating = .init(self.gpa);
        defer detail.deinit();
        try self.effects(&detail.writer);
        if (detail.written().len > 0) try w.print("   {s}\n", .{detail.written()});
    }

    fn effects(self: *Tracer, w: *std.Io.Writer) !void {
        try self.regDiffs(w);
        if (self.state.stream_bit != self.bit) try w.print(" bit {d}->{d}", .{ self.bit, self.state.stream_bit });
        // A bundle that sets a jump or moves the link says so: "jump->q", "link->q" / "link->none".
        if (self.state.pending_jmp_offset) |off| if (self.jmp == null) {
            const q: i64 = @as(i64, @intCast(self.state.pc)) + off;
            try w.print(" jump->0x{x}", .{q});
        };
        if (self.state.link != self.link) {
            if (self.state.link) |l| try w.print(" link->0x{x}", .{l}) else try w.writeAll(" link->none");
        }
        for (self.log.reads()) |r| {
            try w.print(" r{c}[0x{x}]=", .{ @as(u8, if (r.bank == .x) 'X' else 'Y'), r.addr });
            if (r.value) |v| try w.print("0x{x}", .{v}) else try w.writeAll("unset");
        }
        if (self.log.n > self.log.items.len) try w.print(" (+{d} reads)", .{self.log.n - self.log.items.len});
        try self.memDiffs(w, .x, &self.state.x_mem);
        try self.memDiffs(w, .y, &self.state.y_mem);
        if (self.wlog.n > self.wlog.items.len) try w.print(" (+{d} writes)", .{self.wlog.n - self.wlog.items.len});
        if (self.state.stream_starved) try w.writeAll(" (waits for the stream; did not run)");
    }

    fn regDiffs(self: *Tracer, w: *std.Io.Writer) !void {
        const now = regsOf(self.state);
        try diffFile(w, "s", &self.regs.s, &now.s);
        try diffFile(w, "e", &self.regs.e, &now.e);
        try diffFile(w, "R", &self.regs.r, &now.r);
        try diffFile(w, "A", &self.regs.a, &now.a);
        try diffFile(w, "p", &self.regs.p, &now.p);
        try diffFile(w, "V", &self.regs.v, &now.v);
    }

    fn diffFile(w: *std.Io.Writer, name: []const u8, old: anytype, new: anytype) !void {
        for (old, new, 0..) |o, n, k| if (o != n) try w.print(" {s}{d} 0x{x}->0x{x}", .{ name, k, o, n });
    }

    /// The bank's stores this bundle, by address: the word before the first and the one left
    /// now, kept only where they differ.
    fn memDiffs(self: *Tracer, w: *std.Io.Writer, bank: emu.ReadLog.Bank, mem: anytype) !void {
        var list: std.ArrayList(Write) = .empty;
        defer list.deinit(self.gpa);
        const ws = self.wlog.writes();
        outer: for (ws, 0..) |x, k| {
            if (x.bank != bank) continue;
            for (ws[0..k]) |y| if (y.bank == bank and y.addr == x.addr) continue :outer;
            const now = mem.get(x.addr) orelse continue;
            if (x.old == null or x.old.? != now) try list.append(self.gpa, .{ .addr = x.addr, .old = x.old, .new = now });
        }
        std.mem.sort(Write, list.items, {}, struct {
            fn lt(_: void, a: Write, b: Write) bool {
                return a.addr < b.addr;
            }
        }.lt);
        const c: u8 = if (bank == .x) 'X' else 'Y';
        for (list.items) |x| {
            try w.print(" w{c}[0x{x}]=0x{x}", .{ c, x.addr, x.new });
            if (x.old) |o| try w.print(" (was 0x{x})", .{o});
        }
    }
};

/// Refused bundles by form shape: head low5, length and each syllable's class bits [31:29].
/// After a skip the state is a guess, so later entries are hints, not facts.
/// Hits by q of the alu subs that saturated (1209): where code that wraps on overflow sits.
pub const SatList = struct {
    gpa: std.mem.Allocator,
    map: std.AutoArrayHashMapUnmanaged(u32, u64) = .empty,
    oom: bool = false,

    pub fn deinit(self: *SatList) void {
        self.map.deinit(self.gpa);
    }

    fn hook(ctx: *anyopaque, pc: usize, bundle: []const u32) void {
        _ = bundle;
        const self: *SatList = @ptrCast(@alignCast(ctx));
        const gop = self.map.getOrPut(self.gpa, @intCast(pc)) catch {
            self.oom = true;
            return;
        };
        if (!gop.found_existing) gop.value_ptr.* = 0;
        gop.value_ptr.* += 1;
    }

    /// (q, hits) by q (caller frees).
    pub fn sorted(self: *const SatList, gpa: std.mem.Allocator) ![][2]u64 {
        const out = try gpa.alloc([2]u64, self.map.count());
        for (self.map.keys(), self.map.values(), out) |q, h, *o| o.* = .{ q, h };
        std.mem.sort([2]u64, out, {}, struct {
            fn lt(_: void, a: [2]u64, b: [2]u64) bool {
                return a[0] < b[0];
            }
        }.lt);
        return out;
    }
};

pub const TrapList = struct {
    pub const Entry = struct {
        hits: u64 = 0,
        first_pc: usize,
        syllables: [8]u32 = @splat(0),
        n: usize = 0,
    };
    gpa: std.mem.Allocator,
    map: std.AutoArrayHashMapUnmanaged(u32, Entry) = .empty,
    oom: bool = false,

    pub fn deinit(self: *TrapList) void {
        self.map.deinit(self.gpa);
    }

    pub fn key(bundle: []const u32) u32 {
        var k: u32 = (bundle[0] & 0x1F) | @as(u32, @intCast(@min(bundle.len, 15))) << 5;
        for (bundle[1..@min(bundle.len, 8)], 0..) |w, i| k |= (w >> 29) << @intCast(9 + 3 * i);
        return k;
    }

    fn hook(ctx: *anyopaque, pc: usize, bundle: []const u32) void {
        const self: *TrapList = @ptrCast(@alignCast(ctx));
        const gop = self.map.getOrPut(self.gpa, key(bundle)) catch {
            self.oom = true;
            return;
        };
        if (!gop.found_existing) {
            gop.value_ptr.* = .{ .first_pc = pc };
            const n = @min(bundle.len, 8);
            @memcpy(gop.value_ptr.syllables[0..n], bundle[0..n]);
            gop.value_ptr.n = n;
        }
        gop.value_ptr.hits += 1;
    }

    /// Entries, most hits first (caller frees).
    pub fn ranked(self: *const TrapList, gpa: std.mem.Allocator) ![]Entry {
        const out = try gpa.dupe(Entry, self.map.values());
        std.mem.sort(Entry, out, {}, struct {
            fn more(_: void, a: Entry, b: Entry) bool {
                return a.hits > b.hits or (a.hits == b.hits and a.first_pc < b.first_pc);
            }
        }.more);
        return out;
    }
};

/// Where and why a run stopped short.
pub const Trap = struct {
    /// The track (0 unless Options.chain > 1).
    track: usize = 0,
    err: anyerror,
    /// null: an init pass; otherwise the packet index.
    packet: ?usize,
    /// The init pass number, or image.decoder_pass.
    pass: u8,
    pc: usize,
    /// The bundle at pc (fewer when its length is unknown).
    syllables: [8]u32 = @splat(0),
    n_syllables: usize = 0,
};

pub const Result = struct {
    pcm: []i16,
    packets: usize,
    bundles: u64,
    /// Packets whose run waited on the stream (784) and resumed with the next one.
    waits: usize,
    /// The first such wait: its packet and the q the run waits at.
    first_wait: ?struct { packet: usize, q: usize } = null,
    /// The run stopped after Options.dump_after_packet's packet.
    dumped: bool = false,
    trap: ?Trap,

    pub fn deinit(self: *Result, gpa: std.mem.Allocator) void {
        gpa.free(self.pcm);
    }
};

pub const PacketError = error{BadPacketFile};

/// Split a packet file into slices of `bytes`.
pub fn packets(gpa: std.mem.Allocator, bytes: []const u8) (PacketError || error{OutOfMemory})![][]const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    errdefer list.deinit(gpa);
    var at: usize = 0;
    while (at < bytes.len) {
        if (at + 4 > bytes.len) return error.BadPacketFile;
        const n = std.mem.readInt(u32, bytes[at..][0..4], .little);
        at += 4;
        if (n > bytes.len - at) return error.BadPacketFile;
        try list.append(gpa, bytes[at..][0..n]);
        at += n;
    }
    return list.toOwnedSlice(gpa);
}

fn trapAt(track: usize, err: anyerror, packet: ?usize, pass: u8, prog: []const u32, pc: usize) Trap {
    var t: Trap = .{ .track = track, .err = err, .packet = packet, .pass = pass, .pc = pc };
    if (pc < prog.len) {
        const len = @min(emu.bundleLen(prog[pc]) orelse 1, t.syllables.len, prog.len - pc);
        @memcpy(t.syllables[0..len], prog[pc..][0..len]);
        t.n_syllables = len;
    }
    return t;
}

fn loadData(gpa: std.mem.Allocator, state: *emu.State, prog: []u32, img: *const image.Image, pass: u8) !void {
    for (img.sections) |sec| if (sec.pass == pass) switch (sec.kind) {
        .p => {
            image.placeRows(prog, sec);
            state.hostLoadedP(prog, sec.addr, sec.count);
        },
        .x => for (sec.words, 0..) |w, k| try state.hostPutX(gpa, sec.addr + @as(u32, @intCast(k)), w & 0xFFFFFF),
        .y, .param => for (sec.words, 0..) |w, k| try state.hostPutY(gpa, sec.addr + @as(u32, @intCast(k)), w & 0xFFFFFF),
        .mode, .map => {},
    };
}

/// One register a warm start sets: bank 's', 'e', 'r', 'a' or 'p', its index and value.
pub const RegSet = struct { bank: u8, idx: u8, value: u32 };

const OverrideCtx = struct {
    gpa: std.mem.Allocator,
    opts: *const Options,
    fn apply(ctx: *anyopaque, state: *emu.State) void {
        const c: *OverrideCtx = @ptrCast(@alignCast(ctx));
        applyRegs(state, c.opts.override_regs);
        for (c.opts.override_x) |w| state.hostPutX(c.gpa, w.addr, w.value & 0xFFFFFF) catch {};
        for (c.opts.override_y) |w| state.hostPutY(c.gpa, w.addr, w.value & 0xFFFFFF) catch {};
    }
};

fn applyRegs(state: *emu.State, regs: []const RegSet) void {
    for (regs) |r| switch (r.bank) {
        's' => state.s[r.idx] = r.value & 0xFFFFFF,
        'e' => state.e[r.idx] = r.value & 0xFFFF,
        'r' => state.r[r.idx] = r.value & 0xFFFF,
        'a' => state.presetA(@intCast(r.idx), r.value & 0xFFFF),
        'p' => state.p[r.idx] = @intFromBool(r.value != 0),
        else => {},
    };
}

/// Mode 0's host view of X and Y (0x22030000.., 64 KiB, chapter 12): X word a is the 32-bit
/// cell at 4a (a < 0x1C00, 24 bits kept), Y:a < 0x2E80 the halfword at 0x8000 + 2a, and the
/// window Y:0x2E80..0x2EFF one 32-bit cell per address at 0xDD00 (bytes 0..2 hold the value).
/// The parameter block is left to the host.
pub fn mode0HostWrites(gpa: std.mem.Allocator, bytes: []const u8, ys: *std.ArrayList(host_mod.Param), xs: *std.ArrayList(host_mod.Param)) !void {
    if (bytes.len != 0x10000) return error.InvalidArgument;
    for (0..0x1C00) |a| try xs.append(gpa, .{ .addr = @intCast(a), .value = std.mem.readInt(u32, bytes[4 * a ..][0..4], .little) & 0xFFFFFF });
    for (0..0x2E80) |a| try ys.append(gpa, .{ .addr = @intCast(a), .value = std.mem.readInt(u16, bytes[0x8000 + 2 * a ..][0..2], .little) });
    for (0..0x80) |i| try ys.append(gpa, .{ .addr = @intCast(0x2E80 + i), .value = std.mem.readInt(u32, bytes[0xDD00 + 4 * i ..][0..4], .little) & 0xFFFFFF });
}

/// Run `img` over `pkts`.  The PCM the host drained comes back even when a trap ends the run.
pub fn play(gpa: std.mem.Allocator, img: *const image.Image, pkts: []const []const u8, opts: Options) !Result {
    // Past q0x3FFF P is X and Y's SRAM: the program reaches there only if the image loads it.
    const prog = try gpa.alloc(u32, img.pLen());
    defer gpa.free(prog);
    @memset(prog, 0);

    var h = try host_mod.Host.init(gpa, .{
        .entry = img.decoderEntry(),
        .rate_hz = opts.rate_hz,
        .max_bundles = opts.max_bundles_packet,
    });
    defer h.deinit();
    if (opts.trap_list) |tl| h.state.on_unknown = .{ .ctx = tl, .f = TrapList.hook };
    if (opts.sat_list) |sl| h.state.on_sat = .{ .ctx = sl, .f = SatList.hook };
    // 986: measured runs go past S1[22:20] = 010 stops.
    h.state.resume_after_wait = true;
    h.state.packet_end_at = opts.packet_end_at;
    h.restart_each = opts.restart_each;
    if (opts.tracer) |t| t.attach(&h.state);
    h.state.break_after = opts.stop_after;
    h.state.unset_reads = opts.unset;
    if (opts.mode) |m| {
        h.state.map = host_mod.modeTable(m) orelse return error.UnknownMode;
    } else h.state.map = img.table();
    if (opts.poison) |seed| h.state.poisonWith(seed);
    if (opts.after) |l| {
        l.give(&h.state);
        // Rows this image does not load still hold the other's.
        for (prog, 0..) |*w, q| w.* = std.mem.readInt(u32, l.sram[asm_mod.memmap.pSramByte(@intCast(q))..][0..4], .little);
    }
    if (opts.poison_mem) |seed| h.state.poison = seed;
    for (opts.leftover_y) |w| try h.state.hostPutY(gpa, w.addr, w.value & 0xFFFFFF);
    for (opts.leftover_x) |w| try h.state.hostPutX(gpa, w.addr, w.value & 0xFFFFFF);
    if ((opts.poison == null and opts.after == null) or opts.p_entry != 0) for (1..16) |k| {
        h.state.p[k] = @intCast((opts.p_entry >> @intCast(k)) & 1);
    };

    var ov_ctx: OverrideCtx = .{ .gpa = gpa, .opts = &opts };
    if (opts.override_at) |q| h.state.override = .{ .at = q, .skip = opts.override_skip, .ctx = &ov_ctx, .f = OverrideCtx.apply };

    var res: Result = .{ .pcm = &.{}, .packets = 0, .bundles = 0, .waits = 0, .trap = null };
    defer if (opts.dump) |w| if (res.trap) |t| writeDump(gpa, w, &h.state, t) catch {};

    for (0..opts.chain) |k| {
        if (k > 0) try h.reconfigure();
        try runTrack(gpa, &h, prog, img, pkts, opts, &res, k);
        if (res.trap != null or res.dumped) break;
    }
    if (opts.leave) |l| {
        if (h.state.map == null) return error.NoMap;
        l.take(&h.state, prog);
    }
    res.pcm = try h.pcm.toOwnedSlice(gpa);
    return res;
}

/// One configure and track: the init passes, the decoder pass, then every packet.  A trap
/// lands in res.trap.
fn runTrack(gpa: std.mem.Allocator, h: *host_mod.Host, prog: []u32, img: *const image.Image, pkts: []const []const u8, opts: Options, res: *Result, k: usize) !void {
    if (!try runInit(gpa, h, prog, img, opts, res, k)) return;
    try loadData(gpa, &h.state, prog, img, image.decoder_pass);
    if (k == 0) if (opts.profile) |pf| try pf.attach(&h.state, prog.len);
    if (k == 0) if (opts.slots) |an| try an.attach(&h.state, prog.len);
    h.state.break_at = opts.stop_at;
    h.state.break_skip = opts.stop_skip;
    for (opts.y_writes) |w| try h.state.hostPutY(gpa, w.addr, w.value & 0xFFFFFF);
    for (opts.x_writes) |w| try h.state.hostPutX(gpa, w.addr, w.value & 0xFFFFFF);
    applyRegs(&h.state, opts.warm_regs);

    if (opts.configure_arm and !configureRun(h, prog, opts, res, k)) return;
    for (pkts, 0..) |pkt, i| {
        if (opts.tracer) |t| t.packet = i;
        if (opts.len_y) |a| try h.state.hostPutY(gpa, a, @intCast(pkt.len & 0xFFFF));
        if (opts.len_y_bits) |a| try h.state.hostPutY(gpa, a, @intCast((pkt.len * 8) & 0xFFFF));
        if (opts.configure_arm and i == 0 and h.resume_at == null) {
            try h.queue(pkt);
            res.packets += 1;
            if (opts.profile) |pf| try pf.per_packet.append(gpa, 0);
            continue;
        }
        const r = h.feed(prog, pkt) catch |e| {
            res.trap = trapAt(k, e, i, image.decoder_pass, prog, h.state.pc);
            break;
        };
        res.packets += 1;
        res.bundles += r.bundles;
        if (r.spin_at) |q| {
            res.trap = trapAt(k, error.Spin, i, image.decoder_pass, prog, q);
            break;
        }
        if (r.waiting) {
            res.waits += 1;
            if (res.first_wait == null) res.first_wait = .{ .packet = i, .q = h.state.pc };
        }
        if (opts.profile) |pf| try pf.per_packet.append(gpa, r.bundles);
        if (opts.dump_after_packet == i) {
            if (opts.dump) |w| try writeState(gpa, w, &h.state, "PacketEnd", image.decoder_pass, i, h.state.pc);
            res.dumped = true;
            return;
        }
    }
}

/// Runs the init passes in load order: the sections come pass by pass.  False on a trap.
fn runInit(gpa: std.mem.Allocator, h: *host_mod.Host, prog: []u32, img: *const image.Image, opts: Options, res: *Result, k: usize) !bool {
    var last: ?u8 = null;
    for (img.sections) |sec| {
        if (sec.pass == image.decoder_pass or sec.pass == last) continue;
        last = sec.pass;
        if (opts.tracer) |t| t.pass = sec.pass;
        try loadData(gpa, &h.state, prog, img, sec.pass);
        h.state.cur_lane = 0;
        const n = emu.arm(gpa, &h.state, prog, .pass1, opts.max_bundles_init) catch |e| {
            res.trap = trapAt(k, e, null, sec.pass, prog, h.state.pc);
            return false;
        };
        res.bundles += n;
        if (!h.state.halted) {
            res.trap = trapAt(k, error.NoStop, null, sec.pass, prog, h.state.pc);
            return false;
        }
    }
    return true;
}

/// The run configure arms before any packet is queued (945).  False on a trap.
fn configureRun(h: *host_mod.Host, prog: []u32, opts: Options, res: *Result, k: usize) bool {
    const r = h.feed(prog, &.{}) catch |e| {
        res.trap = trapAt(k, e, null, image.decoder_pass, prog, h.state.pc);
        return false;
    };
    res.bundles += r.bundles;
    if (r.spin_at) |q| {
        res.trap = trapAt(k, error.Spin, null, image.decoder_pass, prog, q);
        return false;
    }
    if (r.waiting) res.waits += 1;
    if (opts.profile) |pf| pf.configure = r.bundles;
    return true;
}

/// A run in which packets went in, nothing came out and every run ended waiting on the stream:
/// the program is likely waiting for a host word nobody wrote.
pub fn starved(res: *const Result) bool {
    return res.trap == null and !res.dumped and res.packets > 0 and res.pcm.len == 0 and res.waits >= res.packets;
}

// ---------------------------------------------------------------------------
// Profile report
// ---------------------------------------------------------------------------

const Region = struct { name: []const u8, q: u32, end: u32, count: u64 = 0 };

/// P memory use over every pass of `img`: distinct rows times the lanes, against the whole
/// program memory (4 lanes x 0x2000 rows, fact 1195).
pub fn syllablesUsed(img: *const image.Image) struct { used: u32, top_row: u32 } {
    var seen: [asm_mod.layout.p_rows]bool = @splat(false);
    var top: u32 = 0;
    for (img.sections) |sec| if (sec.kind == .p) {
        for (sec.addr..sec.addr + sec.count) |r| if (r < seen.len) {
            seen[r] = true;
        };
        top = @max(top, sec.addr + sec.count);
    };
    var n: u32 = 0;
    for (seen) |b| n += @intFromBool(b);
    return .{ .used = n * asm_mod.layout.lanes, .top_row = top };
}

fn pct(part: u64, whole: u64) f64 {
    return 100.0 * @as(f64, @floatFromInt(part)) / @as(f64, @floatFromInt(@max(whole, 1)));
}

/// The decoder pass's labels from a sidecar, sorted by q; each runs to the next one kept.
fn regions(gpa: std.mem.Allocator, sidecar: std.json.Value, top_level: bool) ![]Region {
    var list: std.ArrayList(Region) = .empty;
    errdefer list.deinit(gpa);
    const passes = sidecar.object.get("passes") orelse return list.toOwnedSlice(gpa);
    for (passes.array.items) |pass| {
        const id = pass.object.get("pass") orelse continue;
        if (id != .integer or id.integer != image.decoder_pass) continue;
        const labels = pass.object.get("labels") orelse continue;
        var it = labels.object.iterator();
        while (it.next()) |e| {
            if (top_level and std.mem.startsWith(u8, e.key_ptr.*, "__")) continue;
            if (e.value_ptr.* != .integer) continue;
            try list.append(gpa, .{ .name = e.key_ptr.*, .q = @intCast(e.value_ptr.integer), .end = 0 });
        }
    }
    const Ctx = struct {
        fn lt(_: void, a: Region, b: Region) bool {
            return a.q < b.q;
        }
    };
    std.mem.sort(Region, list.items, {}, Ctx.lt);
    for (list.items, 0..) |*r, k| r.end = if (k + 1 < list.items.len) list.items[k + 1].q else std.math.maxInt(u32);
    return list.toOwnedSlice(gpa);
}

fn writeRegions(gpa: std.mem.Allocator, w: *std.Io.Writer, title: []const u8, rs: []Region, counts: []const u64, total: u64, n_top: usize) !void {
    if (rs.len == 0) return;
    for (counts, 0..) |c, q| if (c != 0) {
        // the last region starting at or before q
        var lo: usize = 0;
        var hi: usize = rs.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (rs[mid].q <= q) lo = mid + 1 else hi = mid;
        }
        if (lo > 0) rs[lo - 1].count += c;
    };
    const Ctx = struct {
        fn more(_: void, a: Region, b: Region) bool {
            return a.count > b.count;
        }
    };
    const sorted = try gpa.dupe(Region, rs);
    defer gpa.free(sorted);
    std.mem.sort(Region, sorted, {}, Ctx.more);
    try w.print("{s}:\n", .{title});
    for (sorted[0..@min(n_top, sorted.len)]) |r| {
        if (r.count == 0) break;
        const end = @min(r.end, @as(u32, @intCast(counts.len)));
        try w.print("  {d:>13} {d:>5.1}%  q {d}..{d}  {s}\n", .{ r.count, pct(r.count, total), r.q, end - 1, r.name });
    }
}

const Site = struct { text: []const u8 = "", file: []const u8 = "", line: i64 = 0, macro: []const u8 = "" };

fn siteMap(gpa: std.mem.Allocator, sidecar: ?std.json.Value) !std.AutoHashMapUnmanaged(u32, Site) {
    var m: std.AutoHashMapUnmanaged(u32, Site) = .empty;
    const sc = sidecar orelse return m;
    const passes = sc.object.get("passes") orelse return m;
    for (passes.array.items) |pass| {
        const id = pass.object.get("pass") orelse continue;
        if (id != .integer or id.integer != image.decoder_pass) continue;
        const bundles = pass.object.get("bundles") orelse continue;
        for (bundles.array.items) |b| {
            const q = b.object.get("q") orelse continue;
            var site: Site = .{};
            if (b.object.get("text")) |t| if (t == .string) {
                site.text = t.string;
            };
            if (b.object.get("file")) |t| if (t == .string) {
                site.file = t.string;
            };
            if (b.object.get("line")) |t| if (t == .integer) {
                site.line = t.integer;
            };
            if (b.object.get("macro")) |mc| if (mc == .object) if (mc.object.get("name")) |nm| if (nm == .string) {
                site.macro = nm.string;
            };
            try m.put(gpa, @intCast(q.integer), site);
        }
    }
    return m;
}

/// The hot list of a profiled run: totals, the worst packets, P memory use, bundles per
/// function (top-level labels) and per block (every label, loop heads included), then the
/// hottest bundles.  Labels and source lines come from the sidecar when given.
pub fn writeProfile(gpa: std.mem.Allocator, w: *std.Io.Writer, pf: *const Profile, img: *const image.Image, sidecar: ?std.json.Value, n_top: usize) !void {
    const prog = try gpa.alloc(u32, asm_mod.layout.lanes * asm_mod.layout.p_rows);
    defer gpa.free(prog);
    @memset(prog, 0);
    for (img.sections) |sec| if (sec.kind == .p and sec.pass == image.decoder_pass) image.placeRows(prog, sec);
    var total: u64 = 0;
    for (pf.counts) |c| total += c;
    const pk = pf.per_packet.items;
    var worst: usize = 0;
    var ran: u64 = 0;
    for (pk, 0..) |b, i| {
        if (b > pk[worst]) worst = i;
        if (b != 0) ran += 1;
    }
    try w.print("profile: {d} decoder bundles", .{total});
    if (pf.configure != 0) try w.print(" ({d} in the configure run)", .{pf.configure});
    try w.writeAll("\n");
    if (pk.len != 0) {
        try w.print("packets: {d} run, mean {d} bundles, worst packet {d} with {d}\n", .{ ran, (total - pf.configure) / @max(ran, 1), worst, pk[worst] });
        const idx = try gpa.alloc(usize, pk.len);
        defer gpa.free(idx);
        for (idx, 0..) |*x, i| x.* = i;
        const Ctx = struct {
            p: []const u64,
            fn more(c: @This(), a: usize, b: usize) bool {
                return c.p[a] > c.p[b];
            }
        };
        std.mem.sort(usize, idx, Ctx{ .p = pk }, Ctx.more);
        try w.writeAll("  heaviest:");
        for (idx[0..@min(5, idx.len)]) |i| try w.print(" {d} ({d})", .{ i, pk[i] });
        try w.writeAll("\n");
    }
    const use = syllablesUsed(img);
    const cap = asm_mod.layout.lanes * asm_mod.layout.p_rows;
    try w.print("P memory: {d} of {d} syllables ({d:.1}%), rows up to 0x{x}\n", .{ use.used, cap, pct(use.used, cap), use.top_row });

    if (sidecar) |sc| {
        const funcs = try regions(gpa, sc, true);
        defer gpa.free(funcs);
        try writeRegions(gpa, w, "by function", funcs, pf.counts, total, n_top);
        const blocks = try regions(gpa, sc, false);
        defer gpa.free(blocks);
        try writeRegions(gpa, w, "by block", blocks, pf.counts, total, n_top);
    }

    var sites = try siteMap(gpa, sidecar);
    defer sites.deinit(gpa);
    var idx: std.ArrayList(usize) = .empty;
    defer idx.deinit(gpa);
    for (pf.counts, 0..) |c, q| if (c != 0) try idx.append(gpa, q);
    const Ctx = struct {
        p: []const u64,
        fn more(c: @This(), a: usize, b: usize) bool {
            return c.p[a] > c.p[b];
        }
    };
    std.mem.sort(usize, idx.items, Ctx{ .p = pf.counts }, Ctx.more);
    try w.writeAll("by bundle:\n");
    for (idx.items[0..@min(n_top, idx.items.len)]) |q| {
        try w.print("  {d:>13} {d:>5.1}%  q {d:<5} ", .{ pf.counts[q], pct(pf.counts[q], total), q });
        if (sites.get(@intCast(q))) |st| {
            try w.print("{s}:{d}  {s}", .{ std.fs.path.basename(st.file), st.line, st.text });
            if (st.macro.len != 0) try w.print("  [{s}]", .{st.macro});
        } else {
            var buf: [disasm.LINE_MAX]u8 = undefined;
            const len = @min(emu.bundleLen(prog[q]) orelse 1, prog.len - q);
            const n = disasm.disasmBundle(&buf, prog[q..][0..len]) catch 0;
            try w.writeAll(if (n == 0) "?" else buf[0..n]);
        }
        try w.writeAll("\n");
    }
}

/// The slot-fill report: every finding of a probed run, ranked by bundle runs saved, the ones
/// a measured idiom covers first, then neighbours that are independent but need a template,
/// then neighbours a dependence keeps apart, and the blocks they fall in.
pub fn writeSlots(gpa: std.mem.Allocator, w: *std.Io.Writer, an: *const slots.Analyzer, img: *const image.Image, sidecar: ?std.json.Value, n_packets: usize, n_top: usize) !void {
    const prog = try gpa.alloc(u32, asm_mod.layout.lanes * asm_mod.layout.p_rows);
    defer gpa.free(prog);
    @memset(prog, 0);
    for (img.sections) |sec| if (sec.kind == .p and sec.pass == image.decoder_pass) image.placeRows(prog, sec);
    if (an.failed) |e| try w.print("slots: probing stopped early ({s}); findings cover what ran before\n", .{@errorName(e)});
    const fs = try an.findings(gpa, prog);
    defer gpa.free(fs);
    var sites = try siteMap(gpa, sidecar);
    defer sites.deinit(gpa);
    const blocks: []Region = if (sidecar) |sc| try regions(gpa, sc, false) else &.{};
    defer gpa.free(blocks);

    var total: u64 = 0;
    for (an.counts) |c| total += c;
    var probed: usize = 0;
    for (an.counts) |c| probed += @intFromBool(c != 0);
    try w.print("slots: {d} bundle runs over {d} q, each probed on its first {d} runs\n", .{ total, probed, an.max_probes });

    const rep: SlotReport = .{ .gpa = gpa, .w = w, .an = an, .prog = prog, .sites = &sites, .blocks = blocks, .n_packets = n_packets, .n_top = n_top };
    try rep.bySaving(fs, total);
    try rep.freeThirdSlots();
    try rep.staleMultiplies();
    try rep.latchStores();
    if (blocks.len == 0) return;

    try rep.byBlock(fs);
}

/// The parts of the slot-fill report, over one run's counts.
const SlotReport = struct {
    gpa: std.mem.Allocator,
    w: *std.Io.Writer,
    an: *const slots.Analyzer,
    prog: []const u32,
    sites: *const std.AutoHashMapUnmanaged(u32, Site),
    blocks: []const Region,
    n_packets: usize,
    n_top: usize,

    fn bySaving(rep: SlotReport, fs: []const slots.Finding, total: u64) !void {
        const Section = struct { title: []const u8, pick: *const fn (slots.Finding) bool };
        const sections = [_]Section{
            .{ .title = "saved by a measured rule (nop drop, slot fill, side-write step, third slot)", .pick = struct {
                fn f(x: slots.Finding) bool {
                    return x.block == null and x.measured();
                }
            }.f },
            .{ .title = "independent neighbours (no measured template holds both)", .pick = struct {
                fn f(x: slots.Finding) bool {
                    return x.block == null and !x.measured();
                }
            }.f },
            .{ .title = "kept apart (ranked by the later bundle's runs)", .pick = struct {
                fn f(x: slots.Finding) bool {
                    return x.block != null;
                }
            }.f },
        };
        for (sections, 0..) |sec, si| {
            var sum: u64 = 0;
            for (fs) |f| if (sec.pick(f)) {
                sum += if (si == 2) rep.an.counts[f.q] else f.saved;
            };
            try rep.w.print("{s}: {d} runs ({d:.1}%, {d} per packet)\n", .{ sec.title, sum, pct(sum, total), sum / @max(rep.n_packets, 1) });
            var shown: usize = 0;
            const order = try rep.gpa.dupe(slots.Finding, fs);
            defer rep.gpa.free(order);
            if (si == 2) {
                const C = struct {
                    c: []const u64,
                    fn more(c: @This(), a: slots.Finding, b: slots.Finding) bool {
                        return c.c[a.q] > c.c[b.q];
                    }
                };
                std.mem.sort(slots.Finding, order, C{ .c = rep.an.counts }, C.more);
            }
            for (order) |f| {
                if (shown >= rep.n_top) break;
                if (!sec.pick(f)) continue;
                shown += 1;
                try writeFinding(rep.w, rep.an, f, rep.prog, rep.sites, rep.blocks, if (si == 2) rep.an.counts[f.q] else f.saved);
            }
        }
    }

    /// Third slots that run empty: an independent alu scheduled next to one rides for free
    /// (fact 1165).
    fn freeThirdSlots(rep: SlotReport) !void {
        var free: std.ArrayList(usize) = .empty;
        defer free.deinit(rep.gpa);
        var sum: u64 = 0;
        for (rep.an.counts, 0..) |c, q| if (c != 0 and slots.freeX3(rep.prog, q)) {
            try free.append(rep.gpa, q);
            sum += c;
        };
        const C = struct {
            c: []const u64,
            fn more(c: @This(), a: usize, b: usize) bool {
                return c.c[a] > c.c[b];
            }
        };
        std.mem.sort(usize, free.items, C{ .c = rep.an.counts }, C.more);
        try rep.w.print("free third slots (x02 runs with nothing in x3): {d} runs ({d} per packet)\n", .{ sum, sum / @max(rep.n_packets, 1) });
        for (free.items[0..@min(rep.n_top, free.items.len)]) |q| {
            try rep.w.print("  {d:>11}  ", .{rep.an.counts[q]});
            try writeWhere(rep.w, q, rep.prog, rep.sites, rep.blocks);
            try rep.w.writeAll("\n");
        }
    }

    /// Bundles whose multiply reads a register their own X read writes: silicon multiplies
    /// the old value (fact 1167), so code that wanted the loaded one is wrong.
    fn staleMultiplies(rep: SlotReport) !void {
        var n: usize = 0;
        for (rep.an.counts, 0..) |c, q| if (c != 0 and slots.mpyReadsLoad(rep.prog, q) != null) {
            if (n == 0) try rep.w.writeAll("multiply reads the register its own X read loads (gets the old value, fact 1167):\n");
            n += 1;
            try rep.w.print("  {d:>11}  s{d}  ", .{ c, slots.mpyReadsLoad(rep.prog, q).? });
            try writeWhere(rep.w, q, rep.prog, rep.sites, rep.blocks);
            try rep.w.writeAll("\n");
        };
        if (n == 0) try rep.w.writeAll("multiply reads the register its own X read loads (fact 1167): none run\n");
    }

    /// Stores from s0: they write the last X word read << 8, not 0 (709, 1175, 2106).
    fn latchStores(rep: SlotReport) !void {
        try rep.storesOfS0("x02 X stores from s0", slots.x02StoresS0);
        try rep.storesOfS0("Y stores from s0", slots.yStoresS0);
    }

    fn storesOfS0(rep: SlotReport, title: []const u8, is: *const fn ([]const u32, usize) bool) !void {
        var n: usize = 0;
        for (rep.an.counts, 0..) |c, q| if (c != 0 and is(rep.prog, q)) {
            if (n == 0) try rep.w.print("{s} (they store the last X word read << 8, facts 709, 1175 and 2106):\n", .{title});
            n += 1;
            try rep.w.print("  {d:>11}  ", .{c});
            try writeWhere(rep.w, q, rep.prog, rep.sites, rep.blocks);
            try rep.w.writeAll("\n");
        };
        if (n == 0) try rep.w.print("{s}: none run\n", .{title});
    }

    /// Per block: runs, empty bundles run (slots included), and what each section would save.
    fn byBlock(rep: SlotReport, fs: []const slots.Finding) !void {
        const Row = struct { r: Region, empty: u64 = 0, measured: u64 = 0, pairs: u64 = 0 };
        const rows = try rep.gpa.alloc(Row, rep.blocks.len);
        defer rep.gpa.free(rows);
        for (rows, rep.blocks) |*r, b| r.* = .{ .r = b };
        for (rep.an.counts, 0..) |c, q| if (c != 0) {
            const i = blockOf(rep.blocks, q) orelse continue;
            rows[i].r.count += c;
            if (slots.isNop(rep.prog[q])) rows[i].empty += c;
        };
        for (fs) |f| {
            const i = blockOf(rep.blocks, f.q) orelse continue;
            if (f.measured()) rows[i].measured += f.saved else rows[i].pairs += f.saved;
        }
        const C = struct {
            fn more(_: void, a: Row, b: Row) bool {
                return a.measured + a.pairs > b.measured + b.pairs;
            }
        };
        std.mem.sort(Row, rows, {}, C.more);
        try rep.w.writeAll("by block (runs, nops run, saved by rule, saved by pairing):\n");
        for (rows[0..@min(rep.n_top, rows.len)]) |r| {
            if (r.measured + r.pairs == 0) break;
            try rep.w.print("  {d:>11} {d:>9} {d:>9} {d:>9}  q {d}  {s}\n", .{ r.r.count, r.empty, r.measured, r.pairs, r.r.q, r.r.name });
        }
    }
};

fn blockOf(blocks: []const Region, q: usize) ?usize {
    var lo: usize = 0;
    var hi: usize = blocks.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (blocks[mid].q <= q) lo = mid + 1 else hi = mid;
    }
    return if (lo > 0) lo - 1 else null;
}

fn writeWhere(w: *std.Io.Writer, q: usize, prog: []const u32, sites: *const std.AutoHashMapUnmanaged(u32, Site), blocks: []const Region) !void {
    try w.print("q {d} (0x{x})", .{ q, q });
    if (blockOf(blocks, q)) |i| try w.print(" {s}+{d}", .{ blocks[i].name, q - blocks[i].q });
    // The instruction alone: a label in front and a comment after are left out.
    if (sites.get(@intCast(q))) |st| {
        var t = st.text;
        if (std.mem.indexOfScalar(u8, t, ';')) |k| t = t[0..k];
        if (std.mem.indexOfScalar(u8, t, ':')) |k| {
            if (std.mem.indexOfAny(u8, t[0..k], " ,#") == null) t = t[k + 1 ..];
        }
        try w.print("  {s}", .{std.mem.trim(u8, t, " \t")});
    } else {
        var buf: [disasm.LINE_MAX]u8 = undefined;
        const len = @min(emu.bundleLen(prog[q]) orelse 1, prog.len - q);
        const n = disasm.disasmBundle(&buf, prog[q..][0..len]) catch 0;
        try w.print("  {s}", .{if (n == 0) "?" else buf[0..n]});
    }
}

fn writeFinding(w: *std.Io.Writer, an: *const slots.Analyzer, f: slots.Finding, prog: []const u32, sites: *const std.AutoHashMapUnmanaged(u32, Site), blocks: []const Region, runs: u64) !void {
    var rb: [8]u8 = undefined;
    try w.print("  {d:>11}  {s:<4}  ", .{ runs, @tagName(f.kind) });
    try writeWhere(w, f.q, prog, sites, blocks);
    try w.writeAll("\n                     ");
    switch (f.kind) {
        .nop => try w.writeAll(if (f.block == null) "drop: no delay slot needs it" else "not a delay slot"),
        .slot => try w.writeAll("empty delay slot; fill with "),
        .step => try w.print("step of {s} as the side write of ", .{slots.regName(&rb, f.reg)}),
        .pair => try w.writeAll("joins "),
        .x3 => try w.writeAll("goes into the free third slot with "),
    }
    if (f.kind != .nop) if (f.other) |o| try writeWhere(w, o, prog, sites, blocks);
    if (f.block) |b| {
        var buf: [96]u8 = undefined;
        try w.print("\n                     blocked: {s}", .{slots.describeBlock(&buf, b)});
        if (b.at) |q| if (q != f.q and q != f.other) try w.print(" (q {d})", .{q});
    }
    try w.writeAll("\n");
    _ = an;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

fn imageOf(gpa: std.mem.Allocator, src: []const u8) !image.Image {
    var prog = switch (try asm_mod.assembleProgram(gpa, src, .{})) {
        .ok => |p| p,
        .err => return error.TestUnexpectedResult,
    };
    defer prog.deinit();
    const bytes = try image.write(gpa, &prog);
    defer gpa.free(bytes);
    return image.parse(gpa, bytes);
}

test "packets splits length-prefixed records and refuses a short one" {
    const gpa = testing.allocator;
    const bytes = [_]u8{ 2, 0, 0, 0, 0xAA, 0xBB, 0, 0, 0, 0, 1, 0, 0, 0, 0xCC };
    const p = try packets(gpa, &bytes);
    defer gpa.free(p);
    try testing.expectEqual(@as(usize, 3), p.len);
    try testing.expectEqualSlices(u8, &.{ 0xAA, 0xBB }, p[0]);
    try testing.expectEqual(@as(usize, 0), p[1].len);
    try testing.expectEqualSlices(u8, &.{0xCC}, p[2]);
    try testing.expectError(error.BadPacketFile, packets(gpa, &.{ 5, 0, 0, 0, 1 }));
}

test "play runs the init pass, then hands each packet's ring slot to the host" {
    const gpa = testing.allocator;
    // Init writes a one-slot ring header; the decoder fills one sample per packet into the
    // slot, marks it owned with length 1, raises the status bit and stops.
    var img = try imageOf(gpa,
        \\.pass init
        \\        ldi s3, #1
        \\        lde e6, #1
        \\        x17.sty e6, #3, #0
        \\        ldi s3, #0x800
        \\        lde e6, #2
        \\        x17.sty e6, #3, #0
        \\        x17.halt
        \\.pass decoder
        \\        ldi s3, #0x1234
        \\        lde e6, #0x80
        \\        x17.sty e6, #3, #0
        \\        ldi s3, #1
        \\        lde e6, #5
        \\        x17.sty e6, #3, #0
        \\        lde e6, #6
        \\        x17.sty e6, #3, #0
        \\        lde e6, #0xFD94
        \\        x17.sty e6, #3, #0
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var r = try play(gpa, &img, &.{ "a", "b" }, .{});
    defer r.deinit(gpa);
    try testing.expectEqual(@as(?Trap, null), r.trap);
    try testing.expectEqual(@as(usize, 2), r.packets);
    // Both runs write the one slot; the host released it after the first.
    try testing.expectEqualSlices(i16, &.{ 0x1234, 0x1234 }, r.pcm);
}

test "play traps an unmodelled form with its pass, pc and syllables" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s3, #1
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    // Set w1[14], the multiply's pair, which is refused here (2191): the bundle sits at q257, its w1 at q258 = row 64
    // lane 1, the section's word 1.
    for (img.sections) |*sec| if (sec.kind == .p and sec.pass == image.decoder_pass) {
        @constCast(sec.words)[1] |= 1 << 14;
    };
    var r = try play(gpa, &img, &.{"x"}, .{});
    defer r.deinit(gpa);
    const t = r.trap orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(anyerror, error.UnknownForm), t.err);
    try testing.expectEqual(@as(?usize, 0), t.packet);
    try testing.expectEqual(decode_entry + 1, t.pc);
    try testing.expectEqual(@as(usize, 4), t.n_syllables);
    try testing.expectEqual(@as(u32, 0x00000019), t.syllables[0]);
}

test "play --trap-list skips refused bundles and counts them by shape" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        x19.ld s3, #4, e8, #2
        \\        ldi s3, #1
        \\        x17.halt
    );
    defer img.deinit(gpa);
    for (img.sections) |*sec| if (sec.kind == .p and sec.pass == image.decoder_pass) {
        @constCast(sec.words)[4] |= 1 << 14; // the x19.ld sits at q256; its w1 at q257 = row 65 lane 0
    };
    var tl: TrapList = .{ .gpa = gpa };
    defer tl.deinit();
    var r = try play(gpa, &img, &.{ "a", "b", "c" }, .{ .trap_list = &tl });
    defer r.deinit(gpa);
    try testing.expectEqual(@as(?Trap, null), r.trap);
    try testing.expectEqual(@as(usize, 3), r.packets);
    const ranked = try tl.ranked(gpa);
    defer gpa.free(ranked);
    try testing.expectEqual(@as(usize, 1), ranked.len);
    try testing.expectEqual(@as(u64, 3), ranked[0].hits);
    try testing.expectEqual(decode_entry, ranked[0].first_pc);
    try testing.expectEqual(@as(u32, 0x00000019), ranked[0].syllables[0]);
}

test "play --profile counts decoder bundles by q, packet, function and block" {
    const gpa = testing.allocator;
    var asm_prog = switch (try asm_mod.assembleProgram(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\main:   ldi s3, #3
        \\__loop: ldi s4, #1
        \\        lde e6, #0x80
        \\        x17.halt
    , .{})) {
        .ok => |p| p,
        .err => return error.TestUnexpectedResult,
    };
    defer asm_prog.deinit();
    const bytes = try image.write(gpa, &asm_prog);
    defer gpa.free(bytes);
    var img = try image.parse(gpa, bytes);
    defer img.deinit(gpa);
    const side = try image.debugJson(gpa, &asm_prog);
    defer gpa.free(side);
    var sc = try std.json.parseFromSlice(std.json.Value, gpa, side, .{});
    defer sc.deinit();

    var pf: Profile = .{ .gpa = gpa };
    defer pf.deinit();
    var r = try play(gpa, &img, &.{ "a", "b" }, .{ .profile = &pf });
    defer r.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), pf.per_packet.items.len);
    var total: u64 = 0;
    for (pf.counts) |c| total += c;
    try testing.expect(total > 0 and total < r.bundles); // the init pass is not counted
    try testing.expectEqual(total, pf.per_packet.items[0] + pf.per_packet.items[1]);

    var aw: std.Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try writeProfile(gpa, &aw.writer, &pf, &img, sc.value, 4);
    const txt = aw.written();
    try testing.expect(std.mem.indexOf(u8, txt, "by function:") != null);
    try testing.expect(std.mem.indexOf(u8, txt, "main") != null);
    try testing.expect(std.mem.indexOf(u8, txt, "__loop") != null);
    try testing.expect(std.mem.indexOf(u8, txt, "P memory:") != null);
}

test "play --trace prints the first N bundles with their changes, reads and writes" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x40
        \\        x19.ld s3, #4, e8, #2
        \\        lde e6, #0x80
        \\        x17.sty e6, #3, #0
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 7 };
    defer tr.deinit();
    var r = try play(gpa, &img, &.{"a"}, .{ .y_writes = &.{.{ .addr = 0x40, .value = 0x1234 }}, .tracer = &tr });
    defer r.deinit(gpa);
    const text = out.written();
    // Three init bundles (the halt and its two-bundle shadow), then four of the decoder.
    try testing.expectEqual(@as(usize, 7), std.mem.count(u8, text, " q 0x"));
    try testing.expect(std.mem.indexOf(u8, text, "pkt 0 q 0x101: 00000019") != null);
    try testing.expect(std.mem.indexOf(u8, text, "s3 0x0->0x1234 e8 0x40->0x41 rY[0x40]=0x1234\n") != null);
    try testing.expect(std.mem.indexOf(u8, text, "wY[0x80]=0x1234\n") != null);
    try testing.expect(std.mem.indexOf(u8, text, "q 0x109") == null);
}

test "play --trace-from skips the init passes and earlier packets" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e6, #0x80
        \\        x17.sty e6, #3, #0
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 2, .from = 1 };
    defer tr.deinit();
    var r = try play(gpa, &img, &.{ "a", "b" }, .{ .tracer = &tr });
    defer r.deinit(gpa);
    const text = out.written();
    try testing.expect(std.mem.indexOf(u8, text, "pass ") == null);
    try testing.expect(std.mem.indexOf(u8, text, "pkt 0") == null);
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, text, "pkt 1 q 0x"));
    // s3 is 0 and Y 0x80 already holds 0 from packet 0: the store changes nothing.
    try testing.expect(std.mem.indexOf(u8, text, "wY[") == null);
}

fn poisonTrace(gpa: std.mem.Allocator, seed: ?u64) ![]u8 {
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x40
        \\        x19.ld s3, #4, e8, #2
        \\        lde e6, #0x80
        \\        x17.sty e6, #3, #0
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 7 };
    var r = try play(gpa, &img, &.{"a"}, .{ .tracer = &tr, .poison = seed });
    defer r.deinit(gpa);
    return out.toOwnedSlice();
}

test "play --poison starts from junk registers and reads unstored Y as junk, fixed per seed" {
    const gpa = testing.allocator;
    const clean = try poisonTrace(gpa, null);
    defer gpa.free(clean);
    const a = try poisonTrace(gpa, 1);
    defer gpa.free(a);
    const b = try poisonTrace(gpa, 1);
    defer gpa.free(b);
    const c = try poisonTrace(gpa, 2);
    defer gpa.free(c);
    // Clean: the unstored Y 0x40 reads 0, and 0 is what lands at Y 0x80.
    try testing.expect(std.mem.indexOf(u8, clean, "wY[0x80]=0x0\n") != null);
    // Poisoned: e8 starts as junk, the read still shows unset, and junk lands at Y 0x80.
    try testing.expect(std.mem.indexOf(u8, a, "e8 0x0->") == null);
    try testing.expect(std.mem.indexOf(u8, a, "rY[0x40]=unset") != null);
    try testing.expect(std.mem.indexOf(u8, a, "wY[0x80]=0x0\n") == null);
    try testing.expect(std.mem.indexOf(u8, a, "wY[0x80]=0x") != null);
    try testing.expectEqualStrings(a, b);
    try testing.expect(!std.mem.eql(u8, a, c));
}

test "play --chain reruns the init passes and packets on the state the last track left" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x40
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 100 };
    var unset: emu.UnsetReads = .{};
    var r = try play(gpa, &img, &.{"a"}, .{ .tracer = &tr, .chain = 2, .unset = &unset });
    defer r.deinit(gpa);
    try testing.expectEqual(@as(?Trap, null), r.trap);
    try testing.expectEqual(@as(usize, 2), r.packets);
    const text = out.written();
    // Track 0 starts from e8 = 0; track 1 starts from the 0x41 track 0 left.
    try testing.expect(std.mem.indexOf(u8, text, "e8 0x0->0x40") != null);
    try testing.expect(std.mem.indexOf(u8, text, "e8 0x41->0x40") != null);
    // Y 0x40 is never stored: both tracks read it unset.
    try testing.expectEqual(@as(u64, 2), unset.y);
    try testing.expectEqual(@as(?u32, 0x40), unset.first_y);
}

test "an x17i's .mode sets the Y map play runs with (960)" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.mode 3
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x2DA3
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    try testing.expectEqual(@as(?u8, 3), img.mode());
    // The host's Y write lands, but the DSP's read of Y:0x2DA3 is outside mode 3's map.
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 10 };
    var r = try play(gpa, &img, &.{"a"}, .{ .y_writes = &.{.{ .addr = 0x2DA3, .value = 0x1234 }}, .tracer = &tr });
    defer r.deinit(gpa);
    try testing.expect(std.mem.indexOf(u8, out.written(), "rY[0x2da3]=0x0") != null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "s3 ") == null);
}

test "an x17i's .map lines carry its table, and play runs under it (1188, 1190)" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.map x address=0000-1fff base=0x10000
        \\.map x address=2000-247f base=0x1d000
        \\.map y address=0000-25ff
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x25FF
        \\        x19.ld s3, #4, e8, #2
        \\        lde e8, #0x2600
        \\        x19.ld s4, #4, e8, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    try testing.expect(img.hasMap());
    try testing.expectEqual(@as(?u8, null), img.mode());
    const t = img.table().?;
    try testing.expectEqual(@as(u32, 0x85409040), t[3]);
    try testing.expectEqual(@as(u32, 0xC6009600), t[10]);
    // The host writes both; the DSP sees Y:0x25FF and reads Y:0x2600, past the map, as 0.
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 10 };
    var r = try play(gpa, &img, &.{"a"}, .{ .y_writes = &.{ .{ .addr = 0x25FF, .value = 0x1234 }, .{ .addr = 0x2600, .value = 0x5678 } }, .tracer = &tr });
    defer r.deinit(gpa);
    try testing.expect(std.mem.indexOf(u8, out.written(), "rY[0x25ff]=0x1234") != null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "rY[0x2600]=0x0") != null);
}

test "an x17i's .map p lines carry P windows: play fetches through them, and an entry outside warns (1195)" {
    const gpa = testing.allocator;
    const body =
        \\.map y address=0000-25ff
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x25FF
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    ;
    var img = try imageOf(gpa, ".map p address=0000-01ff\n" ++ body);
    defer img.deinit(gpa);
    const t = img.table().?;
    try testing.expectEqual(@as(u32, 0x80000600), t[0]); // blocks 0..3, base 0
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 10 };
    var r = try play(gpa, &img, &.{"a"}, .{ .y_writes = &.{.{ .addr = 0x25FF, .value = 0x1234 }}, .tracer = &tr });
    defer r.deinit(gpa);
    try testing.expect(std.mem.indexOf(u8, out.written(), "rY[0x25ff]=0x1234") != null);
    // A window over the decoder alone leaves the init pass's q0 unfetchable.
    var prog = switch (try asm_mod.assembleProgram(gpa, ".map p address=0100-017f\n" ++ body, .{})) {
        .ok => |p| p,
        .err => return error.TestUnexpectedResult,
    };
    defer prog.deinit();
    try testing.expectEqual(@as(usize, 1), prog.map_warnings.len);
    try testing.expectEqualStrings("the init pass's entry q0x0 lies in no P window: its arm fetches nothing defined", prog.map_warnings[0].msg);
}

test "a pass past row 0xFFF loads into X and Y's SRAM and runs there; zeros past it run away (1184, 1195)" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.map y address=0000-25ff
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        jmp #1, #0, far
        \\        ldi s4, #1
        \\        ldi s4, #1
        \\.org 0x1400
        \\far:    lde e8, #0x25FF
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    try testing.expectEqual(@as(usize, 0x8000), img.pLen());
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 10 };
    var r = try play(gpa, &img, &.{"a"}, .{ .y_writes = &.{.{ .addr = 0x25FF, .value = 0x1234 }}, .tracer = &tr });
    defer r.deinit(gpa);
    try testing.expect(std.mem.indexOf(u8, out.written(), "rY[0x25ff]=0x1234") != null);

    // Under the stock table an arm past q0x3FFF where nothing was written fetches zeros.
    var st: emu.State = .{ .map = asm_mod.memmap.presetTable(0).? };
    defer st.deinit(gpa);
    var prog: [0x4000]u32 = @splat(0x40000005);
    try testing.expectError(emu.RunError.RunawayProgram, emu.runFrom(gpa, &st, &prog, 0x4800, 100));
}

test ".org ROW, skip leaves rows unloaded: host Y staged under them survives the pass's load (1195)" {
    const gpa = testing.allocator;
    // Y:0x100 is SRAM 0x18200: lane 2, row 0x1080, inside the gap.  The far code at row 0x1E80
    // jumps there from q256 and reads it.
    const head =
        \\.map y address=0000-1bff
        \\.pass init
        \\.ydata 0x100, 0x1234
        \\        x17.halt
        \\.pass decoder
        \\        jmp #1, #0, far
        \\        ldi s4, #1
        \\        ldi s4, #1
        \\
    ;
    const tail =
        \\
        \\far:    lde e8, #0x100
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    ;
    for ([_]struct { org: []const u8, want: []const u8, sections: usize }{
        .{ .org = ".org 0x1E80, skip", .want = "rY[0x100]=0x1234", .sections = 2 },
        .{ .org = ".org 0x1E80", .want = "rY[0x100]=0x0", .sections = 1 },
    }) |c| {
        const src = try std.mem.concat(gpa, u8, &.{ head, c.org, tail });
        defer gpa.free(src);
        var img = try imageOf(gpa, src);
        defer img.deinit(gpa);
        var n: usize = 0;
        for (img.sections) |sec| if (sec.kind == .p and sec.pass == image.decoder_pass) {
            n += 1;
            try testing.expect(sec.addr + sec.count <= 0x1080 or sec.addr > 0x1080 or c.sections == 1);
        };
        try testing.expectEqual(c.sections, n);
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 10 };
        var r = try play(gpa, &img, &.{"a"}, .{ .tracer = &tr });
        defer r.deinit(gpa);
        try testing.expect(std.mem.indexOf(u8, out.written(), c.want) != null);
    }
}

test "play --stop-at stops before the first decoder bundle at q and dumps the state" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x40
        \\        x19.ld s3, #4, e8, #2
        \\        lde e6, #0x80
        \\        x17.sty e6, #3, #0
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    // q 0x105 is the lde e6 after the 4-syllable x19.ld: the store after it has not run.
    var r = try play(gpa, &img, &.{"a"}, .{ .y_writes = &.{.{ .addr = 0x40, .value = 0x1234 }}, .stop_at = decode_entry + 5, .dump = &out.writer });
    defer r.deinit(gpa);
    const t = r.trap orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(anyerror, error.Breakpoint), t.err);
    try testing.expectEqual(decode_entry + 5, t.pc);
    const text = out.written();
    try testing.expect(std.mem.startsWith(u8, text, "{\"stop\":\"Breakpoint\",\"pass\":255,\"packet\":0,\"q\":261,"));
    try testing.expect(std.mem.indexOf(u8, text, "\"s\":[0,0,0,4660,") != null);
    try testing.expect(std.mem.indexOf(u8, text, "\"128\":") == null);
}

test "play --stop-skip stops on a later arrival at the q" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s1, #1
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var r = try play(gpa, &img, &.{ "a", "b", "c" }, .{ .stop_at = decode_entry, .stop_skip = 2 });
    defer r.deinit(gpa);
    const t = r.trap orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(anyerror, error.Breakpoint), t.err);
    try testing.expectEqual(@as(?usize, 2), t.packet);
}

test "play's configure arm runs once before packet 1, which only queues (945)" {
    const gpa = testing.allocator;
    // The decoder is one bundle, its halt and the halt's two trailing bundles: four a run.
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s3, #1
        \\        x17.halt
    );
    defer img.deinit(gpa);
    for ([_]struct { arm: bool, n: usize, runs: usize }{
        .{ .arm = false, .n = 0, .runs = 0 },
        .{ .arm = true, .n = 0, .runs = 1 }, // configure's run, no packet
        .{ .arm = true, .n = 1, .runs = 1 }, // packet 1 only queues (the run halted)
        .{ .arm = true, .n = 3, .runs = 3 },
        .{ .arm = false, .n = 3, .runs = 3 },
    }) |c| {
        const pk = [_][]const u8{ "a", "b", "c" };
        var none = try play(gpa, &img, pk[0..0], .{});
        defer none.deinit(gpa);
        var r = try play(gpa, &img, pk[0..c.n], .{ .configure_arm = c.arm });
        defer r.deinit(gpa);
        try testing.expectEqual(c.n, r.packets);
        try testing.expectEqual(none.bundles + 4 * c.runs, r.bundles);
    }
}

test "play's configure run parked on the stream resumes with packet 1 (947)" {
    const gpa = testing.allocator;
    // The decoder reads 12 stream bits, so with nothing queued the configure run parks.
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s12, #1
        \\        ldi s14, #4
        \\        ld0e.sen #0, #0
        \\        x16.getb #7, #11
        \\        x17.halt
    );
    defer img.deinit(gpa);
    const pk = [_][]const u8{&.{ 0xDE, 0xAD }};
    var parked = try play(gpa, &img, pk[0..0], .{ .configure_arm = true });
    defer parked.deinit(gpa);
    var r = try play(gpa, &img, &pk, .{ .configure_arm = true });
    defer r.deinit(gpa);
    // Configure parks (one wait); packet 1 alone resumes it and the run goes on to its halt.
    try testing.expectEqual(@as(usize, 1), parked.waits);
    try testing.expect(r.bundles > parked.bundles);
    try testing.expect(r.trap == null);
}

test "play --len-y writes each packet's length before its run; --dump-after-packet stops after it" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var r = try play(gpa, &img, &.{ "a", "bcd", "ef" }, .{ .len_y = 0x40, .len_y_bits = 0x41, .dump_after_packet = 1, .dump = &out.writer });
    defer r.deinit(gpa);
    try testing.expect(r.dumped and r.trap == null);
    try testing.expectEqual(@as(usize, 2), r.packets);
    const text = out.written();
    try testing.expect(std.mem.startsWith(u8, text, "{\"stop\":\"PacketEnd\",\"pass\":255,\"packet\":1,"));
    try testing.expect(std.mem.indexOf(u8, text, "\"64\":3,\"65\":24") != null);
    try testing.expect(!starved(&r));
}

test "a run where every packet waits on the stream and nothing comes out is starved" {
    const gpa = testing.allocator;
    // 12 stream bits wanted; empty packets never bring them.
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s12, #1
        \\        ldi s14, #4
        \\        ld0e.sen #0, #0
        \\        x16.getb #7, #11
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var r = try play(gpa, &img, &.{ "", "" }, .{});
    defer r.deinit(gpa);
    try testing.expect(starved(&r));
    try testing.expectEqual(@as(usize, 0), r.first_wait.?.packet);
    var fed = try play(gpa, &img, &.{ "\xDE\xAD", "\xDE\xAD" }, .{});
    defer fed.deinit(gpa);
    try testing.expect(!starved(&fed));
}

test "a decoder based at row 6 loads over the init stub and play arms it at q24 (770)" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        ldi s1, #1
        \\        x17.halt
        \\.pass decoder, 6
        \\        ldi s2, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    try testing.expectEqual(@as(usize, 24), img.decoderEntry());
    var r = try play(gpa, &img, &.{"a"}, .{ .stop_at = 24 });
    defer r.deinit(gpa);
    const t = r.trap orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(anyerror, error.Breakpoint), t.err);
    try testing.expectEqual(@as(?usize, 0), t.packet);
    var full = try play(gpa, &img, &.{ "a", "b" }, .{});
    defer full.deinit(gpa);
    try testing.expect(full.trap == null);
    try testing.expectEqual(@as(usize, 2), full.packets);
}

test "play's leftover words sit under the image: its data and loads replace them, the rest read through" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\.ydata 0x41, 0x3333
        \\        lde e8, #0x40
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    const left = [_]host_mod.Param{ .{ .addr = 0x40, .value = 0x1111 }, .{ .addr = 0x41, .value = 0x2222 } };
    var r = try play(gpa, &img, &.{"a"}, .{ .leftover_y = &left, .stop_at = decode_entry + 5, .dump = &out.writer });
    defer r.deinit(gpa);
    const text = out.written();
    try testing.expect(std.mem.indexOf(u8, text, "\"s\":[0,0,0,4369,") != null);
    try testing.expect(std.mem.indexOf(u8, text, "\"65\":13107") != null);
}

test "play --poison-mem reads unstored X / Y as junk and leaves the registers clean" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        lde e8, #0x40
        \\        x19.ld s3, #4, e8, #2
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var r = try play(gpa, &img, &.{"a"}, .{ .poison_mem = 7, .stop_at = decode_entry + 5, .dump = &out.writer });
    defer r.deinit(gpa);
    const text = out.written();
    try testing.expect(std.mem.indexOf(u8, text, "\"s\":[0,0,0,0,") == null);
    // e0 shows the idle counter of x19.ld (2171).
    try testing.expect(std.mem.indexOf(u8, text, "\"e\":[65535,0,0,0,0,0,0,0,65,0,0,0,0,0,0,0],\"R\":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]") != null);
}

test "play --p-entry sets p1..p15 before the init passes" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var r = try play(gpa, &img, &.{"a"}, .{ .p_entry = 0xFFFC, .stop_at = decode_entry, .dump = &out.writer });
    defer r.deinit(gpa);
    try testing.expect(std.mem.indexOf(u8, out.written(), "\"p\":[1,0,1,1,1,1,1,1,1,1,1,1,1,1,1,1]") != null);
}

test "play's warm registers are in place at the decoder's entry" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    const regs = [_]RegSet{ .{ .bank = 's', .idx = 3, .value = 0x123 }, .{ .bank = 'e', .idx = 10, .value = 0x285A }, .{ .bank = 'p', .idx = 12, .value = 1 } };
    var r = try play(gpa, &img, &.{"a"}, .{ .warm_regs = &regs, .stop_at = decode_entry, .dump = &out.writer });
    defer r.deinit(gpa);
    try testing.expect(std.mem.indexOf(u8, out.written(), "\"s\":[0,0,0,291,") != null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "10330") != null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "\"p\":[1,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0]") != null);
}

test "mode 0's host view maps X cells, 16-bit Y and the 32-bit window" {
    const gpa = testing.allocator;
    const bytes = try gpa.alloc(u8, 0x10000);
    defer gpa.free(bytes);
    @memset(bytes, 0);
    std.mem.writeInt(u32, bytes[4 * 0x10 ..][0..4], 0xAB123456, .little);
    std.mem.writeInt(u16, bytes[0x8000 + 2 * 0x1E12 ..][0..2], 0x7FFF, .little);
    std.mem.writeInt(u32, bytes[0xDD00 + 4 * 0x3F ..][0..4], 0xB5000CFF, .little);
    var ys: std.ArrayList(host_mod.Param) = .empty;
    defer ys.deinit(gpa);
    var xs: std.ArrayList(host_mod.Param) = .empty;
    defer xs.deinit(gpa);
    try mode0HostWrites(gpa, bytes, &ys, &xs);
    try testing.expectEqual(@as(u32, 0x123456), xs.items[0x10].value);
    try testing.expectEqual(@as(u32, 0x7FFF), ys.items[0x1E12].value);
    try testing.expectEqual(@as(u32, 0x2EBF), ys.items[0x2E80 + 0x3F].addr);
    try testing.expectEqual(@as(u32, 0x000CFF), ys.items[0x2E80 + 0x3F].value);
}

test "play -x writes X words before the first packet" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s1, #1
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var r = try play(gpa, &img, &.{"a"}, .{ .x_writes = &.{.{ .addr = 0x14A4, .value = 0xFFFFFFFF }}, .stop_at = decode_entry, .dump = &out.writer });
    defer r.deinit(gpa);
    try testing.expect(std.mem.indexOf(u8, out.written(), "\"5284\":16777215") != null);
}

test "play --trace prints the jump a bundle sets and the link a call opens" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        call sub
        \\        alu s0, s0, s0, #0
        \\        alu s0, s0, s0, #0
        \\        x17.halt
        \\        alu s0, s0, s0, #0
        \\        alu s0, s0, s0, #0
        \\sub:
        \\        x17.halt
    );
    defer img.deinit(gpa);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var tr: Tracer = .{ .gpa = gpa, .out = &out.writer, .left = 16 };
    defer tr.deinit();
    var r = try play(gpa, &img, &.{"a"}, .{ .tracer = &tr });
    defer r.deinit(gpa);
    const text = out.written();
    try testing.expect(std.mem.indexOf(u8, text, " jump->0x108") != null);
}

test "play --override-at sets registers and memory at a q's arrival" {
    const gpa = testing.allocator;
    var img = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s1, #1
        \\        x17.halt
    );
    defer img.deinit(gpa);
    const regs = [_]RegSet{.{ .bank = 's', .idx = 2, .value = 0x77 }};
    const xs = [_]host_mod.Param{.{ .addr = 0x10, .value = 0x123 }};
    var r = try play(gpa, &img, &.{ "a", "b" }, .{ .override_at = decode_entry, .override_skip = 1, .override_regs = &regs, .override_x = &xs, .stop_at = decode_entry, .stop_skip = 1 });
    defer r.deinit(gpa);
    const t = r.trap orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(?usize, 1), t.packet);
}

test "play --after runs over the P rows and registers another image left" {
    const gpa = testing.allocator;
    var first = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        ldi s9, #0x123
        \\        x17.halt
        \\.org 0x46
        \\        ldi s8, #0x55
    );
    defer first.deinit(gpa);
    var second = try imageOf(gpa,
        \\.pass init
        \\        x17.halt
        \\.pass decoder
        \\        x17.halt
    );
    defer second.deinit(gpa);
    const left = try gpa.create(emu.Leftover);
    defer gpa.destroy(left);
    var a = try play(gpa, &first, &.{"a"}, .{ .mode = 0, .leave = left });
    defer a.deinit(gpa);
    try testing.expectEqual(0x123, left.regs.s[9]);
    // Row 0x46 is past the second image: the first's word is still there when it ends.
    const at = asm_mod.memmap.pSramByte(asm_mod.layout.qOf(0x46, 0));
    const word = std.mem.readInt(u32, left.sram[at..][0..4], .little);
    try testing.expect(word != 0);
    const after = try gpa.create(emu.Leftover);
    defer gpa.destroy(after);
    var b = try play(gpa, &second, &.{"a"}, .{ .mode = 0, .after = left, .leave = after });
    defer b.deinit(gpa);
    try testing.expectEqual(0x123, after.regs.s[9]);
    try testing.expectEqual(word, std.mem.readInt(u32, after.sram[at..][0..4], .little));
}
