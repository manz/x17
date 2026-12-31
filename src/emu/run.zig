//! Running a program: the arms, the bundle sequencer with its delay slots and shadows, the halt deadline.

const std = @import("std");
const isa = @import("isa");
const asm_mod = @import("asm");
const memmap = asm_mod.memmap;
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const mem_zig = @import("mem.zig");
const Mem = mem_zig.Mem;

const num_zig = @import("num.zig");
const wordsEq = num_zig.wordsEq;

const readsBus = @import("s0_lanes.zig").readsBus;
const isRli = @import("y_store.zig").isRli;

const state_zig = @import("state.zig");
const scalar = @import("scalar.zig");
const RunError = state_zig.RunError;
const DeadlineGap = state_zig.DeadlineGap;
const State = state_zig.State;

const x0f_zig = @import("x0f.zig");
const isStWr = x0f_zig.isStWr;
const stSecond = x0f_zig.stSecond;

/// Run a linear sequence of syllables, walking bundle by bundle until a
/// halt (x17 with S2 class 101) ends the run or we fall off the end.
/// Caller lays syllables out in PC order; multi-lane programs call this
/// once per lane with that lane's stream.  Returns the number of bundles
/// executed; `RunawayProgram` if no halt was seen within 256 bundles.
pub fn runLinear(gpa: std.mem.Allocator, state: *State, syllables: []const u32) RunError!usize {
    return runFrom(gpa, state, syllables, 0, 256);
}

/// Called with the pc and syllables of a refused bundle that is then skipped.
pub const UnknownHook = struct {
    ctx: *anyopaque,
    f: *const fn (ctx: *anyopaque, pc: usize, bundle: []const u32) void,
};

/// The host's two arms (770): pass-1 (+0x984) enters q0; decode (+0x98C) enters at the engine-
/// order syllable the host wrote to +0x988.
pub const Arm = union(enum) { pass1, decode: usize };

/// Run a host arm to its end.
pub fn arm(gpa: std.mem.Allocator, state: *State, syllables: []const u32, kind: Arm, max_bundles: usize) RunError!usize {
    return runFrom(gpa, state, syllables, try armEntry(state, syllables, kind), max_bundles);
}

/// Where a host arm enters.  After a 0x08 / 0x0D the next arm is abnormal (block 1 never stores; what runs
/// moves with layout, OPEN): reported as Parked, and the arm after it runs (315, 768, 769).
pub fn armEntry(state: *State, syllables: []const u32, kind: Arm) RunError!usize {
    if (state.next_arm_parks) {
        state.next_arm_parks = false;
        return RunError.Parked;
    }
    // 1196: a pass-1 (+0x984) arm after a yield wedges or completes by layout, no rule known.
    if (kind == .pass1 and state.yield_at != null) return RunError.ArmAfterYield;
    const entry: usize = switch (kind) {
        .pass1 => 0,
        .decode => |q| state.yield_at orelse q,
    };
    state.yield_at = null;
    // 2166 (kit 750): the flags outlive the run before, the Y latch does not.
    state.yd = 0;
    state.returned = false;
    if (state.link_depth <= 0) {
        state.link_depth = 0;
        state.called = false;
    }
    if (entry >= pLen(state, syllables)) return RunError.UnknownBundleLength;
    state.call_base = entry;
    state.call4_base = entry;
    return entry;
}

/// True when runFrom must stop before the bundle at pc `i`; uses up one skipped arrival.
fn atBreak(state: *State, i: usize) bool {
    if (state.break_after) |n| if (state.bundles_total >= n) return true;
    if (state.break_at != i) return false;
    if (state.break_skip == 0) return true;
    state.break_skip -= 1;
    return false;
}

/// runLinear from syllable `start`, with a bundle budget of `max_bundles`
/// (a codec program runs far past runLinear's 256).
pub fn runFrom(gpa: std.mem.Allocator, state: *State, syllables: []const u32, start: usize, max_bundles: usize) RunError!usize {
    var run = Run.begin(gpa, state, syllables, start) orelse return 0;
    return try run.until(max_bundles) orelse RunError.RunawayProgram;
}

