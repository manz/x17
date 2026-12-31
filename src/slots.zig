//! `x17 play --slots N`: where a run's bundles could pack tighter, ranked by bundles saved.
//!
//! A bundle costs one bundle time whatever its width (fact 379), so a run gets shorter only
//! when bundles go away: a padding nop dropped, a delay slot filled with a neighbour's work, a
//! pointer step carried as another bundle's side write, or two independent neighbours sharing
//! one bundle.  Which of these is safe depends on what each bundle reads and writes, and the
//! emulator is the only place that knows that for every form.  So the first runs of each q are
//! probed: the bundle runs again from the same state with every register in turn perturbed,
//! and an output that moves marks a read.  The probe undoes its X / Y stores and restores the
//! registers, so the run itself goes on unchanged.
//!
//! Rules the findings rest on:
//! - a bundle's slots read before any slot writes (fact 47, 491), so a later neighbour can join
//!   an earlier one only if it reads nothing the earlier one writes;
//! - results need no gap between bundles (facts 659, 660, 662, 666), so a nop that is not a
//!   delay slot does no work;
//! - every jump runs the next two bundles (facts 83, 94), of any class (fact 661);
//! - stores, x17 loads, x03 and x02 step a pointer as a side write (facts 345, 349, 429, 658,
//!   660).
//! A neighbour pair with no dependence still needs a template that holds both operations;
//! those are listed apart, since most combinations are unmeasured.

const std = @import("std");
const emu = @import("emu");
const disasm = @import("disasm.zig");
const isa = @import("isa");

/// Register index: s0..15, e0..15, R0..15, A0..31, p0..15, V0..3, xd, yd, z.
pub const n_regs = 16 + 16 + 16 + 32 + 16 + 4 + 3;
pub const RegSet = std.StaticBitSet(n_regs);

const off_e = 16;
const off_r = 32;
const off_a = 48;
const off_p = 80;
const off_v = 96;
const reg_xd = 100;
const reg_yd = 101;
const reg_z = 102;

pub fn regName(buf: []u8, i: usize) []const u8 {
    return (if (i < off_e)
        std.fmt.bufPrint(buf, "s{d}", .{i})
    else if (i < off_r)
        std.fmt.bufPrint(buf, "e{d}", .{i - off_e})
    else if (i < off_a)
        std.fmt.bufPrint(buf, "R{d}", .{i - off_r})
    else if (i < off_p)
        std.fmt.bufPrint(buf, "A{d}", .{i - off_a})
    else if (i < off_v)
        std.fmt.bufPrint(buf, "p{d}", .{i - off_p})
    else if (i < reg_xd)
        std.fmt.bufPrint(buf, "V{d}", .{i - off_v})
    else
        std.fmt.bufPrint(buf, "{s}", .{([_][]const u8{ "xd", "yd", "z" })[i - reg_xd]})) catch "?";
}

fn regMask(i: usize) u32 {
    if (i < off_e) return 0xFFFFFF;
    if (i < off_p) return 0xFFFF;
    if (i < off_v) return 1;
    if (i == reg_xd) return 0xFFFFFF;
    return 0xFFFF;
}

/// A25..A31 hold a write for one bundle (1907).  They read as this once it is gone, so that losing it counts as a change and
/// a nop there is not called idle; what a later read sees is A<k-8> and A24, which the probes find by themselves.
const no_value: u32 = 0xFFFF_FFFF;

fn heldA(st: *const emu.State, k: usize) u32 {
    if (k > 24 and st.a_held >> @intCast(k) & 1 == 0) return no_value;
    return st.a[k];
}

fn holdA(st: *emu.State, k: usize, v: u32) void {
    if (v != no_value) st.presetA(@intCast(k), v) else st.a_held &= ~(@as(u32, 1) << @intCast(k));
}

fn getReg(st: *const emu.State, i: usize) u32 {
    if (i < off_e) return st.s[i];
    if (i < off_r) return st.e[i - off_e];
    if (i < off_a) return st.r[i - off_r];
    if (i < off_p) return heldA(st, i - off_a);
    if (i < off_v) return st.p[i - off_p];
    if (i < reg_xd) return st.v[i - off_v];
    return switch (i) {
        reg_xd => st.xd,
        reg_yd => st.yd,
        else => st.z,
    };
}

fn setReg(st: *emu.State, i: usize, v: u32) void {
    if (i < off_e) st.s[i] = v else if (i < off_r) st.e[i - off_e] = v else if (i < off_a) st.r[i - off_r] = v else if (i < off_p) holdA(st, i - off_a, v) else if (i < off_v) st.p[i - off_p] = @intCast(v & 1) else if (i < reg_xd) st.v[i - off_v] = v else switch (i) {
        reg_xd => st.xd = v,
        reg_yd => st.yd = v,
        else => st.z = v,
    }
}

/// Registers a probe perturbs: s0 and A0 read 0 (fact 438), R0 is pinned and p0 reads 1
/// (fact 608).
fn perturbable(i: usize) bool {
    return i != 0 and i != off_r and i != off_a and i != off_p;
}

pub const Bank = emu.ReadLog.Bank;
pub const Addr = struct { bank: Bank, addr: u32 };

/// X / Y addresses one q touched over its probes; past `items.len` only flagged.
pub const AddrSet = struct {
    items: [8]Addr = undefined,
    n: u8 = 0,
    more: bool = false,

    fn add(self: *AddrSet, a: Addr) void {
        for (self.items[0..self.n]) |x| if (x.bank == a.bank and x.addr == a.addr) return;
        if (self.n < self.items.len) {
            self.items[self.n] = a;
            self.n += 1;
        } else self.more = true;
    }

    fn any(self: *const AddrSet) bool {
        return self.n != 0 or self.more;
    }

    /// Whether the two may name one word: a shared address, or a full set on a shared bank.
    fn meets(self: *const AddrSet, o: *const AddrSet) bool {
        for (self.items[0..self.n]) |a| for (o.items[0..o.n]) |b| {
            if (a.bank == b.bank and a.addr == b.addr) return true;
        };
        return (self.more and o.any()) or (o.more and self.any());
    }
};

/// What the probes saw one q do.
pub const Info = struct {
    probes: u8 = 0,
    reads: RegSet = .empty,
    writes: RegSet = .empty,
    mem_reads: AddrSet = .{},
    mem_writes: AddrSet = .{},
    /// Requested a jump in some probe (a not-taken branch still does once p is flipped).
    jump: bool = false,
    /// Changed other control state: a stop, call, return, loop or stream position.
    control: bool = false,
    /// Refused in some probe.
    refused: bool = false,
    /// Runs inside a jump's two delay slots.
    slot_runs: u64 = 0,

    fn empty(self: *const Info) bool {
        return self.writes.count() == 0 and !self.mem_writes.any() and !self.jump and !self.control and !self.refused;
    }
};

/// One bundle run's outputs, for comparing a perturbed run against the plain one.
const Sig = struct {
    regs: [n_regs]u32,
    err: u16,
    ctl: u64,
    jump: bool,
    mw: [32]struct { bank: Bank, addr: u32, val: u32 },
    n_mw: usize,

    fn sameBut(a: *const Sig, b: *const Sig, skip: usize) bool {
        for (0..n_regs) |k| if (k != skip and a.regs[k] != b.regs[k]) return false;
        if (a.err != b.err or a.ctl != b.ctl or a.n_mw != b.n_mw) return false;
        for (a.mw[0..a.n_mw], b.mw[0..b.n_mw]) |x, y| if (x.bank != y.bank or x.addr != y.addr or x.val != y.val) return false;
        return true;
    }
};

fn ctlHash(st: *const emu.State) u64 {
    var h = std.hash.Wyhash.init(0);
    std.hash.autoHash(&h, .{
        st.pending_jmp_offset, st.jump_delay,  st.jump_target,    st.call_pending, st.links,
        st.link_depth,         st.called,      st.returned,       st.x00_double,   st.halted,
        st.wedge_pending,      st.end_pending, st.stop_now,       st.silent_stop,  st.next_arm_parks,
        st.loop_mode,          st.stream_bit,  st.stream_starved, st.stream_on,    st.stream_skipped,
    });
    return h.final();
}