/// A run under way: what it carries from one bundle to the next.
pub const Run = struct {
    gpa: std.mem.Allocator,
    state: *State,
    syllables: []const u32,
    p_len: usize,
    /// 1195: under a table, P is q0..0x7FFF through entries 0 and 1; fetch keeps the plain slice
    /// of the program where they leave it alone and nothing rewrote P.
    stock: bool,
    lane0: usize,
    /// The next bundle's first syllable, and where straight-line order would have it.
    i: usize,
    next_seq: usize,
    bundles: usize = 0,
    /// Bundles a stop still lets run, null when none is under way.
    shadow: ?u8 = null,
    /// That shadow is a plain halt's.
    after_halt: bool = false,
    /// Inside x17.ms 010's shadow a Y store is lost or misaddressed (fact 465): refused.
    wedge_shadow: bool = false,
    /// 1618, 1620, 1623, 1625 (kits 477, 480, 482..484, mk89): after a long END the bundles ending within 27
    /// syllables of its last one run, and a taken jump's two delay bundles run even past that (the route's
    /// 00000002 2000a118 .., 00000003 3fe8a119 ..'s second).  Null outside such a shadow.
    long_limit: ?usize = null,
    /// The gap since the latest halt-deadline armer (fact 98, 477, 484), null when none ran.
    since_armer: ?DeadlineGap = null,
    pbuf: [8]u32 = undefined,

    /// A run about to enter at syllable `start`; null where fetch delivers nothing.
    pub fn begin(gpa: std.mem.Allocator, state: *State, syllables: []const u32, start: usize) ?Run {
        const gap = state.yield_gap;
        state.yield_gap = null;
        state.halted = false;
        state.silent_stop = false;
        state.stop_now = false;
        state.arm_now = false;
        state.stream_starved = false;
        state.cur_prog = syllables;
        state.p_flow +%= 1;
        if (state.map) |*t| if (memmap.pFetch(t, 0) == .stopped) {
            // a = 1 with c = 1 in entry 0 or 1: fetch delivers nothing usable; the pc creeps some
            // 18 syllables on, nothing stores and the run never completes.
            state.silent_stop = true;
            return null;
        };
        return .{
            .gpa = gpa,
            .state = state,
            .syllables = syllables,
            .p_len = pLen(state, syllables),
            .stock = if (state.map) |*t| memmap.pStock(t) else true,
            .lane0 = state.cur_lane,
            .i = start,
            .next_seq = start,
            .since_armer = gap,
        };
    }

    /// Go on until the run ends or has run `max_bundles` since `begin`: its bundle count, or null when the budget
    /// ran out first (a later call goes on from there).
    pub fn until(r: *Run, max_bundles: usize) RunError!?usize {
        const n = try r.steps(max_bundles);
        // 842: the doubling ends with the run's halt; the next run starts without it.
        if (n != null and (r.state.halted or r.state.silent_stop)) r.state.x00_double = false;
        return n;
    }

    fn steps(r: *Run, max_bundles: usize) RunError!?usize {
        const state = r.state;
        while (r.i < r.p_len) : (r.bundles += 1) {
            if (r.bundles >= max_bundles) return null;
            const at = r.i;
            const bundle = try r.fetch() orelse return r.bundles;
            try r.enter(bundle);
            try r.execute(bundle);
            if (try r.stopsWithin()) |n| return n;
            const yields = try r.track(bundle);
            r.i = at + bundle.len - state.skip_back;
            state.skip_back = 0;
            if (r.long_limit != null) {
                if (try r.inLongShadow(bundle, at)) continue;
            } else state.shadow_jr = .none;
            if (r.shadow != null) {
                if (r.after_halt and try r.endsAgain(bundle)) return r.bundles + 1;
                if (r.shadowEnds()) return r.bundles + 1;
                continue;
            }
            if (isHaltBundle(bundle)) {
                if (try r.halt(yields)) return r.bundles + 1;
                continue;
            }
            if (try r.stops()) continue;
            try r.jumps(at);
        }
        return r.bundles;
    }

    /// The bundle at i, null where fetch has stopped.
    fn fetch(r: *Run) RunError!?[]const u32 {
        const state = r.state;
        const syllables = r.syllables;
        const i = r.i;
        // 1191c, 1192a, 1193: a taken jump (any break from straight-line order) refills the fetch-ahead
        // window; a jump not taken keeps it.
        if (i != r.next_seq) state.p_flow +%= 1;
        const head = if (r.stock and i < syllables.len) state.fetch(syllables, i) else try state.syllableAt(syllables, i) orelse return null;
        // Each syllable sits in lane (position mod 4) (fact 21).
        state.cur_lane = @intCast((r.lane0 + i) & 3);
        var len = bundleLen(head) orelse return RunError.UnknownBundleLength;
        // st pairs with a class-001 or (899) class-011 second; other words stay x17's own
        // one-word st, which silicon never runs (899: every st there has a second).
        if (head & 0x1F == 0x0F and head >> 29 == 1 and len == 2) {
            const second = if (i + 1 < r.p_len) try state.syllableAt(syllables, i + 1) else null;
            if (second == null or !stSecond(second.?)) len = 1;
        }
        if (i + len > r.p_len) return RunError.UnknownBundleLength;
        if (r.long_limit) |lim| if (i + len > lim and state.jump_delay == 0) return null;
        const direct = r.stock and i + len <= syllables.len and state.p_patches.count() == 0;
        const slice = if (direct) syllables[i .. i + len] else blk: {
            for (0..len) |k| r.pbuf[k] = try state.syllableAt(syllables, i + k) orelse return RunError.UnknownBundleLength;
            break :blk r.pbuf[0..len];
        };
        r.next_seq = i + len;
        state.bundle_end = i + len - 1;
        state.pc = i;
        return slice;
    }

    /// The runner's own hooks, before the bundle runs.
    fn enter(r: *Run, slice: []const u32) RunError!void {
        const state = r.state;
        const i = r.i;
        if (state.override) |*o| if (o.at == i) {
            if (o.skip == 0) {
                const ov = o.*;
                state.override = null;
                ov.f(ov.ctx, state);
            } else o.skip -= 1;
        };
        if (atBreak(state, i)) return RunError.Breakpoint;
        state.bundles_total += 1;
        if (state.profile) |p| if (i < p.len) {
            if (p[i] == 0) if (state.profile_first) |f| if (i < f.len) {
                f[i] = state.bundles_total;
            };
            p[i] += 1;
        };
        if (state.on_bundle) |hk| hk.f(hk.ctx, .before, i, slice);
    }

    /// Whether the bundle that runs next may read what this one sends s0, as far as the program's plain words tell.
    fn storesNext(r: *const Run) bool {
        const at = if (r.state.jump_delay == 1) r.state.jump_target else r.next_seq;
        if (at + 6 <= r.syllables.len) return readsBus(r.syllables[at..][0..6]);
        if (at >= r.syllables.len) return false;
        var w: [6]u32 = @splat(0);
        const left = r.syllables[at..];
        @memcpy(w[0..left.len], left);
        return readsBus(&w);
    }

    fn execute(r: *Run, slice: []const u32) RunError!void {
        const state = r.state;
        state.s0_asked = r.storesNext();
        if (state.loop_mode) state.loop_p = .{ state.loop_p[1], state.p };
        if (r.wedge_shadow and state.live != null) {
            // The same on the host's SRAM.
            const before = state.live.?.*;
            try executeBundle(r.gpa, state, slice);
            if (!std.mem.eql(u8, &before, state.live.?)) {
                if (!state.resume_after_wait) return RunError.UnknownForm;
                if (r.shadow == 1) state.live.?.* = before;
            }
        } else if (r.wedge_shadow) {
            var before = state.y_mem.clone(r.gpa) catch return RunError.OutOfMemory;
            defer before.deinit(r.gpa);
            try executeBundle(r.gpa, state, slice);
            if (!sameY(&before, &state.y_mem)) {
                if (!state.resume_after_wait) return RunError.UnknownForm;
                if (r.shadow == 1) std.mem.swap(Mem, &before, &state.y_mem);
            }
        } else {
            // 842: under the x00 selector the x18 class-000 step + store and ystm run twice; a
            // store-out tail (rop, x17.styi) ran once.  Other forms: unmeasured, run once.
            const reps: u8 = if (state.x00_double and doublesUnder842(slice)) 2 else 1;
            for (0..reps) |_| executeBundle(r.gpa, state, slice) catch |e| {
                const hook = state.on_unknown orelse return e;
                if (e != RunError.UnknownForm) return e;
                hook.f(hook.ctx, r.i, slice);
                break;
            };
        }
        if (state.on_bundle) |hk| hk.f(hk.ctx, .after, r.i, slice);
        if (state.sat_now) {
            state.sat_now = false;
            if (state.on_sat) |hk| hk.f(hk.ctx, r.i, slice);
        }
    }

    /// The bundle count when the run ends inside this bundle: a read without bytes, a store that stops.
    fn stopsWithin(r: *const Run) RunError!?usize {
        const state = r.state;
        if (state.stream_starved) {
            // 784: the read waits for the next packet and nothing in its bundle ran; the
            // caller queues bytes and resumes with runFrom at state.pc.  Inside a jump's delay
            // or a stop's shadow unmeasured.
            if (state.jump_delay > 0 or state.pending_jmp_offset != null or r.shadow != null) return RunError.UnknownForm;
            return r.bundles;
        }
        if (state.stop_now) {
            // 667: the store lands and the engine never reaches the next bundle; inside a
            // jump's delay or a stop's shadow unmeasured.
            state.stop_now = false;
            if (state.jump_delay > 0 or state.pending_jmp_offset != null or r.shadow != null) return RunError.UnknownForm;
            state.silent_stop = true;
            return r.bundles + 1;
        }
        return null;
    }

    /// What later bundles and the halt deadline need of this one; true for a halt that yields.
    fn track(r: *Run, slice: []const u32) RunError!bool {
        const state = r.state;
        updateE0(state, slice);
        state.since_st_wr = if (isStWr(slice)) 0 else state.since_st_wr +| 1;
        var yields = false;
        if (r.shadow == null) {
            if (repeats(slice)) return RunError.NeverEnds;
            if (isHaltBundle(slice)) {
                if (r.since_armer) |g| {
                    if (!g.completes()) return RunError.HaltDeadline;
                    // 1196: any halt inside an armed deadline is a yield.
                    yields = !g.resumed;
                }
            } else if (state.arm_now) {
                state.arm_now = false;
                r.since_armer = .{ .limit = 7, .at = r.i };
                r.aliasBack(slice.len);
            } else if (deadlineLimit(slice)) |limit| {
                r.since_armer = .{ .limit = limit, .at = r.i };
            } else if (r.since_armer) |*g| {
                g.words += slice.len;
                if (isLoopBranch(slice) and g.reach(r.i + slice.len) <= loop_branch_reach) r.since_armer = null;
            }
        }
        return yields;
    }

    /// 2214 (kits 666, 843): a jump that arms the deadline finds the 24 syllables before the fetch limit, 27 past its word,
    /// as a long END's does (1624): an older target lands on its place's newer words, 24 on.
    fn aliasBack(r: *Run, len: usize) void {
        const off = &(r.state.pending_jmp_offset orelse return);
        if (off.* < @as(i32, @intCast(len)) + 27 - 24) off.* += 24;
    }

    /// After a long END; true when the bundle was itself one.
    fn inLongShadow(r: *Run, slice: []const u32, at: usize) RunError!bool {
        const state = r.state;
        // 1623 (kit 483): inside the shadow a not-taken x03 jr cancels the stop and the
        // program runs on; a taken one runs its two delay bundles and resumes 24 syllables
        // past its target (q + off + 24; -14 and -6 measured), fetch still bounded.
        const jr = state.shadow_jr;
        state.shadow_jr = .none;
        if (jr == .not_taken) {
            r.long_limit = null;
            state.halted = false;
        } else if (jr == .taken) {
            // 1624 (kits 482, 483 against pkt_k1 / mk89): fetch has stopped at the limit and
            // a 24-syllable ring holds [limit - 24, limit); a target still in it is jumped to,
            // an older one lands on its slot's newer occupant, target + 24.
            if (state.pending_jmp_offset) |*off| {
                const t: i64 = @as(i64, @intCast(at)) + off.*;
                if (t < @as(i64, @intCast(r.long_limit.?)) - 24) off.* += 24;
            }
        }
        if (state.end_pending and state.end_long) {
            // 1620 (kit 480): a nested long END bounds fetch at 24 past its own end.
            state.end_pending = false;
            state.end_long = false;
            if (r.long_limit != null) r.long_limit = r.i + 24 else {
                state.halted = true;
                r.long_limit = r.i + 27;
            }
            return true;
        }
        if (isHaltBundle(slice) or state.end_pending or state.wedge_pending) {
            if (r.long_limit != null) return RunError.UnknownForm;
        }
        return false;
    }

    /// The stop has a shadow (fact 72): an ldi and a st + wr after it still run and the next pair does
    /// not; two bundles, exact count OPEN.  True when it is over and the run with it.
    fn shadowEnds(r: *Run) bool {
        if (r.shadow.? > 0) {
            r.shadow.? -= 1;
            return false;
        }
        if (!r.wedge_shadow or !r.state.resume_after_wait) return true;
        r.wedge_shadow = false;
        r.shadow = null;
        return false;
    }

    /// In the two bundles after a halt: true for a second halt or an END, after which completion never rises (1196,
    /// 2108, 2109).  The other stops are unmeasured there.
    fn endsAgain(r: *Run, bundle: []const u32) RunError!bool {
        const state = r.state;
        if (!isHaltBundle(bundle) and !isEnd(bundle)) {
            if (state.end_pending or state.wedge_pending) return RunError.UnknownForm;
            return false;
        }
        state.end_pending = false;
        state.halted = false;
        state.yield_at = null;
        state.silent_stop = true;
        return true;
    }

    /// A halt; true when completion never rises and the run ends here.
    fn halt(r: *Run, yields: bool) RunError!bool {
        const state = r.state;
        state.halted = true;
        // 1196: after a yield the next +0x98C arm resumes here; after a plain halt, at the entry.
        state.yield_at = if (yields and state.jump_delay == 0) r.i else null;
        // 2137: the deadline goes on counting where the next arm resumes.
        state.yield_gap = if (state.yield_at != null) r.since_armer else null;
        if (state.yield_gap) |*g| g.resumed = true;
        if (state.jump_delay > 0) {
            // A halt in a taken jump's delay slot (681): the target bundle runs once, then
            // the engine stops.  Measured with the halt in slot 1 (nothing after it) and
            // with nop + halt; a working bundle in slot 2 after a slot-1 halt is unmeasured.
            if (state.jump_delay == 2 and r.i < r.p_len and (try state.syllableAt(r.syllables, r.i) orelse 0x40000005) != 0x40000005) return RunError.UnknownForm;
            r.i = state.jump_target;
            state.jump_delay = 0;
            r.shadow = 0;
            return false;
        }
        r.shadow = 1;
        r.after_halt = true;
        return false;
    }

    /// The other stops an x17 issues; true when one did.
    fn stops(r: *Run) RunError!bool {
        const state = r.state;
        if (state.end_pending) {
            // 759: like a halt, two delay slots then the stop; inside a jump's delay unmeasured.
            state.end_pending = false;
            if (state.jump_delay > 0) return RunError.UnknownForm;
            state.halted = true;
            if (state.end_long) {
                state.end_long = false;
                r.long_limit = r.i + 27;
                return true;
            }
            r.shadow = 1;
            return true;
        }
        if (state.wedge_pending) {
            // S1[22:20] = 010: two more bundles, then a stop no poll sees (fact 457, 465).
            state.wedge_pending = false;
            r.wedge_shadow = true;
            r.shadow = 1;
            return true;
        }
        return false;
    }

    /// Resolve a pending jmp/br/bcc issued by this bundle.  Target is syllable offset relative to the jump
    /// bundle's own start.  TWO delay-slot bundles run before the jump fires (fact 94).  1533 (mk383,
    /// ck17): a jump issued in another's delay slot leaves that one live.  00004000 00340000 .. / c0000003
    /// 20180001 .. / c0000003 20000001 .. each jump to c0000003 20000001 .. from the slot of the one
    /// before, so c0000003 20000001 .. repeats alone and its slot words 20f4a070 406e0000 / 6a000019
    /// 00070816 .. run once, at the exit; entered at c0000003 20000001 .. (no jump in flight) both slots
    /// run every pass (675, 680).
    fn jumps(r: *Run, at: usize) RunError!void {
        const state = r.state;
        const off = state.pending_jmp_offset orelse {
            if (state.jump_delay > 0) try r.age();
            return;
        };
        // A target past the program only matters if the jump fires (948: a halt in the
        // delay slots stops first); it is checked there.
        // 2164 (kit 750): below 0 it comes in at the other end of P.
        const target: usize = @intCast(@mod(@as(i64, @intCast(at)) + off, memmap.p_syllables));
        const new_delay: u8 = if (state.jump_one_slot) 1 else 2;
        state.jump_one_slot = false;
        state.pending_jmp_offset = null;
        if (state.jump_delay > 0 and !state.jump_no_slot and !state.call_pending)
            return r.queue(target, new_delay);
        state.jump_target = target;
        state.jump_delay = new_delay;
        if (state.jump_no_slot) {
            state.jump_no_slot = false;
            state.jump_delay = 0;
            try r.land();
        }
    }

    /// 1591 (kits 446, 447, retracting 1537's cancel): a jump issued in another's first or second slot
    /// queues, br and x16 alike: the first fires after its own two slots, the second after its own
    /// (ck21's 4c021626 / 00400030 26380000 repeat 4c021626 / 00400010 26380000 but for one immediate,
    /// which 1537 read as a cancel).
    fn queue(r: *Run, target: usize, delay: u8) RunError!void {
        const state = r.state;
        // The live jumps age by this bundle; the new one queues behind them.
        if (state.jump2_delay > 0) state.jump2_delay -= 1;
        state.jump_delay -= 1;
        if (state.jump_delay == 0) {
            try r.land();
            state.jump_target = state.jump2_target;
            state.jump_delay = state.jump2_delay;
            state.jump2_delay = 0;
        }
        if (state.jump_delay == 0) {
            state.jump_target = target;
            state.jump_delay = delay;
        } else if (state.jump2_delay == 0) {
            state.jump2_target = target;
            state.jump2_delay = delay;
        } else return RunError.UnknownForm;
    }

    /// One delay bundle of the live jumps has run; the first may fire.
    fn age(r: *Run) RunError!void {
        const state = r.state;
        if (state.jump2_delay > 0) state.jump2_delay -= 1;
        state.jump_delay -= 1;
        if (state.jump_delay > 0) return;
        if (state.call_pending) {
            try state.pushLink(r.i);
            state.call_pending = false;
        }
        try r.land();
        if (state.jump2_delay > 0) {
            state.jump_target = state.jump2_target;
            state.jump_delay = state.jump2_delay;
            state.jump2_delay = 0;
        }
    }

    /// The run goes on at the live jump's target.
    fn land(r: *Run) RunError!void {
        if (r.state.jump_target > r.p_len) return RunError.UnknownBundleLength;
        r.i = r.state.jump_target;
    }
};