pub const Analyzer = struct {
    gpa: std.mem.Allocator,
    state: *emu.State = undefined,
    /// Probes per q: the first runs of each, so a bundle whose effect depends on its data is
    /// seen more than once.
    max_probes: u8 = 3,
    info: []Info = &.{},
    counts: []u64 = &.{},
    /// Bundle-to-bundle transitions, (from << 32 | to) -> runs.
    edges: std.AutoHashMapUnmanaged(u64, u64) = .empty,
    last: ?usize = null,
    slot_left: u8 = 0,
    /// A probe could not undo its stores (more than a write log holds) or ran out of memory;
    /// the run went on but its state is suspect.
    failed: ?anyerror = null,

    pub fn deinit(self: *Analyzer) void {
        self.gpa.free(self.info);
        self.gpa.free(self.counts);
        self.edges.deinit(self.gpa);
    }

    pub fn attach(self: *Analyzer, state: *emu.State, len: usize) !void {
        self.state = state;
        self.info = try self.gpa.alloc(Info, len);
        @memset(self.info, .{});
        self.counts = try self.gpa.alloc(u64, len);
        @memset(self.counts, 0);
        state.on_bundle = .{ .ctx = self, .f = hook };
    }

    fn hook(ctx: *anyopaque, phase: emu.BundlePhase, pc: usize, bundle: []const u32) void {
        const self: *Analyzer = @ptrCast(@alignCast(ctx));
        if (self.failed != null) return;
        switch (phase) {
            .before => {
                self.counts[pc] += 1;
                if (self.slot_left > 0) {
                    self.info[pc].slot_runs += 1;
                    self.slot_left -= 1;
                }
                if (self.last) |l| {
                    const g = self.edges.getOrPut(self.gpa, (@as(u64, l) << 32) | pc) catch |e| {
                        self.failed = e;
                        return;
                    };
                    if (!g.found_existing) g.value_ptr.* = 0;
                    g.value_ptr.* += 1;
                }
                self.last = pc;
                if (self.info[pc].probes < self.max_probes) {
                    self.probe(&self.info[pc], bundle) catch |e| {
                        self.failed = e;
                    };
                }
            },
            .after => if (self.info[pc].jump) {
                self.slot_left = 2;
            },
        }
    }

    /// Run `bundle` once from the current state, capture its outputs, then put the state back.
    fn runOnce(self: *Analyzer, bundle: []const u32, sig: *Sig, mem: ?*Info) !void {
        const st = self.state;
        const saved = st.*;
        var wl: emu.WriteLog = .{};
        var rl: emu.ReadLog = .{};
        st.write_log = &wl;
        st.read_log = &rl;
        st.on_bundle = null;
        st.unset_reads = null;
        st.profile = null;
        st.sram_track = false; // the undo below restores x_mem / y_mem only
        const r = emu.executeBundle(self.gpa, st, bundle);
        for (0..n_regs) |k| sig.regs[k] = getReg(st, k);
        sig.err = if (r) |_| 0 else |e| @intFromError(e);
        sig.ctl = ctlHash(st);
        sig.jump = st.pending_jmp_offset != null;
        sig.n_mw = 0;
        for (wl.writes()) |w| {
            const m = if (w.bank == .x) &st.x_mem else &st.y_mem;
            sig.mw[sig.n_mw] = .{ .bank = w.bank, .addr = w.addr, .val = m.get(w.addr) orelse 0 };
            sig.n_mw += 1;
        }
        if (mem) |inf| {
            for (rl.reads()) |x| inf.mem_reads.add(.{ .bank = x.bank, .addr = x.addr });
            for (wl.writes()) |w| inf.mem_writes.add(.{ .bank = w.bank, .addr = w.addr });
            if (rl.n > rl.items.len) inf.mem_reads.more = true;
        }
        // Undo the stores, newest first, then the registers and flags.
        const ws = wl.writes();
        var k = ws.len;
        while (k > 0) {
            k -= 1;
            const m = if (ws[k].bank == .x) &st.x_mem else &st.y_mem;
            if (ws[k].old) |o| {
                m.getPtr(ws[k].addr).?.* = o;
            } else _ = m.remove(ws[k].addr);
        }
        const xm = st.x_mem;
        const ym = st.y_mem;
        st.* = saved;
        st.x_mem = xm;
        st.y_mem = ym;
        if (wl.n > wl.items.len) return error.ProbeOverflow;
    }

    fn probe(self: *Analyzer, inf: *Info, bundle: []const u32) !void {
        inf.probes += 1;
        const st = self.state;
        var base: Sig = undefined;
        try self.runOnce(bundle, &base, inf);
        if (base.jump) inf.jump = true;
        if (base.err != 0) inf.refused = true;
        if (base.ctl != ctlHash(st) and !base.jump) inf.control = true;
        for (0..n_regs) |i| if (base.regs[i] != getReg(st, i)) inf.writes.set(i);
        var sig: Sig = undefined;
        for (0..n_regs) |i| {
            if (!perturbable(i)) continue;
            const pre = getReg(st, i);
            if (pre == no_value) continue;
            const mask = regMask(i);
            for ([_]u32{ 1, 0xA5A5A6 }) |pat| {
                const pert = (pre ^ pat) & mask;
                if (pert == pre & mask) continue;
                setReg(st, i, pert);
                defer setReg(st, i, pre);
                try self.runOnce(bundle, &sig, null);
                if (sig.jump) inf.jump = true;
                if (sig.err != 0) inf.refused = true;
                // A write shows when its value differs from what the register held: with an
                // operand perturbed, a sum that left its destination alone may not.
                for (0..n_regs) |k| if (sig.regs[k] != getReg(st, k)) inf.writes.set(k);
                if (!sig.sameBut(&base, i) or (sig.regs[i] != base.regs[i] and sig.regs[i] != pert))
                    inf.reads.set(i);
            }
        }
    }

    pub fn findings(self: *const Analyzer, gpa: std.mem.Allocator, prog: []const u32) ![]Finding {
        var chains = try self.links(gpa);
        defer chains.deinit(gpa);
        var out: std.ArrayList(Finding) = .empty;
        errdefer out.deinit(gpa);
        var covered: std.AutoHashMapUnmanaged(usize, void) = .empty;
        defer covered.deinit(gpa);
        var cands: std.ArrayList(Finding) = .empty;
        defer cands.deinit(gpa);
        for (self.counts, 0..) |c, q| if (c != 0 and self.info[q].jump) try self.jumpSlots(gpa, &chains.preds, &chains.succ, q, prog, &out, &covered);
        for (self.counts, 0..) |c, q| {
            if (c == 0) continue;
            const inf = &self.info[q];
            if (self.isEmpty(prog, q)) {
                try self.nopFinding(gpa, &chains, q, covered.contains(q), &out);
                continue;
            }
            if (inf.slot_runs > 0 or inf.jump or inf.control or inf.refused) continue;
            if (stepReg(inf)) |x| {
                try out.append(gpa, self.stepFinding(&chains.preds, q, x, prog));
                continue;
            }
            if (self.pairFinding(&chains.preds, q, prog)) |f| try cands.append(gpa, f);
        }
        try pairUp(gpa, cands.items, &out);
        const S = struct {
            fn more(_: void, x: Finding, y: Finding) bool {
                return x.saved > y.saved;
            }
        };
        const items = try out.toOwnedSlice(gpa);
        std.mem.sort(Finding, items, {}, S.more);
        return items;
    }

    /// preds: b -> a when a always runs just before b and always goes on to it; succ the
    /// other way round.
    const Links = struct {
        preds: std.AutoHashMapUnmanaged(usize, usize) = .empty,
        succ: std.AutoHashMapUnmanaged(usize, usize) = .empty,

        fn deinit(l: *Links, gpa: std.mem.Allocator) void {
            l.preds.deinit(gpa);
            l.succ.deinit(gpa);
        }
    };

    fn links(self: *const Analyzer, gpa: std.mem.Allocator) !Links {
        var l: Links = .{};
        errdefer l.deinit(gpa);
        var npred: std.AutoHashMapUnmanaged(usize, u32) = .empty;
        defer npred.deinit(gpa);
        var it = self.edges.iterator();
        while (it.next()) |e| {
            const b: usize = @intCast(e.key_ptr.* & 0xFFFF_FFFF);
            const g = try npred.getOrPut(gpa, b);
            if (!g.found_existing) g.value_ptr.* = 0;
            g.value_ptr.* += 1;
        }
        it = self.edges.iterator();
        while (it.next()) |e| {
            const a: usize = @intCast(e.key_ptr.* >> 32);
            const b: usize = @intCast(e.key_ptr.* & 0xFFFF_FFFF);
            if (npred.get(b) == 1 and e.value_ptr.* == self.counts[b] and e.value_ptr.* == self.counts[a]) {
                try l.preds.put(gpa, b, a);
                try l.succ.put(gpa, a, b);
            }
        }
        return l;
    }

    /// An empty bundle: its runs outside jump slots could go, its slot runs could be filled.
    fn nopFinding(self: *const Analyzer, gpa: std.mem.Allocator, chains: *const Links, q: usize, covered: bool, out: *std.ArrayList(Finding)) !void {
        const c = self.counts[q];
        const inf = &self.info[q];
        const free = c - @min(c, inf.slot_runs);
        if (free > 0) {
            var f: Finding = .{ .kind = .nop, .q = q, .saved = free };
            // A nop between a write and a read of the same register may be spacing:
            // only some writers are measured to need no gap (facts 659-662, 666).
            if (chains.preds.get(q)) |a| if (chains.succ.get(q)) |n| {
                var both = self.info[a].writes;
                both.setIntersection(self.info[n].reads);
                if (both.findFirstSet()) |r| f = f.blocked(.spacing, r, a);
            };
            try out.append(gpa, f);
        }
        if (inf.slot_runs > 0 and !covered)
            try out.append(gpa, (Finding{ .kind = .slot, .q = q, .saved = 0 }).blocked(.join, 0, q));
    }

    /// q joined to the bundle before it, or null when one of the two cannot move.
    fn pairFinding(self: *const Analyzer, preds: *const std.AutoHashMapUnmanaged(usize, usize), q: usize, prog: []const u32) ?Finding {
        const inf = &self.info[q];
        const a = preds.get(q) orelse return null;
        const ia = &self.info[a];
        if (ia.slot_runs > 0 or ia.jump or ia.control or ia.refused or self.isEmpty(prog, a)) return null;
        if (stepReg(ia) != null) return null;
        // Two wide bundles (6 or 7 syllables) leave no room for each other.
        if (width(prog, q) >= 6 and width(prog, a) >= 6) return null;
        var f: Finding = .{ .kind = .pair, .q = q, .other = a, .saved = self.counts[q] };
        f.block = conflict(ia, inf);
        // An x02.vc with a free third slot takes the other bundle's alu op (fact 1165).
        if ((freeX3(prog, a) and x3Fits(prog, q, inf)) or (freeX3(prog, q) and x3Fits(prog, a, ia))) f.kind = .x3;
        if (f.block != null) f.saved = 0;
        return f;
    }

    /// A bundle joins at most one neighbour.  Third-slot pairs, a measured template, pick
    /// first; then along a chain of independent bundles the rest pair off in order, so a
    /// run of n saves n / 2.
    fn pairUp(gpa: std.mem.Allocator, cands: []const Finding, out: *std.ArrayList(Finding)) !void {
        var paired: std.AutoHashMapUnmanaged(usize, void) = .empty;
        defer paired.deinit(gpa);
        for ([_]Finding.Kind{ .x3, .pair }) |kind| for (cands) |f| {
            if (f.kind != kind) continue;
            if (f.block != null) {
                try out.append(gpa, f);
                continue;
            }
            if (paired.contains(f.q) or paired.contains(f.other.?)) continue;
            try paired.put(gpa, f.q, {});
            try paired.put(gpa, f.other.?, {});
            try out.append(gpa, f);
        };
    }

    fn isEmpty(self: *const Analyzer, prog: []const u32, q: usize) bool {
        return isNop(prog[q]) or self.info[q].empty();
    }

    /// A jump's empty delay slots, filled from the bundles just before it.  With movers
    /// P2, P1 before jump J and slots S1, S2, the movers keep their order (P2 to the first
    /// empty slot, P1 to the last), so each passes J and any slot that stays; it may not read
    /// what those write, write what they read, or write what they write.
    fn jumpSlots(self: *const Analyzer, gpa: std.mem.Allocator, preds: *const std.AutoHashMapUnmanaged(usize, usize), succ: *const std.AutoHashMapUnmanaged(usize, usize), j: usize, prog: []const u32, out: *std.ArrayList(Finding), covered: *std.AutoHashMapUnmanaged(usize, void)) !void {
        var slot: [2]usize = undefined;
        var n: usize = 0;
        var cur = j;
        while (n < 2) : (n += 1) {
            cur = succ.get(cur) orelse break;
            slot[n] = cur;
        }
        var empty: [2]usize = undefined;
        var ne: usize = 0;
        for (slot[0..n]) |x| if (self.isEmpty(prog, x)) {
            empty[ne] = x;
            ne += 1;
            try covered.put(gpa, x, {});
        };
        if (ne == 0) return;
        // Fill from the last empty slot back, taking movers from the jump back.
        var p = j;
        var k = ne;
        while (k > 0) {
            k -= 1;
            const e = empty[k];
            var f: Finding = .{ .kind = .slot, .q = e, .saved = 0 };
            const mover = preds.get(p) orelse {
                try out.append(gpa, f.blocked(.join, 0, p));
                continue;
            };
            p = mover;
            f.other = mover;
            const ip = &self.info[mover];
            if (ip.slot_runs > 0 or ip.jump or ip.control or ip.refused or self.isEmpty(prog, mover)) {
                try out.append(gpa, f.blocked(.control, 0, mover));
                p = j; // stop: nothing farther back can pass this one
                k = 0;
                continue;
            }
            var block: ?Block = null;
            if (moveConflict(ip, &self.info[j])) |b| {
                block = b;
                block.?.at = j;
            }
            for (slot[0..n]) |x| if (block == null and !self.isEmpty(prog, x) and x < e) {
                if (moveConflict(ip, &self.info[x])) |b| {
                    block = b;
                    block.?.at = x;
                }
            };
            if (block) |b| {
                f.block = b;
                try out.append(gpa, f);
                // The rest of the empty slots would need a mover from past this one.
                while (k > 0) {
                    k -= 1;
                    try out.append(gpa, (Finding{ .kind = .slot, .q = empty[k], .other = mover, .saved = 0 }).blocked(b.why, b.reg, b.at orelse j));
                }
                break;
            }
            f.saved = @min(self.counts[e], self.counts[mover]);
            try out.append(gpa, f);
        }
    }

    fn stepFinding(self: *const Analyzer, preds: *const std.AutoHashMapUnmanaged(usize, usize), q: usize, x: usize, prog: []const u32) Finding {
        var f: Finding = .{ .kind = .step, .q = q, .reg = x, .saved = 0 };
        // Ride on the bundle before: it reads before the step writes, so only its own write
        // of the bank's side field stands in the way.
        if (preds.get(q)) |a| {
            f.other = a;
            const ia = &self.info[a];
            if (carries(prog, a, x) and !ia.jump and !ia.control and !ia.refused and ia.slot_runs == 0) {
                if (bankWrites(ia, x)) |w| return f.blocked(.side_busy, w, a);
                f.saved = self.counts[q];
                return f;
            }
        }
        // Or on the bundle after: it must not read the stepped register.
        var it = preds.iterator();
        while (it.next()) |e| if (e.value_ptr.* == q) {
            const n = e.key_ptr.*;
            f.other = n;
            const in_ = &self.info[n];
            if (!carries(prog, n, x) or in_.jump or in_.control or in_.refused or in_.slot_runs > 0) break;
            if (in_.reads.isSet(x)) return f.blocked(.raw, x, n);
            if (bankWrites(in_, x)) |w| return f.blocked(.side_busy, w, n);
            f.saved = self.counts[q];
            return f;
        };
        return f.blocked(.no_carrier, x, f.other orelse q);
    }
};