/// Syllables a run can reach: the program's, or under a table all of P (fact 1195).
fn pLen(state: *const State, syllables: []const u32) usize {
    return if (state.map != null) @max(syllables.len, memmap.p_syllables) else syllables.len;
}

pub fn bundleLen(head: u32) ?u8 {
    return isa.bundleLen(head);
}

/// e0 is no register (fact 65, 466, 468, 470): it reads what the bundle before sent it (2171).  Behind ldi, lde e0, a 0x05
/// alu/movb (the nop included), a pc14 pair loading an immediate and the st pair that is the word's [20:5]; an x19alu and an
/// lde e<k != 0> leave it.  A Y address read through it is refused after anything else.
fn updateE0(state: *State, b: []const u32) void {
    defer state.e0_sent = null;
    const h = b[0];
    const low5 = h & 0x1F;
    const name: []const u8 = if (isa.classify(h)) |f| f.name else "";
    const lde = b.len == 1 and ((low5 == 0x06 and h >> 30 == 3) or std.mem.eql(u8, name, "lde"));
    // lde e<k != 0> passes the latch through (470, measured with k = 7), as does lde.arm,
    // lde class 101 (480).
    if (lde and (h >> 26) & 0xF != 0) return;
    if (b.len == 1 and low5 == 0x06 and h >> 29 == 0b101) return;
    // pc14 (fact 107, 380): measured only when the pair loads an immediate, s<h[24:21]> != s0.
    const pc14 = low5 == 0x14 and b.len == 2 and (b[1] >> 29 == 2 or b[1] >> 29 == 3) and
        (b[1] >> 25) & 1 == 1 and (h >> 21) & 0xF != 0;
    const setter = pc14 or lde or (b.len == 1 and ((low5 == 0x05 and h >> 30 == 1) or
        std.mem.eql(u8, name, "ldi")));
    if (setter) {
        state.e[0] = (h >> 5) & 0xFFFF;
        state.e0_known = true;
        return;
    }
    if (low5 == 0x0F and b.len == 2 and h >> 29 == 1 and b[1] & 0xE0018000 == 0x20018000 and b[1] & 1 == 0) {
        state.e0_known = true; // execStY wrote it (65)
        return;
    }
    if (low5 == 0x19 and b.len == 4 and b[1] >> 29 == 0 and b[2] >> 29 == 4 and b[3] >> 29 == 4) return;
    state.e0_known = false;
    // 2171: what the bundle sent, else the immediate or 0.
    state.e[0] = state.e0_sent orelse if (idleE0(b)) (h >> 5) & 0xFFFF else 0;
}

/// The words that send e0 their #h[20:5] where no slot sends it a word (2171).
fn idleE0(b: []const u32) bool {
    const c = b[b.len - 1] >> 29;
    return switch (b[0] & 0x1F) {
        0x08, 0x0B, 0x0C, 0x0D, 0x0E => true,
        0x10 => c < 2 or c == 3,
        0x11, 0x13, 0x15 => c == 5,
        0x14 => c == 2 or c == 3,
        0x16 => c < 2 or c == 6,
        0x17 => c == 1 or c == 5 or c == 6,
        0x18 => c == 6,
        else => false,
    };
}