fn formName(prog: []const u32, q: usize) []const u8 {
    const len = @min(emu.bundleLen(prog[q]) orelse 1, prog.len - q);
    if (len == 1) return if (isa.classify(prog[q])) |f| f.name else "";
    return if (isa.matchSubForm(prog[q..][0..len])) |sf| sf.name else "";
}

/// An x02 whose third slot, s<{w5[1:0], w4[31:30]}>, writes nothing, in a form where an op
/// there was measured beside the form's own slots: x02.v / x02.vc / x02.vs / x02.ainc in w4
/// mode 5 and x02.agu / x02.aa in mode 0 (facts 549, 1165, 1167).
pub fn freeX3(prog: []const u32, q: usize) bool {
    if (q + 6 > prog.len or prog[q] & 0x1F != 0x02) return false;
    const name = formName(prog, q);
    const mode = (prog[q + 4] >> 11) & 7;
    const mode5 = [_][]const u8{ "x02.v", "x02.vc", "x02.vs", "x02.ainc" };
    const mode0 = [_][]const u8{ "x02.agu", "x02.aa" };
    var ok = false;
    for (mode5) |n| ok = ok or (mode == 5 and std.mem.eql(u8, name, n));
    for (mode0) |n| ok = ok or (mode == 0 and std.mem.eql(u8, name, n));
    if (!ok) return false;
    return ((prog[q + 5] & 3) << 2 | prog[q + 4] >> 30) == 0;
}