/// The forms 842 measured running twice under the x00 selector: ystm, and the x18 class-000
/// step + store (its Y store on, w2[7] and w2[16]).  1218: the class-000 step without the store
/// (x18.eagu) and rop run once under the same selector and 31 neighbours of it.
fn doublesUnder842(b: []const u32) bool {
    const low5 = b[0] & 0x1F;
    if (low5 == 0x18 and b.len == 4 and b[3] >> 29 == 0) return (b[2] >> 7) & 1 == 1 and (b[2] >> 16) & 1 == 1;
    return low5 == 0x10 and b.len == 2 and b[1] >> 29 == 0b010;
}

/// e<k> as a Y address: e0 only while it is known.
pub fn yAddrE(state: *const State, k: u32) RunError!u32 {
    if (k == 0 and !state.e0_known) return RunError.UnknownForm;
    return state.e[k];
}

fn sameY(a: *const Mem, b: *const Mem) bool {
    if (a.count() != b.count()) return false;
    var it = a.iterator();
    while (it.next()) |kv| {
        if ((b.get(kv.key_ptr.*) orelse return false) != kv.value_ptr.*) return false;
    }
    return true;
}

/// 1900 (kit 659): a 0x01 word with control 0x16, the loop branch, lifts the halt deadline, taken or not, when it ends
/// within this many syllables of the arming word's start: 27 ran on, 28 parked.  0x10's bcc does not lift it.
const loop_branch_reach = 27;

/// 0x00's jump, control 3, lifts it too (1981, INFERRED: the words of 1981 stand before such loops and run on).  0x03's
/// controls 0x10, 0x13 and 0x16 lift it, 2 and 3 do not (2071, kit 698; offset 0).  2113 (kit 651): so does the plain
/// jmp with a mode over 15 (17 measured).
fn isLoopBranch(bundle: []const u32) bool {
    if (bundle.len == 1 and bundle[0] & 0x1F == 0x08) return farBr(bundle[0]);
    if (bundle.len == 1) return bundle[0] & 0x1F == 0x0B and bundle[0] >> 30 == 1 and (bundle[0] >> 25) & 1 == 1;
    if (bundle.len == 6) return bundle[0] & 0x1F == 0x03 and switch (bundle[2] >> 27) {
        0x10, 0x13, 0x16 => true,
        else => false,
    };
    if (bundle.len != 7) return false;
    const control = bundle[3] & 0x1F;
    return switch (bundle[0] & 0x1F) {
        0x00 => control == 3,
        0x01 => control == 0x16,
        else => false,
    };
}

/// 2178 (kits 614, 674): a not taken br 15 or 23 syllables ahead lifts it, one 1 ahead does not.  Where it turns is OPEN.
fn farBr(w: u32) bool {
    const ahead: i11 = @bitCast(@as(u11, @truncate(w >> 11)));
    return ahead >= 15;
}

test "a br far ahead lifts the halt deadline, a near one does not (2178)" {
    try testing.expect(isLoopBranch(&.{0x08007808}));
    try testing.expect(isLoopBranch(&.{0x0400B808}));
    try testing.expect(!isLoopBranch(&.{0x08000808}));
}

/// Bundles that arm the halt deadline, with their limit: an x17 with S1[15] = 1 that does not
/// halt, S2 class 000, 101 or 111 (fact 98), limit 8 (the bare continuing x17 of 484;
/// 98's store-carrying x17 allowed 7, a form x17 does not separate yet); an x02 with w2[30] = 1 (477) and an
/// x18 class 000 with w2[18:17] = 10 (483), limit 7 (484); an x03 with w2[31:29] = 010, an lde
/// with h[30] = 0 and an rop with h[31] = 1 (479), limit 7 by analogy.
fn deadlineLimit(bundle: []const u32) ?usize {
    if (bundle[0] & 0x1F == 0x17) return if (isDeadlineArmer(bundle)) 8 else null;
    return if (isDeadlineArmer(bundle)) 7 else null;
}

/// The two bits that say what follows the bundle: 01 runs on, 10 arms the halt deadline, 11 runs on too.  Each opcode
/// and class has them in its own place (2125).  Where they are the class's low bits, a class 010 or 110 is the class
/// 001 or 101 word with the deadline armed.
fn nextField(bundle: []const u32) ?u2 {
    const last = bundle[bundle.len - 1];
    const class = last >> 29;
    const Place = struct { usize, u5 };
    const place: Place = switch (bundle[0] & 0x1F) {
        0x10 => if (bundle.len == 2 and (class == 2 or class == 3 or class == 5)) .{ 1, 18 } else return null,
        0x11, 0x12, 0x13, 0x15 => if (bundle.len == 2) .{ 1, 29 } else return null,
        0x14 => if (bundle.len == 2) .{ 1, 25 } else return null,
        0x18 => if (bundle.len != 4) return null else switch (class) {
            0 => .{ 2, 17 },
            1 => .{ 1, 26 },
            2, 4, 7 => .{ 1, 18 },
            else => return null,
        },
        0x19 => if (bundle.len != 4) return null else switch (class) {
            0, 1 => .{ 1, 18 },
            2 => .{ 1, 26 },
            3 => .{ 1, 27 },
            4 => .{ 1, 14 },
            6 => .{ 2, 29 },
            else => return null,
        },
        else => return null,
    };
    return @truncate(bundle[place[0]] >> place[1]);
}

/// 2130 (kit 742): 00 there on 0x18 classes 001 (2150), 010 and 111 and 0x19 class 000 runs the bundle again and again, whatever p holds.
fn repeats(bundle: []const u32) bool {
    if (isRli(bundle[0])) return (bundle[0] >> 25) & 1 == 0; // 125: rli's is h[26:25]
    if (bundle.len != 4 or nextField(bundle) != 0b00) return false;
    const class = bundle[3] >> 29;
    return switch (bundle[0] & 0x1F) {
        0x18 => class == 1 or class == 2 or class == 7,
        0x19 => class == 0,
        else => false,
    };
}

test "S2 class 101 with the p8 jump arms the halt deadline as the bare continuing x17 does (2150, kit 658)" {
    try testing.expectEqual(@as(?usize, 8), deadlineLimit(&.{ 0x00021697, 0x31088000, 0xA1D5DC02 }));
    try testing.expectEqual(@as(?usize, null), deadlineLimit(&.{ 0x00021697, 0x31080000, 0xA1D5DC02 }));
}

test "00 for what follows repeats 0x18 class 001 (2150, kit 666)" {
    try testing.expect(repeats(&.{ 0x04000418, 0, 0x40B88000, 0x20000001 }));
    try testing.expect(!repeats(&.{ 0x04000418, 0x04000000, 0x40B88000, 0x20000001 }));
}

test "00 for what follows repeats 0x18 classes 010 and 111 and 0x19 class 000 (2130)" {
    for ([_][4]u32{ .{ 0x9E000018, 0x000485A1, 0x425EA1A1, 0x4081A061 }, .{ 0x02C00058, 0x00046562, 0x00670005, 0xE2023000 }, .{ 0x00A00019, 0x00042000, 0x12000000, 0x13D13801 } }) |w| {
        try testing.expect(!repeats(&w));
        try testing.expect(repeats(&.{ w[0], w[1] & ~@as(u32, 3 << 18), w[2], w[3] }));
    }
}

fn isDeadlineArmer(bundle: []const u32) bool {
    const low5 = bundle[0] & 0x1F;
    // S2 classes 000, 101 and 111 are the measured ones; a class-011 store's S1[15] is its e
    // field's low bit and does not arm (479).
    if (low5 == 0x17 and bundle.len >= 3) {
        const cls = bundle[2] >> 29;
        // 1897, 2098 (kits 131, 657, 727, 728): in classes 000 and 101 only x17.cont does, whose S1[31:16] is 0x3100,
        // or 0x3108 with the p8 jump of 922 (2150, kit 658).
        if (cls != 7 and bundle[1] >> 16 & ~@as(u32, 8) != 0x3100) return false;
        return (cls == 0 or cls == 5 or cls == 7) and (bundle[1] >> 15) & 1 == 1;
    }
    if (nextField(bundle)) |next| return next == 0b10;
    // 1983 (kit 688): so does 0x0E; with h[31] = 1 it does not (607).
    if (low5 == 0x0E and bundle.len >= 2) return bundle[0] >> 31 == 0 and (bundle[1] >> 18) & 1 == 0;
    // 479: lde with h[30] = 0 (lde.arm, A0000026) and rop with h[31] = 1 (882000E7, which x17
    // does not execute yet).
    if (bundle.len == 1 and low5 == 0x06 and (bundle[0] >> 30) & 1 == 0) return true;
    // 1581 (kit 437): class 110's cc2c2107 does not arm (its kit halted c0000016 00040007 .. words later), so
    // only 479's class 100 does.
    if (bundle.len == 1 and low5 == 0x07 and bundle[0] >> 29 == 0b100) return true;
    return false;
}