/// An x02 whose X store (w5[10:9] = 11) takes its data from s0, s<{w2[0], w1[31:29]}> = 0.
/// It stores the xd latch << 8, the last X word read, as stx from s0 does (facts 709, 1175):
/// not 0, and whatever the code read last, even in an earlier run.
pub fn x02StoresS0(prog: []const u32, q: usize) bool {
    if (q + 6 > prog.len or prog[q] & 0x1F != 0x02) return false;
    if ((prog[q + 5] >> 9) & 3 != 3) return false;
    return ((prog[q + 2] & 1) << 3 | prog[q + 1] >> 29) == 0;
}

/// A Y store that takes its data from s0: the one-syllable one, 0x17 classes 011 and 111, and 0x16 class 111.  It writes
/// the last X word read << 8, or 0 right after a load (fact 2106).
pub fn yStoresS0(prog: []const u32, q: usize) bool {
    if (q >= prog.len) return false;
    const h = prog[q];
    if (h & 0x1F == 0x08) return h >> 29 == 2 and (h >> 9) & 3 == 3 and (h >> 22) & 0xF == 0;
    if (q + 3 > prog.len or width(prog, q) != 3) return false;
    const s1 = prog[q + 1];
    const s2 = prog[q + 2];
    return switch (h & 0x1F) {
        0x16 => s2 >> 29 == 7 and (s2 >> 18) & 1 == 1 and (s2 >> 16) & 1 == 1 and s2 & 0xF == 0,
        0x17 => switch (s2 >> 29) {
            3 => (s2 >> 11) & 3 == 3 and (s2 & 1) << 3 | s1 >> 29 == 0,
            7 => (s2 >> 3) & 3 == 3 and (s2 & 7) << 1 | s1 >> 31 == 0,
            else => false,
        },
        else => false,
    };
}