/// 0x00's END, control 6 or 7 (759).
fn isEnd(bundle: []const u32) bool {
    return bundle.len == 7 and bundle[0] & 0x1F == 0 and (bundle[3] & 0x1F == 6 or bundle[3] & 0x1F == 7);
}

fn isHaltBundle(bundle: []const u32) bool {
    if (bundle.len < 3) return false;
    if ((bundle[0] & 0x1F) != 0x17) return false;
    // S2 class 101 is a control bundle; S1[22:20] decides.
    //   011 -> halt       (the tail)
    //   000 -> continue   (no state change, PC falls through)
    if (((bundle[2] >> 29) & 0x7) != 0b101) return false;
    const ctl: u32 = (bundle[1] >> 20) & 0x7;
    return ctl == 0b011;
}

test "a jmp with a mode over 15 lifts the halt deadline (2113)" {
    for (1..32) |mode| try testing.expectEqual(mode > 15, isLoopBranch(&.{0x4000000B | @as(u32, @intCast(mode)) << 21}));
    // jmp mode 8 arms it: ten nops are too many before the halt, unless mode 16 comes first.
    for ([_]u32{ 0x40000005, 0x4000000B | 16 << 21 }, 0..) |second, lifts| {
        const prog = [_]u32{ 0x4000000B | 8 << 21, second } ++ @as([10]u32, @splat(0x40000005)) ++ [_]u32{ 0x00000017, 0x31308000, 0xA0000000 };
        var state = State{};
        defer state.deinit(testing.allocator);
        const got = runLinear(testing.allocator, &state, &prog);
        if (lifts == 1) _ = try got else try testing.expectError(RunError.HaltDeadline, got);
    }
}

test "a bundle's two bits for what follows arm the halt deadline at 10 alone (2125)" {
    const Case = struct { words: []const u32, at: usize, bit: u5 };
    for ([_]Case{
        .{ .words = &.{ 0x80A00010, 0xA80A0000 }, .at = 1, .bit = 18 },
        .{ .words = &.{ 0x090101D1, 0x41841900 }, .at = 1, .bit = 29 },
        .{ .words = &.{ 0x078081D5, 0xC40AA800 }, .at = 1, .bit = 29 },
        .{ .words = &.{ 0x0E0288F4, 0x8406AF00 }, .at = 1, .bit = 25 },
        .{ .words = &.{ 0x9C034359, 0x00080595, 0x52000110, 0x0000002C }, .at = 1, .bit = 18 },
        .{ .words = &.{ 0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005 }, .at = 1, .bit = 18 },
        .{ .words = &.{ 0x00000019, 0x0002A370, 0x42000082, 0xD4000900 }, .at = 2, .bit = 29 },
    }) |c| {
        for (0..4) |v| {
            var w: [4]u32 = undefined;
            @memcpy(w[0..c.words.len], c.words);
            w[c.at] = w[c.at] & ~(@as(u32, 3) << c.bit) | @as(u32, @intCast(v)) << c.bit;
            try testing.expectEqual(v == 2, deadlineLimit(w[0..c.words.len]) != null);
        }
    }
}

test "0x03, 0x04 and 0x17 class 001 jump by the plain jmp's mode, 12 and 15 arming (2126, kits 657, 671, 687)" {
    const Case = struct { words: []const u32, p: u32, on: u8, off: i32 };
    for ([_]Case{
        .{ .words = &.{ 0x00000003, 0x00340000, 0x78940000, 0x0000180A, 0x00020000, 0x01820100 }, .p = 8, .on = 1, .off = 13 },
        .{ .words = &.{ 0x150001C3, 0x00280018, 0x60000000, 0x18000000, 0x00000000, 0x8020A610 }, .p = 2, .on = 0, .off = 10 },
        .{ .words = &.{ 0x609E4004, 0x0044053A, 0x60180000, 0x20000000, 0x00000000, 0x03040000 }, .p = 7, .on = 0, .off = 17 },
        .{ .words = &.{ 0x00008797, 0x5509D007, 0x2203DE00 }, .p = 2, .on = 1, .off = 15 },
    }) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[c.p] = p;
        try executeBundle(testing.allocator, &state, c.words);
        try testing.expectEqual(p == c.on, state.arm_now);
        try testing.expectEqual(if (p == c.on) @as(?i32, c.off) else null, state.pending_jmp_offset);
    };
}

test "0x18 class 010 arms the halt deadline by w1[19:18] = 10 (2112)" {
    try testing.expectEqual(@as(?usize, 7), deadlineLimit(&.{ 0x0100B018, 0xA0081003, 0x40844000, 0x56000001 }));
    for ([_]u32{ 0, 0x40000, 0xC0000 }) |f| try testing.expectEqual(@as(?usize, null), deadlineLimit(&.{ 0x0100B018, 0xA0001003 | f, 0x40844000, 0x56000001 }));
}

test "runLinear walks ldi then halt and stops" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b_ldi = try asm_mod.assembleOne("ldi s3, #0xBEEF");
    const b_halt = try asm_mod.assembleOne("x17.halt");

    var buf: [8]u32 = undefined;
    @memcpy(buf[0..b_ldi.len], b_ldi.slice());
    @memcpy(buf[b_ldi.len .. b_ldi.len + b_halt.len], b_halt.slice());
    const stream = buf[0 .. b_ldi.len + b_halt.len];

    const bundles = try runLinear(testing.allocator, &state, stream);
    try testing.expectEqual(@as(usize, 2), bundles);
    try testing.expectEqual(@as(u32, 0xFFBEEF), state.s[3]); // sign-extended
}

test "runLinear: x17.alu then halt reproduces shl math" {
    // Mini program: pre-load s8 and s2, run ALU, store would follow but
    // we halt right after.  Mirrors own-x17alu-shl's compute path end-to-end.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x246;
    state.s[2] = 1;

    const b_alu = try asm_mod.assembleOne("x17.alu s1, s8, s2, #0, #3");
    const b_halt = try asm_mod.assembleOne("x17.halt");

    var buf: [16]u32 = undefined;
    @memcpy(buf[0..b_alu.len], b_alu.slice());
    @memcpy(buf[b_alu.len .. b_alu.len + b_halt.len], b_halt.slice());

    _ = try runLinear(testing.allocator, &state, buf[0 .. b_alu.len + b_halt.len]);
    try testing.expectEqual(@as(u32, 0x1238), state.s[1]);
}

test "runLinear runs the stop's two-bundle shadow, then halts" {
    // fact 72: an ldi and a st + wr after the stop land, the next
    // pair does not.
    var state = State{};
    defer state.deinit(testing.allocator);

    const b_halt = try asm_mod.assembleOne("x17.halt");
    const b1 = try asm_mod.assembleOne("ldi s1, #0x111");
    const b2 = try asm_mod.assembleOne("ldi s2, #0x222");
    const b3 = try asm_mod.assembleOne("ldi s3, #0x333");

    var buf: [16]u32 = undefined;
    var n: usize = 0;
    for ([_]@TypeOf(b_halt){ b_halt, b1, b2, b3 }) |b| {
        @memcpy(buf[n .. n + b.len], b.slice());
        n += b.len;
    }
    _ = try runLinear(testing.allocator, &state, buf[0..n]);
    try testing.expectEqual(@as(u32, 0x111), state.s[1]);
    try testing.expectEqual(@as(u32, 0x222), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[3]);
}

test "own-st3 reproduces silicon Y writes at lane 2" {
    // own-st3: three stores at r5l1..l3 of OUR syllables;
    // silicon-measured Y:0x100 = 0, Y:0x200 = 2, Y:0x300 = 0 (lanes 1, 2, 3).
    // Our emu runs one lane at a time; replay each lane separately.
    const lane_data = [_]struct { lane: u8, v: u32, addr: u16, expected: u32 }{
        .{ .lane = 1, .v = 0, .addr = 0x100, .expected = 0 },
        .{ .lane = 2, .v = 2, .addr = 0x200, .expected = 2 },
        .{ .lane = 3, .v = 0, .addr = 0x300, .expected = 0 },
    };
    for (lane_data) |ld| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.v[ld.lane] = ld.v;
        state.cur_lane = ld.lane;

        var buf: [32]u8 = undefined;
        const src = try std.fmt.bufPrint(&buf, "st.y Y:0x{x}", .{ld.addr});
        const b = try asm_mod.assembleOne(src);
        try executeBundle(testing.allocator, &state, b.slice());
        try testing.expectEqual(ld.expected, state.getY(ld.addr).?);
    }
}