/// The s register an x02's multiply reads while the same bundle's X read writes it, with a
/// product kept: the multiply sees the old value (fact 1167).  Null when there is none.
pub fn mpyReadsLoad(prog: []const u32, q: usize) ?u32 {
    if (q + 6 > prog.len or prog[q] & 0x1F != 0x02) return null;
    const w2 = prog[q + 2];
    const w4 = prog[q + 4];
    if ((w4 >> 11) & 7 != 5 or (prog[q + 5] >> 19) & 1 == 1) return null;
    const xrd = (w4 >> 3) & 0xF;
    if (xrd == 0 or ((w2 >> 9) & 0xF == 0 and (w4 >> 7) & 0xF == 0)) return null;
    return if ((w2 >> 1) & 0xF == xrd or (w2 >> 5) & 0xF == xrd) xrd else null;
}

/// An op x02's third slot runs as its own bundle does (facts 182, 549, 627, 628, 1165): a
/// one-syllable alu on two s registers, x18.and or x18.or, writing one s and nothing else.
fn x3Fits(prog: []const u32, q: usize, inf: *const Info) bool {
    if (inf.writes.count() != 1 or inf.mem_writes.any() or inf.mem_reads.any()) return false;
    const w = inf.writes.findFirstSet().?;
    if (w == 0 or w >= off_e) return false;
    var it = inf.reads.iterator(.{});
    while (it.next()) |r| if (r >= off_e) return false;
    const name = formName(prog, q);
    if (std.mem.eql(u8, name, "x18.and") or std.mem.eql(u8, name, "x18.or")) return true;
    if (!std.mem.eql(u8, name, "alu") and !std.mem.eql(u8, name, "alu.m")) return false;
    const h = prog[q];
    return emu.x3RunsAlu((h >> 5) & 0x3F, (h >> 23) & 7, (h >> 19) & 0xF);
}

fn width(prog: []const u32, q: usize) u8 {
    return emu.bundleLen(prog[q]) orelse 1;
}

pub fn isNop(w: u32) bool {
    return w == 0x40000005;
}

/// A pointer step: writes one A or e register from that register alone, with no memory or
/// control effect (a constant load is no step: no side write takes an immediate).
fn stepReg(inf: *const Info) ?usize {
    if (inf.writes.count() != 1 or inf.mem_writes.any() or inf.mem_reads.any()) return null;
    const x = inf.writes.findFirstSet().?;
    if (!((x >= off_e and x < off_r) or (x >= off_a and x < off_p))) return null;
    if (!inf.reads.isSet(x) or inf.reads.count() != 1) return null;
    return x;
}

/// Another register of x's bank the carrier already writes (its side field is taken).
fn bankWrites(inf: *const Info, x: usize) ?usize {
    const lo: usize = if (x < off_r) off_e else off_a;
    const hi: usize = if (x < off_r) off_r else off_p;
    var it = inf.writes.iterator(.{});
    while (it.next()) |k| if (k >= lo and k < hi) return k;
    return null;
}

/// Forms with a pointer side write: stores and x17 loads step an e (facts 429, 658), x03
/// counts an e (fact 349), x02 and x19.a43 step an A (facts 345, 660).
fn carries(prog: []const u32, q: usize, x: usize) bool {
    var buf: [disasm.LINE_MAX]u8 = undefined;
    const len = @min(emu.bundleLen(prog[q]) orelse 1, prog.len - q);
    const n = disasm.disasmBundle(&buf, prog[q..][0..len]) catch return false;
    const text = buf[0..n];
    const e_side = [_][]const u8{ "x17.sty", "x17.ld", "x17.agu2", "x03." };
    const a_side = [_][]const u8{ "x02.", "x19.a43" };
    const list: []const []const u8 = if (x < off_r) &e_side else &a_side;
    for (list) |p| if (std.mem.startsWith(u8, text, p)) return true;
    return false;
}

/// Why b, run after a, cannot share a's bundle (slots read before any writes, fact 47, 491).
fn conflict(a: *const Info, b: *const Info) ?Block {
    var raw = a.writes;
    raw.setIntersection(b.reads);
    if (raw.findFirstSet()) |r| return .{ .why = .raw, .reg = r };
    var waw = a.writes;
    waw.setIntersection(b.writes);
    if (waw.findFirstSet()) |r| return .{ .why = .waw, .reg = r };
    if (a.mem_writes.meets(&b.mem_reads)) return .{ .why = .mem_raw };
    if (a.mem_writes.meets(&b.mem_writes)) return .{ .why = .mem_waw };
    return null;
}