test "a file with labels and constants runs: bcc over four adds gives s1 = 4" {
    const gpa = testing.allocator;
    const r = try asm_mod.assembleFile(gpa,
        \\.const ADD = 14
        \\        ldi s2, #1
        \\        bcc #0, skip
        \\        alu s1, s1, s2, #ADD
        \\        alu s1, s1, s2, #ADD
        \\        alu s1, s1, s2, #ADD
        \\        alu s1, s1, s2, #ADD
        \\        alu s1, s1, s2, #ADD
        \\        alu s1, s1, s2, #ADD
        \\skip:   alu s1, s1, s2, #ADD
        \\        alu s1, s1, s2, #ADD
        \\        x17.halt
    );
    const words = switch (r) {
        .ok => |w| w,
        .err => return error.TestUnexpectedResult,
    };
    defer gpa.free(words);
    var st: State = .{};
    defer st.deinit(gpa);
    _ = try runLinear(gpa, &st, words);
    try testing.expect(st.halted);
    try testing.expectEqual(@as(u32, 4), st.s[1]);
}

test "profile counts the bundles run at each syllable, jump delay slots included" {
    const gpa = std.testing.allocator;
    const prog = switch (try asm_mod.assembleFile(gpa,
        \\        ldi s4, #2
        \\        ldi s2, #1
        \\loop:   alu s4, s4, s2, #0x10
        \\        ptst p1, s0, #13, #0x0B
        \\        jmp #2, #1, loop
        \\        alu s0, s0, s0, #0
        \\        alu s0, s0, s0, #0
        \\        x17.halt
        \\
    )) {
        .ok => |p| p,
        .err => return error.Assemble,
    };
    defer gpa.free(prog);
    const profile = try gpa.alloc(u64, prog.len);
    defer gpa.free(profile);
    @memset(profile, 0);
    var state = State{ .profile = profile };
    defer state.deinit(gpa);
    const n = try runFrom(gpa, &state, prog, 0, 100);
    var sum: u64 = 0;
    for (profile) |c| sum += c;
    try std.testing.expectEqual(@as(u64, n), sum);
    try std.testing.expectEqual(@as(u64, 3), profile[2]); // the loop body, three passes
}

test "resume_after_wait runs past the 010 stop, its first shadow store lost (fact 986)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.resume_after_wait = true;
    state.e0_known = true;
    state.s[10] = 0x77;
    const b_halt = try asm_mod.assembleOne("x17.halt");
    const b_ldi = try asm_mod.assembleOne("ldi s3, #0x333");
    const pre = [_]u32{ 0x00029DD7, 0x38208000, 0xA0355202, 0x20029DAF, 0x21438000 };
    var buf: [24]u32 = undefined;
    @memcpy(buf[0..pre.len], &pre);
    var n: usize = pre.len;
    @memcpy(buf[n .. n + b_ldi.len], b_ldi.slice());
    n += b_ldi.len;
    @memcpy(buf[n .. n + b_ldi.len], b_ldi.slice());
    n += b_ldi.len;
    @memcpy(buf[n .. n + b_halt.len], b_halt.slice());
    n += b_halt.len;
    for (0..3) |_| {
        buf[n] = 0x40000005;
        n += 1;
    }
    _ = try runLinear(testing.allocator, &state, buf[0..n]);
    try testing.expectEqual(@as(u32, 0x333), state.s[3]);
    try testing.expect(state.halted);
    var it = state.y_mem.valueIterator();
    while (it.next()) |v| try testing.expect(v.* != 0x77);
}

test "800217b6 01180020 ..'s layout runs 800216b6 01180020 ..'s slots (1537's test; 1591 queues plain jumps)" {
    const halt = try asm_mod.assembleOne("x17.halt");
    var buf: [48]u32 = @splat(0x40000005);
    @memcpy(buf[0..3], &[_]u32{ 0x800217B6, 0x01180020, 0x80004400 }); // +0x22 on p6
    @memcpy(buf[3..10], (try asm_mod.assembleOne("x00 { put s9, #0x0 }")).slice());
    @memcpy(buf[10..13], &[_]u32{ 0x800216B6, 0x01180020, 0x80000C00 }); // +6 on p6, slot 2
    buf[13] = (try asm_mod.assembleOne("ldi s3, #1")).slice()[0];
    buf[14] = (try asm_mod.assembleOne("ldi s5, #1")).slice()[0];
    @memcpy(buf[16 .. 16 + halt.len], halt.slice());
    buf[0x22] = (try asm_mod.assembleOne("ldi s4, #1")).slice()[0];
    @memcpy(buf[0x23 .. 0x23 + halt.len], halt.slice());
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[6] = 1;
    _ = try runFrom(testing.allocator, &state, &buf, 0, 64);
    try testing.expectEqual(@as(u32, 1), state.s[3]);
    try testing.expectEqual(@as(u32, 1), state.s[5]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
}

test "a jump in another's delay slot leaves it live: a run of words (1533, mk383)" {
    const wc0000003 = [_]u32{ 0xC0000003, 0x20180001, 0x180E6000, 0xA2800007, 0x00004002, 0x003CE600 };
    const loop = [_]u32{ 0xC0000003, 0x20000001, 0x180E6000, 0x82800007, 0x00004002, 0x001CC000, 0x6A000019, 0x00070816, 0x00022008, 0x27D38000, 0x20F4A070, 0x406E0000 };
    const halt = try asm_mod.assembleOne("x17.halt");
    for ([_]bool{ true, false }) |via_c65| {
        for ([_]u32{ 1, 2, 3, 5 }) |n| {
            var state = State{};
            defer state.deinit(testing.allocator);
            var buf: [32]u32 = undefined;
            var len: usize = 0;
            if (via_c65) {
                @memcpy(buf[0..6], &wc0000003);
                len = 6;
            }
            @memcpy(buf[len .. len + loop.len], &loop);
            len += loop.len;
            @memcpy(buf[len .. len + halt.len], halt.slice());
            len += halt.len;
            state.e[5] = n;
            state.e[3] = 0x12A4;
            state.r[5] = 0x12A0;
            state.a[7] = 0x480;
            for (&state.p) |*p| p.* = 1;
            try state.putY(testing.allocator, 0x12A4, 1);
            try state.putY(testing.allocator, 0x12A2, 0x400);
            try state.putY(testing.allocator, 0x129C, 0xE0);
            _ = try runFrom(testing.allocator, &state, buf[0..len], 0, 200);
            // Through c0000003 20180001 .. the slot pair runs at the first pass and at the exit only.
            try testing.expectEqual(@as(u32, 0xE0), state.readA(7));
            try testing.expectEqual(@as(u32, if (via_c65) 0xFFFE else 0xFFFF), state.e[5]);
            try testing.expectEqual(@as(u32, 0x12A2), state.e[3]);
            try testing.expectEqual(@as(u32, if (via_c65) 0xE0 else 0x400), state.r[8]);
        }
    }
}

test "only a taken jump refetches: a rewrite 10 syllables on runs new when jumped to (1192a, 1193)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt"));
    // p0 reads 1: mode 1 always jumps, mode 3 on p0 jumps, mode 2 on p0 never does (94).
    for ([_]struct { mode: ?u32, s3: u32 }{
        .{ .mode = null, .s3 = 5 }, .{ .mode = 1, .s3 = 7 }, .{ .mode = 3, .s3 = 7 }, .{ .mode = 2, .s3 = 5 },
    }) |c| {
        var prog: [0x110]u32 = @splat(0x40000005);
        const store_end = 0x100 - 11; // 10 syllables between
        prog[store_end - 1] = 0x2007C00F;
        prog[store_end] = 0x20038000 | 5 << 21;
        if (c.mode) |m| prog[store_end + 1] = 0x4000000B | m << 21 | (0x100 - (store_end + 1)) << 5; // jmp q0x100 on p0
        prog[0x100] = 0xCA6000AB; // ldi s3, #5
        @memcpy(prog[0x101 .. 0x101 + halt.slice().len], halt.slice());
        var t = memmap.presetTable(0).?;
        t[13] = 0xC087C1E0;
        var st: State = .{ .map = t };
        defer st.deinit(gpa);
        st.e[1] = 0xF000;
        st.s[5] = 0x00EB;
        _ = try runFrom(gpa, &st, &prog, 0, 10_000);
        try testing.expectEqual(c.s3, st.s[3]);
    }
}