/// Why p cannot move after x: x reads what p writes, overwrites it, or writes what p reads.
fn moveConflict(p: *const Info, x: *const Info) ?Block {
    if (conflict(p, x)) |b| return b;
    var war = x.writes;
    war.setIntersection(p.reads);
    if (war.findFirstSet()) |r| return .{ .why = .war, .reg = r };
    if (x.mem_writes.meets(&p.mem_reads)) return .{ .why = .mem_war };
    return null;
}

pub const Why = enum { raw, waw, war, mem_raw, mem_waw, mem_war, join, control, side_busy, no_carrier, spacing };

pub const Block = struct { why: Why, reg: usize = 0, at: ?usize = null };

pub const Finding = struct {
    pub const Kind = enum { nop, slot, step, pair, x3 };
    kind: Kind,
    q: usize,
    /// The neighbour: the bundle to merge with, or the one that would fill the slot.
    other: ?usize = null,
    /// The stepped register (step).
    reg: usize = 0,
    /// Bundle runs the change removes; 0 when blocked.
    saved: u64,
    block: ?Block = null,

    fn blocked(self: Finding, why: Why, reg: usize, at: usize) Finding {
        var f = self;
        f.saved = 0;
        f.block = .{ .why = why, .reg = reg, .at = at };
        return f;
    }

    /// Whether a measured idiom covers the change (pairs still need a template).
    pub fn measured(self: Finding) bool {
        return self.kind != .pair;
    }
};

pub fn describeBlock(buf: []u8, b: Block) []const u8 {
    var rb: [8]u8 = undefined;
    const r = regName(&rb, b.reg);
    return (switch (b.why) {
        .raw => std.fmt.bufPrint(buf, "reads {s} the other writes", .{r}),
        .waw => std.fmt.bufPrint(buf, "both write {s}", .{r}),
        .war => std.fmt.bufPrint(buf, "writes {s} the mover reads", .{r}),
        .mem_raw => std.fmt.bufPrint(buf, "loads a word the other stores", .{}),
        .mem_waw => std.fmt.bufPrint(buf, "both store one word", .{}),
        .mem_war => std.fmt.bufPrint(buf, "stores a word the mover loads", .{}),
        .join => std.fmt.bufPrint(buf, "entered from more than one place", .{}),
        .control => std.fmt.bufPrint(buf, "the bundle before the jump is itself control, a slot or empty", .{}),
        .side_busy => std.fmt.bufPrint(buf, "its side field already writes {s}", .{r}),
        .no_carrier => std.fmt.bufPrint(buf, "no neighbour with a side write for {s}", .{r}),
        .spacing => std.fmt.bufPrint(buf, "may be spacing: the bundle before writes {s}, the one after reads it", .{r}),
    }) catch "?";
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;
const asm_mod = @import("asm");

fn analyse(gpa: std.mem.Allocator, src: []const u8, an: *Analyzer, st: *emu.State) ![]u32 {
    const words = switch (try asm_mod.assembleFileWith(gpa, src, .{})) {
        .ok => |w| w,
        .err => return error.TestUnexpectedResult,
    };
    errdefer gpa.free(words);
    try an.attach(st, words.len);
    _ = try emu.runLinear(gpa, st, words);
    return words;
}

test "slots: probes find reads and writes, rank a drop, a fill and a blocked pair" {
    const gpa = testing.allocator;
    var an: Analyzer = .{ .gpa = gpa };
    defer an.deinit();
    var st: emu.State = .{};
    defer st.deinit(gpa);
    const words = try analyse(gpa,
        \\        ldi s3, #1
        \\        ldi s4, #2
        \\        alu s5, s3, s4, #14
        \\        alu s6, s3, s4, #14
        \\        alu s0, s0, s0, #0
        \\        alu s7, s7, s8, #14
        \\        x17.halt
    , &an, &st);
    defer gpa.free(words);
    // ldi s4 at q1 writes s4 and e0, the address entry (fact 65); the alu at q2 reads s3 and
    // s4 and writes s5.
    try testing.expect(an.info[1].writes.isSet(4) and an.info[1].writes.isSet(off_e));
    try testing.expectEqual(@as(usize, 2), an.info[1].writes.count());
    try testing.expect(an.info[2].reads.isSet(3) and an.info[2].reads.isSet(4));
    try testing.expect(an.info[2].writes.isSet(5));
    try testing.expectEqual(@as(u32, 3), st.s[5]);
    // s7 <- s7 + s8 with s8 = 0 leaves s7 as it was, yet it is a write, not a nop.
    try testing.expect(an.info[5].writes.isSet(7) and an.info[5].reads.isSet(8));
    const fs = try an.findings(gpa, words);
    defer gpa.free(fs);
    // q4 (the nop) drops; q3 joins q2; q2 reads the s4 q1 wrote; q1 and q0 both write e0.
    var seen: u4 = 0;
    for (fs) |f| switch (f.kind) {
        .nop => if (f.q == 4 and f.saved == 1) {
            seen |= 1;
        },
        .pair => {
            if (f.q == 3 and f.other == 2 and f.saved == 1) seen |= 2;
            if (f.q == 2 and f.block != null and f.block.?.why == .raw and f.block.?.reg == 4) seen |= 4;
            if (f.q == 1 and f.block != null and f.block.?.why == .waw and f.block.?.reg == off_e) seen |= 8;
        },
        else => {},
    };
    try testing.expectEqual(@as(u4, 15), seen);
}

test "slots: a nop that ends A27's one-bundle value is not idle (1907)" {
    const gpa = testing.allocator;
    var an: Analyzer = .{ .gpa = gpa };
    defer an.deinit();
    var st: emu.State = .{};
    defer st.deinit(gpa);
    const words = try analyse(gpa,
        \\        lda A27, #0x300
        \\        alu s0, s0, s0, #0
        \\        stx A27, s5
        \\        x17.halt
    , &an, &st);
    defer gpa.free(words);
    try testing.expect(an.info[1].writes.isSet(off_a + 27));
    try testing.expect(an.info[2].reads.isSet(off_a + 19) and an.info[2].reads.isSet(off_a + 24));
    try testing.expect(!an.info[2].reads.isSet(off_a + 27));
}

test "slots: a nop between a write and a read of one register may be spacing" {
    const gpa = testing.allocator;
    var an: Analyzer = .{ .gpa = gpa };
    defer an.deinit();
    var st: emu.State = .{};
    defer st.deinit(gpa);
    const words = try analyse(gpa,
        \\        ldi s3, #1
        \\        alu s0, s0, s0, #0
        \\        alu s5, s3, s3, #14
        \\        x17.halt
    , &an, &st);
    defer gpa.free(words);
    const fs = try an.findings(gpa, words);
    defer gpa.free(fs);
    var ok = false;
    for (fs) |f| if (f.kind == .nop and f.q == 1) {
        ok = f.saved == 0 and f.block != null and f.block.?.why == .spacing and f.block.?.reg == 3;
    };
    try testing.expect(ok);
}

test "slots: a probe undoes its stores" {
    const gpa = testing.allocator;
    var an: Analyzer = .{ .gpa = gpa };
    defer an.deinit();
    var st: emu.State = .{};
    defer st.deinit(gpa);
    const words = try analyse(gpa,
        \\        ldi s3, #7
        \\        lde e6, #0x40
        \\        x17.sty e6, #3, #0
        \\        x17.halt
    , &an, &st);
    defer gpa.free(words);
    try testing.expect(an.info[2].mem_writes.any());
    try testing.expect(an.failed == null);
    // The store landed once, with the run's value, after every probe was undone.
    try testing.expectEqual(@as(?u32, 7), st.getY(0x40));
    try testing.expectEqual(@as(u32, 1), st.y_mem.count());
}

test "slots: the bundles before a jump fill its two empty delay slots, in order" {
    const gpa = testing.allocator;
    var an: Analyzer = .{ .gpa = gpa };
    defer an.deinit();
    var st: emu.State = .{};
    defer st.deinit(gpa);
    const words = try analyse(gpa,
        \\        ldi s3, #1
        \\        ldi s5, #2
        \\        jmp #1, #0, done
        \\        alu s0, s0, s0, #0
        \\        alu s0, s0, s0, #0
        \\done:   x17.halt
    , &an, &st);
    defer gpa.free(words);
    try testing.expect(an.info[2].jump);
    try testing.expectEqual(@as(u64, 1), an.info[3].slot_runs);
    const fs = try an.findings(gpa, words);
    defer gpa.free(fs);
    var seen: u2 = 0;
    for (fs) |f| if (f.kind == .slot and f.block == null and f.saved == 1) {
        if (f.q == 3 and f.other == 0) seen |= 1;
        if (f.q == 4 and f.other == 1) seen |= 2;
    };
    try testing.expectEqual(@as(u2, 3), seen);
}

test "slots: an alu beside an x02.vc with a free third slot is a measured saving (fact 1165)" {
    const gpa = testing.allocator;
    var an: Analyzer = .{ .gpa = gpa };
    defer an.deinit();
    var st: emu.State = .{};
    defer st.deinit(gpa);
    const words = try analyse(gpa,
        \\        ldi s5, #0x523
        \\        ldi s6, #0x623
        \\        ldi s3, #0x323
        \\        x02.vc s0, A0, A0, A0, A0, s9, s3, s4, s11, #1, #0, #0, s5, s6, #0, #0, #0, #0, R0
        \\        alu s10, s5, s6, #14
        \\        x17.halt
    , &an, &st);
    defer gpa.free(words);
    const fs = try an.findings(gpa, words);
    defer gpa.free(fs);
    var found = false;
    for (fs) |f| if (f.kind == .x3 and f.q == 9 and f.other == 3 and f.block == null and f.saved == 1) {
        found = true;
    };
    try testing.expect(found);
}

test "Y stores from s0 are told from stores of a register (2106)" {
    const from_s0 = [_][]const u32{ &.{0x400006E8}, &.{ 0x600029D7, 0x08038500, 0x6000F800 }, &.{ 0x000001D7, 0x00004000, 0xE0E00018 }, &.{ 0x1C000016, 0x00040000, 0xE0E50000 } };
    for (from_s0) |w| try std.testing.expect(yStoresS0(w, 0));
    const from_s = [_][]const u32{ &.{0x410006A8}, &.{ 0x600029D7, 0x28036500, 0x6000F804 }, &.{ 0x1C000016, 0x00040120, 0xE6C50005 }, &.{0x40000005} };
    for (from_s) |w| try std.testing.expect(!yStoresS0(w, 0));
}