test "a store over P is seen 21 syllables on, not 20 (1191c)" {
    const gpa = testing.allocator;
    // Y:[e1] <- s5: the st.y + wr pair (a two-syllable store).
    const sy = [_]u32{ 0x2007C00F, 0x20038000 | 5 << 21 };
    const halt = (try asm_mod.assembleOne("x17.halt"));
    for ([_]struct { between: usize, s3: u32 }{ .{ .between = 20, .s3 = 5 }, .{ .between = 21, .s3 = 7 }, .{ .between = 60, .s3 = 7 } }) |c| {
        var prog: [0x110]u32 = @splat(0x40000005);
        const store_end = 0x100 - 1 - c.between;
        @memcpy(prog[store_end + 1 - sy.len .. store_end + 1], &sy);
        prog[0x100] = 0xCA6000AB; // ldi s3, #5
        @memcpy(prog[0x101 .. 0x101 + halt.slice().len], halt.slice());
        var t = memmap.presetTable(0).?;
        t[13] = 0xC087C1E0; // Y:0xF000.. onto lane 0 row 0x40 = q 0x100
        var st: State = .{ .map = t };
        defer st.deinit(gpa);
        st.e[1] = 0xF000;
        st.s[5] = 0x00EB; // turns ldi s3, #5 into ldi s3, #7 (CA6000EB)
        _ = try runFrom(gpa, &st, &prog, 0, 10_000);
        try testing.expectEqual(c.s3, st.s[3]);
        try testing.expectEqual(@as(u32, 0xCA6000EB), st.p_patches.get(0x100).?.value);
    }
}

/// A ldi s3, #v + halt program at q (v < 8), for the P-window tests.
fn putLdiHalt(prog: []u32, q: usize, v: u32) !void {
    const halt = try asm_mod.assembleOne("x17.halt");
    prog[q] = 0xCA60000B | v << 5;
    @memcpy(prog[q + 1 .. q + 1 + halt.slice().len], halt.slice());
}

/// A P entry: live, `base` in 0x100-byte units, blocks first..last of 0x80 syllables.
fn pWindow(base: u32, first: u32, last: u32) u32 {
    return 0x8000_0000 | base << 18 | last << 9 | first;
}

test "under the stock table P runs on into X: an arm at q0x4040 runs what the host wrote there (1195)" {
    const gpa = testing.allocator;
    // The halt's shadow fetches past it: nops there, not zeros (which run away, 1184).
    var code: [16]u32 = @splat(0x40000005);
    try putLdiHalt(&code, 0, 5);
    var prog: [0x4000]u32 = @splat(0x40000005);
    var st: State = .{ .map = memmap.presetTable(0).? };
    defer st.deinit(gpa);
    st.cur_prog = &prog;
    // Mode 0's X:a is SRAM 0x10000 + 4a, P's second half: q0x4040 is X:0x10, q0x4042 X:0x1010.
    // Lanes 0 and 1 of that half are X's cells, lanes 2 and 3 Y's halfwords (Y:a at 0x18000 + 2a).
    for (code, 0..) |w, k| {
        const b = memmap.pSramByte(0x4040 + @as(u32, @intCast(k)));
        if (b < 0x18000) {
            try st.hostPutX(gpa, (b - 0x10000) / 4, w);
        } else {
            try st.hostPutY(gpa, (b - 0x18000) / 2, w & 0xFFFF);
            try st.hostPutY(gpa, (b - 0x18000) / 2 + 1, w >> 16);
        }
    }
    try testing.expectEqual(@as(?u32, 0xCA6000AB), st.getX(0x10));
    _ = try runFrom(gpa, &st, &prog, 0x4040, 1000);
    try testing.expectEqual(@as(u32, 5), st.s[3]);
    try testing.expect(st.halted);
}

test "entries 0 and 1 are P windows: fetch moves by 0x40 syllables a base unit, mod 0x8000 (1195)" {
    const gpa = testing.allocator;
    var prog: [0x4000]u32 = @splat(0x40000005);
    try putLdiHalt(&prog, 0, 5);
    try putLdiHalt(&prog, 0x2000, 7);
    for ([_]struct { e: usize, w: u32, s3: u32 }{
        .{ .e = 0, .w = 0, .s3 = 5 }, // stock: q0 is q0
        .{ .e = 0, .w = pWindow(0x80, 0, 0x3F), .s3 = 7 }, // q0 fetches q0x2000
        .{ .e = 1, .w = pWindow(0x80, 0, 0x3F), .s3 = 7 }, // e1 as e0
        .{ .e = 0, .w = pWindow(0x200, 0, 0x3F), .s3 = 5 }, // base 0x200 wraps to q0
        .{ .e = 0, .w = pWindow(0x80, 0, 0x3F) | 0x4000_0000, .s3 = 7 }, // b ignored
    }) |c| {
        var t = memmap.presetTable(0).?;
        t[c.e] = c.w;
        var st: State = .{ .map = t };
        defer st.deinit(gpa);
        _ = try runFrom(gpa, &st, &prog, 0, 1000);
        try testing.expectEqual(c.s3, st.s[3]);
        try testing.expect(st.halted);
    }
}

test "outside every P window, under two, or with a and c set, the program does not run (1195)" {
    const gpa = testing.allocator;
    var prog: [0x4000]u32 = @splat(0x40000005);
    try putLdiHalt(&prog, 0, 5);
    var t = memmap.presetTable(0).?;
    t[0] = pWindow(0, 1, 1); // q0x80..0xFF only
    var st: State = .{ .map = t };
    defer st.deinit(gpa);
    try testing.expectError(RunError.NoFetch, runFrom(gpa, &st, &prog, 0, 1000));
    st.map.?[1] = pWindow(0, 0, 1); // q0 now under e1 alone, q0x80 under both
    _ = try runFrom(gpa, &st, &prog, 0, 1000);
    try testing.expectEqual(@as(u32, 5), st.s[3]);
    try testing.expectError(RunError.RunawayProgram, runFrom(gpa, &st, &prog, 0x80, 1000));
    st.map.?[0] = 0xA000_0000;
    st.s[3] = 0;
    try testing.expectEqual(@as(usize, 0), try runFrom(gpa, &st, &prog, 0, 1000));
    try testing.expect(st.silent_stop and !st.halted);
    try testing.expectEqual(@as(u32, 0), st.s[3]);
}

test "a halt with a second halt 0 or 1 syllables after it never completes (1196)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    for ([_]struct { gap: usize, completes: bool }{
        .{ .gap = 0, .completes = false }, .{ .gap = 1, .completes = false }, .{ .gap = 2, .completes = true }, .{ .gap = 24, .completes = true },
    }) |c| {
        var prog: [0x80]u32 = @splat(0);
        @memset(prog[0..35], 0x40000005);
        prog[0] = 0xCA6000AB; // the mark: ldi s3, #5
        @memcpy(prog[35..38], &halt);
        @memset(prog[38 .. 38 + c.gap], 0x40000005);
        @memcpy(prog[38 + c.gap .. 41 + c.gap], &halt);
        var st: State = .{};
        defer st.deinit(gpa);
        _ = try runFrom(gpa, &st, &prog, 0, 1000);
        try testing.expectEqual(@as(u32, 5), st.s[3]);
        try testing.expectEqual(c.completes, st.halted);
        try testing.expectEqual(!c.completes, st.silent_stop);
    }
}

test "an END in either bundle after a halt never completes (2108, 2109)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    const Case = struct { nops: usize, control: u32, completes: bool };
    for ([_]Case{
        .{ .nops = 0, .control = 6, .completes = false },
        .{ .nops = 1, .control = 6, .completes = false },
        .{ .nops = 2, .control = 6, .completes = true },
        .{ .nops = 0, .control = 0, .completes = true },
        .{ .nops = 0, .control = 7, .completes = false },
        .{ .nops = 1, .control = 7, .completes = false },
    }) |c| {
        var prog: [0x20]u32 = @splat(0x40000005);
        prog[0] = 0xCA6000AB; // ldi s3, #5
        @memcpy(prog[3..6], &halt);
        @memset(prog[6 + c.nops ..][0..7], 0);
        prog[6 + c.nops + 3] = c.control;
        var st: State = .{};
        defer st.deinit(gpa);
        _ = try runFrom(gpa, &st, &prog, 0, 1000);
        try testing.expectEqual(@as(u32, 5), st.s[3]);
        try testing.expectEqual(c.completes, st.halted);
        try testing.expectEqual(!c.completes, st.silent_stop);
    }
}

test "a halt as the second bundle after a halt never completes, however long the first is (2109)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    const lds = [_]u32{ 0x66C04810, 0xB206000C };
    const seven: [7]u32 = @splat(0);
    for ([_][]const u32{ &lds, &seven }) |first| for ([_]bool{ false, true }) |third| {
        var prog: [0x20]u32 = @splat(0x40000005);
        @memcpy(prog[3..6], &halt);
        @memcpy(prog[6..][0..first.len], first);
        @memcpy(prog[6 + first.len + @intFromBool(third) ..][0..3], &halt);
        var st: State = .{};
        defer st.deinit(gpa);
        _ = try runFrom(gpa, &st, &prog, 0, 1000);
        try testing.expectEqual(third, st.halted);
        try testing.expectEqual(!third, st.silent_stop);
    };
}

test "a jump that arms the deadline lands 24 on from an older target (2214, kits 666, 843)" {
    const gpa = testing.allocator;
    // jmp mode 9 to itself at q 4, two slots, the second a jmp that lifts the deadline: it goes on at q 28, past the ldi s2.
    var prog: [40]u32 = @splat(0x40000005);
    const put = struct {
        fn at(p: []u32, q: usize, t: []const u8) !void {
            p[q] = (try asm_mod.assembleOne(t)).slice()[0];
        }
    };
    try put.at(&prog, 4, "jmp #0x9, #0x0, #0x0");
    try put.at(&prog, 5, "jmp #0x10, #0x0, #0x0");
    try put.at(&prog, 27, "ldi s2, #0x1");
    try put.at(&prog, 28, "ldi s3, #0x1");
    @memcpy(prog[30..33], &[_]u32{ 0x00000017, 0x31308000, 0xA0000000 });
    var state = State{};
    defer state.deinit(gpa);
    _ = try runLinear(gpa, &state, &prog);
    try testing.expectEqual([2]u32{ 0, 1 }, state.s[2..4].*);
}

test "a halt in a continuing x17's deadline yields: the next decode arm resumes after it (1196)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    var prog: [0x40]u32 = @splat(0x40000005);
    @memcpy(prog[2..5], &[_]u32{ 0x00000017, 0x328E8000, 0xE4000000 }); // x17.alu s2, s2, s14, #0, #8: continuing
    @memcpy(prog[5..8], &halt);
    prog[8] = 0xCA8000AB; // ldi s4, #5
    prog[9] = 0xCAA0002B; // ldi s5, #1: two syllables before the next halt (1196's gap)
    @memcpy(prog[10..13], &halt);
    prog[0x20] = 0xCA8000EB; // the entry: ldi s4, #7
    @memcpy(prog[0x21..0x24], &halt);
    var st: State = .{};
    defer st.deinit(gpa);
    _ = try arm(gpa, &st, &prog, .{ .decode = 0 }, 1000);
    try testing.expect(st.halted);
    try testing.expectEqual(@as(?usize, 8), st.yield_at);
    st.s[4] = 0;
    _ = try arm(gpa, &st, &prog, .{ .decode = 0x20 }, 1000);
    try testing.expectEqual(@as(u32, 5), st.s[4]); // resumed at q8, not the entry
    try testing.expectEqual(@as(?usize, null), st.yield_at); // q10's halt is plain
    _ = try arm(gpa, &st, &prog, .{ .decode = 0x20 }, 1000);
    try testing.expectEqual(@as(u32, 7), st.s[4]);
    // A pass-1 arm after a yield: undefined.
    _ = try arm(gpa, &st, &prog, .{ .decode = 0 }, 1000);
    try testing.expectError(RunError.ArmAfterYield, arm(gpa, &st, &prog, .pass1, 1000));
}

test "the halt deadline goes on counting where a yield resumes, and a loop branch there lifts it (2137, kit 708)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    for ([_]struct { second: u32, at: usize, ends: bool }{
        .{ .second = 0x40000005, .at = 12, .ends = true },
        .{ .second = 0x40000005, .at = 24, .ends = false },
        .{ .second = 0x4000000B | 16 << 21, .at = 24, .ends = true },
    }) |c| {
        var prog: [0x40]u32 = @splat(0x40000005);
        @memcpy(prog[0..3], &[_]u32{ 0x00000017, 0x31008000, 0x00000000 });
        @memcpy(prog[3..6], &halt);
        prog[8] = c.second;
        @memcpy(prog[c.at..][0..3], &halt);
        var st: State = .{};
        defer st.deinit(gpa);
        _ = try arm(gpa, &st, &prog, .{ .decode = 0 }, 1000);
        const got = arm(gpa, &st, &prog, .{ .decode = 0 }, 1000);
        if (c.ends) _ = try got else try testing.expectError(RunError.HaltDeadline, got);
    }
}

test "every deadline armer yields; a cancelled x18 halts plainly (1196)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    for ([_]struct { armer: []const u32, yields: bool }{
        .{ .armer = &.{ 0x00000017, 0x31008000, 0x00000000 }, .yields = true }, // bare continuing x17
        .{ .armer = &.{ 0x00000018, 0x00000004, 0x0004AC00, 0x00040000 }, .yields = true }, // x18 w2[18]
        .{ .armer = &.{ 0x00000018, 0x00000004, 0x0006AC00, 0x00040000 }, .yields = false }, // cancelled
        .{ .armer = &.{0xA0000026}, .yields = true }, // lde.arm
        .{ .armer = &.{ 0x00000003, 0x0000A000, 0x454A1116, 0x00000002, 0x00040000, 0x00000100 }, .yields = true }, // x03 w2[30]
        .{ .armer = &.{ 0x08000804, 0x00000600, 0x40000000, 0x84800000, 0x001C2844, 0x00404000 }, .yields = true }, // x04 w2[30] (2012)
        .{ .armer = &.{ 0x00000003, 0x0000A000, 0x054A1116, 0x00000002, 0x00040000, 0x00000100 }, .yields = false },
    }) |c| {
        var prog: [0x40]u32 = @splat(0x40000005);
        @memcpy(prog[2 .. 2 + c.armer.len], c.armer);
        const h = 2 + c.armer.len;
        @memcpy(prog[h .. h + 3], &halt);
        var st: State = .{};
        defer st.deinit(gpa);
        _ = try arm(gpa, &st, &prog, .{ .decode = 0 }, 1000);
        try testing.expectEqual(c.yields, st.yield_at != null);
    }
}

test "0x03's controls 0x10, 0x13 and 0x16 lift the halt deadline, 2 and 3 do not (2071, kit 698)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    const armer = [_]u32{ 0x00000018, 0x00000004, 0x0004AC00, 0x00040000 };
    for ([_]struct { control: u32, runs: bool }{
        .{ .control = 0x10, .runs = true }, .{ .control = 0x13, .runs = true }, .{ .control = 0x16, .runs = true },
        .{ .control = 2, .runs = false },   .{ .control = 3, .runs = false },
    }) |c| {
        var prog: [64]u32 = @splat(0x40000005);
        @memcpy(prog[0..4], &armer);
        @memcpy(prog[8..14], &[_]u32{ 0x00000003, 0x00080000, c.control << 27, 0, 0, 0x00004000 });
        @memcpy(prog[50..53], &halt);
        var st = State{};
        defer st.deinit(gpa);
        const ran = runFrom(gpa, &st, &prog, 0, 100);
        if (c.runs) _ = try ran else try testing.expectError(RunError.HaltDeadline, ran);
    }
}

test "0x01's loop branch lifts the halt deadline when it ends within 27 syllables (1900, kit 659)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    const armer = [_]u32{ 0x00000018, 0x00000004, 0x0004AC00, 0x00040000 };
    const branch = [_]u32{ 0x00000001, 9 << 18, 0, 0x00000016, 0, 0, 0 };
    for ([_]struct { gap: usize, runs: bool }{ .{ .gap = 0, .runs = true }, .{ .gap = 16, .runs = true }, .{ .gap = 17, .runs = false } }) |c| {
        var prog: [64]u32 = @splat(0x40000005);
        @memcpy(prog[0..4], &armer);
        @memcpy(prog[4 + c.gap ..][0..7], &branch);
        @memcpy(prog[50..53], &halt);
        var st = State{};
        defer st.deinit(gpa);
        const ran = runFrom(gpa, &st, &prog, 0, 100);
        if (c.runs) _ = try ran else try testing.expectError(RunError.HaltDeadline, ran);
    }
}

test "e0 reads what the bundle before sent an e destination of 0 (2171)" {
    const gpa = testing.allocator;
    const Case = struct { w: []const u32, e0: u32, yd: u32 = 0x55 };
    for ([_]Case{
        // aset0b loads Y:[e2]: into e0 the word, into e3 its address.
        .{ .w = &.{0xA010004B}, .e0 = 0x0A07, .yd = 0x0A07 },
        .{ .w = &.{0xA010064B}, .e0 = 0x1100, .yd = 0x0A07 },
        // yagu steps e3; its counter names nothing.
        .{ .w = &.{ 0x00000014, 0x82600700 }, .e0 = 0xFFFF },
        .{ .w = &.{0x40000005}, .e0 = 0 },
        // 0x0F class 001 beside e4: e2, and with w1[9] its count of e0.
        .{ .w = &.{ 0x8000000F, 0x20040000 }, .e0 = 0x1100 },
        .{ .w = &.{ 0x8000000F, 0x20040200 }, .e0 = 0xFFFF },
    }) |c| {
        var st = State{};
        defer st.deinit(gpa);
        st.yd = 0x55;
        st.e[2] = 0x1100;
        try st.putY(gpa, 0x1100, 0x0A07);
        try bundle_zig.executeBundle(gpa, &st, c.w);
        updateE0(&st, c.w);
        try testing.expectEqual(c.e0, st.e[0]);
        try testing.expectEqual(c.yd, st.yd);
    }
}
