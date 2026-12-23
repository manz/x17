//! x17 Zig emulator, v0.
//!
//! Built to be the CI oracle for the assembler: assemble a program, run it
//! here, diff against the probes' measured Y writes.  Follows the Python
//! model (the Python ISA model) on measured rules but starts fresh
//! on the general shape so isa.toml stays the source of truth.
//!
//! What runs today:
//!   * `ldi`  - 5-bit dest [25:21] into state.s[0..15] (dest mapping: 16..31
//!              -> s(k-16); 0..15 refuse per isa.toml's "OPEN" marker).
//!
//! What waits (and why not yet):
//!   * `st.y` - stores the LANE's data register, not sN; needs lane tracking
//!              before the semantics are honest.
//!   * The bundle sequencer + pc / wedge model.  Today we execute a single
//!              bundle in isolation.
//!   * The x17.* sub-forms.  Needed for any program with x17 in it.

const std = @import("std");
const isa = @import("isa");

/// X or Y memory: the words stored, by address.  Addresses up to 0xFFFF (every mapped one)
/// live in a flat array with a set bitmap, allocated on the first store; any other goes to a map.
/// Its API is the subset of std.AutoHashMapUnmanaged(u32, u32) the emulator and tests use.
pub const Mem = struct {
    cells: ?*Cells = null,
    over: std.AutoHashMapUnmanaged(u32, u32) = .{},
    n: u32 = 0,

    const span = 0x10000;
    const Cells = struct {
        v: [span]u32 = undefined,
        set: std.StaticBitSet(span) = .empty,

        // StaticBitSet.isSet takes the set by value (an 8 KiB copy per call).
        inline fn has(c: *const Cells, a: u32) bool {
            return (c.set.masks[a >> 6] >> @intCast(a & 63)) & 1 != 0;
        }
    };

    pub fn get(m: *const Mem, a: u32) ?u32 {
        if (a >= span) return m.over.get(a);
        const c = m.cells orelse return null;
        return if (c.has(a)) c.v[a] else null;
    }

    pub fn getPtr(m: *Mem, a: u32) ?*u32 {
        if (a >= span) return m.over.getPtr(a);
        const c = m.cells orelse return null;
        return if (c.has(a)) &c.v[a] else null;
    }

    pub fn contains(m: *const Mem, a: u32) bool {
        return m.get(a) != null;
    }

    pub fn put(m: *Mem, gpa: std.mem.Allocator, a: u32, v: u32) error{OutOfMemory}!void {
        if (a >= span) return m.over.put(gpa, a, v);
        const c = m.cells orelse blk: {
            const c = try gpa.create(Cells);
            c.* = .{};
            m.cells = c;
            break :blk c;
        };
        if (!c.has(a)) {
            c.set.set(a);
            m.n += 1;
        }
        c.v[a] = v;
    }

    pub fn remove(m: *Mem, a: u32) bool {
        if (a >= span) return m.over.remove(a);
        const c = m.cells orelse return false;
        if (!c.has(a)) return false;
        c.set.unset(a);
        m.n -= 1;
        return true;
    }

    pub fn count(m: *const Mem) u32 {
        return m.n + m.over.count();
    }

    pub fn deinit(m: *Mem, gpa: std.mem.Allocator) void {
        if (m.cells) |c| gpa.destroy(c);
        m.over.deinit(gpa);
        m.* = undefined;
    }

    pub fn clone(m: *const Mem, gpa: std.mem.Allocator) error{OutOfMemory}!Mem {
        var r: Mem = .{ .n = m.n };
        r.over = try m.over.clone(gpa);
        errdefer r.over.deinit(gpa);
        if (m.cells) |c| {
            const d = try gpa.create(Cells);
            d.* = c.*;
            r.cells = d;
        }
        return r;
    }

    pub const Entry = struct { key_ptr: *const u32, value_ptr: *u32 };

    /// Addresses in the flat span in ascending order, then the others.
    pub const Iterator = struct {
        m: *const Mem,
        bits: ?std.StaticBitSet(span).Iterator(.{}),
        over: std.AutoHashMapUnmanaged(u32, u32).Iterator,
        k: u32 = 0,

        pub fn next(it: *Iterator) ?Entry {
            if (it.bits) |*b| if (b.next()) |a| {
                it.k = @intCast(a);
                return .{ .key_ptr = &it.k, .value_ptr = &it.m.cells.?.v[a] };
            };
            const e = it.over.next() orelse return null;
            return .{ .key_ptr = e.key_ptr, .value_ptr = e.value_ptr };
        }
    };

    pub fn iterator(m: *const Mem) Iterator {
        return .{ .m = m, .bits = if (m.cells) |c| c.set.iterator(.{}) else null, .over = m.over.iterator() };
    }

    pub const KeyIterator = struct {
        inner: Iterator,
        pub fn next(it: *KeyIterator) ?*const u32 {
            return (it.inner.next() orelse return null).key_ptr;
        }
    };

    pub fn keyIterator(m: *const Mem) KeyIterator {
        return .{ .inner = m.iterator() };
    }

    pub const ValueIterator = struct {
        inner: Iterator,
        pub fn next(it: *ValueIterator) ?*u32 {
            return (it.inner.next() orelse return null).value_ptr;
        }
    };

    pub fn valueIterator(m: *const Mem) ValueIterator {
        return .{ .inner = m.iterator() };
    }
};

pub const State = struct {
    /// When set, profile[i] counts the bundles run that start at syllable i.
    profile: ?[]u64 = null,
    /// With profile: profile_first[i] is bundles_total when q i first ran (0: never).
    profile_first: ?[]u64 = null,
    /// Scalar registers s0..s15.  Default zero.
    s: [16]u32 = @splat(0),
    /// Element registers e0..e15.  Default zero.
    e: [16]u32 = @splat(0),
    /// R-file registers R0..R15.  R0 pinned to zero.
    r: [16]u32 = @splat(0),
    /// Per-lane "V" data register: what `st.y` writes to memory.  A program is
    /// one sequential stream laid across four lane images (seq word i in lane
    /// (i // 2) % 4); no parallel execution has been seen, so lanes are storage
    /// as far as anything measured shows.  The lane of the current syllable is
    /// `cur_lane`.  Default zero - tests seed the measured lane values.
    v: [4]u32 = @splat(0),
    /// Which lane the current bundle runs on (0..3).  The ref string calls
    /// this out explicitly for st.y ("the LANE's data register"); other
    /// forms may acquire lane dependence as they port.
    cur_lane: u8 = 0,
    /// 0x16 X index latch (fact 116, 122); null until a bundle sets it.
    x16_xi: ?u32 = null,
    /// Address registers A0..A15: feed X/Y load+store addresses.  Default
    /// zero; seeded via tests or set-up forms that write them.
    a: [32]u32 = @splat(0),
    /// Predicate bits p0..p15 (1-bit each; stored as u8 for ergonomics).
    /// Written by ptst / plog; consumed by psel / jmp / bcc.  Survives
    /// across bundles (measured).
    /// p0 reads 1 (608: ld0e's cond; branch decode treats p<0> as unconditional); a write to
    /// it is unmeasured and refuses.
    p: [16]u8 = .{1} ++ @as([15]u8, @splat(0)),
    /// Y data memory, keyed by address.  Sparse: only addresses the program
    /// writes are present.  Caller inspects via `getY`.
    y_mem: Mem = .{},
    /// X data memory, keyed by address.  Separate bank from Y (measured).
    x_mem: Mem = .{},
    /// Pending branch state.  `jump_delay` counts down bundles until the
    /// jump fires; 0 means no pending jump.  `jump_target` is the syllable
    /// index to resume at when the delay elapses.  sm1 takes TWO delay-slot
    /// bundles (fact 94): the jmp bundle sets delay = 2, the two
    /// following bundles run, then i jumps to `jump_target`.
    jump_delay: u8 = 0,
    /// 1533 (mk383), 1591 (kits 446, 447): a jump issued while another is in flight (in its
    /// delay slots) does not cancel it: both fire, each after its own slots.  The newer one
    /// waits here.
    jump2_delay: u8 = 0,
    jump2_target: usize = 0,
    /// 1326: 649's A0 latch, the previous bundle's result as a tst of A0 reads it; set only by
    /// the words measured to feed it.
    a0_now: u32 = 0,
    a0_prev: u32 = 0,
    /// 1379: the pending jump runs one delay bundle, not two.
    jump_one_slot: bool = false,
    /// 1449: the pending jump lands at once, running no delay bundle (a block modelled whole).
    jump_no_slot: bool = false,
    /// 1379: set by the e6 count of 00000018 88c00050 800380d9 06000000 when it leaves e6 > 0, for
    /// the c0400668 that closes its loop (which clears it).
    loop1379: bool = false,
    /// 1379 (mk155): the pass count 00023a97 0086ca00 80030300 arms for the next c0400668 loop.
    loop1379_count: u32 = 0,
    /// 1380: an e6 count ran since the last c0400668 (its p5 write needs one).
    loop1379_seen: bool = false,
    /// 1381: the next bundle is a taken c0400668's delay slot, whose e writes are dropped.
    slot1381: bool = false,
    jump_target: usize = 0,
    /// Set by a jmp/br/bcc instruction to request a jump.  Measured in
    /// syllables relative to the jmp bundle's own syllable position; null
    /// when no jump requested this bundle.  runLinear consumes it.
    pending_jmp_offset: ?i32 = null,
    /// A loop word without delay slots: syllables from its end back to the next bundle (1777).
    skip_back: usize = 0,
    /// 1320: how many bundles in a row just before this one counted e11 down (the agu10r
    /// 00400010 a0076560 and the 0c000101 x18s); the repeating x18 reads it.
    e11_dec_run: u8 = 0,
    /// 842: set by an x00 with w2[17:14] = 1, w4[4:1] = 2 and w5[3]; until the run halts the
    /// x18 class-000 step + store and ystm bundles execute twice (not the plain step, 1218).
    x00_double: bool = false,
    /// 889: a persistent register no known form writes (0x920D after boot history, 0 in a
    /// measured packet run); read by the class-0A z move.
    z: u32 = 0,
    /// The running bundle's syllable index, for absolute jumps.
    pc: usize = 0,
    /// 888 / 911: set by an x00 call; when its jump fires the bundle after the two delay
    /// bundles becomes `link`, where an x00 return (control 5) resumes.  One level only.
    call_pending: bool = false,
    /// 928: calls land at this base + their field; the arm sets it (decode: +0x988, pass-1: 0).
    call_base: usize = 0,
    /// 1257: a jmp mode-4 call's base, the entry of the arm that started this run (0 under
    /// pass 1), configure-armed packet 0 included (1597).  1042's bare-imm landing was in
    /// RetailOS's own player flow, not modelled.
    call4_base: usize = 0,
    link: ?usize = null,
    /// 1202: a call or return moves A26..A30 to values not yet modelled.  Bit k set: A<k> has
    /// not been written since; a bundle reading it refuses (UndefinedA).
    a_undef: u32 = 0,
    a_undef_read: ?u8 = null,
    /// What last wrote A31: stx through it lands at that pin after x03.agu (1201) and at X:0
    /// after lda (649); after any other write it stays refused.
    a31_by: enum { other, agu, lda } = .other,
    /// A call or return whose jump has not fired yet: A26..A30 move when it does (1202).
    call_pending_moves: bool = false,
    /// The value the last X read left (fact 241).
    xd: u32 = 0,
    /// Whether the last X read returned 0 (24 bits); false from reset, before any X read (1544).
    x_zero: bool = false,
    /// xd as it stood before the running bundle: the multiply's X (fact 161).
    xd_pre: u32 = 0,
    /// Whether the running bundle, and the one before it, read X: a store from s0 right after a
    /// read stores 0 (fact 1175; xld10, x02 and x03.tap0 reads all measured).
    x_read_now: bool = false,
    x_read_last: bool = false,
    /// Whether the running bundle, and the one before it, carried a head immediate (lde, lda,
    /// ldi, rimm): the next bundle sees it as A0 or as an s0 store's value (1206, 1205).
    head_imm_now: bool = false,
    head_imm_last: bool = false,
    /// Whether the running bundle, and the one before it, stored X from a register (1205).
    x_store_now: bool = false,
    x_store_last: bool = false,
    /// The Y read latch yagu loads (fact 100, 105, 110).
    yd: u32 = 0,
    /// Set when runLinear met a stop; a run without one is a wedge on silicon.
    halted: bool = false,
    /// Set by a bundle that stops the program one bundle later (x17e S2[3:0] = 4, fact 448).
    stop_pending: bool = false,
    /// Set by a bundle after which one more bundle runs and the program stops without a halt
    /// (x17 S2 class 101 with S1[22:20] = 010, fact 457).
    wedge_pending: bool = false,
    /// Set by a 0x00 END (control 6 / 7, fact 759): two more bundles run, then the program halts.
    end_pending: bool = false,
    /// 1618 (kit 477): b0a80001 0000a500 .. / 8021a016 02185000 ..'s END lets 18 bundles run, not 759's two.
    end_long: bool = false,
    /// 1623: 40000003 1fc80001 .. / 00000003 3fe8a119 ..'s jr outcome this bundle, read inside a long END's
    /// shadow.
    shadow_jr: enum { none, taken, not_taken } = .none,
    /// Set by 0x00 control 0x08 / 0x0D (315, 768, 769): the next arm is abnormal (OPEN).
    next_arm_parks: bool = false,
    /// Set by a yield, a halt within an armed halt deadline (fact 1196; every armer of 484): the syllable
    /// after that halt, where the next per-packet (+0x98C) arm resumes instead of +0x988's entry.
    /// A plain halt clears it; so does an engine reset.
    yield_at: ?usize = null,
    /// Set by an x17sty stop form (648, 667): the run ends after this bundle, no bundle after
    /// it runs and no completion rises.
    stop_now: bool = false,
    /// 1247: a taken jmp mode 12 / 15 arms the halt deadline (limit 7), set by the bundle.
    arm_now: bool = false,
    /// Set when a run ended at such a stop: the host sees a wedge, not a halt.
    silent_stop: bool = false,
    /// 1254: the stop form with k = 1 under p1 does not end: the engine stays running, cycling
    /// over the stop and its two shadow bundles (+0xC10 0x10000 | q..q+4), with no completion;
    /// a queued packet and a +0x98C arm do not release it, a reset does.  The stop's q.
    spin_at: ?usize = null,
    /// 1259: syllables the runner skips after the current bundle (a stop cycle that ended).
    skip_after: usize = 0,
    /// When set, a bundle refused as UnknownForm is reported here and skipped as a nop instead
    /// of ending the run (`x17 play --trap-list`).  The state after a skip is a guess.
    on_unknown: ?UnknownHook = null,
    /// 1411: extra steps 00000003 00300120 .. leaves for 990281e3 a0000119 ..'s loop (1 entered with p9
    /// clear, 2 with p9 set); 990281e3 a0000119 .. consumes it.
    w990281e3_bump: u2 = 0,
    /// 1411: 990281e3 a0000119 ..'s loop ran after 00000003 00300120 .. entered with p9 set; silicon only
    /// completes when 1e000019 500d0603 ..'s bundle comes next, so any other bundle is refused.
    w990281e3_needs_1e000019: bool = false,
    /// When set, called with each bundle whose alu sub saturated (1209; `x17 play --trace-sat`).
    on_sat: ?UnknownHook = null,
    /// Set by a saturating alu sub while on_sat is set; runFrom reports and clears it.
    sat_now: bool = false,
    /// Bundles run since the latest st.wr bundle completed (fact 804 keys x19.ld on it).
    since_st_wr: u32 = std.math.maxInt(u32),
    /// When set, called before and after each bundle runs (`x17 play --trace`).
    on_bundle: ?BundleHook = null,
    /// When set, X / Y reads are logged here (`x17 play --trace`).
    read_log: ?*ReadLog = null,
    /// When set (an x17i's map, or `x17 play --mode`), the descriptor table the DSP's X and Y
    /// go through (fact 1188): where no live entry, or two of them, cover an address a store is
    /// dropped and a load reads 0.  Null: flat X and Y.
    map: ?asm_mod.memmap.Table = null,
    /// The SRAM behind P, X and Y under a map (facts 1186, 1191), made at the first mapped store.
    /// x_mem / y_mem keep each address's word; a store also rewrites the word of every other X / Y
    /// address over the bytes it wrote, and the P syllables there (`p_patches`).
    sram: ?*Sram = null,
    /// Off while a probe runs a bundle and undoes it (slots.zig): stores touch x_mem / y_mem only.
    sram_track: bool = true,
    /// The table `sram_shared` was worked out for, and whether its lines share SRAM bytes with
    /// each other or with P (else a store has nothing to propagate).
    sram_for: ?asm_mod.memmap.Table = null,
    sram_for_plen: usize = 0,
    sram_shared: bool = false,
    /// P syllables a store rewrote, by q (fact 1191c).
    p_patches: std.AutoHashMapUnmanaged(u32, PPatch) = .{},
    /// Bumped whenever a run starts or leaves straight-line order: the fetch-ahead window refills.
    p_flow: u32 = 0,
    /// The running program (runFrom's syllables): the P bytes X / Y lines can reach.
    cur_prog: []const u32 = &.{},
    /// The last syllable of the running bundle.
    bundle_end: usize = 0,
    /// When set (`x17 play --poison`), X / Y words nothing stored read as junk from this seed.
    poison: ?u64 = null,
    /// When set, X / Y stores are logged here with the word they replace (`x17 play --trace`).
    write_log: ?*WriteLog = null,
    /// runFrom returns Breakpoint before running the bundle at this pc (`x17 play --stop-at`).
    break_at: ?usize = null,
    /// Arrivals at break_at to run through before stopping (`--stop-skip`).
    break_skip: u64 = 0,
    /// `x17 play --override-at`: called once, before the bundle at `at` runs, after `skip`
    /// earlier arrivals there.
    override: ?Override = null,
    /// runFrom returns Breakpoint once this many bundles have run in total (`--stop-after`).
    break_after: ?u64 = null,
    /// Bundles run by every runFrom on this state.
    bundles_total: u64 = 0,
    /// Whether e0, the address entry, is known (fact 466, 468): see updateE0.
    e0_known: bool = false,
    /// The 0x18 class-000 phase T, flipped by w2[17] = 0 (fact 180).
    x18_t: bool = false,

    /// When set, counts X / Y reads of addresses nothing has written (compat runs).
    unset_reads: ?*UnsetReads = null,

    /// The input stream (fact 783): packet bytes the host queued, read MSB first, one bit
    /// stream across packets (784).
    stream: std.ArrayList(u8) = .empty,
    /// Bits of `stream` already read.
    stream_bit: usize = 0,
    /// Of those, the bits passed by byte skips, which the position word leaves out (1829).
    stream_skipped: usize = 0,
    /// Set by the ld0e enable word (783); reads give 0 before it.
    stream_on: bool = false,
    /// Set when a read found too few bits queued: the run stops at that read, which runs
    /// again once the host queues more (784).
    stream_starved: bool = false,
    /// Play's reading of the S1[22:20] = 010 stop (457, 465) as a wait the program's own event
    /// releases (measured runs go past it, fact 986): the run goes on after the two-bundle shadow,
    /// the first shadow bundle's Y stores lost (465).  Off, the run ends there as measured.
    resume_after_wait: bool = false,
    /// Play's packet end (987, 990): a parked x00 ctl 0x0F at this q ends the packet; parks
    /// elsewhere resume after their slots.  Null: every park resumes.
    packet_end_at: ?usize = null,

    pub fn deinit(self: *State, gpa: std.mem.Allocator) void {
        self.y_mem.deinit(gpa);
        self.x_mem.deinit(gpa);
        self.p_patches.deinit(gpa);
        if (self.sram) |sr| gpa.destroy(sr);
        self.stream.deinit(gpa);
    }

    /// The host arms a packet: its bytes join the stream after any still unread (784).
    pub fn queueStream(self: *State, gpa: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}!void {
        try self.stream.appendSlice(gpa, bytes);
    }

    /// Y words are 16 bits (700): a store keeps s[15:0], so only those bits read back.
    /// A<i> as a slot reads it; notes a read of an A a call or return left undefined (1202).
    /// The note writes through a const pointer: every State lives in mutable memory.
    pub inline fn readA(self: *const State, i: anytype) u32 {
        const k: u5 = @intCast(i);
        if (self.a_undef != 0) {
            @branchHint(.cold);
            if (self.a_undef >> k & 1 != 0) @constCast(self).a_undef_read = k;
        }
        return self.a[k];
    }

    pub inline fn setA(self: *State, i: anytype, v: u32) void {
        const k: u5 = @intCast(i);
        if (self.a_undef != 0) {
            @branchHint(.cold);
            self.a_undef &= ~(@as(u32, 1) << k);
        }
        if (k == 31) self.a31_by = .other;
        self.a[k] = v;
    }

    /// 1202: the A registers a call or return moves.
    pub const a_call_moved: u32 = 0x1F << 26;

    pub fn getY(self: *const State, addr: u32) ?u32 {
        if (!self.yMapped(addr)) {
            if (self.read_log) |l| l.add(.y, addr, 0);
            return 0;
        }
        const v = self.y_mem.get(addr) orelse self.pWord(.y, addr);
        if (self.read_log) |l| l.add(.y, addr, v);
        if (v == null) if (self.unset_reads) |u| {
            u.y += 1;
            if (u.first_y == null) u.first_y = addr;
        };
        if (v == null) if (self.poison) |seed| return junk(seed, .y, addr) & 0xFFFF;
        return if (v) |w| w & 0xFFFF else null;
    }

    /// Whether the DSP sees X:[addr] under the current map (facts 961, 1188).
    pub fn xMapped(self: *const State, addr: u32) bool {
        const t = &(self.map orelse return true);
        return asm_mod.memmap.resolve(t, .x, addr) != null;
    }

    /// Whether the DSP sees Y:[addr] under the current map (facts 960, 1188).
    pub fn yMapped(self: *const State, addr: u32) bool {
        const t = &(self.map orelse return true);
        return asm_mod.memmap.resolve(t, .y, addr) != null;
    }

    /// The host's view of Y: what was stored, never logged or poisoned (the host protocol
    /// words are the host's own, not left-over engine state).
    pub fn peekY(self: *const State, addr: u32) ?u32 {
        return if (self.y_mem.get(addr)) |w| w & 0xFFFF else null;
    }

    pub fn getX(self: *const State, addr: u32) ?u32 {
        if (!self.xMapped(addr)) {
            if (self.read_log) |l| l.add(.x, addr, 0);
            return 0;
        }
        const v = self.x_mem.get(addr) orelse self.pWord(.x, addr);
        if (self.read_log) |l| l.add(.x, addr, v);
        if (v == null) if (self.unset_reads) |u| {
            u.x += 1;
            if (u.first_x == null) u.first_x = addr;
        };
        if (v == null) if (self.poison) |seed| return junk(seed, .x, addr) & 0xFFFFFF;
        return v;
    }

    /// A dirty engine, as silicon leaves it for the next configure: every register a
    /// previous run could have left set gets a junk value derived from `seed`, and from now
    /// on an X / Y word nothing stored reads as junk too instead of 0.
    pub fn poisonWith(self: *State, seed: u64) void {
        self.poison = seed;
        for (1..16) |k| self.s[k] = junk(seed, .s, @intCast(k)) & 0xFFFFFF;
        for (0..16) |k| self.e[k] = junk(seed, .e, @intCast(k)) & 0xFFFF;
        for (1..16) |k| self.r[k] = junk(seed, .r, @intCast(k)) & 0xFFFF;
        for (1..32) |k| self.a[k] = junk(seed, .a, @intCast(k)) & 0xFFFF;
        for (1..16) |k| self.p[k] = @intCast(junk(seed, .p, @intCast(k)) & 1);
        for (0..4) |k| self.v[k] = junk(seed, .v, @intCast(k)) & 0xFFFF;
        self.xd = junk(seed, .misc, 0) & 0xFFFFFF;
        self.yd = junk(seed, .misc, 1) & 0xFFFF;
        self.z = junk(seed, .misc, 2) & 0xFFFF;
    }

    pub fn putX(self: *State, gpa: std.mem.Allocator, addr: u32, v: u32) error{OutOfMemory}!void {
        if (!self.xMapped(addr)) return;
        if (self.write_log) |l| l.add(.x, addr, self.x_mem.get(addr));
        try self.x_mem.put(gpa, addr, self.xCellValue(addr, v));
        try self.sramStore(gpa, .x, addr, v);
    }

    /// What X:[addr] keeps of a stored v: a 2-byte cell (b set on an X entry) its low 16 bits,
    /// read back zero-extended (fact 1192b).
    fn xCellValue(self: *const State, addr: u32, v: u32) u32 {
        const t = &(self.map orelse return v);
        const c = memmap.cell(t, .x, addr) orelse return v;
        return if (c.width == 2) v & 0xFFFF else v;
    }

    pub fn putY(self: *State, gpa: std.mem.Allocator, addr: u32, v: u32) error{OutOfMemory}!void {
        if (!self.yMapped(addr)) return;
        if (self.write_log) |l| l.add(.y, addr, self.y_mem.get(addr));
        try self.y_mem.put(gpa, addr, v);
        try self.sramStore(gpa, .y, addr, v);
    }

    /// The host writes X:[addr] (an x17i's data, a seed): kept whether or not the DSP maps the
    /// address, and through the SRAM where it does.
    pub fn hostPutX(self: *State, gpa: std.mem.Allocator, addr: u32, v: u32) error{OutOfMemory}!void {
        try self.x_mem.put(gpa, addr, self.xCellValue(addr, v));
        try self.sramWrite(gpa, .x, addr, v, true);
    }

    /// The host writes Y:[addr], as hostPutX.
    pub fn hostPutY(self: *State, gpa: std.mem.Allocator, addr: u32, v: u32) error{OutOfMemory}!void {
        try self.y_mem.put(gpa, addr, v);
        try self.sramWrite(gpa, .y, addr, v, true);
    }

    /// The host loaded P rows first_row.. : they replace whatever stores left in their SRAM bytes
    /// (rows a sparse pass skips keep theirs).
    pub fn hostLoadedP(self: *State, prog: []const u32, first_row: u32, n_rows: u32) void {
        self.cur_prog = prog;
        for (first_row..first_row + n_rows) |r| for (0..asm_mod.layout.lanes) |l| {
            const q = asm_mod.layout.qOf(@intCast(r), @intCast(l));
            _ = self.p_patches.remove(q);
            const b = memmap.pSramByte(q);
            if (self.sram) |sr| sr.written.setRangeValue(.{ .start = b, .end = b + 4 }, false);
            // X / Y words over these bytes now read the program's (fact 1195: P past q0x3FFF is
            // their SRAM).
            if (self.map) |*t| for (0..4) |k| self.forgetCellAt(t, b + @as(u32, @intCast(k)));
        };
    }

    /// Drop the kept X / Y word whose cell holds SRAM byte b: a read then sees the bytes under it.
    fn forgetCellAt(self: *State, t: *const memmap.Table, b: u32) void {
        for ([_]memmap.Space{ .x, .y }) |sp| {
            for (sp.firstEntry()..@as(usize, sp.lastEntry()) + 1) |i| {
                const e = memmap.decode(t[i]);
                if (!e.live) continue;
                const a = ((b + memmap.sram_bytes - e.origin) % memmap.sram_bytes) / e.width;
                if (a < e.lo or a > e.hi) continue;
                const m = if (sp == .x) &self.x_mem else &self.y_mem;
                _ = m.remove(a);
            }
        }
    }

    /// A mapped store's bytes (fact 1191): 24 bits into a 4-byte cell (byte 3 kept), 16 into a
    /// 2-byte cell, then every other X / Y word and P syllable over those bytes follows.
    fn sramStore(self: *State, gpa: std.mem.Allocator, space: memmap.Space, addr: u32, v: u32) error{OutOfMemory}!void {
        return self.sramWrite(gpa, space, addr, v, false);
    }

    /// A store's bytes into the SRAM: the DSP's per fact 1191, the host's the whole cell.
    fn sramWrite(self: *State, gpa: std.mem.Allocator, space: memmap.Space, addr: u32, v: u32, host: bool) error{OutOfMemory}!void {
        if (!self.sram_track) return;
        const t = &(self.map orelse return);
        // A table whose lines share no bytes, with each other or P, has nothing to propagate:
        // each address's word in x_mem / y_mem is the whole story.
        if (self.sram_for == null or !std.mem.eql(u32, &self.sram_for.?, t) or self.sram_for_plen != self.cur_prog.len) {
            self.sram_for = t.*;
            self.sram_for_plen = self.cur_prog.len;
            self.sram_shared = sharesBytes(t, pSpan(self.cur_prog.len));
        }
        if (!self.sram_shared) return;
        const c = memmap.cell(t, space, addr) orelse return;
        const sr = self.sram orelse blk: {
            const n = try gpa.create(Sram);
            n.* = .{};
            self.sram = n;
            break :blk n;
        };
        const n = if (host) c.width else memmap.storeBytes(c.width);
        for (0..n) |k| {
            const o = (c.off + @as(u32, @intCast(k))) % memmap.sram_bytes;
            sr.bytes[o] = @truncate(v >> @intCast(8 * k));
            sr.written.set(o);
        }
        for ([_]memmap.Space{ .x, .y }) |sp| {
            for (sp.firstEntry()..@as(usize, sp.lastEntry()) + 1) |i| {
                const e = memmap.decode(t[i]);
                if (!e.live) continue;
                var last: ?u32 = null;
                for (0..n) |k| {
                    const b = (c.off + @as(u32, @intCast(k))) % memmap.sram_bytes;
                    const a = ((b + memmap.sram_bytes - e.origin) % memmap.sram_bytes) / e.width;
                    if (a < e.lo or a > e.hi or (sp == space and a == addr) or last == a) continue;
                    last = a;
                    const ac = memmap.cell(t, sp, a) orelse continue;
                    if (ac.off != e.at(a)) continue;
                    try self.refreshWord(gpa, sr, sp, a, ac);
                }
            }
        }
        for (0..n) |k| {
            const b = (c.off + @as(u32, @intCast(k))) % memmap.sram_bytes;
            const q = pQ(b);
            if (q >= self.cur_prog.len) continue;
            const old = if (self.p_patches.get(q)) |pp| pp.value else self.cur_prog[q];
            const sh: u5 = @intCast(8 * (b % 4));
            const new = (old & ~(@as(u32, 0xFF) << sh)) | @as(u32, sr.bytes[b]) << sh;
            try self.p_patches.put(gpa, q, .{ .value = new, .store_end = self.bundle_end, .flow = self.p_flow });
        }
    }

    /// Re-read `sp`:`a`'s word from the SRAM after a store through another line wrote some of its
    /// bytes; bytes nothing stored keep the word's own.
    fn refreshWord(self: *State, gpa: std.mem.Allocator, sr: *const Sram, sp: memmap.Space, a: u32, c: memmap.Cell) error{OutOfMemory}!void {
        const m = if (sp == .x) &self.x_mem else &self.y_mem;
        const old = m.get(a) orelse self.pWord(sp, a) orelse 0;
        var w: u32 = 0;
        for (0..memmap.storeBytes(c.width)) |k| {
            const o = (c.off + @as(u32, @intCast(k))) % memmap.sram_bytes;
            const byte: u32 = if (sr.written.isSet(o)) sr.bytes[o] else (old >> @intCast(8 * k)) & 0xFF;
            w |= byte << @intCast(8 * k);
        }
        try m.put(gpa, a, w);
    }

    /// The word an X / Y read finds where its cell lies over the program's P rows and nothing
    /// stored it (the program's own bytes, as rewritten).
    fn pWord(self: *const State, sp: memmap.Space, a: u32) ?u32 {
        const t = &(self.map orelse return null);
        if (self.cur_prog.len == 0) return null;
        const c = memmap.cell(t, sp, a) orelse return null;
        var w: u32 = 0;
        for (0..memmap.storeBytes(c.width)) |k| {
            const o = (c.off + @as(u32, @intCast(k))) % memmap.sram_bytes;
            const byte: u32 = if (self.sram) |sr| if (sr.written.isSet(o)) sr.bytes[o] else pByte(self, o) orelse return null else pByte(self, o) orelse return null;
            w |= byte << @intCast(8 * k);
        }
        return w;
    }

    /// Logical syllable q of a run over `prog` (runFrom's pc): through the table's P windows
    /// (fact 1195), then `fetch` within the program and `sramSyllable` past it.  Null past the
    /// program where nothing was loaded or stored below q0x4000 (a short program array): x17
    /// ends the run there; above, such zeros run away (fact 1184).
    pub fn syllableAt(self: *const State, prog: []const u32, q: usize) RunError!?u32 {
        const t = &(self.map orelse return if (q < prog.len) self.fetch(prog, q) else null);
        const pq: usize = if (memmap.pStock(t)) blk: {
            if (q >= memmap.p_syllables) return null;
            break :blk q;
        } else switch (memmap.pFetch(t, @intCast(q % memmap.p_syllables))) {
            .at => |a| a,
            .outside, .stopped => return RunError.NoFetch,
            .doubled => return RunError.RunawayProgram,
        };
        if (pq < prog.len) return self.fetch(prog, pq);
        // 1184, 1195: past q0x3FFF, bytes nothing wrote are zeros, and silicon runs away on them.
        return self.sramSyllable(@intCast(pq)) orelse if (pq >= 0x4000) RunError.RunawayProgram else null;
    }

    /// Physical syllable q past the program (fact 1195: P runs on into X / Y SRAM): its bytes as
    /// the X / Y words over them hold them, or null when no byte of it was ever written.
    fn sramSyllable(self: *const State, q: u32) ?u32 {
        const t = &(self.map orelse return null);
        const at = memmap.pSramByte(q);
        var w: u32 = 0;
        var seen = false;
        for (0..4) |k| {
            const b = at + @as(u32, @intCast(k));
            if (self.sram) |sr| if (sr.written.isSet(b)) {
                w |= @as(u32, sr.bytes[b]) << @intCast(8 * k);
                seen = true;
                continue;
            };
            if (self.cellByte(t, b)) |v| {
                w |= v << @intCast(8 * k);
                seen = true;
            }
        }
        return if (seen) w else null;
    }

    /// SRAM byte b as an X / Y word stored over it holds it, if one did.
    fn cellByte(self: *const State, t: *const memmap.Table, b: u32) ?u32 {
        for ([_]memmap.Space{ .x, .y }) |sp| {
            for (sp.firstEntry()..@as(usize, sp.lastEntry()) + 1) |i| {
                const e = memmap.decode(t[i]);
                if (!e.live) continue;
                const a = ((b + memmap.sram_bytes - e.origin) % memmap.sram_bytes) / e.width;
                if (a < e.lo or a > e.hi) continue;
                const c = memmap.cell(t, sp, a) orelse continue;
                if (c.off != e.at(a)) continue;
                const m = if (sp == .x) &self.x_mem else &self.y_mem;
                const word = m.get(a) orelse continue;
                const k = (b + memmap.sram_bytes - c.off) % memmap.sram_bytes;
                return (word >> @intCast(8 * k)) & 0xFF;
            }
        }
        return null;
    }

    /// Syllable q as the next fetch sees it: a store's rewrite once it lies past the fetch-ahead
    /// window (fact 1191c: 21 syllables or more after the store, or after the run left straight-line
    /// order), else the old word.
    pub fn fetch(self: *const State, prog: []const u32, q: usize) u32 {
        if (self.p_patches.count() == 0) return prog[q];
        const pp = self.p_patches.get(@intCast(q)) orelse return prog[q];
        if (pp.flow == self.p_flow and q > pp.store_end and q - pp.store_end - 1 <= fetch_ahead) return prog[q];
        return pp.value;
    }

    /// An executor's X read: also latches xd, the last X word read
    /// (fact 161, 241).
    pub fn readX(self: *State, addr: u32) ?u32 {
        const v = self.getX(addr);
        self.xd = v orelse 0;
        self.x_zero = (v orelse 0) & 0xFFFFFF == 0;
        self.x_read_now = true;
        return v;
    }
};

/// The SRAM P, X and Y share under a map (facts 1186, 1191).
pub const Sram = struct {
    bytes: [memmap.sram_bytes]u8 = @splat(0),
    written: std.StaticBitSet(memmap.sram_bytes) = .empty,
};

/// A P syllable a store rewrote: its new word, and where and when the store ran.
pub const PPatch = struct { value: u32, store_end: usize, flow: u32 };

/// Syllables between a store and a P syllable it rewrote that still run old (fact 1191c: with 20
/// between the old word runs, with 21 the new).
pub const fetch_ahead: usize = 20;

const memmap = asm_mod.memmap;

/// SRAM bytes a program of `len` syllables can hold: P's first half, or all of it past q0x3FFF
/// (fact 1195).
fn pSpan(len: usize) u32 {
    return if (len > 0x4000) memmap.sram_bytes else 0x10000;
}

/// The q of P's SRAM byte `b` (fact 1195: each 64 KB half, lane (b mod 0x10000) / 0x4000, row
/// (b mod 0x4000) / 4).
fn pQ(b: u32) u32 {
    const h = b % 0x10000;
    return 0x4000 * (b / 0x10000) + asm_mod.layout.qOf((h % memmap.lane_bytes) / 4, h / memmap.lane_bytes);
}

/// Whether two live lines of a table, or a line and P's SRAM, cover a common byte.
fn sharesBytes(t: *const memmap.Table, p_bytes: u32) bool {
    var spans: [memmap.entries][2]u32 = undefined;
    var n: usize = 0;
    for (t, 0..) |w, i| {
        if ((memmap.spaceOf(i) orelse .p) == .p) continue;
        const e = memmap.decode(w);
        if (!e.live) continue;
        const lo = e.at(e.lo);
        const len = e.width * (e.hi - e.lo + 1);
        if (lo + len > memmap.sram_bytes or lo < p_bytes) return true; // wraps, or reaches P
        for (spans[0..n]) |sp| if (lo < sp[0] + sp[1] and sp[0] < lo + len) return true;
        spans[n] = .{ lo, len };
        n += 1;
    }
    return false;
}

fn pByte(st: *const State, b: u32) ?u32 {
    const q = pQ(b);
    if (q >= st.cur_prog.len) return null;
    return (st.fetch(st.cur_prog, q) >> @intCast(8 * (b % 4))) & 0xFF;
}

const JunkKind = enum(u8) { x, y, s, e, r, a, p, v, misc };

/// splitmix64 over (seed, kind, index): fixed per seed, unrelated across kinds and indices.
fn junk(seed: u64, kind: JunkKind, i: u32) u32 {
    var z = seed +% (@as(u64, @backingInt(kind)) << 32 | i) *% 0x9E3779B97F4A7C15;
    z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
    z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
    return @truncate(z ^ (z >> 31));
}

/// X / Y reads of never-written addresses (and OPEN p skips), counted while `State.unset_reads` is set.
pub const UnsetReads = struct {
    x: u64 = 0,
    y: u64 = 0,
    first_x: ?u32 = null,
    first_y: ?u32 = null,
    /// x18 class-011 p writes left alone because their compare is OPEN (776).
    open_p: u64 = 0,
};

/// st paired with its wr second ([31:29] = 001 or 011, [16:15] = 11; 899).
fn isStWr(slice: []const u32) bool {
    return slice.len == 2 and slice[0] & 0x1F == 0x0F and slice[0] >> 29 == 1 and stSecond(slice[1]) and (slice[1] >> 15) & 3 == 3;
}

/// A word st takes as its second: class 001 or 011 (765, 899).  Another st head (low5 0x0F)
/// is x17's back-to-back store shorthand (the own-st3 gates; on silicon each has its own
/// second, 899), so it is not taken.
fn stSecond(w: u32) bool {
    return (w >> 29 == 0b001 or w >> 29 == 0b011) and w & 0x1F != 0x0F;
}

pub const BundlePhase = enum { before, after };
pub const Override = struct { at: usize, skip: u64, ctx: *anyopaque, f: *const fn (ctx: *anyopaque, state: *State) void };

pub const BundleHook = struct { ctx: *anyopaque, f: *const fn (ctx: *anyopaque, phase: BundlePhase, pc: usize, bundle: []const u32) void };

/// The X / Y reads of one bundle, in order; past `items.len` only counted.
pub const ReadLog = struct {
    pub const Bank = enum { x, y };
    pub const Read = struct { bank: Bank, addr: u32, value: ?u32 };
    items: [32]Read = undefined,
    n: usize = 0,

    pub fn add(self: *ReadLog, bank: Bank, addr: u32, value: ?u32) void {
        if (self.n < self.items.len) self.items[self.n] = .{ .bank = bank, .addr = addr, .value = value };
        self.n += 1;
    }

    pub fn reads(self: *const ReadLog) []const Read {
        return self.items[0..@min(self.n, self.items.len)];
    }
};

/// The X / Y stores of one bundle, in order, with the word each replaced; past `items.len` only counted.
pub const WriteLog = struct {
    pub const Write = struct { bank: ReadLog.Bank, addr: u32, old: ?u32 };
    items: [32]Write = undefined,
    n: usize = 0,

    pub fn add(self: *WriteLog, bank: ReadLog.Bank, addr: u32, old: ?u32) void {
        if (self.n < self.items.len) self.items[self.n] = .{ .bank = bank, .addr = addr, .old = old };
        self.n += 1;
    }

    pub fn writes(self: *const WriteLog) []const Write {
        return self.items[0..@min(self.n, self.items.len)];
    }
};

pub const RunError = error{
    UnknownForm,
    /// 1202: a read of A26..A30 after a call or return moved them, before a rewrite.
    UndefinedA,
    LdiDestOpen, // ldi dest = 2..15 (marked OPEN in isa.toml)
    OutOfMemory,
    UnknownBundleLength,
    RunawayProgram,
    /// A halt too far after the latest armer never completes (fact 98, 477, 484).
    HaltDeadline,
    /// The arm after a 0x08 / 0x0D: abnormal, what runs OPEN (315, 768, 769).
    Parked,
    /// State.break_at or State.break_after reached; the bundle at state.pc has not run.
    Breakpoint,
    /// A +0x984 arm after a yield (fact 1196): it stores nothing and never completes in most
    /// layouts, with no rule known.
    ArmAfterYield,
    /// The pc left the table's P windows (fact 1195): what silicon fetches is undefined (the run
    /// ends or runs away).
    NoFetch,
};

/// Execute one bundle (1..7 syllables) against `state`.  Dispatches by
/// classifying the HEAD syllable with `isa.classify`.  Unknown or
/// not-yet-modelled forms return `UnknownForm` so the caller can tell.
/// isa.toml forms executeBundle serves by bit pattern before classify, or refuses (unmodelled).
const pattern_forms = [_][]const u8{ "bcc", "br", "jmp", "loop", "mv", "param", "pc14", "st1", "win32", "wr", "xst", "yagu", "ypair", "yrm", "ystm", "ytst", "zero" };

const Handler = *const fn (std.mem.Allocator, *State, []const u32) RunError!void;

/// A handler that reads only the head syllable.
fn onHead(comptime f: fn (std.mem.Allocator, *State, u32) RunError!void) Handler {
    return struct {
        fn run(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
            return f(gpa, state, bundle[0]);
        }
    }.run;
}

/// A head-only handler with no memory writes.
fn onHeadNoAlloc(comptime f: fn (*State, u32) RunError!void) Handler {
    return struct {
        fn run(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
            _ = gpa;
            return f(state, bundle[0]);
        }
    }.run;
}

/// The forms isa.classify names, after the bit-pattern rows in executeBundle.
/// Word-exact match against a comptime word list: length and head first, so a miss costs a
/// compare or two (the hooks run on every bundle).
inline fn wordsEq(a: []const u32, comptime b: []const u32) bool {
    if (a.len != b.len or a[0] != b[0]) return false;
    for (a[1..], b[1..]) |x, y| if (x != y) return false;
    return true;
}

/// named_forms resolved per isa.forms index once, so a slot dispatch is an array load, not a
/// string lookup.
const form_handlers: [isa.forms.len]?Handler = blk: {
    @setEvalBranchQuota(100000);
    var t: [isa.forms.len]?Handler = undefined;
    for (isa.forms, 0..) |f, i| t[i] = named_forms.get(f.name);
    break :blk t;
};

const named_forms = std.StaticStringMap(Handler).initComptime(.{
    .{ "ldi", onHead(execLdi) },
    .{ "rli", onHead(execRli) },
    .{ "rop", onHead(execRop) },
    .{ "lde", onHead(execLde) },
    .{ "ld0e", @as(Handler, execLd0e) },
    .{ "stx", onHead(execStx) },
    .{ "dld", onHeadNoAlloc(execDld) },
    .{ "ldy", onHead(execLdy) },
    .{ "ldy.r", onHead(execLdy) },
    .{ "ptst", onHead(execPtst) },
    .{ "plog", onHead(execPlog) },
    .{ "st.y", @as(Handler, execStY) },
    .{ "alu", onHead(execAlu) },
    .{ "x17", @as(Handler, execX17) },
    .{ "x19", @as(Handler, execX19) },
    .{ "alu11", @as(Handler, execAlu11) },
    .{ "agu10r", @as(Handler, execAgu10r) },
});

/// Where an x00 control 5 return lands with no call in flight (fact 1103).
pub const empty_link: usize = 0x2FB;

pub fn executeBundle(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    // 1381: the delay slot of a taken c0400668 runs, but its e writes do not land (the loop's
    // stores kept walking from the body's e3 on silicon; the slot's e3 only showed after the
    // fall-through run of the same bundle).
    if (state.slot1381) {
        state.slot1381 = false;
        const e_keep = state.e;
        try executeSlots(gpa, state, bundle);
        state.e = e_keep;
    } else {
        const patch = noiseShaping(state, bundle);
        if (patch == null or !patch.?.own) try executeSlots(gpa, state, bundle);
        if (patch) |tp| {
            tp.apply(state);
            if (tp.x) |c| try state.putX(gpa, c.a, c.v & M24);
        }
    }
    try afterSlots(state, bundle);
    // 1202: a slot read an A that a call or return moved to a value not yet modelled.
    if (state.a_undef_read != null) {
        state.a_undef_read = null;
        return RunError.UndefinedA;
    }
}

/// Register writes of one word of the noise-shaping block, computed before the word runs and landed after it:
/// over the generic decode's, or alone (`own`) where that decode refuses the word.
const NoisePatch = struct {
    const Write = struct { bank: enum { s, e, r, a, p }, k: u5, v: u32 };
    w: [8]Write = undefined,
    n: usize = 0,
    own: bool = false,
    jump: ?i32 = null,
    /// A store the generic decode takes from another register.
    x: ?struct { a: u32, v: u32 } = null,
    /// The generic decode's jump does not happen.
    stay: bool = false,
    /// Syllables from this word's end back to the next one, with no delay slots.
    back: usize = 0,

    fn put(self: *NoisePatch, bank: @FieldType(Write, "bank"), k: u5, v: u32) void {
        self.w[self.n] = .{ .bank = bank, .k = k, .v = v };
        self.n += 1;
    }

    fn apply(self: *const NoisePatch, state: *State) void {
        for (self.w[0..self.n]) |w| switch (w.bank) {
            .s => state.s[w.k] = w.v & M24,
            .e => state.e[w.k] = w.v & 0xFFFF,
            .r => state.r[w.k] = w.v & 0xFFFF,
            .a => state.setA(w.k, w.v & 0xFFFF),
            .p => state.p[w.k] = @intCast(w.v),
        };
        state.skip_back = self.back;
        if (self.stay) state.pending_jmp_offset = null;
        if (self.jump) |j| state.pending_jmp_offset = j;
    }
};

/// 1777 (kit 606's words alone, ck160 / ck161 on the route): what 00000001 1bbaa01b .. to 4031100a's words
/// write, and 1780's store in the transform and 1781's window shape.
fn noiseShaping(state: *const State, bundle: []const u32) ?NoisePatch {
    var t: NoisePatch = .{};
    const s = &state.s;
    const e = &state.e;
    const r = &state.r;
    const count = struct {
        /// A counter's step down and its flag: p<k> <- (new e > 0, signed 16).
        fn down(tp: *NoisePatch, st: *const State, k: u5, p: u5) void {
            const v = (st.e[k] -% 1) & 0xFFFF;
            tp.put(.e, k, v);
            tp.put(.p, p, @intFromBool(sx16(v) > 0));
        }
        fn load(st: *const State, a: u32) u32 {
            return (st.getX(a & 0xFFFF) orelse 0) & M24;
        }
        /// The filter's state is a ring: an index at or past its length (R7 / R10) wraps.
        fn ring(a: u32, len: u32) u32 {
            return if (a >= len) a -% len else a;
        }
        /// a shifted left by n, right with its sign when n < 0.
        fn shift(a: u32, n: u32) u32 {
            const k: u5 = @intCast(@min(@abs(sx24(n)), 24));
            return @bitCast(if (sx24(n) < 0) sx24(a) >> k else sx24(a) << k);
        }
        /// The 48-bit accumulator: s1:s10 + 2 * s2 * s4.
        fn mac(st: *const State) u64 {
            const acc = @as(i64, sx24(st.s[1])) << 24 | (st.s[10] & M24);
            return @bitCast(acc + 2 * @as(i64, sx24(st.s[2])) * sx24(st.s[4]));
        }
    };
    switch (bundle[0]) {
        0x00000001 => {
            if (wordsEq(bundle, &.{ 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143, 0x00000000, 0xC2000110, 0x21000000 })) {
                // 00000001 1bbaa01b ..: e6 <- s1 * s2, twice the rate index on the route.
                t.put(.e, 6, s[1] *% s[2]);
            } else return null;
        },
        0x4E000019 => {
            if (wordsEq(bundle, &.{ 0x4E000019, 0x00061215, 0x89CD2000, 0x21B08000 })) {
                // 4e000019 00061215 ..: p9 clear.  Its test is OPEN.
                t.put(.p, 9, 0);
            } else return null;
        },
        0x38001801 => {
            if (wordsEq(bundle, &.{ 0x38001801, 0x0002A585, 0xE8010000, 0x00000020, 0x00000000, 0xC3000910, 0x35001002 })) {
                // 38001801 0002a585 ..: e10 <- s3 * s5, p4 clear (its test OPEN).
                t.put(.e, 10, s[3] *% s[5]);
                t.put(.p, 4, 0);
            } else return null;
        },
        0x3897D001 => {
            if (wordsEq(bundle, &.{ 0x3897D001, 0x0072A525, 0xD8010000, 0x0050002F, 0x00000000, 0xC2000920, 0x31000000 })) {
                // 3897d001 0072a525 ..: e10 <- R7 + 0x12FA (the coefficients), A5 <- s1 * s3.  With p all 1 it jumped
                // (OPEN).
                t.own = true;
                t.put(.e, 10, r[7] +% 0x12FA);
                t.put(.a, 5, s[1] *% s[3]);
            } else return null;
        },
        0x00000003 => {
            if (wordsEq(bundle, &.{ 0x00000003, 0x20006800, 0x81820284, 0x000388C1, 0x00000100, 0x00001400 })) {
                // 00000003 20006800 .. (kit 607): s1:s2 <- s1:s10 + 2 * s2 * s4, A1 steps round R7, A2 <- A6 + it.
                t.own = true;
                const acc = count.mac(state);
                t.put(.s, 1, @truncate(acc >> 24));
                t.put(.s, 2, @truncate(acc));
                t.put(.a, 1, count.ring(state.readA(1) +% 1, r[7]));
                t.put(.a, 2, state.readA(6) +% count.ring(state.readA(1) +% 1, r[7]));
            } else if (wordsEq(bundle, &.{ 0x00000003, 0x00000000, 0x00800000, 0x63D01405, 0x2FD80006, 0x02B00100 })) {
                // 00000003 00000000 ..: e12 <- e7 - 1, R10 <- Y:[e12], A5 += R10 + 0x17EC (the sine table's middle).
                t.own = true;
                t.put(.e, 12, e[7] -% 1);
                t.put(.r, 10, state.getY(e[12]) orelse 0);
                t.put(.a, 5, state.readA(5) +% r[10] +% 0x17EC);
            } else if (wordsEq(bundle, &.{ 0x00000003, 0x00000000, 0x01400000, 0x38481806, 0x28A80000, 0x00200100 })) {
                // 1005: A6 += 0x1454.
                t.put(.a, 6, state.readA(6) +% 0x1454);
            } else return null;
        },
        0x00000002 => {
            if (wordsEq(bundle, &.{ 0x00000002, 0x00000150, 0x00002000, 0x56380000, 0x00004006, 0x00001800 })) {
                // 00000002 00000150 ..: e10 += 1, e12 counts down on p1.
                t.put(.e, 10, e[10] +% 1);
                count.down(&t, state, 12, 1);
            } else return null;
        },
        0x50810017 => {
            if (wordsEq(bundle, &.{ 0x50810017, 0x20000000, 0x41FE860E })) {
                // 50810017 20000000 ..: A2 <- A5 + R7, back to 00000002 00000150 .. on p1 (1762's fields).
                t.own = true;
                t.put(.a, 2, state.readA(5) +% r[7]);
                if (state.p[1] != 0) t.jump = -6;
            } else return null;
        },
        0x80600010 => {
            if (wordsEq(bundle, &.{ 0x80600010, 0x61640000 })) {
                // 80600010 61640000: s3 <- X:[A2].
                t.put(.s, 3, count.load(state, state.readA(2)));
            } else return null;
        },
        0x0C600010 => {
            if (wordsEq(bundle, &.{ 0x0C600010, 0x6184B860 })) {
                // 0c600010 6184b860: R7 and A6 <- 0.
                t.put(.r, 7, 0);
                t.put(.a, 6, 0);
            } else return null;
        },
        0x9C22A014 => {
            if (wordsEq(bundle, &.{ 0x9C22A014, 0x42000A12 })) {
                // 9c22a014 42000a12: A5 <- #0x1500.
                t.put(.a, 5, 0x1500);
            } else return null;
        },
        0x110518C3 => {
            if (wordsEq(bundle, &.{ 0x110518C3, 0x013C0000, 0x19400000, 0x00001406, 0x28A80000, 0x00024100 })) {
                // 110518c3 013c0000 ..: A5 <- A6 + 0x1454, s10 <- 0 (a product's high half: OPEN).
                t.own = true;
                t.put(.s, 10, 0);
                t.put(.a, 5, state.readA(6) +% 0x1454);
            } else return null;
        },
        0x0A028A8F => {
            if (wordsEq(bundle, &.{ 0x0A028A8F, 0xA00B8050 })) {
                // 0a028a8f a00b8050: e10 <- e7.
                t.put(.e, 10, e[7]);
            } else return null;
        },
        0x60898017 => {
            if (wordsEq(bundle, &.{ 0x60898017, 0x140A0140, 0x400001DC })) {
                // 60898017 140a0140 ..: R14 <- e10 - 1, e10 -= 1.
                t.own = true;
                t.put(.e, 10, e[10] -% 1);
                t.put(.r, 14, e[10] -% 1);
            } else return null;
        },
        0x70000019 => {
            if (wordsEq(bundle, &.{ 0x70000019, 0x76007818, 0x00002000, 0x4E030A2A })) {
                // 70000019 76007818 ..: R15 <- e7 - R14, A3 <- A6 + 0x1455.
                t.own = true;
                t.put(.r, 15, e[7] -% r[14]);
                t.put(.a, 3, state.readA(6) +% 0x1455);
            } else return null;
        },
        0x08A00014 => {
            if (wordsEq(bundle, &.{ 0x08A00014, 0xC2000648 })) {
                // 08a00014 c2000648: A9 <- A2 + A6.
                t.put(.a, 9, state.readA(2) +% state.readA(6));
            } else return null;
        },
        0x0000D000 => {
            if (wordsEq(bundle, &.{ 0x0000D000, 0x00940000, 0x104C0000, 0xE0E000A3, 0x29020001, 0x06000002, 0x0000800A })) {
                // 0000d000 00940000 ..: A14 <- A5 + R9, s8 <- X:[A19].
                t.put(.a, 14, state.readA(5) +% r[9]);
                t.put(.s, 8, count.load(state, state.readA(19)));
            } else return null;
        },
        0x00000019 => {
            if (wordsEq(bundle, &.{ 0x00000019, 0x0CFC7800, 0x00002400, 0x60210A2A })) {
                // 00000019 0cfc7800 ..: R15 += A2.
                t.put(.r, 15, r[15] +% state.readA(2));
            } else return null;
        },
        0xC0000015 => {
            if (wordsEq(bundle, &.{ 0xC0000015, 0xA56F7584 })) {
                // c0000015 a56f7584: s11 <- X:[A19], e14 counts down on p2.
                t.put(.s, 11, count.load(state, state.readA(19)));
                count.down(&t, state, 14, 2);
            } else return null;
        },
        0xA4000017 => {
            if (wordsEq(bundle, &.{ 0xA4000017, 0x2002A004, 0xC0106001 })) {
                // a4000017 2002a004 ..: A9 -= 1.
                t.put(.a, 9, state.readA(9) -% 1);
            } else return null;
        },
        0x1E000019 => {
            if (wordsEq(bundle, &.{ 0x1E000019, 0x80078807, 0x00DC0000, 0x00070040 })) {
                // 1e000019 80078807 ..: A14 += 1, s8 <- -s8 (kit 607).
                t.put(.a, 14, state.readA(14) +% 1);
                t.put(.s, 8, sub1613(0, s[8]));
            } else return null;
        },
        0x08412014 => {
            if (wordsEq(bundle, &.{ 0x08412014, 0xC2000510 })) {
                // 08412014 c2000510: A2 += A5 + R9 (1772's word, another band pointer).
                t.put(.a, 2, state.readA(2) +% state.readA(5) +% r[9]);
            } else return null;
        },
        0xC0000003 => {
            if (wordsEq(bundle, &.{ 0xC0000003, 0x20006800, 0x01828284, 0x060508C1, 0x00006D26, 0x00141402 })) {
                // c0000003 20006800 .. (kit 607): s1:s10 += 2 * s2 * s4, s4 <- X:[A3], A1 steps round R10, A2 <- A6 + it, e12
                // counts down on p4.
                t.own = true;
                const acc = count.mac(state);
                t.put(.s, 1, @truncate(acc >> 24));
                t.put(.s, 10, @truncate(acc));
                t.put(.s, 4, count.load(state, state.readA(3)));
                t.put(.a, 1, count.ring(state.readA(1) +% 1, r[10]));
                t.put(.a, 2, state.readA(6) +% count.ring(state.readA(1) +% 1, r[10]));
                // p4 stays set at e12 = 0 for one more pass (INFERRED: ck161's e12 0xFFFF, A3 0x118B).
                t.put(.e, 12, e[12] -% 1);
                t.put(.p, 4, @intFromBool(sx16(e[12]) > 0));
            } else if (wordsEq(bundle, &.{ 0xC0000003, 0x20000001, 0xB00E8000, 0x83800007, 0x00004003, 0x001D0000 })) {
                // c0000003 20000001 ..: A7 += 1, e7 counts down on p4; again while the old p4 is set.
                if (state.p[4] != 0) t.jump = 0 else t.stay = true;
                t.put(.a, 7, state.readA(7) +% 1);
                count.down(&t, state, 7, 4);
            } else if (wordsEq(bundle, &.{ 0xC0000003, 0x1F140070, 0x1D8C0000, 0x60700000, 0x00002840, 0x0A548002 })) {
                // c0000003 1f140070 ..: s8 <- X:[A3], e14 <- e12, R14 and A6 <- R9.  Back to 72028a8c on p2
                // (w1[28:18], 8480b1f9 9f680002 ..'s field).
                t.own = true;
                if (state.p[2] != 0) t.jump = -0x3B;
                t.put(.s, 8, count.load(state, state.readA(3)));
                t.put(.e, 14, e[12]);
                t.put(.r, 14, r[9]);
                t.put(.a, 6, r[9]);
            } else return null;
        },
        0xA8000004 => {
            if (wordsEq(bundle, &.{ 0xA8000004, 0x003005CB, 0x60000000, 0x00000000, 0x00000000, 0x01000000 })) {
                // 1016: e7 <- R5; on p9 clear past 1021's clamp of the start band (ck161: R9 stays 12, line 0x38).
                t.put(.e, 7, r[5]);
                if (state.p[9] == 0) t.jump = 0xC;
            } else return null;
        },
        0x9C000012 => {
            if (wordsEq(bundle, &.{ 0x9C000012, 0xE3906003 })) {
                // 1022: e12 counts down on p1.
                count.down(&t, state, 12, 1);
            } else return null;
        },
        0xD13271AC => {
            if (wordsEq(bundle, &.{0xD13271AC})) {
                // d13271ac: R10 <- A7 - R9, p9 <- (A7 > R9); > or >= is OPEN.
                t.own = true;
                t.put(.r, 10, state.readA(7) -% r[9]);
                t.put(.p, 9, @intFromBool(state.readA(7) > r[9]));
            } else return null;
        },
        0x9C023036 => {
            if (wordsEq(bundle, &.{ 0x9C023036, 0x00750303, 0xE6E28000 })) {
                // 9c023036 00750303 ..: A7 <- #0x1181.
                t.put(.a, 7, 0x1181);
            } else return null;
        },
        0x0E818335 => {
            if (wordsEq(bundle, &.{ 0x0E818335, 0xA20BB800 })) {
                // 0e818335 a20bb800: s3 <- its leading zeros, e7 counts down on p1.
                t.put(.s, 3, @clz(@as(u24, @truncate(s[3]))));
                count.down(&t, state, 7, 1);
            } else return null;
        },
        0x054098D5 => {
            if (wordsEq(bundle, &.{ 0x054098D5, 0xA20BB800 })) {
                // 1057 (kit 607): s1 <- s1 shifted left by s3, right with its sign when s3 < 0; e7 counts down on p1.
                t.put(.s, 1, count.shift(s[1], s[3]));
                count.down(&t, state, 7, 1);
            } else return null;
        },
        0x80000036 => {
            if (wordsEq(bundle, &.{ 0x80000036, 0x50040003, 0x40010082 })) {
                // 1078: R8 <- 1, A7 <- A8 + R9.
                t.own = true;
                t.put(.r, 8, 1);
                t.put(.a, 7, state.readA(8) +% r[9]);
            } else return null;
        },
        0xFFFFF9C2 => {
            if (wordsEq(bundle, &.{ 0xFFFFF9C2, 0x00000087, 0x00026000, 0x00380000, 0x00000000, 0xC5440824 })) {
                // 1084: A1 <- 0xFFFF, p3 clear.
                t.put(.a, 1, 0xFFFF);
                t.put(.p, 3, 0);
            } else return null;
        },
        0x28000004 => {
            if (wordsEq(bundle, &.{ 0x28000004, 0x00000586, 0x01820000, 0x000514C1, 0x00000000, 0x01000000 })) {
                // 28000004 00000586 ..: e12 <- R5, A1 steps round R7, A5 <- A6 + it.  1790: the step wraps as c0000003 20006800 ..'s and
                // 00000003 20006800 ..'s do, so the filter's oldest output is read inside the ring (silicon's TNS
                // output on packet 4; which of the equal R5, R7, R10 bounds it is INFERRED).
                const at = count.ring((state.readA(1) +% 1) & 0xFFFF, r[7]);
                t.put(.e, 12, r[5]);
                t.put(.a, 1, at);
                t.put(.a, 5, state.readA(6) +% at);
            } else return null;
        },
        0x44423030 => {
            if (wordsEq(bundle, &.{ 0x44423030, 0x61648001 })) {
                // 1094: s2 <- X:[A5].
                t.put(.s, 2, count.load(state, state.readA(5)));
            } else return null;
        },
        0x00001002 => {
            if (wordsEq(bundle, &.{ 0x00001002, 0x00000000, 0x06C06000, 0x00000000, 0x000EC908, 0x00904200 })) {
                // 00001002 00000000 ..: s2 <- X:[A7], the rate index.
                t.put(.s, 2, count.load(state, state.readA(7)));
            } else return null;
        },
        0x9441E152 => {
            if (wordsEq(bundle, &.{ 0x9441E152, 0xA4000001 })) {
                // 9441e152 a4000001: p2 <- (e10 > 0, signed): another coefficient to go.
                t.put(.p, 2, @intFromBool(sx16(e[10]) > 0));
            } else return null;
        },
        0x48000019 => {
            if (wordsEq(bundle, &.{ 0x48000019, 0x07000570, 0x03800000, 0x41200A2A })) {
                // 48000019 07000570 ..: A19 <- R15 + 0x1454, the next reflection coefficient's cell (INFERRED: ck161's s8
                // at 1e000019 80078807 .. is a + k2 * a, k2 at 0x1470; the kits' dump has no A19), X:[A14] <- s4, the
                // polynomial's leading 1.0 (silicon's X:0x118C is its negative).
                t.put(.a, 19, r[15] +% 0x1454);
                t.x = .{ .a = state.readA(14), .v = s[4] };
            } else return null;
        },
        0x00000176 => {
            if (wordsEq(bundle, &.{ 0x00000176, 0x00424800, 0x70000088 })) {
                // 00000176 00424800 ..: s1 <- 0, p1 set (its test OPEN).
                t.own = true;
                t.put(.s, 1, 0);
                t.put(.p, 1, 1);
            } else return null;
        },
        0x0003D812 => {
            if (wordsEq(bundle, &.{ 0x0003D812, 0xA0110580 })) {
                // 0003d812 a0110580: e12 <- R14.
                t.put(.e, 12, r[14]);
            } else return null;
        },
        0x0D819C70 => {
            if (wordsEq(bundle, &.{ 0x0D819C70, 0x80E24000 })) {
                // 0d819c70 80e24000 (kits 606, 607): s3 += 1 with p all 0, not with p all 1; R7 <- s3.  Which p is
                // INFERRED: 00000176 00424800 ..'s p1, no overflow.
                const v = if (state.p[1] == 0) add1613(s[3], 1) else s[3];
                t.put(.s, 3, v);
                t.put(.r, 7, v);
            } else return null;
        },
        0x00600018 => {
            if (wordsEq(bundle, &.{ 0x00600018, 0xC0028013, 0x0000A65D, 0x00030080 })) {
                // 00600018 c0028013 ..: s3 <- X:[A6], A6 += 1, e7 counts down on p1; the word runs again while the old
                // p1 is set (ck161: 11 passes from e7 = 10).
                t.own = true;
                if (state.p[1] != 0) t.jump = 0;
                t.put(.s, 3, count.load(state, state.readA(6)));
                t.put(.a, 6, state.readA(6) +% 1);
                count.down(&t, state, 7, 1);
            } else return null;
        },
        0x46819D45 => {
            if (wordsEq(bundle, &.{0x46819D45})) {
                // 1028 (kit 607): s3 <- max(s3, s1), signed.
                t.own = true;
                t.put(.s, 3, if (sx24(s[1]) > sx24(s[3])) s[1] else s[3]);
            } else return null;
        },
        0x00200018 => {
            if (wordsEq(bundle, &.{ 0x00200018, 0xC0030040, 0x0002805D, 0x00000000 })) {
                // 1069: s1 <- 0, e7 counts down on p4.
                t.own = true;
                t.put(.s, 1, 0);
                count.down(&t, state, 7, 4);
            } else return null;
        },
        0x80200018 => {
            if (wordsEq(bundle, &.{ 0x80200018, 0x00030042, 0x00028073, 0x00538000 })) {
                // 1096: s1 <- 0, A5 <- A7, e12 counts down on p4.
                t.own = true;
                t.put(.s, 1, 0);
                t.put(.a, 5, state.readA(7));
                count.down(&t, state, 12, 4);
            } else return null;
        },
        0x80800018 => {
            if (wordsEq(bundle, &.{ 0x80800018, 0x00028001, 0x00202200, 0x00010200 })) {
                // 80800018 00028001 ..: s4 <- X:[A2], A3 <- A2 + 1.
                t.own = true;
                t.put(.s, 4, count.load(state, state.readA(2)));
                t.put(.a, 3, state.readA(2) +% 1);
            } else return null;
        },
        0x80400018 => {
            if (wordsEq(bundle, &.{ 0x80400018, 0x00028001, 0x3FD02200, 0x00018200 })) {
                // 80400018 00028001 ..: s2 <- X:[A2], A3 += 1, back to c0000003 20006800 .. on p4 (w2[29:19] = -6).  Its slots do
                // not run (ck161: nine passes, 00000003 20006800 .. once).
                t.own = true;
                if (state.p[4] != 0) t.back = 10;
                t.put(.s, 2, count.load(state, state.readA(2)));
                t.put(.a, 3, state.readA(3) +% 1);
            } else return null;
        },
        0x454118D5 => {
            if (wordsEq(bundle, &.{ 0x454118D5, 0xA96BB881 })) {
                // 454118d5 a96bb881: s1 <- X:[A5], s2 <- s1 shifted by s3 (1057's), e7 counts down on p4.
                t.put(.s, 1, count.load(state, state.readA(5)));
                t.put(.s, 2, count.shift(s[1], s[3]));
                count.down(&t, state, 7, 4);
            } else return null;
        },
        0x0E0288F4 => {
            if (wordsEq(bundle, &.{ 0x0E0288F4, 0x8406AF00 })) {
                // 1067: A7 <- #0x1447, h[20:5], e7 <- R5 + 1 (both INFERRED from ck161: c0000003 20000001 ..
                // ends at A7 0x1452, e7 0xFFFF).  Alone in a kit it stopped the dump for any p (OPEN).
                t.own = true;
                t.put(.a, 7, (bundle[0] >> 5) & 0xFFFF);
                t.put(.e, 7, r[5] +% 1);
            } else return null;
        },
        0x81400018 => {
            if (wordsEq(bundle, &.{ 0x81400018, 0x00030043, 0x00048073, 0x0023C000 })) {
                // 81400018 00030043 ..: s10 <- 0, A7 += R8, e12 counts down on p4 (all INFERRED: 1096's fields, and
                // ck161's A7 0x75E, e12 0xFFFF after nine passes).  Alone in a kit it stopped the dump
                // for any p (OPEN).
                t.own = true;
                t.put(.s, 10, 0);
                t.put(.a, 7, state.readA(7) +% r[8]);
                count.down(&t, state, 12, 4);
            } else return null;
        },
        0x00000F77 => {
            if (wordsEq(bundle, &.{ 0x00000F77, 0x60027100, 0xE0080060 })) {
                // 00000f77 60027100 .. (kits 606, 607): p4 <- (s2 >= 0), the accumulator's low half under a half: 4600000e 24050110
                // then keeps s1, else takes s1 + 1.  0 itself is INFERRED.
                t.put(.p, 4, @intFromBool(sx24(s[2]) >= 0));
            } else return null;
        },
        0x10004019 => {
            if (wordsEq(bundle, &.{ 0x10004019, 0xA4641D00, 0x03802000, 0x40020000 })) {
                // 1780 (ck162): the transform's 10004019 a4641d00 .., here for its store: all 24 bits of s3 at
                // X:[A14], where the generic keeps 16.
                t.x = .{ .a = state.readA(14), .v = s[3] };
            } else return null;
        },
        0x00280000 => {
            if (wordsEq(bundle, &.{ 0x00280000, 0x00000000, 0xD001C000, 0xC0000000, 0x0600A080, 0xC6000030, 0x00000000 })) {
                // 1781: the window's 00280000 00000000 .. also writes p7 <- (R6 != 0), read before R6 <- #0x500: the
                // channel's window shape, 0 the sine table at Y:0x1600, else 0x1A00 (INFERRED:
                // silicon's packet 3 has the sine's products).
                t.put(.p, 7, @intFromBool(r[6] & 0xFFFF != 0));
            } else return null;
        },
        0x00000016 => {
            if (wordsEq(bundle, &.{ 0x00000016, 0x90000008, 0x61F9E017 })) {
                // 1786 (kits 569, 571): 00000016 90000008 .. is s2 <- e15 and, on p1, a jump by w2[24:14] =
                // -25 to 40993c45, the escape loop's top (every p1 = 1 row left the kit).
                t.own = true;
                t.put(.s, 2, @as(u32, @truncate(@as(u64, @bitCast(@as(i64, sx16(e[15])))))) & M24);
                if (state.p[1] != 0) t.jump = -25;
            } else return null;
        },
        else => return null,
    }
    return t;
}

/// Writes a generic decode misses, on top of its own (word-exact).
fn afterSlots(state: *State, bundle: []const u32) RunError!void {
    // 1467 (mk278): 00200017 50010003 a0000044 also writes A6 <- 0 (silicon's A6 0x880 at 9c000016 00150000
    // .. is 0 at 80485fac, so 04003008 takes the band path again).
    if (wordsEq(bundle, &.{ 0x00200017, 0x50010003, 0xA0000044 })) state.setA(6, 0);
    // 1772 (kit 604): 04406014 c2000510 / 04418014 c2000528, 04406014 c2000518 / 04418014 c2000510 and
    // 04406014 c2000518 / x14 04406014 / 04418014 c20005xx: A<w1[6:3]> <- A<h[29:26]> + R<h[16:13]> +
    // A<w1[11:8]> (A1 the band, R3 / R12 the channel, A5 the window).
    if (bundle.len == 2 and (bundle[0] == 0x04406014 or bundle[0] == 0x04418014) and bundle[1] & ~@as(u32, 0x78) == 0xC2000500)
        state.setA((bundle[1] >> 3) & 0xF, (state.readA((bundle[0] >> 26) & 0xF) +% state.r[(bundle[0] >> 13) & 0xF] +% state.readA(5)) & 0xFFFF);
    // 1774 (kit 563, ck154, ck155): 100031c1 4e54058a .. sets p9 (0 at 5ac0028a and 1 at 00000018 c0000005 ..
    // for the second channel, 0 -> 1 with p all clear in the kit).  The loaded Y:[e4] was nonzero every time:
    // a test on it is OPEN (kit 605).
    if (wordsEq(bundle, &.{ 0x100031C1, 0x4E54058A, 0x00024280, 0x80000003, 0x00000081, 0x00001800, 0x00000000 })) state.p[9] = 1;
    // 1776 (kit 606, ck160): 005001d9 0002a038 .. sets p3 (both frames, p all 0 or 1, and the route), and
    // 4c402b0b then goes on into the noise-shaping block.  What it compares, if anything, is OPEN.
    if (wordsEq(bundle, &.{ 0x005001D9, 0x0002A038, 0x330060A6, 0xDA000280 })) state.p[3] = 1;
    // 1515 (mk365): 04000019 00058c00 00000008 29d20000 writes p6.  1557 (kits 405 - 410): p6 <- (R2 >=
    // 0x400, signed 16-bit), read before the bundle: 0x3FF -> 0, 0x400 -> 1, 0x8000 / 0xFFFF -> 0; R12,
    // Y:[e4], X and e4 leave it alone.  Which fields name R2 and the bound is OPEN.  Only that word.
    if (wordsEq(bundle, &.{ 0x04000019, 0x00058C00, 0x00000008, 0x29D20000 })) state.p[6] = @intFromBool(sx16(state.r[2]) >= 0x400);
    // 1517 (mk371): 1de00017 00000a90 a0000098 sets p9 from p all clear (0000000f a0202828's e5 is rimm's e
    // slot, 1522).
    if (wordsEq(bundle, &.{ 0x1DE00017, 0x00000A90, 0xA0000098 })) state.p[9] = 1;
    // 1488 (mk330, mk333, mk334's split): 18000019 00045000 00000008 27a00000 writes p8 <- R12 != 0 (only R12
    // of s / e / A / R moved it; 1, 0x7FFF, 0x8000, 0xFFFF set it, 0 cleared a preset 1).  Only that word.
    if (wordsEq(bundle, &.{ 0x18000019, 0x00045000, 0x00000008, 0x27A00000 }))
        state.p[8] = @intFromBool(state.r[12] & 0xFFFF != 0);
    // 1486 (mk329, mk331): 9c029c95 30004219 writes p8 <- p8 | p3 (p3 alone set gave p3 1, p8 1; p8 alone
    // left p3 0).  Only that word.
    if (wordsEq(bundle, &.{ 0x9C029C95, 0x30004219 })) state.p[8] |= state.p[3];
    // 1487 (mk330, mk331): 882151c1 00000541 0380c0c0 40000000 00000060 00001800 00000000 writes p3 <- p7 &
    // p8 (p3 alone cleared it; p7 and p8 set it; seed-independent).
    if (wordsEq(bundle, &.{ 0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0 }))
        state.p[3] = state.p[7] & state.p[8];
    // 1483 (mk318): three words on the way to 0x1F87 read stream bits beside their own writes: 4005d6b6
    // 00140000 e0370005 1 bit, 00a75c02 20000110 0 03000000 40021028 e0020604 2 bits, 889dfc17 28280501
    // 00200580 1 bit (getb8 after each: 0x24, 0x48, 0x24 on 12 34 56 ..).  Where 4005d6b6 00140000 ..'s bit
    // lands is OPEN: taken and dropped here.
    if (wordsEq(bundle, &.{ 0x4005D6B6, 0x00140000, 0xE0370005 })) {
        _ = streamBits(state, 1) orelse return;
    }
    if (wordsEq(bundle, &.{ 0x889DFC17, 0x28280501, 0x00200580 })) {
        // 1795 (kit 611): the window shape lands in s5 (0, 0, 1, 1 on streams of 00, 55, AA, FF).
        state.s[5] = streamBits(state, 1) orelse return;
    }
    if (wordsEq(bundle, &.{ 0x00A75C02, 0x20000110, 0, 0x03000000, 0x40021028, 0xE0020604 })) {
        // 1791 (kit 611): the window sequence lands in s1.
        state.s[1] = streamBits(state, 2) orelse return;
    }
    // 1480 (mk312 - mk314, getb8 stubs on packet 0): three words read one stream bit each beside their p
    // writes.  c0a294b4 42000043 writes p4 <- !bit and s5 <- bit (stream 00: p4 1, s5 0; ff: p4 0, s5 1);
    // 01764c02 00000118 00002000 01800000 00001028 e0020000 writes p1 <- !bit (00: 1, ff: 0); 4400040d reads
    // one bit too (A15 0x24 after it), read as p1 <- !bit by 01764c02 00000118 ..'s (OPEN: its polarity is
    // unmeasured).  No other p moved.
    if (wordsEq(bundle, &.{ 0xC0A294B4, 0x42000043 })) {
        const bit = streamBits(state, 1) orelse return;
        state.p[4] = @intFromBool(bit == 0);
        state.s[5] = bit;
    }
    if (wordsEq(bundle, &.{ 0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000 }) or
        wordsEq(bundle, &.{0x4400040D}))
    {
        const bit = streamBits(state, 1) orelse return;
        state.p[1] = @intFromBool(bit == 0);
    }
    // 1716 (kit 577): the same word with another p, 4800040d's p2 and 5400040d's p5 <- !bit.
    if (wordsEq(bundle, &.{0x4800040D}) or wordsEq(bundle, &.{0x5400040D})) {
        const bit = streamBits(state, 1) orelse return;
        state.p[(bundle[0] >> 26) & 0xF] = @intFromBool(bit == 0);
    }
    // 1478 (mk310, mk311): 1c029538 00000002 8500c0c0 60000009 writes p3 <- p8 & p10, not 921's p8 alone:
    // after 0x423 / 3fc00012 2e080008 / 3fc00012 34080020's tsts (p6 / p7 / p10 <- A15 != 0 / 1 / 4) and 1c05d835
    // 300039b2's p8 <- p6 & p7, p3 was clear for A15 0, 1 and 4 only.  921's kit left p10 at whatever an
    // earlier kit had (the frame sets no p).  That p10 is the second operand is inferred from those eight
    // rows.
    if (wordsEq(bundle, &.{ 0x1C029538, 0x00000002, 0x8500C0C0, 0x60000009 })) {
        state.p[3] = state.p[8] & state.p[10];
    }
    // 1476 (mk309): 0d5001c3 00240040 18190000 00000000 00000000 80008030 writes e8 <- s3 and A12 <- s3 (s3's
    // seed 0x323 in both, e8 0x2EBF or 0 before) beside p8 <- 1. That s3 is the source is inferred from the
    // seed (no other register held 0x323).
    if (wordsEq(bundle, &.{ 0x0D5001C3, 0x00240040, 0x18190000, 0, 0, 0x80008030 })) {
        state.e[8] = state.s[3] & 0xFFFF;
        state.setA(12, state.s[3] & 0xFFFF);
    }
    // 1468 (mk280, mk281): 0007f800 36400000 .. writes R3 <- e1 (e1 0x77, e2 0x66: 0x77; the old R3 does not
    // enter) on top of A1 <- 0xFF.  With p9 set its frame never came back: refused.
    if (wordsEq(bundle, &.{ 0x0007F800, 0x36400000, 0x00000000, 0x60100003, 0x90200020, 0x06200008, 0x00000000 })) {
        if (state.p[9] != 0) return RunError.UnknownForm;
        state.r[3] = state.e[1];
    }
}

/// The word-exact rules key on a bundle's first word (and second, where they fix one): a bundle
/// no rule names runs executeSlotsImpl's lean instance, its `full and` rules compiled out (same
/// result, those rules being false for it).  A new word-exact rule guards its condition with
/// `full and (...)` and adds its key to ruleBundle; a test checks every such condition's key.
fn executeSlots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (ruleBundle(bundle)) return executeSlotsImpl(true, gpa, state, bundle);
    return executeSlotsImpl(false, gpa, state, bundle);
}

/// Whether some word-exact rule of executeSlotsImpl names this bundle's first word (with its
/// second, where the rule fixes one).
fn ruleBundle(bundle: []const u32) bool {
    if (bundle.len == 0) return false;
    switch (bundle[0]) {
        0x000001C0,
        0x0D0999CB,
        0x41BF928A,
        0x40C00748,
        0x42E40227,
        0x42ED60E7,
        0x4C2E2107,
        0x6040D9EB,
        0x618000EB,
        0x80000015,
        0x8016310B,
        0xC0C006E8,
        0x40091445,
        0x400A2445,
        => return true,
        else => {},
    }
    if (bundle.len < 2) return false;
    return switch (@as(u64, bundle[0]) << 32 | bundle[1]) {
        0x30000016_80002003,
        0x00000380_CCC80000,
        0x19538016_0000050B,
        0x00000017_360000E0,
        0x00000017_76000120,
        0x20402014_C2000218,
        0x0D4298D7_00C42700,
        0x04404014_C2000218,
        0x090001C3_1E040028,
        0xA1538019_37C4050D,
        0x00000017_36040080,
        0x00000002_C0000170,
        0x00000003_00000170,
        0x59538017_A8000505,
        0x14A29412_A5906001,
        0x98421813_2BE0AF02,
        0x0C000019_082C0030,
        0x4C0A8135_A1600301,
        0xB8000016_00058002,
        0xD80319D9_BEE00380,
        0x9C00100E_30060301,
        0x50E30136_5400200C,
        0x51430056_4C00200A,
        0xCC82A9D5_A1600180,
        0xFFFC01E0_0000E837,
        0x00400018_00042080,
        0x00BF5802_00000080,
        0x80A00019_02045004,
        0x00000018_21040000,
        0x00008002_00000000,
        0x0C02FB4F_A00C0210,
        0x040238AF_A00C0048,
        0x94000017_01042205,
        0x14000017_01842205,
        0x80000018_A1040001,
        0x000021C2_00000008,
        0x080001D7_130D0400,
        0x00600019_30041003,
        0x00004002_00000000,
        0x0D118063_00000000,
        0x4F0281D5_A1600301,
        0x98001004_00000501,
        0x409DD001_0002A502,
        0x00041110_40173000,
        0x00000010_A0663220,
        0x98A54E13_23AC7B02,
        0x84200019_08028838,
        0x000001C2_00000038,
        0x05380179_00000180,
        0x22E18137_224AA500,
        0x20000017_224AA500,
        0x00000002_0000A0B8,
        0x00000162_0000A0B8,
        0x9C000019_23040111,
        0x1C200016_00E55000,
        0xA0955417_68202506,
        0xB0000417_0C033B06,
        0x00982450_80E04000,
        0x00000017_8003012B,
        0xC0A7A016_00000513,
        0x00000017_56000180,
        0x00000002_00000310,
        0x60400050_AA060001,
        0x14429ED3_2000EE07,
        0x02448CD4_C2028000,
        0x1C629614_42000997,
        0x1C000017_00000940,
        0x00000019_08000A40,
        0x1202E20F_A00E0050,
        0x389E7019_00004506,
        0x0E000010_A0F74542,
        0x00041990_40172000,
        0x00001017_B10FB016,
        0x2461C014_C2000118,
        0x00000017_760701A0,
        0x00000017_760001A0,
        0x00000017_A600C1E0,
        0x04D48017_120B00C0,
        0x3091D817_000001E0,
        0xC8000016_00000397,
        0x80000017_E002810A,
        0x00280410_81004000,
        0x00A00110_A6060001,
        0x005001D9_0002A048,
        0xA3EE60B2_36780000,
        0x189CD401_00000501,
        0x18001804_01B00528,
        0x40400070_AC060008,
        0x0000C002_0002A030,
        0x00000019_0002A3B8,
        0xC0000416_92404384,
        0xA8008001_00000583,
        0x00000003_0002A068,
        0xA897D417_08002D03,
        0x28000457_28D10380,
        0x1C000016_00B0005F,
        0x00040EF0_40174000,
        0xFFFFF9C2_00000107,
        0x00054E17_00072200,
        0x18002017_A0020592,
        0x05840017_10390080,
        0x20000019_3FA40088,
        0x1C000016_00D50005,
        0x1C000016_00F50005,
        0x1C000016_00650004,
        0x1C000016_00B00016,
        0x9C000016_00B00013,
        0x3C0F8123_00000000,
        0x00040CD0_40172000,
        0x09390235_A40EE810,
        0x09821BF1_20C01B00,
        0x09821BF1_34074100,
        0x000001C2_00000068,
        0x00000018_49400050,
        0x20003804_00000500,
        0x282151D3_A4018000,
        0x285241D3_A8018000,
        0x2200000E_22750200,
        0x02C07774_C2034000,
        0x0C9001D7_000C0400,
        0x00000017_B7300040,
        0x80000457_E98B8006,
        0xD0000457_F9938303,
        0xD00000D7_68128303,
        0x00180410_81004000,
        0x4140002E_0204E000,
        0x4100002E_0504E000,
        0xD0869416_02304507,
        0x000A2451_34C41B00,
        0xC4000018_00000242,
        0x004801D6_01402000,
        0xC0000001_00000587,
        0x0E000010_A4F7E5EE,
        0x00000017_520B0160,
        0x51149004_00000503,
        0x50006804_00000503,
        0x8C000016_00000005,
        0x00200214_B3600D00,
        0x00000237_ABA00008,
        0x1C000016_00F50000,
        0x00041770_40172000,
        0x000001C2_00000100,
        0x00600036_C1046000,
        0x09DA1BB0_84004000,
        0x2200000E_42750400,
        0x1C000016_14050400,
        0xD08691C4_00000505,
        0x2FA011D7_00060400,
        0x002001D6_0000A440,
        0x00000017_320601A0,
        0x00000016_C5040001,
        0x05830017_120B00C0,
        0xB8869004_00000507,
        0x28000012_A8551535,
        0x00000003_00400000,
        0x42000019_00060614,
        0x00000002_00000048,
        0x1C0278F4_42000934,
        0x000001D6_90904000,
        0x00000419_53304000,
        0x9C85D7D5_20839400,
        0x9C85D7B5_20838C00,
        0x00000019_06A00700,
        0x01766800_61CC0088,
        0x40800236_00046200,
        0x80000016_17040005,
        0xD8002819_00004502,
        0x4000000E_03748700,
        0x4000000E_08748700,
        0x00000FF9_00240000,
        0x6A000019_000A0215,
        0x2C000019_00060C16,
        0x9C45D175_20438C00,
        0x9DE5D575_21E39400,
        0x00040230_40177000,
        0xDC333031_20240305,
        0x06E00016_00040002,
        0x20200010_60449000,
        0x43E00019_08010000,
        0xC0142430_40172109,
        0x80029E76_01200000,
        0x00025536_01080002,
        0x80025516_01080000,
        0x06A00016_00B40034,
        0x00000062_00000040,
        0x001FF820_00000020,
        0x30003004_00000502,
        0xB0040004_0002A500,
        0x00001000_02C80000,
        0x08E10010_62460000,
        0x20E5D8AF_20E98024,
        0x01E5D379_E8010008,
        0x9DE5D535_21E3AC00,
        0x9DE5D595_21E39C00,
        0x9DE5D5B5_21E38C00,
        0x9DE5D555_21E3A400,
        0x00E5DB19_01442000,
        0x00E00018_08428066,
        0x02C00058_00046562,
        0x06A00016_00040004,
        0x02E00016_02185560,
        0x02E00016_02145560,
        0x06C00056_00856000,
        0x00000036_16664000,
        0x00C00056_08046002,
        0x1C000015_2CE383B8,
        0x00000003_00000002,
        0x40429E6F_20438064,
        0xC0000010_28B87F8D,
        0x80000019_FFE80002,
        0x0045D099_48010008,
        0x0045D079_48010008,
        0x0045D0D9_48010008,
        0x0045D0B9_48010008,
        0x0C000017_4002A002,
        0x22000019_00064214,
        0x88A73804_00C80508,
        0x0884C804_20000501,
        0x40000003_00000000,
        0x00000003_3FE8A119,
        0x00400016_04043001,
        0x80000003_00000308,
        0x00000002_3E540000,
        0x0CA2A013_20000401,
        0x00000016_01000040,
        0x04000019_00044400,
        0x00100002_0000A288,
        0x040091C3_00000000,
        0x040091D5_A0098800,
        0x048091D5_A0098800,
        0x04AC2252_A2711D11,
        0x100C4252_A2721D12,
        0x840C2252_A2709D10,
        0x00000019_B1000220,
        0x80000003_1FF80280,
        0x00000002_00000280,
        0xC0000003_1FF80280,
        0x80400016_02043000,
        0x00000003_1FF80281,
        0x40000003_1FC80001,
        0x8021A016_02185000,
        0xB0A80001_0000A500,
        0x18E00019_08028003,
        0x40800010_61640000,
        0x40800010_61640001,
        0x80800010_61640000,
        0x1C000019_10048141,
        0x9C000019_10048141,
        0xC0800019_09C28001,
        0x50000016_8941A202,
        0x42400019_08028000,
        0x00202019_00345003,
        0x30100019_A6213500,
        0x8001DFF6_00040003,
        0x98A80019_00004500,
        0x00000002_2000A118,
        0x00000003_0000A118,
        0x00000003_A000F000,
        0x10000016_9C040022,
        0x80829DF8_50243007,
        0x40000015_A36A2181,
        0xC0000015_A36A2403,
        0x850198F7_00002006,
        0x01200019_0A028001,
        0x00200019_00045000,
        0x81400019_0A028001,
        0x9C000016_00000800,
        0x00000002_00002310,
        0x8040200F_A3708019,
        0x00200019_12543003,
        0x9C01A038_02570103,
        0x070081C3_00000128,
        0x0040000F_A1008000,
        0x000009C2_80000028,
        0x1E000019_40048472,
        0x080711F7_D802A011,
        0x388729F7_C002A007,
        0x2017E9F3_A8018000,
        0x9E000019_400404D4,
        0x8480B1F9_9F680002,
        0x1E000019_40040478,
        0xAC8491F7_0002A005,
        0x5C02D1F5_A1600082,
        0x3805A9F5_A1600301,
        0xC40631F5_A1600101,
        0x200279F7_4002A004,
        0xC886E9F5_A1600102,
        0x9E000019_B0048BF1,
        0x1E000019_E0048CD3,
        0x9E000019_B00487A3,
        0xC0000003_4000F002,
        0x000001E2_20002000,
        0x80000003_2000F002,
        0x00000082_40002000,
        0x98154899_40000002,
        0x14B20970_84004000,
        0x9E000019_90040975,
        0x80600018_72343004,
        0x1C400018_52373502,
        0x00000002_80002028,
        0x18F001C4_2000F501,
        0x08600019_081F0011,
        0x00000003_DF802119,
        0x10003004_4000ED00,
        0x00000002_00000110,
        0x98F00004_00000501,
        0x30F09064_00000500,
        0x00000019_A000E810,
        0x00000002_00002118,
        0x1C400018_12373502,
        0xA4000017_2002A004,
        0x00000002_00002000,
        0x10000013_A809A131,
        0x00000016_82040000,
        0x1C400018_12373307,
        0x80E00019_30043004,
        0x88F00004_00000500,
        0x00000003_00002008,
        0x154118D9_1FC80003,
        0xB54418D7_A002A006,
        0x094218D7_4002A001,
        0xC6600019_080A8D01,
        0x8C200012_A0018541,
        0x8C200012_A0018521,
        0x00800018_32243005,
        0x10002019_A4020800,
        0x094118D7_4002A001,
        0xB4000017_B802A016,
        0x06600019_08088D00,
        0x07C00012_22084000,
        0x84A29DB3_62240303,
        0x14402492_A0100001,
        0x80000136_82140000,
        0x00000002_00000000,
        0x00000002_00002098,
        0x00000002_0002A010,
        0x00000003_00000000,
        0x00000003_00000080,
        0x00000003_00000100,
        0x00000003_00300120,
        0x00000003_00340108,
        0x00000003_06000000,
        0x00000003_07880000,
        0x00000010_BA040200,
        0x00000017_00028039,
        0x00000017_96330060,
        0x00000018_46A40004,
        0x00000018_48800010,
        0x00000018_C9800020,
        0x00000019_00040000,
        0x00000019_20040004,
        0x00000122_00000108,
        0x000001D7_2003005B,
        0x00000D40_001C0140,
        0x00004000_00340000,
        0x00007FF9_00540005,
        0x0000F800_01800018,
        0x000101C2_00000000,
        0x00021FD6_07000006,
        0x00029DD7_37208000,
        0x001801D6_00002160,
        0x001801D6_08002040,
        0x001801D6_13402040,
        0x00200014_B2E40F02,
        0x00200018_1A428000,
        0x002001D6_00002160,
        0x002001D6_08002040,
        0x002001D6_13402040,
        0x005001C3_00480008,
        0x005001D7_8002A060,
        0x00800036_36006000,
        0x0084FC42_00000008,
        0x00C00019_66041006,
        0x00C5D899_02142000,
        0x00E00018_08428004,
        0x00E02FF8_48010004,
        0x00E268D6_02845006,
        0x0102F2D7_020C0000,
        0x017469C0_00000008,
        0x017519C0_00000088,
        0x01768800_00580098,
        0x01A2F2B7_020C0000,
        0x026003F7_4283CA00,
        0x02C02012_A0000003,
        0x050098F5_A60AA800,
        0x050098F5_A80AA800,
        0x050098F5_A96AA882,
        0x078001C3_00000050,
        0x08856819_00004502,
        0x0A000019_081C0068,
        0x0C054E17_18069200,
        0x0E207FF6_00251230,
        0x10000019_082C0010,
        0x10000019_1B880318,
        0x10808017_20000000,
        0x10946890_4016010B,
        0x10A00012_AE902006,
        0x10A6A416_02504501,
        0x18952416_03304501,
        0x1F6009D7_00050400,
        0x00018410_00020000,
        0x00823A96_01050105,
        0x21510017_171000C0,
        0x50860004_1FC8052B,
        0x50A6A004_0002A503,
        0x00000019_0002A370,
        0x00000018_00040180,
        0x00000817_30004008,
        0x00040450_40174000,
        0x0C224850_44160000,
        0x10C00137_9006A800,
        0x1142A817_B20CE19C,
        0x12227916_00545500,
        0x18176EF0_41860000,
        0x189DD004_0002A504,
        0x18C5DAF7_C00E0000,
        0x190281E3_00180118,
        0x1C000015_26C383A0,
        0x1C007FF6_10870606,
        0x1C629618_08010A42,
        0x1C833543_00000140,
        0x1CA00018_0013E306,
        0x1CA01016_00145350,
        0x1CA01016_00145590,
        0x1D0330E3_00000018,
        0x1D201016_00145350,
        0x1D201016_00145590,
        0x1E000019_500D0603,
        0x20001817_68000501,
        0x20001817_68000581,
        0x2D0001C3_000001C8,
        0x300000F6_17065380,
        0x30003019_9A205505,
        0x3282AD57_9802A076,
        0x3E02F230_E02014C3,
        0x3E9FB2D6_17040004,
        0x40000016_00940004,
        0x40041817_68000501,
        0x40041817_68000581,
        0x40054E0F_A25E0961,
        0x40600034_4A000010,
        0x42226FF7_003C001E,
        0x428215AF_20838202,
        0x44DFB076_007610B0,
        0x4C000018_00010400,
        0x4C000018_00010500,
        0x4C054E17_C037281E,
        0x50144830_4416022C,
        0x50344890_4016022C,
        0x5405DB10_E00C5A9A,
        0x609E1017_00000D32,
        0x609E4004_0044053A,
        0x60A739D7_0D000500,
        0x61966890_46160000,
        0x70848017_43000140,
        0x80000003_20000009,
        0x80000003_40000191,
        0x80000076_13000004,
        0x82CD2FF2_B2D03002,
        0x840410F6_00F50300,
        0x840C3592_A0128510,
        0x84A00013_23AC6102,
        0x86000019_00061214,
        0x990281E3_A0000119,
        0x9C000016_00850003,
        0x9C05D895_660003C0,
        0x9C05D935_24000506,
        0x9C600018_00001007,
        0x9C85D055_20838C00,
        0x9CA5D6D5_20A38C00,
        0x9CA5D6D5_20A39400,
        0x9CA5D6F5_20A38C00,
        0x9CA5D6F5_20A39400,
        0xA0200017_60300002,
        0xA2000010_BE07636D,
        0xAD0101D7_180020A5,
        0xB0A07FD3_20001200,
        0xBE0411D6_140504A0,
        0xC0000015_A36D5100,
        0xC0000015_A36EE900,
        0xC0000015_A56D5100,
        0xC40289D6_13004000,
        => true,
        else => false,
    };
}

/// The words that save an inverted flag through an s register (facts 1674, 1678, 1792).
fn savesFlag(bundle: []const u32) bool {
    if (bundle.len != 2) return false;
    return switch ((@as(u64, bundle[0]) << 32) | bundle[1]) {
        0x9C45D175_20438C00,
        0x9C85D7B5_20838C00,
        0x9C85D7D5_20839400,
        0x9CA5D6D5_20A39400,
        0x9CA5D6F5_20A38C00,
        0x9DE5D535_21E3AC00,
        0x9DE5D555_21E3A400,
        0x9DE5D575_21E39400,
        0x9DE5D595_21E39C00,
        0x9DE5D5B5_21E38C00,
        => true,
        else => false,
    };
}

/// The writes a bundle makes after everything else it does.  A rule adds itself to `set` where it reads
/// its values, and `finish` applies the ones added, last first, on every way out of the bundle.  Only
/// the full instance carries the word-exact rules' values.
fn Late(comptime full: bool) type {
    return struct {
        const Self = @This();
        set: std.EnumSet(LateRule) = .{},
        w000000020002a010: bool = undefined,
        x02_mul: u32 = undefined,
        v: if (full) LateValues else void = undefined,

        fn finish(l: *const Self, gpa: std.mem.Allocator, state: *State, bundle: []const u32) void {
            if (l.set.contains(.arm1379)) {
                state.loop1379_count = (state.e[6] + 1) & 0xFFFF;
            }
            if (l.set.contains(.cnt1379)) {
                state.loop1379 = sx16(state.e[6]) > 0;
                state.loop1379_seen = true;
            }
            if (full and l.set.contains(.is_x03_s2)) {
                state.e[5] = (l.v.e5_pre -% 1) & 0xFFFF;
                state.p[7] = @intFromBool(sx16(state.e[5]) > 0);
                state.e[2] = l.v.e2_1559;
            }
            if (full and l.set.contains(.is_x00_7)) {
                state.e[5] = (l.v.e5_pre -% 1) & 0xFFFF;
                state.p[3] = @intFromBool(sx16(state.e[5]) > 0);
                state.setA(7, l.v.a7_c5e);
                if (l.v.w00004000_jump) state.pending_jmp_offset = 0xD;
            }
            if (full and l.set.contains(.is_x18_e9)) {
                state.e[9] = l.v.e9_1555;
            }
            if (full and l.set.contains(.sets_p1)) {
                state.p[1] = 1;
            }
            if (full and l.set.contains(.is_x02_e2)) {
                state.e[3] = l.v.r1_pre & 0xFFFF;
                put1748(state, 4, 5, l.v.m_1759);
            }
            if (l.set.contains(.x17_jump)) {
                const k: u32 = (bundle[1] >> 3) & 0xF;
                if (k == 0 or state.p[k] != 0) {
                    const f: u32 = (bundle[2] >> 14) & 0x3FF;
                    state.pending_jmp_offset = @as(i32, @bitCast(f << 22)) >> 22;
                }
            }
            if (full and l.set.contains(.w0000000300000002)) {
                state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[8])))) > 0);
            }
            if (full and l.set.contains(.w40000003)) {
                state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[1])))) > 0);
            }
            if (full and l.set.contains(.p1614)) {
                const pt = l.v.p1614;
                if (pt.s != 0) state.s[pt.s] = pt.sv;
                if (pt.s2 != 0) state.s[pt.s2] = pt.s2v;
                if (pt.s3 != 0) state.s[pt.s3] = pt.s3v;
                if (pt.a != 0) state.setA(pt.a, pt.av);
                if (pt.e != 0) state.e[pt.e] = pt.ev;
                if (pt.e2 != 0) state.e[pt.e2] = pt.e2v;
                if (pt.p != 0) state.p[pt.p] = pt.pv;
            }
            if (full and l.set.contains(.any_1612)) {
                if (l.v.w80600018_1612) {
                    state.s[3] = l.v.v_1612;
                } else if (l.v.w0000000200002000_1612) {
                    put1748(state, 5, 4, l.v.m_1748);
                    state.e[2] = (l.v.e2_1612 -% 1) & 0xFFFF;
                    state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
                } else if (l.v.w00000003_1612) {
                    put1748(state, 7, 6, l.v.m_1748);
                    state.e[3] = (l.v.e3_1612 +% 1) & 0xFFFF;
                    state.setA(14, (l.v.a14_1612 +% 1) & 0xFFFF);
                    state.setA(4, l.v.a4_1612);
                } else if (l.v.w10003004_1612) {
                    state.setA(9, l.v.v_1612);
                    state.s[2] = hi1748(l.v.m_1748);
                } else if (l.v.w0000000200000110_1612) {
                    state.e[2] = (l.v.e2_1612 +% 1) & 0xFFFF;
                } else if (l.v.w98f00004_1612) {
                    state.s[2] = l.v.v_1612;
                    state.e[3] = (l.v.r3_1612 +% 0x1E00) & 0xFFFF;
                    state.e[1] = l.v.e1_1612;
                    state.setA(14, l.v.a17_1612);
                } else {
                    state.e[3] = state.e[2];
                    state.e[2] = l.v.e2_1612;
                    state.s[5] = l.v.v_1612;
                    state.s[8] = l.v.s8_1612;
                }
            }
            if (full and l.set.contains(.w00000003_1609)) {
                put1748(state, 5, 6, l.v.m_1609);
                state.setA(9, l.v.a9_1609);
                state.e[1] = l.v.e1_1609;
            }
            if (full and l.set.contains(.s1_1606)) {
                state.s[1] = l.v.s1_1606_v;
            }
            if (full and l.set.contains(.s4_1606)) {
                state.s[4] = l.v.s4_1606_v;
            }
            if (full and l.set.contains(.a3_1605)) {
                state.setA(3, l.v.a3_1605_v);
            }
            if (full and l.set.contains(.e2_1596)) {
                state.e[2] = l.v.e4_1596;
            }
            if (full and l.set.contains(.a7_1595)) {
                state.setA(7, l.v.a1_1595);
            }
            if (full and l.set.contains(.p1clr)) {
                state.p[1] = 0;
                state.r[3] = l.v.p1clr_e1;
                state.e[9] = (l.v.p1clr_e5 -% 1) & 0xFFFF;
            }
            if (full and l.set.contains(.w0a000019)) {
                state.e[13] = l.v.w0a000019_y;
            }
            if (full and l.set.contains(.w08856819)) {
                state.p[7] = @intFromBool(l.v.w08856819_a4 < 4);
                state.s[7] = l.v.w08856819_y;
                state.e[4] = (l.v.w08856819_r1 +% 0x10AD) & 0xFFFF;
            }
            if (full and l.set.contains(.cb)) {
                state.e[4] = l.v.cb_e4;
                state.setA(12, l.v.cb_a12);
                state.s[5] = l.v.cb_x;
            }
            if (full and l.set.contains(.dc)) {
                state.s[5] = l.v.dc_max;
                state.s[3] = l.v.dc_x;
            }
            if (full and l.set.contains(.e9w)) {
                state.p[7] = 0;
            }
            if (full and l.set.contains(.w46)) {
                if (l.v.w46) {
                    state.r[3] = l.v.w4x_s5 & 0xFFFF;
                    state.setA(12, l.v.w4x_s5 & 0xFFFF);
                }
                if (l.v.w4a) {
                    state.setA(10, l.v.w4x_y);
                    state.p[7] = @intFromBool(l.v.w4x_a12 != 0);
                }
                if (l.v.w50) state.setA(12, (bundle[0] >> 5) & 0xFFFF);
            }
            if (full and l.set.contains(.e6w)) {
                state.e[4] = l.v.e4_ri;
                if (l.v.e6w) state.p[7] = 1;
                if (l.v.efw) {
                    state.e[3] = l.v.ef_e3;
                    state.setA(12, l.v.ef_y);
                    // 1585 (kits 437, 440): it jumps when p7 = 0 (p_k bisect: p7 alone fits all ten rows), to 940's
                    // field q + {w2[0], w1[31:18]} = q + 0x11 (the landing unmeasured; ck48's route skips 40003089 ..
                    // 9c000016 00000800 .. and reaches 4405db46).
                    if (l.v.ef_p7 == 0) state.pending_jmp_offset = @intCast(((bundle[2] & 1) << 14) | ((bundle[1] >> 18) & 0x3FFF));
                }
            }
            if (full and l.set.contains(.c9)) {
                state.e[4] = (state.e[4] -% 1) & 0xFFFF;
                state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[4])))) > 0);
            }
            if (full and l.set.contains(.eaf)) {
                state.setA(12, (bundle[0] >> 5) & 0xFFFF);
                state.e[8] = (state.e[8] +% 1) & 0xFFFF;
            }
            if (full and l.set.contains(.x18_cnt)) {
                state.p[1] = @intFromBool(sx16(state.e[1]) > 0);
            }
            if (full and l.set.contains(.x18_p4)) {
                state.p[4] = 1;
            }
            if (full and l.set.contains(.p6_1793)) {
                const v = l.v.p6_1793;
                state.p[6] = v;
            }
            if (full and l.set.contains(.p2_1811)) {
                const v = l.v.p2_1811;
                state.p[2] = v;
            }
            if (full and l.set.contains(.not_p)) {
                const v = l.v.not_p;
                state.s[(l.v.head >> 21) & 0xF] = v;
            }
            if (full and l.set.contains(.s1_r1p3)) {
                state.s[1] = l.v.s1_r1_v;
                state.a0_now = l.v.s1_r1_v;
                state.setA(16, l.v.s1_r1_v);
            }
            if (full and l.set.contains(.x18_rep_b)) {
                if (state.e11_dec_run > 0 and l.v.x18_rep_n > 1) {
                    const extra: u32 = @intCast(l.v.x18_rep_n - 1);
                    state.e[6] = (state.e[6] +% extra) & 0xFFFF;
                    state.e[11] = (state.e[11] -% extra) & 0xFFFF;
                }
            }
            if (full and l.set.contains(.x18_rep)) {
                state.p[2] = @intFromBool(sx16(state.e[11]) > 0);
            }
            if (full and l.set.contains(.e9_count)) {
                state.p[10] = @intFromBool(sx16(state.e[9]) > 0);
            }
            if (full and l.set.contains(.wc40289d6)) {
                state.e[1] = state.r[8] & 0xFFFF;
            }
            if (full and l.set.contains(.x02_31c)) {
                state.e[1] = state.r[4] & 0xFFFF;
            }
            if (full and l.set.contains(.w1d201016)) {
                state.s[5] = (l.v.s5_pre +% l.v.s9_pre) & M24;
            }
            if (full and l.set.contains(.e1_imm)) {
                state.e[(bundle[1] >> 20) & 0xF] = (l.v.head >> 5) & 0xFFFF;
            }
            if (full and l.set.contains(.rd1355)) {
                if (l.v.rd1355) {
                    state.s[2] = l.v.rd_v;
                } else if (l.v.rd1813) {
                    state.s[3] = l.v.rd_v;
                } else if (l.v.rd1356) {
                    // 1389 (mk162): s3 <- 1 whatever the bit (the #0x1), and p1 <- NOT the bit over the yagu's
                    // p1 <- 1 (00, FF, 6a streams; p1 seeded 0 and 1).  The one-bit cursor step is 1356's.
                    state.s[3] = 1;
                    state.p[1] = @intFromBool(l.v.rd_v == 0);
                }
            }
            if (full and l.set.contains(.x04_1394)) {
                state.e[8] = (l.v.r3_1394 +% 0x13BA) & 0xFFFF;
            }
            if (full and l.set.contains(.cnt1374)) {
                state.e[2 * (bundle[4] & 7) + (bundle[3] >> 31)] = l.v.cnt1374_v;
                const pd1375: u32 = (bundle[2] >> 13) & 0xF;
                if (pd1375 != 0) state.p[pd1375] = @intFromBool(sx16(l.v.cnt1374_v) > 0);
            }
            if (l.set.contains(.a0)) {
                state.setA(0, 0);
            }
            if (full and l.set.contains(.a8_1397)) {
                state.setA(8, l.v.a8_1397_v);
            }
            if (full and l.set.contains(.w12227916)) {
                state.e[5] = (bundle[0] >> 5) & 0xFFFF;
            }
            if (full and l.set.contains(.w00000019_a8)) {
                const a = l.v.w00000019_a8;
                state.setA(8, (a +% 1) & M24);
            }
            if (full and l.set.contains(.x15_step)) {
                const ei: u32 = (bundle[1] >> 13) & 0xF;
                if (l.v.w80000015_x) |v| state.s[1] = v;
                state.e[ei] = (state.e[ei] -% 1) & 0xFFFF;
                state.p[(bundle[1] >> 25) & 0xF] = @intFromBool(sx16(state.e[ei]) > 0);
            }
            if (full and l.set.contains(.w00000003_p7)) {
                const v = l.v.w00000003_p7;
                state.p[7] = v;
            }
            if (full and l.set.contains(.w00000017_y)) {
                const v = l.v.w00000017_y;
                state.e[2] = v;
            }
            if (full and l.set.contains(.w10000019_y)) {
                const v = l.v.w10000019_y;
                state.e[2] = v;
            }
            if (full and l.set.contains(.w000000020002a010)) {
                state.e[8] = (state.e[8] -% 1) & 0xFFFF;
            }
            if (l.set.contains(.x02_mul)) {
                const v = l.x02_mul;
                state.e[(bundle[1] >> 3) & 0xF] = v;
                const pd: u32 = (bundle[2] >> 13) & 0xF;
                // 1647 (ck107): 00000002 0002a010 ..'s p7 is its loop count's, p7 <- (new e8 > 0) signed 16-bit
                // (1622's form; w000000020002a010's e8 step runs first): the route's second 4405db06 call had s5 * s3 = 8 and e8 1
                // -> 0, and silicon left p7 0.  Its kit rows (e8 0x1080 -> 0x107F) fit either reading.
                if (pd != 0) state.p[pd] = if (l.w000000020002a010) @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[8])))) > 0) else @intFromBool(v != 0);
            }
            if (l.set.contains(.s0)) {
                state.s[0] = 0;
            }
            if (full and l.set.contains(.r444)) {
                switch (l.v.r444) {
                    1 => {
                        state.s[15] = l.v.r444_r3 & M24;
                        state.p[3] = 1;
                    },
                    2 => state.p[2] = 1,
                    3 => {
                        state.s[15] = 0x11C3;
                        // ck52: e1 0x2EA5 before, 0x2E8D after (x17's generic wrote 0); e1 - 0x18 or a
                        // constant 0x2E8D, OPEN (the dump frames do not show e1).
                        state.e[1] = (l.v.r444_e1 -% 0x18) & 0xFFFF;
                        // 1797 (kit 612): p5 <- p5 AND p1 (window sequence 1's p1 = 0 clears it).
                        state.p[5] = l.v.r444_p5 & l.v.r444_p[0];
                    },
                    // 1592 (kits 449-451), 1797 (kit 612): 017519c0 00000088 .. also writes p3 <- p3 AND p5 (p3 alone
                    // clear stayed clear, p5 alone set left it clear; no A, s, e or R the route holds at 0 mattered).
                    4 => {
                        state.s[15] = l.v.r444_r5 & M24;
                        state.p[3] = l.v.r444_p[2] & l.v.r444_p5;
                    },
                    // 1590 (kit 445): 9c600018 00001007 ..'s x18 also clears s3 (both seeds, both p). 1593 (ck56, kit
                    // 452), 1797 (kit 612): and writes p2 <- p2 AND p4 (p4 unchanged).
                    5 => {
                        state.s[3] = 0;
                        state.p[2] = l.v.r444_p[1] & l.v.r444_p4;
                    },
                    // 1590 (kit 445): 50144830 4416022c / 50344890 4016022c's bcc leave p1 .. p3 as they were (x17's
                    // generic cleared them; from p all 1 silicon kept 1, ck51 / ck52 had p1 = p3 = 1 after them).
                    6, 7 => {
                        state.p[1] = l.v.r444_p[0];
                        state.p[2] = l.v.r444_p[1];
                        state.p[3] = l.v.r444_p[2];
                    },
                    else => {},
                }
            }
            if (full and l.set.contains(.d8)) {
                if (state.p[7] != 0) {
                    state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
                }
            }
            if (full and l.set.contains(.w41bf928a)) {
                const r = l.v.w41bf928a;
                state.putX(gpa, r[0], r[1]) catch {};
            }
            if (full and l.set.contains(.p8_1673)) {
                state.p[8] = 1;
            }
            if (full and l.set.contains(.pre1730)) {
                const pre = l.v.pre1730;
                pre.apply(state);
            }
            if (full and l.set.contains(.pre1722)) {
                const pre = l.v.pre1722;
                pre.apply(state);
            }
            if (full and l.set.contains(.pre1719)) {
                const pre = l.v.pre1719;
                pre.apply(state);
            }
            if (full and l.set.contains(.pre1715)) {
                const pre = l.v.pre1715;
                pre.apply(state);
            }
            if (full and l.set.contains(.s2_1720)) {
                const v = l.v.s2_1720;
                state.s[2] = v;
            }
            if (full and l.set.contains(.bit_1720)) {
                switch (l.v.bit_1720) {
                    1 => state.r[3] = l.v.bitv_1720,
                    2 => state.s[4] = l.v.bitv_1720,
                    3 => state.r[5] = l.v.bitv_1720,
                    else => {},
                }
            }
            if (full and l.set.contains(.pre1708)) {
                const pre = l.v.pre1708;
                pre.apply(state);
            }
            if (full and l.set.contains(.w0000000200000110)) {
                state.e[2] = l.v.e2_1705;
                state.setA(5, l.v.a5_1705);
            }
            if (full and l.set.contains(.a2_1704)) {
                const v = l.v.a2_1704;
                state.setA(2, v);
            }
            if (full and l.set.contains(.p1_1699)) {
                const v = l.v.p1_1699;
                state.p[1] = v;
            }
            if (full and l.set.contains(.e2_1694)) {
                const v = l.v.e2_1694;
                state.e[2] = v;
                state.p[4] = @intFromBool(sx16(v) > 0);
            }
            if (full and l.set.contains(.a10_1693)) {
                const v = l.v.a10_1693;
                state.setA(10, v);
            }
            if (full and l.set.contains(.p3_1692)) {
                const v = l.v.p3_1692;
                state.p[3] = v;
            }
            if (full and l.set.contains(.e9_1691)) {
                const v = l.v.e9_1691;
                state.e[2] = v;
                state.e[9] = 0;
                state.p[3] = @intFromBool(sx16(v) > 0);
                state.s[3] = 0;
            }
            if (full and l.set.contains(.w1c0278f4)) {
                state.setA(8, 0x13C7);
            }
            if (full and l.set.contains(.w000001d6)) {
                state.p[3] = 0;
            }
            if (full and l.set.contains(.p2_1677)) {
                const v = l.v.p2_1677;
                state.p[2] = @intFromBool(v);
            }
            if (full and l.set.contains(.s11_1672)) {
                const v = l.v.s11_1672;
                state.s[11] = @intCast(v);
            }
            if (full and l.set.contains(.a11_1671)) {
                const v = l.v.a11_1671;
                state.setA(11, v);
            }
            if (full and l.set.contains(.e5_1669)) {
                const v = l.v.e5_1669;
                state.e[5] = @intCast(v);
            }
            if (full and l.set.contains(.p1_1784)) {
                const v = l.v.p1_1784;
                state.p[1] = v;
            }
            if (full and l.set.contains(.e1_1667)) {
                const v = l.v.e1_1667;
                state.e[1] = @intCast(v);
            }
            if (full and l.set.contains(.e4_1666)) {
                const v = l.v.e4_1666;
                state.e[4] = @intCast(v);
            }
            if (full and l.set.contains(.s6_1666)) {
                const v = l.v.s6_1666;
                state.s[6] = v;
            }
            if (full and l.set.contains(.r1663)) {
                state.r[2] = 0;
            }
            if (full and l.set.contains(.a1662)) {
                const v = l.v.a1662;
                state.setA(1, v & 0xFFFF);
            }
            if (full and l.set.contains(.r1660)) {
                state.r[6] = state.e[2] & 0xFFFF;
            }
            if (full and l.set.contains(.y1650)) {
                const a = l.v.y1650;
                state.putY(gpa, 0x2EC5, state.getY(a) orelse 0) catch {};
            }
        }
    };
}

const LateRule = enum { y1650, r1660, a1662, r1663, s6_1666, e4_1666, e1_1667, p1_1784, e5_1669, a11_1671, s11_1672, p2_1677, w000001d6, w1c0278f4, e9_1691, p3_1692, a10_1693, e2_1694, p1_1699, a2_1704, w0000000200000110, pre1708, bit_1720, s2_1720, pre1715, pre1719, pre1722, pre1730, p8_1673, w41bf928a, d8, r444, s0, x02_mul, w000000020002a010, w10000019_y, w00000017_y, w00000003_p7, x15_step, w00000019_a8, w12227916, a8_1397, a0, cnt1374, x04_1394, rd1355, e1_imm, w1d201016, x02_31c, wc40289d6, e9_count, x18_rep, x18_rep_b, s1_r1p3, not_p, p2_1811, p6_1793, x18_p4, x18_cnt, eaf, c9, e6w, w46, e9w, dc, cb, w08856819, w0a000019, p1clr, a7_1595, e2_1596, a3_1605, s4_1606, s1_1606, w00000003_1609, any_1612, p1614, w40000003, w0000000300000002, x17_jump, is_x02_e2, sets_p1, is_x18_e9, is_x00_7, is_x03_s2, cnt1379, arm1379 };

/// What the word-exact rules read before the bundle ran.
const LateValues = struct {
    a10_1693: u32 = undefined,
    a11_1671: u32 = undefined,
    a14_1612: u32 = undefined,
    a1662: u32 = undefined,
    a17_1612: u32 = undefined,
    a1_1595: u32 = undefined,
    a2_1704: u32 = undefined,
    a3_1605_v: u32 = undefined,
    a4_1612: u32 = undefined,
    a5_1705: u32 = undefined,
    a7_c5e: u32 = undefined,
    a8_1397_v: u32 = undefined,
    a9_1609: u32 = undefined,
    bit_1720: u32 = undefined,
    bitv_1720: u32 = undefined,
    cb_a12: u32 = undefined,
    cb_e4: u32 = undefined,
    cb_x: u32 = undefined,
    cnt1374_v: u32 = undefined,
    dc_max: u32 = undefined,
    dc_x: u32 = undefined,
    e1_1609: u32 = undefined,
    e1_1612: u32 = undefined,
    e1_1667: u32 = undefined,
    e2_1559: u32 = undefined,
    e2_1612: u32 = undefined,
    e2_1694: u32 = undefined,
    e2_1705: u32 = undefined,
    e3_1612: u32 = undefined,
    e4_1596: u32 = undefined,
    e4_1666: u32 = undefined,
    e4_ri: u32 = undefined,
    e5_1669: u32 = undefined,
    e5_pre: u32 = undefined,
    e6w: bool = undefined,
    e9_1555: u32 = undefined,
    e9_1691: u32 = undefined,
    ef_e3: u32 = undefined,
    ef_p7: u8 = undefined,
    ef_y: u32 = undefined,
    efw: bool = undefined,
    head: u32 = undefined,
    m_1609: i64 = undefined,
    m_1748: i64 = undefined,
    m_1759: i64 = undefined,
    not_p: u32 = undefined,
    p1614: Patch1614 = undefined,
    p1_1699: u8 = undefined,
    p1_1784: u8 = undefined,
    p1clr_e1: u32 = undefined,
    p1clr_e5: u32 = undefined,
    p2_1677: bool = undefined,
    p2_1811: u8 = undefined,
    p3_1692: u8 = undefined,
    p6_1793: u8 = undefined,
    pre1708: Pre1708 = undefined,
    pre1715: Pre1715 = undefined,
    pre1719: Pre1719 = undefined,
    pre1722: Pre1722 = undefined,
    pre1730: Pre1730 = undefined,
    r1_pre: u32 = undefined,
    r3_1394: u32 = undefined,
    r3_1612: u32 = undefined,
    r444: u8 = undefined,
    r444_e1: u32 = undefined,
    r444_p: [3]u8 = undefined,
    r444_p4: u8 = undefined,
    r444_p5: u8 = undefined,
    r444_r3: u32 = undefined,
    r444_r5: u32 = undefined,
    rd1355: bool = undefined,
    rd1356: bool = undefined,
    rd1813: bool = undefined,
    rd_v: u32 = undefined,
    s11_1672: u32 = undefined,
    s1_1606_v: u32 = undefined,
    s1_r1_v: u32 = undefined,
    s2_1720: u32 = undefined,
    s4_1606_v: u32 = undefined,
    s5_pre: u32 = undefined,
    s6_1666: u32 = undefined,
    s8_1612: u32 = undefined,
    s9_pre: u32 = undefined,
    v_1612: u32 = undefined,
    w0000000200000110_1612: bool = undefined,
    w0000000200002000_1612: bool = undefined,
    w00000003_1612: bool = undefined,
    w00000003_p7: u8 = undefined,
    w00000017_y: u32 = undefined,
    w00000019_a8: u32 = undefined,
    w00004000_jump: bool = undefined,
    w08856819_a4: i32 = undefined,
    w08856819_r1: u32 = undefined,
    w08856819_y: u32 = undefined,
    w0a000019_y: u32 = undefined,
    w10000019_y: u32 = undefined,
    w10003004_1612: bool = undefined,
    w41bf928a: [2]u32 = undefined,
    w46: bool = undefined,
    w4a: bool = undefined,
    w4x_a12: u32 = undefined,
    w4x_s5: u32 = undefined,
    w4x_y: u32 = undefined,
    w50: bool = undefined,
    w80000015_x: ?u32 = undefined,
    w80600018_1612: bool = undefined,
    w98f00004_1612: bool = undefined,
    x18_rep_n: i64 = undefined,
    y1650: u32 = undefined,
};

fn executeSlotsImpl(comptime full: bool, gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    var late: Late(full) = .{};
    defer late.finish(gpa, state, bundle);
    // Inlined, the ordinary bundle's few values stay in registers.
    return @call(if (full) .never_inline else .always_inline, runSlots, .{ full, gpa, state, bundle, &late });
}

fn runSlots(comptime full: bool, gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(full)) RunError!void {
    // The word-exact rules outgrow the default comptime branch quota.
    @setEvalBranchQuota(20000);
    // 1650 (ck111, pkt_k1): st.y 20e5d8af 20e98024 also stores its value to Y:0x2EC5, the immediate it loads
    // e1 with (kit 511), beside the generic's Y:[e4] (0x2ED8): 40002829 reads the count back from 0x2EC5 and
    // 59a40287 adds 1, so silicon's second pass has R6 = s6 = s7 = 2 and packet 0 ends with Y:0x2EC5 = Y:0x2ED8
    // = 2.  INFERRED from the route.
    const y1650: ?u32 = if (full and (wordsEq(bundle, &.{ 0x20E5D8AF, 0x20E98024 }))) state.e[4] else null;
    if (y1650) |v| {
        late.set.insert(.y1650);
        late.v.y1650 = v;
    }
    // 1660 (ck124, ck125; INFERRED placement): c0142430 40172109 (bcc c0142430 40172109) also writes R6 <-
    // its new e2 (0x109C, 0x109D on the second pass), which silicon holds at b0003017 28000580 ...
    const r1660 = full and wordsEq(bundle, &.{ 0xC0142430, 0x40172109 });
    if (r1660) {
        late.set.insert(.r1660);
    }
    // 1662 (kits 527, 529): 43e00019 08010000 00001b24 68580000 leaves A1 <- Y:[e4] (0xA04 / 0xD04 in kit
    // 463's frames, whatever A16, A1, A11, R2, s9 or e2 hold), not the AGU value A16; s15 <- A16 and X:[old
    // A1] <- s9 stand.  Only that word.
    const a1662: ?u32 = if (full and wordsEq(bundle, &.{ 0x43E00019, 0x08010000, 0x00001B24, 0x68580000 })) state.getY(state.e[4] & 0xFFFF) orelse 0 else null;
    if (a1662) |v| {
        late.set.insert(.a1662);
        late.v.a1662 = v;
    }
    // 1663 (kits 530, 532): (20200010 60449000, A16 <- #0) also clears R2 (0x3002 / 0x1122 in kit 463's
    // frames, p 0 and 1).  Only that word.
    const r1663 = full and wordsEq(bundle, &.{ 0x20200010, 0x60449000 });
    if (r1663) {
        late.set.insert(.r1663);
    }
    // 1666 (kit 538, mk108): dc333031 20240305 s6 <- sat24((s6 + s7) << 6), 00000036 16664000 ..'s form, over
    // the generic's unshifted sum; its e1 step is the generic's.  06e00016 00040002 .. 06e00016 00040002
    // 8c000105 also writes e4 <- s6[23:8] beside the generic's s7 <- e8.  Only those words.
    const s6_1666: ?u32 = if (full and wordsEq(bundle, &.{ 0xDC333031, 0x20240305 })) satShl6_1641(state.s[6], state.s[7]) else null;
    if (s6_1666) |v| {
        late.set.insert(.s6_1666);
        late.v.s6_1666 = v;
    }
    const e4_1666: ?u32 = if (full and wordsEq(bundle, &.{ 0x06E00016, 0x00040002, 0x8C000105 })) (state.s[6] >> 8) & 0xFFFF else null;
    if (e4_1666) |v| {
        late.set.insert(.e4_1666);
        late.v.e4_1666 = v;
    }
    // 1667 (kit 540, mk108, mk109): 000001c0 b7840008 .. leaves e1 = s7, the value it stores at Y:[e1] (the
    // output ring's ready flag on the route), not the cell's old value; 1ac29494 0a200600 then hands it to
    // X:0x14A4.  00040230 40177000 00040230 40177000 steps e1 by 1.  Only those words.
    const e1_1667: ?u32 = if (!full) null else if (wordsEq(bundle, &.{ 0x000001C0, 0xB7840008, 0x0000001F, 0x00000001, 0x0010C020, 0x14000030, 0x00000000 }))
        state.s[7] & 0xFFFF
    else if (wordsEq(bundle, &.{ 0x00040230, 0x40177000 }))
        (state.e[1] +% 1) & 0xFFFF
    else
        null;
    if (e1_1667) |v| {
        late.set.insert(.e1_1667);
        late.v.e1_1667 = v;
    }
    // 1668, 1782 (kits 541, 609): 4000000e 03748700 and 4000000e 08748700 4000000e 08748700 read an 8-bit
    // field when p<S[27:24]> is 0: s7 <- the stream's next byte (0x12 under the pattern, 0 with the stream
    // off) and 0 when the flag is set.  The fill element's length escape.  That the read consumes the
    // byte is INFERRED.  Only those words.
    if (full and (wordsEq(bundle, &.{ 0x4000000E, 0x03748700 }) or wordsEq(bundle, &.{ 0x4000000E, 0x08748700 }))) {
        state.s[7] = if (state.p[bundle[1] >> 24] != 0) 0 else streamBits(state, 8) orelse return;
        return;
    }
    // 1784 (ck164, ck165): 6a000019 000a0215 .. also writes p1 <- (R10 != #{w3[4:0], w2[31]} = 11), so
    // codebook 11 falls through cd41a8d0 800203b4 into the escape loop (silicon has p1 = 0 at 5000d017
    // 28000503 .. there, 1 on the other codebooks' route).  "!=" against "<" is OPEN, as is A10, equal to R10
    // there.  Only that word.
    const p1_1784: ?u8 = if (full and wordsEq(bundle, &.{ 0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005 })) @intFromBool(state.r[10] & 0xFFFF != 11) else null;
    if (p1_1784) |v| {
        late.set.insert(.p1_1784);
        late.v.p1_1784 = v;
    }
    // 1785: 1c000016 00f50000 .. also stores the pair's first value, 214's Y:[e<w2[24:21]>] <- s<w2[3:0]>
    // (INFERRED: the escape loop's other store is 00041770 40172000).  Only that word.
    if (full and wordsEq(bundle, &.{ 0x1C000016, 0x00F50000, 0xE9750002 }))
        state.putY(gpa, state.e[11], state.s[2] & 0xFFFF) catch return RunError.OutOfMemory;
    // 1789 (packet 4's dump): 00000ff9 00240000 17010993 04000000 also clears Y:[e2], e2 read before the word: its loop empties the
    // scale factors from 0x13CE before a channel's are read, so a band without data keeps 0 (silicon
    // has 0 in all 19).  That the 0 is a constant is INFERRED.  Only that word.
    if (full and wordsEq(bundle, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 }))
        state.putY(gpa, state.e[2], 0) catch return RunError.OutOfMemory;
    // 1669 (kit 541): d8002819 00004502 0003b000 90000000 leaves e5 = R11 + 5 (0x3010 / 0x11C0 in kit 463's
    // frames), not #5: with R11 twice the slot, the output ring's next ready flag (Y:[5 + 2 slot]).  R11 is
    // read before the word.  Only that word.
    const e5_1669: ?u32 = if (full and wordsEq(bundle, &.{ 0xD8002819, 0x00004502, 0x0003B000, 0x90000000 })) (state.r[11] +% 5) & 0xFFFF else null;
    if (e5_1669) |v| {
        late.set.insert(.e5_1669);
        late.v.e5_1669 = v;
    }
    // 1670 (kit 542): 40800236 00046200 e0250034 writes s4 <- #h[20:5] = 0x11 and s2 <- 0, both frames, p 0
    // and 1; whether s2's 0 is a load is OPEN.  Only that word.
    if (full and wordsEq(bundle, &.{ 0x40800236, 0x00046200, 0xE0250034 })) {
        state.s[4] = (bundle[0] >> 5) & 0xFFFF;
        state.s[2] = 0;
        return;
    }
    // 1671 (kit 542): 80000016 17040005 40016000 also steps A11 by 1.  Only that word.
    const a11_1671: ?u32 = if (full and wordsEq(bundle, &.{ 0x80000016, 0x17040005, 0x40016000 })) (state.readA(11) +% 1) & 0xFFFF else null;
    if (a11_1671) |v| {
        late.set.insert(.a11_1671);
        late.v.a11_1671 = v;
    }
    // 1672 (kits 541, 543): 01766800 61cc0088 .. also writes s11 <- R8, read before the word (0x3008, 0x1188
    // and a planted 0x77), p all 0.  With p all 1 it leaves the kit: OPEN. Only that word.
    const s11_1672: ?u32 = if (full and wordsEq(bundle, &.{ 0x01766800, 0x61CC0088, 0x00000000, 0x00000003, 0xC8100000, 0x07000008, 0x0000B004 })) state.r[8] else null;
    if (s11_1672) |v| {
        late.set.insert(.s11_1672);
        late.v.s11_1672 = v;
    }
    // 1677 (kits 550 - 552): 00000419 53304000 81008701 81e78000 also writes p2 <- (A15 != 1), read before
    // the word: A15 is c0000016 00040007 ..'s three stream bits.  Only that word.
    const p2_1677: ?bool = if (full and wordsEq(bundle, &.{ 0x00000419, 0x53304000, 0x81008701, 0x81E78000 })) state.readA(15) & 0xFFFF != 1 else null;
    if (p2_1677) |v| {
        late.set.insert(.p2_1677);
        late.v.p2_1677 = v;
    }
    // 1687 (kit 559): 000001d6 90904000 600021ac also clears p3 (frames A and B, p all 1).
    if (full and wordsEq(bundle, &.{ 0x000001D6, 0x90904000, 0x600021AC })) {
        late.set.insert(.w000001d6);
    }
    // 1689 (kit 560): 1c0278f4 42000934 also writes A8 <- #head[20:5] = 0x13C7.
    if (full and wordsEq(bundle, &.{ 0x1C0278F4, 0x42000934 })) {
        late.set.insert(.w1c0278f4);
    }
    // 1691 (kit 560): 00000002 00000048 00006000 04900000 00007019 c0020800 also writes e2 <- e9 - 1, p3 <-
    // (that > 0, signed 16) and e9 <- 0, and its s3 is 0 (x17's X word read 0xE00000 there).  Only that word.
    const e9_1691: ?u32 = if (full and wordsEq(bundle, &.{ 0x00000002, 0x00000048, 0x00006000, 0x04900000, 0x00007019, 0xC0020800 })) (state.e[9] -% 1) & 0xFFFF else null;
    if (e9_1691) |v| {
        late.set.insert(.e9_1691);
        late.v.e9_1691 = v;
    }
    // 1692 (kits 560 - 562): 42000019 00060614 0a6a2000 21d60000 also writes p3 <- (A12 == 0), read before
    // the word: A12 alone zero sets it, every other A zero clears it.
    const p3_1692: ?u8 = if (full and wordsEq(bundle, &.{ 0x42000019, 0x00060614, 0x0A6A2000, 0x21D60000 })) @intFromBool(state.readA(12) & 0xFFFF == 0) else null;
    if (p3_1692) |v| {
        late.set.insert(.p3_1692);
        late.v.p3_1692 = v;
    }
    // 1693 (kit 560): 00000003 00400000 1d800000 10082800 278e0000 00a0c100 also writes A10 <- R2 + 0x13C7
    // (w4[31:17]; 0x3002 gave 0x43C9), R2 read before the word.
    const a10_1693: ?u32 = if (full and wordsEq(bundle, &.{ 0x00000003, 0x00400000, 0x1D800000, 0x10082800, 0x278E0000, 0x00A0C100 })) (state.r[2] +% 0x13C7) & 0xFFFF else null;
    if (a10_1693) |v| {
        late.set.insert(.a10_1693);
        late.v.a10_1693 = v;
    }
    // 1694 (kit 560): 28000012 a8551535 also counts e2 <- e2 - 1, p4 <- (new e2 > 0), as 00000010 a0064840
    // does.  Only that word.
    const e2_1694: ?u32 = if (full and wordsEq(bundle, &.{ 0x28000012, 0xA8551535 })) (state.e[2] -% 1) & 0xFFFF else null;
    if (e2_1694) |v| {
        late.set.insert(.e2_1694);
        late.v.e2_1694 = v;
    }
    // 1699 (kit 566): 1c000016 14050400 42020742 also writes p1 <- (R8 >= the group's end), 16-bit signed:
    // clear with R8 = 0 alone, set with every register 0.  INFERRED: the end is A10, as 8050aeac's test (no
    // single zero in s, e or A clears p1).
    const p1_1699: ?u8 = if (full and wordsEq(bundle, &.{ 0x1C000016, 0x14050400, 0x42020742 })) @intFromBool(sx16((state.r[8] -% state.readA(10)) & 0xFFFF) >= 0) else null;
    if (p1_1699) |v| {
        late.set.insert(.p1_1699);
        late.v.p1_1699 = v;
    }
    // 1710 (kit 572): the group loop's section data.  d0869416 02304507 .. reads s2 <- 4 stream bits (the
    // codebook), 000a2451 34c41b00 s4 <- s4 bits (the length; 5 measured) and c4000018 00000242 .. s2 <- s4
    // bits (the length after an escape; by analogy).  A width over 16, as the kits' frames have, read 0
    // (565).
    if (full) if (sectionRead(bundle)) |r| {
        const n: usize = if (r.fixed != 0) r.fixed else state.s[4];
        const v = if (n > 16) 0 else streamBits(state, n) orelse return;
        try executeSlotsImpl(false, gpa, state, bundle);
        state.s[r.dest] = v;
        return;
    };
    // 1700 (kit 565): d08691c4 00000505 .. writes e11 <- R10 + 0x10D2, R13 and A2 <- s4.
    if (full and wordsEq(bundle, &.{ 0xD08691C4, 0x00000505, 0x00040000, 0x00680000, 0x10000000, 0x81040080 })) {
        const v = state.s[4] & 0xFFFF;
        state.e[11] = (state.r[10] +% 0x10D2) & 0xFFFF;
        state.r[13] = v;
        state.setA(2, v);
        return;
    }
    // 1701 (kits 565, 566, 572): 2fa011d7 00060400 4400000a writes e6 <- s2 and p2 <- (R5 != s4): a section
    // length that is not the escape value.
    if (full and wordsEq(bundle, &.{ 0x2FA011D7, 0x00060400, 0x4400000A })) {
        state.e[6] = state.s[2] & 0xFFFF;
        state.p[2] = @intFromBool((state.r[5] ^ state.s[4]) & 0xFFFF != 0);
        return;
    }
    // 1702 (kit 565): 002001d6 0000a440 a0c20300 also writes p1 <- p1 or p2 (0 with p all clear, 1 with all
    // set, 1 on the route with p2 alone).
    if (full and wordsEq(bundle, &.{ 0x002001D6, 0x0000A440, 0xA0C20300 })) state.p[1] |= state.p[2];
    // 1703 (kits 565, 566, 572): 00000017 320601a0 4004df40 writes e6 and R10 <- e13 + 1 and jumps q +
    // sx11(S2[24:14]) = q + 0x13 on p1 alone.
    if (full and wordsEq(bundle, &.{ 0x00000017, 0x320601A0, 0x4004DF40 })) {
        const v = (state.e[13] +% 1) & 0xFFFF;
        if (state.p[1] != 0) state.pending_jmp_offset = 0x13;
        state.e[6] = v;
        state.r[10] = v;
        return;
    }
    // 1704 (kit 565): 00000016 c5040001 4000e0c0 writes A2 beside R7 <- A2 - R3.
    const a2_1704: ?u32 = if (full and wordsEq(bundle, &.{ 0x00000016, 0xC5040001, 0x4000E0C0 })) (state.readA(2) -% state.r[3]) & 0xFFFF else null;
    if (a2_1704) |v| {
        late.set.insert(.a2_1704);
        late.v.a2_1704 = v;
    }
    // 1705 (kits 565, 567): 00000002 00000110 .. also writes e2 <- e2 + 1 and A5 <- A5 + A7 - R6.
    const w0000000200000110 = full and wordsEq(bundle, &.{ 0x00000002, 0x00000110, 0x00C00000, 0x106814A7, 0x00000810, 0x05800800 });
    const e2_1705: u32 = (state.e[2] +% 1) & 0xFFFF;
    const a5_1705: u32 = (state.readA(5) +% state.readA(7) -% state.r[6]) & 0xFFFF;
    if (w0000000200000110) {
        late.set.insert(.w0000000200000110);
        late.v.a5_1705 = a5_1705;
        late.v.e2_1705 = e2_1705;
    }
    // 1706 (kit 565): 05830017 120b00c0 .. writes e11 and R7 <- e6 + 1, A6 <- R13.
    if (full and wordsEq(bundle, &.{ 0x05830017, 0x120B00C0, 0x400000FA })) {
        const v = (state.e[6] +% 1) & 0xFFFF;
        state.setA(6, state.r[13] & 0xFFFF);
        state.e[11] = v;
        state.r[7] = v;
        return;
    }
    // 1707 (kit 565): b8869004 00000507 .. writes s2 and R8 <- A5, e15 <- R7 + 0x10D2.
    if (full and wordsEq(bundle, &.{ 0xB8869004, 0x00000507, 0x01400000, 0x78400005, 0x00000810, 0x1B002400 })) {
        const v = state.readA(5) & 0xFFFF;
        state.e[15] = (state.r[7] +% 0x10D2) & 0xFFFF;
        state.s[2] = v;
        state.r[8] = v;
        return;
    }
    // 1708 (kits 568, 570): what a run of words write beside, or in place of, the generic.
    const pre1708 = if (full) Pre1708.read(state, bundle) else null;
    if (pre1708) |pre| if (pre.alone()) return pre.apply(state);
    if (pre1708) |v| {
        late.set.insert(.pre1708);
        late.v.pre1708 = v;
    }
    // 1716 (kits 575, 577): three more stream reads in the Huffman handlers.  4140002e 0204e000 and 4100002e
    // 0504e000 drop one bit and write s10 / s8 <- 1; 00180410 81004000 is R8 <- 4 bits.
    if (full) if (wordsEq(bundle, &.{ 0x00180410, 0x81004000 })) {
        state.r[8] = streamBits(state, 4) orelse return;
        return;
    };
    // 1720 (kits 578 to 585): the section data's reads.  b0000417 0c033b06 .. is R7 <- 9 bits and e13 <- e6 +
    // R6; 00982450 80e04000 and 40993c45 are 1727's decode; c0000416 92404384 .. is s2 <- 5 bits beside
    // 1719's.  00280410 81004000 is R8 <- 6 bits.
    if (full) if (wordsEq(bundle, &.{ 0xB0000417, 0x0C033B06, 0x60002002 })) {
        const v = streamBits(state, 9) orelse return;
        state.e[13] = (state.e[6] +% state.r[6]) & 0xFFFF;
        state.r[7] = v;
        return;
    };
    if (full) if (wordsEq(bundle, &.{ 0x00982450, 0x80E04000 })) {
        state.r[7] = streamVlc(state, state.s[4]) orelse return;
        return;
    };
    // One bit each: 0x883 R3, 0x8CA s4, 0x8D8 R5.
    const bit_1720: u32 = if (!full) 0 else if (wordsEq(bundle, words1719[9])) 1 else if (wordsEq(bundle, &.{ 0xA0955417, 0x68202506, 0x00000033 })) 2 else if (wordsEq(bundle, words1719[15])) 3 else 0;
    const bitv_1720: u32 = if (bit_1720 != 0) streamBits(state, 1) orelse return else 0;
    if (bit_1720 != 0) {
        late.set.insert(.bit_1720);
        late.v.bit_1720 = bit_1720;
        late.v.bitv_1720 = bitv_1720;
    }
    const s2_1720: ?u32 = if (full and wordsEq(bundle, &.{ 0xC0000416, 0x92404384, 0x6000201C })) (streamBits(state, 5) orelse return) else null;
    if (s2_1720) |v| {
        late.set.insert(.s2_1720);
        late.v.s2_1720 = v;
    }
    // 1722: c0c006e8 is Y:[e7] <- s3 alone.
    if (full) if (wordsEq(bundle, &.{0xC0C006E8})) {
        state.putY(gpa, state.e[7], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        return;
    };
    if (full) if (wordsEq(bundle, &.{ 0x00280410, 0x81004000 })) {
        state.r[8] = streamBits(state, 6) orelse return;
        return;
    };
    if (full) if (wordsEq(bundle, &.{ 0x4140002E, 0x0204E000 }) or wordsEq(bundle, &.{ 0x4100002E, 0x0504E000 })) {
        // 1787: only while p<S1[27:24]> is clear, as the conditional reads before it: the ninth bit of
        // an escape's prefix.  The kits read it with p 0 (INFERRED for p 1, whose rows show no count).
        if (state.p[bundle[1] >> 24] == 0) _ = streamBits(state, 1) orelse return;
        state.s[if (bundle[0] == 0x4140002E) 10 else 8] = 1;
        return;
    };
    // 1788 (ck164): the rest of the escape.  43020445 (43020445, 43020445), 43010445 and 43050445 copy the
    // stream's bit position into s<h[18:15]>, 16 bits, so that the difference across the prefix is its
    // length; 40091445 and 400a2445 read s<h[14:11]> bits into s<h[18:15]>.  INFERRED from the standard's
    // escape; the position's width and wrap are OPEN.
    if (full and bundle.len == 1 and state.stream_on) {
        const d: usize = (bundle[0] >> 15) & 0xF;
        switch (bundle[0]) {
            0x40091445, 0x400A2445 => {
                const n = state.s[(bundle[0] >> 11) & 0xF] & M24;
                state.s[d] = if (n == 0 or n > 16) 0 else streamBits(state, n) orelse return;
                return;
            },
            else => {},
        }
    }
    // 1715: the rest of those handlers.
    const pre1715: ?Pre1715 = if (full) blk: {
        var pre = Pre1715.read(state, bundle) orelse break :blk null;
        if (state.stream_on and (pre.k == 21 or pre.k == 23)) pre.yd = streamVlc(state, pre.s[7]) orelse return;
        break :blk pre;
    } else null;
    if (pre1715) |pre| if (pre.alone()) return pre.apply(state);
    if (pre1715) |v| {
        late.set.insert(.pre1715);
        late.v.pre1715 = v;
    }
    // 1719: a run of words.
    const pre1719 = if (full) Pre1719.read(state, bundle) else null;
    if (pre1719) |pre| if (pre.alone()) return pre.apply(state);
    if (pre1719) |v| {
        late.set.insert(.pre1719);
        late.v.pre1719 = v;
    }
    // 1722: a run of words (whose store is here).
    const pre1722 = if (full) Pre1722.read(state, bundle) else null;
    if (pre1722) |pre| if (pre.alone()) {
        if (pre.k == 22) state.putY(gpa, pre.e[5], pre.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
        return pre.apply(state);
    };
    if (pre1722) |v| {
        late.set.insert(.pre1722);
        late.v.pre1722 = v;
    }
    // 1730: a run of words.
    const pre1730 = if (full) Pre1730.read(state, bundle) else null;
    if (pre1730) |pre| if (pre.k == 19 or pre.k == 15 or pre.k == 49 or pre.k == 33) return pre.apply(state);
    if (pre1730) |pre| if (pre.k == 50) return if (state.p[1] != 0) RunError.UnknownForm else pre.apply(state);
    if (pre1730) |v| {
        late.set.insert(.pre1730);
        late.v.pre1730 = v;
    }
    // 1673 (kits 542, 544): 00000019 06a00700 81020000 41e78002 sets p8, in both frames and with s, e, R and
    // A all zero.  A constant or a compare true in every measured frame: OPEN.  Only that word.
    const p8_1673 = full and wordsEq(bundle, &.{ 0x00000019, 0x06A00700, 0x81020000, 0x41E78002 });
    if (p8_1673) {
        late.set.insert(.p8_1673);
    }
    // 1657 (kit 520): (41bf928a, no form) stores s15 at X:[A18] (X:0x11C4 on the route and in the kits, A18
    // unseeded there), not the Y:[e4] value the generic stores; its R6 <- Y:[e4] stands.
    const w41bf928a: ?[2]u32 = if (full and (bundle.len == 1 and bundle[0] == 0x41BF928A)) .{ state.readA(18) & 0xFFFF, state.s[15] & M24 } else null;
    if (w41bf928a) |v| {
        late.set.insert(.w41bf928a);
        late.v.w41bf928a = v;
    }
    // 1580 (kits 434-436, ck46): x18 1ca00018 0013e306 80000000 a006002b also jumps on p7 (p_k = bits 0..2 of
    // k jumped, bit 3 not) to q + w1[29:18] = q + 4, 3282ad57 9802a076 .., which then runs twice (its delay
    // slot and its target).  1562 / 1563's predicate field w1[30:27] is 0 here; h[29:26] = 7 when it is 0
    // fits all three, OPEN.  Only that word.
    const d8 = full and (bundle.len == 4 and bundle[0] == 0x1CA00018 and bundle[1] == 0x0013E306 and bundle[2] == 0x80000000 and bundle[3] == 0xA006002B);
    // Its 1501 s3 / s5 moves do not show when 3282ad57 9802a076 .. follows (kits 435, 436: s5 keeps its seed,
    // or holds the first 3282ad57 9802a076 ..'s load when taken), OPEN.
    if (d8) {
        late.set.insert(.d8);
    }
    // 1589 (kit 444): four words of 00029dd7 37208000 ..'s routine, after the generic handler.  Only those words.
    //   00000003 00000080 .. x03 00000003 00000080 07806000 00000001 0008d078 20d00100: s15 <- R3, p3 <- 1
    //   00000003 00000100 .. x03 00000003 00000100 07804000 02800001 000ad078 20000100: p2 <- 1
    //   017469c0 00000008 .. x01 017469c0 ... 5011e020 06800030 0000f004: s15 <- 0x11C3 for both seeds (its
    //          source OPEN: a constant, or a cell no seed reaches)
    //   017519c0 00000088 .. x01 017519c0 ... 5511e020 07000038 0000f004: s15 <- R5 (w4[27:24] = 5 against 017469c0 00000008 ..'s 0)
    const r444 = if (full) routine444(bundle) else 0;
    const r444_r3: u32 = state.r[3];
    const r444_r5: u32 = state.r[5];
    const r444_e1: u32 = state.e[1];
    const r444_p = [3]u8{ state.p[1], state.p[2], state.p[3] };
    const r444_p5: u8 = state.p[5];
    const r444_p4: u8 = state.p[4];
    if (r444 != 0) {
        late.set.insert(.r444);
        late.v.r444 = r444;
        late.v.r444_e1 = r444_e1;
        late.v.r444_p = r444_p;
        late.v.r444_p4 = r444_p4;
        late.v.r444_p5 = r444_p5;
        late.v.r444_r3 = r444_r3;
        late.v.r444_r5 = r444_r5;
    }
    // s0 always reads 0 and a write to it is discarded (fact 438).
    late.set.insert(.s0);
    if (bundle.len == 0) return;
    // 1588 (ck50, kit 443): x17 00029dd7 37208000 a0355202 (S1[22:20] = 010, read as 457's stop) is a call to
    // the arm's base + S2[21:9] = 40229286, whose first word loads A1 = 0x1494 (silicon's A1 after it; e1 <-
    // #h[20:5] = 0x14EE before).  Delay bundles as 923's call, unmeasured.  Whether other stop-row words call
    // is OPEN.  Only that word.  1599 (ck59, kit 457): it also stores Y:[e1] <- s7 before the e1 write, like
    // the st.wr run around it. 1659 (k526, pkt_k1): 80029e76 01200000 .. call 80029e76 01200000 80332600 also
    // does e1 <- #h[20:5] = 0x14F3, as 00029dd7 37208000 ..'s (without its Y:[e1] <- s7: Y:0 stays 0):
    // 20029e4f 20c38000's st.wr then puts s6 at Y:0x14F3 (silicon 1), not Y:[0].  Only that word. 1796:
    // 00025536 01080002 81fa6400 and 80025516 01080000 .. 80025516 01080000 81fa3800 load e<w1[1:0], h[31]>
    // with #h[20:5] and jump by the signed S2[22:9], their next two words the delay slots: the window's
    // length class goes to Y:0x12A9 and Y:0x12A8 and the call's tail goes on at 50144830 4416022c and
    // 08167808.  INFERRED from the arms beside them and Y:0x12A9 = 2 at packet 4's end.
    if ((full and (wordsEq(bundle, &.{ 0x00025536, 0x01080002, 0x81FA6400 }))) or (full and (wordsEq(bundle, &.{ 0x80025516, 0x01080000, 0x81FA3800 })))) {
        state.e[((bundle[1] & 3) << 1) | (bundle[0] >> 31)] = (bundle[0] >> 5) & 0xFFFF;
        const off: u14 = @truncate(bundle[2] >> 9);
        state.pending_jmp_offset = @as(i14, @bitCast(off));
        return;
    }
    if (full and wordsEq(bundle, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 }) and state.p[1] != 0) {
        state.pending_jmp_offset = 0x1AF2 - 0x1AC0; // 1805
    }
    // 1812 (kit 616, p1 to p15 one at a time): 00000016 01000040 20008a1c jumps q + S2[21:9] on p2: the short
    // windows' max_sfb and grouping.
    if (full and state.p[2] != 0 and wordsEq(bundle, &.{ 0x00000016, 0x01000040, 0x20008A1C })) {
        state.pending_jmp_offset = 0x1FC4 - 0x1F7F;
    }
    // 1818 (kit 618): 00018410 00020000 reads 1 stream bit into s3 (ms_used, a band a pass) and jumps to
    // itself while p4 is set, its delay slots 28000012 a8551535's store and a nop: its offset is 0 (1833).
    if (full and wordsEq(bundle, &.{ 0x00018410, 0x00020000 })) {
        state.s[3] = streamBits(state, 1) orelse return;
        if (state.p[4] != 0) state.pending_jmp_offset = 0;
        return;
    }
    // 1825 (kit 620): 21510017 171000c0 40000110: s1 <- e6 - R8, R8 <- A2 (0xFFE058 and 0xFFF738; the next
    // group's first window less this one's).  No generic form.
    if (full and wordsEq(bundle, &.{ 0x21510017, 0x171000C0, 0x40000110 })) {
        state.s[1] = @truncate(@as(u64, @bitCast(sx16(state.e[6]) - sx16(state.r[8]))) & M24);
        state.r[8] = state.readA(2) & 0xFFFF;
        return;
    }
    // 1826 (kit 620): 50860004 1fc8052b ..'s e6 <- R10 + 0x10C0, the group lengths' cells; no jump, p all 0
    // or all 1, and nothing else in the 69 slots.
    if (full and wordsEq(bundle, &.{ 0x50860004, 0x1FC8052B, 0x10000000, 0, 0, 0x01000000 })) {
        state.e[6] = (state.r[10] +% 0x10C0) & 0xFFFF;
        return;
    }
    // 1821: 00000019 0002a370 42000082 d4000900 is 00000019 0002a370 ..'s word but for w2[30:29], and arms
    // the halt deadline (kit 619's rows stop at their third store).  INFERRED: the same slots.
    if (full and wordsEq(bundle, &.{ 0x00000019, 0x0002A370, 0x42000082, 0xD4000900 }))
        return executeSlotsImpl(full, gpa, state, &.{ 0x00000019, 0x0002A370, 0x22000082, 0xD4000900 });
    // 1816 (kit 617, p1 to p8 one at a time, a sled after it): 00000817 30004008 .. jumps q + 7 with p1 clear
    // (the window joins the group before it), over 00040450 40174000's store of a new group's first window.
    if (full and state.p[1] == 0 and wordsEq(bundle, &.{ 0x00000817, 0x30004008, 0x4001C400 })) {
        state.pending_jmp_offset = 7;
    }
    if (full and (bundle.len == 3 and bundle[0] == 0x80029E76 and bundle[1] == 0x01200000 and bundle[2] == 0x80332600)) {
        state.e[1] = (bundle[0] >> 5) & 0xFFFF;
        return x16Call(state, bundle);
    }
    if (full and (bundle.len == 3 and bundle[0] == 0x00029DD7 and bundle[1] == 0x37208000 and bundle[2] == 0xA0355202)) {
        state.putY(gpa, state.e[1], state.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
        state.e[1] = (bundle[0] >> 5) & 0xFFFF;
        return x16Call(state, bundle);
    }
    // 1397 (mk174-mk176): 01768800 00580098 .. with its delay bundles (00000017 77018000 .. x17.ms, 81248eac
    // pcond) leaves A8 <- 2 * A10 (A_k = 1 << k gave 0x800; A all 0 gave 0; s / e / R inert). It lands before
    // 81248eac's pcond reads A8: silicon's p9 at 00000016 01181848 .. is 1 (R2 0 >= A8 0). Modelled at the
    // end of 01768800 00580098 ..'s bundle; which of the three words carries it, and A8 when 01768800
    // 00580098 ..'s jump (on p9) is not taken, are OPEN. 1498 (mk340, mk341): 609e1017 00000d32 6001e004
    // never jumps and writes e4 and R1 <- (R12 + 0x13C2) & 0xFFFF (0x13C2 = w0[26:11]; R12 0xFFFF gave
    // 0x13C1; e7 inert), whatever p.  1499 (mk340, mk344): on p6 it also jumps to q + 7: kit 340's dumps fit
    // + 7, + 13 or + 14 only, and mk338's forward frame read 0xFFFF, which + 7 .. + 9 give.
    if (full and (wordsEq(bundle, &.{ 0x609E1017, 0x00000D32, 0x6001E004 }))) {
        const v = (state.r[12] +% ((bundle[0] >> 11) & 0xFFFF)) & 0xFFFF;
        state.e[4] = v;
        state.r[1] = v;
        if (state.p[6] != 0) state.pending_jmp_offset = 7;
        return;
    }
    // 1562 (kits 411, 412): x18 00000018 46a40004 17000a0c a4001004 loads A8 <- Y:[e2] (old e2; 0x520 from
    // Y:[0x200]), writes e2 <- R2 - 0xA (16 bits; R2 0 / 0x100 / 0x3002 / 0x1122) and jumps on p8 (p_k = bit
    // 3 of k alone jumped) to q + w1[29:18] = q + 0x1A9 (the partial frame lands in R2's store), x19's jump
    // field.  Fields of the loads and the - 0xA OPEN.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00000018, 0x46A40004, 0x17000A0C, 0xA4001004 }))) {
        const y = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        state.e[2] = (state.r[2] -% 0xA) & 0xFFFF;
        state.setA(8, y);
        if (state.p[8] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
        return;
    }
    // 1563 (kits 411, 412): x19 10000019 1b880318 00020000 ec000001 writes R2 <- R2 + e6 (16 bits, two seed
    // sets) and jumps on p3 (p_k = bit 0 / 1 of k jumped, bits 2 / 3 did not) to q + w1[29:18] = q + 0x6E2
    // (000000ef a0201058), 1562's field.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x10000019, 0x1B880318, 0x00020000, 0xEC000001 }))) {
        state.r[2] = (state.r[2] +% state.e[6]) & 0xFFFF;
        if (state.p[3] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
        return;
    }
    // 1565 (kit 365, ck38): x02 00000002 0002a010 0000e0a6 1c000000 0000480c 70021800 also steps e8 down by
    // one (0x1080 -> 0x107F, 0x900 -> 0x8FF), after the generic handler; its s1 and e2 loads read unwritten
    // cells there (OPEN).  Only that word.
    const w000000020002a010 = full and (wordsEq(bundle, &.{ 0x00000002, 0x0002A010, 0x0000E0A6, 0x1C000000, 0x0000480C, 0x70021800 }));
    // 1566 (kits 365, 411 - 413): x02's w1 / w2 carry x19mac's multiply.  With op w1[13:11] = 4 and w1[17] =
    // 1, e<w1[6:3]> <- low16(s<w2[8:5]> * s<w2[4:1]>), read before the bundle's writes (00000002 0002a010 ..:
    // e2 <- s5 * s3, 0x1CC9 / 0x521 from two seed sets).
    const x02_mul: ?u32 = if (bundle.len == 6 and bundle[0] & 0x1F == 2 and (bundle[1] >> 11) & 7 == 4 and (bundle[1] >> 17) & 1 == 1 and (bundle[1] >> 3) & 0xF != 0) blk: {
        const xs: u32 = (bundle[2] >> 5) & 0xF;
        const ys: u32 = (bundle[2] >> 1) & 0xF;
        const x: i64 = if (xs == 0) 0 else sx24(state.s[xs]);
        const y: i64 = if (ys == 0) 0 else sx24(state.s[ys]);
        break :blk @as(u32, @truncate(@as(u64, @bitCast(x * y)))) & 0xFFFF;
    } else null;
    // 1569 (kits 360, 365, 413, ck37, ck38): its p<w2[16:13]> is (product != 0), not 1: every kit row
    // (nonzero s5 * s3) set 00000002 0002a010 ..'s p7, the route's zero product left it 0 at 000254d3 23000d00 and 2bad8cd2 30580000.
    if (x02_mul) |v| {
        late.set.insert(.x02_mul);
        late.x02_mul = v;
        late.w000000020002a010 = w000000020002a010;
    }
    if (w000000020002a010) {
        late.set.insert(.w000000020002a010);
    }
    // 1567 (kits 411, 412): x19 10000019 082c0010 00000200 64240000 also loads e2 <- Y:[e2] (0x520 from
    // Y:[0x200] with 402's presets, R 0 / 0x100), after the generic handler. Only that word.
    const w10000019_y: ?u32 = if (full and (wordsEq(bundle, &.{ 0x10000019, 0x082C0010, 0x00000200, 0x64240000 }))) (state.getY(state.e[2]) orelse 0) & 0xFFFF else null;
    if (w10000019_y) |v| {
        late.set.insert(.w10000019_y);
        late.v.w10000019_y = v;
    }
    // 1568 (kit 414, ck38): x17 00000017 00028039 61915008 also loads e2 <- Y:[e5] (0x550 from Y:[0x500] with
    // 402's presets, R 0 / 0x100; the route's 0x400 at 42ed6047), after the generic handler.  Only that word.
    const w00000017_y: ?u32 = if (full and (wordsEq(bundle, &.{ 0x00000017, 0x00028039, 0x61915008 }))) (state.getY(state.e[5]) orelse 0) & 0xFFFF else null;
    if (w00000017_y) |v| {
        late.set.insert(.w00000017_y);
        late.v.w00000017_y = v;
    }
    // 1485 (mk329, mk330), 1570 (kits 415, 416): 00000003 00000000 0798e000 1860000c 0002c000 00200120 writes
    // p7 <- (old A12 != 1): 0 for A12 = 1 alone among 0, 2-5, 7, 8, 0x11, 0x101, 0xC00, 0xC01, 0x880, 0x881,
    // 0x7FFF-0x8001, 0xFFFE, 0xFFFF; X:[A12] and R12 do not move it.  Its A fn w2[26:22] = 30 is x - i on
    // x03.agu (1225), so i = 1 (inferred); no other p moves.  Only that word.
    const w00000003_p7: ?u8 = if (full and (wordsEq(bundle, &.{ 0x00000003, 0, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120 })))
        @intFromBool(state.readA(12) & 0xFFFF != 1)
    else
        null;
    if (w00000003_p7) |v| {
        late.set.insert(.w00000003_p7);
        late.v.w00000003_p7 = v;
    }
    // 1572 (kit 417): a run of words words, each measured alone on two seed sets and with 402's presets, p
    // all 0 and all 1.  Their jumps (00200016 04005000 .., 00200016 03005000 .. at p all 1) are OPEN. x19
    // 00007ff9 00540005 05010001 0c560000: e5 <- #h[20:5] (0x3FF), A10 <- A12. 1769 (ck149): and
    // Y:[e<w3[28:25]>] <- s1 (8014206b found 0x12, the first channel's exponent, at Y:0x13C9 = e6; the source
    // is INFERRED: s1 alone held it).
    if (full and (wordsEq(bundle, &.{ 0x00007FF9, 0x00540005, 0x05010001, 0x0C560000 }))) {
        const a12 = state.readA(12);
        try state.putY(gpa, state.e[(bundle[3] >> 25) & 0xF], state.s[1] & 0xFFFF);
        state.e[5] = (bundle[0] >> 5) & 0xFFFF;
        state.setA(10, a12);
        return;
    }
    // 80000015 a96aa882, 050098f5 a80aa800 and 050098f5 a60aa800: e<S[16:13]> (e5) <- e - 1 and p<S[28:25]>
    // (p4, p4, p3) <- (new e > 0, signed 16; only positive counts measured), after the generic handler (0xC2E
    // / 050098f5 a60aa800's s1 <- 0 is generic); 80000015 a96aa882 also loads s1 <- X:[A10] (0x7A0 from 402's X:[0xA00]).
    const x15_step = full and (wordsEq(bundle, &.{ 0x80000015, 0xA96AA882 }) or
        wordsEq(bundle, &.{ 0x050098F5, 0xA80AA800 }) or
        wordsEq(bundle, &.{ 0x050098F5, 0xA60AA800 }));
    const w80000015_x: ?u32 = if (full and (x15_step and bundle[0] == 0x80000015)) (state.getX(state.readA(10)) orelse 0) & M24 else null;
    if (x15_step) {
        late.set.insert(.x15_step);
        late.v.w80000015_x = w80000015_x;
    }
    // x19 00000019 20040004 1ed10521 0a040000: A8 <- A8 + 1 (0x281 / 0x141 / 0x801), where the generic
    // handler wrote 0.
    const w00000019_a8: ?u32 = if (full and (wordsEq(bundle, &.{ 0x00000019, 0x20040004, 0x1ED10521, 0x0A040000 }))) state.readA(8) else null;
    if (w00000019_a8) |v| {
        late.set.insert(.w00000019_a8);
        late.v.w00000019_a8 = v;
    }
    // 12227916 00545500 e61a2830 also writes e5 <- #h[20:5] (0x13C8), after the generic handler (its s1 <-
    // X:[A8] and s5 <- s3 + 3 x17 already has).
    const w12227916 = full and (wordsEq(bundle, &.{ 0x12227916, 0x00545500, 0xE61A2830 }));
    if (w12227916) {
        late.set.insert(.w12227916);
    }
    // x16 0e207ff6 00251230 e2560000: s1 <- Y:[e2] (0x520 from 402's Y:[0x200]), s2 <- 0, e2 <- #h[20:5]
    // (0x3FF); no jump at p all 1.
    if (full and (wordsEq(bundle, &.{ 0x0E207FF6, 0x00251230, 0xE2560000 }))) {
        state.s[1] = sx16To24((state.getY(state.e[2]) orelse 0) & 0xFFFF);
        state.s[2] = 0;
        state.e[2] = (bundle[0] >> 5) & 0xFFFF;
        return;
    }
    // 1500 (mk342 - mk344): x03 00000003 07880000 1dc90000 20200000 0000c838 31a18020 loads Y:[e4] into s7
    // (sign-extended), R4 and A4 (16 bits) and sets p8 (only e4 of e1..e15 addressed it; silicon's program
    // read 0x480 from x17's Y:0x14E4 there).  On p6 it jumps to q + 0x1E2 (mk343); A4 and p8 were seen
    // written then too, s7 and R4 are assumed alike.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 }))) {
        const y = (state.getY(state.e[4]) orelse 0) & 0xFFFF;
        state.s[7] = if (y & 0x8000 != 0) y | 0xFF0000 else y;
        state.r[4] = y;
        state.setA(4, y);
        state.p[8] = 1;
        if (state.p[6] != 0) state.pending_jmp_offset = 0x1E2;
        return;
    }
    // 1501 (mk345): x18 1ca00018 0013e306 80000000 a006002b writes s3 <- s5, s5 <- 0 and A12 <- A12 + 1,
    // whatever p, and never jumps.  A memory access through A12 (its post-increment suggests one) is OPEN:
    // none is modelled.
    if (full and (wordsEq(bundle, &.{ 0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B }))) {
        state.s[3] = state.s[5];
        state.s[5] = 0;
        state.setA(12, (state.readA(12) +% 1) & 0xFFFF);
        return;
    }
    // 1502 (mk346): 5405db10 e00c5a9a writes s3 <- s5 and e4 <- 0x2ED8 (h[20:5], the same from both seed
    // sets), whatever p, and never jumps.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x5405DB10, 0xE00C5A9A }))) {
        state.s[3] = state.s[5];
        state.e[4] = (bundle[0] >> 5) & 0xFFFF;
        return;
    }
    // 1503 (mk349, mk350): 10946890 4016010b writes A4 <- Y:[e4] (e4 read first; only e4 of e1..e15 addressed
    // it) and e4 <- R3 + 0x10B1, whatever p, no jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x10946890, 0x4016010B }))) {
        const y = (state.getY(state.e[4]) orelse 0) & 0xFFFF;
        state.e[4] = (state.r[3] +% 0x10B1) & 0xFFFF;
        state.setA(4, y);
        return;
    }
    // 1504 (mk349, mk350): 8016310b writes e8 and A12 <- Y:[e8] (only e8 addressed it; the shifted seeds'
    // Y:0x900 0xFE1B landed in both), whatever p, no jump.  Only that word.
    if (full and (wordsEq(bundle, &.{0x8016310B}))) {
        const y = (state.getY(state.e[8]) orelse 0) & 0xFFFF;
        state.e[8] = y;
        state.setA(12, y);
        return;
    }
    // 1508 (mk361, mk362): 82cd2ff2 b2d03002 never jumps and writes e6 <- e6 - 1, A5 <- R9 and e7 <- R9 + e15
    // (16 bits; gen.py and shifted seeds).  1516 (mk368): p9 is the counter test on the new e6, signed 16
    // bits > 0 (e6 2 -> 1 and 0x8000 -> 0x7FFF set it; 1 -> 0, 0 -> 0xFFFF and 0xFFFF -> 0xFFFE clear it),
    // whatever p.
    if (full and (wordsEq(bundle, &.{ 0x82CD2FF2, 0xB2D03002 }))) {
        const r9 = state.r[9];
        state.e[7] = (r9 +% state.e[15]) & 0xFFFF;
        state.e[6] = (state.e[6] -% 1) & 0xFFFF;
        state.setA(5, r9);
        state.p[9] = @intFromBool(sx16(state.e[6]) > 0);
        return;
    }
    // 1509 (mk362): 00000010 ba040200 sets p1 from any p and never jumps (p8 set included).  1550 (kit 399,
    // ck29-ck31): p1 <- (e13 != 0): e13 0 clears it, the loop's exit at pass 47.  e13 vs R13 (equal in the
    // kit) is OPEN.
    if (full and (wordsEq(bundle, &.{ 0x00000010, 0xBA040200 }))) {
        state.p[1] = @intFromBool(state.e[13] != 0);
        return;
    }
    // 1512 (mk363): the x15 words of the band tails step an e down and set a p, from p all clear (gen.py and
    // shifted seeds; their s loads are OPEN): 80000015 a36ee900 80000015 a36ee900 p1, e13; c0000015 a56d5100
    // c0000015 a56d5100 p2, e10; c0000015 a36d5100 c0000015 a36d5100 p1, e10.  Both seed sets left a positive
    // count; p is read as count > 0, the counter rule (OPEN at 0 and below).
    if (full) {
        // 1770: they load s2 <- X:[A<{S[2:0], head[31:30]}>], 1766's fields: the first of the mid /
        // side pair (INFERRED: silicon's channels are its sum and difference).
        const t1512 = [_]struct { w: [2]u32, p: u8, e: u8, a: u8 }{
            .{ .w = .{ 0x80000015, 0xA36EE900 }, .p = 1, .e = 13, .a = 2 },
            .{ .w = .{ 0xC0000015, 0xA56D5100 }, .p = 2, .e = 10, .a = 3 },
            .{ .w = .{ 0xC0000015, 0xA36D5100 }, .p = 1, .e = 10, .a = 3 },
        };
        inline for (t1512) |t| if (wordsEq(bundle, &t.w)) {
            state.s[2] = (state.readX(state.readA(t.a)) orelse 0) & M24;
            state.e[t.e] = (state.e[t.e] -% 1) & 0xFFFF;
            state.p[t.p] = @intFromBool(sx16(state.e[t.e]) > 0);
            return;
        };
        // 1766: 40000015 a36a2181 and c0000015 a36a2403, the same count (e4, p1) of the two loops that put
        // the block in time order (x swapped with x + 0x200, then reversed), load s<S[10:7]> <- X:[A<{S[2:0],
        // head[31:30]}>]: s3 / A5 and s8 / A15.  INFERRED from the fields and the order 42400019 08028000 ..
        // reads.
        const l1766 = [_]struct { w: [2]u32, s: u8, a: u8 }{
            .{ .w = .{ 0x40000015, 0xA36A2181 }, .s = 3, .a = 5 },
            .{ .w = .{ 0xC0000015, 0xA36A2403 }, .s = 8, .a = 15 },
        };
        inline for (l1766) |t| if (wordsEq(bundle, &t.w)) {
            state.s[t.s] = (state.readX(state.readA(t.a)) orelse 0) & M24;
            state.e[4] = (state.e[4] -% 1) & 0xFFFF;
            state.p[1] = @intFromBool(sx16(state.e[4]) > 0);
            return;
        };
    }
    // 1507 (mk361): 002001d6 13402040 a1aba700 writes e13 and R13 <- e13 - 1 (16 bits; gen.py and shifted
    // seeds, p all 0) and nothing else the census frame reads. 1548 (kit 397): its sibling 001801d6 00002160
    // a18aeb00 writes R7 <- e12 and keeps e12 (two seed sets).  Both read e<S2[24:21]> and write
    // R<S2[16:13]>.  1553 (kit 403): 002001d6 08002040 a0e2a700 writes R5 <- e7 + 1 (16 bits, 0xFFFF -> 0)
    // and keeps e7.  So S1[27:24] picks the step (0 copy, 3 -1, 8 +1) and S1[28] the e write-back (002001d6
    // 13402040 .. only). Other S1 values, and whether these fields hold beyond these three words, are OPEN.
    const x16_er = full and (wordsEq(bundle, &.{ 0x002001D6, 0x13402040, 0xA1ABA700 }) or
        wordsEq(bundle, &.{ 0x001801D6, 0x00002160, 0xA18AEB00 }) or
        wordsEq(bundle, &.{ 0x002001D6, 0x08002040, 0xA0E2A700 }));
    if (x16_er) {
        const ei: u32 = (bundle[2] >> 21) & 0xF;
        const v: u32 = switch ((bundle[1] >> 24) & 0xF) {
            3 => state.e[ei] -% 1,
            8 => state.e[ei] +% 1,
            else => state.e[ei],
        } & 0xFFFF;
        if ((bundle[1] >> 28) & 1 == 1) state.e[ei] = v;
        state.r[(bundle[2] >> 13) & 0xF] = v;
        return;
    }
    // 1494 (mk336, mk337): 10808017 20000000 417e4611 jumps on p9 (p9 alone of p1..p15) and otherwise writes
    // A1 <- A1 + R8 and nothing else (gen.py and shifted seeds). 1496 (mk338, mk339): taken it jumps to q -
    // 0x207 (relative: q 0x3E00 and 0x3C00 alike), writing nothing kit 337 read. 1594 (kit 453): x16 80000136
    // 82140000 40004080 writes A1 <- A1 + R2 (old R2) and R2 <- 9, nothing else, on two seed sets, p all 0 /
    // 1 and the route; no jump.  Also e1 <- 9 (kit 453's dump has no e1; ck55 e1 0x12A9 at 80000136 82140000
    // ..'s arrival, ck58 9 at 07c00012 22084000's). 1600 (kits 458-460): x19 06600019 08088d00 00028218
    // 62118000 writes s3 <- sx16(Y:[e1]) (planted Y at e1's seed read back; 458 / 459's values were stale Y),
    // R1 <- R2 + 5 and A3 <- A3 - 1, nothing else seen, no jump, p unread.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x06600019, 0x08088D00, 0x00028218, 0x62118000 }))) {
        const y = (state.getY(state.e[1]) orelse 0) & 0xFFFF;
        const r2 = state.r[2];
        state.s[3] = sx16To24(y);
        state.r[1] = (r2 +% 5) & 0xFFFF;
        state.setA(3, (state.readA(3) -% 1) & 0xFFFF);
        return;
    }
    // 1601 (kits 461, 462): x17 b4000017 b802a016 c0026081 writes s8 <- X:[A13] (read before the step), A13
    // <- A13 + 1, e2 <- e2 - 1 and p1 <- (new e2 > 0); e2 1 -> 0 gave p1 = 0, 0x8000 -> 0x7FFF gave 1 (> 0
    // against != 0 is OPEN).  No jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0xB4000017, 0xB802A016, 0xC0026081 }))) {
        const a13 = state.readA(13);
        state.s[8] = (state.getX(a13) orelse 0) & M24;
        state.setA(13, (a13 +% 1) & 0xFFFF);
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
        return;
    }
    // 1602 (kits 463, 464, ck61): x17 094118d7 4002a001 d0106000 writes s8 <- X:[A2] (read before the step),
    // A2 <- A2 - 1 and s2 <- s8 << s3 (1749).  No jump, p unread.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x094118D7, 0x4002A001, 0xD0106000 }))) {
        const a2 = state.readA(2);
        state.s[2] = shift1749(state.s[8], state.s[3]);
        state.s[8] = (state.getX(a2) orelse 0) & M24;
        state.setA(2, (a2 -% 1) & 0xFFFF);
        return;
    }
    // 1603 (kit 465): x17 b54418d7 a002a006 d0005001 writes s4 <- X:[A13] (before the step), A13 <- A13 + 1,
    // s8 <- s8 << s3; 094218d7 4002a001 c8105400 writes s5 <- X:[A2] (before the step), A2 <- A2 - 1, s4 <-
    // s4 << s3 (1749; p all 0 / 1; no jump).  Only those words, like 1601 / 1602.
    if (full and (wordsEq(bundle, &.{ 0xB54418D7, 0xA002A006, 0xD0005001 }))) {
        const a13 = state.readA(13);
        state.s[4] = (state.getX(a13) orelse 0) & M24;
        state.setA(13, (a13 +% 1) & 0xFFFF);
        state.s[8] = shift1749(state.s[8], state.s[3]);
        return;
    }
    if (full and (wordsEq(bundle, &.{ 0x094218D7, 0x4002A001, 0xC8105400 }))) {
        const a2 = state.readA(2);
        state.s[4] = shift1749(state.s[4], state.s[3]);
        state.s[5] = (state.getX(a2) orelse 0) & M24;
        state.setA(2, (a2 -% 1) & 0xFFFF);
        return;
    }
    // 1604 (kit 465): x19 c6600019 080a8d01 00011008 60528000 writes s3 <- X:[A7], A3 <- A5 and R1 <- R2 + 2,
    // nothing else seen, no jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0xC6600019, 0x080A8D01, 0x00011008, 0x60528000 }))) {
        const x7 = (state.getX(state.readA(7)) orelse 0) & M24;
        const a5 = state.readA(5);
        const r2 = state.r[2];
        state.s[3] = x7;
        state.setA(3, a5);
        state.r[1] = (r2 +% 2) & 0xFFFF;
        return;
    }
    // 1607 (kits 465, 466): x19 154118d9 1fc80003 80d80001 c0060000 writes s2 <- s5 << s3 (1749), X:[A12] <-
    // s8 (INFERRED: 30000012 a0060526, 8c200012 a0018541 and 8c200012 a0018521 store the other three) and A12
    // <- A12 + 1 and, on p1 alone (kit 466: only the p1 row jumped), jumps to q + sx11(w1[28:18]), the loop
    // head counting e2 into p1 (1601).  The taken path's writes are read off the fall-through rows.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x154118D9, 0x1FC80003, 0x80D80001, 0xC0060000 }))) {
        const take = state.p[1] != 0;
        state.putX(gpa, state.readA(12), state.s[8] & M24) catch return RunError.OutOfMemory;
        state.s[2] = shift1749(state.s[5], state.s[3]);
        state.setA(12, (state.readA(12) +% 1) & 0xFFFF);
        if (take) {
            const f: u32 = (bundle[1] >> 18) & 0x7FF;
            state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
        }
        return;
    }
    // 1608 (kit 467, ck65): x04 88f00004 00000500 01560000 0808000a 00182810 03404000 writes s2 <- X:[A12],
    // R1 <- Y:[e1], A11 <- A10 and e1 <- e1 + 2, operands read first; e3 is left (x17's generic put e1 + 2 in
    // e3 and Y:[e1] in e1 / s2).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x88F00004, 0x00000500, 0x01560000, 0x0808000A, 0x00182810, 0x03404000 }))) {
        const e1 = state.e[1];
        const x12 = (state.getX(state.readA(12)) orelse 0) & M24;
        const y1 = (state.getY(e1) orelse 0) & 0xFFFF;
        const a10 = state.readA(10);
        state.s[2] = x12;
        state.r[1] = y1;
        state.setA(11, a10);
        state.e[1] = (e1 +% 2) & 0xFFFF;
        return;
    }
    // 1610 (kit 467): 00000019 a000e810 .. to 80e00019 30043004 .., each only that word, operands read first;
    // both seed frames, p all 0 / 1, no jump, no p written.  "y8(e)" is Y:[e] << 8 at 24 bits (1606) and
    // "mul(a, b)" the low 24 bits of 2ab (the seeds' products fit; signed operands, and which bits a wide
    // product keeps, are OPEN).  e1 and stores are unseen by the kit.
    if (full) {
        try copyLoop1676(gpa, state, bundle);
        if (wordsEq(bundle, &.{ 0x02E00016, 0x02145560, 0xEE2DAC65 })) return;
    }
    if (full) if (aacLoops(gpa, state, bundle) catch return RunError.OutOfMemory) return;
    if (full) if (try aac1631(gpa, state, bundle)) return;
    if (full) if (try aac1643(gpa, state, bundle)) return;
    if (full and (wordsEq(bundle, &.{ 0x80000136, 0x82140000, 0x40004080 }))) {
        state.setA(1, (state.readA(1) +% state.r[2]) & 0xFFFF);
        state.r[2] = 9;
        state.e[1] = 9;
        return;
    }
    if (full and (wordsEq(bundle, &.{ 0x10808017, 0x20000000, 0x417E4611 }))) {
        if (state.p[9] != 0) {
            state.pending_jmp_offset = -0x207;
            return;
        }
        state.setA(1, (state.readA(1) +% state.r[8]) & 0xFFFF);
        return;
    }
    // 1495 (mk336, mk337): 00000017 96330060 41794408 jumps on !p4 (p4 alone) and otherwise writes e3 and s3
    // <- e3 + R4, nothing else.  1497 (mk338, mk339): taken it jumps to q - 0x21B (relative), writing nothing
    // kit 337 read.
    if (full and (wordsEq(bundle, &.{ 0x00000017, 0x96330060, 0x41794408 }))) {
        if (state.p[4] == 0) {
            state.pending_jmp_offset = -0x21B;
            return;
        }
        const v = (state.e[3] +% state.r[4]) & 0xFFFFFF;
        state.e[3] = v & 0xFFFF;
        state.s[3] = v;
        return;
    }
    // 1400, 1681 (mk179, kit 557): x03 00000003 06000000 10000000 28200000 00000000 00224000 also jumps to q
    // + 0x180 after two slots when p<w5[17:14]> = p9 is clear, as x03CondJump's rows do; no other p enters.
    // Its load runs as before.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000 }))) {
        if (state.p[9] == 0) state.pending_jmp_offset = 0x180;
    }
    // 1401, 1682 (mk180, kit 557): 00e02ff8 48010004 41900001 00000200 writes s7 <- e5 and A8 <- 0x17F
    // (head[13:5]), every other s / e / R / A / p kept, and jumps to q + 0x32 after two slots when p4 is set;
    // no other p enters.
    if (full and (wordsEq(bundle, &.{ 0x00E02FF8, 0x48010004, 0x41900001, 0x00000200 }))) {
        state.s[7] = state.e[5];
        state.setA(8, (bundle[0] >> 5) & 0x1FF);
        if (state.p[4] != 0) state.pending_jmp_offset = 0x32;
        return;
    }
    // 1402, 1679 (mk181, mk182, kits 553, 554): x03 00000003 00300120 78012000 9a000000 00004831 30324000
    // writes s6 <- Y:[e3] sign-extended, e3 <- e4 - 1, e4 <- e3 + 1 (all read first) and p9 <- 1, no jump,
    // whatever p5, p7, p11, p15 hold.  Entered with p9 set it only completes through 1e000019 500d0603 ..
    // (1411).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 }))) {
        const e3: u32 = state.e[3];
        const e4: u32 = state.e[4];
        state.w990281e3_bump = if (state.p[9] != 0) 2 else 1;
        state.s[6] = sx16To24(state.getY(e3) orelse 0);
        state.e[3] = (e4 -% 1) & 0xFFFF;
        state.e[4] = (e3 +% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[3]) > 0); // 1747
        return;
    }
    // 1403 (mk183): x03 190281e3 00180118 18012000 21800000 00004832 30324000, 1402's sibling: s5 <- s6, s6
    // <- Y:[e4] sign-extended (1679, kit 554), e3 <- e4 + 1, e4 <- e3 - 1 (all read first), p9 <- 1, no jump,
    // with p all clear, all set and the program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 }))) {
        const e3: u32 = state.e[3];
        const e4: u32 = state.e[4];
        state.s[5] = state.s[6];
        state.s[6] = sx16To24(state.getY(e4) orelse 0);
        state.e[3] = (e4 +% 1) & 0xFFFF;
        state.e[4] = (e3 -% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0); // 1747
        return;
    }
    // 1411 (mk192, mk193): after 00000003 00300120 .. entered with p9 set, 990281e3 a0000119 ..'s loop only
    // completes on silicon when 1e000019 500d0603 ..'s bundle follows (990281e3 a0000119 .. then nops never
    // reaches the readout).
    if (state.w990281e3_needs_1e000019) {
        state.w990281e3_needs_1e000019 = false;
        if (!wordsEq(bundle, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 })) return RunError.UnknownForm;
    }
    // 1413 (mk196): 9c000016 00850003 feb50007 (00e02ff8 48010004 ..'s second delay bundle) stores Y:[e5] <-
    // s7 and writes e8 <- s15, nothing else in the watched Y written.  1732 (kit 587): A7 <- s15 too.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x9C000016, 0x00850003, 0xFEB50007 }))) {
        state.putY(gpa, state.e[5], state.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
        state.e[8] = state.s[15] & 0xFFFF;
        state.setA(7, state.e[8]);
        return;
    }
    // 1414 (mk197), 1429 (mk217): a2000010 be07636d (x17 read bcc #0xe, #0x16d) does e11 <- e11 - 1, e13 <-
    // e15 + R1 and p1 <- (new e11 > 0), no jump: e11 2 left p1 1, e11 1 and 0 cleared it.  Signed new e11 > 0
    // against old e11 > 1 is OPEN (they part only at 0x8000). Only that word.
    if (full and (wordsEq(bundle, &.{ 0xA2000010, 0xBE07636D }))) {
        state.e[11] = (state.e[11] -% 1) & 0xFFFF;
        state.e[13] = (state.e[15] +% state.r[1]) & 0xFFFF;
        const e11: i16 = @bitCast(@as(u16, @intCast(state.e[11])));
        state.p[1] = @intFromBool(e11 > 0);
        return;
    }
    // 1416 (mk199, mk200): 70848017 43000140 41fb4644 writes R2 <- -e10 and A9 <- old R2 + A7 (R2 0x3002 /
    // 0x1234 / 0 at e10 0x10A0, A7 0x270; 05380179 00000180 .. negates e7 the same way), and on p2 alone
    // jumps to q - 0x13 after its two slots (ladder: s9 0xB, s3 / s4 set); the other p fall through.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x70848017, 0x43000140, 0x41FB4644 }))) {
        state.setA(9, (state.r[2] +% state.readA(7)) & 0xFFFF);
        state.r[2] = (0 -% state.e[10]) & 0xFFFF;
        if (state.p[2] != 0) state.pending_jmp_offset = -0x13;
        return;
    }
    // 1415 (mk198): x03 078001c3 00000050 01464000 56100001 00004006 80302410 writes R2 <- s1, e10 <- s1, A3
    // <- A1 and p2 <- 1, no jump, with p all clear and the program's (either p6 / p7 order).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x078001C3, 0x00000050, 0x01464000, 0x56100001, 0x00004006, 0x80302410 }))) {
        const s1 = state.s[1];
        // 1741: the exponent goes to Y:[e10] first.  INFERRED: silicon's Y holds one for each
        // coefficient after packet 3, and this is the only word with both registers live.
        try state.putY(gpa, state.e[10], state.s[2] & 0xFFFF);
        // 1742: the table index is |s1|, as 000001c2 00000038 ..'s (kit 597).
        state.r[2] = @abs(sx24(s1)) & 0xFFFF;
        state.e[10] = state.r[2];
        state.setA(3, state.readA(1));
        // 1732 (kit 587): e12 counts down, p2 <- the new e12 > 0 signed.
        state.e[12] = (state.e[12] -% 1) & 0xFFFF;
        state.p[2] = @intFromBool(sx16(state.e[12]) > 0);
        return;
    }
    // 1408 (mk187): 0c054e17 18069200 80540300 writes A6 <- A12, e3 <- #head[20:5] (0x2A70), e4 <- e4 - 1 and
    // p9 <- 1, with p all clear and the program's.  No ladder was run, so it is taken not to jump (the
    // program falls into 00000003 00300120 ..).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x0C054E17, 0x18069200, 0x80540300 }))) {
        state.setA(6, state.readA(12));
        state.e[3] = (bundle[0] >> 5) & 0xFFFF;
        state.e[4] = (state.e[4] -% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0); // 1747
        return;
    }
    // 1409 (mk187, mk189): 0000f800 01800018 ..'s seven syllables write s7 <- 0x1F and e3 <- Y:[e3] (0x4321 /
    // 0x5555 from known Y; 0 in kit 187) and jump to q + 0x60 (ladder: two delay bundles run), nothing else
    // moving, with the program's p.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C }))) {
        state.s[7] = 0x1F;
        state.e[3] = (state.getY(state.e[3]) orelse 0) & 0xFFFF;
        if (state.p[4] != 0) state.pending_jmp_offset = 0x60; // kit 596
        return;
    }
    // 1404 (mk184, mk185): x03 990281e3 a0000119 180d2000 1a000006 00004832 303e4000 runs steps of s5 <- s6,
    // s6 <- Y:[e3], e3 += 1, e4 -= 1, A6 += 1 (old values read): one step then p9 <- 1 when p9 is clear;
    // max(e4, 1) + 1 steps then p9 <- 0 when p9 is set (e4 0 gave 2, 2 gave 3, 0x1040 / 0x1234 gave e4 + 1).
    // The Y words are sign-extended (1679, kit 554).  Measured with e4 >= 0: a negative e4 is refused.
    if (full and (wordsEq(bundle, &.{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 }))) {
        // 1411 (mk188, mk192, mk193): after 00000003 00300120 .. / 190281e3 00180118 .. the loop runs max(E,
        // 1) steps, E the count 00000003 00300120 .. stepped, and one more if 00000003 00300120 .. saw p9
        // set.
        const bump = state.w990281e3_bump;
        state.w990281e3_bump = 0;
        if (bump == 2) state.w990281e3_needs_1e000019 = true;
        const e4 = sx16(state.e[4]);
        const n: u32 = if (bump != 0) @as(u32, @intCast(@max(e4 + 2, 1))) + bump - 1 else if (state.p[9] == 0) 1 else blk: {
            if (e4 < 0) return RunError.UnknownForm;
            break :blk @as(u32, @intCast(@max(e4, 1))) + 1;
        };
        var s5: u32 = state.s[5];
        var s6: u32 = state.s[6];
        var e3: u32 = state.e[3];
        // 1742: each step stores X:[A6++] <- s5, 1e000019 500d0603 .. one more and 4036300a the last: the
        // 1024 coefficients.  INFERRED (the kits show registers only): 84200019 08028838 .. and 1c200016
        // 00e55000 .. read them there.
        for (0..n) |i| {
            state.putX(gpa, (state.readA(6) +% @as(u32, @intCast(i))) & 0xFFFF, s5) catch return RunError.OutOfMemory;
            s5 = s6;
            s6 = sx16To24(state.getY(e3) orelse 0);
            e3 = (e3 +% 1) & 0xFFFF;
        }
        state.s[5] = s5;
        state.s[6] = s6;
        state.e[3] = e3;
        state.e[4] = (state.e[4] -% n) & 0xFFFF;
        state.setA(6, (state.readA(6) +% n) & 0xFFFF);
        // 1747 (kit 591): 0c054e17 18069200 .., 00000003 00300120 .., 190281e3 00180118 .. and this step set
        // p9 on the stepped count > 0.
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0);
        return;
    }
    // 1405 (mk184): 1e000019 500d0603 00cc0000 00030030 does A6 <- A6 + 1, nothing else moving, with p all
    // clear and the program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 }))) {
        state.putX(gpa, state.readA(6), state.s[5]) catch return RunError.OutOfMemory; // 1742
        state.setA(6, (state.readA(6) +% 1) & 0xFFFF);
        return;
    }
    // 1406 (mk184, program reads): 86000019 00061214 09e42000 21d38000 writes e4 <- R3 + 0x13C8 (R3 0x3003
    // gave 0x43CB in the kit; R3 0 gave 0x13C8 in the program), nothing else moving, with p all clear and the
    // program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 }))) {
        state.e[4] = (state.r[3] +% 0x13C8) & 0xFFFF;
        return;
    }
    // 1433 (mk220, mk222, mk223): 84a00013 23ac6102 writes R1 <- e13 + R3 (e13 0x11F, R3 0x30: 0x14F; e5, the
    // old R1 and p do not enter).  R3 is the band index there (00000019 00040000 ..). Only that word.  1520
    // (mk373): it also writes A5 <- A1 (gen.py 0x210, shifted 0x108).
    if (full and (wordsEq(bundle, &.{ 0x84A00013, 0x23AC6102 }))) {
        state.r[1] = (state.e[13] +% state.r[3]) & 0xFFFF;
        state.setA(5, state.readA(1));
        return;
    }
    // 1434 (mk222, mk223): x00 00000d40 001c0140 28010018 80800183 40000231 4f800018 00707062 writes e1 <- e8
    // - 1, e8 <- e1 + 1 (both old), A8 <- A12 and p4 <- (new e1 > 0), and on p4 alone (before its write)
    // jumps to q + {w2[0], w1[31:18]} = q + 7 after two slots. s7 (0x10AA with the seeds, 0 with e zero) is
    // OPEN and not modelled.  Only that word. 1453: the kits' 0x2C0 was A12's seed; the program run gave
    // 0x480 = A12 at 1c007ff6 10870606 ... 1463 (kits 222, 237, 267; mk283: R12 1 and 5 both gave 1): it also
    // writes R12 <- 1, which 80980dac's pcond (R12 == 0) reads.
    if (full and (wordsEq(bundle, &.{ 0x00000D40, 0x001C0140, 0x28010018, 0x80800183, 0x40000231, 0x4F800018, 0x00707062 }))) {
        if (state.p[4] != 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm; // a jump in a slot: unmeasured
            const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        const e1 = state.e[1];
        state.e[1] = (state.e[8] -% 1) & 0xFFFF;
        state.e[8] = (e1 +% 1) & 0xFFFF;
        state.setA(8, state.readA(12));
        state.r[12] = 1;
        const ne1: i16 = @bitCast(@as(u16, @intCast(state.e[1])));
        state.p[4] = @intFromBool(ne1 > 0);
        return;
    }
    // 1437 (mk224): x03 1c833543 00000140 18008000 c0800000 00004838 30310000 writes e1 <- e1 - 1, e8 <- e8 +
    // 1 and p4 <- (new e1 > 0), and on the old p4 jumps to q + {w2[0], w1[31:18]} = q + 0 after two slots: a
    // loop on itself (prog's p: e1 0x1010 -> 0xFFFF, e8 + 0x1011, its two slot markers 0x1011 each).  s6 / s7
    // there are OPEN.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1C833543, 0x00000140, 0x18008000, 0xC0800000, 0x00004838, 0x30310000 }))) {
        if (state.p[4] != 0) {
            const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        state.e[1] = (state.e[1] -% 1) & 0xFFFF;
        state.e[8] = (state.e[8] +% 1) & 0xFFFF;
        const ne1: i16 = @bitCast(@as(u16, @intCast(state.e[1])));
        state.p[4] = @intFromBool(ne1 > 0);
        return;
    }
    // 1438 (mk212, mk219), 1442 (mk227): 40054e0f a25e0961 writes R1 <- 0x2A70 (frame and program alike) and
    // e12 <- e12 + 1 (0x123 -> 0x124; kit 219's 00000017 00028039 .. was that too). Only that word.
    if (full and (wordsEq(bundle, &.{ 0x40054E0F, 0xA25E0961 }))) {
        state.r[1] = 0x2A70;
        state.e[12] = (state.e[12] +% 1) & 0xFFFF;
        return;
    }
    // 1443 (mk220, mk226, mk227): 18176ef0 41860000 writes e7 <- Y[e7] and e12 <- R11 - 1 (R11 0: 0xFFFF; R11
    // 0xB0: 0xAF), no jump: e12 is the band's last line.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x18176EF0, 0x41860000 }))) {
        state.e[7] = state.getY(state.e[7]) orelse return RunError.UnknownForm;
        state.e[12] = (state.r[11] -% 1) & 0xFFFF;
        return;
    }
    // 1430 (mk220), 1444 (mk227, mk231): 00200014 b2e40f02 (x17 read a yagu) writes e7 <- e7 + 1, R2 <- old
    // e7 + 1 and s1 <- 0 (the kits' R2 carried their marker's + 1: kit 231's marker-free pass gave R2 4 from
    // Y 3, as silicon): Y:0x2869 holds band width - 1, and this makes e7 and R2 the width.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00200014, 0xB2E40F02 }))) {
        const e7 = state.e[7];
        state.e[7] = (e7 +% 1) & 0xFFFF;
        state.r[2] = (e7 +% 1) & 0xFFFF;
        state.s[1] = 0;
        return;
    }
    // 1449 (mk237 - mk239): a run of words, whole.  x03 00000003 00340108 78008000 14800000 00004834
    // 30310000 jumps to 1c833543 00000140 .. on p4; 00000d40 001c0140 .. (its first slot) and 1c833543
    // 00000140 .. (its second) jump there too, and 1c833543 00000140 .. loops on itself over d4054e10
    // e01c63b0 (e1 <- #0x2A70) and 0xB23 (e3 <- Y[e1]; the kits' s11 was their own planting value, kit 240).
    // Laid out as in the program the block ends after e9 + 1 rounds with e8 = e2 + e9 + 3 (e9 0x3FD: 0x2E70;
    // 5: 0x2A78), e1 0x2A70, e3 Y[e2], A8 A12 and p4 0; it stores nothing (kit 238) and leaves s6 = the
    // signed minimum of Y[e2 .. e8 - 1] (16-bit lines, 24-bit result: pow2 1, ramp 0x10, -1 .. -10: -8) and
    // s7 = Y[e8 - 1]; silicon's program run gave s6 = s7 = e3 = 0x1F, e8 0x2E70 at 1c007ff6 10870606 ...  How
    // the rounds count past d4054e10 e01c63b0's e1 write is OPEN, so the block is modelled by its end state;
    // with p4 clear it never ended (refused).  00000003 00340108 .. alone (1431, 1432, kits 218 .. 222): e1
    // <- e2 + 1, e8 <- e9 - 1, p4 <- (new e8 > 0), jump 13 on p4.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x00340108, 0x78008000, 0x14800000, 0x00004834, 0x30310000 }))) {
        if (state.p[4] == 0) return RunError.UnknownForm;
        const base = state.e[2];
        const end = (base +% state.e[9] +% 3) & 0xFFFF;
        var min: i32 = std.math.maxInt(i32);
        var a = base;
        while (a != end) : (a = (a +% 1) & 0xFFFF) {
            const v: i16 = @bitCast(@as(u16, @intCast(state.getY(a) orelse return RunError.UnknownForm)));
            min = @min(min, v);
        }
        state.s[6] = @as(u32, @bitCast(min)) & 0xFFFFFF;
        const last: i16 = @bitCast(@as(u16, @intCast(state.getY((end -% 1) & 0xFFFF) orelse return RunError.UnknownForm)));
        state.s[7] = @as(u32, @bitCast(@as(i32, last))) & 0xFFFFFF;
        state.e[3] = state.getY(base) orelse return RunError.UnknownForm;
        state.e[1] = 0x2A70;
        state.e[8] = end;
        state.setA(8, state.readA(12));
        state.r[12] = 1;
        state.p[4] = 0;
        state.pending_jmp_offset = 0xB24 - 0xB0E;
        state.jump_no_slot = true;
        return;
    }
    // 1469 (mk275, mk279, mk284 - mk292): 005001c3 00480008 18006000 08000000 00000000 0020c010 writes e1 <-
    // Y[e1] (0, 1, 0xFFFF loaded alike) and p3 <- 1, and on p3 (before its write) jumps to q + 0x12 ({w2[0],
    // w1[31:18]}, 1434's field; 004c0008 gave + 0x13) after two slots.  With p3 clear it falls into 5005dac6
    // .. 0d0999cb (the program's path).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010 }))) {
        if (state.p[3] != 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm;
            state.pending_jmp_offset = 0x12;
        }
        state.e[1] = (state.getY(state.e[1]) orelse 0) & 0xFFFF;
        state.p[3] = 1;
        return;
    }
    // 1470 (mk294, mk295): 42e40227 writes e1 <- e1 + 1 and R11 <- the new e1 (e1 5, R11 0x20: 6, 6), nothing
    // else.  Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x42E40227)) {
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.r[11] = state.e[1];
        return;
    }
    // 1471 (mk294 - mk299): 18c5daf7 c00e0000 8360040a writes e4 <- 0x2ED7 (its [20:5]; MARK 0x2ED0 gave
    // 0x2ED0), s6 <- R11 and A12 <- R11 (R11 5: 5, 5; R6, R7, R10, R12, s8, e1 and Y[0x2ED6] do not enter).
    // Only that word.
    if (full and (wordsEq(bundle, &.{ 0x18C5DAF7, 0xC00E0000, 0x8360040A }))) {
        state.e[4] = 0x2ED7;
        state.s[6] = state.r[11];
        state.setA(12, state.r[11]);
        return;
    }
    // 1473 (mk294 - mk299, mk303): 00c5d899 02142000 25010016 09c63001 stores Y[e4] <- the old s6 (s6 7: 7;
    // after 18c5daf7 c00e0000 .., R11), then writes e1 <- 0x2EC4, s6 <- the old e1 and p4 <- (A12 > R6) (A12
    // 0, 1: 0; 2, 5, 0x2C0: 1 at R6 1; 1773, kit 603: A12 0x2C0 against R6 0x3006, 0x160 against 0x1166: 0;
    // e1, e4, X / Y[A12] do not enter).  Either with bit 15 set is unmeasured (signed or not): refused.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 }))) {
        const a12 = state.readA(12);
        if ((a12 | state.r[6]) & 0x8000 != 0) return RunError.UnknownForm;
        state.putY(gpa, state.e[4], state.s[6] & 0xFFFF) catch return RunError.OutOfMemory;
        state.s[6] = state.e[1];
        state.e[1] = 0x2EC4;
        state.p[4] = @intFromBool(a12 > state.r[6]);
        return;
    }
    // 1472 (mk294 - mk296, mk300): 1c000015 26c383a0 stores Y[e1] <- s6 (e1 0x2EC4, s6 7: 7; the pass count
    // 005001c3 00480008 .. reloads) and writes p3 <- !p4 (p4 set: 0; p3, p4 clear: 1). Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1C000015, 0x26C383A0 }))) {
        state.putY(gpa, state.e[1], state.s[6] & 0xFFFF) catch return RunError.OutOfMemory;
        state.p[3] = @intFromBool(state.p[4] == 0);
        return;
    }
    // 1477 (every kit's out_a readout, kits 158 - 309): k << 28 | 01500017 40000000 400000c0
    // copies R6 <- A<head[31:28]> (A_k's seeds 0x200 + 0x10 k read back through s10 <- R6 for
    // k = 1 .. 15).  k = 0 is unmeasured.
    if (bundle.len == 3 and bundle[0] & 0x0FFFFFFF == 0x01500017 and bundle[0] >> 28 != 0 and bundle[1] == 0x40000000 and bundle[2] == 0x400000C0) {
        state.r[6] = state.readA(bundle[0] >> 28) & 0xFFFF;
        return;
    }
    // 1474 (mk305 - mk307): 618000eb jumps + 7 (two delay bundles) when p8 is clear (p all clear and p8 alone
    // clear of the program's p: taken; p8 alone set: not) and writes nothing.  Which field names p8 is OPEN.
    // Only that word. 1475 (mk305, mk306, mk308): 6040d9eb, the same form with [31:21] 0x302, jumps + 0x6CF
    // on p8 clear too ([20:5]; only_p8 ran on, every other one-p file left the frame).
    if (full and (bundle.len == 1 and (bundle[0] == 0x618000EB or bundle[0] == 0x6040D9EB))) {
        if (state.p[8] == 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm;
            state.pending_jmp_offset = @intCast((bundle[0] >> 5) & 0xFFFF);
        }
        return;
    }
    // 1465 (mk276): 0d0999cb writes p3 <- p3 & p8 (p8 clear: p3 1 -> 0; p8 set: no change) and nothing else.
    // Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x0D0999CB)) {
        state.p[3] &= state.p[8];
        return;
    }
    // 1464 (mk272, mk274, mk292, mk293): 9c05d895 660003c0 writes e1 <- 0x2EC4 and p3 <- !p8 (p3 + p8 alone:
    // 0; the program's p without p3: 0; p3 with p6 / p10 / p12 .. p14: 1). Only that word.
    if (full and (bundle.len == 2 and bundle[0] == 0x9C05D895 and bundle[1] == 0x660003C0)) {
        state.e[1] = 0x2EC4;
        state.p[3] = @intFromBool(state.p[8] == 0);
        return;
    }
    // 1462 (mk271): 300000f6 17065380 6e002034 reads no p and writes s6 <- e8 - R6 (R6 sign-extended: 0x1080
    // - 0 = 0x1080, 9 - -0x1C = 0x25) and s7 <- 0.  1746: read as 1d0330e3 00000018 ..'s shift of the last
    // line, s7 >> s6, which is 0 in those frames.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x300000F6, 0x17065380, 0x6E002034 }))) {
        state.s[7] = shiftRound(state.s[7], sx24(state.s[6]));
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[8]) - sx16(state.r[6]))))) & M24;
        return;
    }
    // 1460 (mk269, mk270): 00c00019 66041006 02d80000 06543000 reads no p and stores the incoming s6 at
    // X[A12] (old A12: 00000122 00000108 .. after it read the old s6 0x55 back at 0x480), then writes s6 <-
    // e3 + R6 (R6 sign-extended: 0x1F + -0x1C = 3) and A12 <- A8.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00C00019, 0x66041006, 0x02D80000, 0x06543000 }))) {
        state.putX(gpa, state.readA(12), state.s[6] & M24) catch return RunError.OutOfMemory;
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[3]) + sx16(state.r[6]))))) & M24;
        state.setA(12, state.readA(8));
        return;
    }
    // 1461 (mk269, mk270): 00e00018 08428004 0002ac00 02040000 reads no p and writes e1 <- e1 + 1, A8 <- A8 +
    // 1 and s7 <- X[A12] (planted 0x1111 at A12 0x480, 0x3333 at 0x700; after 00c00019 66041006 .. the new
    // A12).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00E00018, 0x08428004, 0x0002AC00, 0x02040000 }))) {
        const x = state.getX(state.readA(12)) orelse return RunError.UnknownForm;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.setA(8, (state.readA(8) +% 1) & 0xFFFF);
        state.s[7] = x & M24;
        return;
    }
    // 1457 (mk258 - mk260), 1746 (kit 597): 1d0330e3 00000018 b0008000 8a800000 00004002 00310010 writes e3
    // <- Y[e1], s6 <- s7 >> s6 (arithmetic, rounded to nearest), e5 <- e5 - 1 and p4 <- (old e5 != 0).  With
    // p4 set and e5 not 0 it jumps to itself after the next two bundles (1459, kit 268: they run e5 + 1
    // times), so each round shifts its own line by its own exponent.  A shift below 0 passes s7 (1458, one
    // reading).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010 }))) {
        state.e[3] = state.getY(state.e[1]) orelse return RunError.UnknownForm;
        state.s[6] = shiftRound(state.s[7], sx24(state.s[6]));
        const more = state.e[5] != 0;
        if (state.p[4] != 0 and more) state.pending_jmp_offset = 0;
        state.p[4] = @intFromBool(more);
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        return;
    }
    // 1456 (mk258, the 00000122 00000108 .. fingerprint): 1c007ff6 10870606 4c000140 reads no p and writes s6
    // <- -s6 (0x623 -> 0xFFF9DD, 0x1F -> 0xFFFFE1), A12 <- A8 (seed 0x280; 0x480 in the program run) and e8
    // <- 0x3FF.  No jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1C007FF6, 0x10870606, 0x4C000140 }))) {
        state.s[6] = (0 -% state.s[6]) & M24;
        state.setA(12, state.readA(8));
        state.e[8] = 0x3FF;
        return;
    }
    // 1455 (mk256, mk257): 10c00137 9006a800 8c080839 reads no p and writes e5 <- e8 - 1 (old e8: 0x1080 ->
    // 0x107F, 0x2800 -> 0x27FF), e8 <- 9, A8 <- A8 + 1, s6 <- e3 + R6 (0x1030 + 0x46 = 07600012 26080020; R6
    // sign-extended, kits 261 / 262: 0x1F + -0x1C = 3) and p4 <- 1 (set from clear; a condition true on every
    // input is not ruled out).  No jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x10C00137, 0x9006A800, 0x8C080839 }))) {
        state.e[5] = (state.e[8] -% 1) & 0xFFFF;
        state.e[8] = 9;
        state.setA(8, (state.readA(8) +% 1) & 0xFFFF);
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[3]) + sx16(state.r[6]))))) & M24;
        state.p[4] = 1;
        return;
    }
    // 1454 (mk251 - mk255): 00000122 00000108 40000000 08300000 18182838 80004a0c reads no p and writes e1 <-
    // e1 + 1 (0x1010 -> 0x1011, 0x2A70 -> 0x2A71), R6 <- s6 + 3 (0x623 -> 0x626, 0x1F -> 0x22) and s7 <-
    // X[A12] (planted 0x2208 at A12 0x2C0 and 0x50C; A's, s, e and Y moves else kept it).  No jump.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C }))) {
        const x = state.getX(state.readA(12)) orelse return RunError.UnknownForm;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.r[6] = (state.s[6] +% 3) & 0xFFFF;
        state.s[7] = x & M24;
        return;
    }
    // 1424 (mk215, mk216): 00000019 00040000 ae010ee3 15201980 writes R3 <- R3 + 1 (R3 5 -> 6 under its
    // marker) and p5 <- 1, no jump.  Only that word. 1447 (mk234, mk235): it also writes e14 <- e14 - 1 (0x55
    // -> 0x54; 3 -> 2 in sequence). 1450 (mk249, mk250): and stores s3 at Y[e10] (alone: e10 0x2A73, s3 0x55;
    // after 0x1770: 0x1F at 0x2A70), the band's line 0.
    if (full and (wordsEq(bundle, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 }))) {
        state.putY(gpa, state.e[10], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        state.r[3] = (state.r[3] +% 1) & 0xFFFF;
        state.e[14] = (state.e[14] -% 1) & 0xFFFF;
        state.p[5] = 1;
        return;
    }
    // 1425 (mk215, mk216), 1436 (mk224): 1142a817 b20ce19c 40002c00 writes A5 <- A1 (seeds 0x210 and 0x300),
    // e12 <- e12 + 1 (0x123 -> 0x124, R 0) and p5 <- 1, no jump.  Only that word. 1448 (mk233, mk235): on p5
    // (00000019 00040000 .. sets it) e12 <- e12 + e14 + 1 (sequence: 0 + 2 + 1 = 3; e14 0x10E0: 0x10E1) and
    // e14 <- 0xFFFF; on p5 clear e12 + 1 and e14 <- e14 - 1 (0x55 -> 0x54).  p5 as the selector and the p5
    // e14 write are OPEN (one reading each). 1451 (mk247 - mk249): on p5 the e12 step is a repeat: the two
    // bundles after it run e14 + 1 times (e14 2: 3, 5: 6; e12 no part of it; p5 alone arms it), e12 + 1
    // before each round.  In the program those are 840c3592 a0128510 (e10 <- e12 + R1, A1 + 1) and 40c00748
    // (Y[e10] <- s3), so the rounds store s3 at R1 + e12 + 1 .. R1 + e12 + e14 + 1, the band's lines 1 ..
    // width - 1 (0x2A71 .. 0x2A73 for e14 2; width 6 reached 0x2A75).  Modelled as that body only: all rounds
    // but the last run here, the last through the next two bundles. 1519 (packet 0's route, whole-state
    // readouts): A5 is A1 as the repeat leaves it, so the band ends with A5 = A1 - 1 after 840c3592 a0128510
    // (silicon 0x880 / 0x87F, 0xC80 / 0xC7F), not A1 as it entered.
    if (full and (wordsEq(bundle, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 }))) {
        state.setA(5, state.readA(1));
        // 1523 (mk374): each pass steps e14 - 1 and sets p5 <- (new e14 > 0, signed 16 bits); a
        // pass repeats when p5 was set as it began, so the count lags one pass (e14 0 with p5: 2
        // passes, e14 k > 0: k + 1; p5 clear: 1).  All passes but the last run here.
        var passes: u32 = 1;
        var e14: u32 = state.e[14];
        var go = state.p[5] != 0;
        while (true) {
            e14 = (e14 -% 1) & 0xFFFF;
            if (!go) break;
            go = sx16(e14) > 0;
            passes += 1;
        }
        if (passes > 1) {
            var n = passes;
            while (n > 1) : (n -= 1) {
                state.e[12] = (state.e[12] +% 1) & 0xFFFF;
                state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
                state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
                state.putY(gpa, state.e[10], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
            }
            state.setA(5, state.readA(1));
        }
        state.e[12] = (state.e[12] +% 1) & 0xFFFF;
        state.e[14] = e14;
        state.p[5] = @intFromBool(sx16(e14) > 0);
        return;
    }
    // 1426 (mk215, mk216): 40c00748: nothing visible in the 69 slots, no jump. 1452 (mk244, mk245): it stores
    // s3 at Y[e10] (alone: e10 0x2A73, s3 0x55 -> 0x55).
    if (full and (bundle.len == 1 and bundle[0] == 0x40C00748)) {
        state.putY(gpa, state.e[10], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        return;
    }
    // 1427 (mk216), 1445 (mk232): 000001c0 ccf00318 .. ctl 1 (000001c0 .. 20000001 02000060 00200008
    // 00000000) writes p2 <- 0 (p prog and all 0) and R1 <- e3 (kit 216's "+ 1" was the R1 marker in its
    // slot), with its relative jump to q + sx15({w2[0], w1[31:18]}).  The program's w1 0xCCF00318 also does
    // e3 <- e3 + R2 first (R2 0x20: 0x480 -> 0x4A0, R1 0x4A0; R 0: no step; e7 4 / 9 alike), which f15-edited
    // copies (w1 0x000C0318, 0x00280318) did not: which of w1[31:18] carries it is OPEN.  s6 / s12 kept.
    // Only that x00's w0, w3 .. w6.
    if (full and (bundle.len == 7 and bundle[0] == 0x000001C0 and
        wordsEq(bundle[3..], &.{ 0x20000001, 0x02000060, 0x00200008, 0x00000000 })))
    {
        if (bundle[1] == 0xCCF00318) state.e[3] = (state.e[3] +% state.r[2]) & 0xFFFF;
        state.r[1] = state.e[3];
        state.p[2] = 0;
        const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
        state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        return;
    }
    // 1428 (mk215, mk216), 1441 (mk227): 42ed60e7 writes R11 <- R11 + e7 (R11 0xB0, e7 4: 0xB4; the earlier
    // "+ 1" was R11's own marker), no jump.  The band's running offset. Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x42ED60E7)) {
        state.r[11] = (state.r[11] +% state.e[7]) & 0xFFFF;
        return;
    }
    // 1422 (mk215), 1435 (mk224), 1439 (mk227): 840c3592 a0128510 writes A1 <- A1 + 1 and e10 <- e12 + R1, no
    // jump, as 026003f7 4283ca00 .. (1421) does.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x840C3592, 0xA0128510 }))) {
        state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
        state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
        return;
    }
    // 1423 (mk215), 1440 (mk227): 02c02012 a0000003 writes A6 <- R1 (0 with R1 0, 0x10 with R1 0x10), no
    // jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x02C02012, 0xA0000003 }))) {
        state.setA(6, state.r[1] & 0xFFFF);
        return;
    }
    // 1421 (mk214), 1435 (mk224): 026003f7 4283ca00 8c0a0ac0 writes s3 <- 0x1F, A1 <- A1 + 1 and e10 <- e12 +
    // R1 (kit 214's "+ 0x20" was e12's seed 0x10C0 with R1 0; 1439, mk227: e12 0x123, R1 0x10 gave 0x133) and
    // e14 <- old e10 - 1 (1446, mk235: e10 0x10A0 -> e14 0x109F; 4 -> 3 in sequence), no jump (fifteen
    // bundles after it ran once each; e7 1 / 3 / 5 alike). In kit 212 / 213's readout frame, with the readout
    // twelve nops on, it hung whatever s / e / R held: that effect is OPEN.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 }))) {
        state.s[3] = 0x1F;
        state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
        state.e[14] = (state.e[10] -% 1) & 0xFFFF;
        state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
        return;
    }
    // 1418 (mk203): 4c2e2107 writes s3 <- e8 - R1 (e8 0x64: R1 0 -> 0x64, R1 1 -> 0x63).  Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x4C2E2107)) {
        state.s[3] = (state.e[8] -% state.r[1]) & M24;
        return;
    }
    // 1419 (mk203): 9c05d935 24000506 sets p2, no jump (ladder, p all clear and the program's); e13 <-
    // #head[20:5] (0x2EC9) is x17's earlier reading, not in kit 203's slots. Only that word.
    if (full and (wordsEq(bundle, &.{ 0x9C05D935, 0x24000506 }))) {
        state.e[13] = (bundle[0] >> 5) & 0xFFFF;
        state.p[2] = 1;
        return;
    }
    // 1417 (mk201, mk202): b0a07fd3 20001200 writes e9 <- #head[20:5] (0x3FE) and A1, no jump (ladder, p all
    // clear and the program's).  1518 (mk372): A1 <- A12, not the constant 0x2C0 gen.py's A12 gave (shifted
    // seeds: 0x160; packet 0's route: 0x480).
    if (full and (wordsEq(bundle, &.{ 0xB0A07FD3, 0x20001200 }))) {
        state.e[9] = (bundle[0] >> 5) & 0xFFFF;
        state.setA(1, state.readA(12));
        return;
    }
    // 1407 (mk186): 4c054e17 c037281e 81699200 writes A6 <- R3, e2 <- #head[20:5] (0x2A70), e9 <- e9 - 1 and
    // p4 <- 1, no jump, with p all clear and the program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x4C054E17, 0xC037281E, 0x81699200 }))) {
        state.setA(6, state.r[3] & 0xFFFF);
        state.e[2] = (bundle[0] >> 5) & 0xFFFF;
        state.e[9] = (state.e[9] -% 1) & 0xFFFF;
        // mk196: p4 <- (new e9 > 0, signed): 0x108F / 0x3FD set it, 0 and 0xFFFF clear it.
        state.p[4] = @intFromBool(sx16(state.e[9]) > 0);
        return;
    }
    const a8_1397 = full and (state.p[9] != 0 and wordsEq(bundle, &.{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004 }));
    const a8_1397_v: u32 = (2 * state.readA(10)) & 0xFFFF;
    if (a8_1397) {
        late.set.insert(.a8_1397);
        late.v.a8_1397_v = a8_1397_v;
    }
    // A0 reads 0 and writes to it have no visible effect, like R0 (silicon probe
    // 2026-11-06: lda A0 then a readback gives 0; an x19mac A0 source reads 0).
    state.setA(0, 0);
    late.set.insert(.a0);
    state.a0_prev = state.a0_now;
    state.a0_now = 0;
    const head = bundle[0];
    state.xd_pre = state.xd;
    state.x_read_last = state.x_read_now;
    state.x_read_now = false;
    state.head_imm_last = state.head_imm_now;
    state.head_imm_now = false;
    state.x_store_last = state.x_store_now;
    state.x_store_now = false;
    // 1374 (mk150): x02 00000002 00000000 0000a000 9x880000 00004001 00001800 also counts
    // e<2 * w4[2:0] + w3[31]> = e3 <- e<w3[26:23]> - 1 (x03's 349 layout; e3 0x300 -> 0x2FF, e5 0x555
    // -> e3 0x554), its R1 <- Y:[e2] as x17 has it.  That word with w3[26:23] free.
    const cnt1374 = full and (bundle.len == 6 and head == 0x00000002 and bundle[1] == 0 and bundle[2] == 0x0000A000 and
        bundle[3] & ~@as(u32, 0x07800000) == 0x90080000 and bundle[4] == 0x00004001 and bundle[5] == 0x00001800);
    const cnt1374_v: u32 = if (cnt1374) (state.e[(bundle[3] >> 23) & 0xF] -% 1) & 0xFFFF else 0;
    // 1375: with x03's p rule too (915, 922): p<w2[16:13]> = p5 <- (new count > 0, signed 16)
    // (silicon p5 0 -> 1 with the count 0x30).
    if (cnt1374) {
        late.set.insert(.cnt1374);
        late.v.cnt1374_v = cnt1374_v;
    }
    // 1394 (mk167, mk168): the x04 189dd004 0002a504 0000006a 00180000 00000000 41000000 also
    // writes e8 <- R3 as it stood before the bundle + 0x13BA (R3 0 / 0x100 / 0x3003; Y:[8] and e8
    // do not feed it), beside its R3 write.  Where 0x13BA comes from is OPEN.  Only that word.
    const x04_1394 = full and (bundle.len == 6 and head == 0x189DD004 and bundle[1] == 0x0002A504 and bundle[2] == 0x0000006A and
        bundle[3] == 0x00180000 and bundle[4] == 0 and bundle[5] == 0x41000000);
    const r3_1394: u32 = state.r[3];
    if (x04_1394) {
        late.set.insert(.x04_1394);
        late.v.r3_1394 = r3_1394;
    }
    // 1355-1357 (mk128; the cursor counts from a longer program's halts): three words that also
    // read the stream, MSB first, their other slots running as x17 has them.  Only those words.
    // 1355, 1483 (mk317, mk318): 10a6a416 02504501 60002000 reads 6 bits into s2 (getb8 after it
    // 0x8D on 12 34 56 ..; s2 = 0x03 / 0x3C / 0 from 0c40 / f000 / 03c0); 1355's 10 counted
    // three earlier words' 4 (1483).  1356: 40600034 4a000010 reads 1 bit
    // (1389: into p1, inverted; s3 takes 1).  1357: 40000016 00940004 e0100010 (getb with h[31] = 0 and S1[23:20] = 9) reads
    // S2[7:4] + 1 = 2 bits into A<2 * S1[3:0]> = A8 and e<S1[23:20]> = e9.
    const rd1355 = full and (bundle.len == 3 and head == 0x10A6A416 and bundle[1] == 0x02504501 and bundle[2] == 0x60002000);
    // 1813 (kit 616): 18952416 03304501 60002000, the same word for short windows, reads S1[23:20] + 1 = 4
    // bits into s3: max_sfb.  Its e2 is the generic's.
    const rd1813 = full and (bundle.len == 3 and head == 0x18952416 and bundle[1] == 0x03304501 and bundle[2] == 0x60002000);
    const rd1356 = full and (bundle.len == 2 and head == 0x40600034 and bundle[1] == 0x4A000010);
    const rd1357 = full and (bundle.len == 3 and head == 0x40000016 and bundle[1] == 0x00940004 and bundle[2] == 0xE0100010);
    if (rd1357) {
        const v = streamBits(state, 2) orelse return;
        state.setA(8, v);
        state.e[9] = v;
        return;
    }
    const rd_v: u32 = if (rd1355) (streamBits(state, 6) orelse return) else if (rd1813) (streamBits(state, 4) orelse return) else if (rd1356) (streamBits(state, 1) orelse return) else 0;
    if (rd1355 or rd1813 or rd1356) {
        late.set.insert(.rd1355);
        late.v.rd1355 = rd1355;
        late.v.rd1356 = rd1356;
        late.v.rd1813 = rd1813;
        late.v.rd_v = rd_v;
    }
    // 1252: 01a2f2b7 020c0000 80500604 (an x17 with an S2 of class 100) writes s<h[24:21]> = s13
    // <- A1 and nothing else; no jump, no stop (flow files).  mk18: 0102f2d7 (h[24:21] = 8,
    // h[8:5] = 6) writes s8 <- A1 the same way.  Only those two heads.
    if (full and (bundle.len == 3 and (head == 0x01A2F2B7 or head == 0x0102F2D7) and bundle[1] == 0x020C0000 and bundle[2] == 0x80500604)) {
        state.s[(head >> 21) & 0xF] = state.readA(1);
        return;
    }
    // 1270, 1273: 1ca01016 00145350 e61a2b00 and 1d201016 00145590 ea1a2b00 also write
    // e<S1[23:20]> = e1 <- #h[20:5] = 0x80 (countdowns from it make 128 passes on
    // silicon); their other slots run as x17 has them.  Only those two words.
    const e1_imm = full and (bundle.len == 3 and ((head == 0x1CA01016 and bundle[1] == 0x00145350 and bundle[2] == 0xE61A2B00) or
        (head == 0x1D201016 and bundle[1] == 0x00145590 and bundle[2] == 0xEA1A2B00)));
    if (e1_imm) {
        late.set.insert(.e1_imm);
        late.v.head = head;
    }
    // 1338 (mk58): 1d201016 00145590 ea1a2b00 (1273: e1 <- 0x80) also writes s5 <- s5 + s9 (old s9).
    // Its s9 is the mux-5 read X:[A<xi = 11>] the bundle already does: mk58's 0 was an unwritten
    // X cell, and in a longer program it loaded X:[0x19EE] = 0x6015 (silicon s9 at the next
    // bundle).  Only that word.
    const w1d201016 = full and (bundle.len == 3 and head == 0x1D201016 and bundle[1] == 0x00145590 and bundle[2] == 0xEA1A2B00);
    const s5_pre = state.s[5];
    const s9_pre = state.s[9];
    if (w1d201016) {
        late.set.insert(.w1d201016);
        late.v.s5_pre = s5_pre;
        late.v.s9_pre = s9_pre;
    }
    // mk57: 0084fc42 00000008 00000000 00200000 02562848 c0024204 also writes e1 <- the value it
    // writes R4 (0x109F under two seed sets).  mk57, mk59: 20001817 68000501 00140066 and 40041817
    // 68000581 00140066 count e9 down into p10 (e9 0x1090 -> 0x108F set it, as 1046 / 1263's
    // counters; a count reaching 0 is unmeasured).  Their other slots run as x17 has them.  Only
    // those words.
    const x02_31c = full and (bundle.len == 6 and head == 0x0084FC42 and bundle[1] == 0x00000008 and bundle[2] == 0 and
        bundle[3] == 0x00200000 and bundle[4] == 0x02562848 and bundle[5] == 0xC0024204);
    if (x02_31c) {
        late.set.insert(.x02_31c);
    }
    // mk60: c40289d6 13004000 8000000c also writes e1 <- the value it writes R8 (0x144E).  Its s9
    // stays as x17 has it: 1327's s9 <- 0x144E was a probe reading e1 through s9 (a later probe
    // that keeps s9 saw 1 -> 0 here).
    const wc40289d6 = full and (bundle.len == 3 and head == 0xC40289D6 and bundle[1] == 0x13004000 and bundle[2] == 0x8000000C);
    if (wc40289d6) {
        late.set.insert(.wc40289d6);
    }
    const e9_count = full and (bundle.len == 3 and bundle[2] == 0x00140066 and
        ((head == 0x20001817 and bundle[1] == 0x68000501) or (head == 0x40041817 and bundle[1] == 0x68000581)));
    if (e9_count) {
        late.set.insert(.e9_count);
    }
    // 1320 (mk86, provisional): the x18 00000018 c9800020 000180ee 0c000101 (e6 += 1, e11 -= 1)
    // repeats when directly after k >= 1 bundles that counted e11 down (the agu10r 00400010
    // a0076560, the 004180ee / 002180ee x18s): N = e11 on entry + k passes in all, so e11 ends at -k (k = 1, 2,
    // 3 and e11 0x10 / 0x7B..0x7D measured).  After anything else it runs once.  The mechanism
    // is OPEN.  Only that word.
    const x18_rep = full and (bundle.len == 4 and head == 0x00000018 and bundle[1] == 0xC9800020 and bundle[2] == 0x000180EE and bundle[3] == 0x0C000101);
    // 1383 (mk158): that word leaves p2 <- (e11 > 0, signed) from the e11 its last pass wrote
    // (0xFFFF, 0xFFFD, 0xFFFE gave 0; 2 gave 1), from p all set and all clear.  Declared before
    // the repeat's defer so it runs after it.  With p all set it also ran one pass more than 1320
    // gives (4 from e11 3 alone, 4 after A + B from e11 1); which p arms that is OPEN.
    if (x18_rep) {
        late.set.insert(.x18_rep);
    }
    const x18_rep_n: i64 = sx16(state.e[11]) + state.e11_dec_run;
    if (x18_rep) {
        late.set.insert(.x18_rep_b);
        late.v.x18_rep_n = x18_rep_n;
    }
    // 1348 (mk116, mk117): a0200017 60300002 80202004 also writes s1 <- R1 (R1 = 0x100 gave 0x100 after an
    // ldi #3, an ldi #0x40, a nop, and with every other register zeroed), and a following tst of A0 - 2 reads
    // R1 through 649's latch (p9 1 from R1 = 0 / 2, 0 from 3 / 0x11).  1326's + 3, in s1 and in the latch, is
    // void.  Only that word.  1664 (kit 533, mk100 .. mk102): the value is R1 + A16 (1348's A16 was 0), and
    // A16 takes it too (0x3001 + 0x55 = 0x3056): on the route A16 0 and R1 2 give the A16 = 2 that 43e00019
    // 08010000 .. puts in s15.  With p all 1 the words after it did not run (OPEN).
    const s1_r1p3 = full and (bundle.len == 3 and head == 0xA0200017 and bundle[1] == 0x60300002 and bundle[2] == 0x80202004);
    const s1_r1_v: u32 = (state.r[1] +% state.readA(16)) & 0xFFFF;
    if (s1_r1p3) {
        late.set.insert(.s1_r1p3);
        late.v.s1_r1_v = s1_r1_v;
    }
    // 1334, 1352, 1674, 1678, 1792: the saves of a flag.  9c.5dxxx 20.38c00 and its sisters store s<k>
    // at Y:[e1], load e1 with the next cell and write s<k> <- !p<m>, k = h[24:21], m = w1[14:11], p
    // read before the word.  Measured for s4 and s5 (kits 542, 545, 546); s15's five and s2's one
    // from the packet dumps: Y:0x2EAB, 0x2EAA, 0x2EAD, 0x2EAC, 0x2EA9 are !p2, !p4, !p1, !p3, !p5 and
    // Y:0x2E8B !p1 (0 for packets 0 to 2, 1 1 1 1 0 and 1 from packet 3 on).  Only those words.
    const not_p: ?u32 = if (full and savesFlag(bundle)) @intFromBool(state.p[(bundle[1] >> 11) & 0xF] == 0) else null;
    if (not_p) |v| {
        late.set.insert(.not_p);
        late.v.not_p = v;
        late.v.head = head;
    }
    // 1811 (kits 611, 616): 04000019 00044400 00000008 27b00000 writes p2 <- (R2 == 0), R2 read before the
    // word's own load (0, 1, 2, 0x7FFF, 0x8000, 0xFFFF): 1488's form, h[31:25] = 2. 0 is a short-window
    // packet.
    const p2_1811: ?u8 = if (full and wordsEq(bundle, &.{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 })) @intFromBool(state.r[2] & 0xFFFF == 0) else null;
    if (p2_1811) |v| {
        late.set.insert(.p2_1811);
        late.v.p2_1811 = v;
    }
    // 1793 (kit 611, ck170): 2c000019 00060c16 .. also writes p6 <- (A8 != 8), 1784's form: 8 is w3[4:0],
    // w2[31], p6 w1[12:9].  A8 alone moved it.  Only that word.
    const p6_1793: ?u8 = if (full and wordsEq(bundle, &.{ 0x2C000019, 0x00060C16, 0x00022000, 0x21E40004 })) @intFromBool(state.readA(8) & 0xFFFF != 8) else null;
    if (p6_1793) |v| {
        late.set.insert(.p6_1793);
        late.v.p6_1793 = v;
    }
    // 1323: 1c629618 08010a42 c0030082 06000001 writes p4 <- 1 from all-zero and
    // seeded registers, p all 0 and all 1, p1..p3 untouched; x17's slots changed nothing.  It
    // may be a compare true in every measured frame: OPEN.  Only that word.
    const x18_p4 = full and (bundle.len == 4 and head == 0x1C629618 and bundle[1] == 0x08010A42 and bundle[2] == 0xC0030082 and bundle[3] == 0x06000001);
    if (x18_p4) {
        late.set.insert(.x18_p4);
    }
    // mk67: 00000018 48800010 000380c4 04000001 (e1 -= 1, e2 += 1) also writes p1 <- (new e1 > 0,
    // signed 16): set from e1 = 2, clear from 1 and 0.  Its other slots run as x17 has them.
    const x18_cnt = full and (bundle.len == 4 and head == 0x00000018 and bundle[1] == 0x48800010 and bundle[2] == 0x000380C4 and bundle[3] == 0x04000001);
    if (x18_cnt) {
        late.set.insert(.x18_cnt);
    }
    // mk66: 80000003 20000009 07402000 8a980008 0000c004 041c0100 also writes p1 <- 0, R3 <- e1 and
    // e9 <- e5 - 1, reading the old values (two seed sets, p all 1 and all 0).  Its other slots run
    // as x17 has them.  Only that word.
    const p1clr = full and (bundle.len == 6 and head == 0x80000003 and bundle[1] == 0x20000009 and bundle[2] == 0x07402000 and
        bundle[3] == 0x8A980008 and bundle[4] == 0x0000C004 and bundle[5] == 0x041C0100);
    const p1clr_e1 = state.e[1];
    const p1clr_e5 = state.e[5];
    // 1552 (kits 365, 401, 402, ck32): 0a000019 081c0068 xxxxxxxx 75600000 (w2 0x200, 0x100, 0x600 alike)
    // also loads e13 <- Y:[e10] (not R-indexed; 0x400 on the loop's first exit).  Which fields name e13 / e10
    // (w1[6:3], head[27:24]?) is OPEN; so is its p10 / p13 set (1 in kit 401 from loads of 0 and 0xCC3D, 0 in
    // kit 365 from 0 and in kit 402 from 0x5A0). 1555 (kit 365): 00e268d6 02845006 e10aa400 also writes A12
    // <- #head[20:5] (0x1346, both seed sets) and e8 <- e8 + 1.  Fields OPEN (A<2*S1[2:0] + head[31]>, 1549's
    // e form, and S2[24:21] = 8?); its s7 write reads stale memory.  Only that word.
    const eaf = full and (wordsEq(bundle, &.{ 0x00E268D6, 0x02845006, 0xE10AA400 }));
    if (eaf) {
        late.set.insert(.eaf);
    }
    // 1556 (kit 404, ck34-ck35): 08856819 00004502 b801f103 89d20001 clears p7 from p all 1 (two seed sets;
    // on the route silicon's p7 is 0 from there on).  Its condition, and its e4 / s7 writes (stale loads in
    // the kits), are OPEN.  Only that word. 1576 (kits 421-427): p7 <- (sx16(A4) < 4), replacing 1556's
    // clear: A4 = 0..3, 0x8000 and 0xFFFF set it, 4..0xF, 0x10, 0x240 and 0x7FFF clear it, from the route
    // frame and from seeds. 1574 (kit 423): it also loads s7 <- Y:[old e4] (sign-extended 16 bits as 1572's
    // loads; 0x123, 0x111 and 0 measured).  p7 does not follow that load (kits 421-423). 1577 (kit 430): x12
    // 10a00012 ae902006 also steps e<S[24:21]> = e4 down by 1 and sets p<S[28:25]> = p7 (0x3FF -> 0x3FE, p7 0
    // -> 1); p7 <- sx16(e4) > 0 as 1572's x15 steps, only the positive case measured.  Only that word.
    const c9 = full and (bundle.len == 2 and bundle[0] == 0x10A00012 and bundle[1] == 0xAE902006);
    if (c9) {
        late.set.insert(.c9);
    }
    // 1578 (kits 431, 432): 005001d7 8002a060 c0005401 loads s5 <- X:[A12] and steps neither e4 nor A12
    // (x17's generic x17 read stepped both); its p6 is the generic one.  Only that word. 1582 (kits 437,
    // 438): x17 60a739d7 0d000500 000e0010 and x04 609e4004 0044053a 60180000 20000000 00000000 03040000
    // write e4 <- R<h[30:27]> + #h[26:11] as 1353's x04 (R12 + 0x14E7 = 0x44F3 / 0x26B3, R12 + 0x13C8 =
    // 0x43D4 / 0x2594 under two seed sets).  609e4004 0044053a .. also loads A12 <- Y:[old e4] and leaves e3
    // (x17's generic slot wrote it); 60a739d7 0d000500 .. sets p7 from p all 0 (its condition OPEN; p all 1
    // keeps it).  609e4004 0044053a ..'s jump from p all 0 is OPEN.  Only those words.
    const e6w = full and (bundle.len == 3 and bundle[0] == 0x60A739D7 and bundle[1] == 0x0D000500 and bundle[2] == 0x000E0010);
    const efw = full and (bundle.len == 6 and bundle[0] == 0x609E4004 and bundle[1] == 0x0044053A and bundle[2] == 0x60180000 and bundle[3] == 0x20000000 and bundle[4] == 0 and bundle[5] == 0x03040000);
    const e4_ri: u32 = (state.r[(bundle[0] >> 27) & 0xF] +% ((bundle[0] >> 11) & 0xFFFF)) & 0xFFFF;
    const ef_e3: u32 = state.e[3];
    const ef_p7: u8 = state.p[7];
    const ef_y: u32 = if (efw) (state.getY(state.e[4]) orelse 0) & 0xFFFF else 0;
    if (e6w or efw) {
        late.set.insert(.e6w);
        late.v.e4_ri = e4_ri;
        late.v.e6w = e6w;
        late.v.ef_e3 = ef_e3;
        late.v.ef_p7 = ef_p7;
        late.v.ef_y = ef_y;
        late.v.efw = efw;
    }
    // 1584 (kit 439): bcc 61966890 46160000 writes R3 and A12 <- s5 (0x523 / 0x291); x03 00000003 00000000
    // 8694e000 0800000c 0004c000 00200120 loads A10 <- Y:[e1] and sets p7 <- (that value != 0) (kit 474: Y
    // planted at e1 gave A10 = 0x0A01 / 0x0D01 and p7 = 1 under every frame; ck76: the route's Y:[0x14E7] = 0
    // left A10 = 0, p7 = 0; "> 0" OPEN); x16 00021fd6 07000006 00010a00 writes A12 <- #h[20:5] = 0x10FE
    // beside its jump.  Only those words.
    const w46 = full and (bundle.len == 2 and bundle[0] == 0x61966890 and bundle[1] == 0x46160000);
    const w4a = full and (bundle.len == 6 and bundle[0] == 0x00000003 and bundle[1] == 0 and bundle[2] == 0x8694E000 and bundle[3] == 0x0800000C and bundle[4] == 0x0004C000 and bundle[5] == 0x00200120);
    const w50 = full and (bundle.len == 3 and bundle[0] == 0x00021FD6 and bundle[1] == 0x07000006 and bundle[2] == 0x00010A00);
    const w4x_s5: u32 = state.s[5];
    const w4x_y: u32 = if (w4a) (state.getY(state.e[1]) orelse 0) & 0xFFFF else 0;
    // 1648 (kits 508, 509, ck110): 00000003 00000000 ..'s p7 is (A12 != 0), not the load's: p7 = 1 for every
    // Y:[e1] (0 included) and 0 only with A12 zeroed; the route's 61966890 46160000 zeroes A12, so both
    // passes fall through 00021fd6 07000006 ...  "!= 0" against "> 0" OPEN.
    const w4x_a12: u32 = state.readA(12);
    if (w46 or w4a or w50) {
        late.set.insert(.w46);
        late.v.w46 = w46;
        late.v.w4a = w4a;
        late.v.w4x_a12 = w4x_a12;
        late.v.w4x_s5 = w4x_s5;
        late.v.w4x_y = w4x_y;
        late.v.w50 = w50;
    }
    // 1587 (kits 437, 441): x02 000101c2 00000000 0000e000 00080000 00000808 c0000024 leaves p7 = 0 from p
    // all 0 and all 1 (x17's generic p write set it).  Only that word.
    const e9w = full and (bundle.len == 6 and bundle[0] == 0x000101C2 and bundle[1] == 0 and bundle[2] == 0x0000E000 and bundle[3] == 0x00080000 and bundle[4] == 0x00000808 and bundle[5] == 0xC0000024);
    if (e9w) {
        late.set.insert(.e9w);
    }
    // 1579 (kit 433): 3282ad57 9802a076 c6044d01 also loads s3 <- X:[old A12] beside the generic e4 -= 1, A12
    // += 1 (0x111 at X:[0x2C0], 0x5B45 at X:[0x160]).  1756 (kit 599): and s5 <- max(s5, the old s3), signed:
    // a block's running peak.  Only that word.
    const dc = full and (bundle.len == 3 and bundle[0] == 0x3282AD57 and bundle[1] == 0x9802A076 and bundle[2] == 0xC6044D01);
    const dc_x: u32 = if (dc) (state.getX(state.readA(12)) orelse 0) & M24 else 0;
    const dc_max: u32 = @as(u32, @bitCast(@max(sx24(state.s[5]), sx24(state.s[3])))) & M24;
    if (dc) {
        late.set.insert(.dc);
        late.v.dc_max = dc_max;
        late.v.dc_x = dc_x;
    }
    const cb = full and (bundle.len == 3 and bundle[0] == 0x005001D7 and bundle[1] == 0x8002A060 and bundle[2] == 0xC0005401);
    const cb_e4: u32 = state.e[4];
    const cb_a12: u32 = state.readA(12);
    const cb_x: u32 = if (cb) (state.getX(cb_a12) orelse 0) & M24 else 0;
    if (cb) {
        late.set.insert(.cb);
        late.v.cb_a12 = cb_a12;
        late.v.cb_e4 = cb_e4;
        late.v.cb_x = cb_x;
    }
    const w08856819 = full and (wordsEq(bundle, &.{ 0x08856819, 0x00004502, 0xB801F103, 0x89D20001 }));
    // 1575 (kits 404, 419, 424): its e4 is R1 + 0x10AD, not the generic immediate: route R1 = 0
    // 0x10AD, seed A (R1 = 0x3001) 0x40AE, seed B (0x1111) 0x21BE, whatever e4 was.
    const w08856819_y: u32 = if (w08856819) sx16To24((state.getY(state.e[4]) orelse 0) & 0xFFFF) else 0;
    const w08856819_r1: u32 = state.r[1];
    const w08856819_a4: i32 = @as(i16, @bitCast(@as(u16, @truncate(state.readA(4)))));
    if (w08856819) {
        late.set.insert(.w08856819);
        late.v.w08856819_a4 = w08856819_a4;
        late.v.w08856819_r1 = w08856819_r1;
        late.v.w08856819_y = w08856819_y;
    }
    const w0a000019 = full and (bundle.len == 4 and bundle[0] == 0x0A000019 and bundle[1] == 0x081C0068 and bundle[3] == 0x75600000);
    const w0a000019_y: u32 = if (w0a000019) (state.getY(state.e[10]) orelse 0) & 0xFFFF else 0;
    if (w0a000019) {
        late.set.insert(.w0a000019);
        late.v.w0a000019_y = w0a000019_y;
    }
    if (p1clr) {
        late.set.insert(.p1clr);
        late.v.p1clr_e1 = p1clr_e1;
        late.v.p1clr_e5 = p1clr_e5;
    }
    // mk61-mk64 and a measured p10 / e9 progression (1283): an x17 with S2[31:24] = 0x61 also jumps to q +
    // sx10(S2[23:14]) on p<S1[6:3]> after two delay slots, the jump 1007-1009 measured on an x17ld row (two
    // loops: -14 and -7 on p10); loops of this shape count e9 into p10 in their bodies, so the jump runs the
    // body until e9 reaches 0.  Its other slots run as x17 has them. 1595 (kit 454): 84a29db3 62240303 also
    // writes A7 <- A1 (x17's generic left A7); 1596: 14402492 a0100001 writes e2 <- e4 (x17's generic wrote
    // another value).  Both on two seed sets, p all 0 / 1.  Only those words.
    const a7_1595 = full and (wordsEq(bundle, &.{ 0x84A29DB3, 0x62240303 }));
    const a1_1595: u32 = state.readA(1);
    if (a7_1595) {
        late.set.insert(.a7_1595);
        late.v.a1_1595 = a1_1595;
    }
    const e2_1596 = full and (wordsEq(bundle, &.{ 0x14402492, 0xA0100001 }));
    const e4_1596: u32 = state.e[4];
    if (e2_1596) {
        late.set.insert(.e2_1596);
        late.v.e4_1596 = e4_1596;
    }
    // 1605 (kit 465): 8c200012 a0018541 / 8c200012 a0018541 / a0018521 also step A3 <- A3 - 1 (x17's generic
    // left A3), both seed frames, p all 0 / 1.  Only those words.
    const a3_1605 = full and (wordsEq(bundle, &.{ 0x8C200012, 0xA0018541 }) or wordsEq(bundle, &.{ 0x8C200012, 0xA0018521 }));
    const a3_1605_v: u32 = if (a3_1605) (state.readA(3) -% 1) & 0xFFFF else 0;
    if (a3_1605) {
        late.set.insert(.a3_1605);
        late.v.a3_1605_v = a3_1605_v;
    }
    // 1606 (kit 465): x18 00800018 32243005 00000000 4222b800 and x19 10002019 a4020800 08003000 44528000
    // load s4 <- Y:[e1] << 8 / s1 <- Y:[e2] << 8 at 24 bits (planted 0x0A01 gave 0x0A0100); x17's generic
    // took Y[7:0] << 8 (597 / 685's rule, whose readbacks may have seen only the low 16 bits: OPEN).  Only
    // those words.
    const s4_1606 = full and (wordsEq(bundle, &.{ 0x00800018, 0x32243005, 0x00000000, 0x4222B800 }));
    const s4_1606_v: u32 = if (s4_1606) ((state.getY(state.e[1]) orelse 0) & 0xFFFF) << 8 & M24 else 0;
    if (s4_1606) {
        late.set.insert(.s4_1606);
        late.v.s4_1606_v = s4_1606_v;
    }
    const s1_1606 = full and (wordsEq(bundle, &.{ 0x10002019, 0xA4020800, 0x08003000, 0x44528000 }));
    const s1_1606_v: u32 = if (s1_1606) ((state.getY(state.e[2]) orelse 0) & 0xFFFF) << 8 & M24 else 0;
    if (s1_1606) {
        late.set.insert(.s1_1606);
        late.v.s1_1606_v = s1_1606_v;
    }
    // 1609 (kit 467, ck62): x03 00000003 00002008 014e0a42 08202407 00040b40 30200130 also writes s5:s6 <- 2
    // * s1 * s2 (1759, kit 601) and A9 <- A7 + 2 (A7 read first) and, beside its R4 / A7 / s8 loads, e1 <-
    // Y:[e1] (ck62: e1 0x1E04 at the bundle, 0x80 = Y:[0x1E04] after).  Only that word.
    const w00000003_1609 = full and (wordsEq(bundle, &.{ 0x00000003, 0x00002008, 0x014E0A42, 0x08202407, 0x00040B40, 0x30200130 }));
    const a9_1609: u32 = if (w00000003_1609) (state.readA(7) +% 2) & 0xFFFF else 0;
    const e1_1609: u32 = if (w00000003_1609) (state.getY(state.e[1]) orelse 0) & 0xFFFF else 0;
    const m_1609: i64 = if (w00000003_1609) mul1748(state.s[1], state.s[2]) else 0;
    if (w00000003_1609) {
        late.set.insert(.w00000003_1609);
        late.v.a9_1609 = a9_1609;
        late.v.e1_1609 = e1_1609;
        late.v.m_1609 = m_1609;
    }
    // 1612 (kit 468, ck67): words x17's generic mostly gets right, patched after it.  Operands read
    // first; both seed frames, p all 0 / 1.  Only those words.
    //   00000002 00002000 ..: e2 -= 1, p1 <- (new e2 > 0, signed 16; "!= 0" OPEN) (the generic left both); s5:s4 <-
    //           2 * s3 * s7 (1748).
    //   00000003 df802119 ..: s7:s6 <- 2 * s1 * s7 (1748), e3 += 1, A14 += 1, A4 kept (the generic stepped it); its
    //           back-jump to 4035700a on p all 1 is the generic's.
    //   80600018 72343004 ..: s3 <- Y:[e3] << 8 at 24 bits (the generic, 601's MAC, kept Y[7:0]).
    //   10003004 4000ed00 ..: A9 <- A6, s2 <- s2:s4 + 2 * s3 * s7 (1759).  00000002 00000110 ..: e2 += 1.
    //   98f00004 00000501 ..: s2 <- X:[A11], e3 <- R3 + 0x1E00, A14 <- A17 (kit 470), e1 kept (ck68: the generic
    //           also put R3 + 0x1E00 in e1).
    //   30f09064 00000500 ..: s5 <- X:[A2], s8 <- s8 >> 1 (arithmetic), and the generic's e2 value goes to e3
    //           with e2 kept.
    const w0000000200002000_1612 = full and wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x00082A6E, 0x01000004, 0x00126A09, 0x00004A00 });
    const w00000003_1612 = full and wordsEq(bundle, &.{ 0x00000003, 0xDF802119, 0x181C0E2E, 0x1800000E, 0x00000300, 0x001C4000 });
    const w10003004_1612 = full and wordsEq(bundle, &.{ 0x10003004, 0x4000ED00, 0x015204E6, 0x00180006, 0x00000000, 0x05000800 });
    const w0000000200000110_1612 = full and wordsEq(bundle, &.{ 0x00000002, 0x00000110, 0x008C0000, 0x10380005, 0x00102820, 0xC1004A00 });
    const w98f00004_1612 = full and wordsEq(bundle, &.{ 0x98F00004, 0x00000501, 0x015C0000, 0x00000011, 0x00162810, 0x01404000 });
    const w30f09064_1612 = full and wordsEq(bundle, &.{ 0x30F09064, 0x00000500, 0x01540000, 0x9830000A, 0x20042829, 0x02404086 });
    const w80600018_1612 = full and wordsEq(bundle, &.{ 0x80600018, 0x72343004, 0x32300006, 0xE60481D6 });
    const any_1612 = w80600018_1612 or w0000000200002000_1612 or w00000003_1612 or w10003004_1612 or w0000000200000110_1612 or w98f00004_1612 or w30f09064_1612;
    const e2_1612: u32 = state.e[2];
    const e3_1612: u32 = state.e[3];
    const a4_1612: u32 = state.readA(4);
    const a14_1612: u32 = state.readA(14);
    const v_1612: u32 = if (!any_1612) 0 else if (w10003004_1612) state.readA(6) else if (w80600018_1612) y8_1610(state, e3_1612) else if (w98f00004_1612) (state.getX(state.readA(11)) orelse 0) & M24 else if (w30f09064_1612) (state.getX(state.readA(2)) orelse 0) & M24 else 0;
    const r3_1612: u32 = state.r[3];
    const e1_1612: u32 = state.e[1];
    const a17_1612: u32 = state.readA(17);
    const s8_1612: u32 = if (w30f09064_1612) @as(u32, @bitCast(sx24(state.s[8]) >> 1)) & M24 else 0;
    const m_1748: i64 = if (w00000003_1612) mul1748(state.s[1], state.s[7]) else if (w0000000200002000_1612) mul1748(state.s[3], state.s[7]) else if (w10003004_1612) pair1748(state, 2, 4) + mul1748(state.s[3], state.s[7]) else 0;
    if (any_1612) {
        late.set.insert(.any_1612);
        late.v.a14_1612 = a14_1612;
        late.v.a17_1612 = a17_1612;
        late.v.a4_1612 = a4_1612;
        late.v.e1_1612 = e1_1612;
        late.v.e2_1612 = e2_1612;
        late.v.e3_1612 = e3_1612;
        late.v.m_1748 = m_1748;
        late.v.r3_1612 = r3_1612;
        late.v.s8_1612 = s8_1612;
        late.v.v_1612 = v_1612;
        late.v.w0000000200000110_1612 = w0000000200000110_1612;
        late.v.w0000000200002000_1612 = w0000000200002000_1612;
        late.v.w00000003_1612 = w00000003_1612;
        late.v.w10003004_1612 = w10003004_1612;
        late.v.w80600018_1612 = w80600018_1612;
        late.v.w98f00004_1612 = w98f00004_1612;
    }
    const p1614: ?Patch1614 = if (full) (patch1614(gpa, state, bundle) catch return RunError.OutOfMemory) else null;
    if (p1614) |v| {
        late.set.insert(.p1614);
        late.v.p1614 = v;
    }
    // 1626 (kit 475, 1622's counter rule): 40000003 00000000 ..'s e1 count writes p7 <- (new e1 > 0), signed
    // 16-bit, as 00200019 12543003 ..'s e3 does; the generic left p7 at 1 past zero.  Only that word.
    const w40000003 = full and wordsEq(bundle, &.{ 0x40000003, 0x00000000, 0x0140E000, 0x80800401, 0x00046820, 0x00140102 });
    if (w40000003) {
        late.set.insert(.w40000003);
    }
    // 1636 (ck97): 00000003 00000002 ..'s e8 count likewise (the same x03 counter form, p<w2[16:13]> = p7);
    // the generic left p7 set past zero and the 00000003 00000002 ....10000012 a0020575 loop ran away.
    // INFERRED from 1626.
    const w0000000300000002 = full and wordsEq(bundle, &.{ 0x00000003, 0x00000002, 0x0140E000, 0x04002008, 0x0004683C, 0x00140102 });
    if (w0000000300000002) {
        late.set.insert(.w0000000300000002);
    }
    const x17_jump = bundle.len == 3 and head & 0x1F == 0x17 and bundle[2] >> 24 == 0x61;
    if (x17_jump) {
        late.set.insert(.x17_jump);
    }
    // mk55: 840410f6 00f50300 f7428020 writes s3 <- s11 << 2, e15 <- e10 and A1 <- #h[20:5] =
    // 0x2087, under two seed sets and a third state (s3 = 4 from s11 = 1).  (s10 + s12) << 1
    // fits the same three points; s11 << 2 is taken as the simpler.  Only that word.
    if (full and (bundle.len == 3 and head == 0x840410F6 and bundle[1] == 0x00F50300 and bundle[2] == 0xF7428020)) {
        const s11 = state.s[11];
        const e10 = state.e[10];
        state.s[3] = (s11 << 2) & M24;
        state.e[15] = e10;
        state.setA(1, (head >> 5) & 0xFFFF);
        return;
    }
    // 1297: 44dfb076 007610b0 e0d60000 writes e7 <- #h[20:5] = 0xFD83 and s6 <- 0, nothing else,
    // under two seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x44DFB076 and bundle[1] == 0x007610B0 and bundle[2] == 0xE0D60000)) {
        state.e[7] = (head >> 5) & 0xFFFF;
        state.s[6] = 0;
        return;
    }
    // mk43, mk45: 9c85d055 20838c00 stores Y:[e1] <- s4 (16 bits), then e1 <- #h[20:5] = 0x2E82
    // and s4 <- !p1 (1678, kit 546).  Only that word.
    if (full and (bundle.len == 2 and head == 0x9C85D055 and bundle[1] == 0x20838C00)) {
        state.putY(gpa, state.e[1], state.s[4] & 0xFFFF) catch return RunError.OutOfMemory;
        state.e[1] = (head >> 5) & 0xFFFF;
        state.s[4] = @intFromBool(state.p[1] == 0);
        return;
    }
    // mk45: 428215af 20838202 writes s4 <- R1 and e2 <- #h[20:5] = 0x10AD, under two seed sets. 1313 (mk77):
    // it first stores Y:[e1] <- s4 (16 bits, the old s4: 0x123 at e1 = 40000005), as 9c85d055 20838c00 does.
    // Only that word.
    if (full and (bundle.len == 2 and head == 0x428215AF and bundle[1] == 0x20838202)) {
        state.putY(gpa, state.e[1], state.s[4] & 0xFFFF) catch return RunError.OutOfMemory;
        state.s[4] = state.r[1];
        state.e[2] = (head >> 5) & 0xFFFF;
        return;
    }
    // 1292: 80000076 13000004 92000005 writes s9 <- s9 << 8 and e9 <- 3, under two seed sets.
    if (full and (bundle.len == 3 and head == 0x80000076 and bundle[1] == 0x13000004 and bundle[2] == 0x92000005)) {
        state.s[9] = (state.s[9] << 8) & M24;
        state.e[9] = 3;
        return;
    }
    // 1291: 2d0001c3 000001c8 0640c000 50000000 0000c820 a1702810 writes s4 <- R5 + 1 and
    // e9 <- s11 (16 bits), under two seed sets.  Only that word.
    if (full and (bundle.len == 6 and head == 0x2D0001C3 and bundle[1] == 0x000001C8 and bundle[2] == 0x0640C000 and
        bundle[3] == 0x50000000 and bundle[4] == 0x0000C820 and bundle[5] == 0xA1702810))
    {
        const r5 = state.r[5];
        const s11 = state.s[11];
        state.s[4] = (r5 +% 1) & M24;
        state.e[9] = s11 & 0xFFFF;
        return;
    }
    // mk39: 000001d7 2003005b 70045a0a writes e6 <- s8 (16 bits) and nothing else, under two seed
    // sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x000001D7 and bundle[1] == 0x2003005B and bundle[2] == 0x70045A0A)) {
        state.e[6] = state.s[8] & 0xFFFF;
        return;
    }
    // mk40: 3e9fb2d6 17040004 96000144 writes s4 <- e8, s11 <- s11 | s4, e8 <- #h[20:5] = 0xFD96,
    // all reading the old values, under two seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x3E9FB2D6 and bundle[1] == 0x17040004 and bundle[2] == 0x96000144)) {
        const e8 = state.e[8];
        const s4 = state.s[4];
        state.s[4] = e8;
        state.s[11] = (state.s[11] | s4) & M24;
        state.e[8] = 0xFD96;
        return;
    }
    // 1286: 3e02f230 e02014c3 writes s8 <- s8 | s1 and e6 <- #h[20:5] = 0x1791, under four
    // seed sets.  Only that word.
    if (full and (bundle.len == 2 and head == 0x3E02F230 and bundle[1] == 0xE02014C3)) {
        state.s[8] = (state.s[8] | state.s[1]) & M24;
        state.e[6] = 0x1791;
        return;
    }
    // 1285: 00800036 36006000 00004638 writes s3 <- 0 and s4 <- 1 and nothing else, under two
    // seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x00800036 and bundle[1] == 0x36006000 and bundle[2] == 0x00004638)) {
        state.s[3] = 0;
        state.s[4] = 1;
        return;
    }
    // 1282: be0411d6 140504a0 d3400200 writes s4 <- s9 | s10 and nothing else (0x423 -> 0xB23,
    // 0xFFED44 -> 0xFFFDFB; s9 = 0, s10 = 4 gave s4 = 4).  Only that word.
    if (full and (bundle.len == 3 and head == 0xBE0411D6 and bundle[1] == 0x140504A0 and bundle[2] == 0xD3400200)) {
        state.s[4] = (state.s[9] | state.s[10]) & M24;
        return;
    }
    // mk31: 42226ff7 003c001e 8566960a writes s1 <- e6 (old), e6 <- #h[20:5] = 0x137F and
    // A1 <- R8, under two seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x42226FF7 and bundle[1] == 0x003C001E and bundle[2] == 0x8566960A)) {
        const e6 = state.e[6];
        state.s[1] = e6;
        state.e[6] = 0x137F;
        state.setA(1, state.r[8]);
        return;
    }
    // mk20, mk28, mk30, mk31: 30003019 9a205505 48683602 8e000000 writes s10 <- s10 << 2 and
    // e10 <- R6 + 6 under every seed set.  Its s9 result is OPEN (0x1A25 in most kits, -0x81 in
    // one, 0 -> 0 in another run): left unwritten.  Only that word.
    if (full and (bundle.len == 4 and head == 0x30003019 and bundle[1] == 0x9A205505 and bundle[2] == 0x48683602 and bundle[3] == 0x8E000000)) {
        state.s[10] = (state.s[10] << 2) & M24;
        state.e[10] = (state.r[6] +% 6) & 0xFFFF;
        return;
    }
    // 1263: ad0101d7 180020a5 c2010040 (an x17 with an S2 of class 110) counts e1 down: s2 <- s1,
    // e1 <- e1 - 1, A11 <- A11 + 1, p10 <- (the new e1, signed 16-bit) > 0 (0x7F7 / 0x7FFF set
    // it, 0 / 0xFFFF clear it).  Only that word.
    if (full and (bundle.len == 3 and head == 0xAD0101D7 and bundle[1] == 0x180020A5 and bundle[2] == 0xC2010040)) {
        const e1: u32 = (state.e[1] -% 1) & 0xFFFF;
        state.s[2] = state.s[1];
        state.e[1] = e1;
        state.setA(11, state.readA(11) +% 1);
        state.p[10] = @intFromBool(e1 != 0 and e1 & 0x8000 == 0);
        return;
    }
    // 1106: the 6-syllable word below sets e3 <- R1 and s4:s5 <- 2 * s3 * s4 (1759) on top of what its
    // form does.  Only that word.
    const is_x02_e2 = full and (wordsEq(bundle, &.{ 0x00000002, 0x00002098, 0x00000868, 0x18100000, 0x00000280, 0x00401800 }));
    const r1_pre = state.r[1];
    const m_1759: i64 = if (is_x02_e2) mul1748(state.s[3], state.s[4]) else 0;
    if (is_x02_e2) {
        late.set.insert(.is_x02_e2);
        late.v.m_1759 = m_1759;
        late.v.r1_pre = r1_pre;
    }
    // 1157, 1158: x18.min s5, s5, s0 and x18.min s4, s4, s0 (class 011 code 0x26) also set p1,
    // whatever s5 / s4 and p held.  The field naming p1 is OPEN.  Only those words.
    const sets_p1 = full and (wordsEq(bundle, &.{ 0x4C000018, 0x00010500, 0x00004014, 0x61D53805 }) or
        wordsEq(bundle, &.{ 0x4C000018, 0x00010400, 0x00004010, 0x61D53805 }));
    if (sets_p1) {
        late.set.insert(.sets_p1);
    }
    // 1110, 1112: the 6-syllable word below also counts e5 down, sets p7 <- (new e5 > 0, signed
    // 16), like 922's counter without the jump, and e2 <- R3 + 1 (old e2 and R4 not read).
    // Only that word.
    const is_x03_s2 = full and (wordsEq(bundle, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 }));
    const e5_pre = state.e[5];
    const e2_1559 = (state.r[3] +% 1) & 0xFFFF;
    // 1111: the word below walks e9 <- e3 + R3 (operands read first) on top of its form's
    // effects.  Only that word.
    const is_x18_e9 = full and (wordsEq(bundle, &.{ 0x00200018, 0x1A428000, 0x0002A700, 0x06001800 }));
    const e9_1555 = (state.e[3] +% state.r[3]) & 0xFFFF;
    if (is_x18_e9) {
        late.set.insert(.is_x18_e9);
        late.v.e9_1555 = e9_1555;
    }
    // 1116: the 7-syllable word below counts e5 down, sets p3 <- (new e5 > 0, signed 16) and steps A7 by
    // one, beside its form's s3 <- 8; the ctl 0x0F transfer still reads the old p3.  Where it
    // goes with p3 set is OPEN (1117: outside a kit's loaded P), so play keeps 987's park.
    const is_x00_7 = full and (wordsEq(bundle, &.{ 0x00004000, 0x00340000, 0x001CC400, 0x007000EF, 0x30000A0A, 0x4000000E, 0x00003002 }));
    const a7_c5e = (state.readA(7) +% 1) & 0xFFFF;
    // 1534 (ck17, mk383): that ctl 0x0F transfer is 00004000 00340000 ..'s jump to q + w1[28:18] on the old
    // p3 (x03's offset field); with it the route leaves c0000003 20000001 ..'s loop with silicon's A7 = 1 and
    // e5 = 0xFFFD.  The other ctl 0x0F words keep 987's park.
    const w00004000_jump = is_x00_7 and state.p[3] != 0;
    if (is_x00_7) {
        late.set.insert(.is_x00_7);
        late.v.a7_c5e = a7_c5e;
        late.v.e5_pre = e5_pre;
        late.v.w00004000_jump = w00004000_jump;
    }
    if (is_x03_s2) {
        late.set.insert(.is_x03_s2);
        late.v.e2_1559 = e2_1559;
        late.v.e5_pre = e5_pre;
    }

    // Low5 0x10 bundles share value/mask across bcc/ystm/agu10r; isa.classify
    // returns the first match.  Discriminate by the S class before falling
    // through to the generic classifier.
    const low5: u32 = head & 0x1F;
    // 1800 (1070): c682ad45 is s5 <- max(s5, s1), signed (kit 613), the peak of the scan before a scaled
    // pass.  Only that word.
    if (bundle.len == 1 and head == 0xC682AD45) {
        state.s[5] = peak1800(state);
        return;
    }
    // 1125, 1126: c0400668 changes no register, p or Y word and falls through (to
    // the next word).  1379 (mk151, mk153): after the e6 count of 00000018 88c00050 800380d9
    // 06000000 it jumps back 8 syllables (to that count) while the count left e6 > 0 (signed 16),
    // with one delay slot run on each taken branch (e6 0 / 1 / 3: 1 / 1 / 3 passes, 0 / 0 / 2 slot
    // runs); 1125's frame, with no count before it, fell through with e6 = 0x1060.  Which p or
    // latch carries the count's flag is OPEN.  Only that word.
    // mk155: after 00023a97 0086ca00 80030300 (e6 <- 0x2F, from a 0x30 field), the loop instead
    // ran 0x30 passes and left e6 = 0xFFFF: that word arms a pass count of e6 + 1, which the
    // branch counts down in place of the e6 test.
    if (bundle.len == 1 and head == 0xC0400668) {
        const in_loop = state.loop1379_count > 0 or state.loop1379_seen;
        const taken = if (state.loop1379_count > 0) blk: {
            state.loop1379_count -= 1;
            break :blk state.loop1379_count > 0;
        } else state.loop1379;
        if (taken) {
            state.pending_jmp_offset = -8;
            state.jump_one_slot = true;
            state.slot1381 = true;
        } else if (in_loop) {
            // 1381: leaving the loop stores the last read once more at e3, without a step (0x31
            // cells from 0x30 passes on silicon; kit 154's slot_nop: 4 cells, e3 + 3).
            state.putY(gpa, state.e[3], state.s[1] & 0xFFFF) catch return RunError.OutOfMemory;
        }
        // 1380 (mk156): p5 ends the loop cleared (1 -> 0, armed or not; no other p moved): written
        // with the branch's decision here, after an e6 count or an arm only (1125's c0400668 alone
        // moved no p).  Which field names p5 is OPEN.
        if (in_loop) state.p[5] = @intFromBool(taken);
        state.loop1379 = false;
        state.loop1379_seen = false;
        return;
    }
    const cnt1379 = bundle.len == 4 and head == 0x00000018 and bundle[1] == 0x88C00050 and bundle[2] == 0x800380D9 and bundle[3] == 0x06000000;
    if (cnt1379) {
        late.set.insert(.cnt1379);
    }
    const arm1379 = bundle.len == 3 and head == 0x00023A97 and bundle[1] == 0x0086CA00 and bundle[2] == 0x80030300;
    if (arm1379) {
        late.set.insert(.arm1379);
    }
    // 1127-1131: 10000016 00000391 61fee001 writes e2 <- e2 - R2 (operands read first)
    // and jumps to q - 5 after two delay bundles if p2 (only p2 of p1..p15 decides); no p
    // moves.  Only that word.
    if (wordsEq(bundle, &.{ 0x10000016, 0x00000391, 0x61FEE001 })) {
        if (state.p[2] != 0) state.pending_jmp_offset = -5;
        state.e[2] = (state.e[2] -% state.r[2]) & 0xFFFF;
        return;
    }
    // 1132, 1133: the x18 words 00000018 c9800020 (004180ee / 002180ee / 000180ee) 0c000101
    // step e6 += 1 and e11 -= 1 and set p2, from p clear and on both seed sets.  Every result
    // was positive, so p2 may be a test on one: other signs are refused.  Only those words.
    if (bundle.len == 4 and bundle[0] == 0x00000018 and bundle[1] == 0xC9800020 and bundle[3] == 0x0C000101 and
        (bundle[2] == 0x004180EE or bundle[2] == 0x002180EE or bundle[2] == 0x000180EE))
    {
        const e6n: u32 = (state.e[6] +% 1) & 0xFFFF;
        const e11n: u32 = (state.e[11] -% 1) & 0xFFFF;
        // 1383 (mk158): the 000180ee word measured e11 down through 0 to negative; its p2 is set
        // in executeSlots' x18_rep defer.
        const c_word = bundle[2] == 0x000180EE;
        if (sx16(e6n) <= 0 or (!c_word and sx16(e11n) <= 0)) return RunError.UnknownForm;
        state.e[6] = e6n;
        state.e[11] = e11n;
        state.p[2] = 1;
        return;
    }
    // 1132, 1133: 300001d6 00a04306 60002103 writes e12 <- e6 + R6 and sets p2; both measured sums were
    // positive.  1726 (ck146): a sum of 0 sets it too, for 00000017 56000180 .. falls through after it; a
    // negative sum is refused.  Only that word.
    if (wordsEq(bundle, &.{ 0x300001D6, 0x00A04306, 0x60002103 })) {
        const v: u32 = (state.e[6] +% state.r[6]) & 0xFFFF;
        if (sx16(v) < 0) return RunError.UnknownForm;
        state.e[12] = v;
        state.p[2] = 1;
        return;
    }
    // 1482 (mk316): cea294d4 0a400759, c0a294b4 42000043's form, reads no stream bit (getb8 after it: 0x12);
    // A7 <- #0x14A6 and s5 <- e2, p1 .. p15 kept on streams 00 / ff and p all 0 / 1.  The X:[A7] <- s5 store
    // (sign-extended 24) and p0 write are unread: OPEN.
    if (wordsEq(bundle, &.{ 0xCEA294D4, 0x0A400759 })) {
        try state.putX(gpa, state.readA(7), sx16To24(state.s[5] & 0xFFFF));
        state.s[5] = state.e[2];
        state.setA(7, 0x14A6);
        return;
    }
    // 1132, 1133: e848e1ac, ragu0c with R dest 13 and slot 2: R13 <- A14 - R4 (fn 3)
    // and p2 <- the result > 0 signed, 0's taken from execRagu0c's own compare (1725: R13 = 0xC
    // gives p2 = 1 in ck146; 1132's results were negative).
    if (bundle.len == 1 and head == 0xE848E1AC) {
        const v: u32 = aguXrEval(3, state.readA(14), state.r[4]) & 0xFFFF;
        state.r[13] = v;
        state.p[2] = @intFromBool(sx16(v) > 0);
        return;
    }
    // 1134, 1135: 3801e017 00003d90 61ff2004 steps R7 -= 0x3C (measured from 0x3007
    // only) and jumps to q - 4 on p2 (p1, p3, p4 alone fall through, p5..p15 alone unrun; all
    // clear falls through).  Delay slots unmeasured: fact 94's two.  Only that word.
    if (wordsEq(bundle, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 })) {
        state.r[7] = (state.r[7] -% 0x3C) & 0xFFFF;
        if (state.p[2] != 0) state.pending_jmp_offset = -4;
        return;
    }
    // 1136, 1137: 00000ff9 00240000 17010993 04000000 loads e2 <- 0x7F, steps e9 -= 1
    // and writes p2 <- (new e9 > 0, signed 16), the loop counter 10000016 00000391 61fee001's jump reads.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 })) {
        const e9n: u32 = (state.e[9] -% 1) & 0xFFFF;
        state.e[2] = 0x7F;
        state.e[9] = e9n;
        state.p[2] = @intFromBool(sx16(e9n) > 0);
        return;
    }
    // 1138, 1140: the 7-syllable word below clears s4, s6, s7, A4 and R9, writes e2 <- e3 - 1 and
    // sets p9, on both seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 })) {
        state.e[2] = (state.e[3] -% 1) & 0xFFFF;
        state.s[4] = 0;
        state.s[6] = 0;
        state.s[7] = 0;
        state.setA(4, 0);
        state.r[9] = 0;
        state.p[9] = 1;
        return;
    }
    // 1138, 1140: 40171012 2bad8cd2 copies R8 into s4, e8 and R13 and sets p5.  Both
    // measured R8 were positive; how s takes a negative one is OPEN, so that is refused.
    if (wordsEq(bundle, &.{ 0x40171012, 0x2BAD8CD2 })) {
        const v: u32 = state.r[8] & 0xFFFF;
        if (v & 0x8000 != 0) return RunError.UnknownForm;
        state.s[4] = v;
        state.e[8] = v;
        state.r[13] = v;
        state.p[5] = 1;
        return;
    }
    // 1142, 1143: the x00 bundle below jumps to q + 0x6EF on p3 (relative: W 0x2000 and 0x2100;
    // only p3 of p1..p8 alone takes it; delay slots unmeasured, fact 94's two); clears s1, s4,
    // s6 and e6; s8 <- low 16 bits of s7 * s8 and s7 <- bits 31:24 of it (both seed sets
    // positive); p1 <- 1, p8 <- 0.  1145: R8 and e1 <- Y:[0] (the R slot's index-0 read, 516;
    // 3 and 0x5A5B stored just before were read back).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 })) {
        const y0: u32 = (state.getY(0) orelse 0) & 0xFFFF;
        const a: u64 = state.s[7] & M24;
        const b: u64 = state.s[8] & M24;
        if (a & 0x800000 != 0 or b & 0x800000 != 0) return RunError.UnknownForm;
        const prod: u64 = a * b;
        if (state.p[3] != 0) state.pending_jmp_offset = 0x6EF;
        state.s[1] = 0;
        state.s[4] = 0;
        state.s[6] = 0;
        state.e[6] = 0;
        state.s[8] = @intCast(prod & 0xFFFF);
        state.s[7] = @intCast((prod >> 24) & 0xFF);
        state.e[1] = y0;
        state.r[8] = y0;
        state.p[1] = 1;
        state.p[8] = 0;
        return;
    }
    // 1398 (mk177): 00000016 01181848 80012800 clears R3; every other s / e / R / A and p kept, with p all
    // clear, all set and the program's.  A Y / X side effect is OPEN. 1399 (mk178): it also jumps to q + 0x94
    // after two slots when p9 is set (p all set took it, p all clear and x17's p with p9 clear did not;
    // silicon's program p differs only in p9 and lands at 60156610 4014012a).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000016, 0x01181848, 0x80012800 })) {
        state.r[3] = 0;
        if (state.p[9] != 0) state.pending_jmp_offset = 0x94;
        return;
    }
    // 1126: 00000016 54640000 4002e740 clears e6 and R7.  1388 (mk161): it also sets p1, from any
    // e6 (0x13CE, 0, 0x8000), R7 (0x3007, 0) and p (all set, all clear); no other p moves.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00000016, 0x54640000, 0x4002E740 })) {
        // 1721 (kits 579, 582): p1 is R1 >= A10 (signed 16), kit 161's frame had it so.
        state.p[1] = @intFromBool(sx16(state.r[1]) >= sx16(state.readA(10)));
        state.e[6] = 0;
        state.r[7] = 0;
        return;
    }
    // 1088, 1090, 1102, 1105, 1107, 1108: head & 0xFFF07E1F == 0x8010200B is A<head[19:15]> <-
    // Y:[e<head[8:5]>] (16 bits, e and the other A kept).  Measured for A1..A15 through e1, e2, e3, e6, e7,
    // e9, e12.  1134: e13 too (one word loads A9 <- Y:[e13] = 0xE20D; why 1108 read something else is OPEN).
    // 1118: A16 through e1 (read back by stx A16); A18+ and A16 / A17 through another e stay refused.  1481:
    // 8018a02b, A17 through e1, is admitted on the 5-bit field 1118 showed (not measured on its own).
    if (bundle.len == 1 and head & 0xFFF07E1F == 0x8010200B) {
        const dest: u32 = (head >> 15) & 0x1F;
        const src: u32 = (head >> 5) & 0xF;
        const src_ok = switch (src) {
            1, 2, 3, 6, 7, 9, 12, 13 => true,
            else => false,
        };
        if (dest == 0 or dest > 17 or (dest >= 16 and src != 1) or !src_ok) return RunError.UnknownForm;
        state.setA(dest, (state.getY(state.e[src]) orelse 0) & 0xFFFF);
        return;
    }
    // 1101, 1104: 00000010 a0064240 decrements e2 and writes p1 <- (new e2 > 0, signed
    // 16): 1 -> 0 clears p1, 0 -> 0xFFFF clears it.  Only that word.
    if (bundle.len == 2 and head == 0x00000010 and bundle[1] == 0xA0064240) {
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
        return;
    }
    // 1113: 00200018 40030030 00028055 00000000 counts e5 down, sets p3 <- (new e5 > 0,
    // signed 16) and s1 <- 0, the 1110 counter writing p3.  Only that word.
    if (bundle.len == 4 and head == 0x00200018 and bundle[1] == 0x40030030 and bundle[2] == 0x00028055 and bundle[3] == 0) {
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[3] = @intFromBool(sx16(state.e[5]) > 0);
        state.s[1] = 0;
        return;
    }
    // 1114: 80025416 01180019 80004000 jumps q + 32 after two delay bundles on p3 only (p1, p2, p5, p9, p14,
    // p15 inert), not unconditionally as 917's S1[8:5] = 0 reads.  The field holding 3 is not separated
    // (S1[22:19] fits it and 917's word).  1491 (sweep of 8014206b .. 9ca07fd3 20000a03, 80025416 01180019
    // ..): with p3 clear it writes e3 <- 0x12A0, its h[20:5], whatever e3, e0 and R4 held; nothing else
    // moved.  Taken, it is given the same write (INFERRED: a run's band count loads through e3 in the
    // second slot).  Only that word.
    if (bundle.len == 3 and head == 0x80025416 and bundle[1] == 0x01180019 and bundle[2] == 0x80004000) {
        if (state.p[3] != 0) {
            state.pending_jmp_offset = 32;
        }
        state.e[3] = (head >> 5) & 0xFFFF;
        return;
    }
    // 1074, 1107: c923016d writes p2 <- (s4 <= 0, signed 16) and nothing else; s6, the
    // e family and the other p do not feed it.  Only that word.
    if (bundle.len == 1 and head == 0xC923016D) {
        state.p[2] = @intFromBool(sx16(state.s[4]) <= 0);
        return;
    }
    // 1107, 1809: 3e240c74 db320d2c loads s8 <- Y:[e3] << 8 and sets e6 <- e3 + 1; fact 105's
    // 0xB600 was this load on other seeds.  1107 read the low 16 bits only; the top byte is the
    // twiddle's, without which packet 4's two middle samples are 0.  Only that word.
    if (bundle.len == 2 and head == 0x3E240C74 and bundle[1] == 0xDB320D2C) {
        state.s[8] = y8_1610(state, state.e[3]);
        state.e[6] = (state.e[3] +% 1) & 0xFFFF;
        return;
    }
    // 1336 (mk101, mk101b, mk102, mk103): 9c034359 00080595 52000110 0000002c (x19 classes
    // (0, 2, 0)) lets q + 4 .. q + 0x1B run once (a bundle starting there and running past
    // completes; one starting at q + 0x1C does not), then the core stalls: in kits for good
    // (stream fed or not, R8 / e8 / s8 0 or 3, an x02 at the end), while a longer program went on
    // past it.  What releases it is OPEN; x17 runs on, as that program did.  1340 (mk105-mk109): the
    // word itself writes s5 <- s5 + s9, p10 <- 1 and A<2 * S1[2:0] + h[31]> = A11 <- #h[20:5] =
    // 0x1A1A (the next bundle's X:[A11] load then read that cell), s9 left alone; with it in
    // front, a longer program's counted jump (1337) ran its full count.  Only that word.
    if (bundle.len == 4 and head == 0x9C034359 and bundle[1] == 0x00080595 and bundle[2] == 0x52000110 and bundle[3] == 0x0000002C) {
        state.s[5] = (state.s[5] +% state.s[9]) & M24;
        state.p[10] = 1;
        state.setA(11, (head >> 5) & 0xFFFF);
        return;
    }
    // 1801 (1072, ck167): 078081d5 c40aa800 is s1 <- |s1|, e5 <- e5 - 1, p2 <- (new e5 > 0), the scan
    // loop's count one ahead of its loads (silicon leaves with e5 = -1 after 0x400 of them).  1072
    // read it as an endless hardware loop: alone it never comes back (kit 614 too), which this does not
    // explain; run whole, the scan leaves every register as here (kit 614, 1 to 7 words).  Only that word.
    if (bundle.len == 2 and head == 0x078081D5 and bundle[1] == 0xC40AA800) {
        state.s[1] = @abs(sx24(state.s[1])) & M24;
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[2] = @intFromBool(sx16(state.e[5]) > 0);
        return;
    }
    if (low5 == 0x10 and bundle.len >= 2) {
        // 1317 (mk83): 3034c0b0 4ca60008 writes R6 <- 0 and A1 <- 0 and leaves p2 / p3 (the ystm
        // path cleared them and loaded A1 from Y); that Y cell and the old A1 do not feed it.  A Y store beside it is unmeasured.  Only that word.
        // 1372: it also writes its address e<h[8:5]> = e5 <- y + i = R6 + 0x83 (fn h[20:17] = 10,
        // R6 read before its clear; silicon e5 0x13CB -> 0x144E), as 1360's ystm wrote y - i.
        if (head == 0x3034C0B0 and bundle[1] == 0x4CA60008) {
            state.e[5] = (state.r[6] +% 0x83) & 0xFFFF;
            state.r[6] = 0;
            state.setA(1, 0);
            return;
        }
        // 1060: 00400010 65660013, any p: e2 <- Y:[e2], s2 <- X:[A12].  Only that word.
        if (head == 0x00400010 and bundle[1] == 0x65660013) {
            const y: u32 = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
            const x: u32 = (state.readX(state.readA(12)) orelse 0) & M24;
            state.e[2] = y;
            state.s[2] = x;
            return;
        }
        // 1061, 1106: 00144610 401401e0, any p: e3 <- R2 + 0x1E00 (1061's frames
        // seeded R2 = 0x3002, hence 0x4E02 there; e3 itself and R3 do not feed it).  Only that word.
        if (head == 0x00144610 and bundle[1] == 0x401401E0) {
            state.e[3] = (state.r[2] +% 0x1E00) & 0xFFFF;
            return;
        }
        // mk65: 42029050 / 42029030 / 42029070 with 60248100 / 60248080 / 60248180 load A<h[29:25]> =
        // A1 <- #h[20:5] (0x1482 / 0x1481 / 0x1483, whatever A1 held) and clear s<S2[8:7]> (s2 / s1 /
        // s3), nothing else.  Only those three words.
        if ((head == 0x42029050 and bundle[1] == 0x60248100) or (head == 0x42029030 and bundle[1] == 0x60248080) or
            (head == 0x42029070 and bundle[1] == 0x60248180))
        {
            state.setA((head >> 25) & 0x1F, (head >> 5) & 0xFFFF);
            state.s[(bundle[1] >> 7) & 3] = 0;
            return;
        }
        // 1272: two words measured whole, any p: 00200010 60848030 (a class-011 pair) leaves
        // s1 = 0 and e6 = 0; 00000010 a0062220 (class-101 agu10r) leaves e1 = old e1 - 1.
        if (head == 0x00200010 and bundle[1] == 0x60848030) {
            try execPair(gpa, state, bundle);
            state.s[1] = 0;
            state.e[6] = 0;
            return;
        }
        // 1320 (mk86): 00400010 a0076560 leaves e11 = old e11 - 1, as
        // 1272's sibling does e1.  Only that word.
        if (head == 0x00400010 and bundle[1] == 0xA0076560) {
            const e11: u32 = (state.e[11] -% 1) & 0xFFFF;
            try execAgu10r(gpa, state, bundle);
            state.e[11] = e11;
            return;
        }
        if (head == 0x00000010 and bundle[1] == 0xA0062220) {
            const e1: u32 = (state.e[1] -% 1) & 0xFFFF;
            try execAgu10r(gpa, state, bundle);
            state.e[1] = e1;
            return;
        }
        // 1396 (mk173): 80000010 30f87c05 (h[31] set, a class-001 second with S[14] = 1, which ldi2 refuses)
        // jumps to q + 4 * sext14(S[13:0]) + 2 = q - 0xFEA after two slots, with x17's p at 80000010 30f87c05
        // (p_prog only; kit 172 had it miss every other pad too). 966's rule without the + 2; whether the + 2
        // holds for 966's words is OPEN.  Any other effect is OPEN.  Only that word.  1505 (mk357): it also
        // stores s7 to Y:[e8], any p, e8 unmoved (Y:0x904 <- 0x723, the s7 seed): the packet-0 Y:0x13BA <- 1.
        if (head == 0x80000010 and bundle[1] == 0x30F87C05) {
            state.pending_jmp_offset = (@as(i32, @bitCast(bundle[1] << 18)) >> 18) * 4 + 2;
            state.putY(gpa, state.e[8], state.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
            return;
        }
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        if (s_class == 0b101) return execAgu10r(gpa, state, bundle);
        if (s_class == 0b001) return execLdi2(gpa, state, bundle);
        if (s_class == 0b011) {
            const s7: u32 = (bundle[1] >> 7) & 1;
            if (s7 == 1) return execXld10(gpa, state, bundle);
            return execPair(gpa, state, bundle);
        }
        if (s_class == 0b111) return execYld10(gpa, state, bundle);
        if (s_class == 0b110) return execEalu(gpa, state, bundle);
        if (s_class == 0b000) return execBcc(gpa, state, bundle);
        if (s_class == 0b100) return execX10Alu(state, bundle);
        if (s_class == 0b010) return execYstm(gpa, state, bundle);
    }
    if (low5 == 0x14 and bundle.len >= 2 and (bundle[1] >> 25) & 1 == 1) {
        // ypair class 110 admits head[31:29] 0-3 (616); head[31] = 1 leaves the s write undone
        // and the rest is unmeasured: refused.  Class 111 and yagu keep head[31:29] 0 / 2.
        if (bundle[1] >> 29 == 0b110) {
            if (head >> 31 == 1) return RunError.UnknownForm;
            return execYpair(state, bundle);
        }
        // 891: head class 010 with a class-000 second and S[28:25] = 5 is its own A / s form;
        // ytst keeps the rest.
        if (head >> 29 == 0b010 and bundle[1] >> 29 == 0 and (bundle[1] >> 25) & 0xF == 5) return execX14A(gpa, state, bundle);
        if (head & 0xA0000000 == 0) {
            if (bundle[1] >> 29 == 0b100) return execYagu(state, bundle);
            if (bundle[1] >> 30 == 0b11) return execYpair(state, bundle);
        }
    }
    // 1077: 9ca00012 a0000003 changes no register in any frame; the x12 AGU rule wrote
    // A6 <- 0 for it.  Only that word.
    if (bundle.len == 2 and head == 0x9CA00012 and bundle[1] == 0xA0000003) return;
    // 1081: 9c406012 a0000003 A7 <- A7 + R3 (16 bits), not the x12 AGU rule's A6 <- 0.
    // Only that word.
    if (bundle.len == 2 and head == 0x9C406012 and bundle[1] == 0xA0000003) {
        state.setA(7, (state.a[7] +% state.r[3]) & 0xFFFF);
        return;
    }
    // 1082, 1087: 0680000e 20156200 s2 <- s2 >> 1 (arithmetic: 0x8000 gives 0xC000
    // in the 16 bits read back), s4 <- 0.  Only that word.
    if (bundle.len == 2 and head == 0x0680000E and bundle[1] == 0x20156200) {
        const v: u32 = @as(u32, @bitCast(sx24(state.s[2]) >> 1)) & M24;
        state.s[2] = v;
        state.s[4] = 0;
        return;
    }
    // 1368: 2bc00012 72080000 (a class-011 second, whose x12 AGU slots all name index 0) runs as
    // tst: it cleared p<S[28:25]> = p9 under cond 30 with A<head[29:26]> = A10 = 0 in a longer
    // program.  618's 2bc000b2 72080001 (same shape) is an AGU: only that word.
    if (bundle.len == 2 and head == 0x2BC00012 and bundle[1] == 0x72080000) return execTst(state, bundle);
    if (low5 == 0x12 and bundle.len == 2 and bundle[1] & 0xE1F00000 == 0x20000000 and (bundle[1] >> 19) & 1 == 1) {
        return execTst(state, bundle);
    }
    if (low5 == 0x0A and (head >> 30) & 1 == 1 and (head >> 20) & 3 == 3) return execPar(gpa, state, head);
    // 889: class-0A words with [30] = 1 and ldy's enable [9] clear read z ([30] = 0 wedges).
    if (low5 == 0x0A and bundle.len == 1 and (head >> 30) & 1 == 1 and (head >> 9) & 1 == 0) return execZmv(state, head);
    if (low5 == 0x14 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        if (s_class == 0b001) return execXst(gpa, state, bundle);
        if (s_class == 0b000) return execYtst(gpa, state, bundle);
        if (s_class == 0b101) return execYrm(gpa, state, bundle);
        if (s_class == 0b010) return execPc14(gpa, state, bundle);
        // 1251: 26a08694 9203a100 (class-100 second) writes s<h[24:21]> = s5 <- R<S[16:13]> = R13,
        // 16 bits, zero-extended; nothing else.  Only that word.
        if (head == 0x26A08694 and bundle[1] == 0x9203A100) {
            state.s[5] = state.r[13] & 0xFFFF;
            return;
        }
        // 486: a class-011 second with S[28:27] = 10 writes the immediate unconditionally.
        if (s_class == 0b011 and (bundle[1] >> 27) & 3 == 2 and pc14C3PMeasured(bundle)) return execPc14(gpa, state, bundle);
    }
    if (low5 == 0x12 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        // S class 011 runs as 001 (618).
        if (s_class == 0b001 or s_class == 0b011) {
            // 1521: with S[19] set the bundle is also a tst: p<S[28:25]> <- cond h[25:21] of A<h[29:26]> -
            // S[5:3], A read before the AGU writes (census and kits: 0bcd20b2 23b80068 p1, 0bc000d2 2af80388
            // / 0bc00192 2af80388 / 0bcd20b2 2bb80388 p5, 0bcdb552 36180068 p11, 27c401f2 p1 set under cond
            // 30; 2be00132 24980000 p2, 236c8672 p3, 23a00032 p1 clear under conds 31, 27, 29).
            const tst_p: u32 = if ((bundle[1] >> 19) & 1 == 1) (bundle[1] >> 25) & 0xF else 0;
            const cond = tst_p != 0 and tstCondOf(state, bundle);
            // 1538, 1728: S[20:19] = 10 is a tst too, against R<h[16:13]> in the constant's place, read
            // before the AGU writes.  2ba021f2 24900000 sets p2 = A10 <= R1 (1 in both seed frames, 0 on the
            // first of two sections); 1fa4f332 28100000 p4 = A7 <= R7 (kit 389: 1 for A7 = 0, 1, 5 and 0x8000
            // beside R7 = 0x3007).
            const set_p: u32 = if ((bundle[1] >> 19) & 3 == 2) (bundle[1] >> 25) & 0xF else 0;
            const cond_r = set_p != 0 and tstCond(@intCast((head >> 21) & 0x1F), @truncate(state.readA((head >> 26) & 0xF) -% state.r[(head >> 13) & 0xF]));
            try execX12Agu(gpa, state, bundle);
            if (tst_p != 0) state.p[tst_p] = @intFromBool(cond);
            if (set_p != 0) state.p[set_p] = @intFromBool(cond_r);
            return;
        }
        // S class 111 runs as 101 (fact 551).
        if (s_class == 0b101 or s_class == 0b111) return execX12Aset(gpa, state, bundle);
    }
    if (low5 == 0x0B) {
        const high3: u32 = (head >> 29) & 0x7;
        if (high3 == 0b010 or high3 == 0b011) return execJmp(gpa, state, head);
        if (high3 == 0b001 and (head >> 19) & 1 == 1) return execPlog(gpa, state, head);
        if (high3 == 0b100 or high3 == 0b101) return execAset0b(state, head);
    }
    // jr2 (302, 303, 617): 0x11 + a class-100 second with w1[23:21] = 001.
    // 1386 (mk160): c0903c51 20200003 stores Y:[e1] <- s3 and moves no register.  Only that word.
    if (bundle.len == 2 and head == 0xC0903C51 and bundle[1] == 0x20200003) {
        state.putY(gpa, state.e[1], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        return;
    }
    if (low5 == 0x11 and bundle.len == 2 and bundle[1] >> 29 == 0b100 and (bundle[1] >> 21) & 7 == 1) return execJr2(gpa, state, bundle);
    // The class-05 ALU word with its [25:19] modifiers (fact 65-67).
    if (low5 == 0x05 and (head >> 30) == 1) return execAlu(gpa, state, head);
    // ptst at class 011: head[29] is the dest's bit 3 (fact 219).
    if (low5 == 0x0D and (head >> 29) == 0b011) return execPtst(gpa, state, head);
    // lde with [31] = 1 (fact 280): same fields as class 01x.
    if (low5 == 0x06 and (head >> 30) == 0b11) return execLde(gpa, state, head);
    // lde class 101 (fact 479): e<h[29:26]> <- #h[20:5]; h[29] = 1 makes it e8..e15.
    // The halt-deadline arm is the runner's.
    if (low5 == 0x06 and (head >> 29) == 0b101) return execLde(gpa, state, head);
    // rop at classes 011 and 100 (fact 281, 285): s<[29:26]>. 1581 (kit 437): class 110 is rop too: cc2c2107
    // s3 <- e8 + R1 through AGU10 fn 6 (0x4081 / 0x1A11 under two seed sets).
    if (low5 == 0x07 and ((head >> 29) == 0b011 or (head >> 29) == 0b100 or (head >> 29) == 0b110)) return execRop(gpa, state, head);
    if (low5 == 0x0C and (head >> 31) == 1) return execRagu0c(state, head);
    if (low5 == 0x0F and bundle.len == 2) {
        const w1 = bundle[1];
        if (w1 >> 29 == 0b001 and (head >> 29) != 0b001) return execSte(gpa, state, bundle);
        if (w1 >> 29 == 0b101 and w1 & 0x00500000 == 0x00500000) return execStx0f(gpa, state, bundle);
        if (w1 >> 29 == 0b101) return execRimm(state, bundle);
        // 757: st.y with a class-011 second; the loop head (0x6044800x) keeps its own row.
        if (w1 >> 29 == 0b011 and head >> 29 != 0b001 and head & 0xFFFFFFF0 != 0x60448000) return execSte011(state, bundle);
    }
    if (low5 == 0x08 and (head >> 29) == 0b010 and (head >> 5) & 0x30 == 0x30) {
        return execStk(gpa, state, head);
    }
    // 1244: class 010 with op [10:5] = 0x11 or 0x13 (stk's class, not its 0x30 + k) changed no
    // s, e, R or A, no Y at e1 / e3, cleared no p and did not jump (s field 0 and 5).
    if (low5 == 0x08 and (head >> 29) == 0b010 and ((head >> 5) & 0x3F == 0x11 or (head >> 5) & 0x3F == 0x13)) return;
    // Every measured br has h[31:30] = 00; c0400668 (h[31:30] = 11) read as one jumped
    // +0x800 into the wrong path, so other classes are refused until measured.
    if (low5 == 0x08) {
        if (head >> 30 != 0) return RunError.UnknownForm;
        return execBr(gpa, state, head);
    }
    // 1116: 9c05d7f5 300003e0, the x15Pt form under lut 3 with S[7] = 1: p8 <- NOT p12
    // (p<S[6:3]>; the other source is p0), whatever p8 held; no other p moves.  The e1 <-
    // #h[20:5] write is 860's.  Only that word.
    if (bundle.len == 2 and head == 0x9C05D7F5 and bundle[1] == 0x300003E0) {
        state.e[1] = (head >> 5) & 0xFFFF;
        state.p[8] = 1 - state.p[12];
        return;
    }
    if (low5 == 0x15 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        if (s_class == 0b101) return execX15Alu(gpa, state, bundle);
        if (s_class == 0b001) return execX15Pt(gpa, state, bundle);
    }
    if (low5 == 0x16 and bundle.len >= 3) {
        // 1315 (mk80, mk81): 003801d6 18a82040 a042a100 writes p1 <- !p2 and nothing else visible (two seed sets; p all 1 / all 0; each p cleared alone).  Which
        // fields name p1 and p2 is OPEN.  Only that word.
        // 1390 (mk163): it also writes e2 <- e2 + R10 and R5 <- the same sum (16 bits; 0x1020 +
        // 0x5A31), in any p; no other e or R moves.
        if (head == 0x003801D6 and bundle[1] == 0x18A82040 and bundle[2] == 0xA042A100) {
            const sum: u32 = (state.e[2] +% state.r[10]) & 0xFFFF;
            state.e[2] = sum;
            state.r[5] = sum;
            state.p[1] = @intFromBool(state.p[2] == 0);
            return;
        }
        // 1041: 44029536 00040052 e1a70019 writes A<2 * S1[2:0] + h[31]> = A4 <-
        // #h[20:5] = 0x14A9 and nothing else, in any p.  Only that word is admitted.
        if (head == 0x44029536 and bundle[1] == 0x00040052 and bundle[2] == 0xE1A70019) {
            state.setA(4, (head >> 5) & 0xFFFF);
            return;
        }
        const s2_class: u32 = (bundle[2] >> 29) & 0x7;
        const s2_mode: u32 = (bundle[2] >> 16) & 0x1F;
        const s1_class16: u32 = (bundle[1] >> 29) & 0x7;
        // mk42, mk44: 80025036 01300000 80000000 (S1[20] set) is no call: kits never reached its
        // call target, and a longer program on silicon ran on (923's measured call has S1[20] = 0).  The
        // longer-program readings come from halt probes that can catch a later arrival, so this is
        // provisional.  Only that word.
        if (head == 0x80025036 and bundle[1] == 0x01300000 and bundle[2] == 0x80000000) return;
        if ((bundle[1] >> 21) & 7 == 1 and bundle[2] >> 31 == 1 and (bundle[2] >> 29) & 1 == 0) return x16Call(state, bundle);
        if (s2_class == 0b110 and s1_class16 == 0 and s2_mode <= 7) return execX16Mul(gpa, state, bundle);
        if (s2_class == 0b110 and s1_class16 == 1) return execX16Mac(state, bundle);
        if (s2_class == 0b100) return execX16Agu100(state, bundle);
        if (bundle[1] & 0xFF00FFFF == 0 and bundle[2] & 0xFFF7FFF0 == 0xE0370000) return x16YSave(gpa, state, bundle);
        // 1276: 0002f1b6 40140000 e0376101 (S1[30] set) is the same save: Y:[e1] <- s1, then
        // e1 <- #h[20:5] = 0x178D, under two seed sets.  Only that word.
        if (head == 0x0002F1B6 and bundle[1] == 0x40140000 and bundle[2] == 0xE0376101) return x16YSave(gpa, state, bundle);
        // 783: head[31] with head[30:25] 0x20-0x22, S1 class 000 with S1[18]: the stream read.
        const code16: u32 = (head >> 25) & 0x3F;
        if (s2_class == 0b111 and s1_class16 == 0 and code16 >= 0x20 and code16 <= 0x22 and (bundle[1] >> 18) & 1 == 1 and (head >> 31 == 1 or (head == 0x40000016 and bundle[1] & ~@as(u32, 0xF) == 0x00040000))) return execStreamRead(state, bundle);
        // 778: S1[18] with S2 & 0xE0050000 = 0xE0040000 is b16 under S1 classes other than
        // 000; class 000 keeps x16alu (563, 571 measured bundles match the same pattern).
        if (s2_class == 0b111 and s1_class16 != 0 and ((bundle[1] >> 18) & 1 == 1 and bundle[2] & 0xE0050000 == 0xE0040000)) return execX16B16(gpa, state, bundle);
        if (s1_class16 == 1 and s2_class == 0b111) return execX16B16(gpa, state, bundle);
        // 1039, 1073, 1076: x16 with S1 = 01005000 and p1 = 0 loads s<head[25:21]> <- X:[A<S2[8:4]>]
        // (A kept): s1 / A3, s8 / A13, s3 / A1.  1767: p1 = 1 jumps to q + sx15(S2[23:9]) (-13, -2,
        // -2) after two delay bundles, the load running too, and the load is 24 bits: INFERRED (the
        // frames saw the jump leave, and read 16 bits).  Only those three words.
        if (bundle[1] == 0x01005000 and ((bundle[0] == 0x00200016 and bundle[2] == 0x01FFE638) or
            (bundle[0] == 0x01000016 and bundle[2] == 0x01FFFCD8) or
            (bundle[0] == 0x00600016 and bundle[2] == 0x01FFFC18)))
        {
            const v: u32 = (state.readX(state.readA((bundle[2] >> 4) & 0x1F)) orelse 0) & M24;
            const d: u32 = (bundle[0] >> 21) & 0x1F;
            if (state.p[1] != 0) state.pending_jmp_offset = @as(i32, @bitCast((bundle[2] >> 9) << 17)) >> 17;
            if (d != 0 and d < 16) state.s[d] = v;
            return;
        }
        // 1065, 1084: 00000396 93100008 6609e012: s2 <- e5, s3 <- s3 ^ 1, and on p1 = 1 a
        // jump to q + 0x27 after the two delay bundles (sled: p1 = 0 lands W + 5, p1 = 1 W + 0x27).
        // Whether the writes also run when taken is unmeasured (the taken dump skips s1..s7).
        // Only that word.
        if (bundle[0] == 0x00000396 and bundle[1] == 0x93100008 and bundle[2] == 0x6609E012) {
            const e5: u32 = state.e[5];
            state.s[3] ^= 1;
            state.s[2] = e5;
            if (state.p[1] != 0) state.pending_jmp_offset = 0x27;
            return;
        }
        if (s1_class16 == 0 and s2_class == 0 and (head >> 25) & 3 != 3 and (bundle[2] >> 9) & 0x7FFF != 0) return x16Jump(state, bundle);
        // 1573: the offset-0 form with an X load into s<head[24:21]> (a 3-bundle loop with its
        // two delay slots).
        if (s1_class16 == 0 and s2_class == 0 and (head >> 25) & 3 != 3 and (bundle[2] >> 9) & 0x7FFF == 0 and (head >> 21) & 0xF != 0 and bundle[1] & 0xFFFFFF == 0x005000 and bundle[2] & 0xFFFFFF0F == 8) return x16Jump(state, bundle);
        if (s1_class16 == 0 and s2_class == 0 and (bundle[2] >> 12) & 1 == 1) return execX16Sh(state, bundle);
        if (bundle[0] == 0x00200016 and bundle[1] == 0x42046001 and bundle[2] == 0x40000080) return execX16XsA(state, bundle);
        if (s2_class == 0b010 and (s1_class16 == 0 or (bundle[1] >> 24) & 1 == 1)) return execX16Xs(state, bundle);
        if (s1_class16 == 3 and s2_class == 0b000) return execX16Xld(state, bundle);
        if (s1_class16 == 3 and s2_class == 0b111) return execX16St2(gpa, state, bundle);
        // 1250: S1 class 100 (S1[27:0] = 0x0040000 only) is st2 too: Y:[e1] <- s13, X:[A13] <- s9.
        if (s1_class16 == 4 and bundle[1] & 0x0FFFFFFF == 0x00040000 and s2_class == 0b111) return execX16St2(gpa, state, bundle);
        if (s2_class == 0b101) {
            if (s1_class16 == 0) return execX16Agu2(state, bundle);
            return execX16AguMul(state, bundle);
        }
        // 879: head code 0x0E with S1 mux 110 is its own shape (s / e / A slots).
        if (s1_class16 == 0 and s2_class == 0b111 and code16 == 0x0E and (bundle[1] >> 12) & 7 == 6) return execX16Esa(state, bundle);
        if (s1_class16 == 0 and s2_class == 0b111) return execX16AluX(gpa, state, bundle);
        if (s1_class16 == 0 and s2_class == 0b000) return execX16Ld(state, bundle);
        if (s2_class == 0b011) return execX16Agu(gpa, state, bundle);
        if (s2_class == 0b001) {
            // head[25:11] carrying an ALU05 payload → x16.hd (head-ALU).
            const alu_code: u32 = (head >> 5) & 0x3F;
            const alu_dest: u32 = (head >> 15) & 0xF;
            if (alu_dest != 0 and alu_code != 0) return execX16Hd(gpa, state, bundle);
            return execX16Mul2(gpa, state, bundle);
        }
    }
    if (low5 == 0x13 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        // S class 011 runs as 001 (621).
        if (s_class == 0b001 or s_class == 0b011) return execX13Agu(gpa, state, bundle);
        if (s_class == 0b101) {
            const h13 = bundle[0];
            const code13: u32 = (h13 >> 5) & 0x3F;
            if ((bundle[1] >> 19) & 1 == 1) return execMul13(gpa, state, bundle);
            if (code13 != 0) return execX13St(gpa, state, bundle);
            // mul13 dest field location still open; not yet modelled.
            return RunError.UnknownForm;
        }
    }
    if (low5 == 0x18 and bundle.len >= 4) {
        // 1066: 80a00018 01430001 00028000 0c528000, any p: s5 <- 0, e5 <- e6, A3 <- A5.
        // Only that word.
        if (head == 0x80A00018 and bundle[1] == 0x01430001 and bundle[2] == 0x00028000 and bundle[3] == 0x0C528000) {
            const e6: u32 = state.e[6];
            const a5: u32 = state.readA(5);
            state.s[5] = 0;
            state.e[5] = e6;
            state.setA(3, a5);
            return;
        }
        // 1802 (kit 601): 08200018 80005790 .., 1075's of the scaled pass: s9 <- s12:s11 + 2 * s1 * s4, s7 <-
        // (s7 + s9) / 4.
        if (wordsEq(bundle, &.{ 0x08200018, 0x80005790, 0x00501229, 0xC4742C39 })) {
            const acc: u32 = hi1748(pair1748(state, 12, 11) + mul1748(state.s[1], state.s[4]));
            state.s[7] = quarter1802(sx24(state.s[7]) + sx24(state.s[9]));
            state.s[9] = acc;
            state.s[1] = (state.readX(state.readA(8)) orelse 0) & M24;
            return;
        }
        // 1075: 1e200018 80005aa0 00500e2b c0742c39, any p: s7 <- s12:s11 + 2 * s1 * s5 (1752), s10 <- s7 + s10 (1750),
        // s1 <- X:[A8] (A8 kept), operands read first.  Only that word.
        if (head == 0x1E200018 and bundle[1] == 0x80005AA0 and bundle[2] == 0x00500E2B and bundle[3] == 0xC0742C39) {
            const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
            const acc: u32 = hi1748(pair1748(state, 12, 11) + mul1748(state.s[1], state.s[5]));
            const sum: u32 = add1613(state.s[7], state.s[10]);
            state.s[7] = acc;
            state.s[10] = sum;
            state.s[1] = x;
            return;
        }
        // 1059: 0e000018 6804e800 00040001 81044118, any p: s2 <- s6:s1 + 2 * s2 * s8 (1758),
        // s8 <- s4 >> s3 (1757).  Only that word.
        if (head == 0x0E000018 and bundle[1] == 0x6804E800 and bundle[2] == 0x00040001 and bundle[3] == 0x81044118) {
            state.s[2] = hi1748(pair1748(state, 6, 1) + mul1748(state.s[2], state.s[8]));
            state.s[8] = shift1757(state.s[4], state.s[3]);
            return;
        }
        // 1688 (kit 560): 00600038 80030040 00028048 00000000: s3 <- #1 (head), e2 <- e2 - 1, p4 <- (new e2 >
        // 0, signed 16).  Only that word.
        if (wordsEq(bundle, &.{ 0x00600038, 0x80030040, 0x00028048, 0x00000000 })) {
            state.s[3] = 1;
            state.e[2] = (state.e[2] -% 1) & 0xFFFF;
            state.p[4] = @intFromBool(sx16(state.e[2]) > 0);
            return;
        }
        // 1054: 8e000018 42250831 28110635 ec0781d2, any p: s2 <- s4:s5 + 2 * s2 * s8 (1759), s8 <- s1 >> s3 (1757),
        // e2 <- e6 + 1, e6 <- e3 - 1, A3 <- A15 + 1, operands read first.  Only that word.
        if (head == 0x8E000018 and bundle[1] == 0x42250831 and bundle[2] == 0x28110635 and bundle[3] == 0xEC0781D2) {
            const s2: u32 = hi1748(pair1748(state, 4, 5) + mul1748(state.s[2], state.s[8]));
            const e2: u32 = (state.e[6] +% 1) & 0xFFFF;
            const e6: u32 = (state.e[3] -% 1) & 0xFFFF;
            const a3: u32 = (state.readA(15) +% 1) & 0xFFFF;
            state.s[2] = s2;
            state.s[8] = shift1757(state.s[1], state.s[3]);
            state.e[2] = e2;
            state.e[6] = e6;
            state.setA(3, a3);
            return;
        }
        // 1040: 80800018 80028024 0000a97b 00048100 loads s4 <- X:[A9 + e14] (old
        // values), A9 <- A9 + e14 + 1, e14 <- 0xFFFF and p2 <- 0; no p gate.  Only that word.
        if (head == 0x80800018 and bundle[1] == 0x80028024 and bundle[2] == 0x0000A97B and bundle[3] == 0x00048100) {
            const addr: u32 = (state.readA(9) +% state.e[14]) & 0xFFFF;
            state.s[4] = (state.readX(addr) orelse 0) & M24;
            state.setA(9, (addr +% 1) & 0xFFFF);
            state.e[14] = 0xFFFF;
            state.p[2] = 0;
            return;
        }
        const w3_class: u32 = (bundle[3] >> 29) & 0x7;
        const w1_mode: u32 = (bundle[1] >> 12) & 0x7;
        // Class 110's X store (599) is measured beside the p / multiply slots only.
        const st110 = w3_class == 0b110 and (bundle[2] >> 22) & 3 == 3;
        if (st110 and (((bundle[3] >> 8) & 1) == 1 or w1_mode == 5)) return RunError.UnknownForm;
        if (w3_class == 0b110 and ((bundle[3] >> 8) & 1) == 1) {
            // The class-110 p write and multiply slots run beside the branch (fact 470: own-x18p1 carries
            // w3[8] with branch predicate p0). 1684 (kit 558): the branch reads its p before that write
            // (00000018 002c0000 30006000 c0000100, p3 for both: clear runs on and ends 1, set jumps).
            try execX18Br(gpa, state, bundle);
            try x18PWrite(state, bundle);
            return execX18Mpy(gpa, state, bundle);
        }
        if (w3_class == 0b011 and bundle[3] & 0x101 == 0x100) return execX18Br(gpa, state, bundle);
        if (w3_class == 0b110) {
            // The ALU2 slot reads before the bundle writes, and writes last (527).
            const alu2 = try x18Alu110(state, bundle);
            const st_s: u32 = ((bundle[2] & 1) << 3) | (bundle[1] >> 29);
            const st_old: u32 = state.s[st_s];
            if (w1_mode == 5) {
                // The p write runs beside the X read too (706's word has w1 mode 5).
                try x18PWrite(state, bundle);
                // The multiply beside the X read reads xd before the read sets it (689).
                if ((bundle[2] >> 9) & 0xF != 0 or (bundle[2] >> 24) & 0xF != 0) try execX18Mpy(gpa, state, bundle);
                try execX18Xrd(gpa, state, bundle);
            } else if (bundle[2] != 0) {
                try x18PWrite(state, bundle);
                try execX18Mpy(gpa, state, bundle);
            } else try execX18Imm(gpa, state, bundle);
            if (alu2) |w| state.s[w.dest] = w.value;
            if (st110) {
                // X:[A<w2[21:17]>] <- sx24 s<{w2[0], w1[31:29]}> (599); the old s, and only
                // measured where nothing else in the bundle writes that s.
                if (state.s[st_s] != st_old) return RunError.UnknownForm;
                state.putX(gpa, state.readA((bundle[2] >> 17) & 0x1F), st_old & M24) catch return RunError.OutOfMemory;
            }
            // 345: A<2*w1[3:0] + head[31]> <- #head[20:5]; A31 is not a plain register (649).
            const a110: u32 = 2 * (bundle[1] & 0xF) + (bundle[0] >> 31);
            if (a110 == 31) return RunError.UnknownForm;
            if (a110 != 0) state.setA(a110, (bundle[0] >> 5) & 0xFFFF);
            return;
        }
        // 485, 487: with w2[17], w2[18] and w3[7] all clear a class-000 bundle may stop two
        // slots later or run on (own-x18e2nd-w17 of 180 runs, the template wedges with w3[8]
        // set or clear); no field decides yet.
        if (w3_class == 0b000 and bundle[2] & 0x60000 == 0 and bundle[3] & 0x80 == 0) return RunError.UnknownForm;
        if (w3_class == 0b000) return execX18C0(gpa, state, bundle);
        if (w3_class == 0b100) return execX18C4(gpa, state, bundle);
        if (w3_class == 0b011) return execX18C3(gpa, state, bundle);
        if (w3_class == 0b111) return execX18C7(gpa, state, bundle);
        if (w3_class == 0b101) return execX18C5(gpa, state, bundle);
        if (w3_class == 0b010) return execX18C2(gpa, state, bundle);
        if (w3_class == 0b001) return execX18C1(gpa, state, bundle);
    }
    if (low5 == 0x02 and bundle.len >= 6) {
        // The X store and the immediate/yd R source (fact 513) latch before the mode's
        // slots write and land after them.
        const y_side: u32 = x02YSide(state, bundle) & 0xFFFF;
        const common = try x02Common(state, bundle);
        const handled = try execX02Mode(gpa, state, bundle);
        try common.apply(gpa, state);
        // 1527 (census t1): mode 6 with w5[18] also runs the A slot's yd write, A<w2[21:17]> <- the fresh Y
        // word (00001802 00000000 ..: A1 = R2's word).  Mode 6's A slot otherwise is OPEN. 1541 (kit 389):
        // mode 1 too (00000162 00000000 ..: A2 = s2 = Y:[e7], two seeds, two patterns), with the fresh read
        // w5[12] only: 00000002 00000310 ..'s mode-1 00000002 00000310 00040000 10080000 00000808 c1040800
        // (w5[12] = 0) leaves A2 alone (ck22 at 40229a07).
        const mode: u32 = (bundle[4] >> 11) & 7;
        if ((mode == 6 or mode == 1) and (bundle[5] >> 18) & 1 == 1 and (bundle[5] >> 12) & 1 == 1 and (bundle[2] >> 17) & 0x1F != 0)
            state.setA((bundle[2] >> 17) & 0x1F, y_side);
        // 1314 (mk79): 00a75c02 20000110 00000000 03000000 40021028 e0020604 also loads
        // e2 <- #head[26:11], whatever e2 and s5 held (two seed sets).  Which
        // field names e2 is OPEN.  Only that word.
        if (head == 0x00A75C02 and bundle[1] == 0x20000110 and bundle[2] == 0 and bundle[3] == 0x03000000 and
            bundle[4] == 0x40021028 and bundle[5] == 0xE0020604) state.e[2] = (head >> 11) & 0xFFFF;
        // 1318: 01764c02 00000118 00002000 01800000 00001028 e0020000 also sets p1 <- 1 whatever R2 / R12 hold (four rows from p all 0); s5 <- e3 is x17's own.
        // Only that word.
        if (head == 0x01764C02 and bundle[1] == 0x00000118 and bundle[2] == 0x00002000 and bundle[3] == 0x01800000 and
            bundle[4] == 0x00001028 and bundle[5] == 0xE0020000) state.p[1] = 1;
        if (handled) return;
    }
    // 1056: 00000002 40000110 03060000 100309a3 000a1808 00001e00, any p:
    // s1 <- Y:[e2] << 8 and e2 += 1, A3 += 1, A2 <- A13 + rev(the new A3) (1758).  Only that word.
    if (bundle.len >= 6 and head == 0x00000002 and bundle[1] == 0x40000110 and bundle[2] == 0x03060000 and bundle[3] == 0x100309A3 and bundle[4] == 0x000A1808 and bundle[5] == 0x00001E00) {
        const e2: u32 = state.e[2];
        const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
        state.s[1] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.setA(2, (rev1758(a3, state.r[6]) +% state.a[13]) & 0xFFFF);
        state.setA(3, a3);
        return;
    }
    // 1055: 000000e2 00000110 04402001 13033da3 88d85843 00001e80, any p:
    // s8 <- Y:[e2] << 8 and e2 += 1, s2 <- s2 >> s3 (1757), e6 <- e6 - 1, A15 <- A13 + rev(A3)
    // (1758: kits 598, 601: A3's low R6 bits reversed, the rest kept), operands
    // read first; p1 <- (new e6 > 0, signed 16 bits) (1063).  Only that word.
    if (bundle.len >= 6 and head == 0x000000E2 and bundle[1] == 0x00000110 and bundle[2] == 0x04402001 and bundle[3] == 0x13033DA3 and bundle[4] == 0x88D85843 and bundle[5] == 0x00001E80) {
        const e2: u32 = state.e[2];
        const a15: u32 = (rev1758(state.readA(3), state.r[6]) +% state.readA(13)) & 0xFFFF;
        state.s[8] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.s[2] = shift1757(state.s[2], state.s[3]);
        const e6: u32 = (state.e[6] -% 1) & 0xFFFF;
        state.e[6] = e6;
        state.setA(15, a15);
        state.p[1] = @intFromBool(sx16(e6) > 0);
        return;
    }
    // 1058: c0000003 00002003 01400a42 0000300c 00042a38 00040102, any p:
    // s5:s4 <- 2 * s1 * s2 (1758), s7 <- X:[A15] (A15 kept), A12 += 2, operands
    // read first.  Only that word.
    if (bundle.len >= 6 and head == 0xC0000003 and bundle[1] == 0x00002003 and bundle[2] == 0x01400A42 and bundle[3] == 0x0000300C and bundle[4] == 0x00042A38 and bundle[5] == 0x00040102) {
        const x: u32 = (state.readX(state.readA(15)) orelse 0) & M24;
        put1748(state, 5, 4, mul1748(state.s[1], state.s[2]));
        state.s[7] = x;
        state.setA(12, (state.a[12] +% 2) & 0xFFFF);
        return;
    }
    // 1053: 00000003 2000f300 01580270 10001401 00020818 20900d00, any p: s1 <- 2 * s3 * s8 - s1:s6 (1759),
    // s3 <- e2 + R2, A12 <- A1, A5 <- A1 + 1, operands read first.  Only that word.
    if (bundle.len >= 6 and head == 0x00000003 and bundle[1] == 0x2000F300 and bundle[2] == 0x01580270 and bundle[3] == 0x10001401 and bundle[4] == 0x00020818 and bundle[5] == 0x20900D00) {
        const s1: u32 = hi1748(mul1748(state.s[3], state.s[8]) - pair1748(state, 1, 6));
        const s3: u32 = (state.e[2] +% state.r[2]) & M24;
        const a1: u32 = state.readA(1);
        state.s[1] = s1;
        state.s[3] = s3;
        state.setA(12, a1);
        state.setA(5, (a1 +% 1) & 0xFFFF);
        return;
    }
    // 1124 (1120): this word jumps to q - 0xE8A after two delay bundles in every clean frame;
    // what condition, if any, it tests is OPEN (1120's blocked runs had carried-over state).
    if (wordsEq(bundle, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 })) {
        state.pending_jmp_offset = -0xE8A;
        return;
    }
    // 1119, 1124: this word writes e1 and clears p6 (from any p row and s1..s14), and nothing
    // else.  1492: e1 <- e4 - 1, 1119's 0x103F being the e4 seed 0x1040 less one (zero seeds give
    // 0xFFFF; silicon's 80000019 60004200 .. with e4 2 gave e1 1).
    if (wordsEq(bundle, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 })) {
        state.e[1] = (state.e[4] -% 1) & 0xFFFF;
        state.p[6] = 0;
        return;
    }
    // 1127, 1129: this word jumps to q + 0x123B (w1[30:18], relative: W 0x2000 and 0x2100 both)
    // and loads e6, nothing else moving.  1321: e6 <- R2 + 0x1451 (1127's 0x4453 was the R2
    // seed 0x3002 + 0x1451; R2 = 0, 7 and 0x10 give 0x1451, 0x1458, 0x1461).  Its
    // delay slots are unmeasured: fact 94's two.  Only that word.
    if (wordsEq(bundle, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 })) {
        // 1721 (ck146, kit 582): it jumps when R2 >= A10 only (signed 16), the group loop's end.
        if (sx16(state.r[2]) >= sx16(state.readA(10))) state.pending_jmp_offset = 0x123B;
        state.e[6] = (state.r[2] +% 0x1451) & 0xFFFF;
        return;
    }
    // 1110, 1111: this word jumps to q - 10 on p7 (the x03 layout) and sets e9 <- e2 + R6,
    // A6 += 1, s2 <- 0, operands read first.  Its s1 write is OPEN (kept).  Only that word.
    if (bundle.len == 6 and head == 0x40008003 and bundle[1] == 0x1FD8A348 and bundle[2] == 0x180C0424 and bundle[3] == 0x10000006 and bundle[4] == 0x00000000 and bundle[5] == 0x0195C008) {
        if (state.p[7] != 0) state.pending_jmp_offset = -10;
        state.e[9] = (state.e[2] +% state.r[6]) & 0xFFFF;
        state.setA(6, (state.a[6] +% 1) & 0xFFFF);
        state.s[2] = 0;
        return;
    }
    // 1695 (kit 560): 00000003 60180002 18108000 49000008 00004829 201d0000 is 00000003 60000002 ..'s word
    // with the jump at + 6 (00000003 60300002 ..'s is + 0xC) and s5 <- e9 beside it.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000003, 0x60180002, 0x18108000, 0x49000008, 0x00004829, 0x201D0000 })) {
        const e9 = state.e[9];
        try executeBundle(gpa, state, &.{ 0x00000003, 0x60180002, 0x18108000, 0x01000008, 0x00004001, 0x001D0000 });
        state.s[5] = @intCast(sx16To24(e9));
        return;
    }
    if (low5 == 0x03 and bundle.len >= 6) {
        try x03CondJump(state, bundle);
        // 1675 (kit 549, retracting 1325's single slot): 0d5001c3 00240040 18190000 00000000 00000000
        // 80008030 (jump +9 on p2 set) runs two delay bundles like the others.  In the slot of a taken jump
        // (4862ac2b) its second is the first bundle at that jump's target.
        try x03RYRead(state, bundle);
        const w4_mode: u32 = (bundle[4] >> 11) & 0x7;
        if (w4_mode == 5) {
            // The repeat class w2[31:29] = 011 runs the MAC row once and hangs later (673).
            if (bundle[2] >> 29 == 3) return RunError.UnknownForm;
            // The product low half runs beside the Xrd path (603), reading before it writes.
            if ((bundle[4] >> 7) & 0xF != 0 and (bundle[5] >> 6) & 1 == 1) return RunError.UnknownForm;
            // The w2[12:9] high dest is live here too (604, 605).
            const phi = try x03ProductHigh(state, bundle);
            const plo = try x03ProductLow(state, bundle);
            // 1238: with w5[19:18] = 2 or 3 (the tap's own is 1) and head[31:30] = 3 the tap
            // loaded X:[A1], not A<{w1[2:0], head[31:30]}>: refused.
            if ((bundle[5] >> 18) & 3 > 1 and head >> 30 != 0) return RunError.UnknownForm;
            // 1238: the head's ALU slot (x03.alu's fields) runs beside the tap, reading first.
            const alu = try x03AluValue(state, bundle);
            const e_pre = state.e;
            try execX03Xrd(gpa, state, bundle);
            try execX03Agu(gpa, state, bundle, e_pre);
            // 1157, 1158: p<w2[16:13]> <- 1 whatever the operands (A6 <- A14 + 0 with A14 = 0,
            // = A6, > 0, < 0; w2[16:13] = 5 moved it to p5).  Measured on that agu word only.
            const pd: u32 = (bundle[2] >> 13) & 0xF;
            if (pd != 0) state.p[pd] = 1;
            if (phi) |w| state.s[w.dest] = w.value;
            if (plo) |w| state.s[w.dest] = w.value;
            if (alu) |w| state.s[w.dest] = w.value;
            return;
        }
        if (w4_mode == 0) {
            try execX03Mode0(gpa, state, bundle);
            // w3[31] is the counter's index bit, not a repeat (679): one pass.  Loops are
            // x03CondJump's jumps.  With w2[28] = 1 the X store post-increments its A on every
            // pass (675, 679); the field is not separated from the jump.  The step is agu_xr
            // fn w2[26:22] with r = R<w5[25:22]>: 0 x + 1, 1 x - 1, 2 x + r, 3 x - r (741).
            if ((bundle[2] >> 28) & 1 == 1 and ((bundle[5] >> 18) & 3) == 3) {
                const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
                if (fn_op > 3) return RunError.UnknownForm;
                const ai = x03AIndex(bundle);
                state.setA(ai, aguXrEval(fn_op, state.a[ai], state.r[(bundle[5] >> 22) & 0xF]));
            }
            return;
        }
        // Y path (w5[21] = 1): the read enters the 24-bit lane as D << 8;
        // mux 011 takes lane[15:0], mux 100 lane[16:1] (fact 236).
        // With w5[1] = 0 and w5[21] = 0 the lane takes yd instead of a fresh read (565).
        const yd_lane = (bundle[5] >> 1) & 1 == 0 and (bundle[5] >> 21) & 1 == 0;
        if ((w4_mode == 3 or w4_mode == 4) and ((bundle[5] >> 21) & 1 == 1 or yd_lane)) {
            const dest_s: u32 = (bundle[4] >> 3) & 0xF;
            const src_e: u32 = (bundle[3] >> 27) & 0xF;
            const d: u32 = (if (yd_lane) state.yd else state.getY(state.e[src_e]) orelse 0) & 0xFFFF;
            state.yd = d;
            const lane: u32 = (d << 8) & M24;
            const v: u32 = if (w4_mode == 3) lane & 0xFFFF else (lane >> 1) & 0xFFFF;
            if (dest_s != 0) state.s[dest_s] = v;
            return;
        }
        // w4 mux 001 / 010 with w5[29:28] = 11: s<w4[6:3]> <- Y:[e<w3[30:27]>] with w5[21],
        // else yd (602, 565's rule).  The fresh read sets yd (after 602).
        if ((w4_mode == 1 or w4_mode == 2) and ((bundle[5] >> 28) & 0x3) == 0b11) {
            const dest_s: u32 = (bundle[4] >> 3) & 0xF;
            const fresh = (bundle[5] >> 21) & 1 == 1;
            const v: u32 = if (fresh) (state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0) & 0xFFFF else state.yd;
            if (fresh) state.yd = v;
            if (dest_s != 0) state.s[dest_s] = v;
            return;
        }
        // w4 mux 001 / 010 with w5[29:28] = 10: s<w4[6:3]> <- e<w3[30:27]>, or e<w3[26:23]>
        // with w1[8] (fact 190 / own-x03esrc; 519, 2 of 3 rows).
        if ((w4_mode == 1 or w4_mode == 2) and ((bundle[5] >> 28) & 0x3) == 0b10) {
            const dest_s: u32 = (bundle[4] >> 3) & 0xF;
            const alt = (bundle[1] >> 8) & 1 == 1;
            const src_e: u32 = if (alt) (bundle[3] >> 23) & 0xF else (bundle[3] >> 27) & 0xF;
            // 519: w1[8] with index 0 read 0x3422, not e0 (OPEN)
            if (alt and src_e == 0) return RunError.UnknownForm;
            if (dest_s != 0) state.s[dest_s] = state.e[src_e];
            return;
        }
    }
    // 0x01's head[31] is inert and head[30:27] is its R slot's y index (fact 320).
    if ((low5 == 0x00 or low5 == 0x01) and bundle.len == 7) {
        try execX00(gpa, state, bundle);
        // 1223: the x01 words with w3 = 0x000280A0, w4 = 0x00040002 (norm, selneg) also step
        // A5 by 2 (0x7FFE -> 0x8000, no wrap).  Which syllable does it is not isolated.
        if (low5 == 0x01 and bundle[3] == 0x000280A0 and bundle[4] == 0x00040002) state.setA(5, state.readA(5) +% 2);
        return;
    }
    if (low5 == 0x04 and bundle.len >= 6) {
        // 1044: a0000004 00000582 00060000 00280003 00102828 09404000, any p: s5 <- X:[A8] (A8 kept), e5 <-
        // R4, A3 <- A3 + 1, R5 <- the new A3, operands read first.  Only that word is admitted. 1802 (kit
        // 609): a0000004 00000582 .., the scaled pass's: s4 for s5 and R3 for R5.
        if (wordsEq(bundle, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00180003, 0x00102820, 0x09404000 })) {
            const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
            const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
            state.s[4] = x;
            state.e[5] = state.r[4];
            state.setA(3, a3);
            state.r[3] = a3;
            return;
        }
        if (head == 0xA0000004 and bundle[1] == 0x00000582 and bundle[2] == 0x00060000 and bundle[3] == 0x00280003 and bundle[4] == 0x00102828 and bundle[5] == 0x09404000) {
            const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
            const r4: u32 = state.r[4];
            const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
            state.s[5] = x;
            state.e[5] = r4;
            state.setA(3, a3);
            state.r[5] = a3;
            return;
        }
        return execX04Agu(gpa, state, bundle);
    }
    if (low5 == 0x0E and bundle.len >= 2) {
        if (head >> 31 == 1) return execLd0e(gpa, state, bundle);
        if ((head >> 25) & 0x3F == 0x23) return execPsel(gpa, state, bundle);
        return execX0E(state, bundle);
    }

    const f = isa.classify(head) orelse return RunError.UnknownForm;

    const fi = (@intFromPtr(f) - @intFromPtr(isa.forms.ptr)) / @sizeOf(isa.Form);
    const run = form_handlers[fi] orelse return RunError.UnknownForm;
    return run(gpa, state, bundle);
}

/// pc14, low5 0x14 with a class-010 second and S[25] (fact 107, 380, 381, 464), or a
/// class-011 second with mux 10 (486) whose p write is measured (487):
/// p<S[7:4]> <- cond(group h[28:25], code S[11:8]) of v = mode S[14:12] applied to
/// a = s<S[22:19]> (read before the s write); s<h[24:21]> <- by S[28:27]: 00 the bundle's own
/// condition negated (478, not 107's 0), 01/10 the immediate h[20:5], 11 refused.  Unmeasured
/// (group, code) cells are refused.
fn execPc14(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const h = bundle[0];
    const sw = bundle[1];
    const p_dest: u32 = (sw >> 4) & 0xF;
    const c: u32 = (sw >> 8) & 0xF;
    const g: u32 = (h >> 25) & 0xF;
    const v = pc14Operand((sw >> 12) & 7, state.s[(sw >> 19) & 0xF]);
    const bit = try pc14Cond(g, c, v);
    const s_dest: u32 = (h >> 21) & 0xF;
    if (s_dest != 0) {
        const src: u32 = (sw >> 27) & 3;
        if (src == 3) return RunError.UnknownForm;
        state.s[s_dest] = if (src == 0) @intFromBool(bit == 0) else (h >> 5) & 0xFFFF;
    }
    if (p_dest != 0) state.p[p_dest] = bit;
    // 1391 (mk164): c0a294b4 with 42000043 / 42000042 also writes A<2 * S[2:0] + h[31]> (A7 / A5)
    // <- #h[20:5] = 0x14A5, in any p; no other A moves.  Whether other pc14 words carry it is
    // OPEN.  Only those words.
    if (h == 0xC0A294B4 and (sw == 0x42000043 or sw == 0x42000042)) state.setA(2 * (sw & 7) + (h >> 31), (h >> 5) & 0xFFFF);
}

/// A class-011 pc14's p write is measured only for group 0 code 0, which sets it (487: the
/// measured pair sets p6 from 0 and from 1).
fn pc14C3PMeasured(bundle: []const u32) bool {
    if ((bundle[1] >> 4) & 0xF == 0) return true;
    // 1275: 16604014 72182cb0 (group 11, code 12 into p11, mode 2) wrote s3 <- #0x200 and p11 = 0
    // from odd s3 seeds, as the class-010 rule gives (v = -s3, p <- v even).  Only that word.
    if (bundle[0] == 0x16604014 and bundle[1] == 0x72182CB0) return true;
    return (bundle[0] >> 25) & 0xF == 0 and (bundle[1] >> 8) & 0xF == 0;
}

/// pc14's operand transform (fact 380): 0-2 -a, 3 ~a, 4 1-a, 5-6 a, 7 -|a|.
fn pc14Operand(m: u32, raw: u32) i32 {
    const a: i32 = @as(i32, @bitCast(raw << 8)) >> 8;
    return switch (m) {
        0, 1, 2 => -%a,
        3 => ~a,
        4 => 1 -% a,
        5, 6 => a,
        else => -%@as(i32, @intCast(@abs(a))),
    };
}

/// The measured pc14 conditions; every other (group, code) is refused.
fn pc14Cond(g: u32, c: u32, v: i32) RunError!u8 {
    switch (g) {
        0 => if (c < 8 or c == 9) return 1,
        11 => if (c == 12) return @intFromBool(v & 1 == 0),
        12 => {
            if (c == 15) return 1;
            if (c < 12) return @intFromBool(switch (c % 6) {
                0 => v >= 0,
                1 => v <= 0,
                2 => v > 0,
                3 => v < 0,
                4 => v != 0,
                else => v == 0,
            });
        },
        14 => return @intCast((@as(u32, 0xFD1B) >> @intCast(c)) & 1),
        else => {},
    }
    return RunError.UnknownForm;
}

fn execYrm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const dest_r: u32 = s1 & 0xF;
    const src_e: u32 = (s1 >> 21) & 0xF;
    if (dest_s != 0) state.s[dest_s] = imm;
    if (dest_r != 0) state.r[dest_r] = state.e[src_e];
}

/// The w4[13:11] modes' slots; false when no mode claims the bundle.
fn execX02Mode(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    const w4_mode: u32 = (bundle[4] >> 11) & 0x7;
    if (w4_mode == 6) {
        // 971: mode 110 writes s<w4[6:3]> <- 0xE00000 | head[31:11] (head[31:11] =
        // 0x1FFFFF, 0x1234, 0x8000 gave 0xFFFFFF, 0xE01234, 0xE08000; where bits 23:21 come
        // from is OPEN).  Measured with the w2 and third-slot dests at s0 only.
        if ((bundle[2] >> 9) & 0xF != 0 or (bundle[5] & 3) != 0 or bundle[4] >> 30 != 0) return RunError.UnknownForm;
        const dest_s: u32 = (bundle[4] >> 3) & 0xF;
        // 1328 (mk92): 00000802 00000000 06802000 20580000 0000f018 01801000 writes head[31:11] = 1 with bits
        // 23:21 clear (three frames, p all 1 / all 0); its R<w3[22:19]> = R11 write (0xEA33 / 0x3EB5 from two
        // seed sets) is OPEN.  Only that word drops the 0xE00000. 1527 (census t1): 00001802 00000000
        // 06c2e000 18100000 0000f028 00841000 drops it too (s5 <- 3).  971's words have w4[15:14] = 00 and no
        // fresh read; 1328's and 00001802 00000000 ..'s have 11 and w5[12] = 1: taken as w4[15], which of the
        // two is OPEN. 1714 (ck142 - ck144): 930's p write runs here too, p<w2[16:13]> <- (R<w5[25:22]> != 0)
        // with fn w2[26:22] = 26 and its inverse with 27 (by 1564): 00000802 00000000 ..'s p1 is R6 != 0, so
        // a frame with no scale factor bands skips the group loop.
        const p6: u32 = (bundle[2] >> 13) & 0xF;
        const fn6: u32 = (bundle[2] >> 22) & 0x1F;
        if (p6 != 0 and (fn6 == 26 or fn6 == 27)) state.p[p6] = @intFromBool((state.r[(bundle[5] >> 22) & 0xF] & 0xFFFF != 0) == (fn6 == 26));
        const top: u32 = if ((bundle[4] >> 15) & 1 == 1) 0 else 0xE00000;
        if (dest_s != 0) state.s[dest_s] = (top | (bundle[0] >> 11)) & M24;
        return true;
    }
    if (w4_mode == 1) {
        // 930, 931, 936: p<w2[16:13]> <- (R<w5[25:22]> != 0) with A-slot fn w2[26:22] = 26
        // (R 0 / 1 measured).  Not a function of the A-slot result: fns 16 / 18 give 1, 24 / 27 /
        // 28 / 10 give 0 on the same R (OPEN): left unwritten, as measured x02 rows with those
        // fns never read p.
        const p_dest: u32 = (bundle[2] >> 13) & 0xF;
        const a_fn: u32 = (bundle[2] >> 22) & 0x1F;
        const r_k: u32 = state.r[(bundle[5] >> 22) & 0xF];
        // 1243: fn 0 writes p <- 1 whatever R holds (R 0 / 1 / 2, p preset 0 and 1), as 16 / 18 do. 1544
        // (kits 390-394): with w5[18] set (1541's A load) it is instead whether the last X read returned 0
        // (24 bits): 00000162 00000000 .. set p2 after 00400018 19c28000 ..'s X:[A5] read 0 (a nop and an lde
        // between kept it) and cleared it after 1, 0x91 or 0x800000, or with no X read since reset (this
        // replaces 1510's clear).  00000002 0002a010 .. and fffff802 60000007 .. (w5[18] = 0) set p with no X
        // read (kits 360, 365).  Why w5[18] splits them is OPEN.
        const p_val: ?u8 = if (p_dest == 0) null else switch (a_fn) {
            26 => @intFromBool(r_k != 0),
            // 1564 (kits 411, 412): fn 27 is the inverse, p <- (R == 0) (00001002 ... 00904200: p3 1 with R2
            // 0, 0 with R2 0x100, 0x3002, 0x1122).
            27 => @intFromBool(r_k == 0),
            0 => if ((bundle[5] >> 18) & 1 == 1) @intFromBool(state.x_zero) else 1,
            else => null,
        };
        // 1243: the A slot runs on this row too, A<w2[21:17]> <- agu_xr(fn, A<w3[4:0]>, R<w5[25:22]>):
        // fn 0 stepped A4 + 1, fn 26 wrote R (the old R, before the R slot's step).  Other fns
        // with an A dest are unmeasured here: refused.
        const a_dest: u32 = (bundle[2] >> 17) & 0x1F;
        if (a_dest != 0 and a_fn != 0 and a_fn != 26) return RunError.UnknownForm;
        // 1382 (mk157): with source index A0 the slot writes 0, not 0 + 1 (00000002 00000310 00040000
        // 10080000 00000808 c1040800 left A2 = 0 from 0x55 and from 0).
        const a_src: u32 = bundle[3] & 0x1F;
        const a_val: u32 = if (a_src == 0) 0 else aguXrEval(a_fn, state.readA(a_src), r_k);
        const s_pre = state.s;
        defer if (p_val) |v| {
            state.p[p_dest] = v;
        };
        defer if (a_dest != 0) state.setA(a_dest, a_val);
        try execX02Xrd(gpa, state, bundle);
        // 1243: the third slot runs beside it (s9 <- s5 + s6 with code 0x0E; s8 <- 0 with code 0).
        try execX02X3Pre(gpa, state, bundle, s_pre);
        // 866: the w2 slot's X read runs here too, s<w2[12:9]> <- X:[A<w4[21:17]>] with w5[19];
        // without it the slot writes 0, not the product (868's probe).
        const dest_s: u32 = (bundle[2] >> 9) & 0xF;
        if ((bundle[5] >> 19) & 1 == 1) {
            try execX02Mpy(gpa, state, bundle);
        } else if (dest_s != 0) state.s[dest_s] = 0;
        return true;
    }
    if (w4_mode == 5) {
        // Slots are VLIW; all slot inputs latch before any write
        // commits (fact 182/184 / own-x02x3, own-x02coll).
        // Snapshot s-regs so x3 reads pre-slot values.
        const s_pre = state.s;
        // A read into s0 is never seen (652).
        try execX02Xrd(gpa, state, bundle);
        // 1167: the multiply reads s as it stood before the bundle, not the X read's new
        // value (an x02.vc loading s3 while multiplying s3 by s4 gave the old s3's product).
        // Its own writes then land over the read's.
        const s_xrd = state.s;
        state.s = s_pre;
        try execX02Mpy(gpa, state, bundle);
        var merged = s_xrd;
        for ([_]u32{ (bundle[2] >> 9) & 0xF, (bundle[4] >> 7) & 0xF }) |d| {
            if (d != 0 and state.s[d] != s_pre[d]) merged[d] = state.s[d];
        }
        state.s = merged;
        try execX02Ainc(gpa, state, bundle);
        // 1165: the third slot and the low product on one s both land, ORed (184: against
        // the w2 product the third slot's value stays, as below).
        const plo_d: u32 = (bundle[4] >> 7) & 0xF;
        const x3_d: u32 = ((bundle[5] & 3) << 2) | (bundle[4] >> 30);
        const plo_v = state.s[plo_d];
        try execX02X3Pre(gpa, state, bundle, s_pre);
        if (plo_d != 0 and plo_d == x3_d) state.s[plo_d] |= plo_v;
        return true;
    }
    if (w4_mode == 0) {
        // The third slot runs here too (fact 549, own-x02t3).
        const s_pre = state.s;
        try execX02Ainc(gpa, state, bundle);
        try execX02X3Pre(gpa, state, bundle, s_pre);
        return true;
    }
    if (w4_mode == 2) {
        // 953, 954: asrc and esrc also run the w2 multiply (156), s<w2[12:9]> <-
        // s<w2[4:1]> * s<w2[8:5]>, reading s before the X read writes; dest s0 drops it.
        try execX02Mpy(gpa, state, bundle);
        try execX02Xrd(gpa, state, bundle); // esrc path
        // The A slot runs here too: asrc and esrc name A1 as its destination, so asrc An
        // sets A1 <- An + 1 and esrc steps A1 (157, 795).
        try execX02Ainc(gpa, state, bundle);
        return true;
    }
    return false;
}

const X02Common = struct {
    x_on: bool = false,
    x_addr: u32 = 0,
    x_val: u32 = 0,
    r_dest: u32 = 0,
    r_val: u32 = 0,
    /// The R slot's Y side sets yd (571): a fresh read with w5[12], else yd itself.
    yd: ?u32 = null,
    e_dest: u32 = 0,
    e_val: u32 = 0,

    fn apply(c: X02Common, gpa: std.mem.Allocator, state: *State) RunError!void {
        if (c.x_on) state.putX(gpa, c.x_addr, c.x_val) catch return RunError.OutOfMemory;
        if (c.r_dest != 0) state.r[c.r_dest] = c.r_val;
        if (c.e_dest != 0) state.e[c.e_dest] = c.e_val;
        if (c.yd) |v| state.yd = v;
    }
};

/// 0x02 slots outside the w4 modes (fact 513, 547): w5[10:9] = 11 stores sx24
/// s<{w2[0], w1[31:29]}> at X:[A<w4[21:17]>]; R<w3[22:19]> <- by w5[27:26]: 00 w5[31:30] = 11
/// #head[26:11], 00 the Y side, 10 the third slot's value (594), 01 refused; 01 (w5[11] ? AGU10 : AGU10B)[w1[10:7]](x =
/// e<w3[30:27]>, y = R<w5[25:22]>); w5[27] = 1 OPEN (265's "R <- 1" holds only in fresh state).
/// The Y side with w5[17] also writes e<w1[6:3]> (863).  All read before the bundle writes.
fn x02Common(state: *State, bundle: []const u32) RunError!X02Common {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    var c: X02Common = .{};
    if ((w5 >> 9) & 3 == 3) {
        c.x_on = true;
        c.x_addr = state.readA((w4 >> 17) & 0x1F);
        // From s0 it stores the xd latch << 8, as stx does (709, 1175).
        c.x_val = try stxValue(state, ((w2 & 1) << 3) | (w1 >> 29));
    }
    const r_dest: u32 = (w3 >> 19) & 0xF;
    if (r_dest != 0) {
        c.r_dest = r_dest;
        c.r_val = switch ((w5 >> 26) & 3) {
            0 => switch (w5 >> 30) {
                3 => (h >> 11) & 0xFFFF,
                2 => (try x02RFromX3(state, bundle)) & 0xFFFF, // 594
                // 1242: 01 is the multiply's low half, (s<w2[4:1]> * s<w2[8:5]>)[15:0], doubled
                // unless w1[17] (one x02, three seed sets); with w5[17] it also lands in
                // e<w1[6:3]>, as the Y side does (863).
                1 => blk: {
                    // s0 as a multiply input is not always 0 (1213): unmeasured here, refused.
                    if ((w2 >> 1) & 0xF == 0 or (w2 >> 5) & 0xF == 0) return RunError.UnknownForm;
                    const v = productLow(state.s[(w2 >> 1) & 0xF], state.s[(w2 >> 5) & 0xF], w1);
                    if ((w5 >> 17) & 1 == 1 and (w1 >> 3) & 0xF != 0) {
                        if ((w4 >> 2) & 1 == 1) return RunError.UnknownForm;
                        c.e_dest = (w1 >> 3) & 0xF;
                        c.e_val = v;
                    }
                    break :blk v;
                },
                0 => blk: {
                    const v = x02YSide(state, bundle) & 0xFFFF;
                    c.yd = v;
                    // 863: with w5[17] the Y side also lands raw in e<w1[6:3]>; w4[2] adds 0x100
                    // to that copy (unmodelled: refused).
                    if ((w5 >> 17) & 1 == 1 and (w1 >> 3) & 0xF != 0) {
                        if ((w4 >> 2) & 1 == 1) return RunError.UnknownForm;
                        c.e_dest = (w1 >> 3) & 0xF;
                        c.e_val = v;
                    }
                    break :blk v;
                },
                else => return RunError.UnknownForm,
            },
            1 => blk: {
                const fn_op: u32 = (w1 >> 7) & 0xF;
                const x: u32 = state.e[(w3 >> 27) & 0xF];
                const y: u32 = state.r[(w5 >> 22) & 0xF];
                break :blk if ((w5 >> 11) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y);
            },
            // The A slot's sum, wrapped by R<w3[18:15]> for fn 6..11 (566, 567, 963).
            2 => wrapOnce(state, aguXrEval((w2 >> 22) & 0x1F, state.readA(w3 & 0x1F), state.r[(w5 >> 22) & 0xF]), if (aguWraps((w2 >> 22) & 0x1F)) (w3 >> 15) & 0xF else 0),
            else => return RunError.UnknownForm,
        };
    } else if ((w5 >> 26) & 3 == 0 and w5 >> 30 == 0 and (w5 >> 17) & 1 == 1 and (w1 >> 3) & 0xF != 0 and (w4 >> 2) & 1 == 0) {
        // 1331 (mk94): 863's e copy of the Y side runs without an R destination too:
        // 00000002 00000008 06806000 18000000 0000c868 30821000 (R<w3[22:19]> = R0) loaded
        // e1 <- Y:[e3] (0x1234 / 0).
        const v = x02YSide(state, bundle) & 0xFFFF;
        c.yd = v;
        c.e_dest = (w1 >> 3) & 0xF;
        c.e_val = v;
    } else if ((w5 >> 26) & 3 == 0 and w5 >> 30 == 3 and (w5 >> 17) & 1 == 1 and (w1 >> 3) & 0xF != 0 and (w4 >> 2) & 1 == 0) {
        // 1345: the same copy with the immediate source (w5[31:30] = 3, R's #h[26:11]):
        // 000001c2 c0000008 0001c000 00000000 00160868 c0020628 cleared e1 (# = 0) in a longer
        // program, as a later bundle's copy of e1 showed.
        c.e_dest = (w1 >> 3) & 0xF;
        c.e_val = (h >> 11) & 0xFFFF;
    }
    return c;
}

/// x02's Y-side source (fact 186, 545): Y:[e<w3[30:27]>] when w5[12], else yd, the last
/// Y read before the bundle.
fn x02YSide(state: *const State, bundle: []const u32) u32 {
    if ((bundle[5] >> 12) & 1 == 0) return state.yd;
    return state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0;
}

fn execX02Ainc(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w5 = bundle[5];
    // The A slot (fact 403, own-x02aa): sum = agu_xr(w2[26:22], A<w3[4:0]>, R<w5[25:22]>);
    // A<w2[21:17]> <- sum, or the Y latch yd if w5[18]; A<w3[14:10]> <- sum + A<w3[9:5]>, or sum
    // alone if w5[21].  The second add is measured for fn < 16 only.  w1 is inert.
    const fn_op: u32 = (w2 >> 22) & 0x1F;
    const dest_a: u32 = (w2 >> 17) & 0x1F;
    const dest_b: u32 = (w3 >> 10) & 0x1F;
    // Wrapped once by R<w3[18:15]> for fn 6..11 only (567, 963); the second write adds to the
    // wrapped sum, unwrapped (626, 963).  Mode 5 (vc) wraps the same way (964).
    const sum = wrapOnce(state, aguXrEval(fn_op, state.readA(w3 & 0x1F), state.r[(w5 >> 22) & 0xF]), if (aguWraps(fn_op)) (w3 >> 15) & 0xF else 0);
    if (dest_a != 0) state.setA(dest_a, if ((w5 >> 18) & 1 == 1) state.yd else sum);
    if (dest_b != 0) {
        if ((w5 >> 21) & 1 == 1) {
            state.setA(dest_b, sum);
        } else {
            // 1232: fns 16-31 add y too, except 16 = (x >> 1) + y and 21 = x.
            const y = state.a[(w3 >> 5) & 0x1F];
            const x = state.readA(w3 & 0x1F) & 0xFFFF;
            const v: u32 = switch (fn_op) {
                16 => (x >> 1) +% y,
                21 => x,
                else => sum +% y,
            };
            state.setA(dest_b, v & 0xFFFF);
        }
    }
}

fn execX02Mpy(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 6) return RunError.UnknownForm;
    const w1 = bundle[1];
    const w2 = bundle[2];
    // mode w1[13:11] = 4 (P).  Operand signedness (fact 185):
    // a is signed when w1[15] != w1[16]; b is signed when w1[15] = 1.
    // w1[17] = 1: floor(P / 2^24); else round(P / 2^23).
    const a_s: u32 = (w2 >> 1) & 0xF;
    const b_s: u32 = (w2 >> 5) & 0xF;
    const dest_s: u32 = (w2 >> 9) & 0xF;
    // w5[19] = 1: the w2 slot takes the w4 slot's X read instead of P
    // (fact 158, 161 / own-x02c6).
    if ((bundle[5] >> 19) & 1 == 1) {
        const a_idx: u32 = (bundle[4] >> 17) & 0x1F;
        if (dest_s != 0) state.s[dest_s] = state.readX(state.readA(a_idx)) orelse 0;
        return;
    }
    const b15: u32 = (w1 >> 15) & 1;
    const b16: u32 = (w1 >> 16) & 1;
    const av: i64 = mpyOperand(state.s[a_s], b15 != b16);
    const bv: i64 = mpyOperand(state.s[b_s], b15 == 1);
    const prod: i64 = av * bv;
    const scaled: i64 = if ((w1 >> 17) & 1 == 1)
        prod >> 24
    else
        @min(roundShr(prod, 23), 0x7FFFFF); // -1 * -1 saturates (fact 402)
    // Modes (fact 161, 733, 735): X = xd << 8 at 24 bits, xd the X word read before the bundle.
    // 1 = a + X, 2 = a - X; 5 = P + X, 6 = P - X, 7 = X - P; otherwise P.
    // 756: w1[17] = 1 shifts modes 1 / 2's X right 24, X = sx16(xd[15:0]) << 8, so only the
    // sign survives; measured with w1[16:15] = 01 only.
    const x24: i64 = @intCast((state.xd_pre << 8) & M24);
    const mode: u32 = (w1 >> 11) & 7;
    const w17 = (w1 >> 17) & 1 == 1;
    if ((mode == 1 or mode == 2) and w17 and (w1 >> 15) & 3 != 1) return RunError.UnknownForm;
    const x_sh: i64 = @as(i64, sx16(state.xd_pre & 0xFFFF)) << 8;
    const r: i64 = switch (mode) {
        1 => @as(i64, sx24(state.s[a_s])) + if (w17) x_sh >> 24 else x24,
        2 => @as(i64, sx24(state.s[a_s])) + if (w17) (-x_sh) >> 24 else -x24,
        5 => scaled + x24,
        6 => scaled - x24,
        7 => x24 - scaled,
        else => scaled,
    };
    const v: u32 = @truncate(@as(u64, @bitCast(r)) & M24);
    if (dest_s != 0) state.s[dest_s] = v;
    // x02.plo: w4[10:7] carries a second dest: (2P) mod 2^24 (fact 657), or with w1[17] = 1
    // P mod 2^24 (fact 655). Neither is masked to 16 bits; 399's product sat under 2^15.
    // -1 * -1 saturates the doubled product, so its low half is 0xFFFFFF (fact 1183).
    const w4 = bundle[4];
    const plo_dest: u32 = (w4 >> 7) & 0xF;
    if (plo_dest != 0) state.s[plo_dest] = if ((w1 >> 17) & 1 == 1)
        @truncate(@as(u64, @bitCast(prod)) & M24)
    else if (prod == 1 << 46)
        M24
    else
        @truncate(@as(u64, @bitCast(prod *% 2)) & M24);
}

fn mpyOperand(raw: u32, signed: bool) i64 {
    const v: u32 = raw & M24;
    if (signed and (v & 0x800000) != 0) return @as(i64, v) - 0x1000000;
    return @as(i64, v);
}

/// Class 001 (fact 199): R slot R<w3[10:7]> <- head[30] = 0:
/// AGU10B[w1[31:28]](x = e<w3[28:25]>, y = R<w3[14:11]>); head[30] = 1:
/// AGU3[w3[24:20]](x = A<w3[19:15]>, y = R<w3[14:11]>).  Y store (w1[19]
/// and w2[11]) of s<head[25:22]> at Y:[e<w3[28:25]>].  Then the multiply.
fn execX18C1(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    // 745: w1[26] = 0 wedges the probe (6/6).
    if ((w1 >> 26) & 1 == 0) return RunError.UnknownForm;
    const xe_val: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.r[(w3 >> 11) & 0xF];
    const dest_r: u32 = (w3 >> 7) & 0xF;
    const r_val: u32 = if ((h >> 30) & 1 == 1)
        agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), y, 0)
    else
        agu10bEval((w1 >> 28) & 0xF, xe_val, y);
    const st_val: u32 = state.s[(h >> 22) & 0xF] & 0xFFFF;
    if ((w1 >> 19) & 1 == 1 and (w2 >> 11) & 1 == 1) {
        state.putY(gpa, xe_val, st_val) catch return RunError.OutOfMemory;
    }
    try execX18Q23c(gpa, state, bundle);
    if (dest_r != 0) state.r[dest_r] = r_val;
}

fn execX18Q23c(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 4) return RunError.UnknownForm;
    const w2 = bundle[2];
    const w3 = bundle[3];
    const dest_s: u32 = (w2 >> 12) & 0xF;
    const a_s: u32 = (w2 >> 16) & 0xF;
    const b_s: u32 = (w2 >> 20) & 0xF;
    const mode: u32 = (w2 >> 28) & 0x7;
    if (dest_s == 0) return;
    // 745, 746: signed 24-bit operands; w3[0] = 1 rounds >> 23, 0 truncates (as class 010, 684);
    // w3[2:0] = 101 is >> 24.  747: 100 is unsigned 24 x unsigned 24 >> 24, truncated (class 100's).
    const rnd = w3 & 1 == 1;
    const unsigned = (w3 >> 2) & 1 == 1 and !rnd;
    const av: i64 = if (a_s == 0) 0 else if (unsigned) state.s[a_s] & M24 else sx24(state.s[a_s]);
    const bv: i64 = if (b_s == 0) 0 else if (unsigned) state.s[b_s] & M24 else sx24(state.s[b_s]);
    const prod: i64 = av * bv;
    const r: i64 = if ((w3 >> 2) & 1 == 1) prod >> 24 else if (rnd) roundShr(prod, 23) else prod >> 23;
    const v: u32 = switch (mode) {
        4 => @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24,
        else => return,
    };
    state.s[dest_s] = v;
}

/// x03 jumps (394, 679, 680, 682): w2[28] = 1 is jr q + sext(w1[28:18]) on p<w5[17:14]>, if set
/// with w2[27] = 1, if clear with w2[27] = 0; w2[31:29] is ignored; p0 reads 1, so k = 0 with
/// w2[27] = 1 always jumps.  w2[28:27] = 01 is unconditional (329).  Two delay slots, both run on every pass of a loop (680).
/// With w2[28] = 1 the e counter e<2*w4[2:0] + w3[31]> <- e<w3[26:23]> - 1 (349) also writes
/// p<w2[16:13]> <- (e_new > 0, signed 16) (915, 922) after the jump has read p, so it sees it one pass late
/// (675): an offset-0 jump on p3 with e = N - 1 and p3 = 1 runs the bundle and its slots N times.
/// Measured on mode-0 rows only.
fn x03CondJump(state: *State, bundle: []const u32) RunError!void {
    const w2 = bundle[2];
    const cond = (w2 >> 28) & 1 == 1;
    const sense = (w2 >> 27) & 1 == 1;
    if (!cond and !sense) return;
    const mode: u32 = (bundle[4] >> 11) & 7;
    const off11: u32 = (bundle[1] >> 18) & 0x7FF;
    const off: i32 = @as(i32, @bitCast(off11 << 21)) >> 21;
    if (!cond) {
        // w2[28:27] = 01: unconditional, mode 0 and the tap row (329, 679, 682); a jump to
        // itself runs away.
        if (off == 0 or (mode != 0 and mode != 5)) return RunError.UnknownForm;
        state.pending_jmp_offset = off;
        return;
    }
    const k: u32 = (bundle[5] >> 14) & 0xF;
    // 1337 (mk59, mk99): c0000003 c0000002 b0174000 8080000b 00004000 001e8000 (counter e1 - 1 into p10,
    // offset 0) jumps on p10 SET although w2[27] = 0, reading p10 before the counter writes it
    // (675's one-pass-late read): from p10 = 0 one pass (e1 3 -> 2, p10 <- 1); from p10 = 1 it
    // loops until the count goes negative (e1 3 -> 0xFFFF in four passes, p10 <- 0).  Only that word.
    const set_sense = bundle.len == 6 and bundle[0] == 0xC0000003 and bundle[1] == 0xC0000002 and bundle[2] == 0xB0174000 and
        bundle[3] == 0x8080000B and bundle[4] == 0x00004000 and bundle[5] == 0x001E8000;
    if (set_sense) {
        const p_old = state.p[k] != 0;
        const e_n: u32 = (state.e[(bundle[3] >> 23) & 0xF] -% 1) & 0xFFFF;
        state.e[1] = e_n;
        state.p[10] = @intFromBool(sx16(e_n) > 0);
        if (p_old) state.pending_jmp_offset = 0;
        return;
    }
    // p0 reads 1 here whatever it holds (682).
    const p_set = k == 0 or state.p[k] != 0;
    const taken = p_set == sense;
    if (mode == 5) {
        // The tap row (672) jumps like mode 0, both senses (682).  Its counter does not count
        // (1216, execX03Agu): p<w2[16:13]> <- 1 and e <- 0, so a jump to itself never ends.
        if (off == 0) return if (taken) RunError.RunawayProgram else RunError.UnknownForm;
        if (taken) state.pending_jmp_offset = off;
        return;
    }
    // the counter on modes 1-4, 6, 7 is unmeasured.  1322 (mk85): mode 1 with no counter
    // destination (e index 0, p<w2[16:13]> = p0) jumps like mode 0 (00000003 00680000 18000000
    // 40180000 00000818 30204000: +0x1A on p1 set skipped part of the kit's dump under p all 1 only).
    const no_counter = ((bundle[4] & 7) << 1) | (bundle[3] >> 31) == 0 and (w2 >> 13) & 0xF == 0;
    if (mode == 1 and no_counter) {
        if (off == 0 and taken) return RunError.RunawayProgram;
        if (taken) state.pending_jmp_offset = off;
        return;
    }
    if (mode != 0) return RunError.UnknownForm;
    const e_new: u32 = (state.e[(bundle[3] >> 23) & 0xF] -% 1) & 0xFFFF;
    const ec_dest: u32 = ((bundle[4] & 7) << 1) | (bundle[3] >> 31);
    if (ec_dest != 0) state.e[ec_dest] = e_new;
    // 915, 922: the counter writes p<w2[16:13]> (p3 in 675's loops, p10 and p8 in two measured jrs),
    // read by the jump before the write.  Index 0 writes nothing (p0 reads 1; own-x03jrc).
    const pd: u32 = (w2 >> 13) & 0xF;
    // Without the e write (ec_dest 0) the p8 jr writes 1 whatever e0, s3 or e8 hold (922): the
    // source is OPEN, the measured constant is kept.
    if (pd != 0) state.p[pd] = if (ec_dest == 0) 1 else @intFromBool(sx16(e_new) > 0);
    if (off == 0 and taken and k != pd) return RunError.RunawayProgram;
    if (taken) state.pending_jmp_offset = off;
}

fn execX03Mpy(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 6) return RunError.UnknownForm;
    const w1 = bundle[1];
    const w2 = bundle[2];
    const dest_s: u32 = (w2 >> 9) & 0xF;
    const a_s: u32 = (w2 >> 1) & 0xF;
    const b_s: u32 = (w2 >> 5) & 0xF;
    // w5[6] = 1: the w2 slot reads X:[A<{w1[2:0], head[31:30]}>] instead
    // of multiplying (fact 192 / own-x03xw2).
    if ((bundle[5] >> 6) & 1 == 1) {
        if (dest_s != 0) state.s[dest_s] = state.readX(state.readA(x03AIndex(bundle))) orelse 0;
        return;
    }
    const mode: u32 = (w1 >> 11) & 0x7;
    // Same signedness and scaling bits as 0x02 (fact 185, 191).
    const b15: u32 = (w1 >> 15) & 1;
    const b16: u32 = (w1 >> 16) & 1;
    const av: i64 = mpyOperand(state.s[a_s], b15 != b16);
    const bv: i64 = mpyOperand(state.s[b_s], b15 == 1);
    const prod: i64 = av * bv;
    const p: i64 = if ((w1 >> 17) & 1 == 1)
        prod >> 24
    else
        roundShr(prod, 23);
    if (dest_s != 0) {
        const v: i64 = switch (mode) {
            4 => p,
            // mode 5: P + X; w1[14] = 1 takes X from s<{w2[0], w1[31:29]}>
            // (fact 254 / own-x03xsn, 605); X index 0 is OPEN.
            5 => blk: {
                if ((w1 >> 14) & 1 == 0) return;
                const x_s: u32 = x03AccXIndex(bundle);
                if (x_s == 0) return RunError.UnknownForm;
                break :blk p + @as(i64, state.s[x_s] & M24);
            },
            else => return,
        };
        state.s[dest_s] = @truncate(@as(u64, @bitCast(v)) & M24);
    }
    if (try x03ProductLow(state, bundle)) |w| state.s[w.dest] = w.value;
}

/// x03's accumulate X_hi index {w2[0], w1[31:29]} (605, the store's index).
fn x03AccXIndex(bundle: []const u32) u32 {
    return ((bundle[2] & 1) << 3) | (bundle[1] >> 29);
}

/// x03's high dest beside w4 mode 5 (604, 605): s<w2[12:9]> <- the 40-bit
/// {X_hi : X_lo} op 2ab, [39:24]; X_hi = s<{w2[0], w1[31:29]}>, X_lo = s<w5[12:9]>; op by
/// mode 4 P, 5 X + P, 6 P - X, 7 X - P; w1[15] = 1 adds 2^23 first, 0 floors.  Mode 5 takes
/// X_lo unsigned (670).  Measured with
/// w1[14] = 1 and w1[17:16] = 0 only, the operands signed (0x7000 * -0x123 floors to -1).
/// The running MAC's accumulator (701): 48 bits, hi = acc[47:24] and lo = acc[23:0], both
/// 24-bit, fed back as X = sx24(hi) << 24 + lo (unsigned); 24-bit signed operands, P = 2ab.
/// The sum saturates at both ends of [-2^47, 2^47 - 1] (701, 702).
/// Modes 6 / 7 run the same acc as 2ab - X / X - 2ab (737).
fn mac48(mode: u32, x_hi: u32, x_lo: u32, a: u32, b: u32) i64 {
    const x: i64 = (@as(i64, sx24(x_hi)) << 24) + (x_lo & M24);
    const p: i64 = 2 * @as(i64, sx24(a)) * sx24(b);
    const acc: i64 = switch (mode) {
        4 => p,
        6 => p - x,
        7 => x - p,
        else => x + p,
    };
    return std.math.clamp(acc, -(@as(i64, 1) << 47), (@as(i64, 1) << 47) - 1);
}

/// x03 modes 4-7 with w1[15] = 0 and w1[17:16] = 0 (670's row): the 701 running MAC;
/// mode 4 starts it, acc = 2ab with the X registers ignored (702); 6 / 7 subtract (737).
fn x03Mac48(state: *const State, bundle: []const u32) RunError!?i64 {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const mode = (w1 >> 11) & 7;
    if (mode < 4 or (w1 >> 14) & 1 == 0 or (w1 >> 15) & 7 != 0) return null;
    const a = state.s[(w2 >> 1) & 0xF];
    const b = state.s[(w2 >> 5) & 0xF];
    if (mode == 4) return mac48(4, 0, 0, a, b);
    const x_hi_s = x03AccXIndex(bundle);
    if (x_hi_s == 0) return RunError.UnknownForm;
    return mac48(mode, state.s[x_hi_s], state.s[(bundle[5] >> 9) & 0xF], a, b);
}

fn x03ProductHigh(state: *const State, bundle: []const u32) RunError!?SWrite {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const dest: u32 = (w2 >> 9) & 0xF;
    if (dest == 0) return null;
    const mode: u32 = (w1 >> 11) & 0x7;
    if ((w1 >> 14) & 1 == 0 or (w1 >> 16) & 3 != 0 or mode < 4) return RunError.UnknownForm;
    if (try x03Mac48(state, bundle)) |acc| return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(acc >> 24)) & M24) };
    const x_hi_s = x03AccXIndex(bundle);
    if (mode != 4 and x_hi_s == 0) return RunError.UnknownForm;
    const a_m: i64 = sx24(state.s[(w2 >> 1) & 0xF]);
    const b_m: i64 = sx24(state.s[(w2 >> 5) & 0xF]);
    // The rounded running sum (w1[15] = 1) is measured with 16-bit magnitudes only.
    if (mode == 5 and (a_m < -0x8000 or a_m > 0x7FFF or b_m < -0x8000 or b_m > 0x7FFF)) return RunError.UnknownForm;
    const prod: i64 = a_m * b_m;
    // Mode 5's X_lo is unsigned 24 (670: X_lo = 0x900000, P = 0 gives hi 0), so (hi, lo) fed
    // back chain exactly with w1[15] = 0; modes 6 and 7 keep 605's signed reading.
    const x_lo_v: u32 = state.s[(bundle[5] >> 9) & 0xF];
    const x_lo: i64 = if (mode == 5) @as(i64, x_lo_v & M24) else sx24(x_lo_v);
    const x: i64 = if (mode == 4) 0 else (@as(i64, state.s[x_hi_s] & 0xFFFF) << 24) + x_lo;
    const acc: i64 = switch (mode) {
        4, 5 => x + prod * 2,
        6 => prod * 2 - x,
        else => x - prod * 2,
    } + if ((w1 >> 15) & 1 == 1) @as(i64, 1 << 23) else 0;
    return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(acc >> 24)) & 0xFFFF) };
}

/// x03's product low half s<w4[10:7]> (191, 603): (X op P) mod 2^24, unmasked (663), P = a * b over
/// s<w2[4:1]>, s<w2[8:5]> (<< 1 unless w1[17]), X = s<w5[12:9]>, op by mode w1[13:11]:
/// 4 P, 5 X + P, 6 P - X, 7 X - P.  w1[14] = 0 is measured for mode 4 only (own-x03plo).
fn x03ProductLow(state: *const State, bundle: []const u32) RunError!?SWrite {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const dest: u32 = (bundle[4] >> 7) & 0xF;
    if (dest == 0) return null;
    const mode: u32 = (w1 >> 11) & 0x7;
    if ((w1 >> 14) & 1 == 0 and mode != 4) return RunError.UnknownForm;
    if (try x03Mac48(state, bundle)) |acc| return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(acc)) & M24) };
    const b15: u32 = (w1 >> 15) & 1;
    const b16: u32 = (w1 >> 16) & 1;
    const prod: i64 = mpyOperand(state.s[(w2 >> 1) & 0xF], b15 != b16) * mpyOperand(state.s[(w2 >> 5) & 0xF], b15 == 1);
    const pl: i64 = if ((w1 >> 17) & 1 == 1) prod else prod *% 2;
    const x: i64 = sx24(state.s[(bundle[5] >> 9) & 0xF]);
    const lv: i64 = switch (mode) {
        4 => pl,
        5 => x + pl,
        6 => pl - x,
        7 => x - pl,
        else => return RunError.UnknownForm,
    };
    return .{ .dest = dest, .value = @truncate(@as(u64, @bitCast(lv)) & M24) };
}

fn execX03Mode0(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const e_w = try x03EWalk(state, bundle);
    const y_st = x03YStore(state, bundle);
    try execX03Mode0Slots(gpa, state, bundle);
    if (y_st) |w| state.putY(gpa, w.addr, w.value) catch return RunError.OutOfMemory;
    if (e_w) |w| state.e[w.dest] = w.value;
}

const EWrite = struct { dest: u32, value: u32 };
const YWrite = struct { addr: u32, value: u32 };

/// Fact 902: with w0[0] = 1 and w5[4] = 1, e<w1[6:3]> <- op w0[25:23] of s<w0[29:26]>:
/// 010 copy, 011 +1, 110 negate.  Op 000, w0[10] (gives 0) and w0[22] (wedges) are refused.
fn x03EWalk(state: *const State, bundle: []const u32) RunError!?EWrite {
    const w0 = bundle[0];
    const dest: u32 = (bundle[1] >> 3) & 0xF;
    if (dest == 0 or w0 & 1 == 0 or (bundle[5] >> 4) & 1 == 0) return null;
    // w0[22] wedged beside 910's plain row; beside a counted jr (w2[28] = 1, the p8 one) it
    // changes nothing (922).
    if ((w0 >> 10) & 1 == 1 or ((w0 >> 22) & 1 == 1 and (bundle[2] >> 28) & 1 == 0)) return RunError.UnknownForm;
    // 1316: op 000 with source s0 loads e<dst> <- Y:[e<dst>] (16 bits, the old e as the address:
    // e8 = 0x2EC7 / 0x7C0 over Y = 0x456 / 0x123).  Op 000 with another
    // source is unmeasured.
    if ((w0 >> 23) & 7 == 0 and (w0 >> 26) & 0xF == 0) return .{ .dest = dest, .value = (state.getY(state.e[dest]) orelse 0) & 0xFFFF };
    return .{ .dest = dest, .value = try walkOp((w0 >> 23) & 7, state.s[(w0 >> 26) & 0xF]) };
}

/// The e walk op (fact 902, 908): 010 copy, 011 +1, 110 negate, 16 bits; others refused.
fn walkOp(op: u32, sv: u32) RunError!u32 {
    const v: u32 = switch (op) {
        2 => sv,
        3 => sv +% 1,
        6 => 0 -% sv,
        else => return RunError.UnknownForm,
    };
    return v & 0xFFFF;
}

/// Fact 902 / 898: with w0[0] = 1, w5[13] = w5[21] = 1 and no R read or w5[20] row,
/// Y:[e<w3[30:27]>] <- s<w5[12:9]>, both read before the bundle's writes.
fn x03YStore(state: *const State, bundle: []const u32) ?YWrite {
    const w5 = bundle[5];
    if (bundle[0] & 1 == 0 or (w5 >> 13) & 1 == 0 or (w5 >> 21) & 1 == 0) return null;
    // 1536 (mk385, mk386): w5[20] = 1 stores too: c0000003 .. a2800007 00004002 003ce600 put s3 at Y:[e4]
    // (both seed sets, s3 0x4321 at 0x1040; route Y:[0x13C8] <- 8).
    if ((bundle[3] >> 19) & 0xF != 0) return null;
    return .{ .addr = state.e[(bundle[3] >> 27) & 0xF], .value = state.s[(w5 >> 9) & 0xF] & 0xFFFF };
}

fn execX03Mode0Slots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try execX03XStore(gpa, state, bundle);
    try execX03Alu(gpa, state, bundle);
    try execX03Mpy(gpa, state, bundle);
    return execX03RSlot(gpa, state, bundle);
}

fn x03AIndex(bundle: []const u32) u32 {
    return (((bundle[1] & 0x7) << 2) | ((bundle[0] >> 30) & 0x3)) & 0xF;
}

/// w5[19:18] = 11: X:[A<{w1[2:0], head[31:30]}>] <- s<{w2[0], w1[31:29]}>, all 24 bits
/// (fact 255 / own-x03xst, 708).  w5[18] alone stores nothing.
fn execX03XStore(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (((bundle[5] >> 18) & 0x3) != 0b11) return;
    const src_s: u32 = ((bundle[2] & 1) << 3) | ((bundle[1] >> 29) & 0x7);
    try state.putX(gpa, state.readA(x03AIndex(bundle)), state.s[src_s] & M24);
}

/// x03's R slot Y read (fact 519, own-x03ry): w5[21] = 1 with w5[27:26] = 00 gives
/// R<w3[22:19]> <- Y:[e<w3[30:27]>], fresh (w5[21] = 0 keeps the stale latch).  Refused where
/// it is OPEN: beside w5[20] (a row storing Y in the same bundle read 0x1101), at e index 0 (no
/// row measured), and beside the AGU fns 10 / 14 that write the same R.  Nothing
/// else in the bundle reads R, so it lands first.
fn x03RYRead(state: *State, bundle: []const u32) RunError!void {
    const w5 = bundle[5];
    const dest_r: u32 = (bundle[3] >> 19) & 0xF;
    if (dest_r == 0 or (w5 >> 21) & 1 == 0 or (w5 >> 26) & 3 != 0) return;
    const idx: u32 = (bundle[3] >> 27) & 0xF;
    const fn_op: u32 = (bundle[1] >> 7) & 0xF;
    if ((w5 >> 20) & 1 == 1 or idx == 0 or fn_op == 10 or fn_op == 14) return RunError.UnknownForm;
    const v: u32 = (state.getY(state.e[idx]) orelse 0) & 0xFFFF;
    state.r[dest_r] = v;
    // 1527 (census t1): A<w2[21:17]> takes the word too (00000003 .. A12 = R12).
    const a_dest: u32 = (bundle[2] >> 17) & 0x1F;
    if (a_dest != 0) state.setA(a_dest, v);
}

/// x03's R slot without w5[20] (fact 250): fn 10 y, fn 14 y + 1 (AGU10B's); other fns
/// write nothing.  w5[27]'s "+1" (265) holds only in fresh state (547): refused.
fn x03RAgu10b(state: *State, bundle: []const u32) RunError!void {
    const dest_r: u32 = (bundle[3] >> 19) & 0xF;
    if (dest_r == 0) return;
    if ((bundle[5] >> 27) & 1 == 1) return RunError.UnknownForm;
    const y_val: u32 = state.r[(bundle[5] >> 22) & 0xF];
    state.r[dest_r] = switch ((bundle[1] >> 7) & 0xF) {
        10 => y_val & 0xFFFF,
        14 => (y_val +% 1) & 0xFFFF,
        else => return,
    };
}

/// 0x03 carries 0x02's R slot (fact 250).  w5[20] = 1 switches it
/// from AGU10B to AGU10 with i = 0 (fact 252 / own-x03ragu10).
fn execX03RSlot(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if ((bundle[5] >> 20) & 1 == 0) return x03RAgu10b(state, bundle);
    const fn_op: u32 = (bundle[1] >> 7) & 0xF;
    const dest_r: u32 = (bundle[3] >> 19) & 0xF;
    const y_r: u32 = (bundle[5] >> 22) & 0xF;
    if (dest_r == 0) return;
    const y_val: u32 = state.r[y_r];
    state.r[dest_r] = switch (fn_op) {
        3 => (y_val +% 1) & 0xFFFF,
        else => return,
    };
}

fn execX03Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (try x03AluValue(state, bundle)) |w| state.s[w.dest] = w.value;
}

/// The head's ALU slot: s<head[18:15]> <- op head[10:5] of s<head[14:11]>, s<head[29:26]>.
fn x03AluValue(state: *State, bundle: []const u32) RunError!?struct { dest: u32, value: u32 } {
    const head = bundle[0];
    const dest_s: u32 = (head >> 15) & 0xF;
    const a_s: u32 = (head >> 11) & 0xF;
    const b_s: u32 = (head >> 26) & 0xF;
    const code: u32 = (head >> 5) & 0x3F;
    if (dest_s == 0) return null;
    // w5[16:14] can force an add (569, 570, 606), gated by head[22:19] with no rule: OPEN.
    if ((bundle[5] >> 14) & 7 != 0) return RunError.UnknownForm;
    const av: u32 = if (a_s == 0) 0 else state.s[a_s];
    const bv: u32 = if (b_s == 0) 0 else state.s[b_s];
    return .{ .dest = dest_s, .value = alu05Eval(ALU05[code], sx24(av), sx24(bv)) };
}

/// 0x04 slots, inputs latched (fact 276, 290, 292, 293):
/// R<w3[22:19]> <- w5[27:26] = 01: AGU10[w1[10:7]](y = R<head[30:27]>,
/// i = head[26:11]), 10 = y+i, 11 = y-i; = 00: the Y read.  The Y read is
/// Y:[e<w3[30:27]>] and also goes to s<w4[6:3]> when w5[27:26] = 00.  X store
/// (w5[23:22] = 11) of sx24 s<{w2[0], w1[31:29]}> at X:[A<w4[21:17]>].
/// The multiply's low half as an R slot reads it (fact 516, 522): (a * b)[15:0], the
/// product doubled first unless w1[17].
fn productLow(a: u32, b: u32, w1: u32) u32 {
    const prod: u64 = @bitCast(@as(i64, sx24(a)) * sx24(b));
    const sh: u6 = if ((w1 >> 17) & 1 == 1) 0 else 1;
    return @truncate((prod << sh) & 0xFFFF);
}

fn execX04Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const rsel: u32 = (w5 >> 26) & 3;
    const yd: u32 = (state.getY(state.e[(w3 >> 27) & 0xF]) orelse 0) & 0xFFFF;
    const r_y_pre: u32 = state.r[(head >> 27) & 0xF];
    const e_ctr_src: u32 = state.e[(w3 >> 23) & 0xF];
    const p3_pre = state.p[3];
    const dest_r: u32 = (w3 >> 19) & 0xF;
    const r_val: u32 = if (dest_r == 0) 0 else switch (rsel) {
        // fact 522: w5[30] = 1 in mode w1[13:11] = 4 routes the low half of
        // s<w2[8:5]> * s<w2[4:1]> (doubled unless w1[17]); otherwise the Y read.
        0 => blk: {
            if ((w5 >> 30) & 1 == 0 or (w1 >> 11) & 7 != 4) break :blk yd;
            if ((w5 >> 25) & 1 == 1) return RunError.UnknownForm;
            break :blk productLow(state.s[(w2 >> 5) & 0xF], state.s[(w2 >> 1) & 0xF], w1);
        },
        1 => blk: {
            const y: u32 = state.r[(head >> 27) & 0xF];
            const i: u32 = (head >> 11) & 0xFFFF;
            break :blk switch ((w1 >> 7) & 0xF) {
                10 => (y +% i) & 0xFFFF,
                11 => (y -% i) & 0xFFFF,
                else => return RunError.UnknownForm,
            };
        },
        else => return RunError.UnknownForm,
    };
    // 940: w2[31:27] = 00010 jumps q + sx15({w2[0], w1[31:18]}) after two delay bundles, unconditionally as
    // far as measured (a measured one lands q + 0x60; w2[28] = 0 runs on).  own-x04xst's 00011 does not jump.
    // Its other slots also write e1 (OPEN, unmodelled). 1685 (kit 558): 88001804 01800518 10000000 08200000
    // 00000000 03000000 jumps only with p3 clear (w1[5:3] = 3, 946's field: INFERRED), no other p entering.
    // Only that word.
    const w88001804 = head == 0x88001804 and w1 == 0x01800518 and w2 == 0x10000000 and w3 == 0x08200000 and w4 == 0 and w5 == 0x03000000;
    if (w2 >> 27 == 0b00010 and !(w88001804 and state.p[3] != 0)) {
        const f15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
        state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
    }
    const dest_s: u32 = (w4 >> 3) & 0xF;
    const xst = (w5 >> 22) & 3 == 3;
    const x_addr: u32 = state.readA((w4 >> 17) & 0x1F);
    const x_val: u32 = state.s[((w2 & 1) << 3) | (w1 >> 29)] & M24;
    if (xst) state.putX(gpa, x_addr, x_val) catch return RunError.OutOfMemory;
    if (dest_r != 0) state.r[dest_r] = r_val;
    // 1353 (mk122, mk123): 30a72404 00a0051a 10000000 08300000 80000838 3300001d (the 940 jump
    // form) writes e4 <- R<head[30:27]> + #head[26:11] (R6 = 0 / 0x100 gave 0x14E4 / 0x15E4) and
    // leaves its Y address e1 alone (1311's e write does not run there).  Which field names e4 is
    // OPEN.  Only that word.
    const w30a72404 = head == 0x30A72404 and w1 == 0x00A0051A and w2 == 0x10000000 and w3 == 0x08300000 and w4 == 0x80000838 and w5 == 0x3300001D;
    // 1354 (mk126, mk127): that word also reads the next 8 stream bits into s6 (FF / 00 / 12 34..
    // gave 0xFF / 0 / 0x12; the word alone, without its slots or landing).  Which fields give the
    // count and the s is OPEN.  Like getb, too few bits queued waits (784).
    if (w30a72404) state.s[6] = streamBits(state, 8) orelse return;
    if (dest_s != 0 and rsel == 0) {
        state.s[dest_s] = yd;
        // 1311 (mk73): the address e takes the loaded word too: e4 <- Y:[e4] beside s7 (V = 0x700
        // and 0x12A6 both gave e4 = 0x1357; e6 untouched).  Measured with w3[30:27] = 4.
        if (!w30a72404) state.e[(w3 >> 27) & 0xF] = yd;
    }
    if (w30a72404) state.e[4] = (r_y_pre +% ((head >> 11) & 0xFFFF)) & 0xFFFF;
    // 1361 (mk132): 10004004 00000582 00100000 20000000 00000839 32060000 writes e2 <-
    // R<head[30:27]> - #head[26:11] (w1[10:7] = 11, the "y - i" row: R2 0x500 gave 0x4F8, a
    // longer program's 0x12A6 gave 0x129E) beside its s7 / e4 <- Y:[e4] (1526's e slot).
    // 1362 (mk133): it also loads A8 <- that Y word (0x4321 from Y:[e4]); 1353's jump word, with
    // the same w4[11:8] = 8 but w4[0] = 0, leaves A8.  Which field enables it is OPEN.
    if (head == 0x10004004 and w1 == 0x00000582 and w2 == 0x00100000 and w3 == 0x20000000 and w4 == 0x00000839 and w5 == 0x32060000) {
        state.setA(8, yd);
    }
    // 1526: x03's e counter (349, 915): e<{w4[2:0], w3[31]}> <- e<w3[26:23]> - 1 and p<w2[16:13]> <- (new e >
    // 0, signed 16 bits) (88004804 00000581 ..: e5 2 -> 1 sets p6; e5 0x1050 / 0x8A0 in kit 375). The e slot
    // below lands after it (1361's counter dest is its e2, which took R2 - 8).
    const ec_dest: u32 = ((w4 & 7) << 1) | (w3 >> 31);
    if (ec_dest != 0) {
        const e_new: u32 = (e_ctr_src -% 1) & 0xFFFF;
        state.e[ec_dest] = e_new;
        const pd: u32 = (w2 >> 13) & 0xF;
        if (pd != 0) state.p[pd] = @intFromBool(sx16(e_new) > 0);
    }
    // 1690 (kit 560): 20950004 60300519 78106000 01200008 00104003 05c00000 and 20002004 6018051b 18106000
    // 83000008 00104005 01c00000, with 00000003 60000002 .. a pipelined fill: both step the store's A8 by 1,
    // jump q + w1[23:18] (0xC / 6) after two slots with the counter's p3 set before the word, and their R + #
    // goes to e<{w1[2:0], h[31]}> (e2 / e6; 1353's e4 fits), not e<w5[27:24]>.  Only those words.
    const w20950004 = wordsEq(bundle, &.{ 0x20950004, 0x60300519, 0x78106000, 0x01200008, 0x00104003, 0x05C00000 });
    const w20002004 = wordsEq(bundle, &.{ 0x20002004, 0x6018051B, 0x18106000, 0x83000008, 0x00104005, 0x01C00000 });
    if (w20950004 or w20002004) {
        state.setA(8, (x_addr +% 1) & 0xFFFF);
        if (p3_pre != 0) state.pending_jmp_offset = if (w20950004) 0xC else 6;
    }
    // 1696 (ck138): 88001804 01800518 ..'s R<head[30:27]> + #head[26:11] = R1 + 3 goes to e<{w1[2:0], h[31]}>
    // = e1, 1690's field, jump taken or not: 41400628 then stores the group count at Y:0x13C5.
    if (w88001804) state.e[1] = (r_y_pre +% ((head >> 11) & 0xFFFF)) & 0xFFFF;
    // 1526 (ck10, mk375): off the 940 jump form, w1[10:7] = 10 / 11 writes e<w5[27:24]> <- R<head[30:27]> +/-
    // #head[26:11] (1361's e2 <- R2 - 8; 88004804 00000581 ..'s e3 <- R1 - 9: 0x2FF8, 0x1108, 0x10B1 on the
    // route), both with w1[13:11] = 0.  The field is INFERRED from those two words: 88001804 01800518 .. (a
    // 940 jump word) and 189dd004 0002a504 .. (1394, w1[13:11] = 4, w5[27:24] = 1) wrote no e there; 1353's
    // jump word has its own row above.
    const fn_e = (w1 >> 7) & 0xF;
    const e_slot: u32 = if (w20950004 or w20002004) ((w1 & 7) << 1) | (head >> 31) else (w5 >> 24) & 0xF;
    if (w2 >> 27 != 0b00010 and (w1 >> 11) & 7 == 0 and (fn_e == 10 or fn_e == 11) and e_slot != 0) {
        const i: u32 = (head >> 11) & 0xFFFF;
        state.e[e_slot] = (if (fn_e == 10) r_y_pre +% i else r_y_pre -% i) & 0xFFFF;
    }
}

/// 0x10 with a class-100 second (fact 269, 283): the head is a 0x05
/// ALU word (a = s<head[14:11]>, b = s<head[29:26]>) written to R<w1[24:21]>.
const X00_OPS = [16][]const u8{ "a", "0", "b", "-a", "0", "b+1", "a", "a", "0", "0", "0", "0", "0", "0", "1", "b-1" };
const X01_OPS = [16][]const u8{ "a", "y", "b", "-a", "-y", "b+1", "a+y", "a-y", "0", "0", "y", "y", "y-b", "b-y", "y-b+1", "y-b-1" };

/// w1[10:7] on the s slot's e path (fact 234): a = e<w4[8:5]>,
/// b = e<w4[4:1]>.  0x01's y source is OPEN.
fn x00Op(x01: bool, op: u32, a: u32, b: u32) RunError!u32 {
    const t = (if (x01) X01_OPS else X00_OPS)[op & 0xF];
    const r: u32 = if (std.mem.eql(u8, t, "a")) a else if (std.mem.eql(u8, t, "b")) b else if (std.mem.eql(u8, t, "-a")) 0 -% a else if (std.mem.eql(u8, t, "b+1")) b +% 1 else if (std.mem.eql(u8, t, "b-1")) b -% 1 else if (std.mem.eql(u8, t, "0")) 0 else if (std.mem.eql(u8, t, "1")) 1 else return RunError.UnknownForm;
    return r & 0xFFFF;
}

/// 0x00's D (595, 550's rule): w5[4] = 1 a fresh Y:[e<w4[8:5]>] (setting yd), 0 yd.
fn x00D(state: *const State, w4: u32, w5: u32, yd_new: *?u32) u32 {
    if ((w5 >> 4) & 1 == 0) return state.yd & 0xFFFF;
    const ri: u32 = (w4 >> 5) & 0xF;
    const v = (state.getY(if (ri == 0) 0 else state.e[ri]) orelse 0) & 0xFFFF;
    yd_new.* = v;
    return v;
}

/// The 7-word 0x00 bundle and 0x01 (head[29] inert), slots latched then
/// written (fact 227-230, 234, 241-244, 286):
/// s slot s<w6[15:12]> <- mux w6[3:1] (0 / sub / sub / D << 8 / D << 7 / D / #head[26:11] / 0),
///   sub-mux w5[24:23] (#imm / 1 / the w1[10:7] op / D), D = x00D (595, 724);
/// Y store Y:[e<w4[8:5]>] <- s<w4[16:13]>, X store X:[A<w2[22:18]>] <- sx24 s<w2[13:10]>,
///   enabled by w5[5:4] / w5[2:1] = 11 on 0x00 and 8 bits higher on 0x01;
/// ALU slot s<w6[7:4]> <- ALU05[head[10:5]](s<w6[23:20]>, s<w2[5:2]>), shift w2[9:6], m w5[29:27] (725);
/// MAC slot s<w6[11:8]> <- w4[23] = 1: xd (w4[17] = 1); else acc[15:0],
///   acc = mode w1[13:11]({s<w2[13:10]> : X_lo}, 2 s<w6[27:24]> s<w6[31:28]>),
///   X_lo = sx24 s<w4[15:13]>, or xd << 8 when w4[15:13] = 0 (755);
/// multiply s<w6[19:16]> <- mode w1[13:11](X = s<w2[13:10]>, P = s*s >> 23 (24 if w1[17])
///   rounded when w1[15] = 1);
/// control w3[4:0]: jr +w1[25:18], ja w1[25:18], two delay slots.
/// The 0x01 ALU slot s<w6[7:4]> (fact 498-500): w5[3:2] = 0x is the class-05 adder,
/// alu_word with a = s<w6[23:20]>, b = s<w2[5:2]>, m = w5[29:27], shift w2[9:6]; w4[19] inert.
/// w5[3:2] = 10 (source OPEN) and 11 (yd, not modelled) are refused, as are non-add codes with
/// a or m set.
fn x01Alu(state: *const State, h: u32, w2: u32, w5: u32, w6: u32) RunError!u32 {
    if ((w5 >> 3) & 1 == 1) return RunError.UnknownForm;
    const code: u32 = (h >> 5) & 0x3F;
    const a_idx: u32 = (w6 >> 20) & 0xF;
    const m: u32 = (w5 >> 27) & 7;
    const b: i64 = sx24(state.s[(w2 >> 2) & 0xF]);
    const i: i64 = (w2 >> 6) & 0xF;
    if (code == 0x1C) return x01Xori(m, b, i);
    if (code == 0x06) return x01Asr(m, b, i, sx24(state.s[a_idx]));
    return adderSlot(state, code, w2, a_idx, m);
}

/// The 0x00 / 0x01 class-05 slot over a = s<a_idx>, b = s<w2[5:2]>, shift w2[9:6], m (499, 725):
/// adder codes take a and m; other codes with a or m set are OPEN, refused.
fn adderSlot(state: *const State, code: u32, w2: u32, a_idx: u32, m: u32) RunError!u32 {
    const adder = switch (ALU05[code]) {
        .add, .addi, .sub => true,
        else => false,
    };
    if (!adder and (a_idx != 0 or m != 0)) return RunError.UnknownForm;
    const word: u32 = (code << 5) | (((w2 >> 6) & 0xF) << 19) | (m << 23);
    return (try aluWord(word, sx24(state.s[a_idx]), sx24(state.s[(w2 >> 2) & 0xF]))) orelse RunError.UnknownForm;
}

/// 0x01 slot xori (fact 502): m over b and i = w2[9:6], a ignored.  m5 counts the
/// redundant sign bits at 24 bits (24 for 0, 23 for -1).
fn x01Xori(m: u32, b: i64, i: i64) RunError!u32 {
    const r: i64 = switch (m) {
        0 => b ^ i,
        1 => ~(b ^ i),
        2 => b | i,
        3 => b & i,
        4 => ~i,
        5 => blk: {
            // norm(-1) = 23, norm(-2) = 22 (667 follow-up)
            if (b == 0) break :blk 24;
            const v: u32 = @intCast((if (b < 0) ~b else b) & M24);
            break :blk @as(i64, @clz(v)) - 9;
        },
        6 => i,
        7 => if (b < 0) b else i,
        else => unreachable,
    };
    return @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
}

/// 0x01 slot asr (fact 503-504, 506): ADDER_M[m](x = i, y = b) >> s<a>, arithmetic,
/// a < 0 shifting left; m7 is |b| (i ignored).  Counts >= 24 shift everything out; a left
/// shift past 24 bits wraps (measured on a positive value; negative overflow and counts below
/// -23 are refused, as are sums past 24 bits and |-2^23|).
fn x01Asr(m: u32, b: i64, i: i64, a: i32) RunError!u32 {
    if (a < -23) return RunError.UnknownForm;
    const v: i64 = if (m == 7) blk: {
        if (b == -0x800000) return RunError.UnknownForm;
        break :blk if (b < 0) -b else b;
    } else blk: {
        const t = adderM(@intCast(m), i, b, 0);
        break :blk t.x + t.y + t.c;
    };
    if (v < -0x800000 or v > 0x7FFFFF) return RunError.UnknownForm;
    if (a >= 0) return @as(u32, @truncate(@as(u64, @bitCast(v >> @intCast(@min(a, 24)))))) & M24;
    const r: i64 = v << @intCast(-a);
    if (v < 0 and r < -0x800000) return RunError.UnknownForm;
    return @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
}

/// 0x00's asr (727, 731, 732): ADDER_M[m](x = w2[8:6], y = b) >> s<a>, 696's class-05 asr
/// (left shifts truncated, right arithmetic); w2[9] negates the count, as w5[5] does on x02.
/// Every m measured (732, 754).
fn x00Asr(count: u32, b: i64, m: u32, n: u32) RunError!u32 {
    const t = adderM(@intCast(m), n & 7, b, 0);
    const v: i64 = t.x + t.y + t.c;
    if (v < -0x800000 or v > 0x7FFFFF) return RunError.UnknownForm;
    const c: u32 = if (n & 8 != 0) (0 -% count) & M24 else count & M24;
    return alu05Shift(c, @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24, .asr);
}

/// Fact 646's condition code n over one predicate p: 0 / 1 / 3 when !p, 2 / 5 / 7 when p,
/// 6 / 9 always, the rest never.  0x00's codes 0x14 / 0x23 read it on p4 (749, 751), x18 class
/// 011's S codes on p3 (752).
fn cond646(n: u32, p: bool) bool {
    return switch (n) {
        0, 1, 3 => !p,
        2, 5, 7 => p,
        6, 9 => true,
        else => false,
    };
}

/// The 0x00 class-05 slot (725, 727-729, 732): 0x01's a = s<w6[23:20]> and m = w5[29:27], n = w2[9:6].
/// 0x14 adds; 0x23 adds unshifted for n in {0, 1, 3, 9} and is a for n in {2, 4, 8, 15};
/// 0x14 splits on n too (732); 0x06 is x00Asr; 0x26 selects b when ADDER_M[m](a, b) < 0, else a.
/// Unmeasured corners refused.
fn x00Alu(state: *const State, h: u32, w2: u32, w5: u32, w6: u32) RunError!u32 {
    const code: u32 = (h >> 5) & 0x3F;
    const a_idx: u32 = (w6 >> 20) & 0xF;
    const m: u32 = (w5 >> 27) & 7;
    const n: u32 = (w2 >> 6) & 0xF;
    const a: i64 = sx24(state.s[a_idx]);
    const b: i64 = sx24(state.s[(w2 >> 2) & 0xF]);
    return switch (code) {
        0x06 => x00Asr(state.s[a_idx], b, m, n),
        // 727, 732, 749, 750: never shifts; (x, y, c) = ADDER_M[m](a, b): n in {0, 1, 3, 6, 9}
        // (646's condition table read false) x + y + c, other n ~x + ~y + c.
        0x14 => blk: {
            const t = adderM(@intCast(m), a, b, 0);
            const r: i64 = if (cond646(n, state.p[4] != 0)) t.x + t.y + t.c else ~t.x + ~t.y + t.c;
            break :blk @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
        },
        // 729, 749: never shifts; the same n split, the other result a.
        0x23 => if (cond646(n, state.p[4] != 0)) adderSlot(state, 0, w2 & ~@as(u32, 0xF << 6), a_idx, m) else @as(u32, @truncate(@as(u64, @bitCast(a)))) & M24,
        // 728, 753: select on the adder's sign, every m; n and p4 ignored.
        0x26 => blk: {
            const t = adderM(@intCast(m), a, b, 0);
            const sum: i64 = t.x + t.y + t.c;
            if (sum < -0x800000 or sum > 0x7FFFFF) break :blk RunError.UnknownForm;
            break :blk @as(u32, @truncate(@as(u64, @bitCast(if (sum < 0) b else a)))) & M24;
        },
        else => adderSlot(state, code, w2, a_idx, m),
    };
}

fn x01Table(state: *const State, h: u32, w4: u32, w5: u32, op: u32, imm: u32) RunError!u32 {
    const y: u32 = state.r[(h >> 27) & 0xF];
    if (op == 10) return (y +% imm) & 0xFFFF;
    if (op == 11) return (y -% imm) & 0xFFFF;
    if ((w5 >> 11) & 1 == 1) return if (op == 8) imm else try agu10Eval(op, state.e[(w4 >> 5) & 0xF], y);
    return x00Op(true, op, state.e[(w4 >> 5) & 0xF], state.e[(w4 >> 1) & 0xF]);
}

/// A zero head over 0xB5B5B5B5 syllables, the paint a halt's shadow runs (1233, 1234), in
/// normal flow (1237: four seed sets, two passes each).  With the paint's fields:
///   s<w6[19:16]> <- s<w4[16:13]> + round(2 a b / 2^24), a = s<w6[27:24]>, b = s<w6[31:28]>
///   s<w6[7:4]> <- -s<w2[5:2]> << w2[9:6], and e<w1[6:3]> <- its low 16 bits (before yd)
///   e<w4[12:9]>, R<{w4[0], w3[31:29]}>, A<w3[19:15]> <- R<w4[27:24]>
///   Y:[e<w4[8:5]>] <- s<w4[16:13]> low 16 (x00's Y store slot)
/// The MAC dest w6[11:8] and the s-slot dest w6[15:12] write 0 (single-bit flips), and here
/// share their dests with the two writes above, which land.  Both s results are ORed with yd's
/// 16 bits (1240); 1239's post-halt +1 was the flag read's yd, not the halt.
fn execX00Painted(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w6 = bundle[6];
    const a: i64 = sx24(state.s[(w6 >> 24) & 0xF]);
    const b: i64 = sx24(state.s[(w6 >> 28) & 0xF]);
    const hi: i64 = sx24(state.s[(w4 >> 13) & 0xF]);
    // 1240: both results OR in yd's 16 bits (0 from reset, then the last Y read).
    const yd: u32 = state.yd & 0xFFFF;
    const mpy: u32 = @truncate(@as(u64, @bitCast(hi + ((2 * a * b + (1 << 23)) >> 24))) | yd);
    const neg: i64 = -@as(i64, sx24(state.s[(w2 >> 2) & 0xF]));
    const alu_raw: u32 = @truncate(@as(u64, @bitCast(neg << @intCast((w2 >> 6) & 0xF))));
    const alu: u32 = alu_raw | yd;
    const y: u32 = state.r[(w4 >> 24) & 0xF];
    const y_addr: u32 = state.e[(w4 >> 5) & 0xF];
    const y_val: u32 = state.s[(w4 >> 13) & 0xF] & 0xFFFF;
    state.s[(w6 >> 8) & 0xF] = 0;
    state.s[(w6 >> 12) & 0xF] = 0;
    state.s[(w6 >> 16) & 0xF] = mpy & M24;
    state.s[(w6 >> 4) & 0xF] = alu & M24;
    // 1240: e<w1[6:3]> takes the result before yd's OR (0xB740 for every yd).
    state.e[(w1 >> 3) & 0xF] = alu_raw & 0xFFFF;
    state.e[(w4 >> 9) & 0xF] = y;
    state.r[((w4 & 1) << 3) | (w3 >> 29)] = y;
    state.setA((w3 >> 15) & 0x1F, y);
    state.putY(gpa, y_addr, y_val) catch return RunError.OutOfMemory;
}

fn execX00(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const w6 = bundle[6];
    const x01 = (h & 0x1F) == 0x01;
    if (h == 0 and std.mem.allEqual(u32, bundle[1..7], 0xB5B5B5B5)) return execX00Painted(gpa, state, bundle);
    // 0x01 also writes e<w4[12:9]>, value OPEN (fact 669): refused when nonzero.
    if (x01 and (w4 >> 9) & 0xF != 0) return RunError.UnknownForm;
    const imm: u32 = (h >> 11) & 0xFFFF;
    const r_y_pre: u32 = state.r[(h >> 27) & 0xF];
    const a_lane_src: u32 = state.readA((w3 >> 5) & 0x1F);
    // 1535 (mk384): e<w4[12:9]> <- e<w4[4:1]> + 1, read before the bundle's writes, with w5[3:1] = 0:
    // 00000000 08b402c8 .. 40300412 06000000 writes e2 <- e9 + 1 (both seed sets; route 0x10BB) beside its e
    // slot's e9 <- 0.  The w5[3:1] != 0 words count down with a p write instead (00845060 00000038 ..,
    // 00004000 00340000 ..'s 1116); that split is INFERRED.
    const e_step_dest: u32 = (w4 >> 9) & 0xF;
    const e_step_val: u32 = (state.e[(w4 >> 1) & 0xF] +% 1) & 0xFFFF;
    const e_step = !x01 and e_step_dest != 0 and (w5 >> 1) & 7 == 0;
    // 1547: the e slot's fresh Y word, read before the bundle's writes (only on that path).
    const e_fresh = !x01 and (w1 >> 3) & 0xF != 0 and (w5 >> 4) & 1 == 1 and (w1 >> 7) & 0xF == 0;
    const e_y: u32 = if (!e_fresh) 0 else (state.getY(if ((w4 >> 5) & 0xF == 0) 0 else state.e[(w4 >> 5) & 0xF]) orelse 0) & 0xFFFF;

    const s_dest: u32 = (w6 >> 12) & 0xF;
    // A fresh Y read through sub-mux 11 sets yd (after 595), committed with the writes.
    var yd_new: ?u32 = null;
    const s_val: u32 = if (s_dest == 0) 0 else blk: {
        const src: u32 = (w6 >> 1) & 7;
        const sub: u32 = (w5 >> 23) & 3;
        const op: u32 = (w1 >> 7) & 0xF;
        if (x01 and op != 2 and !(sub == 2 and (src == 1 or src == 2))) return RunError.UnknownForm;
        const sub_val: u32 = switch (sub) {
            0 => imm,
            1 => 1,
            // 0x01 (508, 509): rows 10/11 are y + i, y - i (y = R<head[30:27]>, i = head[26:11]).
            // The rest is w5[11] = 1: AGU10 (x = e<w4[8:5]>), 0: 234's table (512).
            2 => if (x01) try x01Table(state, h, w4, w5, op, imm) else try x00Op(x01, op, state.e[(w4 >> 5) & 0xF], state.e[(w4 >> 1) & 0xF]),
            3 => if (x01) return RunError.UnknownForm else x00D(state, w4, w5, &yd_new),
            else => unreachable,
        };
        break :blk switch (src) {
            0, 7 => 0,
            // 726, 729: sub-mux D sign-extends on mux 1, zero-extends on mux 2.
            1 => if (sub == 3) sx16To24(sub_val) else sub_val,
            2 => sub_val,
            // 724, 726: muxes 3/4/5 ignore w5[24:23]; 3 = D << 8, 4 = zx(D) << 7, 5 = zx(D).
            3, 4, 5 => blk2: {
                if (x01) return RunError.UnknownForm;
                const d = x00D(state, w4, w5, &yd_new);
                break :blk2 switch (src) {
                    3 => (d << 8) & M24,
                    4 => d << 7,
                    else => d,
                };
            },
            6 => imm,
            else => unreachable,
        };
    };

    const ye: u5 = if (x01) 12 else 4;
    const xe: u5 = if (x01) 9 else 1;
    const y_on = (w5 >> ye) & 3 == 3;
    const x_on = (w5 >> xe) & 3 == 3;
    const y_addr: u32 = state.e[(w4 >> 5) & 0xF];
    const y_val: u32 = state.s[(w4 >> 13) & 0xF] & 0xFFFF;
    const x_addr: u32 = state.readA((w2 >> 18) & 0x1F);
    const x_src: u32 = (w2 >> 10) & 0xF;
    const x_val: u32 = if (x01 and x_src == 0) (state.xd << 8) & M24 else state.s[x_src] & M24;

    const alu_dest: u32 = (w6 >> 4) & 0xF;
    const alu_val: u32 = if (alu_dest == 0) 0 else if (x01) try x01Alu(state, h, w2, w5, w6) else blk: {
        if ((w4 >> 19) & 1 == 1) return RunError.UnknownForm;
        break :blk try x00Alu(state, h, w2, w5, w6);
    };

    const mode: u32 = (w1 >> 11) & 7;
    const xs: i64 = sx24(state.s[(w2 >> 10) & 0xF]);
    // 1238: 0x00 multiplies full 24-bit operands (x00.mac, 0x3456AB x 0xD63C1F); 0x01 is
    // measured inside 16 bits only.
    const pa: i64 = if (x01) sx16(state.s[(w6 >> 24) & 0xF]) else sx24(state.s[(w6 >> 24) & 0xF]);
    const pb: i64 = if (x01) sx16(state.s[(w6 >> 28) & 0xF]) else sx24(state.s[(w6 >> 28) & 0xF]);
    const mac_dest: u32 = (w6 >> 8) & 0xF;
    const mac_val: u32 = if (mac_dest == 0) 0 else blk: {
        if ((w4 >> 23) & 1 == 1) {
            // 1234: partly painted words land here; the full paint runs as execX00Painted
            // (1237), and the rest of this MAC row stays refused.
            if ((w4 >> 17) & 1 == 0) return RunError.UnknownForm;
            // 1524 (mk378, mk379, ck11): with w4[31] set, the word X:[A<w2[22:18]>] the bundle reads, 24 bits
            // (00000000 204c0008 .. s7 <- X:[A4]: 0x316240, 0xC50A40 from seeded X; w4[20] clear alike); with
            // w4[31] clear, xd (own-x00xd; 00000000 00000000 ..'s jump word, s4 = 4 on the route).  Kit 379's
            // w4[31]-clear 00000000 204c0008 .. jumped out of the kit, so the split rests on those words.
            if ((w4 >> 31) & 1 == 1) break :blk (state.readX(x_addr) orelse 0) & M24;
            break :blk state.xd & 0xFFFF;
        }
        if (mode == 0) break :blk 0;
        // 755: w4[15:13] = 0 reads X_lo = xd << 8, not s0.
        const xl: u32 = (w4 >> 13) & 7;
        const x_lo: u32 = if (xl == 0) (state.xd << 8) & M24 else state.s[xl];
        const x40: i64 = (xs << 24) + sx24(x_lo);
        const p2: i64 = 2 * pa * pb;
        const acc: i64 = switch (mode) {
            3 => x40,
            // 1238: 0x00 mode 4 is the product alone.
            4 => if (x01) return RunError.UnknownForm else p2,
            5 => x40 + p2,
            6 => p2 - x40,
            7 => x40 - p2,
            else => return RunError.UnknownForm,
        };
        // 1238: 0x00's low half is 24 bits (0x5DB92, 0xFC246E); 0x01's is measured at 16.
        break :blk @truncate(@as(u64, @bitCast(acc)) & if (x01) @as(u64, 0xFFFF) else M24);
    };
    const mpy_dest: u32 = (w6 >> 16) & 0xF;
    const mpy_val: u32 = if (mpy_dest == 0) 0 else blk: {
        // 0x00 mode 0 with w4[22] (316's swap; 550): a memory word instead of the product,
        // X:[A<w2[22:18]>] (408's address, read by the bundle itself) when w4[18] = 0, else
        // Y:[e<w4[8:5]>] with w5[4]; yd (w5[4] = 0) is unmeasured.
        if (!x01 and mode == 0 and (w4 >> 22) & 1 == 1) {
            if ((w4 >> 18) & 1 == 0) break :blk state.readX(state.readA((w2 >> 18) & 0x1F)) orelse 0;
            if ((w5 >> 4) & 1 == 0) return RunError.UnknownForm;
            break :blk (state.getY(state.e[(w4 >> 5) & 0xF]) orelse 0) & 0xFFFF;
        }
        // 762: 0x00 mode 0 without w4[22] writes 0; product and X unused.
        if (!x01 and mode == 0) break :blk 0;
        // 0x01 mode 4 (496, 507): rnd(a * b >> 23), X ignored, w4[22] inert; measured with
        // w1[17:14] = 0010 and operands inside 16 bits only.
        if (x01 and mode == 4) {
            if ((w1 >> 14) & 0xF != 0b0010) return RunError.UnknownForm;
            if (sx24(state.s[(w6 >> 24) & 0xF]) != pa or sx24(state.s[(w6 >> 28) & 0xF]) != pb)
                return RunError.UnknownForm;
            break :blk @truncate(@as(u64, @bitCast(roundShr(pa * pb, 23))) & M24);
        }
        if ((w1 >> 14) & 1 == 0) return RunError.UnknownForm;
        const sh: u6 = if ((w1 >> 17) & 1 == 1) 24 else 23;
        const bias: i64 = if ((w1 >> 15) & 1 == 1) @as(i64, 1) << (sh - 1) else 0;
        const p: i64 = (pa * pb + bias) >> sh;
        const r: i64 = switch (mode) {
            3 => xs,
            4 => if (x01) return RunError.UnknownForm else p,
            5 => xs + p,
            6 => p - xs,
            7 => xs - p,
            else => return RunError.UnknownForm,
        };
        break :blk @truncate(@as(u64, @bitCast(r)) & M24);
    };

    const ctl: u32 = w3 & 0x1F;
    // 888, 926, 928: ctl 4 lands at the arm's base + w1[31:18].
    const target: usize = state.call_base + ((w1 >> 18) & 0x3FFF);
    switch (ctl) {
        // q + sx15({w2[0], w1[31:18]}), two delay slots, no link (575, retracting 572-574).
        // 772 (retracting 578's hidden state): condition c = w4[31:28] tests p<c> (p0 reads 1),
        // measured under control 3 only; other controls keep c = 0.
        1, 3, 0xE, 0x11, 0x13, 0x16, 0x17 => {
            // 946: 0x01 reads its condition from w1[5:3] (w4 inert), same sense as 0x00; indices
            // 4 and 5 are unmeasured on 0x01: refused.
            const c: u32 = if (x01) (w1 >> 3) & 7 else bundle[4] >> 28;
            if (x01 and ctl == 3 and (c == 4 or c == 5)) return RunError.UnknownForm;
            // 882: ctl 1 jumps whatever c holds.
            if (c != 0 and ctl != 3 and ctl != 1) return RunError.UnknownForm;
            const f15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
            if (ctl == 1 or state.p[c] != 0) state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        },
        // 881: 0x00 ctl 2 is the same relative jump taken when p<w4[31:28]> is 0 (p0 reads 1,
        // never taken); delay slots and any link are unmeasured, run as ctl 1/3's.
        // 946: 0x01 takes c from w1[5:3] (4 and 5 refused), same sense.
        2 => {
            const f15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
            const c: u32 = if (x01) (w1 >> 3) & 7 else bundle[4] >> 28;
            if (x01 and (c == 4 or c == 5)) return RunError.UnknownForm;
            if (state.p[c] == 0) state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        },
        // 888: a call: two delay bundles, then the target; 911's return comes back after the
        // delay bundles.  1042: a call with a link still open replaces it (one link register:
        // a call taken after another's leaves the first return point unrun); a call in
        // another's delay bundles stays refused.
        4 => {
            if (state.call_pending) return RunError.UnknownForm;
            state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
            state.call_pending = true;
            state.call_pending_moves = true;
        },
        // 911: 0x00 control 5 under a call returns to the link after two delay bundles.  1103:
        // the return empties the link, and a return with the link empty lands at absolute
        // 0x2FB (a second return after a call, a return with no call, after an engine reset;
        // A and e seeds do not move it).
        5 => if (!x01) {
            const called = state.link != null;
            const back: usize = state.link orelse empty_link;
            state.pending_jmp_offset = @as(i32, @intCast(back)) - @as(i32, @intCast(state.pc));
            state.link = null;
            state.call_pending_moves = true;
            // 938, 1697 (kit 576, ck142): with w4[5], w5[4] and w5[31] set the return clears p<w2[17:14]>
            // when Y:[e1] is nonzero and leaves it when the cell is 0 (00000000 00000000 ..). Measured under
            // a call only.
            const tests_y = (bundle[4] >> 5) & 1 == 1 and (bundle[5] >> 4) & 1 == 1 and bundle[5] >> 31 == 1;
            if (called and tests_y and (state.getY(state.e[1] & 0xFFFF) orelse 0) != 0) {
                const pd: u32 = (w2 >> 14) & 0xF;
                if (pd != 0) state.p[pd] = 0;
            }
        },
        // 759: 0x00 END: two delay slots run, then the normal halt; target fields inert, no link.
        6, 7 => {
            if (x01) return RunError.UnknownForm;
            state.end_pending = true;
        },
        // 315 (768, retracting 761): 0x08 / 0x0D fall through and park the next arm.  A bare 0x08
        // in an otherwise empty bundle wedged (230): refused.
        8, 0xD => {
            if (x01) return RunError.UnknownForm;
            if (w1 | w2 | w4 | w5 | w6 | (h & ~@as(u32, 0x1F)) | (w3 & ~@as(u32, 0x1F)) == 0) return RunError.UnknownForm;
            state.next_arm_parks = true;
        },
        // 987: 0x00 ctl 0x0F parks on p<w4[31:28]> (p13 measured: set parked with no done
        // bit, clear fell through).  990: a measured run resumes a park at its fall-through
        // (p7 set) and runs on.  Play resumes every park but the one at packet_end_at,
        // which ends the packet as ctl 6's END; frames refuse the parked run.
        0xF => {
            if (x01) return RunError.UnknownForm;
            const c: u32 = bundle[4] >> 28;
            if (state.p[c] != 0 or c == 0) {
                if (!state.resume_after_wait) return RunError.UnknownForm;
                if (state.packet_end_at == state.pc) state.end_pending = true;
            }
        },
        0, 0xC, 0x18, 0x10, 0x12, 0x14, 0x15, 0x19, 0x1A, 0x1C => {},
        else => return RunError.UnknownForm,
    }

    // The 0x01 R slot (fact 320, 321, 425, 505): R<{w4[0], w3[31:29]}> <- w5[21] = 1:
    // AGU10[w1[10:7]](y = R<head[30:27]>, i = head[26:11]), fns 8 (i), 10 (y+i), 11 (y-i) and
    // 14 (y) measured; w5[21] = 0: Y:[e<w4[8:5]>], Y:[0] at index 0.  Reads before this
    // bundle's writes.  0x00 has the same slot (516) and three more sources: w5[26:25] = 11 the
    // immediate, 10 zero, and w5[25] = 1 in mode 4 the low 16 bits of s<w6[27:24]> *
    // s<w6[31:28]>, doubled unless w1[17].  On 0x01 the product route holds too (522); the
    // immediate and zero bits read Y there (505; OPEN).
    const r_dest: u32 = ((w4 & 1) << 3) | (w3 >> 29);
    const r_val: u32 = if (r_dest == 0) 0 else blk: {
        if ((w5 >> 21) & 1 == 0) {
            const sel: u32 = (w5 >> 25) & 3;
            if (sel == 3 and !x01) break :blk imm;
            if (sel == 2 and !x01) break :blk 0;
            if (sel == 1 and mode == 4) {
                break :blk productLow(state.s[(w6 >> 24) & 0xF], state.s[(w6 >> 28) & 0xF], w1);
            }
        }
        if ((w5 >> 21) & 1 == 1) {
            const y: u32 = state.r[(h >> 27) & 0xF];
            break :blk switch ((w1 >> 7) & 0xF) {
                // 969: fn 0 is x = e<w4[8:5]> on 0x00 too, as 509 has it on 0x01.
                0 => state.e[(w4 >> 5) & 0xF] & 0xFFFF,
                8 => imm,
                10 => (y +% imm) & 0xFFFF,
                11 => (y -% imm) & 0xFFFF,
                14 => y & 0xFFFF,
                else => return RunError.UnknownForm,
            };
        }
        // 0x00 with w5[4] = 0 reads yd, the last Y read, not a fresh word (550).
        if (!x01 and (w5 >> 4) & 1 == 0) break :blk state.yd & 0xFFFF;
        const ri: u32 = (w4 >> 5) & 0xF;
        break :blk (state.getY(if (ri == 0) 0 else state.e[ri]) orelse 0) & 0xFFFF;
    };

    if (y_on) state.putY(gpa, y_addr, y_val) catch return RunError.OutOfMemory;
    if (x_on) state.putX(gpa, x_addr, x_val) catch return RunError.OutOfMemory;
    if (r_dest != 0) state.r[r_dest] = r_val;
    // 1333: 889e1001 00000500 f000c000 20000100 00000000 c0200900 00000000 (an x01) also writes
    // e1 with the value it writes R1 (silicon e1 0x2EBF -> 0x13C2 beside R1 0 -> 0x13C2).  Its
    // e fields (w4[12:9], w1[6:3]) are 0: which field names e1 is OPEN.  Only that word.
    if (r_dest != 0 and wordsEq(bundle, &.{ 0x889E1001, 0x00000500, 0xF000C000, 0x20000100, 0x00000000, 0xC0200900, 0x00000000 })) {
        state.e[r_dest] = r_val;
        // 1683 (kits 558, 559): it also writes p3 <- (A8 != 0) (889e1001 00000500 ..: the window_sequence
        // 0x4ED read; A8 0 .. 4, 0x280, 0xFFFF).
        state.p[3] = @intFromBool(state.readA(8) != 0);
    }
    // 1370: 989e59c1 00000502 a8010280 c0500020 00b40000 00200900 00000000 also writes e5 with the
    // value it writes R6 (silicon e5 0x80 -> 0x13CB beside R6 0 -> 0x13CB).  Which field names e5
    // is OPEN (1333's sibling landed in e1 beside R1).  Only that word.
    if (wordsEq(bundle, &.{ 0x989E59C1, 0x00000502, 0xA8010280, 0xC0500020, 0x00B40000, 0x00200900, 0x00000000 })) state.e[5] = r_val & 0xFFFF;
    // 1371 (mk148, mk149): that word also runs an A lane: A<w3[24:20]> <- A<w3[9:5]> - w4[23:17]
    // (A1 0x210 / 0x300 / 0x68 gave 0x1B6 / 0x2A6 / 0xE; i 0x5B, source A2 and destination A6 moved
    // as their fields).  Measured on that word with those three fields varied only.
    if (h == 0x989E59C1 and w1 == 0x00000502 and w2 == 0xA8010280 and w3 & ~@as(u32, 0x01F003E0) == 0xC0000000 and
        w4 & ~@as(u32, 0x00FE0000) == 0 and w5 == 0x00200900 and w6 == 0)
    {
        const ad: u32 = (w3 >> 20) & 0x1F;
        if (ad != 0) state.setA(ad, (a_lane_src -% ((w4 >> 17) & 0x7F)) & 0xFFFF);
    }
    // 1359 (mk130): 100031c1 4e54058a 00024280 80000003 00000081 00001800 00000000 (an x01 whose R slot loads
    // R12 <- Y:[e4]) also writes its Y address e<w4[8:5]> = e4 <- R<head[30:27]> - #head[26:11] (w1[10:7] =
    // 11, 508's y - i): R2 0x3002 gave 0x2FFC / 0x2FF2 for # = 6 / 0x10, and a longer program's R2 0x12A6
    // gave 0x12A0.  Only that word, any #. 1529 (census t1, kit 381): every x01 Y-read R slot (w5[21] = 0)
    // with w1[10:7] = 10 / 11 does: 882151c1 00000541 0380c0c0 40000000 00000060 00001800 00000000 writes e3
    // <- R1 + 0x42A (0x342B from gen.py's R1; on the route 0x14E4, where e0f42670 42160030 then reads the
    // 0x480 silicon shows).  Index 0 writes nothing.
    const fn_y = (w1 >> 7) & 0xF;
    if (x01 and r_dest != 0 and (w5 >> 21) & 1 == 0 and (fn_y == 10 or fn_y == 11) and (w4 >> 5) & 0xF != 0)
        state.e[(w4 >> 5) & 0xF] = (if (fn_y == 10) r_y_pre +% imm else r_y_pre -% imm) & 0xFFFF;
    // 842: this selector makes the rest of the run execute each bundle twice.
    if (!x01 and (w2 >> 14) & 0xF == 1 and (w4 >> 1) & 0xF == 2 and (w5 >> 3) & 1 == 1) state.x00_double = true;
    // 0x00's e slot (830, 831): e<w1[6:3]> <- the immediate; unmeasured on 0x01.
    const e_dest: u32 = (w1 >> 3) & 0xF;
    // 1547 (kits 395, 396): with w5[4] = 1 and w1[10:7] = 0 it takes the fresh Y:[e<w4[8:5]>] instead
    // (00000000 24840060 ..: e12 <- Y:[e10], 0x5A / 0x5A0 from two Y layouts, R7 4 / 0x10 inert). 000001c0
    // 000003b8 ..'s w1[10:7] = 7 (census: e7 <- e2 - R7) is OPEN.
    if (!x01 and e_dest != 0) state.e[e_dest] = if (e_fresh) e_y else imm;
    if (e_step) state.e[e_step_dest] = e_step_val;
    if (yd_new) |v| state.yd = v;
    if (s_dest != 0) state.s[s_dest] = s_val;
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
    if (mac_dest != 0) state.s[mac_dest] = mac_val;
    if (mpy_dest != 0) state.s[mpy_dest] = mpy_val;
    // 873: A<w3[23:20]> <- the immediate with w3[24] = 0, w4[21] = 1 and w5[26:25] = 11 (each flip stopped
    // it; 1468's w4[22:21] = 01 loads it too); unmeasured on 0x01.  1527 (census t1): with w4[22:21] = 00 it
    // takes R<w4[27:24]> after the R slot (00a729c0 .. A12 <- R12 = 0x300C; 000001c0 .. A5 <- R7's new 0);
    // INFERRED from those two words.  873's w4[21] flip (10) writes nothing. 1546 (kit 395): the R form needs
    // no w5[26:25] = 11 (00000000 24840060 .. 57100140 00000010: A5 <- R7 with w5[26:25] = 00, two seed
    // sets).
    const dest_a: u32 = (w3 >> 20) & 0xF;
    if (!x01 and dest_a != 0 and (w3 >> 24) & 1 == 0) {
        if ((w4 >> 21) & 1 == 1) {
            if ((w5 >> 25) & 3 == 3) state.setA(dest_a, imm);
        } else if ((w4 >> 22) & 1 == 0) {
            state.setA(dest_a, state.r[(w4 >> 24) & 0xF]);
        }
    }
}

const AGU14_F = [16]?u8{ 0, 1, 2, null, 4, 5, 6, 7, 9, 9, 1, 1, 1, 6, 1, 1 };

/// yagu, low5 0x14 with a class-100 second and S[25] (fact 100, 103):
/// v = AGU14[S[20:17]](x = e<S[24:21]>, y = R<S[16:13]>); e<S[24:21]> and
/// R<S[3:0]> <- v; s<S[7:4]> <- head[30] = 1: Y:[x] (and yd), else yd;
/// head target s<head[24:21]> <- S[28:27] = 0: 0, 1-2: v.
fn execYagu(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    const k: u32 = (sw >> 21) & 0xF;
    const x: u32 = state.e[k];
    const fn_ag = AGU14_F[(sw >> 17) & 0xF] orelse return RunError.UnknownForm;
    const v = try agu10Eval(fn_ag, x, state.r[(sw >> 13) & 0xF]);
    const s_dest: u32 = (sw >> 4) & 0xF;
    if (s_dest != 0) {
        if ((h >> 30) & 1 == 1) state.yd = (state.getY(x) orelse 0) & 0xFFFF;
        state.s[s_dest] = state.yd;
    }
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) {
        const m: u32 = (sw >> 27) & 3;
        if (m == 3) return RunError.UnknownForm;
        state.s[hd] = if (m == 0) 0 else v;
    }
    state.e[k] = v;
    if (sw & 0xF != 0) state.r[sw & 0xF] = v;
    // 1308: A<h[29:25]> <- #h[20:5], 1305's pair field (0b000094 8ac00d08: A5 <- 4).  A0 is left out: unmeasured.
    const a_dest: u32 = (h >> 25) & 0x1F;
    if (a_dest != 0) state.setA(a_dest, (h >> 5) & 0xFFFF);
}

/// ypair, low5 0x14 with a class-11x second and S[25] (fact 105):
/// s<2*S[2:0]> <- S[28:27] from class 110: 0 / e<head[8:5]> / e / 0xB600,
/// class 111: 0x5B00 / yd / #head[20:5] / 0.
fn execYpair(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    const dest: u32 = 2 * (sw & 7);
    if (dest == 0) return;
    const m: u32 = (sw >> 27) & 3;
    state.s[dest] = if (sw >> 29 == 0b110)
        (switch (m) {
            0 => 0,
            3 => 0xB600,
            else => state.e[(h >> 5) & 0xF],
        })
    else
        (switch (m) {
            0 => 0x5B00,
            1 => state.yd,
            2 => (h >> 5) & 0xFFFF,
            else => 0,
        });
}

/// ystm, low5 0x10 with a class-010 second (fact 109, 110): Y:[e<head[8:5]>]
/// <- s<S[15:12]> when S[17:16] = 11; v = head[26] = 1: AGU10[head[20:17]](x =
/// e<head[8:5]>, y = R<head[16:13]>, i = {S[11:0], head[31:28]}), else yd;
/// e<head[12:9]> and R<S[28:25]> <- v.  S[18] = 0 wedges.
fn execYstm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    if ((sw >> 18) & 1 == 0) return RunError.UnknownForm;
    const x: u32 = state.e[(h >> 5) & 0xF];
    const y: u32 = state.r[(h >> 13) & 0xF];
    // h[26] = 0 (514): s[17:16] = 10 reads Y:[e<h[8:5]>] fresh (and latches it); s[17] = 0
    // gives the stale latch.  h[26] = 1 with the store on: s[20] = 0 is AGU10B, 1 AGU10.
    const store_on = (sw >> 16) & 3 == 3;
    const i: u32 = ((sw & 0xFFF) << 4) | (h >> 28);
    // 868: with the store on, h[26] = h[27] = 0 runs op h[20:17] on the immediate: 1000 i, 1010
    // y + i, 1011 y - i (y = R<h[16:13]>; 868 measured them with R0, hence its i / -i; mk58, mk60:
    // R4 - 3, R4 - 9, R8 + 0x96, R8 + 0x83, R8 - 0x92 under two seed sets), 0010 0, 1110 x + 1;
    // e<h[12:9]> takes it.  Other ops, h[27] = 1 (a Y word), and the R / A / e side slots
    // (S[28:25], h[24:21], S[24:21]) are OPEN there.
    if (store_on and (h >> 26) & 3 == 0) {
        const v: u32 = switch ((h >> 17) & 0xF) {
            0b1000 => i & 0xFFFF,
            0b1010 => (y +% i) & 0xFFFF,
            0b1011 => (y -% i) & 0xFFFF,
            0b0010 => 0,
            0b1110 => (x +% 1) & 0xFFFF,
            else => return RunError.UnknownForm,
        };
        if ((sw >> 21) & 0xFF != 0 or (h >> 21) & 0xF != 0) return RunError.UnknownForm;
        state.putY(gpa, x, state.s[(sw >> 12) & 0xF] & 0xFFFF) catch return RunError.OutOfMemory;
        if ((h >> 9) & 0xF != 0) state.e[(h >> 9) & 0xF] = v;
        return;
    }
    const v: u32 = if ((h >> 26) & 1 == 0) blk0: {
        if ((sw >> 16) & 3 == 2) {
            state.yd = (state.getY(x) orelse 0) & 0xFFFF;
        }
        break :blk0 state.yd;
    } else if (store_on and (sw >> 20) & 1 == 0) agu10bEval((h >> 17) & 0xF, x, y) else blk: {
        break :blk switch ((h >> 17) & 0xF) {
            8 => i & 0xFFFF,
            10 => (y +% i) & 0xFFFF,
            11 => (y -% i) & 0xFFFF,
            else => |f| try agu10Eval(f, x, y),
        };
    };
    // 890: with h[26] = 0 and the store off, a fresh read with AGU10 fn h[20:17] 10 / 11 makes f = y + i / y
    // - i.  1525 (mk365, mk375, mk369): f goes to the side slot e<S[24:21]> when it is set, e<h[12:9]> then
    // taking the Y word (1360: 28f64690 46860000, e4 <- R2 - 2, e3 <- the word; 1376: a0142010 40440274, e2
    // <- R1 + 0x274A), else to e<h[12:9]> (890; 30179270 58160000: e9 <- R12 - 3, e3 kept; 30162670 54160000
    // e3 <- R1 - 3).  R<S[28:25]> takes the word. Other fns keep the Y word (OPEN).
    const fn_f = (h >> 17) & 0xF;
    const fn_read = (h >> 26) & 1 == 0 and !store_on and (fn_f == 10 or fn_f == 11);
    const fn10_read = fn_read and fn_f == 10;
    const f_val: u32 = if (fn_f == 10) (y +% i) & 0xFFFF else (y -% i) & 0xFFFF;
    const side: u32 = (sw >> 21) & 0xF;
    const e_val: u32 = if (fn_read and side == 0) f_val else v;
    // 925: on that fn 10 fresh-read form S[18] clears p1..p3 with h[28] = 1; 949: an h[28] = 0 word leaves p3
    // set.  The clear is data dependent (907), rule OPEN. 1686 (kits 558, 559): f0142030 44660010 clears
    // none, p all 1, over a zero, a positive and a negative Y word.  Only that word.
    const wf0142030 = h == 0xF0142030 and sw == 0x44660010;
    if (fn10_read and (sw >> 16) & 3 == 2 and (h >> 28) & 1 == 1 and !wf0142030) @memset(state.p[1..4], 0);
    // the fresh read only runs with the store off, so the order cannot show
    if (store_on) {
        state.putY(gpa, x, state.s[(sw >> 12) & 0xF] & 0xFFFF) catch return RunError.OutOfMemory;
    }
    if ((h >> 9) & 0xF != 0) state.e[(h >> 9) & 0xF] = e_val;
    if (fn_read and side != 0) state.e[side] = f_val;
    if ((sw >> 25) & 0xF != 0) state.r[(sw >> 25) & 0xF] = v;
    // 897: A<h[25:21]> mirrors the e write (A1 = e4 measured), as lde's A slot (882).  1506 (mk360): on 890's
    // fn 10 read it takes the Y word instead, as R<S[28:25]> does (4154a670 48160000: A10 = R4 = the word, e3
    // <- y + i, under two seed sets and any p).
    const dest_a: u32 = (h >> 21) & 0x1F;
    if (dest_a == 31) return RunError.UnknownForm;
    if (dest_a != 0) state.setA(dest_a, if (fn_read) v else e_val);
}

/// tst (fact 84, 85, 375): p<S[28:25]> <- cond<head[25:21]>(A<head[29:26]> - #S[5:3]), the
/// difference read as 16-bit signed.  The rows over all 32 conditions were measured on 15 A
/// values with S[5:3] = 0; 1011: cond 30 (!=) against S[5:3] = 1, 4-7 is A != k (seven
/// measured words).
fn execTst(state: *State, bundle: []const u32) RunError!void {
    if ((bundle[1] >> 25) & 0xF == 0) return RunError.UnknownForm; // p0 write: unmeasured
    state.p[(bundle[1] >> 25) & 0xF] = @intFromBool(tstCondOf(state, bundle));
}

/// tst's condition: cond h[25:21] of A<h[29:26]> - S[5:3] (16 bits).
fn tstCondOf(state: *const State, bundle: []const u32) bool {
    const h = bundle[0];
    const hk: u32 = (h >> 26) & 0xF;
    const sel: u5 = @intCast((h >> 21) & 0x1F);
    // 1724: the constant is 16 bits, S[18:3]: 1598's 22084000 compares with 0x800, and 24080060 with 12 (p2 =
    // 0 at A9 = 0xA, ck146).
    const k: u32 = (bundle[1] >> 3) & 0xFFFF;
    // 1326: A0 here is 649's latch of the previous bundle's result (0 unless a measured word set it).
    const a: u32 = if (hk == 0) state.a0_prev else state.readA(hk);
    return tstCond(sel, @truncate(a -% k));
}

/// Fact 375's 32 conditions on a 16-bit signed v; the +1 / -1 forms wrap at 16 bits.
fn tstCond(sel: u5, a: u16) bool {
    const v: i16 = @bitCast(a);
    return switch (sel) {
        2, 3, 5, 8, 9, 11, 14, 15, 17, 21, 28 => v > 0,
        0, 6, 12 => v +% 1 > 0,
        1, 7, 13 => v -% 1 > 0,
        4, 10 => v < 0 and v != std.math.minInt(i16),
        16 => v & 1 == 0,
        18 => true,
        19, 20, 22, 25 => false,
        23, 30 => v != 0,
        24, 31 => v == 0,
        26 => v >= 0,
        27 => v < 0,
        29 => v <= 0,
    };
}

/// low5 0x14 with a class-000 second and S[25] (fact 891, 42229314 0a200738):
/// A<head[28:25]> <- #head[20:5] (S[10] = 1; 0 takes R2 instead, OPEN) and s<head[24:21]> <-
/// sx16 fn S[20:17] of e<S[24:21]>: 0 e, 2 e + 1, 4 e - 1, 8 zero.  Only the measured mux
/// S[28:25] = 5 with S[31:29] = 0 runs; S[11] = 1 sets p1.  Reads before writes.
fn execX14A(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    if ((sw >> 25) & 0xF != 5 or sw >> 29 != 0 or (sw >> 10) & 1 == 0) return RunError.UnknownForm;
    const e: u32 = state.e[(sw >> 21) & 0xF];
    const v: u32 = switch ((sw >> 17) & 0xF) {
        0 => e,
        2 => e +% 1,
        4 => e -% 1,
        8 => 0,
        else => return RunError.UnknownForm,
    } & 0xFFFF;
    const dest_a: u32 = (h >> 25) & 0xF;
    const dest_s: u32 = (h >> 21) & 0xF;
    // 1330: ytst's X store (625) runs here too: with S[8] and S[3] set, X:[A<{S[2:0], h[31:30]}>]
    // <- s<S[7:4]>, the A read before this word's A write (42229314 0a200738 stored s3 = 1 at
    // X:[old A1] while loading A1 <- #h[20:5]).
    if ((sw >> 8) & 1 == 1 and (sw >> 3) & 1 == 1) {
        const ai: u32 = ((sw & 7) << 2) | (h >> 30);
        state.putX(gpa, state.readA(ai), state.s[(sw >> 4) & 0xF] & M24) catch return RunError.OutOfMemory;
    }
    if (dest_a != 0) state.setA(dest_a, (h >> 5) & 0xFFFF);
    if (dest_s != 0) state.s[dest_s] = sx16To24(v);
    if ((sw >> 11) & 1 == 1) state.p[1] = 1;
}

/// class-0A z move (fact 889): R<[25:22]> <- z and s<[29:26]> <- sx16(z); [21:5] and [31]
/// inert in the one word flipped (par's [21:20] = 11 and ldy's [9] keep their forms); reads
/// do not consume z.
fn execZmv(state: *State, head: u32) RunError!void {
    const dest_r: u32 = (head >> 22) & 0xF;
    const dest_s: u32 = (head >> 26) & 0xF;
    if (dest_r != 0) state.r[dest_r] = state.z & 0xFFFF;
    if (dest_s != 0) state.s[dest_s] = sx16To24(state.z & 0xFFFF);
    // 907: with [21:18] = 0101 a zero z clears p1..p3 (z = 0x920D writes no p).  Other
    // codes on a zero z are unmeasured: refused.
    if (state.z & 0xFFFF != 0) return;
    if ((head >> 18) & 0xF != 5) return RunError.UnknownForm;
    for (1..4) |i| state.p[i] = 0;
}

/// class-0A parallel move (fact 68, 69, 76): X:[A<[15:11]>] <- s<[19:16]>
/// with [21:20] = 11, and s<[30:26]> <- Y:[e<[8:5]>] (bit 9 set; without it
/// the address lags, OPEN).  The store reads the old s.
fn execPar(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const k: u32 = (head >> 26) & 0x1F;
    // Without bit 9 the load's address lags (OPEN): only an s0 target is let through.
    // R<[25:22]> also gets the load (fact 523, 7B368AAA writes R12); without bit 9 both
    // take the stale latch, unmodelled.
    const dest_r: u32 = (head >> 22) & 0xF;
    if ((head >> 9) & 1 == 0 and (k != 16 or dest_r != 0)) return RunError.UnknownForm;
    const xv: u32 = try stxValue(state, (head >> 16) & 0xF);
    // The X store through A0 lands at the previous bundle's immediate or result (649): refused.
    // Through A31 as execStx (1201, 649).
    const xa: u32 = (head >> 11) & 0x1F;
    if (xa == 0) return RunError.UnknownForm;
    state.putX(gpa, try stxAddr(state, xa), xv) catch return RunError.OutOfMemory;
    if ((head >> 9) & 1 == 0) return;
    if (k < 16) return RunError.UnknownForm;
    const yv: u32 = (state.getY(try yAddrE(state, (head >> 5) & 0xF)) orelse 0) & 0xFFFF;
    state.s[k - 16] = yv;
    if (dest_r != 0) state.r[dest_r] = yv;
}

/// mul13, low5 0x13, S class 101 with S[19] (fact 128):
/// s<S[14:11]> <- round(s<S[6:3]> * s<2*S[2:0] + head[31]> / 2^23).
/// mul13, low5 0x13 with S class 101 and S[19] (fact 128, 535): s<S[14:11]> <-
/// round(s<S[6:3]> * s<2*S[2:0] + head[31]> / 2^23) over 24-bit operands (697); the head ALU slot,
/// s<h[18:15]> <- alu_word(h, a = s<h[14:11]>, b = s<h[22:19]>); and with S[16:15] = 11
/// X:[A<h[30:26]>] <- s<S[28:25]>.  Everything reads before anything writes.  Refused:
/// S[18:17], S[23:22], S[10:7] (unmodelled), S[16:15] = 01/10 and one s for both writes.
fn execMul13(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    if ((sw >> 17) & 3 != 0 or (sw >> 22) & 3 != 0 or (sw >> 7) & 0xF != 0) return RunError.UnknownForm;
    const store: bool = switch ((sw >> 15) & 3) {
        0 => false,
        3 => true,
        else => return RunError.UnknownForm,
    };
    const dest: u32 = (sw >> 11) & 0xF;
    const alu_dest: u32 = (h >> 15) & 0xF;
    if (dest != 0 and dest == alu_dest) return RunError.UnknownForm;
    // 24x24 operands (697: 0x400000 * 0x400000 gives 0x200000).
    const prod: i64 = @as(i64, sx24(state.s[(sw >> 3) & 0xF])) * sx24(state.s[2 * (sw & 7) + (h >> 31)]);
    const alu_v: ?u32 = if (alu_dest == 0) null else try aluWord(h, sx24(state.s[(h >> 11) & 0xF]), sx24(state.s[(h >> 19) & 0xF])) orelse
        return RunError.UnknownForm;
    if (store) state.putX(gpa, state.readA((h >> 26) & 0x1F), state.s[(sw >> 25) & 0xF] & M24) catch return RunError.OutOfMemory;
    state.s[dest] = @truncate(@as(u64, @bitCast(roundShr(prod, 23))) & M24);
    if (alu_v) |v| state.s[alu_dest] = v;
}

fn execX10Alu(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    // 948: S1[15:14] = 00 also jumps q + 4 * S1[12:0] after two delay bundles (a measured word skips a loop;
    // own-x10alu0's halt sits in a delay slot). 1698 (kit 564): taken only with p<S1[20:17]> set (0a0001d0
    // 80a20017: p1, no other p matters); a field of 0 is unmeasured and taken as always.  A zero offset is
    // unmeasured and does not jump, nor does S1[30:28] != 0. 1711: head[31:30] are the offset's low bits:
    // with them all 8 such words measured land on an instruction, 7 without; measured on cd41a8d0 800203b4
    // and 09d91bb0 820203a6 (kit 573).
    const s1 = bundle[1];
    const ps = (s1 >> 17) & 0xF;
    const taken = ps == 0 or state.p[ps] != 0;
    if ((s1 >> 29) & 3 == 0 and (s1 >> 14) & 3 == 0 and s1 & 0x1FFF != 0 and taken) state.pending_jmp_offset = @intCast(4 * (s1 & 0x1FFF) + (h >> 30));
    // 1713 (kit 574): 00800410 with S1[15:14] = 01 reads one stream bit while p<S1[20:17]> is clear,
    // p<S1[28:25]> <- its negation (00800410 84044000 p2, 00800410 82024000 p1, 00800410 8a0a4000 p5); set,
    // it does nothing.
    if (h == 0x00800410 and (s1 >> 14) & 3 == 1) {
        if (state.p[ps] != 0 and ps != 0) return;
        const bit = streamBits(state, 1) orelse return;
        if ((s1 >> 25) & 0xF != 0) state.p[(s1 >> 25) & 0xF] = @intFromBool(bit == 0);
        return;
    }
    // 1712 (kits 568, 570, 573): 09da1bb0 is s<h[18:15]> <- s<h[14:11]> & s<h[29:26]>, with p<S1[28:25]> <-
    // (result == 0).
    if (h & 0xC3F807FF == 0x01D803B0) {
        const v = state.s[(h >> 11) & 0xF] & state.s[(h >> 26) & 0xF] & M24;
        if ((h >> 15) & 0xF != 0) state.s[(h >> 15) & 0xF] = v;
        if ((s1 >> 25) & 0xF != 0) state.p[(s1 >> 25) & 0xF] = @intFromBool(v == 0);
        return;
    }
    const dest: u32 = (bundle[1] >> 21) & 0xF;
    if ((h >> 5) & 0x3F == 0x3F and (h >> 23) & 7 == 2) {
        if (dest != 0) state.r[dest] = shiftM2((h >> 19) & 0xF, state.s[(h >> 11) & 0xF] & 0xFFFF, state.s[(h >> 26) & 0xF] & 0xFFFF);
        return;
    }
    const v = (try aluWord(h, sx24(state.s[(h >> 11) & 0xF]), sx24(state.s[(h >> 26) & 0xF]))) orelse return RunError.UnknownForm;
    if (dest != 0) state.r[dest] = v & 0xFFFF;
    // 846: the head word's own s dest takes it too (s15 <- s12 << 2 measured).
    if ((h >> 15) & 0xF != 0) state.s[(h >> 15) & 0xF] = v;
}

/// Code 0x3F under m2 (fact 269): #[22:21] = 00 is b, 01 is b << a, 1x
/// is b >> a; a left shift past the width gives 0, or 0xFFFF when #[20] = 1.
fn shiftM2(n: u32, a: u32, b: u32) u32 {
    return switch ((n >> 2) & 3) {
        0 => b,
        1 => if (a >= 16) (if ((n >> 1) & 1 == 1) 0xFFFF else 0) else (b << @intCast(a)) & 0xFFFF,
        else => if (a >= 16) 0 else b >> @intCast(a),
    };
}

fn execX03Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32, e_pre: [16]u32) RunError!void {
    _ = gpa;
    const w2 = bundle[2];
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const fn_op: u32 = (w2 >> 22) & 0x1F;
    const dest_a: u32 = (w3 >> 10) & 0x1F;
    const x_val: u32 = state.readA(w3 & 0x1F);
    const i_val: u32 = ((w5 & 1) << 15) | ((w4 >> 17) & 0x7FFF);
    // Second A dest (fact 193): A<w2[21:17]> <- fn(A<w3[4:0]>) by w2[26:22], fn 5 = x (670),
    // fn 0 = x + 1 (672, the one-bundle tap's pointer step), fns 1-3 agu_xr's x - 1, x + r,
    // x - r with r = R<w5[25:22]> (740, 741); other fns unmeasured. With w5[5] = 1 it is the
    // Y read Y:[e<w3[30:27]>].
    const acp_dest: u32 = (w2 >> 17) & 0x1F;
    // 1206 (inferred): x03.acp from A0 right after a head immediate may read A0 as that
    // immediate (649): refused. The #1 (Y read) form after lde matches x17 at 0, 1 and 2 nops.
    if (acp_dest != 0 and (w5 >> 5) & 1 == 0 and w3 & 0x1F == 0 and state.head_imm_last) return RunError.UnknownForm;
    const acp_val: u32 = if ((w5 >> 5) & 1 == 1) (state.getY(state.e[(w3 >> 27) & 0xF]) orelse 0) & 0xFFFF else switch (fn_op) {
        5 => x_val,
        0 => (x_val +% 1) & M24,
        1, 2, 3 => aguXrEval(fn_op, x_val, state.r[(w5 >> 22) & 0xF]),
        else => if (acp_dest != 0) return RunError.UnknownForm else 0,
    };
    // AGU table "5" = x + i (fact 164); 1225: every fn, measured with w3[18:15] = 0.
    if (dest_a != 0) {
        if (fn_op != 5 and (w3 >> 15) & 0xF != 0) return RunError.UnknownForm;
        state.setA(dest_a, x03AguSecond(fn_op, x_val, state.r[(w5 >> 22) & 0xF], i_val));
        // 1201: an x03.agu pin of A31 is an address stx stores through.
        if (dest_a == 31) state.a31_by = .agu;
    }
    if (acp_dest != 0 and acp_dest != dest_a) state.setA(acp_dest, acp_val);
    // The e counter (fact 349): e<2 * w4[2:0] + w3[31]> <- e<w3[26:23]> - 1, the source read
    // before the bundle; e0 as the destination is off.  Measured on the mode-5 A copy.
    // 1216: with the jump's w2[28] = 1 (the tap row) it writes 0 whatever e held (two values).
    const ec_dest: u32 = ((w4 & 7) << 1) | (w3 >> 31);
    const jump_counter = (bundle[2] >> 28) & 1 == 1;
    if (ec_dest != 0) state.e[ec_dest] = if (jump_counter) 0 else (e_pre[(w3 >> 23) & 0xF] -% 1) & 0xFFFF;
}

/// x03.agu's A<w3[14:10]> (1225): T[fn](x, r) + i over 16 bits.  fns 0-15 are agu_xr's
/// period-6 table; 16 is x >> 1, 17 x, 18 r + 1, 19 r - 1, 20 -r, 22 r, 23 / 24 x - r, 25 0,
/// and 21 / 26-31 subtract i from x instead of adding it.
fn x03AguSecond(fn_op: u32, x: u32, r: u32, i: u32) u32 {
    const v: u32 = switch (fn_op & 0x1F) {
        16 => ((x & 0xFFFF) >> 1) +% i,
        17 => x +% i,
        18 => r +% 1 +% i,
        19 => r -% 1 +% i,
        20 => (0 -% r) +% i,
        21, 26, 27, 28, 29, 30, 31 => x -% i,
        22 => r +% i,
        23, 24 => x -% r +% i,
        25 => i,
        else => |f| aguXrEval(f, x, r) +% i,
    };
    return v & 0xFFFF;
}

fn execX03Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 6) return RunError.UnknownForm;
    const head = bundle[0];
    const w1 = bundle[1];
    const w4 = bundle[4];
    const dest_s: u32 = (w4 >> 3) & 0xF;
    const a_hi: u32 = w1 & 0x7;
    const a_lo: u32 = (head >> 30) & 0x3;
    const a_idx: u32 = ((a_hi << 2) | a_lo) & 0x1F;
    // w5[1] = 1: X:[A<4*w1[2:0] + h[31:30]>] whatever w5[21] says (565).  w5[1] = 0: w5[21] = 1
    // reads Y:[e<w3[30:27]>] (190 / own-x03yrd), 0 delivers yd (565).
    const w5 = bundle[5];
    const fresh = (w5 >> 1) & 1 == 0 and (w5 >> 21) & 1 == 1;
    const v: u32 = if ((w5 >> 1) & 1 == 1)
        state.readX(state.readA(a_idx)) orelse 0
    else if (fresh)
        (state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0) & 0xFFFF
    else
        state.yd;
    if (fresh) state.yd = v;
    if (dest_s != 0) state.s[dest_s] = v;
}

/// x02's third slot (fact 182, 549): s<{w5[1:0], w4[31:30]}> <- alu_word over the head
/// ALU code h[10:5] with m = w5[8:6] and #n = w5[5:2], a = s<w4[25:22]>, b = s<w4[29:26]>,
/// read before the bundle's slots write (`s_pre`).  Only adder codes are measured: codes 0-2
/// shift left, 3/5 right, 4 right rounded, the rest unshifted; non-adder codes are OPEN.
fn execX02X3Pre(gpa: std.mem.Allocator, state: *State, bundle: []const u32, s_pre: [16]u32) RunError!void {
    _ = gpa;
    const w4 = bundle[4];
    const w5 = bundle[5];
    const dest_s: u32 = ((w5 & 3) << 2) | (w4 >> 30);
    if (dest_s == 0) return;
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    if (ALU05[code] == .add) {
        state.s[dest_s] = try x02X3Value(bundle, s_pre);
        return;
    }
    state.s[dest_s] = try x02X3Other(code, w5, s_pre[(w4 >> 22) & 0xF] & M24, s_pre[(w4 >> 26) & 0xF] & M24);
}

/// x02 third slot XOR_M[w5[8:6]] (628); f5 OPEN.
const X02_XOR_M = [8]?enum { xor, xnor, or_, and_, not_a, a }{ .xor, .xnor, .or_, .and_, .not_a, null, .a, .a };

/// The third slot's non-adder head codes (627, 628), w5[16] = 0 only: 6 asr and 7 asrrs of
/// b by a (w5[5] negates a), 22 / 31 XOR_M (22 then << w5[5:2]), 32 / 34 clear, and 0x10
/// a - b, as the alu's (1165; measured with m = 0 and #0 only).
fn x02X3Other(code: u32, w5: u32, a: u32, b: u32) RunError!u32 {
    if ((w5 >> 16) & 1 == 1) return RunError.UnknownForm;
    const n: u32 = if ((w5 >> 5) & 1 == 1) (0 -% a) & M24 else a;
    return switch (code) {
        6 => if ((w5 >> 2) & 7 != 0) RunError.UnknownForm else alu05Shift(n, b, .asr),
        7 => alu05Shift(n, b, .asrrs),
        22, 31 => blk: {
            const v: u32 = switch (X02_XOR_M[(w5 >> 6) & 7] orelse return RunError.UnknownForm) {
                .xor => a ^ b,
                .xnor => ~(a ^ b),
                .or_ => a | b,
                .and_ => a & b,
                .not_a => ~a,
                .a => a,
            };
            const sh: u5 = if (code == 22) @intCast((w5 >> 2) & 0xF) else 0;
            break :blk (v << sh) & M24;
        },
        32, 34 => 0,
        0x10 => if ((w5 >> 2) & 0x7F != 0) RunError.UnknownForm else (a -% b) & M24,
        else => RunError.UnknownForm,
    };
}

/// Whether x02's third slot computes alu code `code` with m, #n as a one-syllable alu does:
/// the adder codes through the same alu_word (182, 549), 0x10 sub and the asr / asrrs / clear
/// codes with no modifiers (627, 628, 1165).
pub fn x3RunsAlu(code: u32, m: u32, n: u32) bool {
    if (code > 0x3F) return false;
    if (ALU05[code] == .add) return true;
    return switch (code) {
        0x10, 6, 7, 32, 34 => m == 0 and n == 0,
        else => false,
    };
}

/// The third slot's alu_word value (182, 549), also the R slot's source with w5[31:30] = 10.
fn x02X3Value(bundle: []const u32, s: [16]u32) RunError!u32 {
    const w4 = bundle[4];
    const w5 = bundle[5];
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    const word: u32 = (code << 5) | (((w5 >> 6) & 7) << 23) | (((w5 >> 2) & 0xF) << 19);
    return try aluWord(word, sx24(s[(w4 >> 22) & 0xF]), sx24(s[(w4 >> 26) & 0xF])) orelse RunError.UnknownForm;
}

/// x02's R slot with w5[31:30] = 10 (594): the third slot's value, measured for head codes 0,
/// 3 and 0xE (a shift only with code 0), every m = w5[8:6].
fn x02RFromX3(state: *const State, bundle: []const u32) RunError!u32 {
    const w5 = bundle[5];
    const code: u32 = (bundle[0] >> 5) & 0x3F;
    const sh: u32 = (w5 >> 2) & 0xF;
    const code_ok = code == 0 or ((code == 3 or code == 0xE) and sh == 0);
    if (!code_ok) return RunError.UnknownForm;
    return try x02X3Value(bundle, state.s);
}

/// x02's w4 slot, s<w4[6:3]> <- by mode w4[13:11] (fact 186, 187, 191, 545, 548): 101
/// memory, X:[A<w4[21:17]>] when w5[14], else the Y side; 001 / 010 by the w5[29:28] override:
/// 00 the mode's own source (001 #head[26:11], 010 e<w3[30:27]>), 10 x01's T[w1[10:7]] (a =
/// e<w3[30:27]>, y = R<w5[25:22]>, b = e<w3[26:23]>; fns 0-2 seen), 01 A<w3[4:0]> + 1 (010 only;
/// 001 OPEN), 11 the Y side (a fresh read sign-extended, 863).
fn execX02Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w3 = bundle[3];
    const w4 = bundle[4];
    const w5 = bundle[5];
    const mode: u32 = (w4 >> 11) & 7;
    const e_src: u32 = state.e[(w3 >> 27) & 0xF];
    const v: u32 = if (mode == 5) blk: {
        if ((w5 >> 14) & 1 == 1) {
            // 739: w5[10:9] gates the read: 01 reads X memory; 00 / 10 / 11 (the store, 730) give xd.
            if ((w5 >> 9) & 3 != 1) break :blk state.xd;
            break :blk state.readX(state.readA((w4 >> 17) & 0x1F)) orelse 0;
        }
        break :blk x02YSide(state, bundle);
    } else switch ((w5 >> 28) & 3) {
        // 1249: mode 1's head[26:11] lands sign-extended (head fffff802 gave 0xFFFFFF).
        0 => if (mode == 1) sx16To24((bundle[0] >> 11) & 0xFFFF) else e_src,
        2 => switch ((bundle[1] >> 7) & 0xF) {
            0 => e_src,
            1 => state.r[(w5 >> 22) & 0xF],
            2 => state.e[(w3 >> 23) & 0xF],
            else => return RunError.UnknownForm,
        },
        1 => if (mode == 2) (state.readA(w3 & 0x1F) +% 1) & M24 else return RunError.UnknownForm,
        // 863: a fresh Y read (w5[12]) lands sign-extended (mode 001); 734's stale yd does not.
        else => if ((w5 >> 12) & 1 == 1) sx16To24(x02YSide(state, bundle)) else x02YSide(state, bundle),
    };
    // Read into s0, the word reaches no other slot of the bundle: s0 stays 0 (fact 652).
    const dest_s: u32 = (w4 >> 3) & 0xF;
    if (dest_s != 0) state.s[dest_s] = v;
}
fn execX12Aset(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s = bundle[1];
    // 1560 (kit 411): A<2 * S[2:0] + h[31]> (82c0a012 a0000000: A1 <- R5).
    const dest_a: u32 = 2 * (s & 0x7) + (head >> 31);
    const src_r: u32 = (head >> 13) & 0xF;
    // fact 522: S[10:8] = 101 also stores X:[A<S[19:15]>] <- sx24 s<S[7:4]>, the address
    // read before this bundle's A write.  Source index 0 is OPEN (neither s0 nor a constant).
    if ((s >> 8) & 7 == 5) {
        const src_s: u32 = (s >> 4) & 0xF;
        if (src_s == 0) return RunError.UnknownForm;
        const addr: u32 = state.readA((s >> 15) & 0x1F);
        state.putX(gpa, addr, state.s[src_s] & M24) catch return RunError.OutOfMemory;
    }
    // 1542 (kit 391): e<h[12:9]> <- R<h[16:13]> + e<h[8:5]>, read before the bundle's writes (02cd35f2
    // a0100001: e10 <- R9 + e15 under two seed sets).
    const dest_e: u32 = (head >> 9) & 0xF;
    const e_val: u32 = (state.r[src_r] +% state.e[(head >> 5) & 0xF]) & 0xFFFF;
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_a == 0) return;
    // 1554 (kit 365): plus A<h[29:26]> (20408012 a0000004: A8 <- A8 + R4, two seed sets); h[29:26] = 0 adds
    // nothing.
    const base: u32 = if ((head >> 26) & 0xF == 0) 0 else state.readA((head >> 26) & 0xF);
    // fact 124, 1571 (kit 417): the addend by h[25:21]: 0 / 6 give 1, 21 gives 0, 22 / 23 (and 1554's 2)
    // R<h[16:13]>.  With 1554's base, h[25:21] = 0 is an A step (28000012 a0050515: A10 <- A10 + 1; 20000012
    // a0040514: A8 <- A8 + 1, two seed sets and 402's).
    const addend: u32 = switch ((head >> 21) & 0x1F) {
        0, 6 => 1,
        1 => M24, // 1764 (kit 588): 1 steps down (10200012 a0000002: A4 <- A4 - 1)
        21 => 0,
        else => if (src_r == 0) 0 else state.r[src_r],
    };
    state.setA(dest_a, (base +% addend) & M24);
}

fn execX12Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_e: u32 = (head >> 9) & 0xF;
    const x_e: u32 = (head >> 5) & 0xF;
    const y_r: u32 = (head >> 13) & 0xF;
    const fn_op: u32 = (head >> 17) & 0xF;
    const s_hi: u32 = (head >> 31) & 1;
    const s_low: u32 = s1 & 0x7;
    const dest_r: u32 = (s1 >> 21) & 0xF;
    const s_dest: u32 = (2 * s_low + s_hi) & 0xF;
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    const v = try agu10Eval(fn_op, x_val, y_val);
    if (dest_e != 0) state.e[dest_e] = v;
    if (s_dest != 0) state.s[s_dest] = v;
    if (dest_r != 0) state.r[dest_r] = v;
}

fn execBcc(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const s1 = bundle[1];
    // S[8:0] signed 9-bit, scaled by 4; pred S[18:15]; S[14] = 1 wedges.
    const off9: u32 = s1 & 0x1FF;
    const off_signed: i32 = if (off9 & 0x100 != 0)
        @as(i32, @bitCast(off9 | 0xFFFFFE00))
    else
        @as(i32, @intCast(off9));
    if (((s1 >> 14) & 1) != 0) return RunError.UnknownForm;
    const pred_idx: u32 = (s1 >> 15) & 0xF;
    // 846: the head is an ALU word into s<h[18:15]> (one falls through copying s15 into
    // s14); whether it also runs when the branch is taken is unmeasured.
    const h = bundle[0];
    const hd: u32 = (h >> 15) & 0xF;
    if (hd != 0) {
        const a: u32 = state.s[(h >> 11) & 0xF];
        const b: u32 = state.s[(h >> 26) & 0xF];
        state.s[hd] = (try aluWord(h, sx24(a), sx24(b))) orelse return RunError.UnknownForm;
    }
    // p0 is always true (fact 111 / own-bcc-fwd).  1833: the target is q + 4 * S[8:0] + h[31:30], the
    // head's top bits being the offset's low two: ca0101d0 lands at - 3 * 4 + 3 and 8a0101d0 at + 2 (mk29),
    // 100091d0 at - 4 (mk364), 6c0441d0 at - 0xB (ck161), all with a wide first slot.  A head with 10
    // and offset 0 jumps to the next bundle: beside a back-jump to the same place it starts a loop
    // whose exit slots run once (ck179).
    const low: i32 = @intCast(h >> 30);
    if (pred_idx == 0 or state.p[pred_idx] != 0) state.pending_jmp_offset = off_signed * 4 + low;
}

fn execBr(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // offset [25:11] in syllables; pred [29:26]: 4-bit.  1310: the offset is signed: 0x780 jumps
    // back 0x80 (mk72's kit looped from q - 0x80).
    // Read as sx11([21:11]); widths 8..11 all fit, and [25:22] past them is unmeasured.
    const off: i32 = @as(i32, @bitCast(((head >> 11) & 0x7FF) << 21)) >> 21;
    const pred_idx: u32 = (head >> 26) & 0xF;
    if (state.p[pred_idx] != 0) state.pending_jmp_offset = off;
}

fn execJmp(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // offset [20:5]: signed 16-bit in syllables.
    const off_bits: u32 = (head >> 5) & 0xFFFF;
    const off_signed: i32 = if (off_bits & 0x8000 != 0)
        @as(i32, @bitCast(off_bits | 0xFFFF0000))
    else
        @as(i32, @intCast(off_bits));
    const mode: u32 = (head >> 21) & 0x1F;
    // 310, 967: mode 4 calls imm[20:5] whatever p holds, after two delay bundles; an x00
    // control 5 returns past them (1258: also in a decode arm).  1257: the target is the base of
    // the arm that started the run + imm: a +0x98C arm entered at 0x18 calling imm 0x200 / 0x400
    // landed at 0x218 / 0x418.  1042: a measured packet-0 call landed at its bare imm: OPEN.
    // An open link is replaced.
    if (mode == 4) {
        if (state.call_pending) return RunError.UnknownForm;
        const target: usize = state.call4_base + off_bits;
        state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
        state.call_pending = true;
        state.call_pending_moves = true;
        return;
    }
    // p<{[29], [28:26]}> (fact 218).
    const pred_idx: u32 = (head >> 26) & 0xF;
    const p_val: u32 = state.p[pred_idx];
    // 972: mode 15 falls through on p clear; 974: mode 12 on p set.  Taken, they land at
    // neither W + imm nor base + imm (974); 983: a taken 15 runs its two slots, then wedges.
    // 1004: in a longer run, a taken mode 12 runs its two slots and lands at W + imm.  974's frame
    // (0x658000CB, imm 6) landed elsewhere when taken; the longer run is taken as the rule.
    // 1247: mode 15 is mode 12's jump on p set: taken, it runs its two slots and lands at
    // q + imm (s14 counted the slots, then the store at q + 6 landed), and both arm the halt
    // deadline when taken: a halt soon after yields (0x04C00000), a long sled parks.  Not
    // taken, neither arms (mode 15 on p clear completed).
    if (mode == 15 or mode == 12) {
        const t = if (mode == 15) p_val != 0 else p_val == 0;
        if (t) {
            state.pending_jmp_offset = off_signed;
            state.arm_now = true;
        }
        return;
    }
    // 1248: modes 5, 6, 7 return like x00 control 5 (911), whatever p holds (p5 clear and set):
    // back past a mode-4 call's two delay slots, emptying the link.  A return with no link open
    // is unmeasured on this form: refused.
    if (mode >= 5 and mode <= 7) {
        const back = state.link orelse return RunError.UnknownForm;
        state.pending_jmp_offset = @as(i32, @intCast(back)) - @as(i32, @intCast(state.pc));
        state.link = null;
        state.call_pending_moves = true;
        return;
    }
    // 1248: mode 14 jumps on p set; on p clear it falls through and arms the halt deadline (it
    // parked 0x18 on, as 8 / 10 / 13 did).
    if (mode == 14) {
        if (p_val != 0) state.pending_jmp_offset = off_signed else state.arm_now = true;
        return;
    }
    const taken: bool = switch (mode) {
        // 1248: 17 always jumps to q + imm; 19 and 23 jump on p set (p clear falls through).
        17 => true,
        19, 23 => p_val != 0,
        1 => true,
        2 => p_val == 0,
        // 982: mode 22 is mode 3's relative jump on p set, two slots.
        3, 22 => p_val != 0,
        else => return RunError.UnknownForm,
    };
    if (taken) state.pending_jmp_offset = off_signed;
}

fn execX15Pt(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const lut: u32 = (s >> 8) & 0x7;
    const p_idx: u32 = (s >> 3) & 0xF;
    // 894: S[16:15] = 11 stores Y:[e<S[20:17]>] <- s<S[24:21]> (16 bits); either bit clear
    // removes it.  Read before the e write.
    const y_on = (s >> 15) & 3 == 3;
    const y_addr: u32 = state.e[(s >> 17) & 0xF];
    const y_val: u32 = state.s[(s >> 21) & 0xF] & 0xFFFF;
    // 860: e<2*S[2:0] + head[31]> <- #head[20:5], the 845 / 851 form.
    const dest_e: u32 = ((s & 7) << 1) | (head >> 31);
    // 921: p<S[28:25]> <- p<S[6:3]> AND p<S[14:11]> under lut 001 with S[7] = 1.  911:
    // lut 101 with S[7] = 0 and both sources p0 writes 1 (p2 set measured).  Other ops refused.
    const dest_p: u32 = (s >> 25) & 0xF;
    const p_b: u32 = (s >> 11) & 0xF;
    const and_op = lut == 1 and (s >> 7) & 1 == 1;
    const one_op = lut == 5 and (s >> 7) & 1 == 0 and p_idx == 0 and p_b == 0;
    // 1029: lut 010 with S[7] = 0 is OR (p3 <- p8 | p7, all four pairs).
    const or_op = lut == 2 and (s >> 7) & 1 == 0;
    if (dest_p != 0 and !and_op and !one_op and !or_op) return RunError.UnknownForm;
    const p_and: u8 = if (one_op) 1 else if (or_op) state.p[p_idx] | state.p[p_b] else state.p[p_idx] & state.p[p_b];
    if (y_on) state.putY(gpa, y_addr, y_val) catch return RunError.OutOfMemory;
    if (dest_e != 0) state.e[dest_e] = (head >> 5) & 0xFFFF;
    if (dest_p != 0) state.p[dest_p] = p_and;
    if (dest_s == 0) return;
    const p_val: u8 = if (p_idx == 0) 0 else state.p[p_idx];
    const v: u32 = switch (lut) {
        1 => p_val, // identity
        0 => @as(u32, 1) ^ p_val, // not
        else => return,
    };
    state.s[dest_s] = v;
}

fn execX15Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const code: u32 = (head >> 5) & 0x3F;
    const a_s: u32 = (head >> 11) & 0xF;
    const dest_s: u32 = (head >> 15) & 0xF;
    const b_s: u32 = (head >> 26) & 0xF;
    const mux: u32 = (s1 >> 22) & 0x7;
    const dest_s2: u32 = (s1 >> 7) & 0xF;
    const a_val: u32 = state.s[a_s] & M24;
    const b_val: u32 = state.s[b_s] & M24;
    const v = try alu05Base(code, a_val, b_val);
    if (dest_s != 0) state.s[dest_s] = v;
    if (mux == 0b111 and dest_s2 != 0) state.s[dest_s2] = v;
}

/// ALU05 operation table, m = 0, s = 0 slice (fact 33 /
/// the Python ISA model).  Codes outside the measured set yield
/// UnknownForm so the gate harness flags them visibly.
fn alu05Base(code: u32, a: u32, b: u32) RunError!u32 {
    const am: u32 = a & M24;
    const bm: u32 = b & M24;
    return switch (code & 0x3F) {
        // add family
        0, 1, 2, 3, 4, 5, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x3C, 0x3D, 0x3F => (am +% bm) & M24,
        0x10, 0x11 => (am -% bm) & M24, // sub
        0x12, 0x13 => (bm -% am) & M24, // rsub
        0x14, 0x15 => (0 -% am -% bm -% 2) & M24, // nadd
        0x16, 0x17, 0x18, 0x19, 0x1D, 0x1E, 0x1F, 0x25 => (am ^ bm) & M24,
        0x1C => bm & M24, // xori (b is the immediate; m=0 passes through)
        0x20, 0x21, 0x22, 0x28, 0x29, 0x2E, 0x2F, 0x39, 0x3B => 0, // clr
        0x23, 0x24, 0x27, 0x2B => am, // mova
        0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38 => bm, // movb
        // Shift ops: a is the shift count (signed 24-bit), b is the value.
        // asr/asrrs treat b as signed; lsr unsigned.  Negative count shifts
        // left.  fact 33, the Python ISA model `shift`.
        0x26, 0x2A, 0x2C, 0x2D => blk: {
            // sel: sign of (sx24(a) + sx24(b)) picks a (>=0) or b.
            const as: i32 = if (am & 0x800000 != 0)
                @bitCast(am | 0xFF000000)
            else
                @intCast(am);
            const bs: i32 = if (bm & 0x800000 != 0)
                @bitCast(bm | 0xFF000000)
            else
                @intCast(bm);
            break :blk if (as + bs >= 0) am else bm;
        },
        0x06, 0x1A => alu05Shift(am, bm, .asr),
        0x07 => alu05Shift(am, bm, .asrrs),
        0x08, 0x1B, 0x3E => alu05Shift(am, bm, .lsr),
        else => return RunError.UnknownForm,
    };
}

const ShiftKind = enum { asr, asrrs, lsr };

fn alu05Shift(a: u32, b: u32, kind: ShiftKind) u32 {
    const n: i32 = if (a & 0x800000 != 0)
        @as(i32, @bitCast(a | 0xFF000000))
    else
        @as(i32, @intCast(a));
    const v_signed: i32 = if (kind == .lsr)
        @as(i32, @bitCast(b & 0xFFFFFF))
    else if (b & 0x800000 != 0)
        @as(i32, @bitCast(b | 0xFF000000))
    else
        @as(i32, @intCast(b));
    if (n < 0) {
        const shift: u5 = @intCast(@min(-n, 24));
        const shifted: i64 = @as(i64, v_signed) << shift;
        if (kind == .asrrs) {
            const sat: i64 = @max(-0x800000, @min(0x7FFFFF, shifted));
            return @as(u32, @bitCast(@as(i32, @intCast(sat)))) & M24;
        }
        return @as(u32, @bitCast(@as(i32, @truncate(shifted)))) & M24;
    }
    // 774: n >= 24 gives the sign (asr) or 0 (lsr; asrrs, whose half-up bias reaches 2^23).
    if (kind == .asrrs and n >= 24) return 0;
    var vv: i64 = v_signed;
    if (kind == .asrrs and n > 0) vv += @as(i64, 1) << @as(u6, @intCast(n - 1));
    const shift: u6 = @intCast(@min(n, 24));
    const shifted: i64 = vv >> shift;
    return @as(u32, @truncate(@as(u64, @bitCast(shifted)))) & M24;
}

fn execX16Hd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 3) return RunError.UnknownForm;
    const head = bundle[0];
    const s2 = bundle[2];
    const dest_s: u32 = (head >> 15) & 0xF;
    const a_s: u32 = (head >> 11) & 0xF;
    const b_s: u32 = (s2 >> 25) & 0xF;
    if (dest_s == 0) return;
    const av: u32 = if (a_s == 0) 0 else state.s[a_s];
    const bv: u32 = if (b_s == 0) 0 else state.s[b_s];
    // Full class-05 word with its [25:19] m/s modifiers (fact 210).
    const v = (try aluWord(head, sx24(av), sx24(bv))) orelse return RunError.UnknownForm;
    state.s[dest_s] = v;
}

/// 917: x16 with S1 / S2 class 000 and head[26:25] != 11 (not the shifter) jumps like mul2
/// (893, 905): q + sx15(S2[23:9]) after two delay bundles, taken iff S1[8:5] = 0 or
/// p<S1[8:5]> (+ 0x5F on p2 measured).  Measured with no s dest (head[24:21], S1[11:8] = 0):
/// other slots refused.
fn x16Jump(state: *State, bundle: []const u32) RunError!void {
    if ((bundle[1] >> 8) & 0xF != 0) return RunError.UnknownForm;
    // 1573 (kits 417, 418, ck42): with head[24:21] != 0 it loads s<head[24:21]> <- X:[A<S2[7:4]>] beside the
    // jump (00200016 04005000 000000a8: s1 <- X:[A10], jump on p4; 00200016 03005000 00000088: s1 <- X:[A8],
    // on p3; 0x7A0 / 0x780 from 402's X). Measured with S2[3:0] = 8 and an offset of 0 only; other S2 low
    // bits refused.
    const ld_s: u32 = (bundle[0] >> 21) & 0xF;
    if (ld_s != 0) {
        if (bundle[2] & 0xF != 8) return RunError.UnknownForm;
        state.s[ld_s] = (state.getX(state.readA((bundle[2] >> 4) & 0xF)) orelse 0) & M24;
    }
    const off: u32 = (bundle[2] >> 9) & 0x7FFF;
    // 1271, 1279, 1294: the predicate is p<S1[27:24]>, or p<S1[6:3]> when that field is 0 (p0
    // always): 00008496 0b000006 00003c00 is taken iff p11, 44029556 0a100058 0000be00 iff p10
    // (only p2, its S1[8:5], set: falls through, retracting 917's p<S1[8:5]>), 9c000016 00180033
    // 880c1c04 iff p6 (S1[27:24] = 0, S1[6:3] = 6; a binary split of p1..p15, mk50).
    // 1343: 44029556 0a100058 0000be00 also loads A16 <- #h[20:5] = 0x14AA, taken or not (a
    // marker stored through A16 landed there right after it; the next bundle's X:[A16] load read
    // that cell).  Which field names A16 (S1[20:16] = 0x10?) is OPEN.  Only that word.
    if (bundle[0] == 0x44029556 and bundle[1] == 0x0A100058 and bundle[2] == 0x0000BE00) state.setA(16, (bundle[0] >> 5) & 0xFFFF);
    const hi: u32 = (bundle[1] >> 24) & 0xF;
    const p_sel: u32 = if (hi != 0) hi else (bundle[1] >> 3) & 0xF;
    if (p_sel != 0 and state.p[p_sel] == 0) return;
    state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
}

/// 923, 924: x16 with S1[23:21] = 001, S2[31] = 1 and S2[29] = 0 calls the arm's base (928) +
/// S2[21:9] after two delay bundles, linking past them.  Its other
/// slots are unmeasured; an open link is replaced (1042).
fn x16Call(state: *State, bundle: []const u32) RunError!void {
    if (state.call_pending) return RunError.UnknownForm;
    const target: usize = state.call_base + ((bundle[2] >> 9) & 0x1FFF);
    state.pending_jmp_offset = @as(i32, @intCast(target)) - @as(i32, @intCast(state.pc));
    state.call_pending = true;
    state.call_pending_moves = true;
}

/// 933, 934: S1 = 0 outside [23:16], S2 = 0xE037000x (S2[19] inert): Y:[e1] <- s<S2[3:0]>, e1 as
/// it stood before the bundle; e<S1[23:20]> <- head[20:5] (s5 saved at 0x2EB4, e1 <- 0x2EB5).
/// No flipped field moved the address; S2[17] = 0 writes e 0 and other S2[23:16] change the form (unmodelled).
fn x16YSave(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const addr: u32 = state.e[1];
    state.putY(gpa, addr, state.s[bundle[2] & 0xF] & 0xFFFF) catch return RunError.OutOfMemory;
    const ed: u32 = (bundle[1] >> 20) & 0xF;
    if (ed != 0) state.e[ed] = (bundle[0] >> 5) & 0xFFFF;
}

fn execX16Mul2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest_s: u32 = (((s2) & 0x3) << 2) | ((s1 >> 30) & 0x3);
    const a_s: u32 = (s1 >> 1) & 0xF;
    const b_s: u32 = (s1 >> 26) & 0xF;
    const half: bool = (s1 & 1) == 1;
    // 893: a relative jump to q + sx15(S2[23:9]) after two delay bundles while S1[14:13] = 0
    // (either bit set blocks it; no p condition).  A zero offset is OPEN (it re-ran the
    // store in one frame): no jump.
    // 905: taken only when S1[8:5] = 0 or p<S1[8:5]> = 1.  S1[14] wedges: refused.
    const off: u32 = (s2 >> 9) & 0x7FFF;
    if ((s1 >> 14) & 1 == 1) return RunError.UnknownForm;
    const p_sel: u32 = (s1 >> 5) & 0xF;
    const p_ok = p_sel == 0 or state.p[p_sel] != 0;
    if ((s1 >> 13) & 1 == 0 and p_ok and off != 0) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
    // S2[3:2] = 11: X:[A<S2[8:4]>] <- s<S1[25:22]> (fact 209).
    if ((s2 >> 2) & 3 == 3) {
        try state.putX(gpa, state.readA((s2 >> 4) & 0x1F), state.s[(s1 >> 22) & 0xF] & M24);
    }
    if (dest_s == 0) return;
    // head[28] = 0: the multiply slot writes 0 (fact 121).
    if ((head >> 28) & 1 == 0) {
        state.s[dest_s] = 0;
        return;
    }
    // 24-bit signed operands, 24-bit result (698).
    const av: i64 = if (a_s == 0) 0 else sx24(state.s[a_s]);
    const bv: i64 = if (b_s == 0) 0 else sx24(state.s[b_s]);
    const prod: i64 = av * bv;
    const round_bias: i64 = if ((head >> 30) & 1 == 1) @as(i64, 1) << 22 else 0;
    const shifted: i64 = (prod + round_bias) >> 23;
    const v: i64 = if (half) shifted >> 1 else shifted;
    state.s[dest_s] = @as(u32, @truncate(@as(u64, @bitCast(v)))) & M24;
}

/// S1 class != 000 with S2 class 101: head[28] runs the multiply,
/// s<4*S2[1:0] + S1[31:30]> <- s<S1[4:1]> * s<S2[5:2]> >> 23 (fact 212).
fn execX16AguMul(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest: u32 = ((s2 & 3) << 2) | ((s1 >> 30) & 3);
    // S1[30:28] = 000 also runs the 120 form's s slot, both reading the old s (638).
    const slot = if ((s1 >> 28) & 7 == 0) try x16Agu2Slot(state, bundle) else null;
    const a: i64 = sx16(state.s[(s1 >> 1) & 0xF]);
    const b: i64 = sx16(state.s[(s2 >> 2) & 0xF]);
    const prod: u32 = if ((h >> 28) & 1 == 0) 0 else @truncate(@as(u64, @bitCast((a * b) >> 23)) & 0xFFFF);
    if (slot) |w| {
        if (w.dest != 0 and w.dest == dest) return RunError.UnknownForm;
        if (w.dest != 0) state.s[w.dest] = w.val;
    }
    if (dest != 0) state.s[dest] = prod;
}

const AGU10B_TAB = [16]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 2, 2, 1, 1, 1, 8, 9, 10 };

/// AGU10B (fact 120, S2[8] = 0): x, y, 0, -x, -y, 1, x+y, x-y, 0, 0,
/// y, y, y, -y, y+1, y-1.
const Agu10QOp = enum { x, y, q, neg_x, neg_y, q_inc, add, x_sub_y, zero, y_sub_q, q_sub_y, y_sub_q_inc, y_sub_q_dec };

/// AGU10Q (fact 636), 16 of 16 measured; AGU10B (120) is this table with q = 0.
const AGU10Q = [16]Agu10QOp{ .x, .y, .q, .neg_x, .neg_y, .q_inc, .add, .x_sub_y, .zero, .zero, .y, .y, .y_sub_q, .q_sub_y, .y_sub_q_inc, .y_sub_q_dec };

fn agu10qEval(fn_op: u32, x: u32, y: u32, q: u32) u32 {
    const r: u32 = switch (AGU10Q[fn_op & 0xF]) {
        .x => x,
        .y => y,
        .q => q,
        .neg_x => 0 -% x,
        .neg_y => 0 -% y,
        .q_inc => q +% 1,
        .add => x +% y,
        .x_sub_y => x -% y,
        .zero => 0,
        .y_sub_q => y -% q,
        .q_sub_y => q -% y,
        .y_sub_q_inc => y -% q +% 1,
        .y_sub_q_dec => y -% q -% 1,
    };
    return r & 0xFFFF;
}

fn agu10bEval(fn_op: u32, x: u32, y: u32) u32 {
    const r: u32 = switch (AGU10B_TAB[fn_op & 0xF]) {
        0 => x,
        1 => y,
        2 => 0,
        3 => 0 -% x,
        4 => 0 -% y,
        5 => 1,
        6 => x +% y,
        7 => x -% y,
        8 => 0 -% y,
        9 => y +% 1,
        else => y -% 1,
    };
    return r & 0xFFFF;
}

/// S1 class 000, S2 class 101 (fact 120): mux S1[17:15] = 001 runs
/// (S2[8] ? AGU10 : AGU10B)[S1[29:26]](e<S2[24:21]>, R<S1[21:18]>) into
/// s<S1[12:9]>; mux 000 writes 0.
fn execX16Agu2(state: *State, bundle: []const u32) RunError!void {
    if (bundle[2] & 3 != 0) return RunError.UnknownForm;
    const w = try x16Agu2Slot(state, bundle);
    if (w.dest != 0) state.s[w.dest] = w.val;
}

/// The 120 form's s slot, s<S1[12:9]> <- mux S1[17:15]; also runs beside agumul (638).
fn x16Agu2Slot(state: *State, bundle: []const u32) RunError!struct { dest: u32, val: u32 } {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const mux: u32 = (s1 >> 15) & 7;
    if ((s1 >> 13) & 1 == 0 or (s1 >> 30) & 1 == 1) return RunError.UnknownForm;
    const fn_op: u32 = (s1 >> 26) & 0xF;
    const x: u32 = state.e[(s2 >> 21) & 0xF];
    const y: u32 = state.r[(s1 >> 18) & 0xF];
    const dest: u32 = (s1 >> 9) & 0xF;
    const v: u32 = switch (mux) {
        // 610: mux 0's 0 reads the head code h[10:5] somehow (code 12 gave 1): only code 14's 0
        // is measured.
        0 => if (dest != 0 and (bundle[0] >> 5) & 0x3F != 14) return RunError.UnknownForm else 0,
        1 => if ((s2 >> 8) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y),
        // 638: Y:[x][7:0] << 8; no gate seen (not swept).
        3 => ((state.getY(x) orelse 0) & 0xFF) << 8,
        else => return RunError.UnknownForm,
    };
    return .{ .dest = dest, .val = v };
}

/// S1 class 011, S2 class 000: S2[3] latches xi <- S2[8:4], then
/// s<S1[31:28]> <- X:[A<xi>][15:0] (fact 216).
fn execX16Xld(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s2 >> 3) & 1 == 1) state.x16_xi = (s2 >> 4) & 0x1F;
    const xi = state.x16_xi orelse return RunError.UnknownForm;
    const dest: u32 = (s1 >> 28) & 0xF;
    const addr: u32 = if (xi == 0) 0 else state.readA(xi & 0x1F);
    if (dest != 0) state.s[dest] = (state.readX(addr) orelse 0) & 0xFFFF;
    // 1344: 440295f6 70178008 00000108 then loads A16 <- #h[20:5] = 0x14AF (its load read the
    // old A16; the next X:[A16] read the cell at 0x14AF), as 1343's jump word does.  Which field names
    // A16 is OPEN.  Only that word.
    if (bundle[0] == 0x440295F6 and s1 == 0x70178008 and s2 == 0x00000108) state.setA(16, (bundle[0] >> 5) & 0xFFFF);
}

/// S1 class 011, S2 class 111: X:[A<S2[12:8]>] <- s<S1[31:28]> when
/// S2[14:13] = 11; Y:[e<S2[24:21]>] <- s<S2[3:0]> when S2[16] and S2[18]
/// (fact 214).
fn execX16St2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const xv: u32 = state.s[(s1 >> 28) & 0xF] & M24;
    const yv: u32 = state.s[s2 & 0xF] & 0xFFFF;
    if ((s2 >> 13) & 3 == 3) try state.putX(gpa, state.readA((s2 >> 8) & 0x1F), xv);
    if ((s2 >> 16) & 1 == 1 and (s2 >> 18) & 1 == 1) {
        state.putY(gpa, state.e[(s2 >> 21) & 0xF], yv) catch return RunError.OutOfMemory;
    }
}

/// S1 class 000, S2 class 010 (fact 119, 208): the X16 ALU, plus x18's
/// X slot into s<head[24:21]>: mux S1[14:12] = 101 with S2[12:11] = 10
/// reads Y:[e<S2[24:21]>]; 001 takes #head[20:5].
fn execX16Xs(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    // S1[24] picks agu_xr for R<S2[16:13]>, wrapped once by R<S2[5:2]> (568).
    const rd: u32 = if ((s1 >> 24) & 1 == 1) (s2 >> 13) & 0xF else 0;
    const rv: u32 = if (rd == 0) 0 else wrapOnce(state, aguXrEval((s2 >> 6) & 0x1F, state.readA((s1 >> 25) & 0x1F), state.r[((s2 & 3) << 2) | (s1 >> 30)]), if (aguWraps((s2 >> 6) & 0x1F)) (s2 >> 2) & 0xF else 0);
    try x16Alu(state, s1, s2);
    if (rd != 0) state.r[rd] = rv;
    const dest: u32 = (h >> 21) & 0xF;
    if (dest == 0) return;
    const v: u32 = switch ((s1 >> 12) & 7) {
        5 => if ((s2 >> 11) & 3 == 2)
            (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF
        else
            return RunError.UnknownForm,
        1 => (h >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    state.s[dest] = v;
}

/// 1038: 00200016 42046001 40000080 (S1 class 010 with S1[24] = 0) writes s1 <- 0 (the
/// x16alu head[24:21] zero) and A2 <- 0x3211 = A1 + R1: 568's agu_xr operands (fn S2[10:6] = 2,
/// x = A<S1[29:25]>, y = R<{S2[1:0], S1[31:30]}>) into A<2 * S1[2:0] + head[31]>, the A field
/// reading INFERRED from one value.  Only that word is admitted.
fn execX16XsA(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const av: u32 = aguXrEval((s2 >> 6) & 0x1F, state.readA((s1 >> 25) & 0x1F), state.r[((s2 & 3) << 2) | (s1 >> 30)]);
    try x16Alu(state, s1, s2);
    // 119: head[24:21] bit b zeroes s<1 << b>.
    for (0..4) |b| if ((h >> @intCast(21 + b)) & 1 == 1) {
        state.s[@as(usize, 1) << @intCast(b)] = 0;
    };
    const ad: u32 = ((s1 & 7) << 1) | (h >> 31);
    if (ad != 0) state.setA(ad, av & 0xFFFF);
}

fn execX16Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 7) & 0xF;
    const dest_s: u32 = (s2 >> 3) & 0xF;
    // x = e<{S2[2:0], S1[31]}> (fact 207 / own-x16agu-x1).
    const x_e: u32 = ((2 * (s2 & 0x7)) | (s1 >> 31)) & 0xF;
    const y_r: u32 = (head >> 27) & 0xF;
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    // S1[30:28] is a source mux (fact 207): 001 = AGU10, 101 = Y:[x],
    // 011 = Y:[x][7:0] << 8 (refused, 488), 100 = (Y:[x] << 7)[15:0], 110 = head[26:11] << 6.
    const mux: u32 = (s1 >> 28) & 7;
    // 895: mux 000 with no s dest is the e slot: e<{S1[2:0], head[31]}> <- AGU10 fn S1[10:7]
    // (y = R<h[30:27]>, i = h[26:11]): 10 y + i, 11 y - i, 8 i, 14 y, 2 zero (measured set).
    if (mux == 0) {
        if (dest_s != 0) return RunError.UnknownForm;
        const i: u32 = (head >> 11) & 0xFFFF;
        const ev: u32 = switch (fn_op) {
            10 => y_val +% i,
            11 => y_val -% i,
            8 => i,
            14 => y_val,
            2 => 0,
            else => return RunError.UnknownForm,
        } & 0xFFFF;
        const alu0 = try x16AguAlu(state, head, s1, s2);
        const dest_e: u32 = ((s1 & 7) << 1) | (head >> 31);
        if (dest_e != 0) state.e[dest_e] = ev;
        if (alu0) |w| state.s[w.dest] = w.val;
        // 942: with head[6] = 1, head[9] = 0 and S1[23] = 1 the slot also sets
        // p<S2[10:7]>; which of the three is the enable or the value is OPEN.
        const pd: u32 = (s2 >> 7) & 0xF;
        if (pd != 0 and (head >> 6) & 1 == 1 and (head >> 9) & 1 == 0 and (s1 >> 23) & 1 == 1) state.p[pd] = 1;
        return;
    }
    const yd: u32 = (state.getY(x_val) orelse 0) & 0xFFFF;
    const v: u32 = switch (mux) {
        1 => switch (fn_op) {
            10 => (y_val +% ((head >> 11) & 0xFFFF)) & 0xFFFF,
            8, 11 => return RunError.UnknownForm,
            else => try agu10Eval(fn_op, x_val, y_val),
        },
        5 => yd,
        // 488: mux 3 varies from run to run on silicon: refused.
        4 => shl7(yd),
        6 => (((head >> 11) & 0xFFFF) << 6) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    const alu = try x16AguAlu(state, head, s1, s2);
    if (alu) |w| if (dest_s != 0 and dest_s == w.dest) return RunError.UnknownForm;
    if (dest_s != 0) state.s[dest_s] = v;
    if (alu) |w| state.s[w.dest] = w.val;
}

/// The x16agu's 0x05 ALU word (fact 592): s<S1[27:24]> <- alu_word(code h[10:5],
/// a = s<S1[19:16]>, b = s<S2[28:25]>, m = S1[13:11], #s = S1[23:20]); 0 means no write.
/// Measured codes only: add 0 / 1 at m 0/2/3/6/7 (with #s only at m 2); at m 2 with #s = 0 sub
/// 16, asr 6, mova 35, sel 42, movb 51, clr 32 / 34.  Read 16-bit, so the top byte is the
/// alu_word's.
fn x16AguAlu(state: *const State, h: u32, s1: u32, s2: u32) RunError!?struct { dest: u32, val: u32 } {
    const d: u32 = (s1 >> 24) & 0xF;
    if (d == 0) return null;
    const code: u32 = (h >> 5) & 0x3F;
    const m: u32 = (s1 >> 11) & 7;
    const sh: u32 = (s1 >> 20) & 0xF;
    // 877, 895: clr 0x20 writes 0 under any modifier.
    if (code == 32) return .{ .dest = d, .val = 0 };
    const ok = switch (code) {
        0, 1 => (m == 0 or m == 2 or m == 3 or m == 6 or m == 7) and (sh == 0 or m == 2),
        16, 6, 35, 42, 51, 32, 34 => m == 2 and sh == 0,
        else => false,
    };
    if (!ok) return RunError.UnknownForm;
    const a = sx24(state.s[(s1 >> 16) & 0xF]);
    const b = sx24(state.s[(s2 >> 25) & 0xF]);
    // m 2 left the non-adder ops as they are at m 0 (592): evaluate them unmodified.
    if (ALU05[code] != .add and ALU05[code] != .sub) return .{ .dest = d, .val = alu05Eval(ALU05[code], a, b) };
    const word: u32 = (code << 5) | (sh << 19) | (m << 23);
    const v = (try aluWord(word, a, b)) orelse return RunError.UnknownForm;
    return .{ .dest = d, .val = v };
}

/// op = S2[20:16]: op & 1 multiplies 16-bit signed, op & 4 rounds; even
/// ops give 0 (fact 118).
/// x16mul, S1 class 000 + S2 class 110 (fact 118, 213, 538): s<S2[13:10]> <- the product
/// of s<S2[4:1]> and s<S2[8:5]> (16-bit) >> 23, rounded with op S2[20:16] bit 2, 0 unless bit
/// 0; s<h[24:21]> <- #h[20:5] when S1[14:13] is 00, 01 (639) or 11; with S1[28] and S2[9],
/// Y:[e<S2[24:21]>] <- s<S1[27:24]>, read before the immediate lands.  Refused: S1[14:13] = 10, an s0 store
/// source (0xA400, OPEN), S1[11:8] (a gated s write, source OPEN) and one s for both writes.
fn execX16Mul(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s1 >> 8) & 0xF != 0) return RunError.UnknownForm;
    if ((s1 >> 13) & 3 == 2) return RunError.UnknownForm;
    const store: bool = (s1 >> 28) & 1 == 1 and (s2 >> 9) & 1 == 1;
    const src: u32 = (s1 >> 24) & 0xF;
    if (store and src == 0) return RunError.UnknownForm;
    const mul_dest: u32 = (s2 >> 10) & 0xF;
    const imm_dest: u32 = (h >> 21) & 0xF;
    if (mul_dest != 0 and mul_dest == imm_dest) return RunError.UnknownForm;
    const op: u32 = (s2 >> 16) & 0x1F;
    // 24-bit signed operands, 24-bit result (698).
    const prod: i64 = @as(i64, sx24(state.s[(s2 >> 1) & 0xF])) * sx24(state.s[(s2 >> 5) & 0xF]);
    // -1 x -1 saturates to 0x7FFFFF as in 402 (1210: #1 and #5 measured).
    const q: i64 = @min(if (op & 4 != 0) roundShr(prod, 23) else prod >> 23, 0x7FFFFF);
    const v: u32 = if (op & 1 == 0) 0 else @truncate(@as(u64, @bitCast(q)) & M24);
    if (store) state.putY(gpa, try yAddrE(state, (s2 >> 21) & 0xF), state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
    state.s[mul_dest] = v;
    state.s[imm_dest] = (h >> 5) & 0xFFFF;
}

fn sx16(v: u32) i64 {
    const w: u32 = v & 0xFFFF;
    return if (w & 0x8000 != 0) @as(i64, w) - 0x10000 else @as(i64, w);
}

/// s<S1[11:8]> <- X16_ALU[S1[15]][S1[18:16]](s<S2[28:25]>, s<S1[7:4]>)
/// (fact 116, 119).  Ops 0-3 wedge silicon.
fn x16Alu(state: *State, s1: u32, s2: u32) RunError!void {
    const v = try x16AluOp(s1, state.s[(s2 >> 25) & 0xF], state.s[(s1 >> 4) & 0xF]);
    const dest: u32 = (s1 >> 8) & 0xF;
    // 24 bits wide (697: 0x007FFF - 0xFF8000 = 0x00FFFF, no 16-bit wrap).
    if (dest != 0) state.s[dest] = v & M24;
}

/// X16_ALU[S[15]][S[18:16]](a, b), unmasked (fact 116, 119; psel too, 126).  Ops 0-3
/// wedge silicon.
fn x16AluOp(sw: u32, a: u32, b: u32) RunError!u32 {
    const op: u32 = (sw >> 16) & 7;
    if (op < 4) return RunError.UnknownForm;
    return if ((sw >> 15) & 1 == 0) switch (op) {
        4 => a +% b,
        5 => a,
        6 => a -% 1,
        else => 0 -% a,
    } else switch (op) {
        4 => a -% b,
        5 => a +% 1,
        else => a,
    };
}

/// x16, S1 class 000 / S2 class 111, head code 0x0E, mux S1[14:12] = 110 (fact 879):
/// s<head[24:21]> <- #head[20:5]; v = X16_ALU[S1[15]][S1[18:16]](a = s<S2[28:25]>, b =
/// s<S1[7:4]>) over 16 bits, read before the s write; e<S1[23:20]> <- v (0 with S2[20] = 0)
/// and A<2*S1[2:0] + head[31]> <- v with S1[3] = 0; s<S1[11:8]> <- v too (fact 880).
/// S2[17] and an S1[11:8] equal to head[24:21] are OPEN.
fn execX16Esa(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const dest_s: u32 = (h >> 21) & 0xF;
    const dest_v: u32 = (s1 >> 8) & 0xF;
    if ((s2 >> 17) & 1 == 1 or (dest_v != 0 and dest_v == dest_s)) return RunError.UnknownForm;
    const v: u32 = (try x16AluOp(s1, state.s[(s2 >> 25) & 0xF] & M24, state.s[(s1 >> 4) & 0xF] & M24)) & 0xFFFF;
    if (dest_s != 0) state.s[dest_s] = (h >> 5) & 0xFFFF;
    if (dest_v != 0) state.s[dest_v] = v;
    const dest_e: u32 = (s1 >> 20) & 0xF;
    if (dest_e != 0) state.e[dest_e] = if ((s2 >> 20) & 1 == 1) v else 0;
    const dest_a: u32 = ((s1 & 7) << 1) | (h >> 31);
    if ((s1 >> 3) & 1 == 0 and dest_a != 0) state.setA(dest_a, v);
}

/// S2 class 111: S2[13] latches xi <- S2[12:8]; source S1[14:12] = 101 with
/// S2[19] reads X:[A<xi>] into s<head[24:21]> (fact 116).
fn execX16AluX(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    // 1385 (mk160): these mux-0 words (S2[18] set) also store Y:[e<S2[24:21]>] <- s<S1[11:8]>,
    // both as they stood before the bundle (the ALU's dest before its write; e1 before the
    // # write).  Whether S2[18] is the store's enable is OPEN.  Only those words.
    const st1385 = (bundle[0] == 0x38029D36 and s1 == 0x00158700 and s2 == 0xF2370077) or
        (bundle[0] == 0x38029D16 and s1 == 0x00158500 and s2 == 0xEE370075);
    if (st1385) state.putY(gpa, state.e[(s2 >> 21) & 0xF], state.s[(s1 >> 8) & 0xF] & 0xFFFF) catch return RunError.OutOfMemory;
    if ((s2 >> 13) & 1 == 1) state.x16_xi = (s2 >> 8) & 0x1F;
    try x16AluPost(state, (bundle[0] >> 25) & 0x3F, s1, s2);
    const src: u32 = (s1 >> 12) & 7;
    // mux 1 / 5 with S2[18] (and not S2[19]): Y:[e<S2[24:21]>] fresh, not yd (521, 15 of 15)
    if ((src == 1 or src == 5) and (s2 >> 18) & 3 == 1) {
        const dest_y: u32 = (bundle[0] >> 21) & 0xF;
        const v: u32 = (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF;
        if (dest_y != 0) state.s[dest_y] = v;
        state.yd = v; // 571, own-ydx16
        return;
    }
    // 966, 968: mux 0 with the head dest s0 writes e<S1[23:20]> <- #head[20:5] (S2[20] = 1;
    // 0x14E9 and 0 measured) beside the ALU result in s<S1[11:8]>.  A<2 * S1[2:0] + head[31]>
    // (S1[3] = 0) took 0 with # = 0 and v = 0, so which it takes is OPEN: refused otherwise.
    if (src == 0 and (s2 >> 19) & 1 == 0 and (bundle[0] >> 21) & 0xF == 0) {
        // 1358 (mk129): with head[31] = 1 both writes take the a operand s<S2[28:25]> instead of
        // # (9c000016 00150000 ec100000: e1 = A1 = s6 = 0x623 / 0x123, s9 with S2[28:25] = 9;
        // # = 0x50 ignored).
        if (bundle[0] >> 31 == 1) {
            const av: u32 = state.s[(s2 >> 25) & 0xF] & 0xFFFF;
            const de: u32 = (s1 >> 20) & 0xF;
            if (de != 0 and (s2 >> 20) & 1 == 1) state.e[de] = av;
            const da: u32 = ((s1 & 7) << 1) | 1;
            if ((s1 >> 3) & 1 == 0) state.setA(da, av);
            return;
        }
        const imm: u32 = (bundle[0] >> 5) & 0xFFFF;
        const dest_a: u32 = ((s1 & 7) << 1) | (bundle[0] >> 31);
        const a_on = (s1 >> 3) & 1 == 0 and dest_a != 0;
        if (a_on and (imm != 0 or state.s[(s1 >> 8) & 0xF] & 0xFFFF != 0)) return RunError.UnknownForm;
        const dest_e: u32 = (s1 >> 20) & 0xF;
        if (dest_e != 0 and (s2 >> 20) & 1 == 1) state.e[dest_e] = imm;
        if (a_on) state.setA(dest_a, 0);
        return;
    }
    if (src != 5 or (s2 >> 19) & 1 == 0) return RunError.UnknownForm;
    const xi = state.x16_xi orelse return RunError.UnknownForm;
    if (xi == 0) return RunError.UnknownForm;
    const dest: u32 = (bundle[0] >> 21) & 0xF;
    if (dest != 0) state.s[dest] = (state.readX(state.readA(xi & 0x1F)) orelse 0) & 0xFFFF;
    // 1306: x16ld's A write rides along, after the X read (1303): head[31] = 1 and S1[3] = 0 give
    // A<2 * S1[2:0] + 1> <- #head[20:5] (9c206996 00045317 e64f2f04 reads X:[A15], then
    // A15 <- 0x34C).
    if (bundle[0] >> 31 == 1 and (s1 >> 3) & 1 == 0) state.setA(2 * (s1 & 7) + 1, (bundle[0] >> 5) & 0xFFFF);
}

/// x16.getb, the stream read (fact 783): A<2*S1[3:0] + 1> <- the next S2[7:4] + 1 stream bits,
/// MSB first, right-aligned.  head[30:25] = 0x21 or 0x22 writes 0 and reads nothing.  Before the
/// ld0e enable a read gives 0 and does not advance; with too few bits queued the program stops
/// at the read until the host queues more (784).  Admitted: the measured shape, head[24:5] = 0,
/// S1 only [18] and [3:0] (index 7 and up wrote none of the odd A, refused), S2[28:13] = 0
/// (S2[12:8] and [3:0] inert), 1 to 13 bits.  head[24:21]'s s write beside the read is refused.
fn execStreamRead(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((h >> 5) & 0xFFFFF != 0) return RunError.UnknownForm;
    if (s1 & ~@as(u32, 0x0004000F) != 0) return RunError.UnknownForm;
    if (s2 & 0x1FFFE000 != 0) return RunError.UnknownForm;
    const k: u32 = s1 & 0xF;
    if (k >= 8) return RunError.UnknownForm;
    const count: usize = ((s2 >> 4) & 0xF) + 1;
    if (count > 13) return RunError.UnknownForm;
    // 1349 (mk118): with h[31] = 0 the read lands in A<2k> (40000016 00040002 e0000000 read one
    // bit into A4, A5 untouched); measured with that head only.
    const dest: u32 = 2 * k + (h >> 31);
    // With the enable off (783, or dropped by a configure, 958) the read is unmeasured:
    // silicon's ~18 s packets hint at a wait, but x17 keeps A <- 0.
    if ((h >> 25) & 0x3F != 0x20 or !state.stream_on) {
        state.setA(dest, 0);
        return;
    }
    state.setA(dest, streamBits(state, count) orelse return);
}

/// S1/S2 class 000 (fact 115, 122, 217): S2[3] latches xi <- S2[8:4];
/// source S1[14:12]: 101 = X:[A<xi>], 111 = 0, 110 with S1[26:25] = 11 =
/// #head[20:5].  head[31] with S1[3] = 0: A<2*S1[2:0]+1> <- head[20:5].
fn execX16Ld(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const imm_mux: bool = (s1 >> 25) & 3 == 3;
    // 431, 1339 (mk104): head[30:27] = 7 with op 5 at S1[15] = 1 writes a & 7 (a = s<S2[28:25]>),
    // not a + 1 (431's 6 was #S2[27:25] only by its operand); its other ops are OPEN.
    const h7 = (h >> 27) & 0xF == 7 and (s1 >> 15) & 1 == 1 and (s1 >> 16) & 7 == 5;
    // 404: head[30:27] = 3 keeps the S1 op; measured on a + b (op 4) and a + 1 (op 5, S1[15]).
    const op15: u32 = (s1 >> 15) & 0xF;
    const h3 = (h >> 27) & 0xF == 3 and (op15 == 8 or op15 == 0xB);
    if (s2 & 4 != 0 or ((h >> 27) & 0xF != 0 and !h7 and !h3)) return RunError.UnknownForm;
    if ((s2 >> 3) & 1 == 1) state.x16_xi = (s2 >> 4) & 0x1F;
    if (h7) {
        if (imm_mux) return RunError.UnknownForm;
        const d: u32 = (s1 >> 8) & 0xF;
        if (d != 0) state.s[d] = state.s[(s2 >> 25) & 0xF] & 7;
    } else if (!imm_mux) try x16Alu(state, s1, s2);
    const dest: u32 = (h >> 21) & 0xF;
    // 1303: the X read below uses A as it stood before this word's A write (9ca32436 00045335
    // 0a0000b8 loads X:[old A11] while it sets A11 <- #h[20:5]).
    const a_write = h >> 31 == 1 and (s1 >> 3) & 1 == 0;
    defer if (a_write) state.setA(2 * (s1 & 7) + 1, (h >> 5) & 0xFFFF);
    if (dest == 0) return;
    const src: u32 = (s1 >> 12) & 7;
    const v: u32 = switch (src) {
        5 => blk: {
            const xi = state.x16_xi orelse return RunError.UnknownForm;
            const addr: u32 = if (xi == 0) 0 else state.readA(xi & 0x1F);
            break :blk (state.readX(addr) orelse 0) & 0xFFFF;
        },
        7 => 0,
        6 => if (imm_mux) (h >> 5) & 0xFFFF else return RunError.UnknownForm,
        // S1[26:25] = 11 with mux 011: X:[A<xi>][7:0] << 8 (fact 217).
        3 => if (imm_mux) blk: {
            const xi = state.x16_xi orelse return RunError.UnknownForm;
            const addr: u32 = if (xi == 0) 0 else state.readA(xi & 0x1F);
            break :blk ((state.readX(addr) orelse 0) & 0xFF) << 8;
        } else return RunError.UnknownForm,
        else => return RunError.UnknownForm,
    };
    state.s[dest] = v;
}

fn execX13St(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const dest_s: u32 = (head >> 15) & 0xF;
    const a_s: u32 = (head >> 19) & 0xF;
    // Only the sub (code 0x10) with m0 is modelled: s_dest <- 0 - s<a_s>.
    const code: u32 = (head >> 5) & 0x3F;
    if (code != 0x10) return RunError.UnknownForm;
    const a_val: u32 = state.s[a_s] & M24;
    const v: u32 = (0 -% a_val) & M24;
    if (dest_s != 0) state.s[dest_s] = v;
    // The X store side of this form is not modelled (needs address units).
}

fn execX13Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_e: u32 = (s1 >> 9) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const dest_r: u32 = (s1 >> 25) & 0xF;
    const x_e: u32 = (s1 >> 21) & 0xF;
    const y_r: u32 = (s1 >> 13) & 0xF;
    const fn_op: u32 = (s1 >> 17) & 0xF;
    // 1373: x is read before the bundle's e write (0005da93 284cc500: e2 <- #0x2ED4 and R4 <- e2 +
    // R6 took the old e2 = 0 on silicon, not 0x2ED4).
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    if (dest_e != 0) state.e[dest_e] = imm;
    const v = try agu10Eval(fn_op, x_val, y_val);
    if (dest_r != 0) state.r[dest_r] = v;
}

/// The x18 class-110 p write (fact 469, 470, 471, 476): p<w2[16:13]> <- fn of
/// p<w3[17:14]>, picked by code h[28:25], op w1[17:15], f w3[28:25] and w3[9:8].  Measured:
/// w3[9:8] != 0 under op 0/2, and codes 0-10 under op 0, give 1; code 14 under op 0/2 maps f
/// 0, 4, 10-15 to 1, 1, 3, 8 to p, 2, 5 to !p, 6, 7, 9 to 0; code 11 under op 0/2 maps f 0, 1,
/// 5, 6, 12 to 1 and 2, 3, 9, 10 to 0; code 11 under op 1 a signed relation of two s (706).
/// Every other cell is refused.
fn x18PWrite(state: *State, bundle: []const u32) RunError!void {
    const dest: u32 = (bundle[2] >> 13) & 0xF;
    if (dest == 0) return;
    // 837: without the branch (w3[8] = 0) the write only lands while p<w2[31:28]> is set
    // (p0 reads 1: always).  With the branch that field is its predicate, and the write
    // lands with it clear (measured on p7 = 0).
    if ((bundle[3] >> 8) & 1 == 0 and state.p[bundle[2] >> 28] == 0) return;
    const w3 = bundle[3];
    const code: u32 = (bundle[0] >> 25) & 0xF;
    const op: u32 = (bundle[1] >> 15) & 7;
    const f: u32 = (w3 >> 25) & 0xF;
    const p: u8 = state.p[(w3 >> 14) & 0xF];
    const op02 = op == 0 or op == 2;
    const v: u8 = blk: {
        if (op02 and (w3 >> 8) & 3 != 0) break :blk 1;
        if (op == 0 and code <= 10) break :blk 1;
        if (op02 and code == 14) break :blk switch (f) {
            0, 4, 10...15 => 1,
            1, 3, 8 => p,
            2, 5 => @intFromBool(p == 0),
            else => 0,
        };
        // 706: op 1 (the subtract compare) under code 11 relates a = s<w3[6:3]> and
        // b = s<w1[7:4]>, signed, by w3[26:25]: 00 !=, 01 ==, 10 <=, 11 >=.  Measured with
        // w3[28:27] = 01 and w3[9:8] = 0 only.
        if (op == 1 and code == 11) {
            if ((w3 >> 27) & 3 != 1 or (w3 >> 8) & 3 != 0) return RunError.UnknownForm;
            const a = sx24(state.s[(w3 >> 3) & 0xF]);
            const b = sx24(state.s[(bundle[1] >> 4) & 0xF]);
            break :blk @intFromBool(switch ((w3 >> 25) & 3) {
                0 => a != b,
                1 => a == b,
                2 => a <= b,
                else => a >= b,
            });
        }
        if (op02 and code == 11) break :blk switch (f) {
            0, 1, 5, 6, 12 => 1,
            2, 3, 9, 10 => 0,
            else => return RunError.UnknownForm,
        };
        return RunError.UnknownForm;
    };
    state.p[dest] = v;
}

fn execX18Mpy(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w2 = bundle[2];
    const a_s: u32 = (w2 >> 1) & 0xF;
    const b_s: u32 = (w2 >> 5) & 0xF;
    const lo_dest: u32 = (w2 >> 24) & 0xF;
    const hi_dest: u32 = (w2 >> 9) & 0xF;
    const av: u64 = state.s[a_s] & M24;
    const bv: u64 = state.s[b_s] & M24;
    const prod: u64 = av * bv;
    // Integer mode (w3[24] = 1): low half is P & 0xFFFF per fact 167;
    // the measured 0x4001 * 0x6003 = 0x18012003 shows low = 0x2003.  High
    // half is P >> 24.
    // w3[24] = 0 doubles the product first (fact 469: 0x123 * 0x123 gave lo 0x9592,
    // hi 0); only a hi of 0 is measured there.
    const integer = (bundle[3] >> 24) & 1 == 1;
    const pp: u64 = if (integer) prod else prod << 1;
    // 24 bits, unmasked (fact 663, doubled mode: 2P = 0x2AC00 reads 0x02AC00); 167 and 469
    // read [15:0] only. Integer mode taken as P mod 2^24 like x02's (655).
    const lo: u32 = @truncate(pp & M24);
    // Doubled mode (600): hi = P[39:24] of the signed product, w3[22] = 1 rounding half up,
    // 0 flooring.  Integer mode (after 600): no rounding; w3[22] = 1 a signed product,
    // 0 unsigned 24-bit (b measured negative, a only positive: a negative a refuses).
    const hi: u32 = if (integer) blk: {
        if ((bundle[3] >> 22) & 1 == 0) {
            if (hi_dest != 0 and sx24(state.s[a_s]) < 0) return RunError.UnknownForm;
            break :blk @truncate((pp >> 24) & M24);
        }
        const sp: i64 = @as(i64, sx24(state.s[a_s])) * sx24(state.s[b_s]);
        break :blk @as(u32, @truncate(@as(u64, @bitCast(sp >> 24)))) & M24;
    } else blk: {
        const sp: i64 = (@as(i64, sx24(state.s[a_s])) * sx24(state.s[b_s])) << 1;
        const half: i64 = if ((bundle[3] >> 22) & 1 == 1) 1 << 23 else 0;
        break :blk @as(u32, @truncate(@as(u64, @bitCast((sp + half) >> 24)))) & M24;
    };
    // The hi output follows the mode w3[20:18] (687, 689) over acc[47:24]: 0 zero, 1 a + X,
    // 2 a - X, 3 ~X (never rounded), 4 P, 5 P + X, 6 P - X, 7 X - P; 16 bits wide.  X is
    // picked by w3[21] and w3[13:10] below (711-714).
    const mode: u32 = (bundle[3] >> 18) & 7;
    const w21 = (bundle[3] >> 21) & 1 == 1;
    const w23 = (bundle[3] >> 23) & 1 == 1;
    // The X terms (711-718).  Index X: s<{w2[0], w1[31:29]}> (599's store index, 715); field
    // X: s<w3[13:10]>.  Either one at 0 is s0, the incoming xd latch << 8 (709, 716, 717).
    // hi takes the index X under w3[21] = 1 and the field X under w3[21] = 0 (711), except
    // mode 3, which takes the index X either way (718; 712's field-blind 0x0001).  lo takes
    // the field X.  hi terms sit at acc[47:24] (a, X) beside P = 2ab; lo terms are 24-bit (b,
    // X) beside P mod 2^24.
    const x_reg: u32 = (bundle[3] >> 10) & 0xF;
    const xs_idx: u32 = ((w2 & 1) << 3) | (bundle[1] >> 29);
    const p_only = mode == 4 and !w23;
    const uses_x = (hi_dest != 0 or lo_dest != 0) and !p_only;
    if (uses_x and (xs_idx == 0 or x_reg == 0) and state.xd > 0xFFFF) return RunError.UnknownForm;
    const xs_val: u32 = if (xs_idx == 0) (state.xd << 8) & M24 else state.s[xs_idx];
    const xf_val: u32 = if (x_reg == 0) (state.xd << 8) & M24 else state.s[x_reg];
    // w3[23] = 1 is a second table (718, 719, 721), measured in every form and mode.
    const lo_m: u32 = if (lo_dest == 0 or p_only) lo else blk: {
        const b_lo: u32 = state.s[b_s] & M24;
        const v: u32 = if (integer) (if (w23) switch (mode) {
            // 719, 721: integer; w3[21] only moves mode 0, which is 2 * (P + Xf) under
            // w3[21] = 1 (721, 722).
            0 => if (!w21) lo +% xf_val else (lo +% xf_val) << 1,
            1, 2 => b_lo,
            3 => b_lo +% xf_val,
            4 => lo,
            else => lo +% xf_val,
        } else switch (mode) {
            // 713, 717: P + X / P - X whatever w3[21]; other integer modes unmeasured.
            5 => lo +% xf_val,
            6 => lo -% xf_val,
            else => return RunError.UnknownForm,
        }) else if (!w21) (if (w23) switch (mode) {
            // 719: fractional, w3[21] = 0; modes 3, 6 and 7 add no X to lo.
            0 => lo -% xf_val,
            1, 2, 3 => b_lo,
            4 => b_lo +% xf_val,
            5 => b_lo -% xf_val,
            else => lo,
        } else switch (mode) {
            // 713: the field went to hi and lo is P (modes 5, 6); mode 3 is +X (719).
            3 => xf_val,
            5, 6 => lo,
            else => return RunError.UnknownForm,
        }) else if (w23) switch (mode) {
            0 => xf_val -% lo,
            1, 2 => b_lo,
            3, 4 => b_lo +% xf_val,
            5 => b_lo -% xf_val,
            else => lo +% xf_val,
        } else switch (mode) {
            0 => 0,
            1 => b_lo +% xf_val,
            2 => b_lo -% xf_val,
            3 => xf_val,
            5 => lo +% xf_val,
            6 => lo -% xf_val,
            else => xf_val -% lo,
        };
        break :blk v & M24;
    };
    const hi_m: u32 = if (p_only or hi_dest == 0) hi else blk: {
        if (integer) {
            if (w23) break :blk (if (w21) switch (mode) {
                // 719, 721: integer, w3[21] = 1; mode 0 is 2P (Xi does not enter).
                0 => hi << 1,
                1, 2 => state.s[a_s],
                3 => state.s[a_s] +% xs_val,
                4 => hi,
                else => hi +% xs_val,
            } else switch (mode) {
                // 721: integer, w3[21] = 0; hi drops Xi except in mode 5.
                1, 2, 3 => state.s[a_s],
                5 => hi +% xs_val,
                else => hi,
            }) & 0xFFFF;
            // w3[21] = 0 with a field: no X term (712, 713); w3[21] = 1: hi +- the index X (714).
            if (mode != 5 and mode != 6) return RunError.UnknownForm;
            if (!w21) break :blk if (x_reg != 0) hi else return RunError.UnknownForm;
            break :blk (if (mode == 5) hi +% xs_val else hi -% xs_val) & 0xFFFF;
        }
        const xi: i64 = @as(i64, sx24(xs_val)) << 24;
        const xf: i64 = @as(i64, sx24(xf_val)) << 24;
        const a_hi: i64 = @as(i64, state.s[a_s] & M24) << 24;
        const sp: i64 = (@as(i64, sx24(state.s[a_s])) * sx24(state.s[b_s])) << 1;
        // Mode 3 under w3[23] = 0 is +index X with any index, 0 included (719, 720; 689's ~
        // cell is withdrawn).
        const acc: i64 = if (w23 and w21) switch (mode) {
            0 => xi - sp,
            1, 2 => a_hi,
            3, 4 => a_hi + xi,
            5 => a_hi - xi,
            else => sp + xi,
        } else if (w23) switch (mode) {
            // 719: fractional, w3[21] = 0.  Mode 0 is P + ~Xi, with no rounding carry.
            0 => sp + ~xi,
            1, 2 => a_hi,
            3 => a_hi + xf,
            4 => a_hi + xi,
            5 => a_hi - xi,
            else => sp + xf,
        } else blk2: {
            const x = if (w21 or mode == 3) xi else xf;
            break :blk2 switch (mode) {
                0 => 0,
                1 => a_hi + x,
                2 => a_hi - x,
                3 => x,
                5 => sp + x,
                6 => sp - x,
                else => x - sp,
            };
        };
        const no_round = mode == 3 or (w23 and !w21 and mode == 0);
        const half: i64 = if ((bundle[3] >> 22) & 1 == 1 and !no_round) 1 << 23 else 0;
        break :blk @as(u32, @truncate(@as(u64, @bitCast((acc + half) >> 24)))) & 0xFFFF;
    };
    if (lo_dest != 0) state.s[lo_dest] = lo_m;
    if (hi_dest != 0) state.s[hi_dest] = hi_m;
}

fn execX18Q23(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w2 = bundle[2];
    const mode: u32 = (w2 >> 28) & 0x7;
    const dest_s: u32 = (w2 >> 12) & 0xF;
    const a_s: u32 = (w2 >> 16) & 0xF;
    const b_s: u32 = (w2 >> 20) & 0xF;
    const av: u64 = state.s[a_s] & M24;
    const bv: u64 = state.s[b_s] & M24;
    const prod: u64 = av * bv;
    // w3[0] = 1 rounds to nearest, 0 truncates (684).
    const rnd = bundle[3] & 1 == 1;
    const v: u32 = switch (mode) {
        4 => @truncate((if (rnd) @as(u64, @intCast(roundShr(@intCast(prod), 23))) else prod >> 23) & M24),
        else => return RunError.UnknownForm,
    };
    if (dest_s != 0) state.s[dest_s] = v;
}

fn execX18Rimm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const e_hi: u32 = w2 & 1;
    const e_lo: u32 = (w1 >> 29) & 0x7;
    const dest_e: u32 = ((e_hi << 3) | e_lo) & 0xF;
    const op: u32 = (w2 >> 25) & 0x7;
    const imm: u32 = (w2 >> 8) & 0xFFFF;
    const r_src: u32 = (w3 >> 11) & 0xF;
    const r_val: u32 = if (r_src == 0) 0 else state.r[r_src];
    const v: u32 = switch (op) {
        0 => imm,
        2 => (r_val +% imm) & 0xFFFF, // R + i
        else => return RunError.UnknownForm,
    };
    if (dest_e != 0) state.e[dest_e] = v;
}

fn execX18Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w2 = bundle[2];
    const dest_s: u32 = (head >> 21) & 0xF;
    const src_a: u32 = (w2 >> 17) & 0x1F;
    const a_val: u32 = if (src_a == 0) 0 else state.readA(src_a);
    // The X read returns all 24 bits (693, revising 692's 16-bit reading).
    const v: u32 = state.readX(a_val) orelse 0;
    if (dest_s != 0) state.s[dest_s] = v;
}

/// The x18 class 011/111 ALU slot (fact 168, 206): op w1[17:15] over
/// a = s<w2[5:2]>, b = s<w1[7:4]>.  Op 0 is only measured as pass (179).
const SWrite = struct { dest: u32, value: u32 };

/// The class-110 ALU2 slot (fact 527): s<w1[11:8]> <- op w1[17:15] of a = s<w3[6:3]>,
/// b = s<w1[7:4]>.  Op 0 under head[30:25] = 0x04 is the rounded shift (a + b + 2^(n-1)) >> n,
/// n = w3[28:25] (n = 0 a plain add); 0x09 and 0x0F the plain add.  Other codes, other ops
/// and a sum outside 24 bits are refused.
fn x18Alu110(state: *const State, bundle: []const u32) RunError!?SWrite {
    const w1 = bundle[1];
    const w3 = bundle[3];
    const dest: u32 = (w1 >> 8) & 0xF;
    if (dest == 0) return null;
    if ((w1 >> 15) & 7 != 0) return RunError.UnknownForm;
    const n: u6 = switch ((bundle[0] >> 25) & 0x3F) {
        0x04 => @intCast((w3 >> 25) & 0xF),
        0x09, 0x0F => 0,
        else => return RunError.UnknownForm,
    };
    const sum: i64 = @as(i64, sx24(state.s[(w3 >> 3) & 0xF])) + sx24(state.s[(w1 >> 4) & 0xF]);
    if (sum >= 1 << 23 or sum < -(1 << 23)) return RunError.UnknownForm;
    return .{ .dest = dest, .value = @as(u32, @truncate(@as(u64, @bitCast(roundShr(sum, n))))) & M24 };
}

fn x18SlotAlu(op: u32, a: u32, b: u32) RunError!u32 {
    return switch (op) {
        // 491: op 0 adds b (168's "pass" had b = s0).
        0 => (a +% b) & M24,
        2 => a & M24,
        1 => (a -% b) & M24,
        3 => (a +% 1) & M24,
        5 => (b -% a) & M24,
        7 => @intCast(@abs(sx16(a)) & M24),
        else => RunError.UnknownForm,
    };
}

/// x18 class 011 table B (641): head code 0x10 with n = w2[9:6] outside X18C3_ALU_N.
fn x18C3TableB(op: u32, a: u32, b: u32) RunError!u32 {
    return switch (op) {
        0 => (b -% a) & M24,
        1 => ~(a +% b) & M24,
        2, 3 => (0 -% a) & M24,
        4 => ~a & M24,
        5 => (a +% b +% 1) & M24,
        6 => (a +% 1) & M24,
        // a < 0 at 16 or 24 bits is not separated: refuse where the two disagree.
        7 => if ((sx16(a) < 0) != (sx24(a) < 0)) RunError.UnknownForm else if (sx24(a) < 0) (a +% 1) & M24 else (0 -% a) & M24,
        else => unreachable,
    };
}

/// The slot ALU as class 011 runs it: ops 4 (a - 1) and 6 (-a, from a's low 16 bits, like op 7's
/// abs) are measured there (643 follow-up, fact 641 rows); class 111 still refuses them.
fn x18C3SlotAlu(op: u32, a: u32, b: u32) RunError!u32 {
    return switch (op) {
        4 => (a -% 1) & M24,
        6 => @as(u32, @truncate(@as(u64, @bitCast(-sx16(a))))) & M24,
        // |a| over 24 bits, wrapping at -2^23: abs(0x800000) = 0x800000 (708).
        7 => @intCast(@abs(sx24(a)) & M24),
        else => x18SlotAlu(op, a, b),
    };
}

/// shr / rshr / lsr by a register count (644): b >= 0 shifts right (arithmetic, rounded, or
/// logical over 24 bits), b < 0 shifts left by -b.  Counts are measured over |b| <= 12 (644,
/// 645); any other b is refused, as is a left shift past 24 bits.
const X18C3ShiftKind = enum { shr, rshr, lsr };
fn x18C3ShiftBy(kind: X18C3ShiftKind, v: u32, b: u32) RunError!u32 {
    const k = sx24(b);
    if (k < -12 or k > 12) return RunError.UnknownForm;
    if (k < 0) return x18C3Shl(v, @intCast(-k));
    return switch (kind) {
        .shr => x18C3Shr(v, @intCast(k)),
        .rshr => x18C3Rnd(v, @intCast(k)),
        .lsr => (v & M24) >> @intCast(k),
    };
}

/// 0x36 / 0x37 / 0x38's register-count shift kinds (645).
const X18C3_SHIFT_36 = [3]X18C3ShiftKind{ .shr, .rshr, .lsr };

/// rot24(v, b): rotate the 24-bit value left by b, right for b < 0 (645, |b| <= 12).
fn x18C3Rot(v: u32, b: u32) RunError!u32 {
    const k = sx24(b);
    if (k < -12 or k > 12) return RunError.UnknownForm;
    const l: u5 = @intCast(@mod(k, 24));
    const x = v & M24;
    if (l == 0) return x;
    return ((x << l) | (x >> @intCast(24 - @as(u6, l)))) & M24;
}

/// Ops 2/3/4 min, op 6 max, signed 24-bit (644).
fn x18C3MinMax(op: u32, x: u32, y: u32) u32 {
    const lo = sx24(x) < sx24(y);
    return (if ((op == 6) != lo) x else y) & M24;
}

/// Code 0x26's "min" (op 2) gives a when a < 0 and "max" (op 6) gives a when a > 0, otherwise b
/// (951: b never moves the choice).  The comparand, 0 or a register that held 0, is OPEN.
fn x18C3SignSel(op: u32, a: u32, b: u32) u32 {
    const sa = sx24(a);
    return (if (if (op == 6) sa > 0 else sa < 0) a else b) & M24;
}

/// x18 class 011 unary ops 2/3/4/6 under the 45 codes 641-643 left (644).  Null for codes this
/// table does not cover.  #n is the immediate n; S = {2, 5, 6, 7, 9}.  The fit covers n = 0..2,
/// so n > 2 is refused except where a code selects on S.  Op 7 runs only under 0x09-0x0F.
fn x18C3Unary644(code: u32, op: u32, n: u32, a: u32, b: u32, p3: bool) RunError!?u32 {
    const covered = switch (code) {
        0x06...0x0F, 0x12...0x15, 0x1A...0x22, 0x24...0x2F, 0x36...0x39, 0x3B...0x3F => true,
        else => false,
    };
    if (!covered) return null;
    if (op == 7 and !(code >= 0x09 and code <= 0x0F)) return RunError.UnknownForm;
    const uses_s = switch (code) {
        0x12...0x15, 0x24, 0x25 => true,
        else => false,
    };
    if (n > 2 and !uses_s) return RunError.UnknownForm;
    const in_s = cond646(n, p3);
    const imm = n;
    const logic_imm: u32 = (switch (op) {
        2 => a | imm,
        3 => a & imm,
        4 => ~imm,
        else => imm,
    }) & M24;
    const logic_b: u32 = (switch (op) {
        2 => a | b,
        3 => a & b,
        4 => ~b,
        else => b,
    }) & M24;
    const pick_imm = if (op == 6) a & M24 else imm; // 0x29 / 0x2F: #n for ops 2/3/4, a for 6
    return switch (code) {
        0x06 => try x18C3ShiftBy(.shr, try x18C3SlotAlu(op, a, b), b),
        0x07 => try x18C3ShiftBy(.rshr, try x18C3SlotAlu(op, a, b), b),
        0x08 => if (op == 6) RunError.UnknownForm else try x18C3ShiftBy(.lsr, try x18C3SlotAlu(op, a, b), b),
        0x09...0x0F => try x18C3SlotAlu(op, a, b),
        0x12, 0x13 => if (in_s) try x18C3SlotAlu(op, a, b) else (switch (op) {
            2 => a,
            3 => a -% 1,
            4 => a +% 1,
            else => ~a,
        }) & M24,
        0x14, 0x15 => if (in_s) try x18C3SlotAlu(op, a, b) else (switch (op) {
            2 => ~(a +% 1),
            3, 4 => ~a,
            else => a,
        }) & M24,
        0x1A => try x18C3ShiftBy(.shr, logic_imm, b),
        0x1B => try x18C3ShiftBy(.lsr, logic_imm, b),
        0x1C => logic_imm,
        0x1D...0x1F => logic_b,
        0x20, 0x22 => 0,
        0x21 => if (op == 4) RunError.UnknownForm else 0,
        0x24 => if (in_s) try x18C3SlotAlu(op, a, b) else b & M24,
        0x25 => if (in_s) a & M24 else logic_b,
        // 951: code 0x26 ops 2 / 6 select on a's sign, not a compare with b.
        0x26 => if (op == 2 or op == 6) x18C3SignSel(op, a, b) else x18C3MinMax(op, a, b),
        0x2A => x18C3MinMax(op, a, b),
        0x27, 0x2B => if (op == 6) a & M24 else b & M24,
        0x28 => x18C3MinMax(op, a, imm),
        0x29 => pick_imm,
        0x2C => try x18C3Shl(x18C3MinMax(op, a, b), n),
        0x2D => if (n == 0) x18C3MinMax(op, a, b) else try x18C3Rnd(x18C3MinMax(op, a, b), n),
        0x2E => try x18C3ShiftBy(.shr, x18C3MinMax(op, a, imm), b),
        0x2F => try x18C3ShiftBy(.lsr, pick_imm, b),
        0x3B => if (op == 4) b & M24 else 0,
        0x3C => if (n <= 1) try x18C3SlotAlu(op, a, b) else if (n == 2) b & M24 else RunError.UnknownForm,
        0x3D, 0x3F => if (n <= 1) try x18C3SlotAlu(op, a, b) else RunError.UnknownForm,
        0x3E => if (op == 4) try x18C3Shr(a, n) else RunError.UnknownForm,
        0x36...0x38 => switch (op) {
            2 => try x18C3ShiftBy(X18C3_SHIFT_36[code - 0x36], a, b),
            // 645: op 3 at n = 2 shifts left by b (0x37 rounding the reverse shift); n < 2 gives a.
            3 => if (n < 2) a & M24 else try x18C3ShiftBy(if (code == 0x37) .rshr else .shr, a, (0 -% b) & M24),
            4 => if (n < 2) a & M24 else try x18C3ShiftBy(X18C3_SHIFT_36[code - 0x36], a, b),
            // 645: op 6 rotates the 24-bit value by b; 0x36 / 0x37 rotate a | (a < 0).
            else => try x18C3Rot(if (code != 0x38 and sx24(a) < 0) a | 1 else a, b),
        },
        // 645: 0x39, n < 2 shlz for every op; n = 2 asrz for op 3, lsrz for the others.
        else => blk: {
            const k = sx24(b);
            if (k < -12 or k > 12) return RunError.UnknownForm;
            if (n < 2) break :blk if (k < 0) 0 else try x18C3Shl(a, @intCast(k));
            if (op == 3) break :blk if (k < 0) (if (sx24(a) < 0) M24 else 0) else try x18C3Shr(a, @intCast(k));
            break :blk if (k < 0) 0 else (a & M24) >> @intCast(k);
        },
    };
}

/// v << n at 24 bits; a result past 24 bits is unmeasured and refused.
fn x18C3Shl(v: u32, n: u32) RunError!u32 {
    const r = @as(i64, sx24(v)) << @intCast(n);
    if (r >= 1 << 23 or r < -(1 << 23)) return RunError.UnknownForm;
    return @as(u32, @truncate(@as(u64, @bitCast(r)))) & M24;
}

/// v >> n, arithmetic (floor), at 24 bits.
fn x18C3Shr(v: u32, n: u32) RunError!u32 {
    return @as(u32, @truncate(@as(u64, @bitCast(@as(i64, sx24(v)) >> @intCast(n))))) & M24;
}

/// (a + 2^(n-1)) >> n, n >= 1 (643, code 0x34); a sum past 24 bits is unmeasured and refused.
fn x18C3Rnd(a: u32, n: u32) RunError!u32 {
    const sum = @as(i64, sx24(a)) + (@as(i64, 1) << @intCast(n - 1));
    if (sum >= 1 << 23) return RunError.UnknownForm;
    return @as(u32, @truncate(@as(u64, @bitCast(sum >> @intCast(n))))) & M24;
}

/// The n values (w2[9:6]) under which head codes 0x10 and 0x23 run the slot ALU (641).
/// The class-011 slot value (641, correcting 361; 752): head code head[30:25] 0x10 and 0x23 run the
/// slot ALU when n = w2[9:6]'s 646 condition holds on p3 (641's {2, 5, 6, 7, 9} was p3 = 1);
/// otherwise table B (0x10) or b (0x23).  Unary ops (w1[17:15] 2, 3, 4, 6, 7) under codes 0x00-0x02 shift the result left
/// by n, under 0x03-0x05 right, arithmetic (642, correcting 361's pre-shift of a).  Under
/// 0x16-0x19, 0x30-0x35 and 0x3A (643) unary ops give LOGIC {2: a|b, 3: a&b, 4: ~b, 6/7: b}
/// << n (0x16/0x17) or >> n (0x18/0x19); a << n / a (0x30-0x32), a >> n / a (0x33, 0x35),
/// rounded a >> n / a (0x34) for ops 2/6/7 / 3/4; 0x3A a << n for ops 2/3, a >> n for 4/6/7.
/// Any other n != 0 is refused (370 measures it only as a shift on binary ops).
fn x18C3Value(h: u32, w1: u32, w2: u32, a: u32, b: u32, p3: bool) RunError!u32 {
    const op = (w1 >> 15) & 7;
    const n = (w2 >> 6) & 0xF;
    // 1227: op 7 with b = 0, whatever n (0, 1, 3, 7 measured): |a|, 0 or a by code.
    // 1231: by sign and n (0, 1, 4, 9): |a| shifted, saturated |a|, min(a, 0), #n and the
    // right shifts, measured at a = +-0x123456, 0x800000, 0x7FFFFF, +-1.
    if (op == 7 and b & M24 == 0) {
        const sa: i64 = sx24(a);
        const mag: i64 = @intCast(@abs(sa));
        const sat_mag: i64 = @min(mag, (1 << 23) - 1);
        const nn: u6 = @intCast(n);
        const half: i64 = if (n == 0) 0 else @as(i64, 1) << @intCast(n - 1);
        const v: ?i64 = switch ((h >> 25) & 0x3F) {
            0x06, 0x08, 0x09, 0x0B, 0x0D, 0x0E, 0x3D, 0x3F => mag,
            0x17, 0x19, 0x1E, 0x20, 0x21, 0x22, 0x26, 0x2A, 0x2C, 0x2D, 0x3B => 0,
            0x36...0x39 => sa,
            0x00, 0x02 => mag << nn,
            0x01 => @min(mag << nn, (1 << 23) - 1),
            0x03 => mag >> nn,
            0x04 => (sat_mag + half) >> nn,
            0x07, 0x0A, 0x0C, 0x0F, 0x3C => sat_mag,
            0x1D, 0x1F, 0x27, 0x2B => @min(sa, 0),
            0x28 => n,
            0x33, 0x3A => sa >> nn,
            0x34 => (sa + half) >> nn,
            0x35 => @as(i64, a & M24) >> nn,
            // 1228 / 1231: with a < 0 these disagree with 641-644 (0x10 at a = 0x800000, n = 9
            // gave 0x7FFFFF) and fit no rule yet: refused.
            0x05, 0x10, 0x11, 0x16, 0x18 => if (sa < 0) return RunError.UnknownForm else null,
            else => null,
        };
        if (v) |x| return @truncate(@as(u64, @bitCast(x)) & M24);
    }
    return switch ((h >> 25) & 0x3F) {
        // 777: 0x0E op 0 is a + b at every n; n only picks 776's p write.
        0x0E => if (op == 0) x18C3SlotAlu(op, a, b) else if (n != 0) RunError.UnknownForm else x18C3SlotAlu(op, a, b),
        // 644: 0x11 runs as 0x10.
        0x10, 0x11 => if (cond646(n, p3)) x18C3SlotAlu(op, a, b) else x18C3TableB(op, a, b),
        0x23 => if (cond646(n, p3)) x18C3SlotAlu(op, a, b) else b & M24,
        // 710: 0 for every op (measured at n = 0 and 2).
        0x22 => if (n <= 2) 0 else RunError.UnknownForm,
        else => |code| {
            const unary = op == 2 or op == 3 or op == 4 or op == 6 or op == 7;
            if (unary) {
                const logic: u32 = switch (op) {
                    2 => a | b,
                    3 => a & b,
                    4 => ~b,
                    else => b,
                } & M24;
                const shifting = op == 2 or op == 6 or op == 7; // 0x30-0x35: ops 3 / 4 give a
                switch (code) {
                    // 642: codes 0x00-0x02 shift the result left by n, 0x03-0x05 right (floor).
                    0x00...0x02 => return x18C3Shl(try x18C3SlotAlu(op, a, b), n),
                    0x03...0x05 => return x18C3Shr(try x18C3SlotAlu(op, a, b), n),
                    // 643: the logic ops, shifted.
                    0x16, 0x17 => return x18C3Shl(logic, n),
                    0x18, 0x19 => return x18C3Shr(logic, n),
                    0x30...0x32 => return if (shifting) x18C3Shl(a, n) else a & M24,
                    0x33, 0x35 => return if (shifting) x18C3Shr(a, n) else a & M24,
                    0x34 => return if (!shifting or n == 0) a & M24 else x18C3Rnd(a, n),
                    0x3A => return if (op == 2 or op == 3) x18C3Shl(a, n) else x18C3Shr(a, n),
                    else => if (try x18C3Unary644(code, op, n, a, b, p3)) |v| return v,
                }
            }
            return if (n != 0) RunError.UnknownForm else x18C3SlotAlu(op, a, b);
        },
    };
}

/// Class 011 (fact 168, 179, 200, 206, 683): the slot result goes to
/// s<w1[11:8]> and R<w3[10:7]> (#head[20:5] when w3[3] = 1, 688), and p<w2[17:14]> <- cond head[28:25] of it.
/// Conds 0 (true), 11 (v <= 0) and 13 (v == 0) are measured (743); other conds leave p alone.
/// w3[0] = 0 is the branch form (178, 179): the datapath runs alongside, and if p<w2[31:28]>
/// (p0 always), read before this bundle's own p write, control goes to q + sx15({w2[0],
/// w1[31:18]}) after two delay slots.  w3[1] = 1 there wedges.
fn execX18C3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    if (w3 & 1 == 0) {
        if ((w3 >> 1) & 1 == 1) return RunError.UnknownForm;
        const c: u32 = w2 >> 28;
        const taken = c == 0 or state.p[c] != 0;
        try x18C3Slots(gpa, state, bundle);
        if (taken) {
            const f15: u32 = ((w2 & 1) << 14) | (w1 >> 18);
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        return;
    }
    return x18C3Slots(gpa, state, bundle);
}

fn x18C3Slots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const a: u32 = state.s[(w2 >> 2) & 0xF];
    const b: u32 = state.s[(w1 >> 4) & 0xF];
    const v = try x18C3Value(h, w1, w2, a, b, state.p[3] != 0);
    const dest_s: u32 = (w1 >> 8) & 0xF;
    // The head's load slot (own-x18b and siblings, 645 note): s<head[24:21]> <- Y:[e<w3[28:25]>].
    // Only words below 0x8000 were loaded (sign unmeasured), and a dest shared with the slot's
    // dest or operands has no measured order: refuse those.
    // The source mux w1[14:12] (683, 369): 000 delivers 0, 001/010/101 the Y read, 110 the
    // immediate head[20:5]; 011, 100, 111 are OPEN, and so is e1 under 010/101.
    const ld_dest: u32 = (h >> 21) & 0xF;
    const p_and = (w2 >> 28) == 0 or state.p[w2 >> 28] != 0;
    const cond = try x18C3Cond(h, w1, w2, v, b, if (state.unset_reads) |u| &u.open_p else null, p_and);
    var ld_val: u32 = 0;
    if (ld_dest != 0) {
        switch ((w1 >> 12) & 7) {
            // 850: mux 000 delivers the complement of the slot's p condition (683's 0 had it
            // true); where the condition is unmeasured, 683's 0.
            0 => ld_val = if (cond) |bit| @intFromBool(!bit) else 0,
            1, 2, 5 => |m| {
                if (m != 1 and (w3 >> 25) & 0xF == 1) return RunError.UnknownForm;
                ld_val = state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0;
                if (ld_val & 0x8000 != 0) return RunError.UnknownForm;
            },
            6 => ld_val = (h >> 5) & 0xFFFF,
            else => return RunError.UnknownForm,
        }
        if (ld_dest == dest_s or ld_dest == (w2 >> 2) & 0xF or ld_dest == (w1 >> 4) & 0xF) return RunError.UnknownForm;
    }
    // w3[3] = 1 writes #head[20:5] to the R dest instead of the result (688, revising 683),
    // and to the A dest (849).
    const w3_imm = (w3 >> 3) & 1 == 1;
    const r_val: u32 = if (w3_imm) (h >> 5) & 0xFFFF else v & 0xFFFF;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    // The result also lands in A<2 * w1[3:0] + head[31]> (fact 345): measured with the and
    // (A2 <- s12 & s11). A31 is not a plain register (649): refused.
    const dest_a: u32 = ((w1 & 0xF) << 1) | (h >> 31);
    if (dest_a == 31) return RunError.UnknownForm;
    // 885: with w3[5:4] = 11 and w2[22] = 0, X:[A<w2[21:18]>] <- s<w2[13:10]>, both read
    // before this bundle's writes; w2[23] is inert.  The A field is 4 bits: w2[22] is the enable.
    if ((w3 >> 4) & 3 == 3 and (w2 >> 22) & 1 == 0) {
        const st_a: u32 = (w2 >> 18) & 0xF;
        state.putX(gpa, state.readA(st_a), state.s[(w2 >> 10) & 0xF] & M24) catch return RunError.OutOfMemory;
    }
    if (dest_s != 0) state.s[dest_s] = v;
    if (ld_dest != 0) state.s[ld_dest] = ld_val;
    if (dest_r != 0) state.r[dest_r] = r_val;
    if (dest_a != 0) state.setA(dest_a, if (w3_imm) (h >> 5) & 0xFFFF else v);
    if (cond) |bit| {
        const pd: u32 = (w2 >> 14) & 0xF;
        // p0 reads 1 (682): cond 0's true into p0 changes nothing; other p0 writes are unmeasured.
        if (pd != 0) state.p[pd] = @intFromBool(bit) else if ((h >> 25) & 0xF != 0) return RunError.UnknownForm;
    }
}

/// The class-011 p<w2[17:14]> write, cond = head[28:25] (the code's low bits).  Codes below
/// 0x10 always write (776): 0x0E is p <- n not in {2, 5, 6, 7, 9}, operand-free; the others,
/// at n = 0 with b = s0, 2 / 5 / 8 v >= 0, 11 / 12 v <= 0, 13 v == 0, the rest 1.  With n != 0
/// or b != s0 b enters the compare (OPEN): p is left alone, as 743 left the unmeasured conds,
/// so the measured value rows (641-644) keep running.  Codes 0x10 up keep 743: cond 0 true,
/// 11 v <= 0, 13 v == 0, others leave p alone; 13 with b != s0 writes 1 while b != 0, whatever
/// v (1221: and / or, code 0x1D); b = 0 there is OPEN.  null: no write.
fn x18C3Cond(h: u32, w1: u32, w2: u32, v: u32, b: u32, open_p: ?*u64, p_and: bool) RunError!?bool {
    const code: u32 = (h >> 25) & 0x3F;
    const cond: u32 = code & 0xF;
    const n: u32 = (w2 >> 6) & 0xF;
    const sv = sx16(v);
    // 921: ANDed with p<w2[31:28]> (p0 reads 1, 776's case): one measured word copies p8 into p3.
    if (code == 0x0E) return p_and and switch (n) {
        2, 5, 6, 7, 9 => false,
        else => true,
    };
    if (code < 0x10) {
        if (n != 0 or (w1 >> 4) & 0xF != 0) {
            if (open_p) |c| c.* += 1;
            return null;
        }
        return switch (cond) {
            2, 5, 8 => sv >= 0,
            11, 12 => sv <= 0,
            13 => sv == 0,
            else => true,
        };
    }
    if (cond == 13 and (w1 >> 4) & 0xF != 0) {
        if (b & M24 != 0) return true;
        if (open_p) |c| c.* += 1;
        return null;
    }
    return switch (cond) {
        0 => true,
        11 => sv <= 0,
        13 => sv == 0,
        else => null,
    };
}

/// Class 111 (fact 174, 202, 203, 206).  40-bit MAC: P =
/// s<w2[27:24]> * s<w2[31:28]> << 1 (16-bit signed), X = s<w1[31:28]> in
/// bits 39:24 plus sx16 s<w2[3:0]> as bits 23:0; mode w3[6:4] combines them,
/// hi acc[39:24] -> s<w3[3:0]>, lo acc[15:0] -> s<w2[15:12]>.  ALU slot:
/// s<w1[11:8]> <- op w1[17:15] of a = s<w2[19:16]>, b = s<w1[7:4]>, then
/// shifted by w3[14:11] (head[27] = 1: right, rounding; 0: left).  Y store
/// (w2[22:21] = 11) of s<w2[3:0]> at Y:[e<w3[28:25]>].  Inputs latch first.
fn execX18C7(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const hi_dest: u32 = w3 & 0xF;
    const lo_dest: u32 = (w2 >> 12) & 0xF;
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    if (dest_a == 31) return RunError.UnknownForm;
    const a_val: u32 = if ((w2 >> 23) & 1 == 1) (h >> 5) & 0xFFFF else x18RSlot(state, w3);
    const x_lo_raw: u32 = state.s[w2 & 0xF] & 0xFFFF;
    const st_val: u32 = x_lo_raw;
    // X slot s<head[24:21]>: muxes 1, 2 and 6 the immediate head[20:5] (175); 3, 4 and 5 lanes
    // of Y:[e<w3[28:25]>] (486: Y[7:0] << 8, (Y << 7)[15:0], Y) when w2[22:21] = 01.  Other
    // w2[22:21]: mux 3 takes yd[7:0] << 8 (597), muxes 4 / 5 are OPEN.
    const xs_dest: u32 = (h >> 21) & 0xF;
    // The muxes 3-5 fresh read sets yd to the raw word (after 597); only yd[7:0] is measured,
    // the rest follows x00.
    var yd_new: ?u32 = null;
    const xs_val: u32 = if (xs_dest == 0) 0 else blk: {
        const fresh = (w2 >> 21) & 3 == 1;
        const lane = (w1 >> 12) & 7;
        if (fresh and lane >= 3 and lane <= 5) yd_new = (state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0) & 0xFFFF;
        const y: u32 = if (fresh) (state.getY(state.e[(w3 >> 25) & 0xF]) orelse 0) & 0xFFFF else state.yd & 0xFFFF;
        break :blk switch ((w1 >> 12) & 7) {
            1, 2, 6 => (h >> 5) & 0xFFFF,
            3 => (y & 0xFF) << 8,
            4 => if (fresh) shl7(y) else return RunError.UnknownForm,
            5 => if (fresh) y else return RunError.UnknownForm,
            else => return RunError.UnknownForm,
        };
    };
    var acc: i64 = 0;
    const mode: u32 = (w3 >> 4) & 7;
    // 1213: s0 as the accumulator's hi or lo input is not 0 on silicon: a macf from s0, s0
    // added W * (2^24 + 1) with W = (b << 8) mod 2^24 (163 of 169 rows; the source of the bus
    // value is open). Refused for every mode that reads the accumulator input. With a register
    // holding 0 for hi, a low from anywhere (ldi + alu included) matches the model (1214; 1208
    // and 1211's offsets were this).
    if ((hi_dest != 0 or lo_dest != 0) and mode != 4 and ((w1 >> 28) & 0xF == 0 or w2 & 0xF == 0)) return RunError.UnknownForm;
    // Mode 5: the 701 running MAC, 24-bit operands and a 48-bit acc, floored (w3[8] = 0) or
    // rounded (w3[8] = 1, 1217: hi = sat48(acc + 2^23) >> 24 at full 24-bit operands).
    const mac48_on = mode == 5;
    if ((hi_dest != 0 or lo_dest != 0) and mac48_on) {
        acc = mac48(5, state.s[(w1 >> 28) & 0xF], state.s[w2 & 0xF], state.s[(w2 >> 24) & 0xF], state.s[(w2 >> 28) & 0xF]);
    } else if (hi_dest != 0 or lo_dest != 0) {
        // a and b are measured at 16-bit magnitudes only (665): wider values refused.
        const a_v: i64 = sx24(state.s[(w2 >> 24) & 0xF]);
        const b_v: i64 = sx24(state.s[(w2 >> 28) & 0xF]);
        if (a_v < -0x8000 or a_v > 0x7FFF or b_v < -0x8000 or b_v > 0x7FFF) return RunError.UnknownForm;
        const p: i64 = a_v * b_v * 2;
        // Mode 5's X_lo is the 24-bit register unsigned, and its low output acc mod 2^24, so
        // (hi, lo) fed back chain exactly with w3[8] = 0 (665, 668). The other modes keep 203's
        // 16-bit readings: X_lo sign-extended from 16, taken unsigned at 24.
        const x_lo: i64 = if (mode == 5) state.s[w2 & 0xF] & M24 else sx16To24(x_lo_raw);
        const x: i64 = (@as(i64, state.s[(w1 >> 28) & 0xF] & 0xFFFF) << 24) + x_lo;
        acc = switch (mode) {
            3 => x,
            4 => p,
            5 => x + p,
            6 => p - x,
            7 => x - p,
            else => return RunError.UnknownForm,
        };
    }
    // w3[8] rounds the high write half toward +inf on the final sum, every mode (601 and
    // after); the low write is the unrounded acc (665).
    // 1217: on the 48-bit acc the rounding saturates rather than wraps (7FFFFF FFFFFF stays).
    const acc_hi: i64 = if ((w3 >> 8) & 1 == 0) acc else if (mac48_on) @min(acc + (1 << 23), (@as(i64, 1) << 47) - 1) else acc + (1 << 23);
    var alu_v: u32 = 0;
    if (alu_dest != 0) {
        const r = try x18SlotAlu((w1 >> 15) & 7, state.s[(w2 >> 16) & 0xF], state.s[(w1 >> 4) & 0xF]);
        const n: u5 = @intCast((w3 >> 11) & 0xF);
        alu_v = if ((h >> 27) & 1 == 1) blk: {
            break :blk @truncate(@as(u64, @bitCast(roundShr(sx24(r), n))) & 0xFFFF);
        } else (r << n) & 0xFFFF;
    }
    if ((w2 >> 21) & 3 == 3) {
        state.putY(gpa, state.e[(w3 >> 25) & 0xF], st_val) catch return RunError.OutOfMemory;
    }
    const acc_u: u64 = @bitCast(acc);
    const hi_u: u64 = @bitCast(acc_hi);
    // The e slot (703): e<w1[23:20]> <- AGU10[w1[27:24]](e<w3[28:25]>); fn 2 (+1) measured.
    const dest_e: u32 = (w1 >> 20) & 0xF;
    if (dest_e != 0 and (w1 >> 24) & 0xF != 2) return RunError.UnknownForm;
    if (xs_dest != 0) state.s[xs_dest] = xs_val;
    if (yd_new) |v| state.yd = v;
    if (dest_e != 0) state.e[dest_e] = (state.e[(w3 >> 25) & 0xF] +% 1) & 0xFFFF;
    if (hi_dest != 0) state.s[hi_dest] = @truncate((hi_u >> 24) & (if (mac48_on) M24 else 0xFFFF));
    if (lo_dest != 0) state.s[lo_dest] = @truncate(acc_u & (if (mode == 5) M24 else 0xFFFF));
    if (alu_dest != 0) state.s[alu_dest] = alu_v;
    // 344: A<2*w1[3:0] + head[31]> <- #head[20:5] when w2[23] = 1, else the AGU3 sum.
    if (dest_a != 0) state.setA(dest_a, a_val);
}

/// The class 010/101 R slot (fact 194, 195):
/// R<w3[10:7]> <- AGU3[w3[24:20]](x = A<w3[19:15]>, y = R<w3[14:11]>).
fn x18RSlot(state: *const State, w3: u32) u32 {
    return agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), state.r[(w3 >> 11) & 0xF], 0);
}

/// Class 010 (fact 176, 194, 267): X slot s<head[24:21]> by mux
/// w1[14:12] (001 = e<w3[28:25]>, 110 = #head[20:5]); e AGU
/// e<w1[23:20]> <- AGU10[w1[27:24]](e<w3[28:25]>) when w1[29] = 1; R slot;
/// and the multiply when w2[30:28] = 4.  Inputs latch before writes.
fn execX18C2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const x_e_val: u32 = state.e[(w3 >> 25) & 0xF];
    const dest_s: u32 = (h >> 21) & 0xF;
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    // Mux 011 (685, 686): w1[28] = 1 reads Y:[e<w3[28:25]>] and sets yd to it; w1[28] = 0 takes
    // yd.  Either way the slot gets [7:0] << 8, class 111's mux-3 rule (597).
    const fresh3 = (w1 >> 12) & 7 == 3 and (w1 >> 28) & 1 == 1;
    const y3: u32 = if (fresh3) (state.getY(x_e_val) orelse 0) & 0xFFFF else state.yd & 0xFFFF;
    const xs_val: u32 = if (dest_s == 0) 0 else switch ((w1 >> 12) & 7) {
        1 => x_e_val,
        3 => (y3 & 0xFF) << 8,
        6 => (h >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    // 1540 (kit 389, 1052): w1[30] = 1 moves the e AGU: e<w1[23:20]> <- #head[20:5], R<w3[10:7]> <-
    // AGU10[w1[27:24]](e<w3[28:25]>, R<w3[14:11]>), and A<w2[9:5]> <- A<w2[4:0]> + the AGU3 sum (00028a38
    // 66740000 ..: e7 <- 0x1451, R7 <- e7 + R2, A5 <- A6 + A5 + R2 under two seed sets; 80829df8 50243007
    // 0600018d 4cc78000: e2 <- 0x14EF, A12 <- A13 + A15 + 1).
    const imm_e = (w1 >> 30) & 1 == 1;
    const e_val: u32 = if (dest_e == 0) 0 else if (imm_e) (h >> 5) & 0xFFFF else blk: {
        if ((w1 >> 29) & 1 == 0) return RunError.UnknownForm;
        break :blk try agu10Eval((w1 >> 24) & 0xF, x_e_val, 0);
    };
    // w2[27:24] != 0 can offset the R write (598: 1, 6 and F measured, no rule yet): OPEN.
    if (dest_r != 0 and (w2 >> 24) & 0xF != 0) return RunError.UnknownForm;
    const sum3: u32 = x18RSlot(state, w3);
    const r_val: u32 = if (imm_e and dest_r != 0) try agu10Eval((w1 >> 24) & 0xF, x_e_val, state.r[(w3 >> 11) & 0xF]) else sum3;
    const dest_a2: u32 = if (imm_e) (w2 >> 5) & 0x1F else 0;
    const a2_val: u32 = (state.readA(w2 & 0x1F) +% sum3) & 0xFFFF;
    if (((w2 >> 28) & 7) == 4) try execX18Q23(gpa, state, bundle);
    if (dest_s != 0) state.s[dest_s] = xs_val;
    if (fresh3 and dest_s != 0) state.yd = y3;
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_r != 0) state.r[dest_r] = r_val;
    // 353: A<2*w1[3:0] + head[31]> <- #head[20:5] when w1[31] = 1, else the R slot sum.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    if (dest_a != 0) state.setA(dest_a, if (w1 >> 31 == 1) (h >> 5) & 0xFFFF else sum3);
    if (dest_a2 != 0) state.setA(dest_a2, a2_val);
}

/// Class 101 (fact 195): the rimm e slot, class 010's R slot (its sum also lands
/// in A<2*w1[3:0] + head[31]>, fact 955), and an X slot s<head[24:21]> whose mux
/// 001 is the R slot's value.
///
/// Also the ALU word slot (fact 237): s<w1[11:8]> <- ALU05 code
/// head[30:25], m w1[17:15], # w2[7:4] over a = s<w1[7:4]>, b = s<w3[6:3]>;
/// and the branch (201): w2[30:29] = 00 jumps sext(w1[28:18]) words when
/// p<{w3[2:0], w2[31]}> is set.  Other w2[30:29] values are measured only
/// as not branching.
fn execX18C5(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const r_val: u32 = x18RSlot(state, w3);
    const dest_s: u32 = (h >> 21) & 0xF;
    if (dest_s != 0 and ((w1 >> 12) & 7) != 1) return RunError.UnknownForm;
    const alu_dest: u32 = (w1 >> 8) & 0xF;
    const alu_val: ?u32 = if (alu_dest == 0) null else blk: {
        const word: u32 = (((h >> 25) & 0x3F) << 5) | (((w1 >> 15) & 7) << 23) | (((w2 >> 4) & 0xF) << 19);
        break :blk try aluWord(word, sx24(state.s[(w1 >> 4) & 0xF]), sx24(state.s[(w3 >> 3) & 0xF]));
    };
    try execX18Rimm(gpa, state, bundle);
    const dest_r: u32 = (w3 >> 7) & 0xF;
    if (dest_r != 0) state.r[dest_r] = r_val;
    // 955: A<2*w1[3:0] + head[31]> also gets the R slot's sum; index 0 unmeasured.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    if (dest_a != 0) state.setA(dest_a, r_val);
    if (dest_s != 0) state.s[dest_s] = r_val;
    if (alu_dest != 0) state.s[alu_dest] = alu_val orelse return RunError.UnknownForm;
    if ((w2 >> 29) & 3 == 0 and state.p[(((w3 & 7) << 1) | (w2 >> 31)) & 0xF] == 1) {
        const off11: u32 = (w1 >> 18) & 0x7FF;
        state.pending_jmp_offset = if (off11 & 0x400 != 0)
            @as(i32, @bitCast(off11 | 0xFFFFF800))
        else
            @as(i32, @intCast(off11));
    }
}

/// Class 000 (fact 169, 177, 180, 205, 266), inputs latched before writes:
/// one e AGU, fn w1[29:26], x = e<w3[28:25]>, y = e<{w2[1:0], w1[31:30]}>, w2[15]
/// picking the table; e<w1[25:22]> <- it; s<head[24:21]> and s<w1[21:18]> <- X mux
/// w1[17:15] (0 / - / the AGU / - / - / X:[A<w2[12:8]>] when w2[14:13] = 01, else
/// xd / - / 0); Y store (w2[7], w2[16]) of s<{w3[2:0], w2[31]}> at Y:[x]; second e
/// slot e<w2[5:2]> <- y - 1, where w2[17] = 0 reads y as 0 in phase T = 0 and
/// flips T (T survives runs, reset to 0).  A<2*w1[3:0] + head[31]> <- #head[20:5]
/// (w2[30] = 1) or AGU3 over A and R plus y on the phase the second e slot reads 0
/// (fact 351, 352, 956).
fn execX18C0(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const x: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.e[((w2 & 3) << 2) | ((w1 >> 30) & 3)];
    const f: u32 = (w1 >> 26) & 0xF;
    // 1539 (census t1): fn 6 on this table is x + R<w3[14:11]>: 00400018 19c28000 0002a500 0e003800 wrote e7
    // <- e7 + R7 under both seed sets (x alone where R reads 0).
    const ry: u32 = state.r[(w3 >> 11) & 0xF];
    const eop: u32 = (if ((w2 >> 15) & 1 == 1) switch (f) {
        6 => x +% ry,
        0, 7, 13 => x,
        2 => x +% 1,
        3 => 1,
        4 => x -% 1,
        5 => 0xFFFF,
        else => 0,
    } else switch (f) {
        0, 6, 7 => x,
        2 => y,
        3 => 0 -% x,
        5 => y +% 1,
        14 => 1,
        15 => y -% 1,
        else => 0,
    }) & 0xFFFF;
    const dest_e: u32 = (w1 >> 22) & 0xF;
    const dest_s: u32 = (h >> 21) & 0xF;
    const dest_s2: u32 = (w1 >> 18) & 0xF;
    const src: u32 = if (dest_s == 0 and dest_s2 == 0) 0 else switch ((w1 >> 15) & 7) {
        0, 7 => 0,
        2 => eop,
        5 => if ((w2 >> 13) & 3 == 1) state.readX(state.readA((w2 >> 8) & 0x1F)) orelse 0 else state.xd_pre,
        else => return RunError.UnknownForm,
    };
    const st_val: u32 = state.s[((w3 & 7) << 1) | (w2 >> 31)] & 0xFFFF;
    const dest_e2: u32 = (w2 >> 2) & 0xF;
    const y2: u32 = if ((w2 >> 17) & 1 == 0 and !state.x18_t) 0 else y;
    if ((w2 >> 17) & 1 == 0) state.x18_t = !state.x18_t;
    if ((w2 >> 7) & 1 == 1 and (w2 >> 16) & 1 == 1) {
        state.putY(gpa, x, st_val) catch return RunError.OutOfMemory;
    }
    // 351, 352, 956: A<2*w1[3:0] + head[31]> <- #head[20:5] when w2[30] = 1, else
    // AGU3[w3[24:20]](A<w3[19:15]>, R<w3[14:11]>), plus the second e slot's source on the
    // T phase where that slot reads 0.  Index 0 unmeasured.
    const dest_a: u32 = 2 * (w1 & 0xF) + (h >> 31);
    const a_val: u32 = if ((w2 >> 30) & 1 == 1) (h >> 5) & 0xFFFF else (x18RSlot(state, w3) +% (y -% y2)) & 0xFFFF;
    if (dest_e != 0) state.e[dest_e] = eop;
    if (dest_s != 0) state.s[dest_s] = src;
    if (dest_s2 != 0) state.s[dest_s2] = src;
    if (dest_e2 != 0) state.e[dest_e2] = (y2 -% 1) & 0xFFFF;
    if (dest_a != 0) state.setA(dest_a, a_val);
}

/// Class 100 (fact 172, 196-198, 204), slots latched then written:
/// e slot e<w2[11:8]> <- e<w2[7:4]> -1 (w2[20] = 1) or +1; Y store
/// (w2[22:21] = 11) of s<w2[3:0]> at Y:[e<w3[28:25]>]; R slot
/// R<{w3[2:0], w2[31]}> <- AGU10[w1[10:7]](e<w3[28:25]>, R<w2[26:23]>) with
/// w2[20] = 1 (the other table is unmeasured); multiply s<w3[16:13]> <- mode
/// w1[13:11] = 4, round(s<w3[20:17]> * s<w3[24:21]> / 2^23); shift
/// s<w1[27:24]> <- s<w2[19:16]> by w1[23:20] (head[27] = 1: right,
/// rounding); X slot s<head[24:21]> <- Y:[e<w3[28:25]>][7:0] << 8 when
/// w2[22:21] = 01 and w3[12:10] = 011.
fn execX18C4(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const xe_val: u32 = state.e[(w3 >> 25) & 0xF];
    const ysel: u32 = (w2 >> 21) & 3;
    const st_val: u32 = state.s[w2 & 0xF] & 0xFFFF;
    const dest_e: u32 = (w2 >> 8) & 0xF;
    const src_e_val: u32 = state.e[(w2 >> 4) & 0xF];
    const e_val: u32 = if ((w2 >> 20) & 1 == 1) (src_e_val -% 1) & 0xFFFF else (src_e_val +% 1) & 0xFFFF;
    const dest_r: u32 = ((w3 & 7) << 1) | (w2 >> 31);
    const r_val: u32 = if (dest_r == 0) 0 else blk: {
        if ((w2 >> 20) & 1 == 0) return RunError.UnknownForm;
        break :blk try agu10Eval((w1 >> 7) & 0xF, xe_val, state.r[(w2 >> 23) & 0xF]);
    };
    const dest_m: u32 = (w3 >> 13) & 0xF;
    const m_val: u32 = if (dest_m == 0) 0 else blk: {
        if (((w1 >> 11) & 7) != 4) return RunError.UnknownForm;
        const prod: i64 = sx16(state.s[(w3 >> 17) & 0xF]) * sx16(state.s[(w3 >> 21) & 0xF]);
        break :blk @truncate(@as(u64, @bitCast(roundShr(prod, 23))) & 0xFFFF);
    };
    const dest_sh: u32 = (w1 >> 24) & 0xF;
    const sh_val: u32 = if (dest_sh == 0) 0 else blk: {
        const src: u32 = state.s[(w2 >> 16) & 0xF];
        const n: u5 = @intCast((w1 >> 20) & 0xF);
        if ((h >> 27) & 1 == 1) {
            break :blk @truncate(@as(u64, @bitCast(roundShr(sx24(src), n))) & 0xFFFF);
        }
        break :blk (src << n) & 0xFFFF;
    };
    const dest_x: u32 = (h >> 21) & 0xF;
    const x_val: u32 = if (dest_x == 0) 0 else blk: {
        if (ysel != 1 or ((w3 >> 10) & 7) != 3) return RunError.UnknownForm;
        break :blk ((state.getY(xe_val) orelse 0) & 0xFF) << 8;
    };
    if (ysel == 3) state.putY(gpa, xe_val, st_val) catch return RunError.OutOfMemory;
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_r != 0) state.r[dest_r] = r_val;
    if (dest_m != 0) state.s[dest_m] = m_val;
    if (dest_sh != 0) state.s[dest_sh] = sh_val;
    if (dest_x != 0) state.s[dest_x] = x_val;
}

fn execX18Br(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 4) return RunError.UnknownForm;
    const w1 = bundle[1];
    const w2 = bundle[2];
    const pred_idx: u32 = (w2 >> 28) & 0xF;
    // sext({w2[0], w1[31:18]}) in words (syllables) from the branch bundle
    // (fact 178: 00200000 = +8, FFE00000 with w2[0] = 1 = -8).
    const off15: u32 = ((w2 & 1) << 14) | ((w1 >> 18) & 0x3FFF);
    const sx: i32 = if (off15 & 0x4000 != 0)
        @as(i32, @bitCast(off15 | 0xFFFF8000))
    else
        @as(i32, @intCast(off15));
    if (pred_idx != 0 and state.p[pred_idx] == 1) {
        state.pending_jmp_offset = sx;
    }
}

fn execX18Imm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 4) return RunError.UnknownForm;
    const head = bundle[0];
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    if (dest_s != 0) state.s[dest_s] = imm;
}

/// ytst (fact 99, 625): p<S1[14:11]> <- !Y:[e<S1[24:21]>][0]; head classes 0/2/4/6;
/// with S1[8] and S1[3] both set, X:[A<{S1[2:0], head[31:30]}>] <- sx24 s<S1[7:4]>.  The head
/// also writes s<h[24:21]> <- e<S1[24:21]> and A<h[28:25]> <- h[20:5] (635).
fn execYtst(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const s1 = bundle[1];
    const h = bundle[0];
    if ((h >> 29) & 1 == 1) return RunError.UnknownForm;
    const dest_a: u32 = (h >> 25) & 0xF;
    const stores = (s1 >> 8) & 1 == 1 and (s1 >> 3) & 1 == 1;
    const ai: u32 = ((s1 & 7) << 2) | (h >> 30);
    // The store's A against the head's A write on one register: unmeasured.
    if (stores and dest_a != 0 and ai == dest_a) return RunError.UnknownForm;
    if (stores) state.putX(gpa, state.readA(ai), state.s[(s1 >> 4) & 0xF] & M24) catch return RunError.OutOfMemory;
    const dest_s: u32 = (h >> 21) & 0xF;
    if (dest_s != 0) state.s[dest_s] = state.e[(s1 >> 21) & 0xF];
    // A0 skipped as in ldi2 (INFERRED).
    if (dest_a != 0) state.setA(dest_a, (h >> 5) & 0xFFFF);
    const p_dest: u32 = (s1 >> 11) & 0xF;
    const src_e: u32 = (s1 >> 21) & 0xF;
    const addr: u32 = state.e[src_e];
    const yv: u32 = state.getY(addr) orelse 0;
    const v: u8 = if ((yv & 1) == 0) 1 else 0;
    if (p_dest != 0) state.p[p_dest] = v;
}

/// xst (fact 106): S[3] = S[8] = 1 stores X:[A<4*S[2:0] + head[31:30]>] <- s<S[7:4]> (24
/// bits); s<head[24:21]> <- by S[28:27]: 01 yd, 10 #head[20:5], 11 0 (00 OPEN).  852: like
/// ytst, p<S[14:11]> <- !(Y:[e<S[24:21]>] & 1), measured below Y 0x8000 (above OPEN).
fn execXst(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const s_val: u32 = switch ((s1 >> 27) & 3) {
        0 => if (dest_s != 0) return RunError.UnknownForm else 0,
        1 => state.yd,
        2 => (head >> 5) & 0xFFFF,
        else => 0,
    };
    const addr_e: u32 = state.e[(s1 >> 21) & 0xF];
    const p_dest: u32 = (s1 >> 11) & 0xF;
    if (p_dest != 0 and addr_e & 0x8000 != 0) return RunError.UnknownForm;
    if ((s1 >> 8) & 1 == 1 and (s1 >> 3) & 1 == 1) {
        const a_idx: u32 = (4 * (s1 & 7) + (head >> 30)) & 0x1F;
        try state.putX(gpa, state.readA(a_idx), state.s[(s1 >> 4) & 0xF] & M24);
    }
    if (dest_s != 0) state.s[dest_s] = s_val;
    if (p_dest != 0) state.p[p_dest] = @intFromBool((state.getY(addr_e) orelse 0) & 1 == 0);
}

fn execXld10(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    // Every measured row sets S1[18]; clearing it wedges (559).
    if ((bundle[1] >> 18) & 1 == 0) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const a_half: u32 = (head >> 30) & 0x3;
    const dest_s2: u32 = (head >> 21) & 0xF;
    const imm16: u32 = (head >> 5) & 0xFFFF;
    const dest_s_x: u32 = (s1 >> 7) & 0xF;
    const a_low: u32 = s1 & 0x7;
    const a_idx: u32 = (4 * a_low + a_half) & 0x1F;
    const addr: u32 = state.readA(a_idx);
    const v: u32 = state.readX(addr) orelse 0;
    if (dest_s_x != 0) state.s[dest_s_x] = v;
    if (dest_s2 != 0) state.s[dest_s2] = imm16;
    // 930: e<S[6:3]> <- head[20:5], as the [7] = 0 pair's (835); 130's "S[6:3] inert" saw no e.
    if ((s1 >> 3) & 0xF != 0) {
        state.e[(s1 >> 3) & 0xF] = imm16;
        return;
    }
    // 1347: with S[6:3] = 0 the immediate goes to A<h[29:25]> instead, after the load, as the
    // pair's (mk65, 1305): 08029550 / 08029570 60248x81 load through A4, then A4 <- 0x14AA /
    // 0x14AB (each next load read the next cell on silicon).
    const a_dest: u32 = (head >> 25) & 0x1F;
    if (a_dest != 0) state.setA(a_dest, imm16);
}

fn execEalu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const s1 = bundle[1];
    const dest_e: u32 = (s1 >> 3) & 0xF;
    const src_s: u32 = (s1 >> 18) & 0xF;
    const op_bit: u32 = (s1 >> 11) & 1;
    const op: u32 = (s1 >> 12) & 0x7;
    const a_val: u32 = state.s[src_s] & M24;
    const neg_a: u32 = (0 -% a_val) & M24;
    // 766: w[11] = 0, op 4 is a + b with b = 0 (w[28:22], w[2:0] inert).  132 (table 119's
    // w[11] = 0 row): op 5 = a, op 7 = -a; head[9] = 1 turns op 5 into -a.  Table-only rows
    // (op 6, w[11] = 1 ops 4/6/7, head[9] elsewhere) stay refused until measured in ealu.
    // head[9] is inert at op 4 (767), -a at op 5 (132), OPEN at the other ops.
    const h9 = (bundle[0] >> 9) & 1 == 1;
    const sel: u32 = op_bit << 3 | op;
    if (h9 and sel != 4 and sel != 5) return RunError.UnknownForm;
    const v: u32 = if (h9 and sel == 5) neg_a else switch (sel) {
        4, 5 => a_val,
        7 => neg_a,
        8 | 5 => (a_val +% 1) & M24,
        else => return RunError.UnknownForm,
    };
    if (dest_e != 0) state.e[dest_e] = v;
    // 767, 875: s<w[10:7]> <- #sx16(head[26:11]), an index (875: 9 writes s9; 767's one-hot rows
    // and 487's 1001 only read s1 / s2 / s4 / s8).  w[24:22] = 001 as measured; flipping any of
    // them stopped it (875).
    const side: u32 = (s1 >> 7) & 0xF;
    if (side != 0 and (s1 >> 22) & 7 == 1) state.s[side] = sx16To24((bundle[0] >> 11) & 0xFFFF);
}

fn execYld10(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    // S[6:3] names an s write whose source is OPEN (fact 542, revising 123's clears).
    if ((s1 >> 3) & 0xF != 0) return RunError.UnknownForm;
    const dest_s: u32 = (head >> 21) & 0xF;
    const src_e: u32 = (s1 >> 25) & 0xF;
    const addr: u32 = state.e[src_e];
    const v = (state.getY(addr) orelse 0) & 0xFFFF;
    if (dest_s != 0) state.s[dest_s] = v;
    // 844, 845: e<2*S[2:0] + head[31]> <- #head[20:5] beside the load (137's index rule;
    // e8 <- 0xFD83 seen).  Measured landing in e5 and e8.
    const dest_e: u32 = ((s1 & 7) << 1) | (head >> 31);
    if (dest_e != 0) state.e[dest_e] = (head >> 5) & 0xFFFF;
    state.yd = v; // 571
}

/// What a pair writes to its e and R (1836, kits 625, 626): #head[20:5] with S[15] = 1; else Y:[e<S[28:25]>] with
/// S[19:16] = 6 (1021), and 0 with 4.  The 0 was measured with h[29:25] = 0; other codes are unmeasured.
fn pairValue(state: *State, head: u32, s1: u32) RunError!u32 {
    if ((s1 >> 15) & 1 == 1) return (head >> 5) & 0xFFFF;
    const code: u32 = (s1 >> 16) & 0xF;
    if (code == 6) return (state.getY(state.e[(s1 >> 25) & 0xF]) orelse 0) & 0xFFFF;
    const writes = (s1 >> 11) & 0xF != 0 or (s1 >> 3) & 0xF != 0;
    if (code == 5 or (writes and (code != 4 or (head >> 25) & 0x1F != 0))) return RunError.UnknownForm;
    return 0;
}

/// 0x10 with a class-011 second, S[7] = 0 and S[18] = 1: e<S[6:3]> and R<S[14:11]> <- pairValue, s<h[24:21]> <-
/// #head[20:5] beside them, and 876's X load.  S[18] = 0 is another form, which leaves the straight line
/// (1836, kit 626): refused.
fn execPair(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    if ((s1 >> 18) & 1 == 0) return RunError.UnknownForm;
    const rd: u32 = (s1 >> 11) & 0xF;
    const imm_or_y = try pairValue(state, head, s1);
    if (rd != 0) state.r[rd] = imm_or_y;
    // 1023: with S[19:16] = 6, s<h[24:21]> <- #h[20:5] (s1 <- 1 measured; 828's word s10 <- 0).
    // Its sign extension is unmeasured.
    if ((s1 >> 16) & 0xF == 6) {
        const sd6: u32 = (head >> 21) & 0xF;
        if (sd6 != 0) state.s[sd6] = (head >> 5) & 0xFFFF;
    }
    // 876: with S[21:20] = 10 and S[18], s<S[10:7]> <- X:[A<4*S[2:0] + head[31:30]>] (24 bits),
    // xld10's load; flipping S[20] or S[21] stopped it.
    const ld_dest: u32 = (s1 >> 7) & 0xF;
    if (ld_dest != 0 and (s1 >> 20) & 3 == 2 and (s1 >> 18) & 1 == 1) {
        const a_idx: u32 = (4 * (s1 & 7) + (head >> 30)) & 0x1F;
        state.s[ld_dest] = (state.readX(state.readA(a_idx)) orelse 0) & M24;
        // 900: head[25] = 1 steps that A down by one after the load (A1 0x1496 ->
        // 0x1495); head[25] = 0 leaves it.
        if ((head >> 25) & 1 == 1) state.setA(a_idx, (state.a[a_idx] -% 1) & 0xFFFF);
    }
    const imm: u32 = (head >> 5) & 0xFFFF;
    // e<S[6:3]> (fact 835: S[6:3] = 5 and 13 land in e5 and e13).  With S[6:3] = 0 the
    // immediate goes to A<h[29:25]> instead (mk65's three words into A1; 1305: d7233dd0
    // 61648002, A11 <- 0x19EE with e0 left 0).
    const e_dest: u32 = (s1 >> 3) & 0xF;
    if (e_dest != 0) {
        state.e[e_dest] = imm_or_y;
        // 1367 (mk146): s<h[24:21]> <- # beside it (00600010 / 00600a10 6044d030: s3 = e6 = 0 / 0x50),
        // as 1342's A-destination sibling.
        const sd_e: u32 = (head >> 21) & 0xF;
        if (sd_e != 0) state.s[sd_e] = imm;
        return;
    }
    // 1307: beside that A load, s<h[24:21]> <- X:[A<h[29:25]>] read through the old A (1303's
    // order): 4a203a70 61648001 loads s1 <- X:[A5], d66050b0 61648002 s3 <- X:[A11].
    // S[19:16] = 6 keeps 1023's immediate there instead.
    // h[29:25] = 0 (A0) is unmeasured, and 00800050 62466800 leaves A0 at 0: neither runs
    // there.
    const a_idx: u32 = (head >> 25) & 0x1F;
    if (a_idx == 0) return;
    const sd: u32 = (head >> 21) & 0xF;
    // 1342 (mk111): with the second 60449000 the s write takes # too (s1 <- 0x50 beside A16 <- 0x50,
    // not X:[old A16]).  Only that second.
    if (sd != 0 and s1 == 0x60449000) {
        state.s[sd] = imm;
    } else if (sd != 0 and (s1 >> 16) & 0xF != 6) state.s[sd] = (state.readX(state.readA(a_idx)) orelse 0) & M24;
    state.setA(a_idx, imm);
}

/// IMM10_SECONDS of class 001 (fact 74 pass 100); the class-011 ones decode elsewhere.
const LDI2_IMM10_SECONDS = [_]u32{ 0x20040000, 0x20400000, 0x20440000, 0x22463000 };

fn execLdi2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const sw = bundle[1];
    // 634: h[31:30] = 00 and a second with S[20:19] = 11, S[18:0] = 0, or one of the class-001
    // IMM10_SECONDS (74 pass 100: no extra write).  Other seconds wedge or are OPEN.  Whether
    // the A load runs with an IMM10 second is unmeasured: A<h[29:25]> != 0 refused there.
    if (head >> 30 != 0) return RunError.UnknownForm;
    // 1247: S[15] = 1 beside the store second (S[16] = 0) stores and runs on; S[16:15] = 11
    // stores, then stops the run with completion like a halt (two shadow bundles assumed, as
    // the halt's); S[16:15] = 10 wedges (refused below).
    const low: u32 = sw & 0x1FFFFF;
    const store = low == 0x180000 or low == 0x188000 or low == 0x198000;
    if (low == 0x198000) state.end_pending = true;
    if (!store) {
        // 914, 966: a class-001 second with S[28:15] = 0 and S[14] = 1 branches to q +
        // 4 * sext14(S[13:0]) after two delay slots; measured backward only (-0x5E4, -2), so a
        // forward offset is refused.  S[14] = 0 fell through with S[13:0] = 4, the one word
        // measured.  p<S[18:15]> other than p0 is unmeasured.
        if (std.mem.indexOfScalar(u32, &LDI2_IMM10_SECONDS, sw) == null) {
            if (sw & 0x1FFF_8000 != 0) return RunError.UnknownForm;
            if ((sw >> 14) & 1 == 1) {
                if ((sw >> 13) & 1 == 0) return RunError.UnknownForm;
                state.pending_jmp_offset = (@as(i32, @bitCast(sw << 18)) >> 18) * 4;
            } else if (sw != 0x20000004) return RunError.UnknownForm;
        } else if ((head >> 25) & 0x1F != 0) return RunError.UnknownForm;
    }
    const imm: u32 = (head >> 5) & 0xFFFF;
    // Y:[e<S[28:25]>] <- s<S[24:21]>, s read before the head's write (fact 89, 634).
    if (store) {
        const v: u32 = state.s[(sw >> 21) & 0xF] & 0xFFFF;
        state.putY(gpa, state.e[(sw >> 25) & 0xF], v) catch return RunError.OutOfMemory;
    }
    // s<h[24:21]> <- sx16 #, and A<h[29:25]> <- # (634).  A0 is skipped: INFERRED, A0 reads 0
    // elsewhere and a write there is unmeasured.
    const dest_s: u32 = (head >> 21) & 0xF;
    const dest_a: u32 = (head >> 25) & 0x1F;
    if (dest_s != 0) state.s[dest_s] = sx16To24(imm);
    if (dest_a != 0) state.setA(dest_a, imm);
}

fn execAgu10r(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];

    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    const y_base: u32 = (head >> 27) & 0x3;
    const dest_r: u32 = (s1 >> 21) & 0xF;
    const x_idx: u32 = (s1 >> 25) & 0xF;
    const fn_op: u32 = (s1 >> 1) & 0xF;

    if (dest_s != 0) state.s[dest_s] = imm;

    const x_val: u32 = if (x_idx == 0) 0 else state.e[x_idx];
    // 1559 (kit 411, mk382): y is R<h[28:25]> (a4000010 aa46000c R2, e8600110 af46000c R4, 12600210 b4f6000c
    // R9; R<4 * h[28:27]> read R8 for 12600210 b4f6000c).
    _ = y_base;
    const y_idx: u32 = (head >> 25) & 0xF;
    // 1734 (kits 411, 586, 593) merges 1272, 1320, 1530, 1559 and 1731.  The sum goes to e<S[0], h[31:29]>
    // (a4000010 aa46000c: e5; a0000010 b626d2c9: e13) and to R<S[24:21]> when S[20] = 1 (12600210 b4f6000c);
    // with S[20] = 0 that R takes #h[20:5]. Beside it e<S[16:13]> <- e<S[8:5]> - 1 and p<S[12:9]> <- (the
    // result > 0, s16).
    const y_val: u32 = if (y_idx == 0) 0 else state.r[y_idx];
    const count_from: u32 = (s1 >> 5) & 0xF;
    const count: u32 = (state.e[count_from] -% 1) & 0xFFFF;
    const dest_e: u32 = (s1 & 1) << 3 | head >> 29;
    const posts = dest_e != 0 or (fn_op == 0 and x_idx == 0);
    if (dest_r != 0 or dest_e != 0) {
        const v = try agu10Eval(fn_op, x_val, y_val);
        if (dest_e != 0) state.e[dest_e] = v & 0xFFFF;
        if (dest_r != 0) state.r[dest_r] = if (posts and (s1 >> 20) & 1 == 0) imm else v;
    }
    if (count_from == 0) return;
    const count_to: u32 = (s1 >> 13) & 0xF;
    const count_p: u32 = (s1 >> 9) & 0xF;
    if (count_to != 0) state.e[count_to] = count;
    if (count_p != 0) state.p[count_p] = @intFromBool(sx16(count) > 0);
}

fn execAlu11(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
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
        state.s[alu_dest] = if (keep) b_val else alu05Eval(op, sx24(a_val), sx24(b_val));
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

/// 4-syllable VLIW.  Today only the (000, 000, 111) triple is modelled
/// (x19.ld); more sub-forms land as more silicon gates arrive.
fn execX19(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 4) return RunError.UnknownForm;
    const w1_class: u32 = (bundle[1] >> 29) & 0x7;
    const w2_class: u32 = (bundle[2] >> 29) & 0x7;
    const w3_class: u32 = (bundle[3] >> 29) & 0x7;
    // 1802 (kits 601, 609): d8954899 5f9c0001 .., 1047's of the scaled pass: X:[A7] <- s10 (as 1753's,
    // INFERRED), s10 <- (s6 - s9) / 4, A7 += 1 and the jump back on p3.
    if (wordsEq(bundle, &.{ 0xD8954899, 0x5F9C0001, 0x80CE0001, 0xC0038001 })) {
        state.putX(gpa, state.readA(7), state.s[10] & M24) catch return RunError.OutOfMemory;
        state.s[10] = quarter1802(sx24(state.s[6]) - sx24(state.s[9]));
        state.setA(7, (state.a[7] +% 1) & 0xFFFF);
        if (state.p[3] != 0) state.pending_jmp_offset = -0x19;
        return;
    }
    // 1047, 1086: x19 9884b9f9 3f9c0002 80d40001 c0050001: s9 <- s6 - s7,
    // A10 <- A10 + 1, and on p3 = 1 a jump to q - 0x19 (1046's e5 count sets p3) after
    // two delay bundles.  Whether the writes also run when taken is unmeasured (run either way).
    if (bundle[0] == 0x9884B9F9 and bundle[1] == 0x3F9C0002 and bundle[2] == 0x80D40001 and bundle[3] == 0xC0050001) {
        // 1753 (INFERRED): X:[A10] <- s9, 000001e2 20002000 ..'s difference.
        state.putX(gpa, state.readA(10), state.s[9] & M24) catch return RunError.OutOfMemory;
        state.s[9] = sub1613(state.s[6], state.s[7]);
        state.setA(10, (state.a[10] +% 1) & 0xFFFF);
        if (state.p[3] != 0) state.pending_jmp_offset = -0x19;
        return;
    }
    // 1037: x19 80000019 28cc020e 000d0000 fa000001 with p1 = 0 runs e13 <- e13 - 1 and R13 <- the new e13.
    // 1484 (mk326, mk327): with p1 = 1 (p1 alone of p1..p15) it jumps to q + w1[31:18] (+0xA33, 1245's
    // field), 1037's "stop" being that jump out of the kit.  1545 (ck23, ck24): the writes run when taken too
    // (80000019 28cc020e .. on the route: e13 0x30 -> 0x2F and R13 0xE0 -> 0x2F at 00028a38 66a40000 ..,
    // nothing else between writes them).  Only that word is admitted.
    if (bundle[0] == 0x80000019 and bundle[1] == 0x28CC020E and bundle[2] == 0x000D0000 and bundle[3] == 0xFA000001) {
        if (state.p[1] != 0) state.pending_jmp_offset = @intCast(bundle[1] >> 18);
        state.e[13] = (state.e[13] -% 1) & 0xFFFF;
        state.r[13] = state.e[13];
        return;
    }
    // 1027: x19 00000019 00100129 00000400 e4000403 loads s1 <- Y:[e2] (16 bits)
    // and steps e2 + 1 after.  Its p effects and a hang after the dump are unattributed; a
    // sibling differs in S1[31:20] (0xFFF) and S2[1:0] (3) and does the same (1028).  Only
    // those two words are admitted.
    if (bundle[0] == 0x00000019 and bundle[1] & 0x000FFFFF == 0x00000129 and (bundle[1] >> 20 == 0x001 or bundle[1] >> 20 == 0xFFF) and bundle[2] & 0xFFFFFFFC == 0x00000400 and (bundle[2] & 3 == 0 or bundle[2] & 3 == 3) and bundle[3] == 0xE4000403) {
        state.s[1] = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        state.e[2] = (state.e[2] +% 1) & 0xFFFF;
        return;
    }
    // 1245: x19 00000019 5ad00000 04040000 a2000037 stores s6's low 16 bits at Y:[e1]
    // whatever p14 holds, and on p14 jumps to q + w1[31:18] (+0x16B4, relative: bundle at q 0xA4,
    // 0xE4, 0x1A5) whatever s, e, A, R hold.  Delay slots as every jump's (fact 94).  Which fields
    // name s6, e1 and p14 is unsplit: only that word.
    if (bundle[0] == 0x00000019 and bundle[1] == 0x5AD00000 and bundle[2] == 0x04040000 and bundle[3] == 0xA2000037) {
        state.putY(gpa, state.e[1], state.s[6] & 0xFFFF) catch return RunError.OutOfMemory;
        if (state.p[14] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0x3FFF);
        return;
    }
    if (w1_class == 0 and w2_class == 0 and w3_class == 7) {
        return execX19Ld(gpa, state, bundle);
    }
    // w2 classes 001 and 101 too (556): w2[29] is the s<w2[30:27]> dest's bit.
    if (w1_class == 0 and (w2_class == 0 or w2_class == 1 or w2_class == 4 or w2_class == 5) and w3_class == 2) {
        return execX19Aagu(gpa, state, bundle);
    }
    // w1 class 101 is inert on the A AGU (fact 271 / own-x19aagu5).
    if (w1_class == 5 and w2_class == 0 and w3_class == 2) {
        return execX19Aagu(gpa, state, bundle);
    }
    // w2 class 100 is inert on the imm form (fact 272 / own-x19imm4).
    if (w1_class == 0 and w2_class == 4 and w3_class == 1) {
        return execX19Imm(gpa, state, bundle);
    }
    // w2[31] = 1 makes R<w3[10:7]> <- AGUA(A<w3[19:15]>) (fact 278).
    if (w1_class == 0 and w2_class == 4 and w3_class == 0) {
        return execX19RAgua(gpa, state, bundle);
    }
    // x19mac: w1 class 000/001 plain, 010/011/101 with the head ALU (fact 312, 384-386, 807).
    // w2 class 100 runs it as 001 (521, 7 of 7); with w3 class 101 it is OPEN and falls
    // through to the refusal below.  The two rows that wedged silicon (w2 = 0x80C80000) are
    // refused already: one by the open X store (w2[23:22] = 11), one by its w1 class 111.
    // 551: w2 classes 000 and 101 run it too.
    if ((w2_class == 0 or w2_class == 1 or w2_class == 4 or w2_class == 5) and w3_class == 6 and (w1_class <= 3 or w1_class == 5)) {
        return execX19Mac(gpa, state, bundle);
    }
    if (w1_class == 0 and w2_class == 0 and w3_class == 1) {
        return execX19Imm(gpa, state, bundle);
    }
    // w2[30] is inert (640): w2 class 010 is the same form.
    if (w1_class == 0 and (w2_class == 0 or w2_class == 2) and w3_class == 0) {
        return execX19Agu(gpa, state, bundle);
    }
    // Any w2 class (555): w2[30:29] are the s<w2[30:27]> dest's high bits.
    if (w1_class == 0 and w3_class == 4) {
        return execX19Alu(gpa, state, bundle);
    }
    if (w1_class == 2 and w2_class == 0 and w3_class == 0) {
        return execX19E(gpa, state, bundle);
    }
    if (w1_class == 0 and w2_class == 4 and w3_class == 3) {
        const src_sel: u32 = (bundle[1] >> 15) & 0x7;
        if (src_sel == 5) return execX19Xrd(gpa, state, bundle);
        if (src_sel == 1) return execX19A43(gpa, state, bundle);
    }
    // w2[9] = w2[1] = 1 with w3 class 3: Y store, any w1 class
    // (fact 257 / own-x19a3st).
    if (w2_class == 0 and w3_class == 3 and (bundle[2] & 0x202) == 0x202) {
        return execX19A3St(gpa, state, bundle);
    }
    if (w1_class == 0 and w2_class == 0 and w3_class == 3) {
        return execX19A3(gpa, state, bundle);
    }
    // x19k: w1[31:29] is the X-store source's high bits, not a selector (fact 235, 534).
    // w2[30:29] are inert there too (551): w2 classes 000-011.
    // 1246: w1 class 000 is x19k too beside a w2 class 001 or 011 (00025199 10b40000
    // 2be40000 11a06c01: e11 <- #h[20:5], R8 <- e8, p5 <- R13 != 0, as the class-1 rows);
    // classes 000 / 010 there are x19agu.
    if (w2_class < 4 and w3_class == 0 and (w1_class == 1 or w1_class == 3 or w1_class == 4 or w1_class == 5 or w1_class == 7 or (w1_class == 0 and (w2_class == 1 or w2_class == 3)))) {
        return execX19K00(gpa, state, bundle);
    }
    // 1025: x19 20000019 49e803a9 00000000 e4000001 does e2 <- e2 - R4, 16-bit wrap; R2 and the other e are
    // untouched.  Which fields name e2 and R4 is unsplit: only that word is admitted. 1823 (ck177, ck178, kit
    // 620): with p5 set, a short-window packet, it also jumps to 0000000f a0204010 past 0005da93 284cc500 and
    // 4140024a, the routine that scales the band edges by each group's length.
    if (bundle.len == 4 and bundle[0] == 0x20000019 and bundle[1] == 0x49E803A9 and bundle[2] == 0 and bundle[3] == 0xE4000001) {
        state.e[2] = (state.e[2] -% state.r[4]) & 0xFFFF;
        if (state.p[5] != 0) state.pending_jmp_offset = 0x1908 - 0x68E;
        return;
    }
    if (bundle[0] == 0x00000419 and bundle[1] & 0xF00FFFFF == 0x50004000 and bundle[2] & 0xFFFFF0FF == 0x81008001 and bundle[3] == 0x81E78000) {
        return execX19Getb(state, bundle);
    }
    return RunError.UnknownForm;
}

/// 1014, 1015: x19 00000419 5kn04000 81008701 81E78000 reads the next w1[23:20] + 1
/// stream bits, MSB first, into s<w1[27:24]> (the element tag, 4 bits into s3); w2[11:8] is
/// inert, w1[15:12] = 2 wedged.  Only that word shape is admitted.  With the stream off it writes
/// 0 and reads nothing (as getb, 783).
fn execX19Getb(state: *State, bundle: []const u32) RunError!void {
    const dest: u32 = (bundle[1] >> 24) & 0xF;
    const count: usize = ((bundle[1] >> 20) & 0xF) + 1;
    const v = streamBits(state, count) orelse return;
    if (dest != 0) state.s[dest] = v;
}

/// The next `count` stream bits, MSB first, right-aligned (783); 0 with the stream off, and
/// null with too few bits queued (784: the read waits, stream_starved set).
fn streamBits(state: *State, count: usize) ?u32 {
    if (!state.stream_on) return 0;
    if (state.stream_bit + count > state.stream.items.len * 8) {
        state.stream_starved = true;
        return null;
    }
    var v: u32 = 0;
    for (0..count) |_| {
        const b = state.stream_bit;
        const byte = state.stream.items[b >> 3];
        v = (v << 1) | ((byte >> @intCast(7 - (b & 7))) & 1);
        state.stream_bit += 1;
    }
    return v;
}

/// 1829 (kits 590, 623): op 0x22 moves the stream.  m 0 # 1 skips s<a> bits, up to 16 (100, 1000 and
/// every negative count move nothing); m 0 # 2 and m 1 # 2 skip s<a> bytes, and a negative count
/// waits; m 7 # 1, and # 13 with any b, go back to the byte's first bit.  m 6 # 0 is s<dest> <- the bits taken so far,
/// skipped bytes left out.  True when `head` is one of them.
fn streamMove(state: *State, head: u32) bool {
    const n = state.s[(head >> 11) & 0xF] & M24;
    const dest = (head >> 15) & 0xF;
    switch (head & 0x7FFF87FF) {
        0x40080445 => if (n <= 16) {
            state.stream_bit += n;
        },
        0x40100445, 0x40900445 => if (n >> 23 == 1) {
            state.stream_starved = true;
        } else {
            state.stream_bit += 8 * n;
            state.stream_skipped += 8 * n;
        },
        0x43880445 => state.stream_bit &= ~@as(usize, 7),
        else => {
            if (head & 0x43FFFFFF == 0x43E80445) {
                state.stream_bit &= ~@as(usize, 7);
                return true;
            }
            if (head & 0x7FF87FFF != 0x43000445 or dest == 0) return false;
            state.s[dest] = @intCast((state.stream_bit -| state.stream_skipped) & M24);
        },
    }
    return true;
}

/// 1727, 1828 (kit 622): the variable-length decode.  The table is in X at `table`, two 12-bit
/// entries a word, counted from the first word's high half (even: high, odd: low); entry 0 is the
/// root.  An entry with its low two bits clear is a leaf, the symbol above them; else those bits are
/// how many stream bits to take next and entry[11:2] + the code they spell is the next entry.  A table
/// that never reaches a leaf wedges the stream (kits 580, 585): it waits here.
fn streamVlc(state: *State, table: u32) ?u32 {
    const start = state.stream_bit;
    var entry: u32 = (state.getX(table & 0xFFFF) orelse 0) >> 12 & 0xFFF;
    var steps: u32 = 0;
    while (entry & 3 != 0 and steps < 24) : (steps += 1) {
        const v = streamBits(state, entry & 3) orelse break;
        const at = (entry >> 2) + v;
        const word = state.getX((table +% (at >> 1)) & 0xFFFF) orelse 0;
        entry = (if (at & 1 == 0) word >> 12 else word) & 0xFFF;
    } else if (entry & 3 == 0) return entry >> 2;
    state.stream_bit = start;
    state.stream_starved = true;
    return null;
}

/// x19k (fact 235-240, 534): every slot reads before any writes, and all fire together.
///   s<head[24:21]> <- mux w1[14:12]: 0 and 7 zero, 6 #head[20:5], 1/2 (w2[25] ? AGU10 :
///     AGU10B)[w1[27:24]](x, y), AGU10B's fn 2 reading e<w2[7:4]> (874);
///     with w1[17:15] = 5 / 7 instead s<w1[11:8]> <- a - b / |b| (16-bit), a = s<w1[7:4]>,
///     b = s<w3[6:3]>, and no head write.
///   R<w3[10:7]> <- (w2[25] ? AGU10 : AGU10B)[w1[27:24]](x, y).
///   X:[A<w2[21:17]>] <- s<w1[31:28]> when w2[23:22] = 11 (239); w1 class 000 is x19agu, so
///     the source is never s0.
///   Y:[e<w3[28:25]>] <- s<w2[3:0]> when w2[26] = w2[16] = 1 (677); with w1[18] = 0 the engine
///     wedges after the bundle, so that form is refused.
///   e<w1[23:20]> <- #head[20:5] (859).  p<w2[30:27]> <- cond w3[23:20] of y (862, 864-867).
/// x = e<w3[28:25]>, y = R<w3[14:11]>.  Muxes 3-5 are OPEN.
fn execX19K00(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const fn_op: u32 = (w1 >> 24) & 0xF;
    const x: u32 = state.e[(w3 >> 25) & 0xF];
    const y: u32 = state.r[(w3 >> 11) & 0xF];
    const store_val: u32 = state.s[(w1 >> 28) & 0xF] & M24;
    const y_store = (w2 >> 26) & 1 == 1 and (w2 >> 16) & 1 == 1;
    if (y_store and (w1 >> 18) & 1 == 0) return RunError.UnknownForm;
    const y_val: u32 = state.s[w2 & 0xF] & 0xFFFF;
    const kalu: bool = switch ((w1 >> 15) & 7) {
        5, 7 => true,
        else => false,
    };
    const mux: u32 = (w1 >> 12) & 7;
    const s_val: u32 = switch (mux) {
        0, 7 => 0,
        6 => (head >> 5) & 0xFFFF,
        1, 2 => if (kalu) x19KAlu(state, w1, w3) else try x19KAgu(state, fn_op, x, y, w2),
        else => return RunError.UnknownForm,
    };
    const r_val: u32 = if ((w2 >> 25) & 1 == 1) try agu10Eval(fn_op, x, y) else agu10bEval(fn_op, x, y);
    // 862, 864, 865, 867: p<w2[30:27]> <- cond w3[23:20] of y (16-bit signed), read before the
    // R write; conds 2, 3 and 4 test y + 1, y - 1 and -y > 0 with 16-bit wrap.
    const pd: u32 = (w2 >> 27) & 0xF;
    const p_on = pd != 0;
    // 887: with the e slot live, cond 0 tests the e result instead (sx16 > 0), y unused;
    // other conds there are unmeasured.
    const dest_e2: u32 = (w2 >> 8) & 0xF;
    const e2_val: u32 = if ((w2 >> 25) & 1 == 0) 0 else (state.e[(w2 >> 4) & 0xF] -% 1) & 0xFFFF;
    if (dest_e2 != 0 and p_on and (w3 >> 20) & 0xF != 0) return RunError.UnknownForm;
    const p_val: u8 = @intFromBool(if (dest_e2 != 0) sx16(e2_val) > 0 else rCond((w3 >> 20) & 0xF, y));
    // 886: e<w2[11:8]> <- e<w2[7:4]> - 1 (16-bit) under w2[25] = 1 (AGU10), 0 under w2[25] = 0;
    // measured with fn w1[27:24] = 0 only.
    if (dest_e2 != 0 and fn_op != 0) return RunError.UnknownForm;
    // 885: A<{w1[2:0], head[31]}> <- #head[20:5] while w1[3] = 0, 872's slot.
    const dest_a: u32 = ((w1 & 7) << 1) | (head >> 31);
    if (kalu and (mux == 1 or mux == 2)) state.s[(w1 >> 8) & 0xF] = s_val else state.s[(head >> 21) & 0xF] = s_val;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    if (dest_r != 0) state.r[dest_r] = r_val;
    const x_on = (w2 >> 22) & 3 == 3;
    const x_ptr: u32 = state.readA((w2 >> 17) & 0x1F);
    if (x_on) state.putX(gpa, x_ptr, store_val) catch return RunError.OutOfMemory;
    if (y_store) state.putY(gpa, x, y_val) catch return RunError.OutOfMemory;
    // 859: e<w1[23:20]> <- #head[20:5], as b16's (855), written after the slots read e.
    const dest_e: u32 = (w1 >> 20) & 0xF;
    if (dest_e != 0) state.e[dest_e] = (head >> 5) & 0xFFFF;
    if (dest_e2 != 0) state.e[dest_e2] = e2_val;
    // 994: a word with X store on, e dest live and w2[25] = 0 loads A1 <- A10 + 1, the store pointer
    // + 1 with A10 kept, not the immediate; 885's word (X store on, no e dest, w2[25] = 1) took
    // the immediate.  Which of those two fields decides is unmeasured.
    const a_ptr = x_on and dest_e != 0 and (w2 >> 25) & 1 == 0;
    if ((w1 >> 3) & 1 == 0 and dest_a != 0) state.setA(dest_a, if (a_ptr) (x_ptr + 1) & M24 else (head >> 5) & 0xFFFF);
    if (p_on) state.p[pd] = p_val;
}

/// The R condition table (862, 864, 865, 867; x17 rsub too, 878): 16-bit signed tests of y,
/// conds 2 / 3 / 4 on y + 1, y - 1 and -y with 16-bit wrap.
fn rCond(cond: u32, y: u32) bool {
    const ys = sx16(y);
    return switch (cond & 0xF) {
        0 => true,
        1, 5 => false,
        2 => sx16((y +% 1) & 0xFFFF) > 0,
        3 => sx16((y -% 1) & 0xFFFF) > 0,
        4 => sx16((0 -% y) & 0xFFFF) > 0,
        6 => ys > 0,
        7, 13 => ys >= 0,
        8 => ys <= 0,
        9, 12 => ys < 0,
        10, 14 => ys != 0,
        else => ys == 0, // 11, 15
    };
}

/// x19k's s-slot AGU (871, 874): AGU10 with w2[25] = 1 (own-x19kmux2), else AGU10B, as the R
/// slot; under AGU10B fn 2 reads e<w2[7:4]> (874: fns 0, 1, 3, 6 matched AGU10B with x = y = 0).
fn x19KAgu(state: *const State, fn_op: u32, x: u32, y: u32, w2: u32) RunError!u32 {
    if ((w2 >> 25) & 1 == 1) return agu10Eval(fn_op, x, y);
    if (fn_op == 2) return state.e[(w2 >> 4) & 0xF];
    return agu10bEval(fn_op, x, y);
}

/// x19k's w1[17:15] ALU (own-x19kalu m = 5: a - b; own-x19kabs m = 7: |b| over 16 bits).
fn x19KAlu(state: *const State, w1: u32, w3: u32) u32 {
    const b: u32 = state.s[(w3 >> 3) & 0xF] & M24;
    if ((w1 >> 15) & 7 == 7) return @intCast(@abs(sx16(b)) & M24);
    return ((state.s[(w1 >> 4) & 0xF] & M24) -% b) & M24;
}

/// Y:[e<w3[28:25]>] <- s<{w2[0], w1[31:29]}>.
/// Also runs the s slot: s<head[24:21]> <- by 529's mux w1[17:15]: 0 zero, 2 AGU3[w3[24:20]](x =
/// A<w3[19:15]>) (612, measured with w1[31:29] = 0 and 7; 1-6 INFERRED); other muxes refused.
/// The store reads s before that write.  w1[31:29] = 7: e<w1[6:3]> <- #head[20:5] (148), and
/// A<w1[26:22]> (x99 only) refuses with a dest; other values: R<w1[14:11]> <- AGU10[w1[10:7]](
/// e<w3[28:25]>, R<w1[21:18]>) (144, 149).
fn execX19A3St(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const src_s: u32 = ((bundle[2] & 1) << 3) | ((bundle[1] >> 29) & 0x7);
    const addr_e: u32 = (bundle[3] >> 25) & 0xF;
    const v: u32 = state.s[src_s] & 0xFFFF;
    const w3 = bundle[3];
    const dest_s: u32 = (bundle[0] >> 21) & 0xF;
    const w1 = bundle[1];
    const c7 = w1 >> 29 == 7;
    if (c7 and (w1 >> 22) & 0x1F != 0) return RunError.UnknownForm;
    const e_dest: u32 = if (c7) (w1 >> 3) & 0xF else 0;
    const r_dest: u32 = if (c7) 0 else (w1 >> 11) & 0xF;
    const r_val: u32 = if (r_dest == 0) 0 else try agu10Eval((w1 >> 7) & 0xF, state.e[addr_e], state.r[(w1 >> 18) & 0xF]);
    const s_val: u32 = if (dest_s == 0) 0 else switch ((w1 >> 15) & 7) {
        0 => 0,
        2 => agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), 0, 2 * (w3 & 0x7FFF)),
        else => return RunError.UnknownForm,
    };
    state.putY(gpa, state.e[addr_e], v) catch return RunError.OutOfMemory;
    if (dest_s != 0) state.s[dest_s] = s_val;
    if (e_dest != 0) state.e[e_dest] = (bundle[0] >> 5) & 0xFFFF;
    if (r_dest != 0) state.r[r_dest] = r_val;
}

/// x19a3, classes (0,0,3) (fact 149, 529): with x = A<w3[19:15]>, y = R<w1[21:18]>, i =
/// 2*w3[14:0], A<head[29:25]> <- AGU3[w3[24:20]] and s<head[24:21]> <- mux w1[17:15]: 1/2 the
/// AGU3 value, 0 and 7 zero, 5 D = X:[A<{w1[2:0], head[31:30]}>] read before the A write (1765:
/// all 24 bits, kit 588),
/// 4 (D << 7)[15:0] (611; 4 and 7 from the x99 sweep), 3 and 6 OPEN.  R<w1[14:11]> <-
/// AGU10[w1[10:7]](e<w3[28:25]>, y).  All read before any writes.
fn execX19A3(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w3 = bundle[3];
    // Every measured row sets w1[27]; clearing it wedges (559).
    if ((w1 >> 27) & 1 == 0) return RunError.UnknownForm;
    const y: u32 = state.r[(w1 >> 18) & 0xF];
    const agu = agu3Eval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), y, 2 * (w3 & 0x7FFF));
    const d: u32 = (state.readX(state.readA(((w1 & 7) << 2) | (head >> 30))) orelse 0) & M24;
    const s_val: u32 = switch ((w1 >> 15) & 7) {
        1, 2 => agu,
        0, 7 => 0,
        5 => d,
        4 => shl7(d),
        else => return RunError.UnknownForm,
    };
    const r_val = try agu10Eval((w1 >> 7) & 0xF, state.e[(w3 >> 25) & 0xF], y);
    // w2[13:9] = 01101 also stores X:[A<{w1[2:0], head[31:30]}>] <- sx24 s<w2[8:5]>, the A
    // read before the A write (613); other w2[13:9] values store nothing seen.
    const w2 = bundle[2];
    const x_addr: u32 = state.readA(((w1 & 7) << 2) | (head >> 30));
    const x_st: ?u32 = if ((w2 >> 9) & 0x1F == 0b01101) state.s[(w2 >> 5) & 0xF] & M24 else null;
    const dest_a: u32 = (head >> 25) & 0x1F;
    if (dest_a != 0) state.setA(dest_a, agu);
    state.s[(head >> 21) & 0xF] = s_val;
    if (x_st) |v| state.putX(gpa, x_addr, v) catch return RunError.OutOfMemory;
    const dest_r: u32 = (w1 >> 11) & 0xF;
    if (dest_r != 0) state.r[dest_r] = r_val;
}

fn execX19A43(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const dest_s: u32 = (head >> 21) & 0xF;
    const agu3_fn: u32 = (w3 >> 20) & 0x1F;
    const i_base: u32 = w3 & 0x7FFF;
    const w2_hi: u32 = (w2 >> 31) & 1;
    const v: u32 = switch (agu3_fn) {
        25 => ((i_base << 1) | w2_hi) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    if (dest_s != 0) state.s[dest_s] = v;
}

fn execX19Xrd(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    // The read index is A<{w1[2:0], head[31:30]}> (fact 651, which revises 154); w3[19:15]
    // feeds the A write below, not the read. A0 and A31 are not plain address registers (649): refused.
    const src_a: u32 = ((w1 & 7) << 2) | (head >> 30);
    if (src_a == 0 or src_a == 31) return RunError.UnknownForm;
    // The bundle also writes A<head[29:25]> <- AGU3[w3[24:20]](x = A<w3[19:15]>, i = 2 *
    // w3[14:0] | w2[31]) after the read (fact 654: fns 0, 5 and 21 measured, the rest refused).
    const dest_a: u32 = (head >> 25) & 0x1F;
    const w3 = bundle[3];
    const fn3: u32 = (w3 >> 20) & 0x1F;
    if (dest_a != 0 and !(fn3 == 0 or fn3 == 5 or fn3 == 21)) return RunError.UnknownForm;
    if (dest_a == 31) return RunError.UnknownForm;
    const v: u32 = state.readX(state.readA(src_a)) orelse 0;
    if (dest_s != 0) state.s[dest_s] = v;
    if (dest_a != 0) state.setA(dest_a, agu3Eval(fn3, state.a[(w3 >> 15) & 0x1F], 0, (2 * (w3 & 0x7FFF)) | (bundle[2] >> 31)));
}

/// (w << 7)[15:0], the load muxes' scaled source (fact 116, 221, 532, 533).
fn shl7(w: u32) u32 {
    return (w << 7) & 0xFFFF;
}

/// x >> n rounded half up (half up on negatives too), the multiplier's and the shifters'
/// rounding (fact 147, 165); n = 0 is x.
pub fn roundShr(x: i64, n: u6) i64 {
    if (n == 0) return x;
    return (x + (@as(i64, 1) << (n - 1))) >> n;
}

/// 0x19 ALU op 23 (fact 147): b >= 0 gives sat24(a << b); b < 0 gives the rounded
/// a >> -b, (a + 2^(-b-1)) >> -b, half up on negatives.  MEASURED: own-x19alu and the
/// own-x19shr-* / own-x19shl-* gates (PROBES.md); counts past +-23 shift fully out (515).
pub fn shift23(a: i64, b: i64) i64 {
    if (b >= 0) {
        const s: u6 = @intCast(@min(b, 40));
        return std.math.clamp(a << s, -0x800000, 0x7FFFFF);
    }
    return roundShr(a, @intCast(@min(-b, 40)));
}

fn execX19Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    // head[9:5] = 23 (shift op), a = s<w2[21:18]>, b = s<w1[19:16]>
    // dest = s<w1[27:24]>.  Mode 0xB: the 32-op table (147, 699).
    const code: u32 = (head >> 5) & 0x1F;
    const dest_s: u32 = (w1 >> 24) & 0xF;
    const a_s: u32 = (w2 >> 18) & 0xF;
    const b_s: u32 = (w1 >> 16) & 0xF;
    const a_val: i64 = sx24(state.s[a_s]);
    const b_val: i64 = sx24(state.s[b_s]);
    // w1[14:11] is the mode (fact 454): 0xB the table below (147), 8 ops on a + b, 0xA
    // ops on a, 9 writes nothing; w1[2:0] != 0 beside 8/9/0xA is OPEN.
    const mode: u32 = (w1 >> 11) & 0xF;
    const xw = try x19AluX(state, w2, dest_s);
    // Mode 0xB's 32 ops, 24 bits wide (147, 699).
    const r: ?i64 = if (mode == 0xB) switch (code) {
        23 => shift23(a_val, b_val),
        0, 1, 2, 8, 9, 14, 15, 22, 24, 25, 27, 30 => 0,
        3, 4, 28, 29 => a_val + 1,
        5, 16, 17, 18, 19, 20, 21, 26 => a_val,
        6, 7, 10, 11, 12, 13 => b_val,
        31 => a_val + 2,
        else => return RunError.UnknownForm,
    } else blk: {
        // w1[2:0] != 0 beside 8/9/0xA is OPEN for the ALU result; with no ALU destination the
        // X writes still land (533, own-x19alx's second bundle).
        if (w1 & 7 != 0 and dest_s != 0) return RunError.UnknownForm;
        if (w1 & 7 != 0 and mode == 8) try x19AluE(state, bundle);
        break :blk switch (mode) {
            8 => x19ModeOp(code, a_val, b_val, false),
            // 857: op 31 here is a | b (b = s<w1[19:16]>), not a.
            0xA => if (code == 31) a_val | b_val else x19ModeOp(code, a_val, 0, true),
            9 => null,
            // 883: mode 0xE op 2 writes 0 (s9 <- 0); 1226 the rest of the table.
            0xE => try x19ModeE(code, a_val, b_val, (w1 >> 20) & 0xF),
            else => return RunError.UnknownForm,
        };
    };
    state.s[(w2 >> 4) & 0xF] = xw.x;
    state.s[(w2 >> 27) & 0xF] = xw.muxed;
    // 646: the ALU write is conditional on p1 through w1[23:20]: 0, 1, 3 write while p1 = 0;
    // 2, 5, 7 while p1 = 1; 6 and 9 always.  4, 8 and 10-15 did not write in the one context
    // measured, so they are refused until a program needs them.
    // 857: in mode 0xA (w3[23:20] = 0) conds 0 and 6 write whatever p1 holds, beside 858's
    // Y bit test into p<w2[17:14]>; other conds there are unmeasured.
    if (mode == 0xA and (bundle[3] >> 20) & 0xF == 0) {
        const cond: u32 = (w1 >> 20) & 0xF;
        if (dest_s != 0 and cond != 0 and cond != 6) return RunError.UnknownForm;
        (try x19AluYBit(state, bundle)).write(state);
        if (r) |x| if (dest_s != 0) {
            state.s[dest_s] = @truncate(@as(u64, @bitCast(x)) & M24);
        };
        return;
    }
    // 1229: in mode 0xE w1[23:20] is the shift amount; the write ignores p1.
    const writes = if (r == null or dest_s == 0 or mode == 0xE) true else blk: {
        const p1 = state.p[1] == 1;
        break :blk switch ((w1 >> 20) & 0xF) {
            0, 1, 3 => !p1,
            2, 5, 7 => p1,
            6, 9 => true,
            else => return RunError.UnknownForm,
        };
    };
    if (writes) if (r) |x| {
        state.s[dest_s] = @truncate(@as(u64, @bitCast(x)) & M24);
    };
    // 647: with w3[23:20] = 0xE the bundle sets p<w2[17:14]> <- 1, whatever the result; p15
    // too (1222, op 23 under presets 0 and 1), and also when the p1 condition holds the ALU
    // write back (a longer program: cond 7 at p1 = 0 left s5, set p10).  Other w3[23:20] values
    // leave p alone (OPEN).
    const pk = (w2 >> 14) & 0xF;
    if ((bundle[3] >> 20) & 0xF == 0xE) state.p[pk] = 1;
}

/// x19alu's e slot (fact 851), mode 8 with w1[2:0] != 0: e<2*w1[2:0] + head[31]> <-
/// op w1[10:7] of #head[26:11] (852, measured with imm 5): 1000 / 1010 the immediate, 1011
/// its negation, 001x 1, 010x 0xFFFF, the rest 0.  Beside it 858's Y bit test into
/// p<w2[17:14]>, blind to the value and op (852).
fn x19AluE(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const imm: u32 = (h >> 11) & 0xFFFF;
    const val: u32 = switch ((w1 >> 7) & 0xF) {
        0b1000, 0b1010 => imm,
        0b1011 => (0x10000 - imm) & 0xFFFF,
        0b0010, 0b0011 => 1,
        0b0100, 0b0101 => 0xFFFF,
        else => 0,
    };
    const dest_e: u32 = ((w1 & 7) << 1) | (h >> 31);
    const ybit = try x19AluYBit(state, bundle);
    if (dest_e != 0) state.e[dest_e] = val;
    ybit.write(state);
}

/// x19alu's p write (858; 851 and 857 saw it clear with e = 0, Y:0 odd on the unit):
/// p<w2[17:14]> <- !(Y:[e<w3[28:25]>] & 1), as ytst / xst (852); w2[0] = 1 skips it.  e
/// with bit 15 set is unmeasured (852): refused.  Read before the bundle's writes.
const PWrite = struct {
    pd: u32,
    v: u8,
    fn write(self: PWrite, state: *State) void {
        if (self.pd != 0) state.p[self.pd] = self.v;
    }
};

fn x19AluYBit(state: *State, bundle: []const u32) RunError!PWrite {
    const w2 = bundle[2];
    const pd: u32 = (w2 >> 14) & 0xF;
    if (pd == 0 or w2 & 1 == 1) return .{ .pd = 0, .v = 0 };
    const addr: u32 = state.e[(bundle[3] >> 25) & 0xF];
    if (addr & 0x8000 != 0) return RunError.UnknownForm;
    return .{ .pd = pd, .v = @intFromBool((state.getY(addr) orelse 0) & 1 == 0) };
}

/// x19alu's two X writes (fact 533), both from X = X:[A<w2[26:22]>]: s<w2[7:4]> <- X and
/// s<w2[30:27]> <- mux w2[3:1]: 5 X, 4 X[15:0] << 7 (884), 1 the stale yd, 0 zero (others OPEN).
/// Two writes to one s are refused.
fn x19AluX(state: *State, w2: u32, alu_dest: u32) RunError!struct { x: u32, muxed: u32 } {
    const d1: u32 = (w2 >> 4) & 0xF;
    const d2: u32 = (w2 >> 27) & 0xF;
    if ((d1 != 0 and (d1 == d2 or d1 == alu_dest)) or (d2 != 0 and d2 == alu_dest)) return RunError.UnknownForm;
    const x: u32 = if (d1 == 0 and d2 == 0) 0 else state.readX(state.readA((w2 >> 22) & 0x1F)) orelse 0;
    const muxed: u32 = switch ((w2 >> 1) & 7) {
        0 => 0,
        1 => state.yd,
        // 884: X[15:0] << 7 kept over 24 bits (0x8978AE gives 0x3C5700), not shl7's 16.
        4 => (x & 0xFFFF) << 7,
        5 => x,
        else => return RunError.UnknownForm,
    };
    return .{ .x = x, .muxed = muxed };
}

/// x19alu mode 0xE (1226), a = s<w2[21:18]>, b = s<w1[19:16]>, 24 bits; k = w1[23:20] is the
/// shift amount and select constant of ops 8, 12-14, 16-21, 26, 30 (1229; 1226 had k = 6).
/// Ops 22, 23, 31 are OPEN, refused.  Shifts by b go left for b < 0; magnitudes past 23 and
/// rotations outside -23..23 are refused, except that b >= 24 empties the logical shifts
/// (b = 0xA23 measured).
fn x19ModeE(code: u32, a: i64, b: i64, k: u32) RunError!i64 {
    const ua: i64 = a & M24;
    const kk: u6 = @intCast(k);
    const half: i64 = if (k == 0) 0 else @as(i64, 1) << @intCast(k - 1);
    const sel: i64 = if (a < 0) b else a;
    const lo: i64 = -(@as(i64, 1) << 23);
    const hi: i64 = (@as(i64, 1) << 23) - 1;
    return switch (code) {
        8 => if (a < 0) @as(i64, k) else a,
        12 => @max(lo, @min(hi, sel << kk)),
        13 => (sel + half) >> kk,
        14 => blk: {
            const v: i64 = if (a < 0) @as(i64, k) else a;
            break :blk if (b >= 24) 0 else if (b >= 0) v >> @intCast(b) else if (b > -24) v << @intCast(-b) else RunError.UnknownForm;
        },
        16, 18 => a << kk,
        17 => @max(lo, @min(hi, a << kk)),
        19 => a >> kk,
        20 => (a + half) >> kk,
        21, 26 => ua >> kk,
        30 => (ua + half) >> kk,
        0, 1, 2, 27 => 0,
        3 => -a,
        4, 28 => @max(-(@as(i64, 1) << 23), @min((@as(i64, 1) << 23) - 1, -a)),
        5, 7, 9, 11 => a,
        6, 10 => if (a < 0) b else a,
        15, 25 => if (b >= 24) 0 else if (b >= 0) ua >> @intCast(b) else if (code == 25) 0 else if (b > -24) (ua << @intCast(-b)) & M24 else RunError.UnknownForm,
        24 => if (b > -24 and b < 24) blk: {
            const rot: u5 = @intCast(@mod(b, 24));
            break :blk if (rot == 0) ua else ((ua << rot) | (ua >> @intCast(24 - @as(u6, rot)))) & M24;
        } else RunError.UnknownForm,
        29 => if (a >= 0) -a else -(@as(i64, 1) << 23),
        else => RunError.UnknownForm,
    };
}

/// The x19alu ops in modes 8 and 0xA (fact 454, one operand pair): mode 0xA is mode 8
/// with b = 0, except that the ops mode 8 leaves unwritten give a. Null is no write. Rows that
/// pass a through may be shifts by an amount that was 0 in the measured pair (OPEN).
fn x19ModeOp(code: u32, a: i64, b: i64, on_a: bool) ?i64 {
    return switch (code) {
        0...5, 11...15 => a + b,
        9, 10, 28 => a,
        6, 7, 8, 26, 27 => 0,
        16, 17 => b - a,
        20, 21 => -(a + b) - 2,
        else => if (on_a) a else null, // 18, 19, 22-25, 29-31
    };
}

fn execX19E(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    // e<w1[23:20]> <- head[20:5]; s<head[24:21]> <- source picked by w1[14:12].
    const e_imm: u32 = (head >> 5) & 0xFFFF;
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const dest_s: u32 = (head >> 21) & 0xF;
    const mux: u32 = (w1 >> 12) & 0x7;
    if (dest_e != 0) state.e[dest_e] = e_imm;
    const v: u32 = switch (mux) {
        2 => blk: {
            const e_src: u32 = (w2 >> 4) & 0xF;
            break :blk state.e[e_src];
        },
        else => return RunError.UnknownForm,
    };
    if (dest_s != 0) state.s[dest_s] = v;
}

fn execX19Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w1 = bundle[1];
    const w3 = bundle[3];
    const fn_op: u32 = (w1 >> 24) & 0xF;
    const dest_e: u32 = (w1 >> 20) & 0xF;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    const x_e: u32 = (w3 >> 25) & 0xF;
    const y_r: u32 = (w3 >> 11) & 0xF;
    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    // The AGU10 value feeds e, R and s mux 1; mux 2 (636) has its own function table, so a
    // bundle using only mux 2 does not need AGU10[fn] to be known.
    const needs_v = dest_e != 0 or dest_r != 0 or (bundle[1] >> 12) & 7 == 1;
    const v = if (needs_v) try agu10Eval(fn_op, x_val, y_val) else 0;
    // w2[24] = 1: the e destination takes #head[20:5] (fact 270).
    const e_val: u32 = if ((bundle[2] >> 24) & 1 == 1) (bundle[0] >> 5) & 0xFFFF else v;
    const s_val = try x19AguS(state, bundle, v);
    if (dest_e != 0) state.e[dest_e] = e_val;
    if (dest_r != 0) state.r[dest_r] = v;
    state.s[(bundle[0] >> 21) & 0xF] = s_val;
    // 1346: x19k's A slot (885) runs here too: A<{w1[2:0], head[31]}> <- #head[20:5] while
    // w1[3] = 0, after the reads (80c00019 02142005 01000010 00000004 cleared A11, 1340's word
    // loaded A11 <- 0x1A1A).
    const a_idx: u32 = ((w1 & 7) << 1) | (bundle[0] >> 31);
    if ((w1 >> 3) & 1 == 0 and a_idx != 0) state.setA(a_idx, (bundle[0] >> 5) & 0xFFFF);
}

/// x19agu's s<head[24:21]> source, mux w1[14:12] (fact 532): 0 zero, 1 the AGU value, 4
/// (X << 7)[15:0], 5 X, with X = X:[A<w2[21:17]>], or the stale yd latch when w3[1] = 0.  The
/// other muxes are OPEN.
fn x19AguS(state: *State, bundle: []const u32, agu: u32) RunError!u32 {
    const mux: u32 = (bundle[1] >> 12) & 7;
    if (mux == 0 or mux == 6) return 0; // 6: 640
    if (mux == 1) return agu;
    if (mux == 2) {
        // 636: (w2[25] ? AGU10 : AGU10Q)[w1[27:24]](x = e<w3[28:25]>, y = R<w3[14:11]>,
        // q = e<w2[7:4]>); index 0 reads 0.  w2[24] inert here.
        const fn_op: u32 = (bundle[1] >> 24) & 0xF;
        const xi: u32 = (bundle[3] >> 25) & 0xF;
        const yi: u32 = (bundle[3] >> 11) & 0xF;
        const qi: u32 = (bundle[2] >> 4) & 0xF;
        const x: u32 = if (xi == 0) 0 else state.e[xi];
        const y: u32 = if (yi == 0) 0 else state.r[yi];
        if ((bundle[2] >> 25) & 1 == 1) return agu10Eval(fn_op, x, y);
        return agu10qEval(fn_op, x, y, if (qi == 0) 0 else state.e[qi]);
    }
    if (mux == 3) {
        // 637: Y:[e<w3[28:25]>][7:0] << 8, only with w2[26] = 1, w2[16] = 0, w3[1] = 0.
        if ((bundle[2] >> 26) & 1 != 1 or (bundle[2] >> 16) & 1 != 0 or (bundle[3] >> 1) & 1 != 0) return RunError.UnknownForm;
        return ((state.getY(state.e[(bundle[3] >> 25) & 0xF]) orelse 0) & 0xFF) << 8;
    }
    if (mux != 4 and mux != 5) return RunError.UnknownForm;
    const x: u32 = if ((bundle[3] >> 1) & 1 == 0) state.yd else state.readX(state.readA((bundle[2] >> 17) & 0x1F)) orelse 0;
    return if (mux == 4) shl7(x) else x;
}

fn execX19Imm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];

    const head_31_29: u32 = (head >> 29) & 0x7;
    const w1_0: u32 = w1 & 0x1;
    const dest_e: u32 = ((w1_0 << 3) | head_31_29) & 0xF;
    const x_src: u32 = (w3 >> 25) & 0xF;
    const y_src: u32 = (head >> 25) & 0xF;
    const fn_op: u32 = (w1 >> 1) & 0xF;
    const imm: u32 = (w2 >> 15) & 0xFFFF;

    // fn 0 (x, fact 272) and fn 10 (y + i) are the measured cases.
    const v: u32 = switch (fn_op) {
        0 => state.e[x_src] & 0xFFFF,
        10 => ((if (y_src == 0) 0 else state.r[y_src]) +% imm) & 0xFFFF,
        // 1031: fn 11 is y - i (R5 - 4 measured; e3 does not enter).
        11 => ((if (y_src == 0) 0 else state.r[y_src]) -% imm) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    // 891: R<w1[16:13]> <- Y:[e<w3[28:25]>] with w2[3] = 1, w2[4] = w2[14] = 0 (flips killed
    // it; w3[29] is the class bit); s<head[24:21]> takes v as e does.  s<w1[23:20]> (X:0 seen)
    // is OPEN.
    if ((w1 >> 20) & 0xF != 0) return RunError.UnknownForm;
    const dest_r: u32 = (w1 >> 13) & 0xF;
    const r_on = dest_r != 0 and (w2 >> 3) & 1 == 1 and (w2 >> 4) & 1 == 0 and (w2 >> 14) & 1 == 0;
    const r_val: u32 = if (r_on) (state.getY(state.e[x_src]) orelse 0) & 0xFFFF else 0;
    // 1532 (ck17, census t1): with w2[3] = 1 and no R dest the Y word takes v's place: a0000019 00040600
    // 80002028 27e08000 (fn 0) writes e5 <- Y:[e3] (route 0xE0, stale in the census), not e3.  INFERRED from
    // that word.
    const y_to_e = dest_r == 0 and (w2 >> 3) & 1 == 1 and (w2 >> 4) & 1 == 0 and (w2 >> 14) & 1 == 0;
    const ev: u32 = if (y_to_e) (state.getY(state.e[x_src]) orelse 0) & 0xFFFF else v;
    const dest_s: u32 = (head >> 21) & 0xF;
    if (dest_e != 0) state.e[dest_e] = ev;
    if (dest_s != 0) state.s[dest_s] = ev;
    if (r_on) state.r[dest_r] = r_val;
    // 1035, 1036: 6a000019 00070816 00022008 27d38000 clears p4 (R5 at 4 / 5 / 3 / 0 / 0x8004, Y set or not,
    // p4 preset either way); 1532: a0000019 00040600 ..'s word sets p3 (both seed sets).  Read as p<w1[12:9]>
    // <- w2[5] on the w2[3] = 1 words: INFERRED from those two.
    const p_dest: u32 = (w1 >> 9) & 0xF;
    if ((w2 >> 3) & 1 == 1 and p_dest != 0) state.p[p_dest] = @intCast((w2 >> 5) & 1);
}

fn execX19RAgua(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const w3 = bundle[3];
    const dest_r: u32 = (w3 >> 7) & 0xF;
    const x_val: u32 = state.readA((w3 >> 15) & 0x1F);
    // Only fn 0 with w3[14:0] = 0 is measured: x + 1 (w2[31] is the class
    // bit here, not an i bit, per own-x19ragua's 0x346).
    if (((w3 >> 20) & 0x1F) != 0 or (w3 & 0x7F) != 0) return RunError.UnknownForm;
    if (dest_r != 0) state.r[dest_r] = (x_val +% 1) & 0xFFFF;
}

/// x19mac (fact 145, 312, 384-386), one bundle, every read before any write
/// (the multiply sees the old s when the head ALU writes it: measured 2026-11-06).
///   head ALU, w1 class 010/101: s<h[18:15]> <- ALU05[h[10:5]](s<h[14:11]>, s<h[29:26]>)
///   multiply, op w1[13:11] (0 -> 0, 4 -> P; others OPEN), x = s<w2[8:5]>, y = s<w2[4:1]>
///   (24-bit signed): P = low16(xy), doubled when w1[17] = 0; e<w1[6:3]> <- P (0 unless
///   w2[24]), R<w3[10:7]> <- P (0 if w2[28]); s<w2[12:9]> <- floor(xy / 2^24) (w1[17] = 1)
///   or floor(xy / 2^23 + 1/2) (w1[17] = 0, w1[15] = 1)
///   A slot: A<w2[20:17]> <- agu_xr(w3[24:20], A<w3[19:15]>, R<w3[14:11]>); dest 0 is no
///   write and A0 reads 0.  X store (w2[23:22] = 3, 312 / 384): X:[A<{w1[2:0], h[31:30]}>] <-
///   sx24 s<{w2[0], w1[31:29]}>, read before the writes.
fn execX19Mac(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    const op: u32 = (w1 >> 11) & 0x7;
    if (op != 0 and op != 4) return RunError.UnknownForm;
    // w1[16] = 1 gives d + x instead (312, OPEN): refused.
    if ((w1 >> 16) & 1 == 1) return RunError.UnknownForm;
    // X store (312, 384): w2[23:22] = 11 stores sx24 s<{w2[0], w1[31:29]}> at X:[A<{w1[2:0],
    // h[31:30]}>] as-is, both read before the bundle's writes; the store's own A step is
    // unmeasured (none seen).
    const x_on = (w2 >> 22) & 3 == 3;
    // 521: w2 = 0x80C80000 (store on, w2[31] = 1) wedged twice; w2[31] is necessary to it.
    if (x_on and w2 >> 31 == 1) return RunError.UnknownForm;
    const x_addr: u32 = state.readA(((w1 & 7) << 2) | (bundle[0] >> 30));
    const x_val: u32 = state.s[((w2 & 1) << 3) | (w1 >> 29)] & M24;
    const xs: u32 = (w2 >> 5) & 0xF;
    const ys: u32 = (w2 >> 1) & 0xF;
    const x: i64 = if (xs == 0) 0 else sx24(state.s[xs]);
    const y: i64 = if (ys == 0) 0 else sx24(state.s[ys]);
    const prod: i64 = x * y;
    const wide = (w1 >> 17) & 1 == 1;
    const p: u32 = if (op == 4) @as(u32, @truncate(@as(u64, @bitCast(if (wide) prod else 2 * prod)))) & 0xFFFF else 0;

    const hi_s: u32 = (w2 >> 9) & 0xF;
    var hi: u32 = 0;
    if (hi_s != 0) {
        if (op != 4) return RunError.UnknownForm;
        // w1[17] = 0: w1[15] = 1 rounds half up, 0 truncates (312); sat: 402.
        const h: i64 = if (wide) prod >> 24 else if ((w1 >> 15) & 1 == 1) @min(roundShr(prod, 23), 0x7FFFFF) else @min(prod >> 23, 0x7FFFFF);
        hi = @as(u32, @truncate(@as(u64, @bitCast(h)))) & M24;
    }
    const a_dest: u32 = (w2 >> 17) & 0xF;
    const a_val: u32 = aguXrEval((w3 >> 20) & 0x1F, state.readA((w3 >> 15) & 0x1F), state.r[(w3 >> 11) & 0xF]);

    const cls: u32 = w1 >> 29;
    // Classes 010, 011 and 101 run the head ALU (384, 807).
    if (cls == 2 or cls == 3 or cls == 5) try execAlu(gpa, state, bundle[0]);

    // 1561 (kit 411): w2[24] = 0 leaves e<w1[6:3]> alone (00000019 0002a068 22000062 da000200 kept e13, two
    // seed sets), where 0 was assumed.
    if ((w2 >> 24) & 1 == 1) state.e[(w1 >> 3) & 0xF] = p;
    const dest_r: u32 = (w3 >> 7) & 0xF;
    // 1561 (kit 411): with w2[28] = 1, R<w3[10:7]> <- e<w3[28:25]> + R<w3[14:11]> (005001d9 0002a038 ..: R5
    // <- e13; 00000019 0002a360 ..: R5 <- e7 + R5), the "0" seen before being e0 + R0.
    const r_sum: u32 = (state.e[(w3 >> 25) & 0xF] +% state.r[(w3 >> 11) & 0xF]) & 0xFFFF;
    if (dest_r != 0) state.r[dest_r] = if ((w2 >> 28) & 1 == 1) r_sum else p;
    if (hi_s != 0) state.s[hi_s] = hi;
    if (a_dest != 0) state.setA(a_dest, a_val);
    if (x_on) state.putX(gpa, x_addr, x_val) catch return RunError.OutOfMemory;
}

/// x19aagu (fact 144, 152, 335, 341, 342), every slot reading before any writes:
///   T = agu_xr[w3[24:20]](x = A<w3[19:15]>, r = R<h[30:27]>), i = 2*w3[14:0] | w2[31];
///   A<w1[7:3]> <- T + i when w1[25] (fn 21: only A0, discarded);
///   A<w1[20:16]> <- T (fn 21: x - i), or s<w2[21:18]> with w1[15];
///   e<{w1[2:0], h[31]}> <- s<w2[21:18]>;
///   X:[A<w2[26:22]>] <- sx24 s<w1[24:21]> when w1[8] and w1[10];
///   R<w1[14:11]> <- (w2[13] ? AGU10 : table B)[w1[31:28]](x = e<w3[28:25]>, y = R<h[30:27]>,
///     i = h[26:11]);
///   e<w2[3:0]> <- w2[13] = 0: table B, + i on fn 12-15; w2[13] = 1: e<w2[7:4]> - 1 on fn < 12,
///     else E1[fn - 12] (measured with w2[7:4] = 0 only);
///   s<w2[30:27]> <- Y:[e<w3[28:25]>][7:0] << 8 when w2[12:11] = 2 (the other muxes OPEN).
/// w1[26] = 0 wedges.
fn execX19Aagu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];
    if ((w1 >> 26) & 1 == 0) return RunError.UnknownForm;
    const fn_a: u32 = (w3 >> 20) & 0x1F;
    const x: u32 = state.readA((w3 >> 15) & 0x1F);
    const ry: u32 = state.r[(h >> 27) & 0xF];
    const i: u32 = ((w3 & 0x7FFF) << 1) | (w2 >> 31);
    const t: u32 = aguXrEval(fn_a, x, ry);
    const s_src: u32 = state.s[(w2 >> 18) & 0xF];

    const main_dest: u32 = if ((w1 >> 25) & 1 == 1) (w1 >> 3) & 0x1F else 0;
    if (fn_a == 21 and main_dest != 0) return RunError.UnknownForm;
    const main_val: u32 = (t +% i) & 0xFFFF;
    const copy_dest: u32 = (w1 >> 16) & 0x1F;
    const copy_val: u32 = if ((w1 >> 15) & 1 == 1) s_src else if (fn_a == 21) (x -% i) & 0xFFFF else t;
    const e2_dest: u32 = ((w1 & 7) << 1) | (h >> 31);

    const st_on = (w1 >> 8) & 1 == 1 and (w1 >> 10) & 1 == 1;
    if (!st_on and ((w1 >> 8) & 1 == 1 or (w1 >> 10) & 1 == 1)) return RunError.UnknownForm;
    const st_addr: u32 = state.readA((w2 >> 22) & 0x1F);
    const st_val: u32 = sx16To24(state.s[(w1 >> 21) & 0xF]);

    const fn_r: u32 = w1 >> 28;
    const ex: u32 = state.e[(w3 >> 25) & 0xF];
    const ri: u32 = (h >> 11) & 0xFFFF;
    const use10 = (w2 >> 13) & 1 == 1;
    const r_dest: u32 = (w1 >> 11) & 0xF;
    const r_val: u32 = if (r_dest == 0) 0 else if (use10) try agu10IEval(fn_r, ex, ry, ri) else x19aaguB(fn_r, ex, ry, ri);
    const e1_dest: u32 = w2 & 0xF;
    const e1_val: u32 = if (e1_dest == 0) 0 else if (use10) blk: {
        if (fn_r < 12) break :blk (state.e[(w2 >> 4) & 0xF] -% 1) & 0xFFFF;
        if ((w2 >> 4) & 0xF != 0) return RunError.UnknownForm;
        break :blk switch (fn_r) {
            12 => (ry +% ri) & 0xFFFF,
            13 => (ex +% ry +% ri) & 0xFFFF,
            14 => ((ry >> 1) +% ri) & 0xFFFF,
            else => ry >> 1,
        };
    } else (x19aaguB(fn_r, ex, ry, ri) +% (if (fn_r >= 12) ri else 0)) & 0xFFFF;
    if (e1_dest != 0 and e1_dest == e2_dest) return RunError.UnknownForm;

    const sd: u32 = (w2 >> 27) & 0xF;
    const yv: u32 = if (sd == 0) 0 else (state.getY(try yAddrE(state, (w3 >> 25) & 0xF)) orelse 0) & 0xFFFF;
    const sv: ?u32 = if (sd == 0) null else switch ((w2 >> 11) & 3) {
        2 => (yv & 0xFF) << 8,
        else => return RunError.UnknownForm,
    };

    if (st_on) state.putX(gpa, st_addr, st_val) catch return RunError.OutOfMemory;
    if (main_dest != 0) state.setA(main_dest, main_val);
    if (copy_dest != 0) state.setA(copy_dest, copy_val);
    if (r_dest != 0) state.r[r_dest] = r_val;
    if (e1_dest != 0) state.e[e1_dest] = e1_val;
    if (e2_dest != 0) state.e[e2_dest] = s_src & 0xFFFF;
    if (sv) |v| {
        state.s[sd] = v;
        state.yd = yv; // 571
    }
}

/// x19aagu's table B (fact 342, 343): AGU10B with i at 8, 10 and 11.
fn x19aaguB(fn_op: u32, x: u32, y: u32, i: u32) u32 {
    const v: u32 = switch (fn_op & 0xF) {
        0 => x,
        1 => y,
        2, 9 => 0,
        3 => 0 -% x,
        4, 13 => 0 -% y,
        5 => 1,
        6 => x +% y,
        7 => x -% y,
        8 => i,
        10 => y +% i,
        11 => y -% i,
        12 => y,
        14 => y +% 1,
        else => y -% 1,
    };
    return v & 0xFFFF;
}

/// AGU10 with its immediate entries (fact 109, 341): 8 i, 10 y + i, 11 y - i.
fn agu10IEval(fn_op: u32, x: u32, y: u32, i: u32) RunError!u32 {
    return switch (fn_op & 0xF) {
        8 => i & 0xFFFF,
        10 => (y +% i) & 0xFFFF,
        11 => (y -% i) & 0xFFFF,
        else => agu10Eval(fn_op, x, y),
    };
}

fn execX19Ld(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const w1 = bundle[1];
    const w2 = bundle[2];
    const w3 = bundle[3];

    const dest_s: u32 = (w2 >> 10) & 0xF;
    const dest_e_half: u32 = w1 & 0x7;
    const head31: u32 = (head >> 31) & 0x1;
    const dest_e: u32 = (2 * dest_e_half + head31) & 0xF;
    const y_src_e: u32 = (w3 >> 25) & 0xF;
    const fn_op: u32 = (w1 >> 7) & 0xF;

    // w1 outside its operand fields: w1[3] set, the rest clear.  w1[20] and w1[5] write an A
    // (from the last X access's index) and grow the e step on later loads (793): refused.
    if (w1 & ~@as(u32, 0x0787) != 0x8) return RunError.UnknownForm;
    // An st.wr with 0..2 bundles between it and the load stalls it on silicon (804); 3..6 are
    // unmeasured, 7 completes.
    if (state.since_st_wr < 7) return RunError.UnknownForm;

    // 1) Load from Y memory using the pre-state element register, sign-extended (705).
    const src_e_val: u32 = if (y_src_e == 0) 0 else state.e[y_src_e];
    const loaded: u32 = sx16To24((state.getY(src_e_val) orelse 0) & 0xFFFF);
    state.s[dest_s] = loaded;

    // 2) AGU update: feed the same source register as x and y, then write back.
    const new_e = try agu10Eval(fn_op, src_e_val, src_e_val);
    state.e[dest_e] = new_e;

    // No store (707: 143's Y write came from its program's own trailing st.y).
    _ = gpa;
}

/// The st pairs 1384 measured (mk159): their e0 is OPEN.
fn isSt1384(b: []const u32) bool {
    return b.len == 2 and ((b[0] == 0x20029E8F and b[1] == 0x20658001) or
        (b[0] == 0x20029EAF and b[1] == 0x20B38001) or (b[0] == 0x20029ECF and b[1] == 0x20F38001));
}

/// st (fact 21, 47, 65, 75): Y:[head[20:5]] <- the lane's V; a second
/// syllable with [16:15] = 11 is a wr, Y:[e<[20:17]>] <- reg[25:21] (16 reads 0),
/// its address read before st's own e1 <- [20:5].
fn execStY(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const addr: u32 = (head >> 5) & 0xFFFF;
    // 1384 (mk159): these pairs store Y:[e<w[20:17]>] <- s<w[24:21]> (e as it stood before the
    // bundle) and write e9 <- the head address; e1 and e2 kept, nops between them change nothing.
    // Their seconds have S[3:0] = 1 where the e1-writing st.wr has 0; whether that field picks
    // e9, and what e0 does, is OPEN.  Only those words.
    if (isSt1384(bundle)) {
        const w = bundle[1];
        const v: u32 = state.s[(w >> 21) & 0xF] & 0xFFFF;
        state.putY(gpa, try yAddrE(state, (w >> 17) & 0xF), v) catch return RunError.OutOfMemory;
        state.e[9] = addr;
        return;
    }
    // sel [22:21] (fact 21-22): before the store, 1 sets V2 and 2 sets
    // V1 and V3 to the previous store's address; 3 does nothing.
    switch ((head >> 21) & 3) {
        1 => state.v[2] = state.e[1],
        2 => {
            state.v[1] = state.e[1];
            state.v[3] = state.e[1];
        },
        else => {},
    }
    const pair = bundle.len >= 2 and stSecond(bundle[1]);
    if (pair) {
        // 765: with a class-001 store second the one store is Y:[e<w[20:17]>] <- s<w[24:21]>,
        // e as it stood before the bundle; w[25] inert, no lane or position dependence.
        // 899: class 011 is the same; [16:15] = 00 writes e1 alone, no store; 972: 10 too; 01 OPEN.
        const w = bundle[1];
        // 935: with S[3:0] = 4 and S[9] = 0, s<head[24:21]> <- e<S[8:5]> as it stood
        // before the bundle.  Other S[3:0] values give other words (OPEN, not modelled).
        // 989: S[3:0] = 2 with S[9] = 1 and S[8:5] = 0 (head[24:21] = 6) copies an R, as
        // it stood before the bundle.  1319: the R is R<head[28:25]> (four heads gave R6, R12,
        // R11, R1 into s6), not the s dest's index.
        const s_copy: ?u32 = if (w >> 29 == 1 and w & 0xF == 4 and (w >> 9) & 1 == 0)
            state.e[(w >> 5) & 0xF]
        else if (w >> 29 == 1 and w & 0x3EF == 0x202)
            state.r[(head >> 25) & 0xF]
        else
            null;
        defer if (s_copy) |v| {
            if ((head >> 21) & 0xF != 0) state.s[(head >> 21) & 0xF] = v;
        };
        switch ((w >> 15) & 3) {
            3 => {
                const v: u32 = state.s[(w >> 21) & 0xF] & 0xFFFF;
                state.putY(gpa, try yAddrE(state, (w >> 17) & 0xF), v) catch return RunError.OutOfMemory;
            },
            0, 2 => {},
            else => return RunError.UnknownForm,
        }
    } else {
        const value: u32 = state.v[state.cur_lane & 0x3];
        state.putY(gpa, addr, value) catch return RunError.OutOfMemory;
        if (bundle.len >= 2 and bundle[1] != 0) {
            const w = bundle[1];
            if (!(w >> 29 == 1 and (w >> 15) & 3 == 0)) return RunError.UnknownForm;
        }
    }
    state.e[1] = addr;
    state.e[0] = addr;
}

/// Classify an x17 bundle by its (S1 class, S2 class) field pair.
///   S2 class 101                      -> halt (no state change)
///   S1 class 011 + S2 class 111       -> imm load
///   S1 class 001 + S2 class 111       -> alu
/// Everything else is UnknownForm for now.
fn execX17(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (bundle.len < 3) return RunError.UnknownForm;
    // 1395 (mk167): 00000017 36030080 40002c06 writes e3 <- e4 + R3 (16 bits; 0x1040 + 0x3003, and 0x13AA +
    // 0) and nothing else.  Only that word.
    if (bundle[0] == 0x00000017 and bundle[1] == 0x36030080 and bundle[2] == 0x40002C06) {
        state.e[3] = (state.e[4] +% state.r[3]) & 0xFFFF;
        return;
    }
    // 1051: c0960017 100500a0 40000110, any p: A12 <- A12 + R8 and R8 <- the same sum,
    // 16 bits.  Only that word.
    if (bundle[0] == 0xC0960017 and bundle[1] == 0x100500A0 and bundle[2] == 0x40000110) {
        const v: u32 = (state.readA(12) +% state.r[8]) & 0xFFFF;
        state.setA(12, v);
        state.r[8] = v;
        return;
    }
    // 1762 (kit 588): 08406012 a0000001 and 40820017 40000000 .., the group loop of a radix-2 stage: on p2 clear (p all 0 against
    // all 1; kit 603: each p alone, only p2 falls through) a jump after two delay bundles to q +
    // sx11(w2[24:14]) (-0x3B: 01200019 0a028001 .. / 81400019 0a028001 .., 1496's field), and A<h[31:28]> += R<w2[4:1]> (A6
    // += R3 / A4 += R5) either way. 1049 / 1050 read the kit frames' jump out of the kit as a host wait.
    if (bundle[1] == 0x40000000 and (bundle[0] == 0x60830017 and bundle[2] == 0x41F14406 or
        bundle[0] == 0x40820017 and bundle[2] == 0x41F1440A))
    {
        const k: u5 = @intCast(bundle[0] >> 28);
        state.setA(k, (state.readA(k) +% state.r[(bundle[2] >> 1) & 0xF]) & 0xFFFF);
        if (state.p[2] == 0) {
            const f: u32 = (bundle[2] >> 14) & 0x7FF;
            state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
        }
        return;
    }
    // 1067: 8c000017 7802a021 c0054540, any p: s1 <- X:[A3] then A3 += 1, e5 <- e5 - 1, p2 <- (new e5 > 0,
    // signed 16 bits).  1800 (kit 609): 8e82ad57 7802a021 c2054540 does the same beside c682ad45's s5 <-
    // max(s5, s1), s1 read before the load.  Only those words.
    const scan = bundle[0] == 0x8E82AD57 and bundle[1] == 0x7802A021 and bundle[2] == 0xC2054540;
    if (scan or (bundle[0] == 0x8C000017 and bundle[1] == 0x7802A021 and bundle[2] == 0xC0054540)) {
        if (scan) state.s[5] = peak1800(state);
        const x: u32 = (state.readX(state.readA(3)) orelse 0) & M24;
        const e5: u32 = (state.e[5] -% 1) & 0xFFFF;
        state.setA(3, (state.a[3] +% 1) & 0xFFFF);
        state.s[1] = x;
        state.e[5] = e5;
        state.p[2] = @intFromBool(sx16(e5) > 0);
        return;
    }
    // 1057: 8c000017 4002a001 c0004800, any p: s2 <- X:[A2] (A2 kept), A3 += 1.
    // Only that word.
    if (bundle[0] == 0x8C000017 and bundle[1] == 0x4002A001 and bundle[2] == 0xC0004800) {
        const x: u32 = (state.readX(state.readA(2)) orelse 0) & M24;
        state.setA(3, (state.a[3] +% 1) & 0xFFFF);
        state.s[2] = x;
        return;
    }
    // 1802 (kit 601): 2c000017 9802a034 .., 1046's of the scaled pass: s11 <- X:[A4], A8 <- A11 + 1, e5 and
    // p3 the same.
    if (wordsEq(bundle, &.{ 0x2C000017, 0x9802A034, 0xC0056D40 })) {
        const e5: u32 = (state.e[5] -% 1) & 0xFFFF;
        state.s[11] = (state.readX(state.readA(4)) orelse 0) & M24;
        state.setA(8, (state.readA(11) +% 1) & 0xFFFF);
        state.e[5] = e5;
        state.p[3] = @intFromBool(sx16(e5) > 0);
        return;
    }
    // 1046: 1c000017 d802a034 c0056d40, any p: s11 <- X:[A6], A8 <- A7 + 1,
    // e5 <- e5 - 1 and p3 <- (new e5 > 0, signed 16 bits), operands read first.  Only that word.
    if (bundle[0] == 0x1C000017 and bundle[1] == 0xD802A034 and bundle[2] == 0xC0056D40) {
        const x: u32 = (state.readX(state.readA(6)) orelse 0) & M24;
        const a8: u32 = (state.readA(7) +% 1) & 0xFFFF;
        const e5: u32 = (state.e[5] -% 1) & 0xFFFF;
        state.s[11] = x;
        state.setA(8, a8);
        state.e[5] = e5;
        state.p[3] = @intFromBool(sx16(e5) > 0);
        return;
    }
    const s1 = bundle[1];
    const s2 = bundle[2];
    const s1_class: u32 = (s1 >> 29) & 0x7;
    const s2_class: u32 = (s2 >> 29) & 0x7;

    // S2 class 101: S2[1] stores Y:[e<S1[16:15]>] <- reg<S1[28:24]> (fact
    // 22, 32, 47; [16:15] = 10 hits the drifting pointer a2).
    if (s2_class == 0b101 and (s1 >> 19) & 0xF == 1) return x17JumpP8(state, bundle);
    if (s2_class == 0b101) return execX17Ms(gpa, state, bundle);
    // S1[22:20] = 010 on any other continue-shape form: its fields, then the stop
    // (fact 478: all 20 silicon rows stopped; the two-bundle shadow is the synthetic's).
    if (s1 & (7 << 20) == isa.STOP_ROW) {
        const b3 = [3]u32{ bundle[0], s1 & ~isa.STOP_ROW, s2 };
        // Forms with an operand on those bits (x17.ld, ...) read 010 as a field: not a stop.
        if (isa.matchSubForm(&b3)) |sf| if (isa.stopCapable(sf)) {
            try execX17(gpa, state, &b3);
            state.wedge_pending = true;
            return;
        };
    }
    if (s1_class == 0b011 and s2_class == 0b111) return execX17Imm(gpa, state, bundle);
    if (s2_class == 0b111) return execX17Alu(gpa, state, bundle);
    // Any S1 class but 000 (x17mve's) with S1[28]: 001 and 010 (609's row) measured, the rest
    // INFERRED from 113's "any S1[31:29]".
    if (s1_class != 0b000 and s2_class == 0b010 and (s1 >> 28) & 1 == 1) return execX17Agu(gpa, state, bundle);
    // S1 classes 011, 101 (fact 551) and 111 (619) run as 001.
    if (s1_class & 1 == 1 and s2_class == 0b000) return execX17Agu2(gpa, state, bundle);
    if (s1_class == 0b000 and s2_class == 0b100 and (s1 >> 18) & 0x3F == 0x3F) return x17EJump(state, bundle);
    if (s1_class == 0b000 and s2_class == 0b100) return execX17E(gpa, state, bundle);
    if (s1_class == 0b000 and s2_class == 0b011) return execX17Ld(gpa, state, bundle);
    if (s2_class == 0b011) return execX17Sty(gpa, state, bundle);
    if (s1_class == 0b100 and s2_class == 0b100) return execX17Eagu(state, bundle);
    if (s1_class == 0b000 and s2_class == 0b000) return execX17Yld(state, bundle);
    if (s1_class == 0b000 and s2_class == 0b110) return execX17Alu05(gpa, state, bundle);
    if (s1_class == 0b000 and s2_class == 0b010) return execX17Mve(gpa, state, bundle);
    // x17sub ignores S1[31:29] (619, 620).
    if (s2_class == 0b001) return execX17Rsub(gpa, state, bundle);
    if (s1_class == 0b100 and s2_class == 0b110) return execX17Xpm(gpa, state, bundle);
    if ((s1_class == 0b001 or s1_class == 0b010) and s2_class == 0b110 and ((bundle[0] >> 27) & 1) == 0) return execX17Xld(state, bundle);
    if (bundle[0] & 0x3FFFFFFF == 0x20200017 and s1 & 0xFFFFFFF0 == 0x60300000 and bundle[2] & 0xFFFFFFF0 == 0x80202000) return x17Skip(state, bundle);
    return RunError.UnknownForm;
}

/// 1016: x17 a0200017 60300002 80202004 lands q + 4 * S1[3:0] + head[31:30] whatever
/// p, R1 or R2 hold; S2[3:0] is inert.  1350 (mk119): with the landing at q + 0xA every syllable
/// from q + 3 to q + 9 runs first (seven one-syllable adds all landed), so nothing is skipped and
/// the landing is reached by falling through.  Whether a farther landing (S1[3:0] > 2) skips
/// anything is OPEN; x17 falls through there too.  Only that word shape is admitted.
fn x17Skip(state: *State, bundle: []const u32) RunError!void {
    _ = state;
    _ = bundle;
}

/// S2 class 101.  S1[22:20] = 011 is the stop, with its S2[1] store.  Otherwise four slots, reads before writes (fact
/// 410-413, own-x17st/-r/-e/-y).  Y:[e<S1[18:15]>] <- s<S1[27:24]>; R<S2[8:5]> and
/// e<{S2[0], S1[31:29]}> <- #h[20:5]; with S1[28], s<h[24:21]> <- mux S2[3:1] of the Y word at
/// e<S1[18:15]>: 0 gives 0, 2 the word, 6 its low byte << 8.  S1[22:20] = 010 runs the slots,
/// two more bundles and stops unhalted (457, 465); S1[19], S1[22] and other S1[21] rows wedge;
/// mux 2 sign-extends (414), mux 4 is the same word (436); S1[28] = 0 with mux 4 loads 0 in a plain program (490); muxes
/// 1/3/5 are OPEN.
/// 922: S2 class 101 with S1[22:19] = 0001 jumps q + sx15(S2[23:9]) after two delay
/// bundles iff p8.  No flipped field moves the p (S1[28:25], S1[20] included): it is fixed for
/// this selector, or encoded in it.
fn x17JumpP8(state: *State, bundle: []const u32) RunError!void {
    const off: u32 = (bundle[2] >> 9) & 0x7FFF;
    if (off == 0) return RunError.UnknownForm;
    // 1351: the class-101 e slot (410-413) runs beside the jump: e<{S2[0], S1[31:29]}> <-
    // #h[20:5] before the delay slots (00021697 31088000 a1d5dc02 loaded e1 <- 0x10B4; the
    // store in its slot used it).
    const e_idx: u32 = ((bundle[2] & 1) << 3) | (bundle[1] >> 29);
    if (e_idx != 0) state.e[e_idx] = (bundle[0] >> 5) & 0xFFFF;
    if (state.p[8] != 0) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
}

/// 927: S1 class 000 / S2 class 100 with S1[23:18] all set jumps q + 0xE after two
/// delay bundles iff p<S2[15:12]> (0: always).  Only h[16:13] = 0xE with S1[4:0] = 3 is
/// measured; other values wedge (the encoding is OPEN), and the other slots are unmeasured.
fn x17EJump(state: *State, bundle: []const u32) RunError!void {
    if ((bundle[0] >> 13) & 0xF != 0xE or bundle[1] & 0x1F != 3) return RunError.UnknownForm;
    const sel: u32 = (bundle[2] >> 12) & 0xF;
    if (sel == 0 or state.p[sel] != 0) state.pending_jmp_offset = 0xE;
    // 1332 (mk96): 80a5d7f7 00fc0003 84013108 also loads e1 <- #h[20:5] (0x2EBF), taken or
    // not; e2 / e3 untouched.  Which field names e1 is OPEN (S1[16:15] is 0 here; S2[17:16] and
    // S2[9:8] both read 1).  Only that word.
    if (bundle[0] == 0x80A5D7F7 and bundle[1] == 0x00FC0003 and bundle[2] == 0x84013108) state.e[1] = (bundle[0] >> 5) & 0xFFFF;
}

fn execX17Ms(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s1 >> 20) & 7 == 0b011) {
        // The stop (halt row): S2[1] stores Y:[e<S1[16:15]>] <- reg<S1[28:24]> (fact
        // 22, 32, 47); the stop itself is the runner's.
        if (s2 & 2 != 0) {
            const k: u32 = (s1 >> 24) & 0x1F;
            if (k < 16) return RunError.UnknownForm;
            const v: u32 = if (k == 16) 0 else state.s[k - 16] & 0xFFFF;
            const ei: u32 = (s1 >> 15) & 3;
            state.putY(gpa, state.e[ei], v) catch return RunError.OutOfMemory;
            // 1262: then e<S1[16:15]> <- #h[20:5], seen by the shadow bundles (an
            // init-pass stopx with h[20:5] = 0xFDFF: its shadow st1 through e1 lands at Y:0xFDFF,
            // and a scrubbed configure reads it there).  Measured with that head only; the plain
            // halt (no S2[1] store) is left as it was.
            state.e[ei] = (h >> 5) & 0xFFFF;
        }
        return;
    }
    // S1[22:20] = 010 runs the slots, then one more bundle, then stops unhalted (457).
    const wedge_row = (s1 >> 20) & 7 == 0b010;
    if ((s1 >> 19) & 1 == 1 or (s1 >> 22) & 1 == 1 or ((s1 >> 21) & 1 == 1 and !wedge_row)) return RunError.UnknownForm;
    if (wedge_row) {
        // With S1[27:24] = 0 silicon stored s1, not nothing (465): refused.
        if ((s1 >> 24) & 0xF == 0) return RunError.UnknownForm;
        state.wedge_pending = true;
    }
    const y_addr: u32 = state.e[(s1 >> 15) & 0xF];
    // S1[28] = 0 reads yd, the last Y read, instead of Y:[e] (550; 490's "0 in a plain program,
    // 0xA050 under x99" was yd).
    const yv: u32 = (if ((s1 >> 28) & 1 == 1) state.getY(y_addr) orelse 0 else state.yd) & 0xFFFF;
    const imm: u32 = (h >> 5) & 0xFFFF;
    const ld_dest: u32 = (h >> 21) & 0xF;
    var ld_val: u32 = 0;
    if (ld_dest != 0) {
        ld_val = switch ((s2 >> 1) & 7) {
            0 => 0,
            // mux 2 sign-extends, like ldy (414); mux 4 is the same word (436), its top byte
            // unmeasured and taken as 2's
            2, 4 => sx16To24(yv),
            6 => (yv & 0xFF) << 8,
            // 1024: mux 1 loads 0 (0xE209 in Y gave 0)
            1 => 0,
            else => return RunError.UnknownForm,
        };
    }
    // 1024: under mux 1, A<{S1[2:0], h[31]}> <- #h[20:5] and p<S1[7:4]> <- 1 (R1 = seed, 0
    // and -1 alike); the store still takes the old s.  Measured on one word only.
    if ((s2 >> 1) & 7 == 1) {
        const dest_a: u32 = ((s1 & 7) << 1) | (h >> 31);
        if (dest_a != 0) state.setA(dest_a, imm);
        const pd: u32 = (s1 >> 4) & 0xF;
        if (pd != 0) state.p[pd] = 1;
    }
    const st_src: u32 = (s1 >> 24) & 0xF;
    const st_val: u32 = state.s[st_src] & 0xFFFF;
    if (st_src != 0) state.putY(gpa, y_addr, st_val) catch return RunError.OutOfMemory;
    const r_dest: u32 = (s2 >> 5) & 0xF;
    if (r_dest != 0) state.r[r_dest] = imm;
    const e_dest: u32 = ((s2 & 1) << 3) | (s1 >> 29);
    if (e_dest != 0) state.e[e_dest] = imm;
    if (ld_dest != 0) state.s[ld_dest] = ld_val;
    if ((s1 >> 28) & 1 == 1) state.yd = yv; // the fresh read sets yd (571)
}

/// (S1 class != 0, S2 class 011) (fact 275): the x17ld bundle becomes
/// a Y store, Y:[e<S1[18:15]>] <- s<{S2[0], S1[31:29]}>, when S2[12:11] = 11.
/// With S2[3:1] = 1 or 5 (439): R<S1[14:11]> <- X17LD_OP[h[10:5]](s<S2[28:25]>, S1[26:23]),
/// S1[27] = 1 (0 wedges). Only row 0, a << n, is measured, and only with S2[12:11] = 10 (no Y
/// store seen); the other rows and the store beside it are refused.
fn execX17Sty(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    const r_mode: u32 = (s2 >> 1) & 7;
    if (r_mode == 5 and (s1 >> 27) & 1 == 0) return execX17StyE(gpa, state, bundle);
    if (r_mode == 1 or r_mode == 5) {
        if ((s1 >> 27) & 1 == 0) return RunError.UnknownForm;
        const op: u32 = (bundle[0] >> 5) & 0x3F;
        const n: u32 = (s1 >> 23) & 0xF;
        // 1018: op 0xE at n = 0 passes a, beside the Y store Y:[e<S1[18:15]>] <- s<{S2[0],
        // S1[31:29]}> (S2[12:11] = 11; s5 measured).  Its other n are unmeasured.
        const op_e = op == 0xE and n == 0;
        if (!(op == 0 or op_e)) return RunError.UnknownForm;
        const st = (s2 >> 11) & 3;
        if (!(st == 2 or (st == 3 and op_e))) return RunError.UnknownForm;
        const a: u32 = state.s[(s2 >> 25) & 0xF];
        if (st == 3) {
            const src: u32 = ((s2 & 1) << 3) | (s1 >> 29);
            state.putY(gpa, state.e[(s1 >> 15) & 0xF], state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
        }
        const r_dest: u32 = (s1 >> 11) & 0xF;
        if (r_dest != 0) state.r[r_dest] = (a << @intCast(n)) & 0xFFFF;
        // 1335 (mk98): e<2 * S1[2:0] + h[31]> takes the same value, after the Y store's address
        // read (800001d7 a8008800 62001a0a: e1 <- s1 = 0x123 / 0, beside R1).
        const e_dest: u32 = ((s1 & 7) << 1) | (bundle[0] >> 31);
        if (e_dest != 0) state.e[e_dest] = (a << @intCast(n)) & 0xFFFF;
        return;
    }
    if ((s2 >> 11) & 3 != 3) return RunError.UnknownForm;
    // Mux 7 and 2 (781, own-x17stym2): R<S1[14:11]> <- AGU10[S1[10:7]](x = e<S1[18:15]>, the
    // store's own address register, y = R<h[30:27]>, i = #h[26:11]) (fact 543, own-x17styr);
    // mux 0: yd[15:0] (550).
    const h = bundle[0];
    const r_val: ?u32 = switch (r_mode) {
        2, 7 => try agu10ImmEval((s1 >> 7) & 0xF, state.e[(s1 >> 15) & 0xF], state.r[(h >> 27) & 0xF], (h >> 11) & 0xFFFF),
        0 => state.yd & 0xFFFF,
        else => null,
    };
    // S1[28:27] = 00 with S1[5] = 0 is a stop form keyed by S1[2:0] (648, 667): k = 1 stops
    // after the store iff p1, k = 3 runs away (refused), any other k stops.  A stop lands the
    // store once and ends the run with no completion (bit 2 never rises): `stop_now`.
    // 916: S2[22:18] picks the stop: 00000 stops (648, 667's shape), 11111 stores and runs on; other values are not decoded: refused.
    const stop_sel: u32 = (s2 >> 18) & 0x1F;
    const stop_shape = (s1 >> 27) & 3 == 0 and (s1 >> 5) & 1 == 0;
    if (stop_shape and stop_sel != 0 and stop_sel != 0x1F) return RunError.UnknownForm;
    const stop_form = stop_shape and stop_sel == 0;
    if (stop_form and s1 & 7 == 3) return RunError.UnknownForm;
    // 801's k = 1 under p1 "stores again" was measured as a stop, retracted by 916: refused
    // under R mux 2.  968 ran one with R mux 0 (20003017 600105d1 61fe7800) under p1 = 1: it
    // stores and runs on.
    // 1283: S2[31:24] = 0x61 is the back-jump form (q + sx10(S2[23:14]) on p<S1[6:3]>, run in
    // executeSlots): a k = 1 word of that form runs on under p1, as 968's did, and is not refused.
    const jump_form = s2 >> 24 == 0x61;
    if (!jump_form and stop_shape and !stop_form and s1 & 7 == 1 and state.p[1] != 0 and r_mode != 0) return RunError.UnknownForm;
    const stops = !jump_form and stop_form and (s1 & 7 != 1 or state.p[1] != 0);
    // e<2*S1[2:0] + h[31]> <- AGU10[S1[10:7]](x = e<k>), written after the store (fact 658,
    // 429), measured with R mux 0 (fns x and x+1).  Under mux 2 it takes the R slot's AGU
    // result instead (801, measured on the stop form); elsewhere under a nonzero mux: refused.
    const ec_dest: u32 = ((s1 & 7) << 1) | (h >> 31);
    if (ec_dest != 0 and r_mode != 0 and !stops and !(r_mode == 2 and stop_shape)) return RunError.UnknownForm;
    const k: u32 = (s1 >> 15) & 0xF;
    // 968: fn 11 is y - i here (R4 - 6 = 0x2FFE).
    const e_fn: u32 = (s1 >> 7) & 0xF;
    const e_post: u32 = if (ec_dest == 0) 0 else if (e_fn == 11) (state.r[(h >> 27) & 0xF] -% ((h >> 11) & 0xFFFF)) & 0xFFFF else try agu10ImmEval(e_fn, state.e[k], state.r[(h >> 27) & 0xF], (h >> 11) & 0xFFFF);
    const v: u32 = state.s[((s2 & 1) << 3) | (s1 >> 29)] & 0xFFFF;
    state.putY(gpa, state.e[k], v) catch return RunError.OutOfMemory;
    if (r_val) |r| {
        const dest: u32 = (s1 >> 11) & 0xF;
        if (dest != 0) state.r[dest] = r;
    }
    // Under mux 7 the e write lands elsewhere; after a stop nothing reads it.
    if (ec_dest != 0 and r_mode == 0) state.e[ec_dest] = e_post;
    if (ec_dest != 0 and r_mode == 2 and stop_shape) {
        state.e[ec_dest] = r_val.?;
        // A stop whose side write moves its own store's e stores again at the new address
        // (801, measured with k = 1 under p1).
        if (stops and ec_dest == k) state.putY(gpa, state.e[k], v) catch return RunError.OutOfMemory;
    }
    // 1259: under p1, k = 1 followed by bcc p4 #0x20, a nop, lde e2 #0x108e and bcc p12 #0 (00000010 a0062220
    // 40000005 480211c6 00200030 64460800) stores four times with e<k> walking (fn x + 1), then runs on past
    // those four words, whatever p12 holds; e2 ends at 28000004 00000586 .. and s1 at 1 (the bcc's s write).
    // Other followers spin (1254).  Only that sequence.
    if (stops and s1 & 7 == 1 and stopCycleEnds(state)) {
        // The first store and e<k>'s step already ran above.
        if (ec_dest != k or r_mode != 0) return RunError.UnknownForm;
        var n: usize = 1;
        while (n < 4) : (n += 1) {
            state.putY(gpa, state.e[k], v) catch return RunError.OutOfMemory;
            state.e[k] = (state.e[k] +% 1) & 0xFFFF;
        }
        state.e[2] = 0x108E;
        state.s[1] = 1;
        // 1324: the last follower (00200030 64460800) is 1021's pair: R1 <- Y:[e2] beside the
        // s1 write.
        state.r[1] = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        // 1284: the cycle ends with p1 clear (p1 1 -> 0 across it on silicon).
        state.p[1] = 0;
        // 1272: the first follower steps e1 down (its effect alone, mk25).
        state.e[1] = (state.e[1] -% 1) & 0xFFFF;
        state.skip_after = stop_cycle_words.len;
        return;
    }
    if (stops) state.stop_now = true;
    // 1254: k = 1 under p1 spins rather than wedging (782 was another k).
    if (stops and s1 & 7 == 1) state.spin_at = state.pc;
}

const stop_cycle_words = [_]u32{ 0x00000010, 0xA0062220, 0x40000005, 0x480211C6, 0x00200030, 0x64460800 };

/// Whether the syllables after the current stop are 1259's measured followers.
fn stopCycleEnds(state: *const State) bool {
    for (stop_cycle_words, 0..) |w, j| {
        const got = (state.syllableAt(state.cur_prog, state.bundle_end + 1 + j) catch return false) orelse return false;
        if (got != w) return false;
    }
    return true;
}

/// x17sty stop form under S2[3:1] = 101 (fact 908): v = op S2[10:8] of s<S2[28:25]> goes to
/// e<{S1[2:0], h[31]}>, R<S1[14:11]> and s<S1[22:19]>; Y:[old e<S1[18:15]>] <- s<{S2[0],
/// S1[31:29]}> with S2[12:11] = 11.  Measured with k = S1[2:0] = 1.  p1 = 1 does not stop
/// here (909): it branches to q + 8 after two delay bundles (910; offset field vs skip not
/// split).  h[10] (kills e) and the other k are refused.
fn execX17StyE(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const stop_form = (s1 >> 27) & 3 == 0 and (s1 >> 5) & 1 == 0;
    if (!stop_form or s1 & 7 != 1 or (h >> 10) & 1 == 1 or (s2 >> 11) & 3 != 3) return RunError.UnknownForm;
    const v = try walkOp((s2 >> 8) & 7, state.s[(s2 >> 25) & 0xF]);
    const y_val: u32 = state.s[((s2 & 1) << 3) | (s1 >> 29)] & 0xFFFF;
    state.putY(gpa, state.e[(s1 >> 15) & 0xF], y_val) catch return RunError.OutOfMemory;
    const dest_r: u32 = (s1 >> 11) & 0xF;
    const dest_s: u32 = (s1 >> 19) & 0xF;
    if (dest_r != 0) state.r[dest_r] = v;
    if (dest_s != 0) state.s[dest_s] = v;
    state.e[((s1 & 7) << 1) | (h >> 31)] = v;
    if (state.p[1] != 0) state.pending_jmp_offset = 8;
}

/// (S1 class 100, S2 class 100) with S2[3:0] = 10 (fact 273):
/// s<head[24:21]> <- AGU10[S2[28:25]](x = e<S2[7:4]>, y = R<8 + S1[31:30]>).
fn execX17Eagu(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if (s2 & 0xF != 10) return RunError.UnknownForm;
    const v = try agu10Eval((s2 >> 25) & 0xF, state.e[(s2 >> 4) & 0xF], state.r[8 + ((s1 >> 30) & 3)]);
    const dest: u32 = (bundle[0] >> 21) & 0xF;
    if (dest != 0) state.s[dest] = v;
}

/// (S1 class 000, S2 class 000) (fact 274): s<S2[13:10]> <- Y:[e<S2[24:21]>].
fn execX17Yld(state: *State, bundle: []const u32) RunError!void {
    const s2 = bundle[2];
    const dest: u32 = (s2 >> 10) & 0xF;
    if (dest != 0) state.s[dest] = (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF;
}

/// x16 S1 class 001 / S2 class 110, 40-bit MAC (fact 203, 213):
/// acc = (s<{S2[0], S1[31:29]}> << 24) + s<S1[27:24]> + P, P =
/// s<S2[4:1]> * s<S2[8:5]> << 1 under mode S2[15:14] = 01 (only one measured);
/// acc[39:24] -> s<S2[13:10]>, acc[15:0] -> s<S1[23:20]>.
fn execX16Mac(state: *State, bundle: []const u32) RunError!void {
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s2 >> 14) & 3 != 1) return RunError.UnknownForm;
    const x_hi: i64 = sx16(state.s[((s2 & 1) << 3) | (s1 >> 29)]);
    const x_lo: i64 = sx16(state.s[(s1 >> 24) & 0xF]);
    const p: i64 = sx16(state.s[(s2 >> 1) & 0xF]) * sx16(state.s[(s2 >> 5) & 0xF]) * 2;
    const acc: u64 = @bitCast((x_hi << 24) + x_lo + p);
    const hi_dest: u32 = (s2 >> 10) & 0xF;
    const lo_dest: u32 = (s1 >> 20) & 0xF;
    if (lo_dest != 0) state.s[lo_dest] = @truncate(acc & 0xFFFF);
    if (hi_dest != 0) state.s[hi_dest] = @truncate((acc >> 24) & 0xFFFF);
}

const X16_FN100 = [16]?i8{ 0, null, 1, null, -1, null, 0, 0, null, null, null, null, null, 0, null, null };

/// x16 S2 class 100 (fact 92): s<head[24:21]> <- FN[S1[10:7]](x = e<S1[18:15]>),
/// FN = x, 0, x+1, 1, x-1, -1, x, x, 0 x5, x, 0, 0; R<S1[14:11]> <- #head[20:5].
fn execX16Agu100(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    // facts 1007-1009: with S2[23:9] != 0 the row is a jump, q + sx15(S2[23:9]) on p<S1[6:3]> (1551) after
    // two delay bundles (q + 0x12 on p6 measured), x16Jump's offset field.  Measured with
    // no slot destinations: anything beside it is refused.
    const off: u32 = (bundle[2] >> 9) & 0x7FFF;
    // 1549 (ck25-ck28): e<2*S1[2:0] + head[31]> <- #head[20:5] beside it, 860's form (0004e956 0118000d
    // 81feb200: e10 <- 0x274A, then 0bcdb552 36180068's AGU adds R13: silicon e10 0x282B + n on pass n at
    // 0bc00012 36080070).
    const dest_e: u32 = ((s1 & 7) << 1) | (h >> 31);
    if (off != 0) {
        // 1680 (kit 556): fact 92's s<head[24:21]> slot runs beside the jump, fn 0 measured (00600016
        // 00b78008 81ffef00: s3 <- e15, q - 9 on p1); 1819 (kit 619): fn 2 too (00800016 00b70158 81ffef00:
        // s4 <- e14 + 1; p1 to p5 alone do not jump, S1[6:3] = 11).  The other fns are refused.  Taken, the
        // write is unmeasured.
        const sd_j: u32 = (h >> 21) & 0xF;
        if ((s1 >> 25) & 0xF != 0 or (sd_j != 0 and (s1 >> 7) & 0xD != 0)) return RunError.UnknownForm;
        // 1551 (kits 399, 400): the predicate is p<S1[6:3]>, not S1[21:18]: 0118000d (S1[21:18] = 6, S1[6:3]
        // = 1) jumps iff p1, whatever p6; 1007-1009's 01180032 has both fields 6 (its bisect gave p6).  With
        // 1550 it ends 00000000 24840060 .. loop at e13 = 0.
        const ps: u32 = (s1 >> 3) & 0xF;
        if (ps == 0) return RunError.UnknownForm;
        const rd_j: u32 = (s1 >> 11) & 0xF;
        if (state.p[ps] != 0) state.pending_jmp_offset = @as(i32, @bitCast(off << 17)) >> 17;
        if (sd_j != 0) state.s[sd_j] = (state.e[(s1 >> 15) & 0xF] +% ((s1 >> 8) & 1)) & 0xFFFF;
        if (dest_e != 0) state.e[dest_e] = (h >> 5) & 0xFFFF;
        // 1583 (kit 439): fact 92's R<S1[14:11]> <- #head[20:5] runs beside the jump too (00000036 01780838
        // 80001000: R1 <- 1 not taken, q + 8 on p7).  Taken, the write is unmeasured (the kit's dump was
        // skipped).
        if (rd_j != 0) state.r[rd_j] = (h >> 5) & 0xFFFF;
        return;
    }
    const alu_dest: u32 = (s1 >> 25) & 0xF;
    const rd: u32 = (s1 >> 11) & 0xF;
    const r_from_cell = rd != 0 and (s1 >> 24) & 1 == 0;
    // 589, 591: the cell runs without an s destination too, feeding R.
    const alu_val: u32 = if (alu_dest == 0 and !r_from_cell) 0 else try x16Agu100Alu(state, h, s1, bundle[2]);
    const f: u32 = (s1 >> 7) & 0xF;
    const x: u32 = state.e[(s1 >> 15) & 0xF];
    const v: u32 = switch (f) {
        3 => 1,
        5 => 0xFFFF,
        else => if (X16_FN100[f]) |d| (x +% @as(u32, @bitCast(@as(i32, d)))) & 0xFFFF else 0,
    };
    // R<S1[14:11]> muxes on S1[24] (558): 1 the head's #imm, 0 the cell's value (589).
    const rv: u32 = if ((s1 >> 24) & 1 == 1) (h >> 5) & 0xFFFF else alu_val & 0xFFFF;
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) state.s[hd] = v;
    if (rd != 0) state.r[rd] = rv;
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
}

/// The class-100 row's s ALU (fact 517, 518), gated on S2 & 0x01FFFFF8 = 0 alone:
/// s<S1[28:25]> <- cell (head[29:27], S2[2:0]) of (a = s<S2[28:25]>, n = S1[31:29]), 24-bit
/// wrapping.  Mux 0 even codes but 6 give a << n, odd but 7 a << (n + 8) (589); mux 1 even codes
/// a >> n (arithmetic, rounded half up, 589); mux 2 a + n, a - n, a, a + 1 by code pairs.  The rest is OPEN.  Outside
/// the gate X16_EXTRA (583) applies.
const X16Op = enum { b, add, sub, add1, a, inc, dec, asr8, xor, xnor, or_, and_, xor8, xnor8, or8, and8, rsh_rnd, lsh, inc_lsh, rsh, nrsh, nlsh, add_rsh, sub_rsh, inc_rsh, rsh_rnd_pos, add_asr8, sub_asr8, inc_asr8, rsub, neg, neg_rsh_rnd, not_b, zero };

/// The class-100 s ALU outside its gate by (head[30], head[29:27], S2[2:0]): fact 583
/// (head[30] = 0) and 584 (head[30] = 1).
const X16_EXTRA = [2][8][8]X16Op{ .{
    .{ .add, .add_asr8, .sub, .sub_asr8, .a, .asr8, .inc, .inc_asr8 },
    .{ .rsh_rnd, .lsh, .rsh_rnd, .lsh, .rsh_rnd, .lsh, .rsh_rnd, .inc_lsh },
    .{ .add, .add, .sub, .sub, .a, .a, .inc, .inc },
    .{ .add, .add, .sub, .sub, .a, .a, .inc, .inc },
    .{ .sub, .sub, .add1, .add1, .a, .a, .dec, .dec },
    .{ .xor, .xor8, .xnor, .xnor8, .or_, .or8, .and_, .and8 },
    .{ .rsh, .lsh, .nrsh, .nlsh, .rsh, .lsh, .zero, .zero },
    .{ .xor, .xor, .xnor, .xnor, .or_, .or_, .and_, .and_ },
}, .{
    .{ .b, .b, .b, .b, .b, .b, .b, .b },
    .{ .b, .b, .b, .b, .b, .b, .b, .b },
    .{ .b, .b, .b, .b, .b, .b, .b, .b },
    .{ .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero },
    .{ .a, .a, .a, .a, .a, .asr8, .a, .a },
    .{ .a, .a, .lsh, .lsh, .rsh_rnd_pos, .rsh_rnd_pos, .a, .a },
    .{ .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero },
    .{ .add, .add_rsh, .sub, .sub_rsh, .a, .rsh, .inc, .inc_rsh },
} };

/// fact 588: cells 8-15 (S2[3] set) by (head[30], head[29:27], S2[2:0]); null is OPEN.
const X16_EXTRA_HI = blk: {
    var t: [2][8][8]?X16Op = @splat(@splat(@splat(null)));
    for ([_]u32{ 0, 2 }) |mx| {
        t[0][mx][0] = .dec;
        t[0][mx][2] = .rsub;
    }
    t[0][0][4] = .neg;
    t[0][3][4] = .neg;
    t[0][0][6] = .a;
    t[0][1][4] = .neg_rsh_rnd;
    t[0][5][0] = .not_b;
    t[0][7][4] = .b;
    t[0][7][6] = .b;
    t[1][0][4] = .b;
    break :blk t;
};

/// fact 588: S2[8] measured inert, alone and with n = 0, at these (head[30], mx, cell).
fn x16S2b8Inert(h30: u32, mx: u32, c: u32) bool {
    const k = h30 * 64 + mx * 8 + c;
    return switch (k) {
        0, 1 * 8 + 4, 3 * 8 + 2, 7 * 8 + 4, 64 + 4 => true,
        else => false,
    };
}

/// One X16_EXTRA cell on 24-bit operands, 24-bit result (586, 587).  Rounded >> is arithmetic,
/// half up; >> 8 is arithmetic, truncating; every truncating >> b is logical in 24 bits; a
/// signed amount b below 0 on head[30] = 0's rounded >> shifts left, saturating at 0x7FFFFF
/// (582).  OPEN, so refused: other negative amounts, amounts of 0x20 or more, amounts of 15 or
/// more on a negative value, and a signed result outside 24 bits.
fn x16Extra(op: X16Op, a_raw: u32, b_raw: u32) RunError!u32 {
    if (op == .b) return b_raw; // 586: all 24 bits, raw
    const a: i64 = sx24(a_raw);
    const b: i64 = sx24(b_raw);
    const big_neg = a < 0 and b >= 15;
    const r: i64 = switch (op) {
        .b => unreachable,
        .add => a + b,
        .sub => a - b,
        .add1 => a + b + 1,
        .a => a,
        .inc => a + 1,
        .dec => a - 1,
        .asr8 => a >> 8,
        .add_asr8 => (a + b) >> 8,
        .sub_asr8 => (a - b) >> 8,
        .inc_asr8 => (a + 1) >> 8,
        .xor => a ^ b,
        .xnor => ~(a ^ b),
        .or_ => a | b,
        .and_ => a & b,
        .xor8 => (a ^ b) << 8,
        .xnor8 => ~(a ^ b) << 8,
        .or8 => (a | b) << 8,
        .and8 => (a & b) << 8,
        .rsh_rnd => if (b < 0) try satShl(a, -b) else try rshRound(a, b, big_neg),
        .rsh_rnd_pos => if (b < 0) return RunError.UnknownForm else try rshRound(a, b, big_neg),
        .lsh => if (b < 0 or b >= 0x20) return RunError.UnknownForm else try satShl(a, b),
        .inc_lsh => if (b < 0 or b >= 0x20) return RunError.UnknownForm else try satShl(a + 1, b),
        .rsh => try lsr24(a, b),
        .nrsh => try lsr24(~a, b),
        .nlsh => if (b < 0 or b >= 0x20) return RunError.UnknownForm else try satShl(~a, b),
        .add_rsh => try lsr24(a + b, b),
        .sub_rsh => try lsr24(a - b, b),
        .inc_rsh => try lsr24(a + 1, b),
        .rsub => b - a,
        .neg => -a,
        .neg_rsh_rnd => if (b < 0) return RunError.UnknownForm else try rshRound(-a, b, -a < 0 and b >= 15),
        .not_b => ~b,
        .zero => 0,
    };
    return in24(r);
}

/// Logical >> of v's 24 bits (587), as a signed value so in24 keeps the pattern.  OPEN, so
/// refused: a negative amount, 15 or more on a negative v (586), v past 24 bits.
fn lsr24(v: i64, b: i64) RunError!i64 {
    if (b < 0 or b >= 0x20 or (v < 0 and b >= 15)) return RunError.UnknownForm;
    const pat: u32 = try in24(v);
    return sx24(pat >> @intCast(b));
}

fn rshRound(a: i64, b: i64, big_neg: bool) RunError!i64 {
    if (big_neg or b >= 0x20) return RunError.UnknownForm;
    if (b == 0) return a;
    return (a + (@as(i64, 1) << @intCast(@min(b - 1, 62)))) >> @intCast(@min(b, 63));
}

/// A table result as 24 bits; one outside the signed 24-bit range is OPEN (586 saw no wrap at
/// 16 bits, never the 24-bit edge).
fn in24(r: i64) RunError!u32 {
    if (r < -0x800000 or r > 0x7FFFFF) return RunError.UnknownForm;
    return @truncate(@as(u64, @bitCast(r)) & M24);
}

/// fact 585: the X16_EXTRA cells (head[30] = 0) measured with n = S1[31:29] != 0.
fn x16ExtraN(cell: u32, a_raw: u32, b_raw: u32, n: u32) RunError!u32 {
    const a: i64 = sx24(a_raw);
    const b: i64 = sx24(b_raw);
    const r: i64 = switch (cell) {
        0 => (a + b) >> @intCast(n), // mx 0 c 0, arithmetic (586)
        8 * 5 => try satShl(a ^ b, n), // mx 5 c 0
        8 * 1 + 1 => if (b < 0) return RunError.UnknownForm else try satShl(a + n, b), // mx 1 c 1
        8 * 2 + 2 => a - b, // mx 2 c 2: n ignored
        else => return RunError.UnknownForm,
    };
    return in24(r);
}

fn satShl(v: i64, n: i64) RunError!i64 {
    const r: i64 = v << @intCast(@min(n, 40));
    if (r > 0x7FFFFF) return 0x7FFFFF;
    if (r < -0x800000) return RunError.UnknownForm;
    return r;
}

fn x16Agu100Alu(state: *State, h: u32, s1: u32, s2: u32) RunError!u32 {
    // S1[4:3] = 01 (623): head[30] = 1's mx 0 cell 4 move reads a instead of b; every other cell
    // is unmeasured there and refuses.  S1[2] is inert.
    if ((s1 >> 3) & 3 == 1) {
        const move = (h >> 30) & 1 == 1 and (h >> 25) & 0x1F == 3 and s2 & 0x01FFFF0F == 4 and s1 >> 29 == 0;
        if (!move) return RunError.UnknownForm;
        return state.s[(s2 >> 25) & 0xF] & M24;
    }
    // With S2 bits in 0x01FFFFF8 (580-588): b = s<S2[7:4]>, cell S2[3:0].  Cells 0-7 are
    // X16_EXTRA[head[30]][head[29:27]][c], 8-15 X16_EXTRA_HI (refused where null); n =
    // S1[31:29] != 0 only in 585's and 588's cells; S2[8] only alone at X16_S2B8_INERT.
    if (s2 & 0x01FFFFF8 != 0) {
        // The row is head[29:25] (590): X16_EXTRA was measured at head[26:25] = 3, a few cells at
        // 2 (591).  The rest OPEN.
        if (s2 & 0x01FFFE00 != 0) return RunError.UnknownForm;
        const src: u32 = (s2 >> 4) & 0xF;
        const b: u32 = if (src == 0) 0 else state.s[src] & M24;
        const h30: u32 = (h >> 30) & 1;
        const mx: u32 = (h >> 27) & 7;
        const c: u32 = s2 & 0xF;
        const a: u32 = state.s[(s2 >> 25) & 0xF] & M24;
        const n: u32 = s1 >> 29;
        if ((h >> 25) & 3 == 2) {
            // head[26:25] = 2 (581, 591), n = 0: the move (head[30] = 1, mx 0, c 0 / 4),
            // a << b (mx 1 c 5), a (mx 3 c 4, S2[8] inert there), 0 (head[30] = 1, mx 0 c 12).
            if (n != 0) return RunError.UnknownForm;
            const b8 = (s2 >> 8) & 1 == 1;
            const op: X16Op = switch (h30 * 128 + mx * 16 + c) {
                128, 128 + 4 => .b,
                16 + 5 => .lsh,
                3 * 16 + 4 => .a,
                128 + 12 => .zero,
                else => return RunError.UnknownForm,
            };
            if (b8 and op != .a) return RunError.UnknownForm;
            return x16Extra(op, a, b);
        }
        if ((h >> 25) & 3 != 3) return RunError.UnknownForm;
        if ((s2 >> 8) & 1 == 1) {
            if (s2 & 0x01FFFFF8 != 0x100 or n != 0) return RunError.UnknownForm;
            if (!x16S2b8Inert(h30, mx, c)) return RunError.UnknownForm;
        }
        if (c >= 8) {
            if (n != 0) return RunError.UnknownForm;
            return x16Extra(X16_EXTRA_HI[h30][mx][c - 8] orelse return RunError.UnknownForm, a, b);
        }
        if (n == 0) return x16Extra(X16_EXTRA[h30][mx][c], a, b);
        if (h30 == 1) {
            // 588: mx 0 c 2/4/6 with n in {2, 5, 6, 7} runs mx 2's cell, else the move.
            if (mx != 0 or c & 1 == 1 or c == 0) return RunError.UnknownForm;
            const alu = n == 2 or n >= 5;
            return x16Extra(if (alu) X16_EXTRA[0][2][c] else .b, a, b);
        }
        return x16ExtraN(mx * 8 + c, a, b, n);
    }
    // The row is head[29:25] (590); the gate grid holds at head[26:25] = 0 and head[30] = 0
    // only (with head[30] = 1 its R feed read 0, 589).  591 measured two more cells giving a:
    // head[26:25] = 2 mx 3 c 4 n 0, and head[26:25] = 0 mx 4 c 4 n 7.
    if ((h >> 30) & 1 == 0 and s2 & 7 == 4) {
        const row: u32 = (h >> 25) & 0x1F;
        if ((row == 3 * 4 + 2 and s1 >> 29 == 0) or (row == 4 * 4 and s1 >> 29 == 7))
            return state.s[(s2 >> 25) & 0xF] & M24;
    }
    if ((h >> 25) & 3 != 0 or (h >> 30) & 1 == 1) return RunError.UnknownForm;
    const a: u32 = state.s[(s2 >> 25) & 0xF] & M24;
    const n: u5 = @intCast(s1 >> 29);
    const code: u32 = s2 & 7;
    const r: u32 = switch ((h >> 27) & 7) {
        // 589: odd cells are a << (n + 8); mx 1's >> rounds half up.
        0 => if (code == 6 or code == 7) return RunError.UnknownForm else if (code & 1 == 0) a << n else a << (n + 8),
        1 => if (code & 1 == 0) @truncate(@as(u64, @bitCast(try rshRound(sx24(a), n, false)))) else return RunError.UnknownForm,
        2 => switch (code >> 1) {
            0 => a +% n,
            1 => a -% n,
            2 => a,
            else => a +% 1,
        },
        // 517: mux 7 codes 6 / 7 at n = 7 give a >> 12 (positive a only; the rest of the row
        // is OPEN).
        7 => if ((code == 6 or code == 7) and n == 7 and a & 0x800000 == 0) a >> 12 else return RunError.UnknownForm,
        else => return RunError.UnknownForm,
    };
    return r & M24;
}

/// x16 b16 (fact 90, 778): S1 class 001 / S2 class 111, or any S1 class with S1[18] = 1 and
/// S2 & 0xE0050000 = 0xE0040000.  Y load s<head[24:21]> <- Y:[e<S2[24:21]>] placed by
/// S1[13:12] (00: 0, 01: sign-extended, 10: zero-extended (800), 11: << 8); s<S1[11:8]> <- s<S2[28:25]> (a move,
/// 778); X store X:[xa] <- sx24 s<S1[31:28]> with S1[18], S2[14:13] = 11, S2[11] = 0, using
/// xa = A17 (992, inferred) as it was before the bundle; then A17 <- head[20:5] when head[31] and S1[3], and
/// A<2*S1[3:0] + head[31]> and e<S1[23:20]> <- head[20:5] (840, 855).  The move and the store
/// read before the bundle's writes.
fn execX16B16(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const yv: u32 = (state.getY(state.e[(s2 >> 21) & 0xF]) orelse 0) & 0xFFFF;
    const hv: u32 = switch ((s1 >> 12) & 3) {
        0 => 0,
        1 => sx16To24(yv),
        2 => yv, // zero-extended (800)
        3 => (yv << 8) & M24,
        else => unreachable,
    };
    const mv_dest: u32 = (s1 >> 8) & 0xF;
    const mv_val: u32 = state.s[(s2 >> 25) & 0xF] & M24;
    // 992 (inferred): the store address xa is A17 (an lda A17 aims the next word's store); read before the
    // bundle's writes, as 90 measured the latch.
    if ((s1 >> 18) & 1 == 1 and (s2 >> 13) & 3 == 3 and (s2 >> 11) & 1 == 0) {
        state.putX(gpa, state.readA(17), state.s[(s1 >> 28) & 0xF] & M24) catch return RunError.OutOfMemory;
    }
    const imm: u32 = (h >> 5) & 0xFFFF;
    // 855: A<2*S1[3:0] + head[31]> <- head[20:5] (840's A17 is S1[3] with head[31]); A31 is
    // not a plain register (649).
    const dest_a: u32 = ((s1 & 0xF) << 1) | (h >> 31);
    if (dest_a == 31) return RunError.UnknownForm;
    // 855: e<S1[23:20]> <- head[20:5] with S2[20] = S2[17] = 1, 0 with either clear; both
    // clear is unmeasured.
    const dest_e: u32 = (s1 >> 20) & 0xF;
    const e_ops: u32 = ((s2 >> 19) & 2) | ((s2 >> 17) & 1);
    if (dest_e != 0 and e_ops == 0) return RunError.UnknownForm;
    if (h >> 31 == 1 and (s1 >> 3) & 1 == 1) state.setA(17, imm);
    if (dest_a != 0) state.setA(dest_a, imm);
    if (dest_e != 0) state.e[dest_e] = if (e_ops == 3) imm else 0;
    if (mv_dest != 0) state.s[mv_dest] = mv_val;
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) state.s[hd] = hv;
}

/// A 16-bit word sign-extended to 24 bits, as ldy loads one (fact 409).
fn y8_1610(state: *State, e: u32) u32 {
    return ((state.getY(e) orelse 0) & 0xFFFF) << 8 & M24;
}

fn mul1610(a: u32, b: u32) u32 {
    const p: i64 = @as(i64, sx24(a)) * @as(i64, sx24(b)) * 2;
    return @as(u32, @truncate(@as(u64, @bitCast(p)))) & M24;
}

fn neg1610(a: u32) u32 {
    return (0 -% a) & M24;
}

/// 1748 (kit 598): the transform's products are 48 bits, 2ab, in a pair of s registers hi:lo (lo
/// unsigned); an accumulate adds or subtracts one and keeps the high half rounded to nearest.  The
/// kits before it had seeds so small that each high half read 0.
fn mul1748(a: u32, b: u32) i64 {
    return 2 * @as(i64, sx24(a)) * sx24(b);
}

fn sat48(v: i64) i64 {
    return std.math.clamp(v, -(@as(i64, 1) << 47), (@as(i64, 1) << 47) - 1);
}

fn pair1748(state: *const State, hi: u4, lo: u4) i64 {
    return @as(i64, sx24(state.s[hi])) * (1 << 24) + (state.s[lo] & M24);
}

fn put1748(state: *State, hi: u4, lo: u4, v: i64) void {
    const w: u64 = @bitCast(sat48(v));
    state.s[hi] = @truncate((w >> 24) & M24);
    state.s[lo] = @truncate(w & M24);
}

fn hi1748(v: i64) u32 {
    return @truncate(@as(u64, @bitCast(sat48(v + (1 << 23)) >> 24)) & M24);
}

/// 1749 (kits 598, 602): b4000017 b802a016 ..'s scale up by the block's headroom: v << count, wrapping at 24
/// bits; a negative count shifts right, arithmetic, cut.
fn shift1749(v: u32, count: u32) u32 {
    const n = sx24(count);
    if (n >= 24) return 0;
    if (n >= 0) return (v << @intCast(n)) & M24;
    return @as(u32, @bitCast(sx24(v) >> @intCast(@min(-n, 24)))) & M24;
}

/// 1757 (kits 598, 601, 602): 000000e2 00000110 ..'s scale back down: v >> count rounded to nearest (half
/// up); a negative count shifts left and saturates.
fn shift1757(v: u32, count: u32) u32 {
    const n = sx24(count);
    if (n > 24) return 0;
    if (n > 0) return @as(u32, @bitCast((sx24(v) + (@as(i32, 1) << @intCast(n - 1))) >> @intCast(n))) & M24;
    return sat1750(@intCast(std.math.clamp(@as(i64, sx24(v)) << @intCast(@min(-n, 24)), -0x800000, 0x7FFFFF)));
}

/// 1758 (kits 598, 601): a with its low `width` bits reversed.
fn rev1758(a: u32, width: u32) u32 {
    const w: u5 = @intCast(@min(width & 0xFFFF, 16));
    if (w == 0) return a;
    const mask = (@as(u32, 1) << w) - 1;
    return (a & ~mask) | (@bitReverse(a & mask) >> @intCast(32 - @as(u6, w)));
}

fn aacLoops(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    return try aac1610(gpa, state, bundle) or try aac1611(gpa, state, bundle) or
        try aac1613(gpa, state, bundle) or try aac1616(gpa, state, bundle);
}

/// 1610 (kit 467): 00000019 a000e810 .., 00000002 00002118 .., 1c400018 12373502 .., a4000017 2002a004 .. (=
/// a4000017 2002a004 ..), 00000002 00002000 .., 10000013 a809a131, 00000016 82040000 .., 1c400018 12373307 ..
/// and 80e00019 30043004 .., word-exact; true when the bundle was one of them.
fn aac1610(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x00000019, 0xA000E810, 0x22100A68, 0xC823A030 })) {
        // 00000019 a000e810 ..: e2 <- e4, A8 <- R4 + A7, s5 <- s5:s6 + 2 * s3 * s4 (1759).
        s[5] = hi1748(pair1748(state, 5, 6) + mul1748(s[3], s[4]));
        const a8 = (state.r[4] +% state.readA(7)) & 0xFFFF;
        state.e[2] = state.e[4];
        state.setA(8, a8);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002118, 0x008C0262, 0x18001CE5, 0x00001B18, 0x00401800 })) {
        // 00000002 00002118 ..: s1:s6 <- 2 * s1 * s3 (1759), s3 <- y8(e3), e3 += 1, A6 <- R1 + A5, A7 <- A7 + R1 + A5.
        const a6 = (state.r[1] +% state.readA(5)) & 0xFFFF;
        const a7 = (state.readA(7) +% a6) & 0xFFFF;
        put1748(state, 1, 6, mul1748(s[1], s[3]));
        s[3] = y8_1610(state, state.e[3]);
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(6, a6);
        state.setA(7, a7);
    } else if (wordsEq(bundle, &.{ 0x1C400018, 0x12373502, 0x24350226, 0xE65301E4 })) {
        // 1c400018 12373502 ..: s2 <- y8(e3), s4 <- 2 * s2 * s4 - s1:s6 (1759), s5 <- -s5, e2 -= 1, e3 += 1, A4 <- A6.
        const s4 = hi1748(mul1748(s[2], s[4]) - pair1748(state, 1, 6));
        const s5 = neg1610(s[5]);
        s[2] = y8_1610(state, state.e[3]);
        s[4] = s4;
        s[5] = s5;
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(4, state.readA(6));
    } else if (wordsEq(bundle, &.{ 0xA4000017, 0x2002A004, 0xC0005C01 })) {
        // a4000017 2002a004 .. / a4000017 2002a004 ..: s7 <- X:[A9], A9 += 1.
        const a9 = state.readA(9);
        s[7] = (state.getX(a9) orelse 0) & M24;
        state.setA(9, (a9 +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x000002E4, 0x00000000, 0x80120280, 0x00010201 })) {
        // 00000002 00002000 ..: s1:s5 <- 2 * s2 * s7, s6 <- X:[A9].
        const m = mul1748(s[2], s[7]);
        s[6] = (state.getX(state.readA(9)) orelse 0) & M24;
        put1748(state, 1, 5, m);
    } else if (wordsEq(bundle, &.{ 0x00000003, 0xA000F000, 0x014008F0, 0x00001405, 0x00040000, 0x00000900 })) {
        // 00000003 a000f000 .. (1758, kit 598): s4 <- 2 * s7 * s8 - s5:s4, A5 += 2.
        s[4] = hi1748(mul1748(s[7], s[8]) - pair1748(state, 5, 4));
        state.setA(5, (state.readA(5) +% 2) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x10000013, 0xA809A131 })) {
        // 10000013 a809a131: s4:s2 <- 2 * s2 * s6, X:[A4] <- the old s4 (1755, kits 600, 602), the round before's 1c400018 52373502 ...
        try state.putX(gpa, state.readA(4), s[4] & M24);
        put1748(state, 4, 2, mul1748(s[2], s[6]));
    } else if (wordsEq(bundle, &.{ 0x00000016, 0x82040000, 0xC00748E6 })) {
        // 00000016 82040000 ..: s2 <- s4:s2 + 2 * s3 * s7.
        s[2] = hi1748(pair1748(state, 4, 2) + mul1748(s[3], s[7]));
    } else if (wordsEq(bundle, &.{ 0x1C400018, 0x12373307, 0x63320005, 0xE60701E6 })) {
        // 1c400018 12373307 ..: s2 <- y8(e3), s3 <- -s2, s6 <- 2 * s3 * s6 - s1:s5, e3 += 1, A14 += 1.
        const s3 = neg1610(s[2]);
        const s6 = hi1748(mul1748(s[3], s[6]) - pair1748(state, 1, 5));
        s[2] = y8_1610(state, state.e[3]);
        s[3] = s3;
        s[6] = s6;
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(14, (state.readA(14) +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x80E00019, 0x30043004, 0x04DC0000, 0x06048000 })) {
        // 80e00019 30043004 ..: s7 <- y8(e3), A9 += 1, X:[A14] <- s3 (1755, kit 600; w1[31:28] as 1753's words).
        try state.putX(gpa, state.readA(14), s[3] & M24);
        s[7] = y8_1610(state, state.e[3]);
        state.setA(9, (state.readA(9) +% 1) & 0xFFFF);
    } else return false;
    return true;
}

/// 1611 (kit 468, ck67): a4000017 2002a004 .., 1c400018 52373502 .., 00000002 00002000 .., 00000002 80002028
/// .., 18f001c4 2000f501 .. and 08600019 081f0011 .., word-exact, operands read first, both seed frames, p
/// all 0 / 1, no jump; 1610's y8 / mul / neg.  True when the bundle was one of them.
fn aac1611(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0xA4000017, 0x2002A004, 0xC0004C01 })) {
        // a4000017 2002a004 ..: s3 <- X:[A9], A9 += 1.
        const a9 = state.readA(9);
        s[3] = (state.getX(a9) orelse 0) & M24;
        state.setA(9, (a9 +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x1C400018, 0x52373502, 0x12360004, 0xE60201E4 })) {
        // 1c400018 52373502 ..: s2 <- y8(e3), s4 <- 2 * s1 * s2 - s5:s4, s5 <- -s6, e3 += 1, A4 += 1.
        const s4 = hi1748(mul1748(s[1], s[2]) - pair1748(state, 5, 4));
        const s5 = neg1610(s[6]);
        s[2] = y8_1610(state, state.e[3]);
        s[4] = s4;
        s[5] = s5;
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        state.setA(4, (state.readA(4) +% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x008002E4, 0x001840A8, 0x40120300, 0x09010201 })) {
        // 00000002 00002000 ..: s5 <- X:[A9], s1:s6 <- 2 * s2 * s7 (1759), R3 <- R4 + A8.
        const m = mul1748(s[2], s[7]);
        const r3 = (state.r[4] +% state.readA(8)) & 0xFFFF;
        s[5] = (state.getX(state.readA(9)) orelse 0) & M24;
        put1748(state, 1, 6, m);
        state.r[3] = r3;
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x80002028, 0x00A204A4, 0x08000006, 0x00080200, 0x00C00E00 })) {
        // 00000002 80002028 ..: X:[A4] <- s4 (1755, INFERRED: 10000013 a809a131's store after the loop; 00000002 00002000 .. has none), s2:s4 <- 2 * s2 *
        // s5 (1759), e5 <- e1, A17 <- R3 + A6 (kit 473, ck72: 0x800 on the route, where 18f001c4 2000f501 ..
        // / 98f00004 00000501 .. read it).
        state.setA(17, (state.r[3] +% state.readA(6)) & 0xFFFF);
        // 1761: A16 <- R3 + A13 (0x600, the radix-8 loop's one pointer no word was seen to set).
        // INFERRED: the word and which A holding 0x480 are OPEN.
        state.setA(16, (state.r[3] +% state.readA(13)) & 0xFFFF);
        try state.putX(gpa, state.readA(4), s[4] & M24);
        put1748(state, 2, 4, mul1748(s[2], s[5]));
        state.e[5] = state.e[1];
    } else if (wordsEq(bundle, &.{ 0x18F001C4, 0x2000F501, 0x005004A6, 0x00000011, 0xC8000000, 0x01000D80 })) {
        // 18f001c4 2000f501 ..: s2 <- 2 * s3 * s5 - s1:s6 (1759), s3 <- -s2, e2 <- R3 + 0x1E00, A8 <- A17 - 1 (kit 470).
        const s2 = hi1748(mul1748(s[3], s[5]) - pair1748(state, 1, 6));
        const s3 = neg1610(s[2]);
        s[2] = s2;
        s[3] = s3;
        state.e[2] = (state.r[3] +% 0x1E00) & 0xFFFF;
        state.setA(8, (state.readA(17) -% 1) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x08600019, 0x081F0011, 0x00001A40, 0x64230000 })) {
        // 08600019 081f0011 ..: X:[A4] <- s2 (1780, INFERRED from ck162: silicon's transform has the middle sample),
        // s3 <- 0, e2 <- Y:[e2], A4 <- R7 + A6.
        try state.putX(gpa, state.readA(4), s[2] & M24);
        const a4 = (state.r[7] +% state.readA(6)) & 0xFFFF;
        s[3] = 0;
        state.e[2] = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        state.setA(4, a4);
    } else return false;
    return true;
}

/// 1750 (kit 598): the transform's sums and differences saturate at 24 bits.
fn sat1750(v: i32) u32 {
    return @as(u32, @bitCast(std.math.clamp(v, -0x800000, 0x7FFFFF))) & M24;
}

fn add1613(a: u32, b: u32) u32 {
    return sat1750(sx24(a) + sx24(b));
}

fn sub1613(a: u32, b: u32) u32 {
    return sat1750(sx24(a) - sx24(b));
}

fn incA1613(state: *State, k: u5) void {
    state.setA(k, (state.readA(k) +% 1) & 0xFFFF);
}

/// 1613 (kits 469, 471): 080711f7 d802a011 .., 388729f7 c002a007 .., 2017e9f3 a8018000, 9e000019 400404d4 ..,
/// 8480b1f9 9f680002 .. and 1e000019 40040478 .. (no x17 form), word-exact; operands read first, kit 471's
/// one-bit seeds naming each s operand.  True when the bundle was one of them.
fn aac1613(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    // 1753: these x19 words store X:[A] <- s[w1[31:28]] (read first) at the A they step, as the
    // generic's 9e000019 b0048bf1 .., 1e000019 e0048cd3 .. and 1D5F do.  Silicon: 1D57 left s14 at A6 and 1D63 s12 at A10 (kit 598,
    // cells a later row read back); the others INFERRED from the field, kit 600 to read them.
    if (wordsEq(bundle, &.{ 0x080711F7, 0xD802A011, 0xCA055D40 })) {
        // 080711f7 d802a011 ..: s7 <- X:[A6], e5 -= 1, A2 += 1, p1 <- (new e5 > 0, signed 16; "!= 0" OPEN),
        // s14 <- s2 + s5 (1751: s14 is no part of the readouts; 3805a9f5 a1600301's sum gives it).
        s[14] = add1613(s[2], s[5]);
        s[7] = (state.getX(state.readA(6)) orelse 0) & M24;
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[5]) > 0);
        incA1613(state, 2);
    } else if (wordsEq(bundle, &.{ 0x388729F7, 0xC002A007, 0xDC007401 })) {
        // 388729f7 c002a007 ..: s13 <- X:[A14], A14 += 1, s14 <- s14 - s5 (1751: s13 as 2017e9f3 a8018000's and c886e9f5 a1600102's sums give
        // it, s14 INFERRED from the head, whose bit 23 is set in every difference here).
        s[14] = sub1613(s[14], s[5]);
        s[13] = (state.getX(state.readA(14)) orelse 0) & M24;
        incA1613(state, 14);
    } else if (wordsEq(bundle, &.{ 0x2017E9F3, 0xA8018000 })) {
        // 2017e9f3 a8018000: s15 <- s2 + s13.
        s[15] = add1613(s[2], s[13]);
    } else if (wordsEq(bundle, &.{ 0x9E000019, 0x400404D4, 0x00D20000, 0x00048048 })) {
        // 9e000019 400404d4 ..: X:[A9] <- s4, s4 <- s9 + s13, A9 += 1.
        try state.putX(gpa, state.readA(9), s[4] & M24);
        s[4] = add1613(s[9], s[13]);
        incA1613(state, 9);
    } else if (wordsEq(bundle, &.{ 0x8480B1F9, 0x9F680002, 0x80D40001, 0xC0050000 })) {
        // 8480b1f9 9f680002 ..: s1 <- s1 - s6, A10 += 1, and on p1 (inferred: 080711f7 d802a011 ..'s counter; kit 469 jumped with p all 1,
        // not with p all 0) jumps q + sx11(w1[28:18]). X:[A10] <- s12.
        try state.putX(gpa, state.readA(10), s[12] & M24);
        s[1] = sub1613(s[1], s[6]);
        incA1613(state, 10);
        if (state.p[1] != 0) {
            const f: u32 = (bundle[1] >> 18) & 0x7FF;
            state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
        }
    } else if (wordsEq(bundle, &.{ 0x1E000019, 0x40040478, 0x00E00000, 0x00080008 })) {
        // 1e000019 40040478 ..: X:[A16] <- s4, s4 <- s1 + s7, A16 += 1 (the step seen by ac8491f7 0002a005 ..'s next load).
        try state.putX(gpa, state.readA(16), s[4] & M24);
        incA1613(state, 16);
        s[4] = add1613(s[1], s[7]);
    } else if (wordsEq(bundle, &.{ 0x1E000019, 0x40048472, 0x00C80000, 0x00020008 })) {
        // 1e000019 40048472 .. (kit 472): X:[A4] <- s4, s4 <- s1 - s7, A4 += 1.
        try state.putX(gpa, state.readA(4), s[4] & M24);
        s[4] = sub1613(s[1], s[7]);
        incA1613(state, 4);
    } else return false;
    return true;
}

/// 1614 (kits 469, 471): the s / A writes of ac8491f7 0002a005 .. to 9e000019 b00487a3 ..'s words that x17's
/// generic decodes, applied after it (its other writes kept).  Values from the state before the bundle.
const Patch1614 = struct { s: u5 = 0, sv: u32 = 0, s2: u5 = 0, s2v: u32 = 0, s3: u5 = 0, s3v: u32 = 0, a: u5 = 0, av: u32 = 0, e: u5 = 0, ev: u32 = 0, e2: u5 = 0, e2v: u32 = 0, p: u5 = 0, pv: u8 = 0 };

fn patch1614(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!?Patch1614 {
    const s = &state.s;
    const x = struct {
        fn ld(st: *State, k: u5) u32 {
            return (st.getX(st.readA(k)) orelse 0) & M24;
        }
        fn inc(st: *State, k: u5) u32 {
            return (st.readA(k) +% 1) & 0xFFFF;
        }
    };
    const ey = struct {
        fn y(st: *State, k: u5) u32 {
            return (st.getY(st.e[k]) orelse 0) & 0xFFFF;
        }
    };
    if (bundle.len == 4 and (bundle[0] == 0x01200019 or bundle[0] == 0x81400019) and
        std.mem.eql(u32, bundle[1..4], &.{ 0x0A028001, 0x00003000, 0x60518B02 }))
    {
        // 1763 (kit 588): 01200019 0a028001 ..'s A8 <- A3 + 2 * w3[14:0] (0x1604: the bit-reversed cosine table; the
        // sine is 0x100 below, where 1EE5 steps).  81400019 0a028001 ..'s is INFERRED from the same words.
        return .{ .a = 8, .av = (state.readA(3) +% 2 * (bundle[3] & 0x7FFF)) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x00200019, 0x00045000, 0x104E0000, 0x01D62803 }) or
        wordsEq(bundle, &.{ 0x00200019, 0x00045000, 0x10560000, 0x01D61803 }))
    {
        // 1768 (kit 588): 00200019 00045000 .. sets p2 (R5 0x1010, A12 0x2C0 and 0x160): R<w3[14:11]> >= A<w3[19:15]>,
        // signed, the group just begun against the stage's count (kit 603: 40000005 0, 0x2C0 1, 40000005 1,
        // 0x8000 0 against A12 0x2C0; 00200019 00045000 .., R3, the same).
        return .{ .p = 2, .pv = @intFromBool(sx16(state.r[(bundle[3] >> 11) & 0xF]) >= sx16(state.readA((bundle[3] >> 15) & 0x1F))) };
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002310, 0x00000248, 0x10000000, 0x000A2B18, 0x01C04A00 })) {
        // 1759 (kit 601): 00000002 00002310 ..'s s1:s6 <- 2 * s2 * s4.
        const w: u64 = @bitCast(sat48(mul1748(s[2], s[4])));
        // 1804 (ck166): e2 += R7, the passes scaled so far off the block's shift (s3 is 0xF - 2 at 850198f7
        // 00002006 .. after one; R7 was 0 in the kit).  INFERRED: R7 from w5[25:22].
        return .{ .s = 1, .sv = @truncate((w >> 24) & M24), .s2 = 6, .s2v = @truncate(w & M24), .e = 2, .ev = (state.e[2] +% state.r[7]) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x80829DF8, 0x50243007, 0x0600018D, 0x4CC78000 })) {
        // 1758 (kit 601): 80829df8 50243007 ..'s A12 <- A13 + rev(A15 + 1).
        return .{ .a = 12, .av = (state.readA(13) +% rev1758((state.readA(15) +% 1) & 0xFFFF, state.r[6])) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x0C224850, 0x44160000 })) {
        // 1814 (kit 616): 0c224850 44160000's A1 and e4 <- Y:[e2], the window count (0x12A5: 8 for short
        // ones).
        const v = ey.y(state, 2);
        return .{ .a = 1, .av = v, .e = 4, .ev = v };
    } else if (wordsEq(bundle, &.{ 0x1F6009D7, 0x00050400, 0x46000006 })) {
        // 1815 (kits 616, 617): 1f6009d7 00050400 ..'s e5 <- s3 (max_sfb), p1 <- R3 >= e4: one window has
        // nothing to group (e4 1, 2, 4, 8 against R3 1; R3 0xE and 0x3003 against 0x1040).  INFERRED: e4, not
        // A1, which holds the same count, and a signed compare.
        return .{ .e = 5, .ev = s[3] & 0xFFFF, .p = 1, .pv = @intFromBool(sx16(state.r[3]) >= sx16(state.e[4])) };
    } else if (wordsEq(bundle, &.{ 0x00000817, 0x30004008, 0x4001C400 })) {
        // 1816 (kit 617): 00000817 30004008 ..'s e4 <- e4 - 1, p1 <- (new e4 > 0), signed: windows left.
        const left = (state.e[4] -% 1) & 0xFFFF;
        return .{ .e = 4, .ev = left, .p = 1, .pv = @intFromBool(sx16(left) > 0) };
    } else if (wordsEq(bundle, &.{ 0x00040450, 0x40174000 })) {
        // 1817 (kits 616, 617): 00040450 40174000's store steps e2 by 1: the next group's first window.
        return .{ .e = 2, .ev = (state.e[2] +% 1) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x50A6A004, 0x0002A503, 0x000000C2, 0x00500000, 0x00000000, 0x41000000 })) {
        // 1824 (kit 620): 50a6a004 0002a503 ..'s e6 <- old R10 + 0x14D4, the group's length cell.
        return .{ .e = 6, .ev = (state.r[10] +% 0x14D4) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x00823A96, 0x01050105, 0x80000100 })) {
        // 1820 (kit 619, ck174): 00823a96 01050105 ..'s e10 <- #head[20:5] = 0x11D4, the scaled band edges,
        // beside the generic's s4.
        return .{ .e = 10, .ev = 0x11D4 };
    } else if (wordsEq(bundle, &.{ 0x00000019, 0x0002A370, 0x22000082, 0xD4000900 })) {
        // 1821 (kit 619): 00000019 0002a370 ..'s e14 <- R1 + e10 (0x40A1, 0x1A51) beside its R2 <- s1 * s4.
        return .{ .e = 14, .ev = (state.r[1] +% state.e[10]) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x00000018, 0x00040180, 0xD8F00774, 0x9C000000 })) {
        // 1822 (kit 619): 00000018 00040180 .. sets p11, 00800016 00b70158 ..'s jump, from p all 0.
        // INFERRED: p11 <- (new e7 > 0), e7 being the band count the word steps down.
        return .{ .p = 11, .pv = @intFromBool(sx16((state.e[7] -% 1) & 0xFFFF) > 0) };
    } else if (wordsEq(bundle, &.{ 0x9C000016, 0x00000800, 0x86000004 })) {
        // 1760: 9c000016 00000800 ..'s e1 <- s3 beside its R1 <- s3.  INFERRED: silicon's Y:[0x14ED] holds the block's
        // headroom, which 44200027's s1 <- e1 carries there; kit 437's readout has no e1.
        return .{ .e = 1, .ev = s[3] & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x850198F7, 0x00002006, 0xC4500000 })) {
        // 1759 (kit 601): 850198f7 00002006 ..'s A13 <- A1 (0xD00; A12 held it too: A1 INFERRED, A12 having left it
        // when the route gets here).
        return .{ .a = 13, .av = state.readA(1) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x10000016, 0x9C040022, 0x21FFD601 })) {
        // 1758 (kit 598): 10000016 9c040022 ..'s s6:s1 <- 2 * s1 * s7, its jump the generic's.
        const w: u64 = @bitCast(sat48(mul1748(s[1], s[7])));
        return .{ .s = 6, .sv = @truncate((w >> 24) & M24), .s2 = 1, .s2v = @truncate(w & M24) };
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x000C156A, 0x00000006, 0x00142B38, 0x00004200 })) {
        // 1752 (kit 598): 00000002 00002000 ..'s s10:s6 <- 2 * s5 * s11 (1748), s7 <- X:[A10].
        const w: u64 = @bitCast(sat48(mul1748(s[5], s[11])));
        return .{ .s = 10, .sv = @truncate((w >> 24) & M24), .s2 = 6, .s2v = @truncate(w & M24), .s3 = 7, .s3v = x.ld(state, 10) };
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x00081368, 0x00000004, 0x000E2B38, 0x00004200 })) {
        // 1802 (kit 601): 00000002 00002000 .. to 98154899 40000002 .., the pass scaled by 4, are 00000002
        // 00002000 .. to 9e000019 90040975 .. with other registers and each sum and difference a rounded
        // quarter.  00000002 00002000 ..'s s9:s6 <- 2 * s4 * s11, s7 <- X:[A7].
        const w: u64 = @bitCast(sat48(mul1748(s[4], s[11])));
        return .{ .s = 9, .sv = @truncate((w >> 24) & M24), .s2 = 6, .s2v = @truncate(w & M24), .s3 = 7, .s3v = x.ld(state, 7) };
    } else if (wordsEq(bundle, &.{ 0x80000003, 0x2000F002, 0x0156122B, 0x00000008, 0x00002830, 0x00040C02 })) {
        // 80000003 2000f002 ..'s s9 <- 2 * s1 * s5 - s9:s6, s6 <- X:[A10].
        return .{ .s = 9, .sv = hi1748(mul1748(s[1], s[5]) - pair1748(state, 9, 6)), .s2 = 6, .s2v = x.ld(state, 10) };
    } else if (wordsEq(bundle, &.{ 0x00000082, 0x40002000, 0x000C196B, 0x00000006, 0x9E4C0580, 0x0000064A })) {
        // 00000082 40002000 ..'s s10 <- (s7 - s9) / 4, s12:s11 <- 2 * s5 * s11.
        const w: u64 = @bitCast(sat48(mul1748(s[5], s[11])));
        return .{ .s = 10, .sv = quarter1802(sx24(s[7]) - sx24(s[9])), .s2 = 12, .s2v = @truncate((w >> 24) & M24), .s3 = 11, .s3v = @truncate(w & M24) };
    } else if (wordsEq(bundle, &.{ 0x98154899, 0x40000002, 0x20D40001, 0xC0050000 })) {
        // 98154899 40000002 ..'s s10 <- (s6 + s9) / 4, A10 += 1.
        return .{ .s = 10, .sv = quarter1802(sx24(s[6]) + sx24(s[9])), .a = 10, .av = x.inc(state, 10) };
    } else if (wordsEq(bundle, &.{ 0x14B20970, 0x84004000 })) {
        // 1801: 14b20970 84004000, s4 <- s5 - s1, sets p2 when no scaling is due (s4 <= 0), so 49e000ab skips
        // the count in R7 (silicon's R7 at packet 4's 850198f7 00002006 .. is -2, one scaled pass; INFERRED).
        return .{ .p = 2, .pv = @intFromBool(sx24(s[5]) - sx24(s[1]) <= 0) };
    } else if (wordsEq(bundle, &.{ 0xC0000003, 0x4000F002, 0x014E1429, 0x00000008, 0x00002830, 0x00040C02 })) {
        // 1752: c0000003 4000f002 ..'s s10 <- 2 * s1 * s4 - s10:s6, s6 <- X:[A11].
        return .{ .s = 10, .sv = hi1748(mul1748(s[1], s[4]) - pair1748(state, 10, 6)), .s2 = 6, .s2v = x.ld(state, 11) };
    } else if (wordsEq(bundle, &.{ 0x000001E2, 0x20002000, 0x00081969, 0x00000004, 0x5E880580, 0x00000642 })) {
        // 1752: 000001e2 20002000 ..'s s9 <- s7 - s10 (1750), s12:s11 <- 2 * s4 * s11.
        const w: u64 = @bitCast(sat48(mul1748(s[4], s[11])));
        return .{ .s = 9, .sv = sub1613(s[7], s[10]), .s2 = 12, .s2v = @truncate((w >> 24) & M24), .s3 = 11, .s3v = @truncate(w & M24) };
    } else if (wordsEq(bundle, &.{ 0x9E000019, 0x90040975, 0x00D60000, 0x00058030 })) {
        // 1752: 9e000019 90040975 ..'s s9 <- s6 + s7 (1750), A11 += 1.
        return .{ .s = 9, .sv = add1613(s[6], s[7]), .a = 11, .av = x.inc(state, 11) };
    } else if (wordsEq(bundle, &.{ 0x0884C804, 0x20000501, 0x00020000, 0x10000000, 0x00020000, 0x03C40000 })) {
        // 1629 (kit 488, ck91): 0884c804 20000501 ..'s R1 + #0x1099 lands in e2 (the generic's e3 kept), and
        // A1 <- Y:[old e2].
        return .{ .e = 3, .ev = state.e[3], .e2 = 2, .e2v = (state.r[1] +% 0x1099) & 0xFFFF, .a = 1, .av = ey.y(state, 2) };
    } else if (wordsEq(bundle, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 })) {
        // 1629: 88a73804 00c80508 ..'s R1 + #0x14E7 lands in e1 (e3 kept), and A2 <- Y:[old e1]. 1805: on p1 it jumps q +
        // w1[28:18], the windowed overlap-add, which returns to 40229086 (kit 488's chain and kit 489's
        // p-all-1 row never reached their dumps; packet 4's samples hold the overlap).
        return .{ .e = 3, .ev = state.e[3], .e2 = 1, .e2v = (state.r[1] +% 0x14E7) & 0xFFFF, .a = 2, .av = ey.y(state, 1) };
    } else if (wordsEq(bundle, &.{ 0x00100002, 0x0000A288, 0x40000224, 0x00100000, 0x00082810, 0xC4824A00 })) {
        // 1810: 00100002 0000a288 ..'s e1 <- #head[20:11], the pass's length (0x200), as the generic does for 00100002 0000a008 ... INFERRED:
        // 040091c3 00000000 .. makes it e3's 0x1FF, the rounds silicon ran (ck173's 1b24).
        return .{ .e = 1, .ev = (bundle[0] >> 11) & 0x3FF };
    } else if (wordsEq(bundle, &.{ 0x100C4252, 0xA2721D12 }) or wordsEq(bundle, &.{ 0x840C2252, 0xA2709D10 }) or
        wordsEq(bundle, &.{ 0x04AC2252, 0xA2711D11 }))
    {
        // 1810 (kit 615): the overlap-add's loops count in e3: 100c4252 a2721d12, 840c2252 a2709d10, 04ac2252 a2711d11 and 1B91 do e3 -= 1,
        // p1 <- the new e3 != 0 (0x1A00 ran 0x1A00 rounds).
        const n = (state.e[3] -% 1) & 0xFFFF;
        return .{ .e = 3, .ev = n, .p = 1, .pv = @intFromBool(n != 0) };
    } else if (wordsEq(bundle, &.{ 0x040091D5, 0xA0098800 }) or wordsEq(bundle, &.{ 0x048091D5, 0xA0098800 })) {
        // 1810 (kit 615): 040091d5 a0098800, 040091d5 a0098800 and 1B8F set the count, e3 <- e1 - 1.
        return .{ .e = 3, .ev = (state.e[1] -% 1) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x0CA2A013, 0x20000401 })) {
        return .{ .a = 2, .av = state.readA(3) }; // 1808: 0ca2a013 20000401's A2 <- A3
    } else if (wordsEq(bundle, &.{ 0x040091C3, 0x00000000, 0x01400000, 0x80800C03, 0x03FE0001, 0x00100100 })) {
        // 1808: 040091c3 00000000 ..'s A3 += w4[31:17]; 1810 (kit 615): e3 <- e1 - 1, the first loop's count.
        return .{ .a = 3, .av = (state.readA(3) +% 0x1FF) & 0xFFFF, .e = 3, .ev = (state.e[1] -% 1) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x30003004, 0x00000502, 0x00180000, 0x0000000C, 0x00082828, 0x01404000 })) {
        // 1653 (kit 513): 1350's R6 + 6 goes to e4, not e1 (e1 kept); s5 <- X:[A4], A12 += 1.
        return .{ .e = 4, .ev = (state.r[6] +% 6) & 0xFFFF, .e2 = 1, .e2v = state.e[1], .s = 5, .sv = x.ld(state, 4), .a = 12, .av = x.inc(state, 12) };
    } else if (wordsEq(bundle, &.{ 0x001FF820, 0x00000020, 0x00300194, 0x00400080, 0x0012E080, 0x06000032, 0x0060507A })) {
        // 1653 (kit 513): 1356's s5 <- X:[A12], e4 <- 0x3FF (both frames), A4 += 1.
        return .{ .s = 5, .sv = x.ld(state, 12), .e = 4, .ev = 0x3FF, .a = 4, .av = x.inc(state, 4) };
    } else if (wordsEq(bundle, &.{ 0x00000062, 0x00000040, 0x00180000, 0x0200000C, 0x1C08283A, 0x80024AA0 })) {
        // 1653 (kit 513): 00000062 00000040 .. also e4 -= 1 and e8 <- old s7[23:8] (7 / 3 from 0x723 / 0x391).
        return .{ .e = 4, .ev = (state.e[4] -% 1) & 0xFFFF, .e2 = 8, .e2v = (s[7] >> 8) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x08E10010, 0x62460000 })) {
        // 1652 (kit 512): 1339's A4 is Y:[e1] (0xA01 / 0xD01), not the generic's 0x800; s7 0x800 is.
        return .{ .a = 4, .av = ey.y(state, 1) };
    } else if (wordsEq(bundle, &.{ 0x00001000, 0x02C80000, 0x00300000, 0x00C00003, 0x60A20080, 0x00000012, 0x00006502 })) {
        // 1652 (kit 512): 00001000 02c80000 .. also A12 <- Y:[e4] (0xA04 / 0xD04) and s5 <- X:[old A12] (0xE000C).
        return .{ .a = 12, .av = ey.y(state, 4), .s = 5, .sv = x.ld(state, 12) };
    } else if (wordsEq(bundle, &.{ 0xB0040004, 0x0002A500, 0x004800CA, 0x00300004, 0x00000000, 0x41000000 })) {
        // 1652 (kit 512): 1347 also e1 <- old R6 + 0x80 (0x3086 / 0x11E6) and A4 -= 1.
        return .{ .e = 1, .ev = (state.r[6] +% 0x80) & 0xFFFF, .a = 4, .av = (state.readA(4) -% 1) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x00E5DB19, 0x01442000, 0x3B000000, 0x01D5B001 })) {
        // 1645 (kits 504..506, 510, ck104), 1651 (ck105, ck111): 1325's p7 <- i16(R6) >= i16(A11):
        // the A frame's A11 = 0x2B0 fits every constant bound the kits found (0x100 -> 0, 0x500 ->
        // 1), the B frame's 0x158 its 0x1166 -> 1, and the route's A11 = 2 gives pass 1 (R6 1) 0
        // and pass 2 (R6 2) 1, where silicon leaves.  The operand is INFERRED (A11 not varied).
        // s7 <- R6, e4 <- 0x2ED8 are the generic's.
        const r6: i16 = @bitCast(@as(u16, @truncate(state.r[6])));
        const a11: i16 = @bitCast(@as(u16, @truncate(state.readA(11))));
        return .{ .p = 7, .pv = @intFromBool(r6 >= a11) };
    } else if (wordsEq(bundle, &.{ 0x22000019, 0x00064214, 0x884B2008, 0x25E08002 })) {
        // 1629, 1630, 1632: 22000019 00064214 ..'s p1 <- !p1 (kits 488..490 set it from 0 whatever Y:[e2], e2 or
        // e3; the route's p1 1 came out 0 at ck91).  INFERRED; e1 <- R1 + #0x1096 is the generic's.
        return .{ .p = 1, .pv = @intFromBool(state.p[1] == 0) };
    } else if (wordsEq(bundle, &.{ 0xAC8491F7, 0x0002A005, 0xCA006802 })) {
        // ac8491f7 0002a005 ..: s9 <- s5 - s2, A11 += 1; 1654 (kits 515, 516, ck114, ck115): s10 <- X:[A16] (A16
        // aimed at a plant reads it back; unset, the loader's A16 gave kits 469 / 514 / 515 their
        // fixed 0xFFBF8F / 0xFFDC0F; the route's reads 0).
        return .{ .s = 9, .sv = sub1613(s[5], s[2]), .s2 = 10, .s2v = x.ld(state, 16), .a = 11, .av = x.inc(state, 11) };
    } else if (wordsEq(bundle, &.{ 0x5C02D1F5, 0xA1600082 })) {
        // 5c02d1f5 a1600082: s1 <- X:[A9], s5 <- s7 + s10.
        return .{ .s = 1, .sv = x.ld(state, 9), .s2 = 5, .s2v = add1613(s[7], s[10]) };
    } else if (wordsEq(bundle, &.{ 0x3805A9F5, 0xA1600301 })) {
        // 3805a9f5 a1600301: s6 <- X:[A4], s11 <- s5 + s14.
        return .{ .s = 6, .sv = x.ld(state, 4), .s2 = 11, .s2v = add1613(s[5], s[14]) };
    } else if (wordsEq(bundle, &.{ 0xC40631F5, 0xA1600101 })) {
        // c40631f5 a1600101: s2 <- X:[A7], s12 <- s1 + s6.
        return .{ .s = 2, .sv = x.ld(state, 7), .s2 = 12, .s2v = add1613(s[1], s[6]) };
    } else if (wordsEq(bundle, &.{ 0x200279F7, 0x4002A004, 0xD8005400 })) {
        // 200279f7 4002a004 ..: s4 <- s12 + s15, s5 <- X:[A2], A8 += 1; X:[A8] <- s4 (1753, INFERRED: the
        // round before's 1e000019 40048472 ..).
        try state.putX(gpa, state.readA(8), s[4] & M24);
        return .{ .s = 4, .sv = add1613(s[12], s[15]), .s2 = 5, .s2v = x.ld(state, 2), .a = 8, .av = x.inc(state, 8) };
    } else if (wordsEq(bundle, &.{ 0xC886E9F5, 0xA1600102 })) {
        // c886e9f5 a1600102: s2 <- X:[A11], s13 <- s2 - s13 (1751).
        return .{ .s = 2, .sv = x.ld(state, 11), .s2 = 13, .s2v = sub1613(s[2], s[13]) };
    } else if (wordsEq(bundle, &.{ 0x9E000019, 0xB0048BF1, 0x00C60000, 0x00018060 })) {
        // 9e000019 b0048bf1 ..: s11 <- s12 - s15, A3 += 1.
        return .{ .s = 11, .sv = sub1613(s[12], s[15]), .a = 3, .av = x.inc(state, 3) };
    } else if (wordsEq(bundle, &.{ 0x1E000019, 0xE0048CD3, 0x00CC0000, 0x00030048 })) {
        // 1e000019 e0048cd3 ..: s12 <- s9 - s13, A6 += 1.
        return .{ .s = 12, .sv = sub1613(s[9], s[13]), .a = 6, .av = x.inc(state, 6) };
    } else if (wordsEq(bundle, &.{ 0x9E000019, 0xB00487A3, 0x00CE0000, 0x00038038 })) {
        // 9e000019 b00487a3 ..: s7 <- s7 - s10, A7 += 1.
        return .{ .s = 7, .sv = sub1613(s[7], s[10]), .a = 7, .av = x.inc(state, 7) };
    } else if (wordsEq(bundle, &.{ 0x000009C2, 0x80000028, 0x00040000, 0x00200000, 0x20103040, 0x80060680 })) {
        // 000009c2 80000028 .. (kit 472): e5 <- s8, A2 <- s8, s8 <- 1 (every seed frame; the generic's R4 <- s8 is right).
        return .{ .s = 8, .sv = 1, .a = 2, .av = s[8] & 0xFFFF, .e = 5, .ev = s[8] & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x98A80019, 0x00004500, 0x0840220A, 0x80000000 })) {
        // 1457 (1616, kit 476): e1 <- R3 + 0x1500.
        return .{ .e = 1, .ev = (state.r[3] +% 0x1500) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x8001DFF6, 0x00040003, 0xC0050424 })) {
        // 8001dff6 00040003 .. (1616): A7 <- #head[20:5] (0xEFF).
        return .{ .a = 7, .av = (bundle[0] >> 5) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0x30100019, 0xA6213500, 0x11803000, 0x4B508001 })) {
        // 1466 (1616): s2 <- y8(e5) (the generic kept Y[7:0]).
        return .{ .s = 2, .sv = y8_1610(state, state.e[5]) };
    } else if (wordsEq(bundle, &.{ 0x00202019, 0x00345003, 0x014E0000, 0x00030002 })) {
        // 00202019 00345003 .. (1616): A6 += 1.
        return .{ .a = 6, .av = x.inc(state, 6) };
    } else if (wordsEq(bundle, &.{ 0x42400019, 0x08028000, 0x00003000, 0x61508001 })) {
        // 42400019 08028000 .. (1616): s2 <- X:[A1] (before its A1 -= 2).
        return .{ .s = 2, .sv = x.ld(state, 1) };
    } else if (wordsEq(bundle, &.{ 0x50000016, 0x8941A202, 0xA0A00148 })) {
        // 1481 (1616): s1 <- y8(e5), e5 += 1; 1754 (kit 598): s2 <- 2 * s1 * s2's high half (cut or
        // rounded OPEN: both products measured end below a half).
        return .{ .s = 1, .sv = y8_1610(state, state.e[5]), .s2 = 2, .s2v = hi1748(mul1748(s[1], s[2])), .e = 5, .ev = (state.e[5] +% 1) & 0xFFFF };
    } else if (wordsEq(bundle, &.{ 0xC0800019, 0x09C28001, 0x00003000, 0x60538001 })) {
        // c0800019 09c28001 .. (1616): s4 <- X:[A7], A7 += 2.
        return .{ .s = 4, .sv = x.ld(state, 7), .a = 7, .av = (state.readA(7) +% 2) & 0xFFFF };
    } else if (bundle.len == 2 and (bundle[0] == 0x40800010 or bundle[0] == 0x80800010) and bundle[1] & ~@as(u32, 7) == 0x61640000) {
        // 40800010 61640000 (1616): s4 <- X:[A1]; 1770: A<{S[2:0], h[31:30]}>, 1673's A5 and 80800010 61640000's / 80800010 61640000's A2.
        return .{ .s = 4, .sv = x.ld(state, @intCast(((bundle[1] & 7) << 2) | (bundle[0] >> 30))) };
    } else if (wordsEq(bundle, &.{ 0x1C000019, 0x10048141, 0x00C40000, 0x00010010 }) or
        wordsEq(bundle, &.{ 0x9C000019, 0x10048141, 0x00C60000, 0x00018010 }))
    {
        // 1513 (mk363): 1677's A2 += 1, 9c000019 10048141 ..'s and 1743's A3 += 1.  1771 (INFERRED, 9e000019 b0048bf1 ..'s fields): X:[A]
        // <- s1 (w1[31:28], 1753), the pair's sum, and s1 <- s2 - s4, its difference.
        const k: u5 = @intCast((bundle[3] >> 15) & 0x1F);
        try state.putX(gpa, state.readA(k), s[1] & M24);
        return .{ .s = 1, .sv = sub1613(s[2], s[4]), .a = k, .av = x.inc(state, k) };
    } else if (wordsEq(bundle, &.{ 0x18E00019, 0x08028003, 0x00003000, 0x61560001 })) {
        // 18e00019 08028003 .. (1616): s7 <- X:[A12] (before its A12 -= 2).
        return .{ .s = 7, .sv = x.ld(state, 12) };
    }
    return null;
}

/// 1616 (kits 475, 476): 0040000f a1008000, 070081c3 00000128 .., 9c01a038 02570103 .., 00200019 12543003 ..,
/// 0x1490, 0x1495 and 0x14AB, word-exact, operands read first, under kit 463's A / B frames and kit 471's
/// one-bit seeds; y8 is 1610's. True when the bundle was one of them. 1643 (kit 501): 02c00058 00046562 .. s5
/// <- sat24((s6 + s7) << 6) (00000036 16664000 ..'s form; fact 491's 0x4340 was its low 16 bits), s6 <- 2, A4
/// += 1, and Y:[e1] <- the old s5 (491).
fn aac1643(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    if (!wordsEq(bundle, &.{ 0x02C00058, 0x00046562, 0x00670005, 0xE2023000 })) return false;
    const s5 = state.s[5];
    state.s[5] = satShl6_1641(state.s[6], state.s[7]);
    state.s[6] = 2;
    incA1613(state, 4);
    try state.putY(gpa, state.e[1], s5);
    return true;
}

/// 1676 (kit 548): the output copy loop's stores, Y:[e1] <- s5 then e1 += 1.  02e00016 02185560 .. and
/// 02e00016 02145560 .. also do s5 <- sat24((s6 + s7) << 6) and s7 <- X:[A12], operands read first; dc333031
/// 20240305's other writes are 1666's.
fn copyLoop1676(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const both = wordsEq(bundle, &.{ 0x02E00016, 0x02185560, 0xEE28AC60 }) or
        wordsEq(bundle, &.{ 0x02E00016, 0x02145560, 0xEE2DAC65 });
    if (!both and !wordsEq(bundle, &.{ 0xDC333031, 0x20240305 })) return;
    state.putY(gpa, state.e[1], state.s[5] & 0xFFFF) catch return RunError.OutOfMemory;
    if (!both) return;
    state.e[1] = (state.e[1] +% 1) & 0xFFFF;
    state.s[5] = satShl6_1641(state.s[6], state.s[7]);
    state.s[7] = (state.getX(state.readA(12)) orelse 0) & M24;
}

/// 1631, 1794 (pkt_k1, pkt_k4, ck91): 0045d0b9 48010008 .. / 0045d0d9 48010008 .. / 0045d079 48010008 .. /
/// 0045d099 48010008 .. are a chain of saves: Y:[e1] <- s2, s2 <- A<w3[19:15]> (A2 / A3 / A5 / A4), e1 <-
/// #head[20:5] (0x2E85 / 0x2E86 / 0x2E83 / 0x2E84), so each word stores what the one before it loaded.
/// INFERRED from the packets' end states, no kit.
fn aac1631(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    if (bundle.len != 4 or bundle[1] != 0x48010008 or bundle[2] != 0x00004202) return false;
    switch (bundle[0]) {
        0x0045D0B9, 0x0045D0D9, 0x0045D079, 0x0045D099 => {},
        else => return false,
    }
    switch (bundle[3]) {
        0x62510000, 0x62518000, 0x62528000, 0x62520000 => {},
        else => return false,
    }
    const k: u5 = @intCast((bundle[3] >> 15) & 0x1F);
    const v = state.readA(k) & 0xFFFF;
    state.putY(gpa, state.e[1], state.s[2] & 0xFFFF) catch return RunError.OutOfMemory;
    state.s[2] = v;
    state.e[1] = (bundle[0] >> 5) & 0xFFFF;
    return true;
}

/// 1641 / 1643: sat24((a + b) << 6), a and b signed 24-bit (the negative clamp INFERRED).
fn satShl6_1641(a: u32, b: u32) u32 {
    const sum: i64 = @as(i64, sx24(a)) + sx24(b);
    const v = std.math.clamp(sum * 64, -0x800000, 0x7FFFFF);
    return @intCast(@as(u64, @bitCast(v)) & M24);
}

fn aac1616(gpa: std.mem.Allocator, state: *State, bundle: []const u32) std.mem.Allocator.Error!bool {
    const s = &state.s;
    if (wordsEq(bundle, &.{ 0x1C000015, 0x2CE383B8 })) {
        // 1638 (kit 495), 1646 (kit 506): 132B p6 <- !p7, nothing else (single-p rows: only p7 in
        // gives 0).
        state.p[6] = @intFromBool(state.p[7] == 0);
    } else if (wordsEq(bundle, &.{ 0x00000036, 0x16664000, 0x6A00202C })) {
        // 1641 (kits 498, 499): 1363 s6 <- (s6 + s5) << 6, saturating (0x7FFFFF seen; the
        // negative clamp is INFERRED), and s5 <- e8; operands read first.
        state.s[6] = satShl6_1641(state.s[6], state.s[5]);
        state.s[5] = state.e[8];
    } else if (wordsEq(bundle, &.{ 0x06C00056, 0x00856000, 0xEC350085 })) {
        // 1641 (kits 498, 499): 1366 e8 <- old s6[23:8], s6 <- 2.
        state.e[8] = @intCast((state.s[6] >> 8) & 0xFFFF);
        state.s[6] = 2;
    } else if (wordsEq(bundle, &.{ 0x02E00016, 0x02185560, 0xEE28AC60 })) {
        // 1642 (kit 500): 1369 is the same long END as 8021a016 02185000 .. (9 / 8 sled cells at o0 / o1);
        // its other writes are copyLoop1676's.
        state.end_pending = true;
        state.end_long = true;
    } else if (wordsEq(bundle, &.{ 0x06A00016, 0x00040004, 0x8A000105 }) or wordsEq(bundle, &.{ 0x06A00016, 0x00B40034, 0x8BFFF105 })) {
        // 1643 (kit 501): 136C s5 <- e8, e8 <- old s5[23:8] (06c00056 00856000 ..'s form, s5 / e8).  1655,
        // 1656: 1377 does the same writes (kit 501).  1676 (kit 548, ck131; 1665 void): it is the output copy
        // loop's branch, to q - 8 (02c00058 00046562 ..) on p6 after its two slots, and either way it cancels
        // 02e00016 02185560 ..'s long-END stop.
        if (bundle[1] == 0x00B40034) {
            state.shadow_jr = .not_taken;
            if (state.p[6] != 0) state.pending_jmp_offset = -8;
        }
        const s5 = state.s[5];
        state.s[5] = state.e[8];
        state.e[8] = @intCast((s5 >> 8) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00E00018, 0x08428066, 0x0002A451, 0x02060000 })) {
        // 1643 (kit 501): 1373 s7 <- X:[A4], e1 += 1, e4 -= 1, A12 += 1; 1676 (kit 548): p6 <- (new e4 > 0),
        // signed 16-bit as 00200019 12543003 ..'s (kit 501's frames had it true).
        state.s[7] = (state.getX(state.readA(4)) orelse 0) & M24;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.e[4] = (state.e[4] -% 1) & 0xFFFF;
        incA1613(state, 12);
        state.p[6] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[4])))) > 0);
    } else if (wordsEq(bundle, &.{ 0x00C00056, 0x08046002, 0x40000000 })) {
        // 1640 (kit 497): 134D s6 <- 2, A4 += 1; p untouched, no jump.
        state.s[6] = 2;
        incA1613(state, 4);
    } else if (wordsEq(bundle, &.{ 0x80000019, 0xFFE80002, 0x80C80000, 0xC0050003 })) {
        // 1632 (kit 490), 1635 (ck97): 14C7 A4 <- A10 + 1, and an x03-style jr on p7 to q + sx11(w1[28:18])
        // (1619's field): the route's e8 loop.  Kit 490's p-all-1 "writes" were that jump re-running the
        // kit's own prefix.  1755 (kit 600): X:[A10] <- s7.
        const a10 = state.readA(10);
        try state.putX(gpa, a10, state.s[7] & M24);
        state.setA(4, (a10 +% 1) & 0xFFFF);
        jump1619(state, bundle, 7);
    } else if (wordsEq(bundle, &.{ 0xC0000010, 0x28B87F8D })) {
        // 1632 (kit 490), 1633 (ck94), 1798: 14D1 leaves whatever p holds, not by a return, for 59e0014b,
        // whose jump on p6 skips 1ae0000c .. 40400688 (packets 0 to 3: ck101, ck102 and mk90 miss them) or
        // runs them (packet 4, p6 = 0: A4, e4 and R3 at b0003017 28000580 .. are theirs, ck167).
        state.pending_jmp_offset = 0x1308 - 0x14D1;
        // 1644 (ck104): s7 is 0 at b0003017 28000580 .. (c0000010 28b87f8d's delay bundles are nops).
        state.s[7] = 0;
    } else if (wordsEq(bundle, &.{ 0x0C000017, 0x4002A002, 0xC0504800 })) {
        // 1630 (kit 489): 1ACB s2 <- X:[A2], A4 <- A3 (frames A / B, p 0 / 1; no jump).
        const a3 = state.readA(3);
        s[2] = (state.getX(state.readA(2)) orelse 0) & M24;
        state.setA(4, a3);
    } else if (wordsEq(bundle, &.{ 0x0040000F, 0xA1008000 })) {
        // 0040000f a1008000: s2 <- y8(e1).
        s[2] = y8_1610(state, state.e[1]);
    } else if (wordsEq(bundle, &.{ 0x070081C3, 0x00000128, 0x014C0000, 0x08001004, 0x04000000, 0x00100100 })) {
        // 1460: s1 <- -s1, e5 <- e1 + 1, A4 <- A4 + 0x200, A6 <- A4.
        const a4 = state.readA(4);
        s[1] = neg1610(s[1]);
        state.e[5] = (state.e[1] +% 1) & 0xFFFF;
        state.setA(4, (a4 +% 0x200) & 0xFFFF);
        state.setA(6, a4);
    } else if (wordsEq(bundle, &.{ 0x9C01A038, 0x02570103, 0x00910330, 0xEA000000 })) {
        // 1475: s1 <- -s1, e3 -= 1, e5 += 1, A7 <- #head[20:5] (0xD01).
        s[1] = neg1610(s[1]);
        state.e[3] = (state.e[3] -% 1) & 0xFFFF;
        state.e[5] = (state.e[5] +% 1) & 0xFFFF;
        state.setA(7, (bundle[0] >> 5) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00200019, 0x12543003, 0x3ECC0330, 0x0A030000 })) {
        // 1479: s1 <- y8(e5), e3 -= 1, e5 += 1, A6 += 1, p7 <- (new e3 > 0), signed 16-bit (1622,
        // kits 481, 482: any Y:[e5] gave p7 1; e3 1 / 0 / 0x8001 gave 0, 0x8000 gave 1).  1755 (kit 600): X:[A6] <- the old s1.
        try state.putX(gpa, state.readA(6), s[1] & M24);
        const y = (state.getY(state.e[5]) orelse 0) & 0xFFFF;
        s[1] = (y << 8) & M24;
        state.e[3] = (state.e[3] -% 1) & 0xFFFF;
        state.p[7] = @intFromBool(@as(i16, @bitCast(@as(u16, @truncate(state.e[3])))) > 0);
        state.e[5] = (state.e[5] +% 1) & 0xFFFF;
        incA1613(state, 6);
    } else if (wordsEq(bundle, &.{ 0x8040200F, 0xA3708019 })) {
        // 1490: s2 <- y8(e1), e3 <- 0x100; the loop's last product goes to X:[A6] as 1479's do (INFERRED:
        // silicon's X:0x67F / 0xA7F after packet 3 is the product, not the transform's value).
        try state.putX(gpa, state.readA(6), s[1] & M24);
        s[2] = y8_1610(state, state.e[1]);
        state.e[3] = 0x100;
    } else if (wordsEq(bundle, &.{ 0x00000003, 0x0000A118, 0x01400224, 0x89801C07, 0x00041810, 0x00300100 })) {
        // 1495: s1 <- 2 * s1 * s2 rounded (1759, kit 601), s2 <- y8(e1), e3 <- e1 + 1, A7 += 2; 1628 (kit
        // 487, ck89): also e1 <- old e3 - 1, the loop count of 40000003 00000000 .. (passes = old e3 - 1
        // whatever e1 was).
        s[1] = hi1748(mul1748(s[1], s[2]));
        s[2] = y8_1610(state, state.e[1]);
        const e1_1495 = state.e[1];
        state.e[1] = (state.e[3] -% 1) & 0xFFFF;
        state.e[3] = (e1_1495 +% 1) & 0xFFFF;
        state.setA(7, (state.readA(7) +% 2) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x2000A118, 0x00080284, 0x18000004, 0x00081810, 0x00001E00 })) {
        // 00000002 2000a118 ..: s1 <- 2 * s2 * s4 rounded (1754, kit 598), s2 <- y8(e3), e3 += 1, A4 += 1, X:[A4] <-
        // the old s1 (1755, kit 600).
        try state.putX(gpa, state.readA(4), s[1] & M24);
        s[1] = hi1748(mul1748(s[2], s[4]));
        s[2] = y8_1610(state, state.e[3]);
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        incA1613(state, 4);
    } else if (wordsEq(bundle, &.{ 0xB0A80001, 0x0000A500, 0xA8000000, 0x005000E8, 0x00040000, 0x00000900, 0x21010000 })) {
        // 1617 (kit 475): b0a80001 0000a500 .. ends the program like 759's END: s1 <- 0, then two more
        // bundles run on and it halts (18 bundles, kit 477, 1618), in every frame and p state.  On the route
        // this is packet 0's hand-back.
        s[1] = 0;
        // 1627 (kit 486, the END cancelled by a not-taken 40000003 1fc80001 ..): e1 <- R6 + 0x1500 and A5 <-
        // A7 - 2 (A / B frames: 0x4506 / 0x2666, 0x26E / 0x136), operands read first.
        const a7 = state.readA(7);
        state.e[1] = (state.r[6] +% 0x1500) & 0xFFFF;
        state.setA(5, (a7 -% 2) & 0xFFFF);
        state.end_pending = true;
        state.end_long = true;
    } else if (wordsEq(bundle, &.{ 0x40000003, 0x1FC80001, 0xB54A0000, 0x00000005, 0x00042810, 0x0005C102 })) {
        // 1619 (kits 475, 478): 40000003 1fc80001 .. writes s2 <- X:[A5], A5 -= 2 (fall-through rows) and, on
        // p7 alone, jumps q + sx11(w1[28:18]) = -14 (00200019 12543003 ..), as 1607's word reads.
        s[2] = (state.getX(state.readA(5)) orelse 0) & M24;
        state.setA(5, (state.readA(5) -% 2) & 0xFFFF);
        jump1619(state, bundle, 7);
    } else if (wordsEq(bundle, &.{ 0x00000003, 0x3FE8A119, 0xB0080284, 0x18000004, 0x00001810, 0x003DC000 })) {
        // 1619 (kits 475, 478): 00000003 3fe8a119 .. writes s1 <- 2 * s2 * s4 rounded (1754, kit 598), s2 <-
        // y8(e3), e3 += 1, A4 += 1 and, on p7 alone, jumps q + sx11(w1[28:18]) = -6 (40000003 00000000 ..).
        // The taken path's writes and the target are read off the fall-through rows and the word. 1755 (kit
        // 600): X:[A4] <- the old s1.
        try state.putX(gpa, state.readA(4), s[1] & M24);
        s[1] = hi1748(mul1748(s[2], s[4]));
        s[2] = y8_1610(state, state.e[3]);
        state.e[3] = (state.e[3] +% 1) & 0xFFFF;
        incA1613(state, 4);
        jump1619(state, bundle, 7);
    } else if (wordsEq(bundle, &.{ 0x00000019, 0xB1000220, 0x00002000, 0x21A10001 })) {
        // 1807 (kits 609, 615): 00000019 b1000220 ..'s p1 <- A2 > 1, whatever R2.
        state.p[1] = @intFromBool(state.readA(2) > 1);
    } else if (wordsEq(bundle, &.{ 0x80000003, 0x00000308, 0x01480200, 0x10000401, 0x04000000, 0x00940140 })) {
        // 1808 (ck173): 1B02 s1 <- X:[A2], e1 <- R2 + e2 (the window), A4 <- A1, A1 += 0x200.
        const a1 = state.readA(1);
        s[1] = (state.getX(state.readA(2)) orelse 0) & M24;
        state.e[1] = (state.r[2] +% state.e[2]) & 0xFFFF;
        state.setA(4, a1);
        state.setA(1, (a1 +% 0x200) & 0xFFFF);
    } else if (wordsEq(bundle, &.{ 0x00000002, 0x3E540000, 0x08000000, 0x00000000, 0x00020000, 0x00000600 })) {
        // 1808: 1B41 X:[A1] <- s1 and the jump q + sx11(w1[28:18]).  INFERRED.
        try state.putX(gpa, state.readA(1), s[1] & M24);
        state.pending_jmp_offset = 0x1AD6 - 0x1B41;
    } else if (adder1806(bundle)) |w| {
        // 1806 (kit 609): the overlap-add's x02, x03 and x16 words load the window and the overlap.
        const a = state.readA(w.a);
        if (w.y != 0) s[w.y] = y8_1610(state, state.e[1]);
        if (w.x != 0) s[w.x] = (state.getX(a) orelse 0) & M24;
        state.setA(w.a, if (w.down) (a -% 1) & 0xFFFF else (a +% 1) & 0xFFFF);
        if (w.jumps) jump1619(state, bundle, 1);
        if (w.r != 0) {
            state.r[w.r] = (state.r[if (w.from != 0) w.from else w.r] -% 1) & 0xFFFF;
        }
    } else if (wordsEq(bundle, &.{ 0x8021A016, 0x02185000, 0xE02AA700 })) {
        // 1617 (kit 475): 8021a016 02185000 .. likewise: s1 <- X:[A7], then END.
        s[1] = (state.getX(state.readA(7)) orelse 0) & M24;
        // 1627 (kit 486): also e1 += 1 and A1 <- #head[20:5] (0xD00).
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.setA(1, (bundle[0] >> 5) & 0xFFFF);
        state.end_pending = true;
        state.end_long = true;
    } else return false;
    return true;
}

const Adder1806 = struct { w: []const u32, y: u4 = 0, x: u4 = 0, a: u5, down: bool = false, r: u4 = 0, from: u4 = 0, jumps: bool = false };

/// Fact 1806's words, 00400016 04043001 .. to 00000002 00000280 ..: s<y> <- the window at e1, s<x> <-
/// X:[A<a>], A<a> +/- 1, R<r> -= 1.
const adder_words = [_]Adder1806{
    .{ .w = &.{ 0x00400016, 0x04043001, 0x40201000 }, .y = 2, .a = 2 },
    .{ .w = &.{ 0x80000003, 0x1FF80280, 0xB0040400, 0x08100002, 0x00001808, 0x04B44040 }, .y = 1, .x = 2, .a = 2, .r = 2, .jumps = true },
    .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04881A00 }, .y = 2, .x = 1, .a = 3, .down = true, .r = 1, .from = 2 },
    .{ .w = &.{ 0xC0000003, 0x1FF80280, 0xB0460400, 0x08080003, 0x00001808, 0x04744040 }, .y = 1, .x = 2, .a = 3, .down = true, .r = 1, .jumps = true },
    .{ .w = &.{ 0x80400016, 0x02043000, 0x40201000 }, .y = 2, .a = 1 },
    .{ .w = &.{ 0x00000003, 0x1FF80281, 0xB0080400, 0x08080004, 0x00001808, 0x04744040 }, .y = 1, .x = 2, .a = 4, .r = 1, .jumps = true },
    .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04481A00 }, .y = 2, .x = 1, .a = 3, .down = true, .r = 1 },
};

fn adder1806(bundle: []const u32) ?Adder1806 {
    for (adder_words) |w| if (std.mem.eql(u32, bundle, w.w)) return w;
    return null;
}

/// 1619 (kit 478): 40000003 1fc80001 .. / 00000003 3fe8a119 .. jump q + sx11(w1[28:18]) on p7 alone; 1806's
/// words on p1.
fn jump1619(state: *State, bundle: []const u32, p: u4) void {
    state.shadow_jr = if (state.p[p] == 0) .not_taken else .taken;
    if (state.p[p] == 0) return;
    const f: u32 = (bundle[1] >> 18) & 0x7FF;
    state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
}

fn sx16To24(v: u32) u32 {
    const w: u32 = v & 0xFFFF;
    return if (w & 0x8000 != 0) w | 0xFF0000 else w;
}

/// x16 shifter, S1 / S2 class 000 with S2[12] (fact 91): s<head[24:21]> <-
/// S1[14:12] = 110: #head[20:5], 111: 0, 010: yd; s<S1[11:8]> <- s<S2[28:25]> asr
/// S1[23:20] with head[26:25] = 11 (amount 0 writes nothing).  The result
/// arrives late (a write-back window); that is not modelled.
fn execX16Sh(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if (s1 >> 29 != 0 or (s1 >> 17) & 1 == 1 or (h >> 25) & 3 != 3) return RunError.UnknownForm;
    const hv: u32 = switch ((s1 >> 12) & 7) {
        6 => (h >> 5) & 0xFFFF,
        7 => 0,
        2 => state.yd,
        else => return RunError.UnknownForm,
    };
    const n: u32 = (s1 >> 20) & 0xF;
    const dest: u32 = (s1 >> 8) & 0xF;
    const sh: u32 = @as(u32, @bitCast(sx24(state.s[(s2 >> 25) & 0xF]) >> @intCast(n))) & M24;
    const hd: u32 = (h >> 21) & 0xF;
    if (hd != 0) state.s[hd] = hv;
    if (dest != 0 and n != 0) state.s[dest] = sh;
}

/// x16alu with its post-op code (fact 563, 564): codes 11, 15, 63, and 3 with n = 0, keep
/// the plain ALU; any other code runs X16_POST's cell for (op, S1[15]), refused where unmeasured.
fn x16AluPost(state: *State, code: u32, s1: u32, s2: u32) RunError!void {
    const n: u32 = (s2 >> 4) & 0xF;
    const plain = code == 11 or code == 15 or code == 63 or (code == 3 and n == 0);
    if (plain) return x16Alu(state, s1, s2);
    // 563 measured 16-bit signed operands under a shift (n = 1, 4).  With n = 0 the result keeps
    // 24 bits (1304: code 14 adds 0xC2A8 + 0x5000 = 0x112A8); the
    // operands are then read as 24-bit.
    const wide = n == 0;
    const a: i64 = if (wide) sx24(state.s[(s2 >> 25) & 0xF]) else sx16(state.s[(s2 >> 25) & 0xF]);
    const b: i64 = if (wide) sx24(state.s[(s1 >> 4) & 0xF]) else sx16(state.s[(s1 >> 4) & 0xF]);
    const v = x16Post((s1 >> 16) & 7, (s1 >> 15) & 1, code, a, b, @intCast(n)) orelse return RunError.UnknownForm;
    const dest: u32 = (s1 >> 8) & 0xF;
    const mask: u32 = if (wide) 0xFFFFFF else 0xFFFF;
    if (dest != 0) state.s[dest] = @as(u32, @truncate(@as(u64, @bitCast(v)))) & mask;
}

const PostShift = enum { none, shl, asr, asr_rnd, imm_n, b_is_n };
const PostFn = enum { a, b, zero, neg1, add, sub, rsub, a_or_b, a_xor_b, a_and_b, xnor, neg_a, neg_a2, neg_ab2, a1, a_m1, not_a, not_ab, ab1 };
const PostCell = struct { sh: PostShift, f: PostFn };
const PostRow = [64]?PostCell;
const PostTable = struct { o50: PostRow, o40: PostRow, o51: PostRow, o41: PostRow, o70: PostRow, o61: PostRow };

fn postFn(f: PostFn, a: i64, b: i64) i64 {
    return switch (f) {
        .a => a,
        .b => b,
        .zero => 0,
        .neg1 => -1,
        .add => a + b,
        .sub => a - b,
        .rsub => b - a,
        .a_or_b => a | b,
        .a_xor_b => a ^ b,
        .a_and_b => a & b,
        .xnor => ~(a ^ b),
        .neg_a => -a,
        .neg_a2 => -a - 2,
        .neg_ab2 => -a - b - 2,
        .a1 => a + 1,
        .a_m1 => a - 1,
        .not_a => ~a,
        .not_ab => ~(a + b),
        .ab1 => a + b + 1,
    };
}

/// The post-op on 16-bit signed operands; the shift sees the exact value (0x5505 + 0x4404 asr 4
/// = 0x0990).  null: unmeasured.
fn x16Post(op: u32, s15: u32, code: u32, a: i64, b: i64, n: u6) ?i64 {
    const row: *const PostRow = switch (op << 1 | s15) {
        5 << 1 => &X16_POST.o50,
        4 << 1 => &X16_POST.o40,
        5 << 1 | 1 => &X16_POST.o51,
        4 << 1 | 1 => &X16_POST.o41,
        7 << 1 => &X16_POST.o70,
        6 << 1 | 1 => &X16_POST.o61,
        else => return null,
    };
    const c = row[code] orelse return null;
    return switch (c.sh) {
        .none => postFn(c.f, a, b),
        .shl => postFn(c.f, a, b) << n,
        .asr => postFn(c.f, a, b) >> n,
        .asr_rnd => asrRound(postFn(c.f, a, b), n),
        .imm_n => n,
        .b_is_n => postFn(c.f, a, n),
    };
}

pub const x16PostForTest = x16Post;

/// fact 563/564, one row per (op, S1[15]) the sweeps covered; missing codes are OPEN.
const X16_POST: PostTable = blk: {
    @setEvalBranchQuota(20000);
    const G = struct { codes: []const u6, sh: PostShift, f: PostFn };
    const fill = struct {
        fn row(groups: []const G) PostRow {
            var r: PostRow = @splat(null);
            for (groups) |g| for (g.codes) |c| {
                r[c] = .{ .sh = g.sh, .f = g.f };
            };
            return r;
        }
        // The groups ops 4 and 5 share at S1[15] = 0, over (native, logic).
        fn base0(nat: PostFn, lg: PostFn) [13]G {
            return .{
                .{ .codes = &.{ 0, 1, 2 }, .sh = .shl, .f = nat },
                .{ .codes = &.{58}, .sh = .shl, .f = .a },
                .{ .codes = &.{ 3, 5 }, .sh = .asr, .f = nat },
                .{ .codes = &.{4}, .sh = .asr_rnd, .f = nat },
                .{ .codes = &.{ 11, 12, 13, 14, 15, 60, 61, 63 }, .sh = .none, .f = nat },
                .{ .codes = &.{ 22, 23 }, .sh = .shl, .f = lg },
                .{ .codes = &.{ 24, 25 }, .sh = .asr, .f = lg },
                .{ .codes = &.{ 29, 30, 31, 37 }, .sh = .none, .f = lg },
                .{ .codes = &.{ 32, 33, 34, 59 }, .sh = .none, .f = .zero },
                .{ .codes = &.{ 35, 36, 38, 39, 42, 43 }, .sh = .none, .f = .b },
                .{ .codes = &.{ 40, 41 }, .sh = .imm_n, .f = .zero },
                .{ .codes = &.{44}, .sh = .shl, .f = .b },
                .{ .codes = &.{45}, .sh = .asr_rnd, .f = .b },
            };
        }
        // The groups ops 4 and 5 share at S1[15] = 1.
        fn base1(nat: PostFn, lg: PostFn) [12]G {
            return .{
                .{ .codes = &.{ 0, 1, 2 }, .sh = .shl, .f = nat },
                .{ .codes = &.{ 3, 5 }, .sh = .asr, .f = nat },
                .{ .codes = &.{4}, .sh = .asr_rnd, .f = nat },
                .{ .codes = &.{ 11, 12, 13, 14, 15, 60, 61, 63 }, .sh = .none, .f = nat },
                .{ .codes = &.{ 22, 23 }, .sh = .shl, .f = lg },
                .{ .codes = &.{ 24, 25 }, .sh = .asr, .f = lg },
                .{ .codes = &.{ 29, 30, 31, 37 }, .sh = .none, .f = lg },
                .{ .codes = &.{ 6, 7, 8, 27, 32, 33, 34, 46, 47, 57, 59, 62 }, .sh = .none, .f = .zero },
                .{ .codes = &.{ 35, 36 }, .sh = .none, .f = .b },
                .{ .codes = &.{ 40, 41 }, .sh = .imm_n, .f = .zero },
                .{ .codes = &.{ 48, 49, 50, 51, 52, 53 }, .sh = .none, .f = .a },
                .{ .codes = &.{58}, .sh = .shl, .f = .a },
            };
        }
        // The groups ops 7 (S1[15] = 0) and 6 (S1[15] = 1) share.
        fn base67(nat: PostFn) [9]G {
            return .{
                .{ .codes = &.{ 0, 1, 2 }, .sh = .shl, .f = nat },
                .{ .codes = &.{ 3, 5 }, .sh = .asr, .f = nat },
                .{ .codes = &.{4}, .sh = .asr_rnd, .f = nat },
                .{ .codes = &.{ 11, 12, 13, 14, 15, 60, 61, 63 }, .sh = .none, .f = nat },
                .{ .codes = &.{6}, .sh = .none, .f = .neg1 },
                .{ .codes = &.{ 7, 8, 26, 27, 32, 33, 34, 46, 47, 57 }, .sh = .none, .f = .zero },
                .{ .codes = &.{ 35, 36 }, .sh = .none, .f = .b },
                .{ .codes = &.{ 48, 49, 50 }, .sh = .shl, .f = .a },
                .{ .codes = &.{ 51, 52, 53, 58, 62 }, .sh = .asr, .f = .a },
            };
        }
    };
    const t: PostTable = .{
        .o50 = fill.row(&(fill.base0(.a, .a_or_b) ++ [_]G{
            .{ .codes = &.{ 48, 49, 50 }, .sh = .shl, .f = .a },
            .{ .codes = &.{ 51, 53 }, .sh = .asr, .f = .a },
            .{ .codes = &.{52}, .sh = .asr_rnd, .f = .a },
            .{ .codes = &.{ 9, 10, 18, 19 }, .sh = .none, .f = .a },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .a_or_b },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .neg_a },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .neg_a2 },
        })),
        .o40 = fill.row(&(fill.base0(.add, .a_xor_b) ++ [_]G{
            .{ .codes = &.{ 48, 49, 50, 51, 52, 53, 54, 55, 56 }, .sh = .none, .f = .a },
            .{ .codes = &.{ 6, 7, 8, 26, 27, 46, 47, 57, 62 }, .sh = .none, .f = .zero },
            .{ .codes = &.{ 9, 10 }, .sh = .b_is_n, .f = .add },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .a_xor_b },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .rsub },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .sub },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .neg_ab2 },
        })),
        .o51 = fill.row(&(fill.base1(.a1, .a_and_b) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .none, .f = .a1 },
            .{ .codes = &.{ 54, 55, 56 }, .sh = .none, .f = .a },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .neg_a },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .a_m1 },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .not_a },
            .{ .codes = &.{26}, .sh = .none, .f = .zero },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .a_and_b },
            .{ .codes = &.{ 38, 39, 42, 43 }, .sh = .none, .f = .b },
            .{ .codes = &.{44}, .sh = .shl, .f = .b },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .b },
        })),
        // 38, 39, 42, 43 and 44 OPEN.
        .o41 = fill.row(&(fill.base1(.sub, .xnor) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .b_is_n, .f = .sub },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .not_ab },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .ab1 },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .rsub },
            .{ .codes = &.{ 26, 55 }, .sh = .none, .f = .neg1 },
            .{ .codes = &.{28}, .sh = .b_is_n, .f = .xnor },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .a },
            .{ .codes = &.{ 54, 56 }, .sh = .none, .f = .zero },
        })),
        .o70 = fill.row(&(fill.base67(.neg_a) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .none, .f = .neg_a },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .a1 },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .not_a },
            .{ .codes = &.{ 20, 21, 38, 39, 40, 41, 42, 43, 54, 55, 56 }, .sh = .none, .f = .a },
            .{ .codes = &.{ 22, 23 }, .sh = .shl, .f = .b },
            .{ .codes = &.{ 24, 25 }, .sh = .asr, .f = .b },
            .{ .codes = &.{ 29, 30, 31, 37 }, .sh = .none, .f = .b },
            .{ .codes = &.{28}, .sh = .imm_n, .f = .zero },
            .{ .codes = &.{44}, .sh = .shl, .f = .a },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .a },
            .{ .codes = &.{59}, .sh = .none, .f = .zero },
        })),
        // The logic codes (22-25, 28-31, 37) are OPEN.
        .o61 = fill.row(&(fill.base67(.rsub) ++ [_]G{
            .{ .codes = &.{ 9, 10 }, .sh = .b_is_n, .f = .rsub },
            .{ .codes = &.{ 16, 17 }, .sh = .none, .f = .ab1 },
            .{ .codes = &.{ 18, 19 }, .sh = .none, .f = .not_ab },
            .{ .codes = &.{ 20, 21 }, .sh = .none, .f = .sub },
            .{ .codes = &.{ 38, 39, 42, 43, 59 }, .sh = .none, .f = .b },
            .{ .codes = &.{ 40, 41 }, .sh = .none, .f = .a },
            .{ .codes = &.{44}, .sh = .shl, .f = .b },
            .{ .codes = &.{45}, .sh = .asr_rnd, .f = .b },
            .{ .codes = &.{ 54, 56 }, .sh = .none, .f = .zero },
            .{ .codes = &.{55}, .sh = .none, .f = .neg1 },
        })),
    };
    break :blk t;
};

/// x asr n rounded half up.
fn asrRound(x: i64, n: u6) i64 {
    return if (n == 0) x else (x + (@as(i64, 1) << (n - 1))) >> n;
}

/// An alu_word (op, m, #s) triple a slot has measured OPEN.
const AluTriple = struct { op: AluOp, m: u32, s: u32 };

/// Whether alu_word `word` (code [10:5], m [25:23], #s [22:19]) is on a slot's OPEN list.
fn aluOpen(open: []const AluTriple, word: u32) bool {
    for (open) |t| {
        if (ALU05[(word >> 5) & 0x3F] == t.op and (word >> 23) & 7 == t.m and (word >> 19) & 0xF == t.s) return true;
    }
    return false;
}

/// x17xld's head ALU slot (528): add (code 0x01) with m = 5, #12.
const xld_alu_open = [_]AluTriple{.{ .op = .add, .m = 5, .s = 12 }};

/// x17xld, S1 class 001 / 010 + S2 class 110, head[27] clear: s<S2[13:10]> <- X:[A<8*S2[1:0] +
/// S1[31:29]>] (fact 141); and x17a05's head ALU slot, s<h[18:15]> <- alu_word(h,
/// s<h[14:11]>, s<S2[28:25]>) (528, own-x17xla).  Both read before either writes; the pairs
/// alu_word leaves OPEN, and one s for both writes, are refused.
fn execX17Xld(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const s2 = bundle[2];
    const ld_dest: u32 = (s2 >> 10) & 0xF;
    const alu_dest: u32 = (h >> 15) & 0xF;
    if (alu_dest != 0 and alu_dest == ld_dest) return RunError.UnknownForm;
    if (alu_dest != 0 and aluOpen(&xld_alu_open, h)) return RunError.UnknownForm;
    const alu_v: ?u32 = if (alu_dest == 0) null else try aluWord(h, sx24(state.s[(h >> 11) & 0xF]), sx24(state.s[(s2 >> 25) & 0xF])) orelse
        return RunError.UnknownForm;
    const a_idx: u32 = (8 * (s2 & 3) + (bundle[1] >> 29)) & 0x1F;
    state.s[ld_dest] = state.readX(state.readA(a_idx)) orelse 0;
    if (alu_v) |v| state.s[alu_dest] = v;
}

/// S1 class 100 / S2 class 110: s<S2[13:10]> <- X:[A<8*S2[1:0] + 4>].  985: with a p
/// dest S1[7:4] (3282ad57 9802a076 c6044d01), A post-increments, e4 steps down (16-bit
/// wrap) and p <- (new e4 > 0, signed): 2 -> 1 sets, 1 -> 0 and 0 -> 0xFFFF clear.
/// head[24:21] does not pick the e (3 still counted e4); which field does is OPEN.
fn execX17Xpm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const s2 = bundle[2];

    const dest_s: u32 = (s2 >> 10) & 0xF;
    const a_half: u32 = s2 & 0x3;
    const a_idx: u32 = (8 * a_half + 4) & 0x1F;

    const addr: u32 = state.readA(a_idx);
    const loaded: u32 = state.readX(addr) orelse 0;
    const pd: u32 = (bundle[1] >> 4) & 0xF;
    if (pd != 0) {
        const count: u32 = (state.e[4] -% 1) & 0xFFFF;
        state.e[4] = count;
        state.p[pd] = @intFromBool(count != 0 and count & 0x8000 == 0);
        state.setA(a_idx, (addr + 1) & M24);
    }
    state.s[dest_s] = loaded;
}

fn execX17Rsub(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const s1 = bundle[1];
    const s2 = bundle[2];

    const dest_s: u32 = (s1 >> 19) & 0xF;
    const imm_b: u32 = (s1 >> 8) & 0xF;
    const op: u32 = (s1 >> 12) & 0x7;
    const a_src: u32 = (s2 >> 25) & 0xF;

    // 872: op 0 with S1[3] = 0 writes A<{S1[2:0], head[31]}> <- #head[20:5], and (flipped on)
    // s<S1[22:19]> <- 0 and R<S2[8:5]> <- #head[20:5].  Its Y side slot is OPEN.
    if (op == 0) {
        const h = bundle[0];
        if ((s1 >> 3) & 1 == 1 or s2 >> 31 == 1) return RunError.UnknownForm;
        const imm: u32 = (h >> 5) & 0xFFFF;
        // 878: p<S1[7:4]> <- rCond(head[24:21], R<S2[4:1]>), R read before the R write;
        // measured with head[25] = 1 (0 not split: refused).
        const pd: u32 = (s1 >> 4) & 0xF;
        if (pd != 0 and (h >> 25) & 1 == 0) return RunError.UnknownForm;
        const p_val: u8 = @intFromBool(rCond((h >> 21) & 0xF, state.r[(s2 >> 1) & 0xF]));
        const dest_a: u32 = ((s1 & 7) << 1) | (h >> 31);
        if (dest_a != 0) state.setA(dest_a, imm);
        if (pd != 0) state.p[pd] = p_val;
        const r_dest: u32 = (s2 >> 5) & 0xF;
        if (r_dest != 0) state.r[r_dest] = imm;
        if (dest_s != 0) state.s[dest_s] = 0;
        return;
    }
    // 1020: op 2 runs op 0's writes but p<S1[7:4]> <- 0 under cond 13 (p1 cleared from
    // 1 with R2 = -1, 0 with R2 = 5 and 0).  Measured with S1[3] = 0, head[25] = 1, cond 13.
    if (op == 2) {
        const h = bundle[0];
        if ((s1 >> 3) & 1 == 1 or s2 >> 31 == 1 or (h >> 25) & 1 == 0 or (h >> 21) & 0xF != 13) return RunError.UnknownForm;
        const imm: u32 = (h >> 5) & 0xFFFF;
        const dest_a: u32 = ((s1 & 7) << 1) | (h >> 31);
        if (dest_a != 0) state.setA(dest_a, imm);
        const pd: u32 = (s1 >> 4) & 0xF;
        // 1366 (mk142-mk145): for aba00017 0310a812 26000104 the p is cond 13 ("ge") on
        // R<S2[4:1]> - A10, 16-bit signed (R2 0x100 against A10 0xFF / 0x101: 1 / 0; 0x7FFF / 0x8000
        // against 0: 1 / 0); 1020's zeros had seeded A10 = 0x2A0.  Which field names A10 is OPEN.
        const waba00017 = h == 0xABA00017 and s1 == 0x0310A812 and s2 == 0x26000104;
        const p1366: u8 = @intFromBool(sx16((state.r[(s2 >> 1) & 0xF] -% state.readA(10)) & 0xFFFF) >= 0);
        if (pd != 0) state.p[pd] = if (waba00017) p1366 else 0;
        const r_dest: u32 = (s2 >> 5) & 0xF;
        // 1365 (mk136-mk138): aba00017 0310a812 26000104 writes s<S1[22:19]> <- s<S2[28:25]> << s1
        // (s3 1 / 3 with s1 4 / 5 / 6 gave 0x10 / 0x20 / 0x40 / 0x60; s1 = 0x123 gave 0, 1020's frame
        // too).  Which field names s1 is OPEN: only that word; the rest of op 2 keeps 1020's 0.
        const shl: u32 = blk: {
            if (!(h == 0xABA00017 and s1 == 0x0310A812 and s2 == 0x26000104)) break :blk 0;
            const sh: u32 = state.s[1] & M24;
            break :blk if (sh >= 24) 0 else (state.s[(s2 >> 25) & 0xF] << @intCast(sh)) & M24;
        };
        if (r_dest != 0) state.r[r_dest] = imm;
        if (dest_s != 0) state.s[dest_s] = shl;
        return;
    }
    // op 5 is b - a.  Other ops await a measurement.
    if (op != 5) return RunError.UnknownForm;

    const a_val: u32 = if (a_src == 0) 0 else state.s[a_src];
    const b_signed: i64 = @intCast(imm_b);
    const a_signed: i64 = sx24(a_val);
    const diff: i32 = @truncate(b_signed - a_signed);
    state.s[dest_s] = @as(u32, @bitCast(diff)) & M24;
}

fn execX17Mve(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];

    const dest_e: u32 = (s1 >> 16) & 0xF;
    const src_s: u32 = (s2 >> 25) & 0xF;
    // 896: p<h[14:11]> <- cond h[25:22] of R<S2[4:1]> (the shared R table), read first.  The
    // side slots seen on flips (A<h[18:15]>, e<S1[15:12]>, s<S1[20,22,23]>, R<S2[8:5]>) are
    // OPEN: refused when set.
    if ((h >> 15) & 0xF != 0 or (s1 >> 12) & 0xF != 0 or (s1 >> 20) & 0xD != 0 or (s2 >> 5) & 0xF != 0) return RunError.UnknownForm;
    const pd: u32 = (h >> 11) & 0xF;
    const pv: u8 = @intFromBool(rCond((h >> 22) & 0xF, state.r[(s2 >> 1) & 0xF]));

    const src_val: u32 = if (src_s == 0) 0 else state.s[src_s];
    // Plain s + 1, no saturation (960 supersedes 959: 0xFF8000 reads back 0x8001).
    state.e[dest_e] = (src_val +% 1) & M24;
    if (pd != 0) state.p[pd] = pv;
}

/// x17agu2's bare alu05 op (fact 629); index 0 reads 0 (s0 is 0 here).
fn x17Agu2Alu(head: u32, a_raw: u32, b_raw: u32) RunError!u32 {
    const a = a_raw & M24;
    const b = b_raw & M24;
    return switch (ALU05[(head >> 5) & 0x3F]) {
        .add => (a +% b) & M24,
        .sub => (a -% b) & M24,
        .rsub => (b -% a) & M24,
        .xor_op => a ^ b,
        .mova => a,
        .movb, .addi => b,
        .clr => 0,
        .asr => alu05Shift(a, b, .asr),
        else => RunError.UnknownForm,
    };
}

fn execX17Agu2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 7) & 0xF;
    const y_r: u32 = (head >> 27) & 0xF;
    const imm: u32 = (head >> 11) & 0xFFFF;
    const dest_s: u32 = (s2 >> 10) & 0xF;
    // 780: e<2*S1[2:0] + h[31]>.
    const dest_e: u32 = (2 * (s1 & 0x7) + (head >> 31)) & 0xF;
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];
    // v = AGU10[S1[10:7]](x = e<S2[24:21]>, y = R<h[30:27]>, i = h[26:11]) (631); fn 11 is
    // y - i here (780, own-a2f11; still refused in x17ld, 443).
    const x_e: u32 = (s2 >> 21) & 0xF;
    const result = if (fn_op == 11) (y_val -% imm) & 0xFFFF else try agu10ImmEval(fn_op, if (x_e == 0) 0 else state.e[x_e], y_val, imm);
    // 894: s<S2[13:10]>'s mux S2[9:6]: 6 is Y:[e<S2[24:21]>] zero-extended (e0 loads nothing,
    // left as the AGU result: OPEN); 4 and 14 gave another sign-extended word (OPEN).
    const s_mux: u32 = (s2 >> 6) & 0xF;
    if (dest_s != 0 and (s_mux == 4 or s_mux == 14)) return RunError.UnknownForm;
    if (dest_s != 0 and s_mux == 6 and x_e == 0) return RunError.UnknownForm;
    const s_val: u32 = if (s_mux == 6) (state.getY(state.e[x_e]) orelse 0) & 0xFFFF else result;
    // S2[5:2] = k != 0 (630): e<k> <- e<{S2[1:0], S1[31:30]}> - 1, read before the writes.
    const dec_k: u32 = (s2 >> 2) & 0xF;
    const dec_v: u32 = (state.e[((s2 & 3) << 2) | (s1 >> 30)] -% 1) & 0xFFFF;
    if (dec_k != 0 and dec_k == dest_e) return RunError.UnknownForm;
    // s<S1[22:19]> <- the bare alu05 op h[10:5] (629): no h[25:19] modifiers (they are the
    // immediate).  Each class was measured on one code; the class's other codes are INFERRED.
    const alu_d: u32 = (s1 >> 19) & 0xF;
    const alu_v: u32 = if (alu_d == 0) 0 else try x17Agu2Alu(head, state.s[(s1 >> 15) & 0xF], state.s[(s2 >> 25) & 0xF]);
    if (alu_d != 0 and alu_d == dest_s) return RunError.UnknownForm;
    if (alu_d != 0) state.s[alu_d] = alu_v;
    if (dest_s != 0) state.s[dest_s] = s_val;
    if (dest_e != 0) state.e[dest_e] = result;
    if (dec_k != 0) state.e[dec_k] = dec_v;
    // R<S1[14:11]> takes it too, x17ld's R field (fact 540, own-x17a2r).
    const dest_r: u32 = (s1 >> 11) & 0xF;
    if (dest_r != 0) state.r[dest_r] = result;
}

fn execX17Alu05(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const s2 = bundle[2];

    const dest: u32 = (head >> 15) & 0xF;
    const a_idx: u32 = (head >> 11) & 0xF;
    const b_idx: u32 = (s2 >> 25) & 0xF;
    const code: u32 = (head >> 5) & 0x3F;

    const a_val: u32 = if (a_idx == 0) 0 else state.s[a_idx];
    const b_val: u32 = if (b_idx == 0) 0 else state.s[b_idx];

    const op = ALU05[code];
    state.s[dest] = alu05Eval(op, sx24(a_val), sx24(b_val));
}

fn execX17Ld(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const s1 = bundle[1];
    const s2 = bundle[2];

    // S1[27] = 0 (fact 443, 460): with S2[2], R<S1[14:11]> <- AGU10[S1[10:7]](y =
    // R<h[30:27]>, i = #h[26:11]); without it no R write. Only fn 10 (y + i) is measured (fn 11
    // wedges), and only with S1[22:15] and S1[2:0] zero, so whether the asr and Y slots still run
    // beside it is unmeasured: anything else is refused.
    if ((s1 >> 27) & 1 == 0) {
        // facts 1007-1009: S1[22:15] = 5 with S1[2:0] = 1 (no R write) jumps q + sx10(S2[23:14])
        // on p<S1[5:3]> (q - 0x1BB on p7 measured).  Only that shape is measured.
        if ((s1 >> 15) & 0xFF == 5 and s1 & 7 == 1) {
            if ((s1 >> 7) & 0xFF != 0 or (s2 >> 2) & 1 != 0) return RunError.UnknownForm;
            const ps: u32 = (s1 >> 3) & 7;
            if (ps == 0) return RunError.UnknownForm;
            if (state.p[ps] != 0) state.pending_jmp_offset = @as(i32, @bitCast(((s2 >> 14) & 0x3FF) << 22)) >> 22;
            return;
        }
        if ((s1 >> 15) & 0xFF != 0 or s1 & 7 != 0) return RunError.UnknownForm;
        if ((s2 >> 2) & 1 == 0) return;
        if ((s1 >> 7) & 0xF != 10) return RunError.UnknownForm;
        const h = bundle[0];
        const r_dest: u32 = (s1 >> 11) & 0xF;
        if (r_dest != 0) state.r[r_dest] = try agu10ImmEval(10, 0, state.r[(h >> 27) & 0xF], (h >> 11) & 0xFFFF);
        return;
    }

    const dest_s: u32 = (s1 >> 19) & 0xF;
    const src_s: u32 = (s2 >> 25) & 0xF;
    const shift: u32 = (s1 >> 23) & 0xF;
    const src_e_mem: u32 = (s1 >> 15) & 0xF;
    const dest_e_half: u32 = s1 & 0x7;

    // Scalar asr first (reads pre-state s<src_s>, writes s<dest_s>).
    const a_val: u32 = if (src_s == 0) 0 else state.s[src_s];
    const shifted: u32 = @as(u32, @bitCast(sx24(a_val) >> @as(u5, @intCast(shift & 0x1F)))) & M24;
    state.s[dest_s] = shifted;

    // Y-memory load: fetch Y:[e<src_e_mem>] and land it in e<2*dest_e_half>.
    const y_addr: u32 = if (src_e_mem == 0) 0 else state.e[src_e_mem];
    const loaded: u32 = state.getY(y_addr) orelse 0;
    state.e[2 * dest_e_half] = loaded;
}

fn execX17E(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];

    // S1[23:20] != 0: of 17 silicon rows 9 run, 4 arm the halt deadline and 4 stop, and no
    // field predicts which (fact 481): refused.  1026: on 00023a97 0086ca00
    // 80030300, 1, 4 and 8 stop and 2 runs with the slots of 0; a longer run goes past its 8, so play's
    // wait reading (as 986) runs it as 0.  What releases it, and its shadow, are unmeasured.
    const sel_word = head & 0xFFFFFFE0 == 0x00023A80 and s1 & 0xFF0FFFFF == 0x0006CA00 and s2 == 0x80030300;
    const sel: u32 = (s1 >> 20) & 0xF;
    if (sel != 0 and !(sel_word and (sel == 2 or (sel == 8 and state.resume_after_wait)))) return RunError.UnknownForm;
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    // S2[3:0] = 4 stops the program one bundle later and loads s<h[24:21]> from a counter that
    // rises 9 a run (fact 448); its value is unmeasured, so a dest is refused.
    if (s2 & 0xF == 4) {
        if (dest_s != 0 or (s1 >> 17) & 3 != 0) return RunError.UnknownForm;
        state.stop_pending = true;
        return;
    }
    const dest_e_a: u32 = (s2 >> 8) & 0xF;
    const dest_e_b: u32 = (s1 >> 13) & 0xF;
    const src_e: u32 = (s2 >> 16) & 0xF;
    const en1: bool = ((s1 >> 18) & 1) == 1;
    const en2: bool = ((s1 >> 17) & 1) == 1;

    // Reads must happen BEFORE writes: "old e<S2[19:16]>" is the pre-state.
    const src_val: u32 = if (src_e == 0) 0 else state.e[src_e];

    if (en1) {
        state.e[dest_e_a] = imm;
        state.s[dest_s] = imm;
    }
    if (en2) {
        state.e[dest_e_b] = (src_val -% 1) & 0xFF_FFFF;
    } else if ((s1 >> 15) & 1 == 1 and dest_e_b != 0) {
        // 1531 (census t1, ck17): 00600057 00048000 8a040300 (S1[17] = 0, S1[15] = 1) steps e<S1[16:13]> = e4
        // <- e<S2[19:16]> + 1 (both seed sets; route e4 0x13C9). INFERRED from that word: the S1[17] = S1[15]
        // = 1 words count down.
        state.e[dest_e_b] = (src_val +% 1) & 0xFFFF;
    }
}

/// x17imm, S1 class 011 + S2 class 111 (fact 134, 537): s<S1[10:7]> <- #h[26:11]; and the
/// ALU slot T = alu_word(code h[10:5], m = S1[13:11], #S1[23:20], a = s<S1[19:16]>, b =
/// s<S2[28:25]>) into s<S1[27:24]> and R<S2[16:13]>, from pre-bundle operands.  Refused: the
/// OPEN triples, the Y slot (S2[24:21] != 0), and two writes to one s.
fn execX17Imm(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const h = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];
    if ((s2 >> 21) & 0xF != 0) return RunError.UnknownForm;
    const imm_dest: u32 = (s1 >> 7) & 0xF;
    const t_dest: u32 = (s1 >> 24) & 0xF;
    const r_dest: u32 = (s2 >> 13) & 0xF;
    if (t_dest != 0 and t_dest == imm_dest) return RunError.UnknownForm;
    const word: u32 = (h & (0x3F << 5)) | (((s1 >> 11) & 7) << 23) | (((s1 >> 20) & 0xF) << 19);
    const t: ?u32 = if (t_dest == 0 and r_dest == 0) null else blk: {
        // 537's OPEN triples (xori m3 #15, sel m1 #4) are outside alu_word's domain already.
        break :blk try aluWord(word, sx24(state.s[(s1 >> 16) & 0xF]), sx24(state.s[(s2 >> 25) & 0xF])) orelse return RunError.UnknownForm;
    };
    state.s[imm_dest] = (h >> 11) & 0xFFFF;
    if (t) |v| {
        state.s[t_dest] = v;
        if (r_dest != 0) state.r[r_dest] = v & 0xFFFF;
    }
}

// ---------------------------------------------------------------------------
// ALU05: the 64-entry class-05 ALU table shared across many sm1 forms.
// Ported from the Python ISA model (fact 66+).
// ---------------------------------------------------------------------------

/// Op name for each of the 64 class-05 codes, as decoded in emu.py's ALU05.
pub const AluOp = enum {
    add,
    addi,
    sub,
    rsub,
    nadd,
    xor_op,
    xori,
    clr,
    mova,
    movb,
    shli,
    asr,
    asrrs,
    lsr,
    sel,
};

const ALU05: [64]AluOp = blk: {
    var t: [64]AluOp = @splat(AluOp.add); // default; overwritten below
    // "add" codes
    for ([_]u8{ 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f, 0x3c, 0x3d, 0x3f }) |c| t[c] = .add;
    t[0x09] = .addi;
    t[0x0a] = .addi;
    t[0x10] = .sub;
    t[0x11] = .sub;
    t[0x12] = .rsub;
    t[0x13] = .rsub;
    t[0x14] = .nadd;
    t[0x15] = .nadd;
    // xor family
    for ([_]u8{ 0x16, 0x17, 0x18, 0x19, 0x1d, 0x1e, 0x1f, 0x25 }) |c| t[c] = .xor_op;
    t[0x1c] = .xori;
    // clr
    for ([_]u8{ 0x20, 0x21, 0x22, 0x28, 0x29, 0x2e, 0x2f, 0x39, 0x3b }) |c| t[c] = .clr;
    // mova
    for ([_]u8{ 0x23, 0x24, 0x27, 0x2b }) |c| t[c] = .mova;
    // movb
    for ([_]u8{ 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38 }) |c| t[c] = .movb;
    t[0x3a] = .shli;
    t[0x06] = .asr;
    t[0x1a] = .asr;
    t[0x07] = .asrrs;
    t[0x08] = .lsr;
    t[0x1b] = .lsr;
    t[0x3e] = .lsr;
    // sel
    for ([_]u8{ 0x26, 0x2a, 0x2c, 0x2d }) |c| t[c] = .sel;
    break :blk t;
};

/// Evaluate an ALU05 op with no m/s modifiers (adder-m == 0, shift-s == 0).
/// Mirrors the Python ISA model's `alu05()` with the shift ops dispatched through
/// `aluShift`.  Returns the 24-bit wrapped result.
pub fn alu05Eval(op: AluOp, a_s: i32, b_s: i32) u32 {
    const a24: u32 = @as(u32, @bitCast(a_s)) & M24;
    const w1c007ff6: u32 = @as(u32, @bitCast(b_s)) & M24;
    return switch (op) {
        .add => @as(u32, @bitCast(@as(i32, @truncate(@as(i64, a_s) + @as(i64, b_s))))) & M24,
        .addi => w1c007ff6, // immediate forms handled by callers that know `s`; raw base is b
        .sub => @as(u32, @bitCast(@as(i32, @truncate(@as(i64, a_s) - @as(i64, b_s))))) & M24,
        .rsub => @as(u32, @bitCast(@as(i32, @truncate(@as(i64, b_s) - @as(i64, a_s))))) & M24,
        .nadd => @as(u32, @bitCast(@as(i32, @truncate(-@as(i64, a_s) - @as(i64, b_s) - 2)))) & M24,
        .xor_op => (a24 ^ w1c007ff6) & M24,
        .xori, .shli => w1c007ff6, // immediate: result is the imm field; wraps through callers w/ `s`
        .mova => a24,
        .movb => w1c007ff6,
        .clr => 0,
        .sel => if (@as(i64, a_s) + @as(i64, b_s) >= 0) a24 else w1c007ff6,
        .asr, .asrrs, .lsr => aluShift(op, a_s, b_s),
    };
}

fn aluShift(op: AluOp, a_s: i32, b_s: i32) u32 {
    // the Python model\'s shift(): n = sx24(a); v = (b & M24) if lsr else sx24(b).
    const n: i32 = a_s;
    const v: i64 = if (op == .lsr) @as(i64, @as(u32, @bitCast(b_s)) & M24) else @as(i64, b_s);
    if (n < 0) {
        const amount: u6 = @intCast(@min(@as(i32, -n), 48));
        const shifted: i64 = v << amount;
        if (op == .asrrs) {
            const sat: i64 = @max(@as(i64, -0x800000), @min(@as(i64, 0x7FFFFF), shifted));
            return @as(u32, @bitCast(@as(i32, @truncate(sat)))) & M24;
        }
        return @as(u32, @bitCast(@as(i32, @truncate(shifted)))) & M24;
    }
    // Past 48 every 24-bit value shifts to 0, rounding term included.
    const amount: u6 = @intCast(@min(n, 48));
    var vv: i64 = v;
    if (op == .asrrs and amount != 0) vv += @as(i64, 1) << (amount - 1);
    const result: i64 = vv >> amount;
    return @as(u32, @bitCast(@as(i32, @truncate(result)))) & M24;
}

// ADDER_M table rewrites the (x, y, c) tuple fed into x + y + c, per the Python model
// emu.py.  7 entries; [25:23] of the ALU word picks one.  Returned fields
// are 24-bit signed ints (as i64 because ~x can grow by a bit).
const AdderTuple = struct { x: i64, y: i64, c: i64 };

fn adderM(m: u8, x: i64, y: i64, c: i64) AdderTuple {
    return switch (m & 7) {
        0 => .{ .x = x, .y = y, .c = c },
        1 => .{ .x = ~x, .y = y, .c = 1 },
        2 => .{ .x = 0, .y = y, .c = c },
        3 => .{ .x = 0, .y = y, .c = 1 },
        4 => .{ .x = -1, .y = y, .c = c },
        5 => .{ .x = x, .y = ~y, .c = 1 },
        6 => .{ .x = 0, .y = ~y, .c = 1 },
        // 238, measured with a negative b after 594: |y| for add (c = 0); sub is refused upstream.
        7 => .{ .x = 0, .y = if (y < 0) -y else y, .c = 0 },
        else => unreachable,
    };
}

/// XOR_M: for xor at code 0x16 with s = 0, [25:23] = m picks the combiner.
/// Entry 5 is OPEN in the Python model.  Returns null for OPEN.
fn xorM(m: u8, a: u32, b: u32) ?u32 {
    return switch (m & 7) {
        0 => (a ^ b) & M24,
        1 => (~(a ^ b)) & M24,
        2 => (a | b) & M24,
        3 => (a & b) & M24,
        4 => (~a) & M24,
        5 => null,
        6 => a & M24,
        7 => a & M24,
        else => unreachable,
    };
}

/// the Python ISA model's `alu_word`: one class-05 word with its [25:19]
/// modifiers resolved.  Returns null for cases the Python model marks OPEN (clr with
/// modifiers), and `RunError.UnknownForm` for a (code, m, s) triple no rule
/// in the Python model covers either.
pub fn aluWord(h: u32, a_s: i32, b_s: i32) RunError!?u32 {
    return aluWordOv(h, a_s, b_s, false);
}

/// 1209: the class-05 alu's sub (code 0x10) saturates on signed 24-bit overflow at m 0 (four
/// rows), m 1 and m 5 (one row each); add wraps. Sub overflow anywhere else, or on another
/// unit (alu_sat false), is unmeasured: refused.
fn subOverflow(code: u8, m: u8, r: i64, alu_sat: bool) RunError!?u32 {
    if (r >= -0x800000 and r <= 0x7FFFFF) return null;
    if (!alu_sat or code != 0x10 or !(m == 0 or m == 1 or m == 5)) return RunError.UnknownForm;
    return if (r < 0) 0x800000 else 0x7FFFFF;
}

fn aluWordOv(h: u32, a_s: i32, b_s: i32, alu_sat: bool) RunError!?u32 {
    const code: u8 = @intCast((h >> 5) & 0x3F);
    const m: u8 = @intCast((h >> 23) & 0x7);
    const s_mod: u8 = @intCast((h >> 19) & 0xF);
    const op = ALU05[code];
    const a24: u32 = @as(u32, @bitCast(a_s)) & M24;
    const w1c007ff6: u32 = @as(u32, @bitCast(b_s)) & M24;

    // m == 0 and s == 0: fall through to the base ALU05 eval.
    if (m == 0 and s_mod == 0) {
        // 1241 (x0e kit, 24-bit operands, alu and x0e alike): add codes 0x01, 0x04, 0x0C, 0x0F,
        // 0x3C saturate (0x7FFFFF + 1 = 0x7FFFFF) where the other add codes wrap; 0x12 (b - a)
        // and 0x14 (~a + ~b) saturate, 0x11, 0x13 and 0x15 wrap.
        if (alu_sat) {
            const wide: ?i64 = switch (code) {
                0x01, 0x04, 0x0C, 0x0F, 0x3C => @as(i64, a_s) + b_s,
                0x12 => @as(i64, b_s) - a_s,
                0x14 => -@as(i64, a_s) - b_s - 2,
                else => null,
            };
            if (wide) |r| return @as(u32, @bitCast(@as(i32, @intCast(@max(-0x800000, @min(0x7FFFFF, r)))))) & M24;
            if (code == 0x11) return @as(u32, @bitCast(@as(i32, @truncate(@as(i64, a_s) - b_s)))) & M24;
        }
        // 1241: with b < 0, 0x27 / 0x2B gave b (not a), 0x28 gave b and 0x2E -1 (not 0), one
        // point each (a = 0x1234, b = -0x567): refused until the sign rule is measured.
        if (b_s < 0 and (code == 0x27 or code == 0x2B or code == 0x28 or code == 0x2E)) return RunError.UnknownForm;
        if (op == .sub) {
            if (try subOverflow(code, m, @as(i64, a_s) - @as(i64, b_s), alu_sat)) |v| return v;
        }
        return alu05Eval(op, a_s, b_s);
    }
    // 779: code 0x28 is a move, not a clear (0x29 INFERRED the same); a is inert, # is
    // [22:19] zero-extended.  m 5/6: d <- s<b> (# when b's index is 0); m 1/4: d <- #
    // (0 when b's index is 0); m 0/2/3/7: d <- #.
    if (code == 0x28 or code == 0x29) {
        const b_zero = (h >> 26) & 0xF == 0;
        return switch (m) {
            // 870, 871: code 0x28 m 5 is the signed max of # and b (# = 0: a clamp at 0).
            5 => if (b_zero) s_mod else if (code == 0x28) @intCast(@max(@as(i32, s_mod), sx24(w1c007ff6)) & M24) else w1c007ff6,
            6 => if (b_zero) s_mod else w1c007ff6,
            1, 4 => if (b_zero) 0 else s_mod,
            else => s_mod,
        };
    }
    // 870: code 0x2B with m = 1, # = 0 is the unsigned 24-bit min of a and b.
    if (code == 0x2B and m == 1 and s_mod == 0) return @min(a24, w1c007ff6);
    // clr with modifiers: 0x22 writes 0 for every m and # (775), 0x20 too (877: m 0, # 7, and
    // flips of m, # and b); the other clr codes are OPEN.
    if (op == .clr) return if (code == 0x22 or code == 0x20) 0 else null;
    // mova/asr/asrrs/lsr with s == 0: modifier m is ignored.
    if ((op == .mova or op == .asr or op == .asrrs or op == .lsr) and s_mod == 0) {
        return alu05Eval(op, a_s, b_s);
    }
    // adder family: add / addi / sub-with-s=0.
    if (op == .add or op == .addi or (op == .sub and s_mod == 0)) {
        var x0: i64 = undefined;
        var y0: i64 = undefined;
        var c0: i64 = undefined;
        switch (op) {
            .add => {
                x0 = a_s;
                y0 = b_s;
                c0 = 0;
            },
            .addi => {
                x0 = @as(i32, s_mod);
                y0 = b_s;
                c0 = 0;
            },
            .sub => {
                x0 = a_s;
                // Python: sx24(y & M24) if y >= 0 else y. Here we feed ~b.
                y0 = ~@as(i64, b_s);
                c0 = 1;
            },
            else => unreachable,
        }
        // sub with m 7 fits neither |~b| nor the carry-kept form (measured after 594): OPEN.
        if (op == .sub and m & 7 == 7) return RunError.UnknownForm;
        const t = adderM(m, x0, y0, c0);
        var r: i64 = t.x + t.y + t.c;
        if (op == .sub) {
            if (try subOverflow(code, m, r, alu_sat)) |v| return v;
        }
        if (op == .add and code <= 2) {
            r = r << @as(u6, @intCast(s_mod & 0x3F));
        } else if (op == .add and code <= 5) {
            const lo: u32 = @as(u32, @bitCast(@as(i32, @truncate(r)))) & M24;
            var lo_s: i64 = sx24FromU32(lo);
            if (code == 4 and s_mod != 0) lo_s += @as(i64, 1) << @as(u6, @intCast(s_mod - 1));
            r = lo_s >> @as(u6, @intCast(s_mod & 0x3F));
        }
        return @as(u32, @bitCast(@as(i32, @truncate(r)))) & M24;
    }
    if (m == 0 and op == .xori) return (w1c007ff6 ^ s_mod) & M24;
    // 970: code 0x19 m5 # 0 is the leading-zero count of the 24-bit b (0x223 14, 0x100 15,
    // 0x4000 9, 8 20, -1 0); 971: b = 0 gives 24.
    if (code == 0x19 and m == 5 and s_mod == 0) return if (w1c007ff6 == 0) 24 else @as(u32, @clz(w1c007ff6)) - 8;
    // 970: code 6 m2 # 8 shifts b left by a (a = 4, 8 and 0x223 measured); 971: a < 0 shifts
    // b right by -a (a = -4: 0x1234 gives 0x123).
    if (code == 6 and m == 2 and s_mod == 8) {
        if (a_s < 0) return if (a_s <= -24) 0 else w1c007ff6 >> @intCast(-a_s);
        return if (a_s >= 24) 0 else (w1c007ff6 << @intCast(a_s)) & M24;
    }
    // 966: xori m3 is b & # (s3 0x323, # 7 gave 3), 502's table; the other m are unmeasured here.
    if (m == 3 and op == .xori) return w1c007ff6 & s_mod;
    if (m == 0 and op == .shli) return (w1c007ff6 << @as(u5, @intCast(s_mod & 0x1F))) & M24;
    if (m == 0 and code == 0x30) return w1c007ff6;
    // xor at code 0x16 or 0x1F with the right m/s.
    if ((s_mod == 0 and code == 0x16) or (code == 0x1F and m == 2 and s_mod == 0)) {
        return xorM(m, a24, w1c007ff6);
    }
    return RunError.UnknownForm;
}

fn sx24FromU32(v: u32) i64 {
    if ((v & 0x0080_0000) != 0) return @as(i64, v) - 0x100_0000;
    return @as(i64, v);
}

/// jr2 (fact 302, 303, 617): the head is a 0x05 ALU word (head[31:30] inert) and the
/// bundle jumps unconditionally to q + 2 * sx14(w1[18:5]) after two delay slots; w1[20:19]
/// inert.
fn execJr2(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try execAlu(gpa, state, bundle[0]);
    const off: i32 = @as(i32, @bitCast(((bundle[1] >> 5) & 0x3FFF) << 18)) >> 18;
    state.pending_jmp_offset = 2 * off;
}

fn execAlu(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // dest s[18:15], a s[14:11], b s[29:26], op [10:5], m [25:23], # [22:19].
    const dest: u32 = (head >> 15) & 0xF;
    const a_f: u32 = (head >> 11) & 0xF;
    const b_f: u32 = (head >> 26) & 0xF;

    // 1329 (provisional): op 0x22 at m 2 into s0, 783's stream-control op, waits like a starved
    // read (784) when the stream is on with no unread bits: a configure run (no packet queued)
    // ends there, as silicon's did, writing nothing after it.  With the stream off it changes
    // nothing (mk93).  With bits queued it runs as an alu into s0.
    if (dest == 0 and (head >> 5) & 0x3F == 0x22 and (head >> 23) & 7 == 2 and state.stream_on and
        state.stream_bit >= state.stream.items.len * 8)
    {
        state.stream_starved = true;
        return;
    }

    // 1729 (kit 585): op 0x20 at m 0 is a stream read: s<dest> <- the next #[22:19] + 1 bits, right- aligned
    // (40098405 2, 400a8405 2, 402a8405 6, 40198405 4 bits).  With the stream off it is the alu's 0.
    if (dest != 0 and head & 0x7F807FFF == 0x40000405 and state.stream_on) {
        state.s[dest] = streamBits(state, ((head >> 19) & 0xF) + 1) orelse return;
        return;
    }

    if (state.stream_on and streamMove(state, head)) return;

    // 1727, 1828 (kit 622): op 0x22 at m 1, # 3 is the variable-length decode, s<dest> <- one symbol by
    // the table at X:[s<a>].  With s0 on either side it is unmeasured.
    if (head & 0x7FF807FF == 0x40980445 and state.stream_on) {
        if (dest == 0 or a_f == 0) return RunError.UnknownForm;
        state.s[dest] = streamVlc(state, state.s[a_f]) orelse return;
        return;
    }

    // fact 70: source 0 reads zero.
    const a_val: u32 = if (a_f == 0) 0 else state.s[a_f];
    const b_val: u32 = if (b_f == 0) 0 else state.s[b_f];

    const result = (try aluWordOv(head, sx24(a_val), sx24(b_val), true)) orelse return RunError.UnknownForm;
    // The plain form refuses exactly the overflows the alu saturates.
    if (state.on_sat != null) {
        _ = aluWord(head, sx24(a_val), sx24(b_val)) catch {
            state.sat_now = true;
        };
    }
    state.s[dest] = result;
}

// ---------------------------------------------------------------------------
// AGU10: address-generation ops indexed by a 4-bit FN field.  Ported from
// the Python ISA model (fact 109).  Values compute over (x, y) and wrap at
// 16 bits (the AGU is a 16-bit address unit, not a 24-bit ALU).
// ---------------------------------------------------------------------------

/// 0x19 s/A slot AGU (fact 149; fn 4 from 164).  fn = w3[24:20].
fn agu3Eval(fn_op: u32, x: u32, y: u32, i: u32) u32 {
    const r: u32 = switch (fn_op & 0x1F) {
        0, 6, 12 => x +% 1,
        1, 7, 13 => x -% 1,
        2, 8, 14 => x +% y,
        3, 9, 15, 23, 24 => x -% y,
        4 => i -% x,
        10 => 0 -% x,
        5, 11, 16, 17 => x,
        18 => y +% 1,
        19 => y -% 1,
        20 => 0 -% y,
        22 => y,
        25 => i,
        21, 26, 27, 28, 29, 30, 31 => x -% i,
        else => unreachable,
    };
    return r & 0xFFFF;
}

/// 0x19 A-register AGU (fact 144; fn 4 from 164).  null = OPEN.
fn aguaEval(fn_op: u32, x: u32, i: u32) ?u32 {
    const r: u32 = switch (fn_op & 0x1F) {
        0, 6, 12 => x +% i +% 1,
        1, 7, 13 => x +% i -% 1,
        2, 3, 5, 8, 9, 11, 14, 15, 17, 23, 24 => x +% i,
        16 => ((x -% 1) >> 1) +% i,
        18 => i +% 1,
        19 => i -% 1,
        20, 22, 25 => i,
        21, 26, 27, 28, 29, 30, 31 => x -% i,
        4 => i -% x,
        else => return null,
    };
    return r & 0xFFFF;
}

/// AGU10 in the forms that carry an immediate i = #h[26:11] (fact 443, 540, 543): fn 10 is
/// y + i; the rest as agu10Eval, which refuses fn 8 (i, unmeasured) and fn 11 (y - i, wedges).
fn agu10ImmEval(fn_op: u32, x: u32, y: u32, i: u32) RunError!u32 {
    if (fn_op & 0xF == 10) return (y +% i) & 0xFFFF;
    return agu10Eval(fn_op, x, y);
}

fn agu10Eval(fn_op: u32, x: u32, y: u32) RunError!u32 {
    const xw: u32 = x & 0xFFFF;
    const yw: u32 = y & 0xFFFF;
    const r: u32 = switch (fn_op & 0xF) {
        0 => xw,
        1 => yw,
        2 => (xw +% 1) & 0xFFFF,
        3 => (yw +% 1) & 0xFFFF,
        4 => (xw -% 1) & 0xFFFF,
        5 => (yw -% 1) & 0xFFFF,
        6 => (xw +% yw) & 0xFFFF,
        7 => (xw -% yw) & 0xFFFF,
        // 8 = "i" (uses an immediate not in this bundle): OPEN here.
        9 => 0,
        // 10 = "y+i", 11 = "y-i": also need the imm form; OPEN here.
        12, 14, 15 => yw,
        13 => (xw +% yw) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    return r;
}

fn execX17Agu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    const s1 = bundle[1];
    const s2 = bundle[2];
    const fn_op: u32 = (s1 >> 24) & 0xF;
    const x_idx: u32 = (s1 >> 5) & 0xF;
    const y_idx: u32 = (s2 >> 1) & 0xF;
    const dest: u32 = (s2 >> 5) & 0xF;

    // fact 70: index 0 reads zero.
    const x_val: u32 = if (x_idx == 0) 0 else state.e[x_idx];
    const y_val: u32 = if (y_idx == 0) 0 else state.r[y_idx];
    const v = try agu10Eval(fn_op, x_val, y_val);
    // s<S1[23:20]> takes the same value (609), measured for fn 0 (x) only.
    const dest_s: u32 = (s1 >> 20) & 0xF;
    if (dest_s != 0 and fn_op != 0) return RunError.UnknownForm;
    if (dest != 0) state.r[dest] = v;
    if (dest_s != 0) state.s[dest_s] = v;
}

/// sm1 ALU is 24-bit wrapping arithmetic.  the Python ISA model calls this
/// mask `M24`; we spell it out.
const M24: u32 = 0x00FF_FFFF;

/// Sign-extend a 24-bit value into an i32.  Negative inputs in M24 encode
/// the high bit at position 23; above that lives junk from any prior OR.
fn sx24(v: u32) i32 {
    const masked: u32 = v & M24;
    if ((masked & 0x0080_0000) != 0) {
        // Sign bit set: subtract 2^24 to get the signed form.
        return @bitCast(masked | 0xFF00_0000);
    }
    return @bitCast(masked);
}

/// Ported from the Python ISA model X17OP.
/// Ops marked OPEN in the python table raise UnknownForm here.
fn x17opEval(op: u32, a: i32, b: i32, n: u32) RunError!u32 {
    const shift: u5 = @intCast(n & 0x1F);
    const result_signed: i64 = switch (op) {
        0 => (@as(i64, a) + @as(i64, b)) << shift, // (a + b) << n
        1 => blk: { // round-half-up shift right: (a + b + (1 << n >> 1)) >> n
            const half: i64 = if (shift == 0) 0 else (@as(i64, 1) << (shift - 1));
            break :blk (@as(i64, a) + @as(i64, b) + half) >> shift;
        },
        3, 15 => @as(i64, a) + @as(i64, b),
        4 => @as(i64, b) - @as(i64, a),
        5 => -@as(i64, a) - @as(i64, b) - 2,
        6 => blk: { // (a xor b) >> n
            const xored: u32 = (@as(u32, @bitCast(a)) ^ @as(u32, @bitCast(b))) & M24;
            break :blk @as(i64, xored >> shift);
        },
        8 => 0,
        9 => @as(i64, b),
        10 => @as(i64, @as(i32, @bitCast(n))),
        11 => @as(i64, b) << shift,
        12, 13, 14 => @as(i64, a),
        else => return RunError.UnknownForm,
    };
    // All results wrap back into 24 bits.
    const wrapped: u32 = @as(u32, @bitCast(@as(i32, @truncate(result_signed)))) & M24;
    return wrapped;
}

fn execX17Alu(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const head = bundle[0];
    const s1 = bundle[1];
    const s2 = bundle[2];

    const op: u32 = (head >> 7) & 0xF;
    const dest_s: u32 = (s1 >> 24) & 0xF;
    const a_field: u32 = (s2 >> 25) & 0xF;
    const b_field: u32 = (s1 >> 16) & 0xF;
    const n: u32 = (s1 >> 20) & 0xF;

    // fact 70: source 0 reads zero, regardless of the register bank.
    const a_val: u32 = if (a_field == 0) 0 else state.s[a_field];
    const b_val: u32 = if (b_field == 0) 0 else state.s[b_field];

    const result = try x17opEval(op, sx24(a_val), sx24(b_val), n);
    // S1 class 000 (554): S2[4:3] = 11 also stores Y:[e<S2[24:21]>] <- s<2*S2[2:0]>, the value
    // before this bundle's write; S2[4:3] = 01 and a zero source index are OPEN.
    if (s1 >> 29 == 0) switch ((s2 >> 3) & 3) {
        3 => {
            const src: u32 = 2 * (s2 & 7);
            if (src == 0) return RunError.UnknownForm;
            const addr = try yAddrE(state, (s2 >> 21) & 0xF);
            state.putY(gpa, addr, state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
        },
        1 => return RunError.UnknownForm,
        else => {},
    };
    state.s[dest_s] = result;
}

/// Run a linear sequence of syllables, walking bundle by bundle until a
/// halt (x17 with S2 class 101) ends the run or we fall off the end.
/// Caller lays syllables out in PC order; multi-lane programs call this
/// once per lane with that lane's stream.  Returns the number of bundles
/// executed; `RunawayProgram` if no halt was seen within 256 bundles.
pub fn runLinear(gpa: std.mem.Allocator, state: *State, syllables: []const u32) RunError!usize {
    return runFrom(gpa, state, syllables, 0, 256);
}

/// The host's two arms (770): pass-1 (+0x984) enters q0; decode (+0x98C) enters at the engine-
/// order syllable the host wrote to +0x988.
/// Called with the pc and syllables of a refused bundle that is then skipped.
pub const UnknownHook = struct {
    ctx: *anyopaque,
    f: *const fn (ctx: *anyopaque, pc: usize, bundle: []const u32) void,
};

pub const Arm = union(enum) { pass1, decode: usize };

/// Run a host arm.  After a 0x08 / 0x0D the next arm is abnormal (block 1 never stores; what runs
/// moves with layout, OPEN): reported as Parked, and the arm after it runs (315, 768, 769).
pub fn arm(gpa: std.mem.Allocator, state: *State, syllables: []const u32, kind: Arm, max_bundles: usize) RunError!usize {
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
    if (entry >= pLen(state, syllables)) return RunError.UnknownBundleLength;
    state.call_base = entry;
    state.call4_base = entry;
    return runFrom(gpa, state, syllables, entry, max_bundles);
}

/// runLinear from syllable `start`, with a bundle budget of `max_bundles`
/// (a codec program runs far past runLinear's 256).
/// True when runFrom must stop before the bundle at pc `i`; uses up one skipped arrival.
fn atBreak(state: *State, i: usize) bool {
    if (state.break_after) |n| if (state.bundles_total >= n) return true;
    if (state.break_at != i) return false;
    if (state.break_skip == 0) return true;
    state.break_skip -= 1;
    return false;
}

pub fn runFrom(gpa: std.mem.Allocator, state: *State, syllables: []const u32, start: usize, max_bundles: usize) RunError!usize {
    var i: usize = start;
    var bundles_run: usize = 0;
    var shadow: ?u8 = null;
    // Inside x17.ms 010's shadow a Y store is lost or misaddressed (fact 465): refused.
    var wedge_shadow = false;
    // 1618, 1620, 1623, 1625 (kits 477, 480, 482..484, mk89): after a long END the bundles ending within 27
    // syllables of its last one run, and a taken jump's two delay bundles run even past that (the route's
    // 00000002 2000a118 .., 00000003 3fe8a119 ..'s second).  Null outside such a shadow.
    var long_limit: ?usize = null;
    // The gap since the latest halt-deadline armer (fact 98, 477, 484), null when none ran.
    var since_armer: ?DeadlineGap = null;
    const lane0: usize = state.cur_lane;
    // 842: the doubling ends with the run's halt; the next run starts without it.
    defer if (state.halted or state.silent_stop) {
        state.x00_double = false;
    };
    state.halted = false;
    state.silent_stop = false;
    state.stop_now = false;
    state.arm_now = false;
    state.stream_starved = false;
    state.cur_prog = syllables;
    state.p_flow +%= 1;
    var next_seq: usize = start;
    var pbuf: [8]u32 = undefined;
    // 1195: under a table, P is q0..0x7FFF through entries 0 and 1; `direct` keeps the plain
    // slice of the program where they leave fetch alone and nothing rewrote P.
    const p_len = pLen(state, syllables);
    const stock = if (state.map) |*t| memmap.pStock(t) else true;
    if (state.map) |*t| if (memmap.pFetch(t, 0) == .stopped) {
        // a = 1 with c = 1 in entry 0 or 1: fetch delivers nothing usable; the pc creeps some
        // 18 syllables on, nothing stores and the run never completes.
        state.silent_stop = true;
        return 0;
    };
    while (i < p_len) : (bundles_run += 1) {
        if (bundles_run >= max_bundles) return RunError.RunawayProgram;
        // 1191c, 1192a, 1193: a taken jump (any break from straight-line order) refills the fetch-ahead
        // window; a jump not taken keeps it.
        if (i != next_seq) state.p_flow +%= 1;
        const head = if (stock and i < syllables.len) state.fetch(syllables, i) else try state.syllableAt(syllables, i) orelse break;
        // Each syllable sits in lane (position mod 4) (fact 21).
        state.cur_lane = @intCast((lane0 + i) & 3);
        var len = bundleLen(head) orelse return RunError.UnknownBundleLength;
        // st pairs with a class-001 or (899) class-011 second; other words stay x17's own
        // one-word st, which silicon never runs (899: every st there has a second).
        if (head & 0x1F == 0x0F and head >> 29 == 1 and len == 2) {
            const second = if (i + 1 < p_len) try state.syllableAt(syllables, i + 1) else null;
            if (second == null or !stSecond(second.?)) len = 1;
        }
        if (i + len > p_len) return RunError.UnknownBundleLength;
        if (long_limit) |lim| if (i + len > lim and state.jump_delay == 0) return bundles_run;
        const direct = stock and i + len <= syllables.len and state.p_patches.count() == 0;
        const slice = if (direct) syllables[i .. i + len] else blk: {
            for (0..len) |k| pbuf[k] = try state.syllableAt(syllables, i + k) orelse return RunError.UnknownBundleLength;
            break :blk pbuf[0..len];
        };
        next_seq = i + len;
        state.bundle_end = i + len - 1;
        const pc_at_bundle = i;
        state.pc = i;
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
        if (wedge_shadow) {
            var before = state.y_mem.clone(gpa) catch return RunError.OutOfMemory;
            defer before.deinit(gpa);
            try executeBundle(gpa, state, slice);
            if (!sameY(&before, &state.y_mem)) {
                if (!state.resume_after_wait) return RunError.UnknownForm;
                if (shadow == 1) std.mem.swap(Mem, &before, &state.y_mem);
            }
        } else {
            // 842: under the x00 selector the x18 class-000 step + store and ystm run twice; a
            // store-out tail (rop, x17.styi) ran once.  Other forms: unmeasured, run once.
            const reps: u8 = if (state.x00_double and doublesUnder842(slice)) 2 else 1;
            for (0..reps) |_| executeBundle(gpa, state, slice) catch |e| {
                const hook = state.on_unknown orelse return e;
                if (e != RunError.UnknownForm) return e;
                hook.f(hook.ctx, i, slice);
                break;
            };
        }
        if (state.on_bundle) |hk| hk.f(hk.ctx, .after, i, slice);
        if (state.sat_now) {
            state.sat_now = false;
            if (state.on_sat) |hk| hk.f(hk.ctx, i, slice);
        }
        if (state.stream_starved) {
            // 784: the read waits for the next packet and nothing in its bundle ran; the
            // caller queues bytes and resumes with runFrom at state.pc.  Inside a jump's delay
            // or a stop's shadow unmeasured.
            if (state.jump_delay > 0 or state.pending_jmp_offset != null or shadow != null) return RunError.UnknownForm;
            return bundles_run;
        }
        if (state.stop_now) {
            // 667: the store lands and the engine never reaches the next bundle; inside a
            // jump's delay or a stop's shadow unmeasured.
            state.stop_now = false;
            if (state.jump_delay > 0 or state.pending_jmp_offset != null or shadow != null) return RunError.UnknownForm;
            state.silent_stop = true;
            return bundles_run + 1;
        }
        updateE0(state, slice);
        state.e11_dec_run = if (isE11Counter(slice)) state.e11_dec_run +| 1 else 0;
        state.since_st_wr = if (isStWr(slice)) 0 else state.since_st_wr +| 1;
        var yields = false;
        if (shadow == null) {
            if (isHaltBundle(slice)) {
                if (since_armer) |g| {
                    if (!g.completes()) return RunError.HaltDeadline;
                    // 1196: any halt inside an armed deadline is a yield.
                    yields = true;
                }
            } else if (state.arm_now) {
                state.arm_now = false;
                since_armer = .{ .limit = 7 };
            } else if (deadlineLimit(slice)) |limit| {
                since_armer = .{ .limit = limit };
            } else if (since_armer) |*g| g.words += slice.len;
        }
        i = i + len + state.skip_after - state.skip_back;
        state.skip_after = 0;
        state.skip_back = 0;
        if (long_limit != null) {
            // 1623 (kit 483): inside the shadow a not-taken x03 jr cancels the stop and the
            // program runs on; a taken one runs its two delay bundles and resumes 24 syllables
            // past its target (q + off + 24; -14 and -6 measured), fetch still bounded.
            const jr = state.shadow_jr;
            state.shadow_jr = .none;
            if (jr == .not_taken) {
                long_limit = null;
                state.halted = false;
            } else if (jr == .taken) {
                // 1624 (kits 482, 483 against pkt_k1 / mk89): fetch has stopped at the limit and
                // a 24-syllable ring holds [limit - 24, limit); a target still in it is jumped to,
                // an older one lands on its slot's newer occupant, target + 24.
                if (state.pending_jmp_offset) |*off| {
                    const t: i64 = @as(i64, @intCast(pc_at_bundle)) + off.*;
                    if (t < @as(i64, @intCast(long_limit.?)) - 24) off.* += 24;
                }
            }
            if (state.end_pending and state.end_long) {
                // 1620 (kit 480): a nested long END bounds fetch at 24 past its own end.
                state.end_pending = false;
                state.end_long = false;
                if (long_limit != null) long_limit = i + 24 else {
                    state.halted = true;
                    long_limit = i + 27;
                }
                continue;
            }
            if (isHaltBundle(slice) or state.end_pending or state.stop_pending or state.wedge_pending) {
                if (long_limit != null) return RunError.UnknownForm;
            }
        } else state.shadow_jr = .none;
        // The stop has a shadow (fact 72): an ldi and a st + wr after it
        // still run and the next pair does not; two bundles, exact count OPEN.
        if (shadow) |*n| {
            if (n.* == 0 and wedge_shadow and state.resume_after_wait) {
                wedge_shadow = false;
                shadow = null;
                continue;
            }
            if (n.* == 0) return bundles_run + 1;
            n.* -= 1;
            continue;
        }
        if (isHaltBundle(slice)) {
            // 1196: a second halt 0 or 1 syllables after this one (an older program's, left in
            // P) keeps completion from rising: the engine goes back to q0 / q1 and runs on.
            if (state.jump_delay == 0 and (haltAt(state, syllables, i) or haltAt(state, syllables, i + 1))) {
                state.silent_stop = true;
                return bundles_run + 1;
            }
            state.halted = true;
            // 1196: after a yield the next +0x98C arm resumes here; after a plain halt, at the entry.
            state.yield_at = if (yields and state.jump_delay == 0) i else null;
            if (state.jump_delay > 0) {
                // A halt in a taken jump's delay slot (681): the target bundle runs once, then
                // the engine stops.  Measured with the halt in slot 1 (nothing after it) and
                // with nop + halt; a working bundle in slot 2 after a slot-1 halt is unmeasured.
                if (state.jump_delay == 2 and i < p_len and (try state.syllableAt(syllables, i) orelse 0x40000005) != 0x40000005) return RunError.UnknownForm;
                i = state.jump_target;
                state.jump_delay = 0;
                shadow = 0;
                continue;
            }
            shadow = 1;
            continue;
        }
        if (state.end_pending) {
            // 759: like a halt, two delay slots then the stop; inside a jump's delay unmeasured.
            state.end_pending = false;
            if (state.jump_delay > 0) return RunError.UnknownForm;
            state.halted = true;
            if (state.end_long) {
                state.end_long = false;
                long_limit = i + 27;
                continue;
            }
            shadow = 1;
            continue;
        }
        if (state.wedge_pending) {
            // S1[22:20] = 010: two more bundles, then a stop no poll sees (fact 457, 465).
            state.wedge_pending = false;
            wedge_shadow = true;
            shadow = 1;
            continue;
        }
        if (state.stop_pending) {
            // x17e's stop: one more bundle runs, the next does not (fact 448).
            state.stop_pending = false;
            state.halted = true;
            shadow = 0;
            continue;
        }
        // Resolve a pending jmp/br/bcc issued by this bundle.  Target is syllable offset relative to the jump
        // bundle's own start.  TWO delay-slot bundles run before the jump fires (fact 94).  1533 (mk383,
        // ck17): a jump issued in another's delay slot leaves that one live.  00004000 00340000 .. / c0000003
        // 20180001 .. / c0000003 20000001 .. each jump to c0000003 20000001 .. from the slot of the one
        // before, so c0000003 20000001 .. repeats alone and its slot words 20f4a070 406e0000 / 6a000019
        // 00070816 .. run once, at the exit; entered at c0000003 20000001 .. (no jump in flight) both slots
        // run every pass (675, 680).
        if (state.pending_jmp_offset) |off| {
            const target_i64: i64 = @as(i64, @intCast(pc_at_bundle)) + off;
            // A target past the program only matters if the jump fires (948: a halt in the
            // delay slots stops first); it is checked there.
            if (target_i64 < 0) return RunError.UnknownBundleLength;
            const new_delay: u8 = if (state.jump_one_slot) 1 else 2;
            state.jump_one_slot = false;
            state.pending_jmp_offset = null;
            // 1591 (kits 446, 447, retracting 1537's cancel): a jump issued in another's first or second slot
            // queues, br and x16 alike: the first fires after its own two slots, the second after its own
            // (ck21's 4c021626 / 00400030 26380000 repeat 4c021626 / 00400010 26380000 but for one immediate,
            // which 1537 read as a cancel).
            if (state.jump_delay > 0 and !state.jump_no_slot and !state.call_pending and !state.call_pending_moves) {
                // The live jumps age by this bundle; the new one queues behind them.
                if (state.jump2_delay > 0) state.jump2_delay -= 1;
                state.jump_delay -= 1;
                if (state.jump_delay == 0) {
                    if (state.jump_target > p_len) return RunError.UnknownBundleLength;
                    i = state.jump_target;
                    state.jump_target = state.jump2_target;
                    state.jump_delay = state.jump2_delay;
                    state.jump2_delay = 0;
                }
                if (state.jump_delay == 0) {
                    state.jump_target = @intCast(target_i64);
                    state.jump_delay = new_delay;
                } else if (state.jump2_delay == 0) {
                    state.jump2_target = @intCast(target_i64);
                    state.jump2_delay = new_delay;
                } else return RunError.UnknownForm;
            } else {
                state.jump_target = @intCast(target_i64);
                state.jump_delay = new_delay;
                if (state.jump_no_slot) {
                    state.jump_no_slot = false;
                    state.jump_delay = 0;
                    if (state.jump_target > p_len) return RunError.UnknownBundleLength;
                    i = state.jump_target;
                }
            }
        } else if (state.jump_delay > 0) {
            if (state.jump2_delay > 0) state.jump2_delay -= 1;
            state.jump_delay -= 1;
            if (state.jump_delay == 0) {
                if (state.call_pending) {
                    state.link = i;
                    state.call_pending = false;
                }
                // 1202: a call or a return moves A26..A30.
                if (state.call_pending_moves) {
                    state.a_undef |= State.a_call_moved;
                    state.call_pending_moves = false;
                }
                if (state.jump_target > p_len) return RunError.UnknownBundleLength;
                i = state.jump_target;
                if (state.jump2_delay > 0) {
                    state.jump_target = state.jump2_target;
                    state.jump_delay = state.jump2_delay;
                    state.jump2_delay = 0;
                }
            }
        }
    }
    return bundles_run;
}

/// Syllables a run can reach: the program's, or under a table all of P (fact 1195).
fn pLen(state: *const State, syllables: []const u32) usize {
    return if (state.map != null) @max(syllables.len, memmap.p_syllables) else syllables.len;
}

pub fn bundleLen(head: u32) ?u8 {
    return isa.bundleLen(head);
}

/// e0 is no register (fact 65, 466, 468, 470): after ldi, lde e0, a 0x05 alu/movb (the
/// nop included), a pc14 pair loading an immediate and the st pair it is that word's [20:5];
/// an x19alu and an lde e<k != 0> leave it. No general rule is known: after anything else e0
/// is unknown, and a Y address read through it is refused.
/// 1320: the bundles that count e11 down ahead of the repeating x18.
fn isE11Counter(b: []const u32) bool {
    if (b.len == 2) return b[0] == 0x00400010 and b[1] == 0xA0076560;
    return b.len == 4 and b[0] == 0x00000018 and b[1] == 0xC9800020 and b[3] == 0x0C000101 and
        (b[2] == 0x004180EE or b[2] == 0x002180EE or b[2] == 0x000180EE);
}

fn updateE0(state: *State, b: []const u32) void {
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
    if (low5 == 0x0F and b.len == 2 and h >> 29 == 1 and b[1] & 0xE0018000 == 0x20018000 and !isSt1384(b)) {
        state.e0_known = true; // execStY wrote it (65)
        return;
    }
    if (low5 == 0x19 and b.len == 4 and b[1] >> 29 == 0 and b[2] >> 29 == 4 and b[3] >> 29 == 4) return;
    state.e0_known = false;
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
fn yAddrE(state: *const State, k: u32) RunError!u32 {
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

/// Words between an armer and the halt: the halt completes while they stay within the armer's
/// limit (fact 484, 485: after an x18 armer 7 nops complete, and so do 5 nops and a
/// two-word st pair, while 6 and the pair park). The unit may be cycles (OPEN).
const DeadlineGap = struct {
    limit: usize,
    words: usize = 0,

    fn completes(g: DeadlineGap) bool {
        return g.words <= g.limit;
    }
};

/// Bundles that arm the halt deadline, with their limit: an x17 with S1[15] = 1 that does not
/// halt, S2 class 000, 101 or 111 (fact 98), limit 8 (the bare continuing x17 of 484;
/// 98's store-carrying x17 allowed 7, a form x17 does not separate yet); an x02 with w2[30] = 1 (477) and an
/// x18 class 000 with w2[18:17] = 10 (483), limit 7 (484); an x03 with w2[31:29] = 010, an lde
/// with h[30] = 0 and an rop with h[31] = 1 (479), limit 7 by analogy.
fn deadlineLimit(bundle: []const u32) ?usize {
    if (bundle[0] & 0x1F == 0x17) return if (isDeadlineArmer(bundle)) 8 else null;
    return if (isDeadlineArmer(bundle)) 7 else null;
}

const not_armers = [_][]const u32{
    &.{ 0x80000457, 0xE98B8006, 0x01E2406E },
    &.{ 0xD0000457, 0xF9938303, 0x01E2406E },
    &.{ 0xD00000D7, 0x68128303, 0x05E48077 },
    &.{ 0x00000017, 0x77018000, 0xA0000042 },
};

fn isDeadlineArmer(bundle: []const u32) bool {
    const low5 = bundle[0] & 0x1F;
    // S2 classes 000, 101 and 111 are the measured ones; a class-011 store's S1[15] is its e
    // field's low bit and does not arm (479).
    if (low5 == 0x17 and bundle.len >= 3) {
        // 1718 (kits 575, 577): 80000457 e98b8006 .., d0000457 f9938303 .. and d00000d7 68128303 .. fit the
        // class but do not arm: their kits ran a whole dump on to the halt.  Which bit spares them is OPEN.
        for (not_armers) |w| if (std.mem.eql(u32, bundle, w)) return false;
        const cls = bundle[2] >> 29;
        return (cls == 0 or cls == 5 or cls == 7) and (bundle[1] >> 15) & 1 == 1;
    }
    if (low5 == 0x02 and bundle.len >= 6) return (bundle[2] >> 30) & 1 == 1;
    // 483: x18 class 000 with w2[18] = 1 arms, and w2[17] = 1 cancels it.
    if (low5 == 0x18 and bundle.len >= 4 and bundle[3] >> 29 == 0) return bundle[2] & 0x60000 == 0x40000;
    if (low5 == 0x03 and bundle.len >= 6) return bundle[2] >> 29 == 0b010; // 479
    // 479: lde with h[30] = 0 (lde.arm, A0000026) and rop with h[31] = 1 (882000E7, which x17
    // does not execute yet).
    if (bundle.len == 1 and low5 == 0x06 and (bundle[0] >> 30) & 1 == 0) return true;
    // 1581 (kit 437): class 110's cc2c2107 does not arm (its kit halted c0000016 00040007 .. words later), so
    // only 479's class 100 does.
    if (bundle.len == 1 and low5 == 0x07 and bundle[0] >> 29 == 0b100) return true;
    // 1821 (kit 619): 00000019 0002a370 ..; its w2[30:29] is 10 where 00000019 0002a370 ..'s 01 does not arm.
    // Only that word.
    if (wordsEq(bundle, &.{ 0x00000019, 0x0002A370, 0x42000082, 0xD4000900 })) return true;
    return false;
}

/// Whether a halt bundle starts at logical syllable q (fact 1196).
fn haltAt(state: *const State, syllables: []const u32, q: usize) bool {
    var b: [3]u32 = undefined;
    for (&b, 0..) |*w, k| w.* = (state.syllableAt(syllables, q + k) catch return false) orelse return false;
    return isHaltBundle(&b);
}

/// 1710's words: the s register read into, and the bit count (0: s4).
fn sectionRead(bundle: []const u32) ?struct { dest: usize, fixed: usize } {
    if (wordsEq(bundle, &.{ 0xD0869416, 0x02304507, 0x60002000 })) return .{ .dest = 2, .fixed = 4 };
    if (wordsEq(bundle, &.{ 0x000A2451, 0x34C41B00 })) return .{ .dest = 4, .fixed = 0 };
    if (wordsEq(bundle, &.{ 0xC4000018, 0x00000242, 0x20000010, 0xA022AB80 })) return .{ .dest = 2, .fixed = 0 };
    return null;
}

/// 1708's words; 13 on have no generic.
const words1708 = [_][]const u32{
    &.{ 0x00000017, 0x520B0160, 0x41FF6C00 }, // 1
    &.{ 0x000001C2, 0x00000100, 0x00012000, 0x01600000, 0x00001038, 0xE0000024 }, // 2
    &.{ 0x00000237, 0xABA00008, 0x05E28859 }, // 3
    &.{ 0x00041770, 0x40172000 }, // 4
    &.{ 0x00200214, 0xB3600D00 }, // 5
    &.{ 0x004801D6, 0x01402000, 0xA122A100 }, // 6
    &.{ 0x0E000010, 0xA4F7E5EE }, // 7
    &.{ 0x1C000016, 0x00F50000, 0xE9750002 }, // 8
    &.{ 0x50006804, 0x00000503, 0x00140000, 0x30000000, 0x00000828, 0x33040000 }, // 9
    &.{ 0x51149004, 0x00000503, 0x00000000, 0x00500000, 0x00142838, 0x05404000 }, // 10
    &.{ 0x8C000016, 0x00000005, 0x84000044 }, // 11
    &.{ 0xC0000001, 0x00000587, 0x28000000, 0x00050140, 0x2E080000, 0x00000900, 0x00000000 }, // 12
    &.{ 0x00600036, 0xC1046000, 0x4000E580 }, // 13
    &.{ 0x09DA1BB0, 0x84004000 }, // 14
    &.{ 0x2200000E, 0x42750400 }, // 15
};

/// 1708: the registers the block's words read, taken before the generic runs.
const Pre1708 = struct {
    k: usize,
    s: [16]u32,
    e: [16]u32,
    r3: u32,
    r8: u32,
    a10: u32,
    p1: bool,
    p2: bool,

    fn read(state: *const State, bundle: []const u32) ?Pre1708 {
        const k = inline for (words1708, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        return .{ .k = k, .s = state.s, .e = state.e, .r3 = state.r[3] & 0xFFFF, .r8 = state.r[8] & 0xFFFF, .a10 = state.readA(10) & 0xFFFF, .p1 = state.p[1] != 0, .p2 = state.p[2] != 0 };
    }

    fn alone(pre: Pre1708) bool {
        return pre.k >= 13;
    }

    /// A countdown: e<i> - 1, p<j> <- new e > 0, signed 16.
    fn count(pre: Pre1708, state: *State, i: usize, j: usize) void {
        const v = (pre.e[i] -% 1) & 0xFFFF;
        state.e[i] = v;
        state.p[j] = @intFromBool(v != 0 and v < 0x8000);
    }

    fn apply(pre: Pre1708, state: *State) void {
        switch (pre.k) {
            6 => { // what could set p1 is OPEN: clear with s, e, R and A all zero too
                state.e[5] = pre.e[9];
                state.r[5] = pre.e[9];
                state.p[1] = 0;
            },
            12 => {
                state.e[15] = pre.r8;
                state.setA(10, (pre.a10 +% 0x1704) & 0xFFFF);
            },
            7 => pre.count(state, 15, 2),
            1, 4 => state.e[11] = (pre.e[11] +% 1) & 0xFFFF,
            10 => { // the generic's e5 goes to e6; s7 is the codebook A10 points at (ck147)
                state.s[7] = (state.getX(pre.a10) orelse 0) & M24;
                state.e[6] = state.e[5];
                state.e[5] = pre.e[5];
            },
            9 => { // the generic's e3 goes to e6, its e6 to A10
                state.setA(10, state.e[6]);
                state.e[6] = state.e[3];
                state.e[3] = pre.e[3];
            },
            // 1738: the section's width over the codebook's dimension, whose log2 is s4 (0 in the kits,
            // whose s4 is past any shift).  s2, e2 and R7 all hold the width; s2 is read (kit 596).
            11 => state.e[11] = (pre.s[2] >> @intCast(@min(pre.s[4], 24))) & 0xFFFF,
            5 => state.e[6] = pre.e[11],
            3 => {
                state.s[4] = if (pre.p1) pre.s[2] else (0 -% pre.s[2]) & M24;
                pre.count(state, 6, 1);
            },
            8 => state.e[15] = pre.s[4] & 0xFFFF,
            2 => state.p[9] = 0, // as 1: never seen set
            13 => {
                state.s[3] = 1;
                state.r[7] = pre.r3;
            },
            14 => {
                state.s[4] = pre.s[2] & pre.s[3];
                state.p[2] = @intFromBool(state.s[4] & M24 == 0);
            },
            15 => if (!pre.p2) {
                state.s[4] = (0 -% pre.s[4]) & M24;
            },
            else => unreachable,
        }
    }
};

/// 1715 (kits 575, 577): the Huffman handlers, 1c000016 00d50005 .. to 20003804 00000500 ..: what they write
/// beside the generic. From 282151d3 a4018000 on the generic does not run.
const words1715 = [_][]const u32{
    &.{ 0x00000018, 0x49400050, 0x800380E6, 0x0A000001 }, // 1
    &.{ 0x000001C2, 0x00000068, 0x000E0000, 0x48000000, 0x08000810, 0xA0060880 }, // 2
    &.{ 0x00040CD0, 0x40172000 }, // 3
    &.{ 0x09390235, 0xA40EE810 }, // 4
    &.{ 0x09821BF1, 0x20C01B00 }, // 5
    &.{ 0x09821BF1, 0x34074100 }, // 6
    &.{ 0x1C000016, 0x00650004, 0xE6100000 }, // 7
    &.{ 0x1C000016, 0x00B00016, 0x89FFF404 }, // 8
    &.{ 0x1C000016, 0x00D50005, 0xFE100000 }, // 9
    &.{ 0x1C000016, 0x00F50005, 0xFE100000 }, // 10
    &.{ 0x20003804, 0x00000500, 0, 0x40200000, 0x00000818, 0x27002600 }, // 11
    &.{ 0x3C0F8123, 0, 0x01000000, 0x6800280A, 0x25880850, 0x20100100 }, // 12
    &.{ 0x3C0F8123, 0, 0x01000000, 0x7800280A, 0x25880840, 0x20100100 }, // 13
    &.{ 0x9C000016, 0x00B00013, 0x85FFF204 }, // 14
    &.{ 0x00000017, 0xB7300040, 0x41FEEC0A }, // 15
    &.{ 0x02C07774, 0xC2034000 }, // 16
    &.{ 0x0C9001D7, 0x000C0400, 0x48000154 }, // 17
    &.{ 0x2200000E, 0x22750200 }, // 18
    &.{ 0x282151D3, 0xA4018000 }, // 19
    &.{ 0x285241D3, 0xA8018000 }, // 20
    &.{ 0x80000457, 0xE98B8006, 0x01E2406E }, // 21
    &.{ 0xD00000D7, 0x68128303, 0x05E48077 }, // 22
    &.{ 0xD0000457, 0xF9938303, 0x01E2406E }, // 23
};

/// 1715: the registers those words read, taken before the generic runs.
const Pre1715 = struct {
    k: usize,
    s: [16]u32,
    e: [16]u32,
    r: [16]u32,
    a10: u32,
    yd: u32,
    p2: bool,

    fn read(state: *const State, bundle: []const u32) ?Pre1715 {
        const k = inline for (words1715, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        return .{ .k = k, .s = state.s, .e = state.e, .r = state.r, .a10 = state.readA(10) & 0xFFFF, .yd = state.yd, .p2 = state.p[2] != 0 };
    }

    fn alone(pre: Pre1715) bool {
        return pre.k >= 15;
    }

    /// A countdown: e<i> - 1, p<j> <- new e > 0, signed 16.
    fn count(pre: Pre1715, state: *State, i: usize, j: usize) void {
        const v = (pre.e[i] -% 1) & 0xFFFF;
        state.e[i] = v;
        state.p[j] = @intFromBool(v != 0 and v < 0x8000);
    }

    /// 1737: 80000457 e98b8006 .. and d0000457 f9938303 .. load s1 / s2 with 1727's decode through the table
    /// at s7 (`yd`): kits 575 and 577 have both words read one value, that only the s registers move.  With
    /// the stream off they load the Y latch (INFERRED).
    fn apply(pre: Pre1715, state: *State) void {
        switch (pre.k) {
            9 => {
                state.e[13] = pre.s[15] & 0xFFFF;
                state.setA(10, pre.s[15] & 0xFFFF);
            },
            10 => {
                state.e[15] = pre.s[15] & 0xFFFF;
                state.setA(10, pre.s[15] & 0xFFFF);
            },
            7 => {
                state.e[6] = pre.s[3] & 0xFFFF;
                state.setA(8, pre.s[3] & 0xFFFF);
            },
            8 => state.e[12] = pre.s[4] & 0xFFFF,
            14 => state.e[7] = pre.s[2] & 0xFFFF,
            12, 13 => { // 0x12C4 - A10: what it counts is OPEN
                state.s[15] = (pre.s[15] +% 1) & M24;
                state.setA(10, (0x12C4 -% pre.a10) & 0xFFFF);
            },
            3 => state.e[6] = (pre.e[6] +% 1) & 0xFFFF,
            4 => {
                state.s[2] = if (pre.p2) pre.s[2] else (0 -% pre.s[2]) & M24;
                pre.count(state, 13, 2);
            },
            // 1740: the quad codes pack four values in one symbol, low bits first; s3 is the mask.
            // The kits' s3 holds every bit of their s2, so they show a copy.
            5, 6 => state.s[4] = pre.s[2] & pre.s[3],
            2 => {
                state.e[13] = pre.s[2] & 0xFFFF;
                state.setA(7, pre.s[2] & 0xFFFF);
            },
            1 => pre.count(state, 9, 5),
            11 => {
                state.s[3] = (pre.r[4] +% 7) & 0xFFFF;
                state.r[4] = (pre.r[4] +% 7) & 0xFFFF;
                state.e[7] = pre.e[7];
            },
            19 => state.s[2] = (pre.s[10] +% pre.s[4]) & M24,
            20 => state.s[4] = (pre.s[10] +% pre.s[8]) & M24,
            18 => if (!pre.p2) {
                state.s[2] = (0 -% pre.s[2]) & M24;
            },
            16 => state.r[10] = pre.r[3] & 0xFFFF,
            17 => {
                state.e[12] = pre.s[4] & 0xFFFF;
                state.r[10] = (pre.r[10] +% 1) & 0xFFFF;
            },
            15 => { // back 5 while p5 is set
                state.s[3] = (pre.e[2] -% pre.r[5]) & M24;
                if (state.p[5] != 0) state.pending_jmp_offset = -5;
            },
            21 => {
                state.s[1] = pre.yd;
                state.e[13] = pre.e[15];
                pre.count(state, 11, 1);
            },
            23 => {
                state.s[2] = pre.yd;
                state.e[7] = (pre.r[10] +% pre.e[15]) & 0xFFFF;
                pre.count(state, 11, 1);
            },
            22 => {
                // 1740: on to the next value of the symbol.  INFERRED: the shift is s5, the width of
                // one value; in the kits every register is past any shift.
                state.s[2] = (pre.s[2] & M24) >> @intCast(@min(pre.s[5], 24));
                state.e[7] = (pre.r[10] +% pre.e[15]) & 0xFFFF;
                pre.count(state, 13, 2);
            },
            else => unreachable,
        }
    }
};

/// 1719 (kits 578, 581): a run of words: what they write beside, or in place of, the generic. From 18002017
/// a0020592 .. on the generic does not run.
const words1719 = [_][]const u32{
    &.{ 0x00000003, 0x0002A068, 0x074160E4, 0x00000007, 0x0000C000, 0x40000110 }, // 1
    &.{ 0x00000019, 0x0002A3B8, 0x330000E2, 0xC4002200 }, // 2
    &.{ 0x0000C002, 0x0002A030, 0x00000024, 0x30180000, 0x00000808, 0x40000800 }, // 3
    &.{ 0x00040EF0, 0x40174000 }, // 4
    &.{ 0x00054E17, 0x00072200, 0x80050500 }, // 5
    &.{ 0x005001D9, 0x0002A048, 0x3300A0EA, 0xD0000180 }, // 6
    &.{ 0x00A00110, 0xA6060001 }, // 7
    &.{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004 }, // 8
    &.{ 0x18001804, 0x01B00528, 0x18000000, 0x00180000, 0x00000810, 0x25000000 }, // 9
    &.{ 0x189CD401, 0x00000501, 0xE8014000, 0x60000100, 0, 0xC4000900, 0 }, // 10
    &.{ 0x1C000016, 0x00B0005F, 0x89FFF604 }, // 11
    &.{ 0x28000457, 0x28D10380, 0x01561073 }, // 12
    &.{ 0x40400070, 0xAC060008 }, // 13
    &.{ 0xA3EE60B2, 0x36780000 }, // 14
    &.{ 0xA8008001, 0x00000583, 0xF802C000, 0x000000E0, 0x000040E0, 0xC0003900, 0 }, // 15
    &.{ 0xA897D417, 0x08002D03, 0x60002002 }, // 16
    &.{ 0xC0000416, 0x92404384, 0x6000201C }, // 17
    &.{ 0xFFFFF9C2, 0x00000107, 0x00006000, 0x02180000, 0x00001038, 0xE0000024 }, // 18
    &.{ 0x000001C2, 0x00000068, 0x00C00000, 0x00280008, 0x10000810, 0x99420080 }, // 19
    &.{ 0x05840017, 0x10390080, 0x40000006 }, // 20
    &.{ 0x18002017, 0xA0020592, 0x6025B800 }, // 21
    &.{ 0x20000019, 0x3FA40088, 0x00050000, 0xE0000001 }, // 22
};

const Pre1719 = struct {
    k: usize,
    s: [16]u32,
    e: [16]u32,
    r: [16]u32,
    a7: u32,
    a8: u32,
    a10: u32,

    fn read(state: *const State, bundle: []const u32) ?Pre1719 {
        const k = inline for (words1719, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        return .{ .k = k, .s = state.s, .e = state.e, .r = state.r, .a7 = state.readA(7) & 0xFFFF, .a8 = state.readA(8) & 0xFFFF, .a10 = state.readA(10) & 0xFFFF };
    }

    fn alone(pre: Pre1719) bool {
        return pre.k >= 19;
    }

    fn signed(v: u32) u32 {
        return @as(u32, @bitCast(@as(i32, @intCast(sx16(v & 0xFFFF))))) & M24;
    }

    fn apply(pre: Pre1719, state: *State) void {
        switch (pre.k) {
            7 => state.e[8] = pre.e[3],
            6 => state.p[5] = 1,
            14 => {
                state.s[1] = signed(state.s[1]);
                state.p[11] = @intFromBool(pre.a8 == 0);
            },
            10 => {
                state.e[2] = (pre.r[3] +% 0x139A) & 0xFFFF;
                state.p[5] = @intFromBool(pre.a8 == 0);
            },
            9 => {
                state.s[2] = (pre.r[3] +% 3) & 0xFFFF;
                state.e[5] = pre.e[5];
                if (state.p[5] != 0) state.pending_jmp_offset = 0x6C;
            },
            13 => state.e[2] = (pre.e[6] -% 1) & 0xFFFF,
            3 => state.e[6] = pre.e[6],
            2 => state.r[4] = (pre.e[2] -% pre.r[4]) & 0xFFFF,
            17 => {
                state.s[3] = signed(state.s[3]);
                state.e[9] = state.s[3] & 0xFFFF;
            },
            15 => {
                state.e[7] = (pre.r[5] -% 0x10) & 0xFFFF;
                state.p[11] = @intFromBool(pre.a7 == 0);
            },
            1 => {
                state.e[13] = (pre.s[2] *% pre.s[7]) & 0xFFFF;
                state.p[11] = @intFromBool(sx16(pre.a7) <= 0);
            },
            16 => {
                state.e[6] = pre.e[6];
                state.e[7] = (pre.r[5] +% 0x12FA) & 0xFFFF;
                state.r[5] = 0;
            },
            12 => {
                state.s[4] = signed(state.s[4]);
                // 1736: a TNS coefficient, the next R5 bits (694520c5 and 690220c5 extend its sign).
                state.s[10] = streamBits(state, pre.r[5] & 0x1F) orelse 0;
                state.p[11] = @intFromBool(sx16(state.e[12]) > 0);
            },
            11 => state.e[14] = pre.s[4] & 0xFFFF,
            4 => state.e[7] = (pre.e[7] +% 1) & 0xFFFF,
            18 => state.p[3] = 0,
            8 => {
                state.s[7] = pre.r[12] & 0xFFFF;
                state.setA(8, (pre.a10 << 1) & 0xFFFF);
            },
            5 => {
                state.e[9] &= 0xFFFF;
                state.p[1] = @intFromBool(sx16(state.e[9]) > 0);
            },
            21 => {
                state.e[4] = (pre.r[3] -% 4) & 0xFFFF;
                if (state.p[2] != 0) state.pending_jmp_offset = 0x96;
            },
            20 => {
                state.s[3] = pre.e[4];
                state.e[9] = pre.e[4];
                state.setA(8, pre.r[3] & 0xFFFF);
            },
            22 => {
                state.r[5] = pre.r[4] & 0xFFFF;
                if (state.p[1] != 0) state.pending_jmp_offset = 0xFE9;
            },
            19 => {
                const v = (pre.a8 -% pre.r[5]) & 0xFFFF;
                state.s[2] = signed(v);
                state.e[13] = pre.s[4] & 0xFFFF;
                state.r[5] = v;
            },
            else => unreachable,
        }
    }
};

/// 1730 (kit 586): a run of words: what they write beside the generic, or in its place.
const words1730 = [_][]const u32{
    &.{ 0x00000002, 0x0000A0B8, 0x0002042C, 0x00000001, 0x00122808, 0x00404A00 }, // 1
    &.{ 0x00000002, 0xC0000170, 0x0004A000, 0x75000002, 0x00044835, 0x30001E00 }, // 2
    &.{ 0x00000003, 0x00000170, 0x0140A000, 0x57001405, 0x01004835, 0x30300100 }, // 3
    &.{ 0x00000017, 0x36040080, 0x41F18623 }, // 4
    &.{ 0x00000018, 0x21040000, 0x00000066, 0x4031AA80 }, // 5
    &.{ 0x00000162, 0x0000A0B8, 0x0002444C, 0x00000001, 0x04122808, 0x00404A9C }, // 6
    &.{ 0x000001C2, 0x00000038, 0x01460000, 0x03900001, 0x04000006, 0x800209C0 }, // 7
    &.{ 0x00000380, 0xCCC80000, 0x000000CF, 0x00500001, 0x00200000, 0x1C000000, 0x00000000 }, // 8
    &.{ 0x000021C2, 0x00000008, 0x00018000, 0x00000000, 0x00000868, 0xC0020024 }, // 9
    &.{ 0x00004002, 0x00000000, 0x00002000, 0x20000000, 0x00008818, 0x00001000 }, // 10
    &.{ 0x00008002, 0x00000000, 0x00060A00, 0x00000000, 0x00062830, 0xC00C4200 }, // 11
    &.{ 0x00041110, 0x40173000 }, // 12
    &.{ 0x00400018, 0x00042080, 0x01303000, 0x8C622C01 }, // 13
    &.{ 0x00600019, 0x30041003, 0x02C60000, 0x1B600800 }, // 14
    &.{ 0x00BF5802, 0x00000080, 0x00060600, 0x30200000, 0x00121808, 0xC50C1A00 }, // 15
    &.{ 0x040238AF, 0xA00C0048 }, // 16
    &.{ 0x04404014, 0xC2000218 }, // 17
    &.{ 0x05380179, 0x00000180, 0x30124000, 0xCE239100 }, // 18
    &.{ 0x080001D7, 0x130D0400, 0x46000176 }, // 19
    &.{ 0x090001C3, 0x1E040028, 0x18040000, 0x00200000, 0x00000000, 0x80004030 }, // 20
    &.{ 0x0C000019, 0x082C0030, 0x00000200, 0x6B600000 }, // 21
    &.{ 0x0C02FB4F, 0xA00C0210 }, // 22
    &.{ 0x0D118063, 0x00000000, 0x01400000, 0x00001405, 0x2E420000, 0x00000100 }, // 23
    &.{ 0x0D118063, 0x00000000, 0x01400000, 0x00001405, 0x2E4A0000, 0x00000100 }, // 24
    &.{ 0x0D4298D7, 0x00C42700, 0xCA200000 }, // 25
    &.{ 0x14000017, 0x01842205, 0xC0200000 }, // 26
    &.{ 0x14A29412, 0xA5906001 }, // 27
    &.{ 0x1C200016, 0x00E55000, 0xE2182300 }, // 28
    &.{ 0x20000017, 0x224AA500, 0xC0204801 }, // 29
    &.{ 0x20000017, 0x224AA500, 0xC0204801 }, // 30
    &.{ 0x20402014, 0xC2000218 }, // 31
    &.{ 0x22E18137, 0x224AA500, 0xCA204401 }, // 32
    &.{ 0x30000016, 0x80002003, 0x8A000036 }, // 33
    &.{ 0x409DD001, 0x0002A502, 0xE8008000, 0x00000100, 0x00000001, 0xC2000900, 0x17000000 }, // 34
    &.{ 0x4C0A8135, 0xA1600301 }, // 35
    &.{ 0x4F0281D5, 0xA1600301 }, // 36
    &.{ 0x50E30136, 0x5400200C, 0x26000001 }, // 37
    &.{ 0x51430056, 0x4C00200A, 0x2C000001 }, // 38
    &.{ 0x59538017, 0xA8000505, 0x000A007A }, // 39
    &.{ 0x80000018, 0xA1040001, 0x000000E5, 0x40512180 }, // 40
    &.{ 0x80000018, 0xA1040001, 0x00000165, 0x40512280 }, // 41
    &.{ 0x80A00019, 0x02045004, 0x02460000, 0x0C232A82 }, // 42
    &.{ 0x84200019, 0x08028838, 0x00001600, 0x6E028000 }, // 43
    &.{ 0x94000017, 0x01042205, 0xC0200000 }, // 44
    &.{ 0x98001004, 0x00000501, 0x00100000, 0x20000000, 0x0000082A, 0x32060000 }, // 45
    &.{ 0x98421813, 0x2BE0AF02 }, // 46
    &.{ 0x98A54E13, 0x23AC7B02 }, // 47
    &.{ 0x9C000019, 0x23040111, 0x02C60000, 0x00515D98 }, // 48
    &.{ 0x9C00100E, 0x30060301 }, // 49
    &.{ 0xA1538019, 0x37C4050D, 0x00000000, 0xE0000001 }, // 50
    &.{ 0xB8000016, 0x00058002, 0xE6000030 }, // 51
    &.{ 0xCC82A9D5, 0xA1600180 }, // 52
    &.{ 0xD80319D9, 0xBEE00380, 0x12C00000, 0xCC000882 }, // 53
    &.{ 0xFFFC01E0, 0x0000E837, 0x100C0418, 0x003000A0, 0x02126000, 0x16000002, 0x5203506A }, // 54
};

const Pre1730 = struct {
    k: usize,
    s1: u32,
    s2: u32,
    s3: u32,
    s5: u32,
    e: [16]u32,
    r: [16]u32,
    a: [10]u32,
    y4: u32,
    y7: u32,
    x: [4]u32,
    x5: u32,
    x9: u32,
    y6: u32,
    y5: u32,

    fn read(state: *const State, bundle: []const u32) ?Pre1730 {
        const k = inline for (words1730, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        var a: [10]u32 = undefined;
        for (&a, 0..) |*v, i| v.* = state.readA(@as(u32, @intCast(i))) & 0xFFFF;
        var x: [4]u32 = undefined;
        for (&x, a[0..4]) |*v, at| v.* = (state.getX(at) orelse 0) & M24;
        return .{ .k = k, .s1 = state.s[1], .s2 = state.s[2], .s3 = state.s[3], .s5 = state.s[5], .e = state.e, .r = state.r, .a = a, .x = x, .x5 = (state.getX(a[5]) orelse 0) & M24, .x9 = (state.getX(a[9]) orelse 0) & M24, .y6 = (state.getY(state.e[6]) orelse 0) & 0xFFFF, .y5 = (state.getY(state.e[5]) orelse 0) & 0xFFFF, .y4 = (state.getY(state.e[4]) orelse 0) & 0xFFFF, .y7 = (state.getY(state.e[7]) orelse 0) & 0xFFFF };
    }

    fn apply(pre: Pre1730, state: *State) void {
        switch (pre.k) {
            45 => {
                state.e[2] = pre.e[2];
                state.e[3] = pre.y4;
                state.e[4] = (pre.r[3] +% 2) & 0xFFFF;
                state.setA(8, pre.y4);
            },
            34 => {
                state.e[4] = (pre.r[8] +% 0x13BA) & 0xFFFF;
                state.p[2] = 0;
            },
            12 => state.e[8] = (pre.e[8] +% 1) & 0xFFFF,
            47 => state.setA(5, pre.a[6]),
            43 => {
                state.s[1] = pre.x[2];
                state.e[7] = pre.y7;
                state.r[1] = (pre.a[5] +% 1) & 0xFFFF;
            },
            7 => {
                state.e[7] = @abs(sx24(pre.s1)) & 0xFFFF; // 1742
                state.r[2] = state.e[7];
                state.e[12] = (pre.e[7] -% 1) & 0xFFFF;
            },
            18 => {
                state.r[2] = (0 -% pre.e[7]) & 0xFFFF;
                // 1742: the sign 09390231 21ad7520 gives the product, here and in 00000162 0000a0b8 .. (kit
                // 597: 0 counts as positive).
                state.p[2] = @intFromBool(sx24(pre.s1) >= 0);
            },
            29, 30, 32 => state.setA(9, (pre.r[2] +% pre.a[5] +% pre.a[8]) & 0xFFFF),
            1 => state.e[7] = pre.r[1] & 0xFFFF,
            6 => {
                state.e[7] = pre.r[1] & 0xFFFF;
                state.p[2] = @intFromBool(sx24(pre.s1) >= 0);
            },
            48 => {
                // 1741: the coefficient's exponent plus its band's.  In the kits' seeds that sum is
                // also 2 * s2.
                state.s[1] = (pre.s1 +% pre.s3) & M24;
                state.setA(3, pre.a[2]);
            },
            28 => {
                state.s[1] = pre.x[3];
                state.e[14] = pre.s1 & 0xFFFF;
            },
            // Kit 587.  The table at X:0x1725 is indexed by A5.
            24 => {
                state.s[3] = @as(u32, @bitCast(sx24(pre.s3) >> 2)) & M24;
                state.setA(5, (pre.a[5] +% 0x1725) & 0xFFFF);
            },
            36 => {
                state.s[5] = (0 -% pre.s3) & M24;
                state.s[6] = pre.x5;
            },
            // Kits 589, 592: p1 is Y:[e4] even (0, 2, 8 give 1; 1, 3, 9, 0x7FFF, 0xFFFF give 0).
            10 => state.p[1] = @intFromBool(pre.y4 & 1 == 0),
            // Kit 592.  No store or jump of its shows in it.
            19 => {
                state.e[13] = pre.s3 & 0xFFFF;
                state.r[11] = (pre.r[11] +% 1) & 0xFFFF;
            },
            14 => state.setA(6, pre.r[1] & 0xFFFF),
            9 => state.p[12] = 0, // in every row of kit 592; what it tests is not known
            // Kit 588.
            40 => {
                state.r[3] = pre.r[4];
                state.setA(7, (pre.a[5] +% pre.a[2]) & 0xFFFF);
            },
            44 => {
                state.setA(4, (pre.r[1] +% pre.a[5] +% pre.a[2]) & 0xFFFF);
                state.setA(11, (pre.r[1] +% pre.a[5]) & 0xFFFF);
            },
            // 1803: the scaled pass's 21 and 22, by the fields that name A7, A4 and A11 there (w2[9:5];
            // w1[25:22]; w1's 5 with h[31]).  INFERRED.
            41 => {
                state.r[5] = pre.r[4];
                state.setA(11, (pre.a[5] +% pre.a[2]) & 0xFFFF);
            },
            26 => {
                state.setA(6, (pre.r[1] +% pre.a[5] +% pre.a[2]) & 0xFFFF);
                state.setA(10, (pre.r[1] +% pre.a[5]) & 0xFFFF);
            },
            // Kit 593: the dequantiser and what leads to it.
            16 => state.e[9] = pre.e[8],
            22 => state.e[2] = (pre.e[8] -% 1) & 0xFFFF,
            11 => state.setA(3, 0x10),
            5 => {
                state.r[5] = pre.r[5];
                state.setA(3, (pre.a[3] -% pre.r[5] +% pre.a[6]) & 0xFFFF);
            },
            42 => state.setA(9, (pre.r[5] +% pre.a[6]) & 0xFFFF),
            15 => {
                state.s[1] = pre.y6 << 8;
                state.s[3] = pre.x9;
                state.setA(3, 0x17EB);
            },
            13 => {
                state.s[1] = 0;
                state.s[2] = pre.y6 << 8;
                state.s[3] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, sx24(pre.s1)) * sx24(pre.s3) * 2)))) & M24;
            },
            54 => {
                state.s[5] = pre.x[3];
                state.setA(3, (pre.r[2] +% pre.a[5]) & 0xFFFF);
            },
            52 => {
                state.s[3] = pre.x[3];
                state.s[5] = (pre.s3 -% pre.s5) & M24;
            },
            // Kit 593: 0xA88 and 0xA8F also move A3 to R1 + two A registers, not told apart yet.
            38 => state.s[5] = 0,
            37 => state.s[5] = 0,
            49 => {
                state.s[3] = (pre.s3 -% 1) & M24;
                state.setA(3, 0x80);
            },
            53 => {
                state.r[1] = (pre.e[6] -% pre.r[1]) & 0xFFFF;
                if (state.p[4] != 0) state.pending_jmp_offset = -0x48; // kit 596
            },
            51 => state.setA(5, pre.s3 & 3), // 1743: the quarter step, 00827937 40060000 ..'s index
            // Kit 593: as 0d118063 00000000 .. and 4f0281d5 a1600301, with 00827937 40060000 .. and s3 + 1.
            23 => {
                state.s[3] = @as(u32, @bitCast(sx24(pre.s3) >> 2)) & M24;
                state.setA(5, (pre.a[5] +% 0x1721) & 0xFFFF);
            },
            35 => {
                state.s[5] = (pre.s3 +% 1) & M24;
                state.s[6] = pre.x5;
            },
            21 => state.e[6] = pre.y5,
            // Kit 593.
            46 => state.setA(5, (pre.r[5] +% pre.a[6]) & 0xFFFF),
            // Kit 593.  p5 is the stepped count > 0 (its rows with every e 0, 1 and 2).
            27 => {
                state.setA(2, pre.a[5]);
                state.e[12] = (pre.e[12] -% 1) & 0xFFFF;
                state.p[2] = @intFromBool(sx16(state.e[12]) > 0);
            },
            39 => state.p[5] = @intFromBool(sx16((pre.e[10] -% 1) & 0xFFFF) > 0),
            3 => {
                state.e[10] = (pre.e[14] -% 1) & 0xFFFF;
                state.e[14] = (pre.e[10] +% 1) & 0xFFFF;
                state.setA(5, (pre.a[5] +% 0x80) & 0xFFFF);
                state.p[5] = @intFromBool(sx16(state.e[10]) > 0);
            },
            2 => {
                state.e[10] = (pre.e[10] -% 1) & 0xFFFF;
                state.e[14] = (pre.e[14] +% 1) & 0xFFFF;
                state.p[5] = @intFromBool(sx16(state.e[10]) > 0);
            },
            // Kit 593.
            4 => state.e[4] = (pre.e[4] +% pre.r[1]) & 0xFFFF,
            // Kits 588, 593, 594.  a1538019 37c4050d .. jumps on p1, past the ladder: refused.
            50 => state.e[11] = (pre.r[4] +% 0x2A70) & 0xFFFF,
            20 => {
                state.r[4] = pre.s2 & 0xFFFF;
                state.setA(2, pre.s2 & 0xFFFF);
            },
            // Kits 593, 595.
            17 => state.setA(3, (pre.r[2] +% pre.a[1] +% pre.a[2]) & 0xFFFF),
            25 => state.setA(3, (pre.r[1] +% pre.a[3] +% pre.a[7]) & 0xFFFF),
            31 => state.setA(3, (pre.r[1] +% pre.a[2] +% pre.a[8]) & 0xFFFF),
            // 1743.  00000380 ccc80000 .. as b8000016 00058002 .., INFERRED: its kit rows were cut by its
            // jump.  30000016 80002003 ..: kits 593 .. 596.
            8 => state.setA(5, pre.s3 & 3),
            33 => {
                state.e[6] = (pre.s1 >> 4) & 0xFFFF;
                state.r[4] = state.e[6];
            },
            else => unreachable,
        }
    }
};

/// 1722 (kits 580 to 583): the group loop, a run of words, as 1719.  From 00000017 a600c1e0 .. on the generic
/// does not run.
const words1722 = [_][]const u32{
    &.{ 0x00000002, 0x00000310, 0x00040000, 0x10080000, 0x00000808, 0xC1040800 }, // 1
    &.{ 0x00000017, 0x760001A0, 0x400686AB }, // 2
    &.{ 0x00000017, 0x760701A0, 0x41FE2C1D }, // 3
    &.{ 0x00000019, 0x08000A40, 0x80002000, 0x21E48007 }, // 4
    &.{ 0x000001C2, 0x00000100, 0x00008000, 0x06900000, 0x00001018, 0xE0000024 }, // 5
    &.{ 0x000001D6, 0x90904000, 0x6000211E }, // 6
    &.{ 0x00001017, 0xB10FB016, 0x4005061A }, // 7
    &.{ 0x00041990, 0x40172000 }, // 8
    &.{ 0x02448CD4, 0xC2028000 }, // 9
    &.{ 0x0E000010, 0xA0F74542 }, // 10
    &.{ 0x1202E20F, 0xA00E0050 }, // 11
    &.{ 0x14429ED3, 0x2000EE07 }, // 12
    &.{ 0x1C000017, 0x00000940, 0xA0000040 }, // 13
    &.{ 0x1C629614, 0x42000997 }, // 14
    &.{ 0x2461C014, 0xC2000118 }, // 15
    &.{ 0x389E7019, 0x00004506, 0x2240220A, 0x80000000 }, // 16
    &.{ 0x60400050, 0xAA060001 }, // 17
    &.{ 0x00000017, 0xA600C1E0, 0x4003860A }, // 18
    &.{ 0x04D48017, 0x120B00C0, 0x400001B4 }, // 19
    &.{ 0x3091D817, 0x000001E0, 0x400001EA }, // 20
    &.{ 0xC8000016, 0x00000397, 0x61FB2003 }, // 21
    &.{ 0x80000017, 0xE002810A, 0x60003800 }, // 22
    &.{ 0x00000017, 0x8003012B, 0x60003800 }, // 23
    &.{ 0x00000017, 0x360000E0, 0x41F50622 }, // 24
    &.{ 0x00000017, 0x36040080, 0x41F18623 }, // 25
    &.{ 0x00000017, 0x520B0160, 0x41FF6C00 }, // 26
    &.{ 0x00000017, 0x56000180, 0x400598EA }, // 27
    &.{ 0x00000017, 0x76000120, 0x40018467 }, // 28
    &.{ 0x19538016, 0x0000050B, 0x6001A000 }, // 29
    &.{ 0xC0A7A016, 0x00000513, 0x6002A000 }, // 30
};

const Pre1722 = struct {
    k: usize,
    to: ?i32,
    s: [16]u32,
    e: [16]u32,
    r: [16]u32,
    a: [10]u32,

    fn read(state: *const State, bundle: []const u32) ?Pre1722 {
        const k = inline for (words1722, 1..) |w, i| {
            if (wordsEq(bundle, w)) break i;
        } else return null;
        var a: [10]u32 = undefined;
        for (&a, 0..) |*v, i| v.* = state.readA(@as(u32, @intCast(i))) & 0xFFFF;
        return .{ .k = k, .to = jump(k, &state.p), .s = state.s, .e = state.e, .r = state.r, .a = a };
    }

    /// Where the word jumps, from the p before it.
    fn jump(k: usize, p: *const [16]u8) ?i32 {
        return switch (k) {
            4 => if (p[2] != 0) 8 else null,
            7 => if (p[5] != 0) 0x14 else null,
            3 => if (p[11] != 0) -8 else null,
            2 => if (p[11] != 0) 0x1A else null,
            18 => if (p[5] != 0) 0x0E else null,
            21 => if (p[2] != 0) -0x14 else null,
            22, 23 => if (p[1 + 4 * (k - 22)] != 0) 0 else null,
            30 => if (p[2] != 0) 0x0A else null,
            // 1735: the p is {w2[0], w1[31:29]}, the offset w2[24:14], as in 14 to 18 above.
            28 => if (p[11] == 0) 6 else null,
            26 => if (p[2] != 0) -3 else null,
            24 => if (p[1] != 0) -0x2C else null,
            25 => if (p[9] != 0) -0x3A else null, // kit 596
            29 => if (p[1] != 0) 6 else null, // past the quads' count (ck147: e15 is 1 for pairs)
            else => null,
        };
    }

    fn alone(pre: Pre1722) bool {
        return pre.k >= 18 and pre.k <= 22;
    }

    fn above(v: u32) u8 {
        return @intFromBool(sx16(v & 0xFFFF) > 0);
    }

    fn apply(pre: Pre1722, state: *State) void {
        if (pre.to) |q| state.pending_jmp_offset = q;
        switch (pre.k) {
            1 => state.e[2] = (pre.e[2] +% pre.r[4]) & 0xFFFF,
            17 => state.e[11] = pre.e[5],
            12 => state.setA(14, (pre.r[7] +% pre.a[5]) & 0xFFFF),
            9 => {
                state.e[6] = (pre.e[6] +% 1) & 0xFFFF;
                state.r[4] = (pre.r[4] +% 1) & 0xFFFF;
            },
            14 => state.setA(14, 0x14B0),
            5, 13 => state.p[4] = 0,
            4 => state.p[5] = 1,
            6 => state.p[2] = 0,
            11 => state.e[10] = pre.e[12],
            16 => state.e[12] = (pre.r[7] +% 0x13CE) & 0xFFFF,
            10 => {
                state.e[10] = (pre.e[10] -% 1) & 0xFFFF;
                state.p[2] = above(state.e[10]);
            },
            8 => state.e[12] = (pre.e[12] +% 1) & 0xFFFF,
            7 => {
                state.e[11] = (pre.e[11] -% 1) & 0xFFFF;
                state.e[15] = pre.r[13] & 0xFFFF;
                state.p[2] = above(state.e[11]);
            },
            15 => state.setA(3, (pre.a[1] +% pre.a[9] -% pre.r[14]) & 0xFFFF),
            3 => state.e[7] = (pre.e[13] +% pre.r[14]) & 0xFFFF,
            18 => state.e[12] = (pre.e[15] +% pre.r[5]) & 0xFFFF,
            19 => {
                state.e[11] = (pre.e[6] +% 1) & 0xFFFF;
                state.r[13] = (pre.r[10] -% 1) & 0xFFFF;
                state.setA(9, (pre.r[10] -% 1) & 0xFFFF);
            },
            20 => {
                const v = (pre.r[5] +% pre.a[3]) & 0xFFFF;
                state.r[15] = v;
                state.setA(3, v);
                state.p[11] = above(pre.e[15]);
            },
            21 => state.e[15] = (pre.e[6] -% pre.r[9]) & 0xFFFF,
            22 => { // repeats, its two slots with it, while p1 is set
                state.e[5] = (pre.e[5] +% 1) & 0xFFFF;
            },
            // Kits 580, 583, 584: with p2 clear nothing after 00000017 56000180 .. runs, a sled past it included.
            27 => if (state.p[2] == 0) {
                state.stop_now = true;
            },
            else => {},
        }
    }
};

/// 1589's words: 1 = 00000003 00000080 .., 2 = 00000003 00000100 .., 3 = 017469c0 00000008 .., 4 = 017519c0
/// 00000088 ..; 1590's: 5 = 9c600018 00001007 .., 6 = 50144830 4416022c, 7 = 50344890 4016022c; 0 = none.
fn routine444(bundle: []const u32) u8 {
    inline for (routine444_words, 1..) |w, i| if (wordsEq(bundle, w)) return @intCast(i);
    return 0;
}

const routine444_words = [_][]const u32{
    &.{ 0x00000003, 0x00000080, 0x07806000, 0x00000001, 0x0008D078, 0x20D00100 },
    &.{ 0x00000003, 0x00000100, 0x07804000, 0x02800001, 0x000AD078, 0x20000100 },
    &.{ 0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004 },
    &.{ 0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004 },
    &.{ 0x9C600018, 0x00001007, 0x40004000, 0xC6008001 },
    &.{ 0x50144830, 0x4416022C },
    &.{ 0x50344890, 0x4016022C },
};

test "ruleBundle names every word-exact rule's first word" {
    // Each `full and (...)` condition in executeSlotsImpl: its first-word literals, with the
    // second-word literals it fixes, must pass ruleBundle, or the lean instance drops the rule.
    const file = @embedFile("emu.zig");
    const lo = std.mem.indexOf(u8, file, "\nfn runSlots(").?;
    const src = file[0 .. lo + std.mem.indexOf(u8, file[lo..], "\n    const low5: u32 = head & 0x1F;").?];
    var n: usize = 0;
    var at: usize = lo;
    while (std.mem.indexOfPos(u8, src, at, "full and (")) |i| : (at = i + 1) {
        var depth: usize = 1;
        var j: usize = i + "full and (".len;
        while (depth > 0) : (j += 1) switch (src[j]) {
            '(' => depth += 1,
            ')' => depth -= 1,
            else => {},
        };
        try checkRuleCond(src[i..j]);
        n += 1;
    }
    try testing.expect(n > 100);
    for (routine444_words) |w| try testing.expect(ruleBundle(w));
    for ([_][2]u32{ .{ 0x80000015, 0xA36EE900 }, .{ 0xC0000015, 0xA56D5100 }, .{ 0xC0000015, 0xA36D5100 } }) |w|
        try testing.expect(ruleBundle(&w));
}

fn checkRuleCond(c: []const u8) !void {
    var heads: [16]u32 = undefined;
    var nh: usize = 0;
    var b1s: [16]u32 = undefined;
    var nb: usize = 0;
    var single = std.mem.indexOf(u8, c, "bundle.len == 1 ") != null;
    for ([_][]const u8{ "bundle[0] == ", "head == ", "wordsEq(bundle, &.{ ", "wordsEq(bundle, &.{" }) |needle| {
        var k: usize = 0;
        while (std.mem.indexOfPos(u8, c, k, needle)) |i| : (k = i + 1) {
            const h = litAt(c, i + needle.len) orelse continue;
            heads[nh] = h.v;
            nh += 1;
            if (std.mem.startsWith(u8, needle, "wordsEq")) {
                if (std.mem.startsWith(u8, c[h.end..], ", ")) {
                    if (litAt(c, h.end + 2)) |b| {
                        b1s[nb] = b.v;
                        nb += 1;
                    }
                } else single = true;
            }
        }
    }
    var k: usize = 0;
    while (std.mem.indexOfPos(u8, c, k, "bundle[1] == ")) |i| : (k = i + 1) {
        const b = litAt(c, i + "bundle[1] == ".len) orelse continue;
        b1s[nb] = b.v;
        nb += 1;
    }
    try testing.expect(nh > 0);
    for (heads[0..nh]) |h| {
        if (single or nb == 0) {
            try testing.expect(ruleBundle(&.{h}));
        } else for (b1s[0..nb]) |b| try testing.expect(ruleBundle(&.{ h, b }));
    }
}

/// A literal (0x hex or a bare 0) at c[i..], and where it ends.
fn litAt(c: []const u8, i: usize) ?struct { v: u32, end: usize } {
    var j = i;
    if (std.mem.startsWith(u8, c[i..], "0x")) {
        j += 2;
        while (j < c.len and std.ascii.isHex(c[j])) j += 1;
        return .{ .v = std.fmt.parseInt(u32, c[i + 2 .. j], 16) catch return null, .end = j };
    }
    if (c.len > i and c[i] == '0' and (c.len == i + 1 or !std.ascii.isAlphanumeric(c[i + 1]))) return .{ .v = 0, .end = i + 1 };
    return null;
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

fn execPtst(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // 1295: 5d5e016d (row 010, h[18:15] = 12) left p7 = 0 in every kit: s8 = 0 / 1 / 2, s4 and s12
    // odd or even (mk51, mk52); 824's "x even" does not hold for it.  Only that word.
    if (head == 0x5D5E016D) {
        state.p[7] = 0;
        return;
    }
    // 1586 (kits 433, 441, 442), 1739 (kit 575, ck147): rel 10 is p <- (s<h[22:19]> != 0).  5d1d016d reads s3
    // (zeroing it alone cleared p7), 450d016d s1 (0 for an unsigned codebook); 981's 7975016d reads s14 by
    // the same field and was always set. 1779 (ck161): 490d016d reads s1 by it, the overflow flag that sends
    // the filter's set-up round again: clear on the route, so silicon goes on at 00000018 e0540003 ...
    if (head == 0x5D1D016D or head == 0x450D016D or head == 0x490D016D) {
        state.p[(head >> 26) & 0xF] = @intFromBool(state.s[(head >> 19) & 0xF] & M24 != 0);
        return;
    }
    // 1412 (mk194), 1420 (mk209 - mk211): 549a096d is p5 <- (s1 != s3), not a compare with s0: s3 0x64
    // against s1 0x64 left p5 0, 0x63 / 0x65 / 0x100 / -0x64 set it, and s1 -0x64 against 0x64 set it (kit
    // 194's p5 1 had s3 at its seed).  p5 clear or set before. 1799 (1064, ck167): 449a416d is p1 <- (s8 !=
    // s3) by the same fields: 1064's frames had them apart, and the transform's every second pass has them
    // equal.  Only those words.
    if (head == 0x549A096D or head == 0x449A416D) {
        state.p[(head >> 26) & 0xF] = @intFromBool((state.s[(head >> 11) & 0xF] ^ state.s[(head >> 19) & 0xF]) & M24 != 0);
        return;
    }
    // 1783 (kits 609, 610): 60b5396d is p8 <- (s7 != s6) over all 24 bits, row 001's operands as 1412's
    // 549a096d: the fill element's "count == 15".  Only that word.
    if (head == 0x60B5396D) {
        state.p[8] = @intFromBool((state.s[7] ^ state.s[6]) & M24 != 0);
        return;
    }
    // 1717 (kit 577): 4891216d is p2 <- (s4 > s2) and 54a1516d p5 <- (s10 > s4), signed 24: rel 2 with 1709's
    // index for the second operand, read as b < a.  Only those words.
    if (head == 0x4891216D or head == 0x54A1516D) {
        const b_i: u32 = ((head >> 21) & 3) * 4 + ((head >> 19) & 3);
        state.p[(head >> 26) & 0xF] = @intFromBool(sx24(state.s[(head >> 11) & 0xF]) > sx24(state.s[b_i]));
        return;
    }
    // 1709 (kits 568, 570): 44a2896d is p1 <- (s1 == s4), 5492896d p5 <- (s1 == s2): rel 5 against s<4 * c +
    // h[20:19]>, the index 1412's s3 fits.  Only those words.
    if (head == 0x44A2896D or head == 0x5492896D) {
        const b_i: u32 = ((head >> 21) & 3) * 4 + ((head >> 19) & 3);
        state.p[(head >> 26) & 0xF] = @intFromBool((state.s[1] ^ state.s[b_i]) & M24 == 0);
        return;
    }
    const p_dest: u32 = (head >> 26) & 0xF;
    const cond: u32 = (head >> 21) & 0x1F;
    const a_s: u32 = (head >> 11) & 0xF;
    const a_val: u32 = state.s[a_s] & M24;
    const op: u32 = (head >> 5) & 0x3F;
    if (op == 0x1E) {
        // 632, 633: p <- (a & b) != 0, measured only with h[18:15] = 10 and c 14 (b = s10) or
        // 15 (b = s12); the b index rule is OPEN.
        const b_s: u32 = switch (cond) {
            14 => 10,
            15 => 12,
            else => return RunError.UnknownForm,
        };
        if ((head >> 15) & 0xF != 10) return RunError.UnknownForm;
        if (p_dest != 0) state.p[p_dest] = @intFromBool(a_val & state.s[b_s] & M24 != 0);
        return;
    }
    // 24-bit signed: sign bit is bit 23.
    const signed: i32 = if (a_val & 0x800000 != 0)
        @as(i32, @bitCast(a_val | 0xFF000000))
    else
        @as(i32, @bitCast(a_val));
    // fact 376/377: row c[4:2], b = s<4 * c[1:0]> (s0, s4, s8, s12).  Silicon probe 2026-11-06: c1 is a <=
    // -s4 (7 of 7 rows), not a < 0.  own-ptst-eq is c7 = row 001 (a >= b, b = s12); row 111 is b == 0 per the
    // 377 sweep fit. 1745 (ck150): b is s<h[22:19]>, c[1:0] being its high half: 491b816d tests s3.
    const b_s: u32 = (head >> 19) & 0xF;
    const b_raw: u32 = state.s[b_s] & M24;
    const b: i32 = if (b_raw & 0x800000 != 0) @as(i32, @bitCast(b_raw | 0xFF000000)) else @as(i32, @bitCast(b_raw));
    // h[18:15] picks the relation between the row's two operands, 0 keeping the row's own
    // (823): row 010 compares (b, 0), row 101 (a, b).  Measured on those two rows only.
    const rel: u32 = (head >> 15) & 0xF;
    if (rel != 0) {
        // 12 tests b's bit 0 (824), measured on row 010 only.
        if (rel == 12 and cond >> 2 != 2) return RunError.UnknownForm;
        // 970: row 001 under rel 7 read true for (a, b) = (0x100, 0x200), (0x200, 0x200),
        // (0x300, 0x200), (-0x100, 0x100): every b positive, so (b, 0) as row 010 fits; a
        // negative b there is unmeasured.
        if (cond >> 2 == 1 and rel == 7) {
            if (b < 0) return RunError.UnknownForm;
            if (p_dest != 0) state.p[p_dest] = 1;
            return;
        }
        // 981: row 010 under rel 10 set p for b = 0x0C23, -5 and 0, whatever p held (7975016d,
        // a = s0, b = s12): not ptstRel's b != 0.
        if (cond >> 2 == 2 and rel == 10) {
            if (p_dest != 0) state.p[p_dest] = 1;
            return;
        }
        const xy: [2]i32 = switch (cond >> 2) {
            2 => .{ b, 0 },
            5 => .{ signed, b },
            else => return RunError.UnknownForm,
        };
        const r = ptstRel(rel, xy[0], xy[1]);
        if (p_dest != 0) state.p[p_dest] = @intFromBool(r);
        return;
    }
    const t: bool = switch (@as(u3, @intCast(cond >> 2))) {
        0 => signed <= -b,
        1 => signed >= b,
        2 => b <= 0,
        3 => b < 0,
        4 => b <= 1,
        5 => signed <= b,
        6 => b >= 0,
        7 => b == 0,
    };
    const v: u8 = @intFromBool(t);
    if (p_dest != 0) state.p[p_dest] = v;
}

/// ptst's h[18:15] relation x ? y (823): 1..11 cycle <=, >=, <, >, !=, == (6..11 repeat
/// 0..5); 13 and 14 read >=; 15 is always true; 12 is x even (824).
/// 1802: v / 4 rounded to nearest, halves up.
fn quarter1802(v: i32) u32 {
    return @as(u32, @bitCast((v + 2) >> 2)) & M24;
}

/// 1800 (kit 613): the larger of s5 and s1, signed.
fn peak1800(state: *const State) u32 {
    return @as(u32, @bitCast(@max(sx24(state.s[5]), sx24(state.s[1])))) & M24;
}

/// 1746: signed 24-bit v >> n, rounded to nearest; n <= 0 keeps v.
fn shiftRound(v: u32, n: i32) u32 {
    if (n <= 0) return v & M24;
    if (n > 24) return 0;
    const k: u5 = @intCast(n);
    return @as(u32, @bitCast((sx24(v) + (@as(i32, 1) << (k - 1))) >> k)) & M24;
}

fn ptstRel(rel: u32, x: i32, y: i32) bool {
    if (rel == 15) return true;
    if (rel == 13 or rel == 14) return x >= y;
    if (rel == 12) return x & 1 == 0;
    return switch (rel % 6) {
        0 => x <= y,
        1 => x >= y,
        2 => x < y,
        3 => x > y,
        4 => x != y,
        else => x == y,
    };
}

fn execPlog(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest: u32 = (head >> 11) & 0xF;
    const a: u32 = (head >> 21) & 0xF;
    // p<{[29], [28:26]}> (fact 220).
    const b: u32 = (head >> 26) & 0xF;
    const fn_op: u32 = (head >> 15) & 0xF;
    const av: u8 = state.p[a];
    const bv: u8 = state.p[b];
    const v: u8 = switch (fn_op) {
        0 => bv,
        1 => if (av == bv) 1 else 0,
        2 => av ^ bv,
        3 => av & bv,
        4 => av | bv,
        5 => (~(av & bv)) & 1,
        6 => (~(av | bv)) & 1,
        7 => (~bv) & 1,
        8 => av,
        9 => 0,
        else => 1,
    };
    if (dest != 0) state.p[dest] = v;
}

/// dld, low5 0x09 with [31] = 0 (fact 524): s<[25:22]> <- X:[A<[19:15]>] when [20] = 1;
/// s<[29:26]> <- sx16 Y:[e<[8:5]>] when [13] = 1 (as ldy, 54), and e<[12:9]> <- the raw word
/// (854).  Refused: [30] = 0 (wedges, 54,
/// 116), [20] = 0 beside an X destination (another word, OPEN), [13] = 0 beside a Y one (the
/// stale latch) and one s for both halves.
fn execDld(state: *State, head: u32) RunError!void {
    if ((head >> 30) & 1 == 0) return RunError.UnknownForm;
    const xd: u32 = (head >> 22) & 0xF;
    const yd: u32 = (head >> 26) & 0xF;
    if (xd != 0 and yd == xd) return RunError.UnknownForm;
    var xv: u32 = 0;
    if (xd != 0) {
        if ((head >> 20) & 1 == 0) return RunError.UnknownForm;
        xv = (state.readX(state.readA((head >> 15) & 0x1F)) orelse 0) & M24;
    }
    var yv: u32 = 0;
    var yraw: u32 = 0;
    const ed: u32 = (head >> 9) & 0xF;
    // 900: with [13] = 1 the Y half reads even with s0 as its s destination, for e<[12:9]>.
    const y_on = (head >> 13) & 1 == 1 and (yd != 0 or ed != 0);
    if (yd != 0 and !y_on) return RunError.UnknownForm;
    if (y_on) {
        yraw = (state.getY(try yAddrE(state, (head >> 5) & 0xF)) orelse 0) & 0xFFFF;
        yv = sx16To24(yraw);
    }
    state.s[xd] = xv;
    state.s[yd] = yv;
    // 854: the Y word also lands raw in e<[12:9]> (524's "inert" field).
    if (y_on and ed != 0) state.e[ed] = yraw;
}

fn execLdy(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest_k: u32 = (head >> 26) & 0x1F;
    const src_e: u32 = (head >> 5) & 0xF;
    // R<[25:22]> gets the same word (fact 523), measured with [30] = 1 only.
    const dest_r: u32 = (head >> 22) & 0xF;
    if (dest_k < 16) {
        if (dest_r != 0) return RunError.UnknownForm;
        return;
    }
    const dest_s: u32 = dest_k - 16;
    const addr: u32 = try yAddrE(state, src_e);
    const raw: u32 = (state.getY(addr) orelse 0) & 0xFFFF;
    // Sign-extends the 16-bit word (fact 409, own-ldysx).
    state.s[dest_s] = sx16To24(raw);
    if (dest_r != 0) state.r[dest_r] = raw;
    // 1240: ldy sets yd to the word it read (0x5A5A, 0x0F0F, 0x7FFF, read back by the paint).
    state.yd = raw;
}

fn execStx(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const a_idx: u32 = (head >> 11) & 0x1F;
    const src_s: u32 = (head >> 16) & 0xF;
    // Through A0 the store lands at the previous bundle's immediate or result (649): refused.
    // Through A31 it lands at an x03.agu pin (1201) and at X:0 after lda A31 (649); A31 set
    // any other way stays refused.
    if (a_idx == 0) return RunError.UnknownForm;
    const addr: u32 = try stxAddr(state, a_idx);
    try state.putX(gpa, addr, try stxValue(state, src_s));
}

/// The X address an stx through A<k> stores at: A<k>, or for A31 its x03.agu pin (1201), X:0
/// after lda A31 (649), refused when anything else set it.
fn stxAddr(state: *const State, k: u32) RunError!u32 {
    if (k != 31) return state.readA(k);
    return switch (state.a31_by) {
        .agu => state.readA(31),
        .lda => 0,
        .other => RunError.UnknownForm,
    };
}

/// The value an stx or x02 store writes from s<src>: s0 stores the last X word read's bits 15:0
/// << 8, not 0 (709: 0x011100 after reading 0x111; 1175, 1176), and 0 when the bundle before
/// read X (1175, x03.tap0 included: 709's 0x022200 was the latch a previous run left).
fn stxValue(state: *State, src: u32) RunError!u32 {
    const after_store = state.x_store_last;
    state.x_store_now = true;
    if (src != 0) return state.s[src] & M24;
    // 1205: right after an x02.vs store of s5 (latch 0xABC) it stores 0x000ABC, not 0x0ABC00
    // (one point): refused.
    if (after_store) return RunError.UnknownForm;
    if (state.x_read_last) return 0;
    // 1205: right after rimm R5, #0x1234 it stores 0x003400 (one point; the slice, and the value
    // after lde / ldi, OPEN): refused.
    if (state.head_imm_last) return RunError.UnknownForm;
    return (state.xd & 0xFFFF) << 8;
}

/// low5 0x0E, head[31] = 0, code != 0x23 (fact 221): s<S[11:8]> <-
/// ALU05[head[30:25]](a = s<S[7:4]>, b = s<S[31:28]>), m = S[17:15]; and
/// s<head[24:21]> <- mux S[14:12]: c / # / # / D[7:0]<<8 / (D<<7)[15:0] / D / # /
/// the ALU result, # = head[20:5], D = X:[A<xi>], c = execPtest's value.
fn execX0E(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const sw = bundle[1];
    // S[18] = 0 hung every run with the engine cycling q..q+4 (63 of 63, two passes; the
    // measured rows all have S[18] = 1): refused.
    if ((sw >> 18) & 1 == 0) return RunError.UnknownForm;
    const mux: u32 = (sw >> 12) & 7;
    const alu_dest: u32 = (sw >> 8) & 0xF;
    const alu_val: u32 = if (alu_dest == 0 and mux != 7) 0 else blk: {
        // 1341 (mk110): code 9 (addi) takes its # from S[23:20] (8 - s7 at m 5: 0x100 gave
        // 0xFFFF08); other codes' # is unmeasured on x0e and stays 0.
        const code: u32 = (h >> 25) & 0x3F;
        const imm4: u32 = if (code == 9) (sw >> 20) & 0xF else 0;
        const word: u32 = (code << 5) | (((sw >> 15) & 7) << 23) | (imm4 << 19);
        // 1241: x0e's ALU equals the one-syllable alu's for every code at m = 0 (63 codes).
        break :blk (try aluWordOv(word, sx24(state.s[(sw >> 4) & 0xF]), sx24(state.s[(sw >> 28) & 0xF]), true)) orelse return RunError.UnknownForm;
    };
    const imm: u32 = (h >> 5) & 0xFFFF;
    const hd: u32 = (h >> 21) & 0xF;
    const d: u32 = if (mux >= 3 and mux <= 5) blk: {
        const xi = state.x16_xi orelse return RunError.UnknownForm;
        break :blk state.readX(state.readA(xi & 0x1F)) orelse 0;
    } else 0;
    const hv: u32 = switch (mux) {
        0 => blk: {
            const pv: u8 = state.p[(sw >> 24) & 0xF];
            break :blk switch ((sw >> 21) & 7) {
                0 => if (pv == 0) 1 else 0,
                1 => pv,
                // 972: 7 gives 0 with p10 clear or set.
                7 => 0,
                else => return RunError.UnknownForm,
            };
        },
        // 1255: mux 1's immediate is sign-extended (0xFFFF -> 0xFFFFFF, 0x8435 -> 0xFF8435);
        // 2 and 6 are taken the same way, unmeasured past bit 15.
        1, 2, 6 => sx16To24(imm),
        3 => (d & 0xFF) << 8,
        4 => shl7(d),
        5 => d,
        else => alu_val,
    };
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
    if (hd != 0) state.s[hd] = hv;
    // 1309: ld0e's A load runs here too, A<2 * S[3:0] + head[31]> = A<2 * S[3:0]> <- #head[20:5]
    // (ld0e's 4n + 1 + 2 * S[0] with head[31] = 1): 1d0083ae 04040006 loads A12 <- 0x41D.  A0 is unmeasured.
    const a_idx: u32 = 2 * (sw & 0xF);
    if (a_idx != 0) state.setA(a_idx, imm);
}

/// low5 0x0F, S class 101 without S[22] & S[20] (fact 127): R<S[14:11]> <- #head[20:5];
/// a bundle that also writes s<head[24:21]> is refused (488).
fn execRimm(state: *State, bundle: []const u32) RunError!void {
    try checkRimm(bundle);
    state.head_imm_now = true;
    const h = bundle[0];
    const sw = bundle[1];
    const imm: u32 = (h >> 5) & 0xFFFF;
    // 1522: the e slot by S[22:20]: 010 e<S[6:3]> <- #head[20:5] (0000000f a0202828 a0202828 e5, 0000000f
    // a0205828 a0205828 e5, a0202810 e2, all imm 0), 000 e<S[6:3]> <- e<S[18:15]> + 1 (080268af a0088128
    // a0088128 e5 <- e1 + 1, 0c0278ef a0090130 a0090130 e6 <- e2 + 1); other codes write no e.  Operands read
    // first.
    const e_dest: u32 = (sw >> 3) & 0xF;
    const e_val: ?u32 = switch ((sw >> 20) & 7) {
        0b010 => imm,
        0b000 => (state.e[(sw >> 15) & 0xF] +% 1) & 0xFFFF,
        else => null,
    };
    rimmWrite(state, bundle);
    if (e_val) |v| if (e_dest != 0) {
        state.e[e_dest] = v;
    };
    // 1522: with head[29] = 0, A<head[28:25]> <- #head[20:5] as st.x's (869) does (1400000f a0002000 1400000f
    // a0002000 A10, 080268af a0088128 A4 <- 0x1345, 0xC94 A6 <- 0x13C7).
    const a_dest: u32 = (h >> 25) & 0xF;
    if ((h >> 29) & 1 == 0 and a_dest != 0) state.setA(a_dest, imm);
}

/// 488: rimm's s<head[24:21]> write reads 0x0700 before any st.y and 0x5000 after (source
/// OPEN): refused, on rimm and on st.x alike (525).
fn checkRimm(bundle: []const u32) RunError!void {
    if ((bundle[0] >> 21) & 0xF != 0) return RunError.UnknownForm;
}

/// R<S[14:11]> <- #head[20:5] (127; st.x too, 525).
fn rimmWrite(state: *State, bundle: []const u32) void {
    const dest: u32 = (bundle[1] >> 11) & 0xF;
    if (dest != 0) state.r[dest] = (bundle[0] >> 5) & 0xFFFF;
}

/// low5 0x0F, S class 101 with S[22] and S[20] (fact 127):
/// X:[A<4*S[2:0] + head[31:30]>] <- sx24 s<S[28:25]>; and e<S[6:3]> <- #head[20:5] under any
/// head[31:30] (437, measured with S[22:20] = 111 only); and rimm's writes (525); and with
/// head[29] = 0, A<head[28:25]> <- #head[20:5] (869).
fn execStx0f(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    try checkRimm(bundle);
    const sw = bundle[1];
    const a_idx: u32 = 4 * (sw & 7) + (bundle[0] >> 30);
    // Through A0 the store lands at the previous word's h[20:5] (694; a nop before it gives 0):
    // not modelled, refused.
    if (a_idx == 0) return RunError.UnknownForm;
    const v: u32 = state.s[(sw >> 25) & 0xF] & M24;
    state.putX(gpa, state.readA(a_idx), v) catch return RunError.OutOfMemory;
    const e_dest: u32 = (sw >> 3) & 0xF;
    if (e_dest != 0) state.e[e_dest] = (bundle[0] >> 5) & 0xFFFF;
    rimmWrite(state, bundle);
    // 869: with head[29] = 0, A<head[28:25]> <- #head[20:5], after the store read its A.
    const dest_a: u32 = (bundle[0] >> 25) & 0xF;
    if ((bundle[0] >> 29) & 1 == 0 and dest_a != 0) state.setA(dest_a, (bundle[0] >> 5) & 0xFFFF);
}

/// low5 0x08, [31:29] = 010, op[10:5] = 0x30 + k (fact 61, 101):
/// Y:[e<k>] <- s<[25:22]>.
fn execStk(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    const v: u32 = state.s[(head >> 22) & 0xF] & 0xFFFF;
    state.putY(gpa, try yAddrE(state, (head >> 5) & 0xF), v) catch return RunError.OutOfMemory;
}

/// psel, low5 0x0E with head[30:25] = 0x23 (fact 126, 152): s<S[11:8]> <- c ? r : b with
/// c = p<S[27:24]> (S[21] = 0 inverts) and r = X16_ALU(a = s<S[31:28]>, b = s<S[7:4]>); and
/// shape A's head write (531), s<head[24:21]> <- mux S[14:12]: 0 zero (152), 1/2/6
/// #head[20:5]; the other muxes are OPEN and refused.
fn execPsel(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const h = bundle[0];
    const s1 = bundle[1];
    const hv: u32 = switch ((s1 >> 12) & 7) {
        0 => 0,
        1, 2, 6 => (h >> 5) & 0xFFFF,
        else => return RunError.UnknownForm,
    };
    const raw: u8 = state.p[(s1 >> 24) & 0xF];
    const pv: u8 = if ((s1 >> 21) & 1 == 1) raw else @as(u8, 1) -% raw;
    const b_val: u32 = state.s[(s1 >> 4) & 0xF] & M24;
    const r = try x16AluOp(s1, state.s[(s1 >> 28) & 0xF] & M24, b_val);
    state.s[(s1 >> 8) & 0xF] = if (pv != 0) r & M24 else b_val;
    state.s[(h >> 21) & 0xF] = hv;
}

fn execLd0e(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    _ = gpa;
    if (bundle.len < 2) return RunError.UnknownForm;
    const head = bundle[0];
    const s1 = bundle[1];
    const dest_s: u32 = (head >> 21) & 0xF;
    const addr: u32 = (head >> 5) & 0xFFFF;
    // psel shape A's layout (607, replacing 333's s <- 0).  ALU word s<S[11:8]> <- a = s<S[7:4]>
    // op b = s<S[31:28]>, code head[30:25], m S[17:15]: measured codes 14 (m 0 / 2), 22, 51, 6
    // at m 0; 16-21 / 35 / 36 read a + b (569's override set) and the rest are OPEN.
    const alu_dest: u32 = (s1 >> 8) & 0xF;
    // 783: code 0x22 at m 2 over a = s12, b = s14 enables the stream when s12 = 1 and s14 has
    // bit 2 set and bits 1:0 clear; other values leave it off.  s14 with bits 2:1 = 11 starts
    // elsewhere, other operand registers and the ALU result are unmeasured: refused.
    if ((head >> 25) & 0x3F == 0x22 and (s1 >> 15) & 7 == 2) {
        if ((s1 >> 4) & 0xF != 12 or s1 >> 28 != 14 or alu_dest != 0) return RunError.UnknownForm;
        const a12: u32 = state.s[12] & M24;
        const w00000d40: u32 = state.s[14] & M24;
        if (a12 == 1 and w00000d40 & 4 != 0) switch (w00000d40 & 3) {
            0 => state.stream_on = true,
            2 => return RunError.UnknownForm,
            else => {},
        };
    }
    const alu_val: u32 = if (alu_dest == 0) 0 else blk: {
        const code: u32 = (head >> 25) & 0x3F;
        const m: u32 = (s1 >> 15) & 7;
        // 913: code 0x1C is 502's xori table on b and a small i: S[20] and S[21] are i's bits 0
        // and 1, bit 2 read 1 with S[19:18] = 01 (its source is OPEN).  Measured m 1 / 2 / 3 / 7.
        // 968: code 3 m 2 with S[21:18] = 1101 gives b >> 3 (0x923 -> 0x124; b < 0 unmeasured).
        if (code == 3 and m == 2 and (s1 >> 18) & 0xF == 0xD) {
            const b: u32 = state.s[(s1 >> 28) & 0xF] & M24;
            if (b & 0x800000 != 0) return RunError.UnknownForm;
            break :blk b >> 3;
        }
        // 966: code 9 (addi) m 5 with S[21:18] = 0001 gives 8 - b (b = 0x923, 0x100, -5).
        if (code == 9 and m == 5 and (s1 >> 18) & 0xF == 1) break :blk @as(u32, @bitCast(8 - sx24(state.s[(s1 >> 28) & 0xF]))) & M24;
        if (code == 0x1C) {
            if ((s1 >> 18) & 3 != 1 or !(m == 1 or m == 2 or m == 3 or m == 7)) return RunError.UnknownForm;
            const i: i64 = 4 | ((s1 >> 20) & 3);
            break :blk try x01Xori(m, sx24(state.s[(s1 >> 28) & 0xF]), i);
        }
        const ok = (code == 14 and (m == 0 or m == 2)) or ((code == 22 or code == 51 or code == 6) and m == 0);
        if (!ok) return RunError.UnknownForm;
        const word: u32 = (code << 5) | (m << 23);
        break :blk (try aluWord(word, sx24(state.s[(s1 >> 4) & 0xF]), sx24(state.s[(s1 >> 28) & 0xF]))) orelse return RunError.UnknownForm;
    };
    // Head write s<head[24:21]> by mux S[14:12]: 1 / 6 #head[20:5]; 0 the cond on p<S[27:24]>
    // (p0 reads 1) by modifier S[23:21]: 0 !p, 1 p, 2 0, 3 1 (608; 4-7 OPEN); the rest OPEN.
    const hv: u32 = if (dest_s == 0) 0 else switch ((s1 >> 12) & 7) {
        1, 6 => addr,
        0 => blk: {
            const pi: u32 = (s1 >> 24) & 0xF;
            const pv: u32 = @intFromBool(state.p[pi] != 0);
            break :blk switch ((s1 >> 21) & 7) {
                0 => pv ^ 1,
                1 => pv,
                2 => 0,
                3 => 1,
                else => return RunError.UnknownForm,
            };
        },
        else => return RunError.UnknownForm,
    };
    if (alu_dest != 0) state.s[alu_dest] = alu_val;
    if (dest_s != 0) state.s[dest_s] = hv;
    // op[0] = s1[0] adds 2 (fact 287): A<4n + 1 + 2*op[0]>.
    const n: u32 = (s1 >> 1) & 0x7;
    const a_idx: u32 = (4 * n + 1 + 2 * (s1 & 1)) & 0x1F;
    state.setA(a_idx, addr);
}

/// 0x0B with head[31:30] = 10 (fact 258, 259, 324): v = Y:[e<[8:5]>]; s<[29:26]> ([29] = bit 3,
/// so classes 100 and 101 are one op), R<[25:22]> <- v, A<[18:15]> <- v when [14:13] = 01, else
/// yd, only while [19] = 0 (862); e<[12:9]> <- v raw, s sign-extended (861).  [20] = 0 wedges
/// (258).  How the
/// 16-bit value widens into a 24-bit A is unmeasured: refused when its bit 15 is set.
fn execAset0b(state: *State, head: u32) RunError!void {
    if ((head >> 20) & 1 == 0) return RunError.UnknownForm;
    const v: u32 = (state.getY(try yAddrE(state, (head >> 5) & 0xF)) orelse 0) & 0xFFFF;
    const dest_s: u32 = (head >> 26) & 0xF;
    const dest_r: u32 = (head >> 22) & 0xF;
    const dest_a: u32 = (head >> 15) & 0xF;
    const a_val: u32 = if ((head >> 13) & 3 == 1) v else state.yd & 0xFFFF;
    // 862: [19] = 1 turns the A write off.
    const a_on = (head >> 19) & 1 == 0;
    // 1244: a word with bit 15 set lands raw (Y = 0x8123 gave A13 = 0x8123).
    // 861: s takes the word sign-extended, and e<[12:9]> the raw word (dld's pair, 854).
    if (dest_s != 0) state.s[dest_s] = sx16To24(v);
    if (dest_r != 0) state.r[dest_r] = v;
    if (a_on and dest_a != 0) state.setA(dest_a, a_val);
    const dest_e: u32 = (head >> 9) & 0xF;
    if (dest_e != 0) state.e[dest_e] = v;
}

/// 0x0C with [31] = 1 (fact 282, 378; measured 2026-11-06): one form.
/// R<[30:27]> <- agu_xr(fn = [11:7], x = A<[16:12]>, r = R<[20:17]>), and with
/// R dest 0 the pcond rows: p<[24:21]> <- c22-27 R >0 >=0 <=0 <0 !=0 ==0,
/// c28-31 R<A R>=A R!=A R==A (signed).  [5] = 1 required (without it, wedge
/// per 306).  c0-21 (1230) agu_xr > 0, c16 A even.  OPEN: p with R dest != 0, p0 with slot 0.
fn execRagu0c(state: *State, head: u32) RunError!void {
    if ((head >> 5) & 1 == 0) return RunError.UnknownForm;
    const dest: u32 = (head >> 27) & 0xF;
    const slot: u32 = (head >> 21) & 0xF;
    const fn_op: u32 = (head >> 7) & 0x1F;
    const x: u32 = state.readA((head >> 12) & 0x1F);
    const r: u32 = state.r[(head >> 17) & 0xF];
    if (dest != 0) {
        if (slot != 0) return RunError.UnknownForm;
        state.r[dest] = aguXrEval(fn_op, x, r);
        return;
    }
    if (slot == 0) return;
    const rs: i64 = sx16(r);
    const as: i64 = sx16(x);
    const t: bool = switch (fn_op) {
        22 => rs > 0,
        23 => rs >= 0,
        24 => rs <= 0,
        25 => rs < 0,
        26 => rs != 0,
        27 => rs == 0,
        28 => rs < as,
        29 => rs >= as,
        30 => rs != as,
        31 => rs == as,
        // 1230: fn 16 tests the bit 1225's x >> 1 shifts out; fns 0-21 otherwise test
        // agu_xr's result > 0 (signed 16).
        16 => x & 1 == 0,
        0...15, 17...21 => sx16(aguXrEval(fn_op, x, r)) > 0,
        else => return RunError.UnknownForm,
    };
    state.p[slot] = @intFromBool(t);
}

/// agu_xr (fact 338, 385): the x19mac A slot and the 0x0C R form.
/// agu_xr's once-only wrap (fact 566-568): with M = R<k>, a sum >= M becomes sum - M and
/// a negative one (16-bit signed) sum + M.  k = 0 (no wrap) needs no case: R0 reads 0.
/// agu_xr's sum wraps for fn 6..11 only, on x02 (963, 964) and x16alu (964).
fn aguWraps(fn_op: u32) bool {
    return fn_op >= 6 and fn_op <= 11;
}

/// agu_xr's once-only modulo (566-568).
fn wrapOnce(state: *const State, sum: u32, k: u32) u32 {
    const m: u32 = state.r[k];
    if (sum & 0x8000 != 0) return (sum +% m) & 0xFFFF;
    return if (sum >= m) (sum -% m) & 0xFFFF else sum;
}

fn aguXrEval(fn_op: u32, x: u32, r: u32) u32 {
    const v: u32 = switch (fn_op & 0x1F) {
        16, 17, 21 => x,
        18 => r +% 1,
        19 => r -% 1,
        20 => 0 -% r,
        22, 23, 24, 25, 26, 27 => r,
        28, 29, 30, 31 => x -% r,
        else => switch ((fn_op & 0xF) % 6) {
            0 => x +% 1,
            1 => x -% 1,
            2 => x +% r,
            3 => x -% r,
            4 => 0 -% x,
            else => x,
        },
    };
    return v & 0xFFFF;
}

/// 0x0F with a class-001 second (fact 279, 552): e<{w1[0], head[31:29]}> <- #head[20:5];
/// with that index 0, s<head[24:21]> <- e<w1[20:17]>, + 1 when w1[2].  Fact 827: p<w1[28:25]>
/// <- 1 iff R<head[28:25]> and R<w1[12:9]> are both 0 (no 16- or 24-bit sum); 1528: R<head[28:25]>
/// alone with w1[14:13] = 11.  1363: with
/// w1[16:15] = 11 it also stores Y:[e<w1[20:17]>] <- s<w1[24:21]> (16 bits), e read before the
/// bundle's e write, as fact 47's wr syllable.
fn execSte(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    const w1 = bundle[1];
    // 1363: five 4002xxxf 20x58000 words in a longer program stored s2 / s3 / s4 at Y:[e2] before moving e2
    // (0xE0, 0, 8, 3, 5 landed where silicon had them). 1378 (mk152): the store holds for any w1[14:0]:
    // #230's w1[14:0] = 0 gate dropped real stores (20a78202 at 66a5dacf 20a78202..76a5da6f 20a78202,
    // 20b18084 at 80a5d82f 20b18084, 202b80c4 at a025d8cf 202b80c4 in a longer program; kit 152: old s1 to
    // the old e5, as 1363).
    if ((w1 >> 15) & 3 == 3) {
        // 1723 (ck146): the source is 4 bits, w1[25] being the p field's: b820100f 2a2bed24 stores s1, the
        // group count 40002aa9 reads back.
        const src: u32 = (w1 >> 21) & 0xF;
        state.putY(gpa, state.e[(w1 >> 17) & 0xF], state.s[src] & 0xFFFF) catch return RunError.OutOfMemory;
    }
    const p_dest: u32 = (w1 >> 25) & 0xF;
    if (p_dest != 0) {
        const ra = state.r[(bundle[0] >> 25) & 0xF];
        const rb = state.r[(w1 >> 9) & 0xF];
        // 1528 (mk380): a4054d8f 30006c00 sets p8 on R2 == 0 alone (R6 0, 1, 0x13CB or 0x3006 alike; R2
        // 0x8000 gives 0).  827's word (w1 38000e00) has w1[14:13] = 00, a4054d8f 30006c00's 11: taken as the
        // bits that drop R<w1[12:9]>'s term, INFERRED from those two words.
        const both = (w1 >> 13) & 3 == 0;
        state.p[p_dest] = @intFromBool(ra == 0 and (!both or rb == 0));
    }
    const dest: u32 = ((w1 & 1) << 3) | (bundle[0] >> 29);
    if (dest != 0) {
        // 1364, 1369 (mk135, mk147): 757's s mux runs on class-001 seconds too: s<h[24:21]> <- by
        // w1[2:1]: 1 R<h[28:25]> (R1 / R3 / R12 / R11 seeds landed in s5), 2 e<w1[8:5]> read before
        // the e write (old e5 / e3).  Muxes 0 and 3 are unmeasured here: no s write.
        const hs: u32 = (bundle[0] >> 21) & 0xF;
        // Index 0 names no source: 552's 4060246f 20060004 (mux 2, e0) kept s3.
        const ri: u32 = (bundle[0] >> 25) & 0xF;
        const ei: u32 = (w1 >> 5) & 0xF;
        const mux_v: ?u32 = switch ((w1 >> 1) & 3) {
            1 => if (ri != 0) state.r[ri] else null,
            2 => if (ei != 0) state.e[ei] else null,
            else => null,
        };
        state.e[dest] = (bundle[0] >> 5) & 0xFFFF;
        if (hs != 0) if (mux_v) |v| {
            state.s[hs] = v;
        };
        return;
    }
    state.s[(bundle[0] >> 21) & 0xF] = (state.e[(w1 >> 17) & 0xF] +% ((w1 >> 2) & 1)) & 0xFFFF;
}

/// 0x0F with a class-011 second (fact 757): e<{w1[0], head[31:29]}> <- #head[20:5]; when
/// head[24:21] != 0, s<head[24:21]> <- 326's mux on w1[2:1] (0, R<head[28:25]>, e<w1[8:5]>, 0).
/// Measured with w1[16:15] = 00 only (no store); the store forms and index 0 are refused.
fn execSte011(state: *State, bundle: []const u32) RunError!void {
    const h = bundle[0];
    const w1 = bundle[1];
    if ((w1 >> 15) & 3 != 0) return RunError.UnknownForm;
    const dest: u32 = ((w1 & 1) << 3) | (h >> 29);
    if (dest == 0) return RunError.UnknownForm;
    const s_dest: u32 = (h >> 21) & 0xF;
    const s_val: u32 = switch ((w1 >> 1) & 3) {
        1 => state.r[(h >> 25) & 0xF],
        2 => state.e[(w1 >> 5) & 0xF],
        else => 0,
    };
    state.e[dest] = (h >> 5) & 0xFFFF;
    if (s_dest != 0) state.s[s_dest] = s_val;
}

fn execLde(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const k: u32 = (head >> 26) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    state.head_imm_now = true;
    // k = 0 loads A<[25:21]> instead (fact 51, 829); with k = 1..7, [25:21] is ignored (59, 829).
    // 1202: lda sets A1..A30, A16 included; stores land at the pin from the next
    // bundle on.  This supersedes 1118's lda A16 that left A16 as it was.
    if (k == 0) {
        const dest: u32 = (head >> 21) & 0x1F;
        state.setA(dest, imm);
        // 649: after lda A31 an stx through A31 lands at X:0 (whether lda sets A31 is OPEN).
        if (dest == 31) state.a31_by = .lda;
        return;
    }
    // 882: class 011 (k = 8..15 under h[31:30] = 01) writes A<[25:21]> as well; the other
    // classes with h[29] = 1 (lde.arm, 111) are unmeasured and keep the e write alone.
    const a_idx: u32 = (head >> 21) & 0x1F;
    if (head >> 29 == 0b011 and a_idx != 0) state.setA(a_idx, imm);
    state.e[k] = imm;
}

fn execRop(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    // s<[29:26]>: class 010 keeps bit 29 clear, class 011 sets it (281).
    const dest_s: u32 = (head >> 26) & 0xF;
    const dest_r: u32 = (head >> 22) & 0xF;
    const x_e: u32 = (head >> 5) & 0xF;
    const y_r: u32 = (head >> 13) & 0xF;
    const fn_op: u32 = (head >> 17) & 0xF;

    const x_val: u32 = if (x_e == 0) 0 else state.e[x_e];
    const y_val: u32 = if (y_r == 0) 0 else state.r[y_r];

    // head[21] = 1 computes through AGU10 (fact 521, own-ropagu, 162 silicon rows), 0
    // through ROP07 = AGU10B:  x, y, 0, -x, -y, 1, x+y, x-y, 0, 0, y, y, y, -y, y+1, y-1
    const v: u32 = if ((head >> 21) & 1 == 1) try agu10Eval(fn_op, x_val, y_val) else switch (fn_op & 0xF) {
        0 => x_val & M24,
        1, 10, 11, 12 => y_val & M24,
        2, 8, 9 => 0,
        3 => (0 -% x_val) & M24,
        4, 13 => (0 -% y_val) & M24,
        5 => 1,
        6 => (x_val +% y_val) & M24,
        7 => (x_val -% y_val) & M24,
        14 => (y_val +% 1) & M24,
        15 => (y_val -% 1) & M24,
        else => return RunError.UnknownForm,
    };

    // An e or R passed through to s arrives sign-extended from 16 bits (810); whether the other functions see
    // signed operands is unmeasured. 1543 (kit 391): the AGU10 path's result is 16 bits and lands
    // sign-extended too (4a6fa167, fn 7: s2 <- 0xFFE0A3 / 0xFFF783 under two seed sets, R9 the 16 bits).
    const pass = (head >> 21) & 1 == 1 or switch (fn_op) {
        0, 1, 10, 11, 12 => true,
        else => false,
    };
    if (dest_s != 0) state.s[dest_s] = if (pass) sx16To24(v) else v;
    if (dest_r != 0) state.r[dest_r] = v;
    // 1136: h[12:9] is an e destination (402c44c7: e2 <- e6 + R2 through AGU10 fn 6);
    // measured on that word only, with the s and R dests 0.
    const dest_e: u32 = (head >> 9) & 0xF;
    if (dest_e != 0) state.e[dest_e] = v & 0xFFFF;
}

fn execRli(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest_r: u32 = (head >> 27) & 0xF;
    const dest_s: u32 = (head >> 21) & 0xF;
    const imm: u32 = (head >> 5) & 0xFFFF;
    if (dest_r != 0) state.r[dest_r] = imm;
    if (dest_s != 0) state.s[dest_s] = imm;
}

fn execLdi(gpa: std.mem.Allocator, state: *State, head: u32) RunError!void {
    _ = gpa;
    const dest_k: u32 = (head >> 21) & 0x1F;
    const imm: u32 = (head >> 5) & 0xFFFF;
    state.head_imm_now = true;
    if (dest_k < 16) {
        // isa.toml: "16..31 = source k-16 (32 of 32), 0 = address entry 0,
        // 1 = source 1; 2..15 OPEN".  The model only commits to 16..31 so
        // far - map those to scalar registers; refuse the rest.
        return RunError.LdiDestOpen;
    }
    const s_idx: u32 = dest_k - 16;
    // head[29:27] is a source mux (fact 501): 0 and 7 load 0, 1/2/6 the immediate,
    // 3/4/5 lanes of D (source OPEN, refused).
    const k: u32 = (head >> 27) & 7;
    if (k >= 3 and k <= 5) return RunError.UnknownForm;
    // The immediate is sign-extended to 24 bits (own-x02u24's operands, built with ldi:
    // 0xC321 lands as 0xFFC321).
    state.s[s_idx] = if (k == 0 or k == 7) 0 else sx16To24(imm);
    // e0 = the last instruction's [20:5] (fact 65).
    state.e[0] = imm;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;
const asm_mod = @import("asm");

test "ldi sets the scalar register" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b = try asm_mod.assembleOne("ldi s5, #0x1234");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x1234), state.s[5]);
    // Other scalar regs untouched.
    try testing.expectEqual(@as(u32, 0), state.s[0]);
    try testing.expectEqual(@as(u32, 0), state.s[15]);
}

test "ldi to s0 (dest k=16) is discarded: s0 always reads 0 (fact 438)" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b = try asm_mod.assembleOne("ldi s0, #0xDEAD");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0), state.s[0]);
}

test "two ldi in sequence land in distinct regs" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b1 = try asm_mod.assembleOne("ldi s2, #0x0012");
    try executeBundle(testing.allocator, &state, b1.slice());
    const b2 = try asm_mod.assembleOne("ldi s9, #0x0099");
    try executeBundle(testing.allocator, &state, b2.slice());

    try testing.expectEqual(@as(u32, 0x0012), state.s[2]);
    try testing.expectEqual(@as(u32, 0x0099), state.s[9]);
}

test "x17.imm loads the scalar via sub-form dispatch" {
    var state = State{};
    defer state.deinit(testing.allocator);

    const b = try asm_mod.assembleOne("x17.imm s5, #0x0BEE");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x0BEE), state.s[5]);
}

test "x17.halt executes as a noop" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x1234;

    const b = try asm_mod.assembleOne("x17.halt");
    try executeBundle(testing.allocator, &state, b.slice());
    // halt must not scramble state.
    try testing.expectEqual(@as(u32, 0x1234), state.s[3]);
}

test "x17.alu op=0 shl matches own-x17alu-shl silicon" {
    // Pre-state: s8 = 0x246, s2 = 1.  Program: x17.alu s1, s8, s2, #0, #3.
    //   op 0 = (a + b) << n = (0x246 + 1) << 3 = 0x247 * 8 = 0x1238.
    // Silicon stored 0x1238 at Y:0x700 (own-x17alu-shl).
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x246;
    state.s[2] = 1;

    const b = try asm_mod.assembleOne("x17.alu s1, s8, s2, #0, #3");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x1238), state.s[1]);
}

test "x17.alu op=4 b-a matches own-x17alu-rsub silicon" {
    // Pre-state: s8 = 0x246, s4 = 0x701.  Program: x17.alu s1, s8, s4, #4, #3.
    //   op 4 = b - a = 0x701 - 0x246 = 0x4BB.  Silicon: Y:0x700 = 0x4BB.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[8] = 0x246;
    state.s[4] = 0x701;

    const b = try asm_mod.assembleOne("x17.alu s1, s8, s4, #4, #3");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x4BB), state.s[1]);
}

test "x17.alu register 0 reads as zero (fact 70)" {
    // Even if s0 holds a value, the a-field index 0 forces a = 0.
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[0] = 0xDEAD;
    state.s[2] = 0x100;

    // x17.alu s1, s0, s2, #3, #0 -> op 3 = a + b.  a-field=0 -> a=0, b=0x100.
    const b = try asm_mod.assembleOne("x17.alu s1, s0, s2, #3, #0");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x100), state.s[1]);
}

test "st.y writes the lane's V register to Y memory" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.v[2] = 2; // silicon default for lane 2 per fact 21
    state.cur_lane = 2;

    const b = try asm_mod.assembleOne("st.y Y:0x200");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 2), state.getY(0x200).?);
}

test "alu add: s7 = s2 + s9" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x100;
    state.s[9] = 0x200;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x00");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x300), state.s[7]);
}

test "alu sub: 0x300 - 0x100 = 0x200 (code 0x10)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x300;
    state.s[9] = 0x100;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x10");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x200), state.s[7]);
}

test "alu rsub: s9 - s2 = 0x100 (code 0x12)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x200;
    state.s[9] = 0x300;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x12");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x100), state.s[7]);
}

test "alu xor: 0xAAAA ^ 0x5555 = 0xFFFF (code 0x16)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0xAAAA;
    state.s[9] = 0x5555;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x16");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0xFFFF), state.s[7]);
}

test "alu clr: s7 = 0 (code 0x20)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0xDEAD;
    state.s[9] = 0xBEEF;
    state.s[7] = 0x1234;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x20");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0), state.s[7]);
}

test "alu movb: s7 = s9 (code 0x30)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0xDEAD;
    state.s[9] = 0x6789;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x30");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x6789), state.s[7]);
}

test "alu nadd: -a - b - 2 (code 0x14) wraps to 24 bits" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0x100;
    state.s[9] = 0x200;

    const b = try asm_mod.assembleOne("alu s7, s2, s9, #0x14");
    try executeBundle(testing.allocator, &state, b.slice());
    // -0x100 - 0x200 - 2 = -0x302; wrapped to 24 bits = 0xFFFCFE.
    try testing.expectEqual(@as(u32, 0xFFFCFE), state.s[7]);
}

test "aluWord parity: m=0 s=0 matches alu05Eval" {
    // add with no modifiers: word h encodes code=0 at [10:5], m/s both 0.
    // a=0x100, b=0x200 -> 0x300.
    const h: u32 = 0 << 5;
    const r = (try aluWord(h, 0x100, 0x200)).?;
    try testing.expectEqual(@as(u32, 0x300), r);
}

test "aluWord: add with m=2 (x=0) yields y + c = b" {
    // code=0 (add), m=2, s=0: adderM(2) -> (0, b, 0); result = b.
    // h fields: m at [25:23]. m=2 -> bits [25:23]=010, byte = (2 << 23).
    const h: u32 = (2 << 23); // code=0, s=0
    const r = (try aluWord(h, 0x100, 0x200)).?;
    try testing.expectEqual(@as(u32, 0x200), r);
}

test "aluWord: add with s=3 code<=2 shifts left" {
    // code=0 (add), m=0, s=3: result = (a + b) << 3.
    // s at [22:19], s=3 -> bits [22:19]=0011, byte = (3 << 19).
    const h: u32 = (3 << 19); // code=0, m=0
    const r = (try aluWord(h, 0x100, 0x200)).?;
    try testing.expectEqual(@as(u32, 0x1800), r);
}

test "aluWord: clr with modifiers is OPEN (null)" {
    // code 0x21 is clr; m=1 -> OPEN (0x20 and 0x22 are measured: 0, 775 / 877).
    const h: u32 = (0x21 << 5) | (1 << 23);
    const r = try aluWord(h, 0x100, 0x200);
    try testing.expect(r == null);
}

test "aluWord: xori at m=0, s=5 xors immediate" {
    // code 0x1C = xori; m=0, s=5 -> result = b ^ 5.
    const h: u32 = (0x1C << 5) | (5 << 19);
    const r = (try aluWord(h, 0, 0x00F)).?;
    try testing.expectEqual(@as(u32, 0x0A), r);
}

test "aluWord: shli at m=0, s=4 shifts immediate" {
    // code 0x3A = shli; result = b << s.
    const h: u32 = (0x3A << 5) | (4 << 19);
    const r = (try aluWord(h, 0, 0x3)).?;
    try testing.expectEqual(@as(u32, 0x30), r);
}

test "alu register 0 reads as zero (fact 70)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[0] = 0xDEAD; // ignored for both a and b slots
    state.s[9] = 0x100;

    // add: a (s0 -> 0) + b (s9) = 0x100.
    const b = try asm_mod.assembleOne("alu s7, s0, s9, #0x00");
    try executeBundle(testing.allocator, &state, b.slice());
    try testing.expectEqual(@as(u32, 0x100), state.s[7]);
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

test "0x19 op 23: a negative count is a rounded right shift; left shifts saturate both ways" {
    try testing.expectEqual(@as(i64, 0x700), shift23(7, 8)); // own-x19alu
    try testing.expectEqual(@as(i64, 0x71), shift23(0x708, -4));
    try testing.expectEqual(@as(i64, -0x70), shift23(-0x708, -4));
    try testing.expectEqual(@as(i64, 0x7FFFFF), shift23(0x400000, 2));
    try testing.expectEqual(@as(i64, -0x800000), shift23(-0x400000, 2));
    try testing.expectEqual(@as(i64, -16), shift23(-1, 4));
    // 515 (own-x19shrfar and its sweep): counts past 23 shift fully out, no wrap mod 32 or 64
    for ([_]i64{ 0x7FFFFF, 0x400000, -0x400000, -1, -0x800000 }) |a| {
        for ([_]i64{ -24, -25, -31, -32, -40, -64 }) |b| try testing.expectEqual(@as(i64, 0), shift23(a, b));
        for ([_]i64{ 24, 40 }) |b| try testing.expectEqual(@as(i64, if (a > 0) 0x7FFFFF else -0x800000), shift23(a, b));
    }
}

test "aluShift: counts past 48 shift every value to 0 without overflow" {
    for ([_]i32{ 0x7FFFFF, 1, 0, -1, -0x800000 }) |v| {
        for ([_]i32{ 48, 64, 65, 0x7FFFFF }) |n| {
            try testing.expectEqual(@as(u32, 0), aluShift(.asrrs, n, v));
            try testing.expectEqual(@as(u32, if (v < 0) M24 else 0), aluShift(.asr, n, v));
        }
    }
}

test "x19.alu #23 with a negative count register shifts right, rounded" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x708;
    state.s[6] = 0xFFFFFC; // -4
    const b_alu = try asm_mod.assembleOne("x19.alu s7, s3, s6, #23");
    const b_halt = try asm_mod.assembleOne("x17.halt");
    var buf: [16]u32 = undefined;
    @memcpy(buf[0..b_alu.len], b_alu.slice());
    @memcpy(buf[b_alu.len .. b_alu.len + b_halt.len], b_halt.slice());
    _ = try runLinear(testing.allocator, &state, buf[0 .. b_alu.len + b_halt.len]);
    try testing.expectEqual(@as(u32, 0x71), state.s[7]);
}

test "ldi sign-extends its 16-bit immediate" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const neg = try asm_mod.assembleOne("ldi s5, #-9");
    try executeBundle(testing.allocator, &state, neg.slice());
    try testing.expectEqual(@as(u32, 0xFFFFF7), state.s[5]);
    const pos = try asm_mod.assembleOne("ldi s5, #0x7FFF");
    try executeBundle(testing.allocator, &state, pos.slice());
    try testing.expectEqual(@as(u32, 0x7FFF), state.s[5]);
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

test "every isa.toml form has a handler or a bit-pattern row" {
    for (isa.forms) |f| {
        const listed = for (pattern_forms) |n| {
            if (std.mem.eql(u8, n, f.name)) break true;
        } else false;
        if (named_forms.get(f.name) == null and !listed) {
            std.debug.print("form {s} has no handler\n", .{f.name});
            return error.TestUnexpectedResult;
        }
    }
}

test "roundShr rounds half up, negatives included" {
    try testing.expectEqual(@as(i64, 5), roundShr(5, 0));
    try testing.expectEqual(@as(i64, 3), roundShr(5, 1));
    try testing.expectEqual(@as(i64, -1), roundShr(-3, 1));
    try testing.expectEqual(@as(i64, 0), roundShr(-1, 1));
    try testing.expectEqual(@as(i64, -2), roundShr(-5, 1));
    try testing.expectEqual(@as(i64, 0x30), roundShr(0x4000 * 0x6000, 23));
}

test "aluOpen matches op, m and #s together" {
    const add_m5_12: u32 = (5 << 23) | (12 << 19) | (0x01 << 5);
    try testing.expect(aluOpen(&xld_alu_open, add_m5_12));
    try testing.expect(aluOpen(&xld_alu_open, (add_m5_12 & ~@as(u32, 0x3F << 5)) | (0x0e << 5))); // another add code
    try testing.expect(!aluOpen(&xld_alu_open, add_m5_12 ^ (1 << 19)));
    try testing.expect(!aluOpen(&xld_alu_open, add_m5_12 ^ (1 << 23)));
    try testing.expect(!aluOpen(&xld_alu_open, (add_m5_12 & ~@as(u32, 0x3F << 5)) | (0x10 << 5))); // sub
}

test "stream read (783): 0 before the enable, then MSB-first bits across bytes" {
    const gpa = std.testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    try state.queueStream(gpa, &.{ 0xA5, 0x5A });
    const read3_a15 = [_]u32{ 0xC0000016, 0x00040007, 0xE0000020 };
    const read8_a11 = [_]u32{ 0xC0000016, 0x00040005, 0xE0000070 };
    state.a[15] = 0x77;
    try executeBundle(gpa, &state, &read3_a15);
    try testing.expectEqual(@as(u32, 0), state.a[15]);
    try testing.expectEqual(@as(usize, 0), state.stream_bit);
    // ld0e.sen: s12 = 1, s14 = 4; its A13 load runs as any ld0e's.
    state.s[12] = 1;
    state.s[14] = 4;
    try executeBundle(gpa, &state, &.{ 0xC400000E | (0x123 << 5), 0xE02500C0 | (3 << 1) });
    try testing.expect(state.stream_on);
    try testing.expectEqual(@as(u32, 0x123), state.a[13]);
    try executeBundle(gpa, &state, &read3_a15);
    try testing.expectEqual(@as(u32, 0b101), state.a[15]); // 0xA5 = 101 00101
    try executeBundle(gpa, &state, &read8_a11);
    try testing.expectEqual(@as(u32, 0b00101_010), state.a[11]); // 00101 then 0x5A's 010
    // head[30:25] = 0x21 writes 0 and reads nothing.
    try executeBundle(gpa, &state, &.{ 0xC2000016, 0x00040007, 0xE0000020 });
    try testing.expectEqual(@as(u32, 0), state.a[15]);
    try testing.expectEqual(@as(usize, 11), state.stream_bit);
}

test "stream enable (783): other values leave it off; the unmeasured ones refuse" {
    const gpa = std.testing.allocator;
    const sen = [_]u32{ 0xC400000E, 0xE02500C0 };
    for ([_][2]u32{ .{ 1, 5 }, .{ 1, 8 }, .{ 2, 4 }, .{ 0, 12 } }) |v| {
        var state = State{};
        state.s[12] = v[0];
        state.s[14] = v[1];
        try executeBundle(gpa, &state, &sen);
        try testing.expect(!state.stream_on);
    }
    var state = State{};
    state.s[12] = 1;
    state.s[14] = 6; // starts elsewhere
    try testing.expectError(RunError.UnknownForm, executeBundle(gpa, &state, &sen));
    state.s[14] = 4;
    try testing.expectError(RunError.UnknownForm, executeBundle(gpa, &state, &.{ sen[0], sen[1] | (1 << 8) })); // an ALU dest
    try testing.expectError(RunError.UnknownForm, executeBundle(gpa, &state, &.{ 0xC0000016, 0x00040008, 0xE0000020 })); // A17
    try testing.expectError(RunError.UnknownForm, executeBundle(gpa, &state, &.{ 0xC0200016, 0x00040007, 0xE0000020 })); // an s write
}

test "stream underrun (784): the run stops at the read and resumes when bytes arrive" {
    const gpa = std.testing.allocator;
    const prog = switch (try asm_mod.assembleFile(gpa,
        \\        ldi s12, #1
        \\        ldi s14, #4
        \\        ld0e.sen #0, #0
        \\        x16.getb #7, #12
        \\        x16.getb #6, #2
        \\        x17.halt
        \\
    )) {
        .ok => |p| p,
        .err => return error.Assemble,
    };
    defer gpa.free(prog);
    var state = State{};
    defer state.deinit(gpa);
    try state.queueStream(gpa, &.{0xFF});
    _ = try runFrom(gpa, &state, prog, 0, 100);
    try testing.expect(state.stream_starved);
    try testing.expect(!state.halted);
    const at = state.pc;
    try state.queueStream(gpa, &.{ 0x80, 0x00 }); // the next packet: one stream with the first
    _ = try runFrom(gpa, &state, prog, at, 100);
    try testing.expect(!state.stream_starved);
    try testing.expect(state.halted);
    try testing.expectEqual(@as(u32, 0x1FF0), state.a[15]); // 11111111 10000
    try testing.expectEqual(@as(u32, 0), state.a[13]);
    try testing.expectEqual(@as(usize, 16), state.stream_bit);
}

test "tst reads A<hk> as 16-bit signed through fact 375's conditions" {
    var state = State{};
    defer state.deinit(testing.allocator);
    // 13600012 2c080000: hk 4, sel 27 (v < 0) into p6.
    state.a[4] = 0x8002;
    try executeBundle(testing.allocator, &state, &.{ 0x13600012, 0x2c080000 });
    try testing.expectEqual(@as(u8, 1), state.p[6]);
    state.a[4] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x13600012, 0x2c080000 });
    try testing.expectEqual(@as(u8, 0), state.p[6]);
}

test "tst rows match fact 375's measured rows over all 32 conditions" {
    const rows = [_][2]u32{
        .{ 0, 0xA5051041 },      .{ 1, 0x54A6DB6D },      .{ 2, 0x54A7FBEF },      .{ 0x7FFE, 0x54A7FBEF },
        .{ 3, 0x54A6FBEF },      .{ 0x7FFF, 0x54A6EBAE }, .{ 0x8000, 0x68852082 }, .{ 0x8001, 0x68840410 },
        .{ 0xFFFF, 0x68840410 }, .{ 0x8002, 0x68850410 }, .{ 0xC000, 0x68850410 }, .{ 0xFFFE, 0x68850410 },
    };
    for (rows) |r| {
        var got: u32 = 0;
        for (0..32) |sel| got |= @as(u32, @intFromBool(tstCond(@intCast(sel), @intCast(r[0])))) << @intCast(sel);
        try testing.expectEqual(r[1], got);
    }
}

test "ld0e code 0x1C: s9 <- s9 & 7, A11 <- 0x18B1 (fact 913)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 });
    try testing.expectEqual(@as(u32, 3), state.s[9]);
    try testing.expectEqual(@as(u32, 0x18B1), state.a[11]);
    // m 2 (S[15] flipped): s9 | 7.
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 ^ (1 << 15) });
    try testing.expectEqual(@as(u32, 0x927), state.s[9]);
    // S[21] flipped: i = 5.
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0xb803162e, 0x90758905 ^ (1 << 21) });
    try testing.expectEqual(@as(u32, 1), state.s[9]);
}

test "x16 mux 7 code 6 at n 7: s5 <- s3 >> 12 (fact 517)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x3303;
    try executeBundle(testing.allocator, &state, &.{ 0xb80211d6, 0xeb000007, 0x86000006 });
    try testing.expectEqual(@as(u32, 3), state.s[5]);
}

test "x18 class 011 branch form: q + sx15({w2[0], w1[31:18]}) on the old p (fact 178, 179)" {
    const b = [_]u32{ 0x01229558, 0xff901002, 0x60000003, 0x7a000048 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &b);
    try testing.expectEqual(@as(?i32, -28), state.pending_jmp_offset);
    var off = State{};
    defer off.deinit(testing.allocator);
    try executeBundle(testing.allocator, &off, &b);
    try testing.expectEqual(@as(?i32, null), off.pending_jmp_offset);
}

test "class-05 xori m3 is b & # (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &.{0x4db98385});
    try testing.expectEqual(@as(u32, 3), state.s[3]);
}

test "x16 mux 0 on s0 clears e1 and A4, A11 untouched (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    state.a[4] = 0x240;
    state.a[11] = 0x2B0;
    try executeBundle(testing.allocator, &state, &.{ 0x40000016, 0x00140002, 0xe0100030 });
    try testing.expectEqual(@as(u32, 0), state.e[1]);
    try testing.expectEqual(@as(u32, 0), state.a[4]);
    try testing.expectEqual(@as(u32, 0x2B0), state.a[11]);
}

test "ldi2 class-001 second branches 4 * sext14(S[13:0]) when S[14] = 1 (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x08029590, 0x20007a1c });
    try testing.expectEqual(@as(?i32, -0x1790), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x14AC), state.a[4]);
    var b = State{};
    defer b.deinit(testing.allocator);
    try executeBundle(testing.allocator, &b, &.{ 0x08029590, 0x20007ffe });
    try testing.expectEqual(@as(?i32, -8), b.pending_jmp_offset);
    var c = State{};
    defer c.deinit(testing.allocator);
    try executeBundle(testing.allocator, &c, &.{ 0x08029590, 0x20000004 });
    try testing.expectEqual(@as(?i32, null), c.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x14AC), c.a[4]);
}

test "ld0e code 9 m5: s9 <- 8 - s9, s3 <- 0, A15 <- 0 (fact 966)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x323;
    state.s[9] = 0x923;
    state.a[15] = 0x2F0;
    try executeBundle(testing.allocator, &state, &.{ 0x9260000e, 0x9086e907 });
    try testing.expectEqual(@as(u32, 0xFFF6E5), state.s[9]);
    try testing.expectEqual(@as(u32, 0), state.s[3]);
    try testing.expectEqual(@as(u32, 0), state.a[15]);
}

test "jmp mode 4 calls base + imm; a bare x00 control 5 returns past its delay bundles (fact 967)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    // q0 jmp mode 4 to 12; q1, q2 delay; q3 ldi s13 0xBAC; q4 halt.  q12: ldi s14, ctl 5, nops.
    var prog: [32]u32 = @splat(0);
    prog[0] = 0x4080000B | 12 << 5;
    prog[1] = 0x40000005;
    prog[2] = 0x40000005;
    const back = try asm_mod.assembleOne("ldi s13, #0xBAC");
    prog[3] = back.slice()[0];
    prog[4] = 0x00000017;
    prog[5] = 0x31308000;
    prog[6] = 0xA0000000;
    const mark = try asm_mod.assembleOne("ldi s14, #0xA40");
    prog[12] = mark.slice()[0];
    @memcpy(prog[13..20], &[_]u32{ 0, 0, 0, 5, 0, 0, 0 });
    prog[20] = 0x40000005;
    prog[21] = 0x40000005;
    _ = try runFrom(testing.allocator, &state, &prog, 0, 64);
    try testing.expectEqual(@as(u32, 0xA40), state.s[14]);
    try testing.expectEqual(@as(u32, 0xBAC), state.s[13]);
}

test "a call and its return move A26..A30: a read before a rewrite refuses, A25 survives (fact 1202)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[25] = 0x301;
    state.a[27] = 0x302;
    state.s[5] = 5;
    // q0 call to 12, q1, q2 delay; back at q3: stx through A25, then through A27.  q12 returns.
    var prog: [32]u32 = @splat(0);
    prog[0] = 0x4080000B | 12 << 5;
    prog[1] = 0x40000005;
    prog[2] = 0x40000005;
    prog[3] = 0x4030000A | 25 << 11 | 5 << 16; // stx A25, s5
    prog[4] = 0x4030000A | 27 << 11 | 5 << 16; // stx A27, s5
    @memcpy(prog[12..19], &[_]u32{ 0, 0, 0, 5, 0, 0, 0 });
    prog[19] = 0x40000005;
    prog[20] = 0x40000005;
    try testing.expectError(RunError.UndefinedA, runFrom(testing.allocator, &state, &prog, 0, 64));
    try testing.expectEqual(@as(usize, 4), state.pc);
    try testing.expectEqual(@as(?u32, 5), state.readX(0x301));
    // A rewrite after the return makes A27 a plain register again.
    const agu = try asm_mod.assembleOne("x03.agu A27, A0, #0x302, #0, A0");
    try executeBundle(testing.allocator, &state, agu.slice());
    try executeBundle(testing.allocator, &state, &.{prog[4]});
    try testing.expectEqual(@as(?u32, 5), state.readX(0x302));
}

test "stx through A31 lands at an x03.agu pin (1201), at X:0 after lda (649), else refuses" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x5A1F;
    const stx31: u32 = 0x4030000A | 31 << 11 | 1 << 16;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{stx31}));
    const agu = try asm_mod.assembleOne("x03.agu A31, A0, #0x31F, #0, A0");
    try executeBundle(testing.allocator, &state, agu.slice());
    try executeBundle(testing.allocator, &state, &.{stx31});
    try testing.expectEqual(@as(?u32, 0x5A1F), state.readX(0x31F));
    try executeBundle(testing.allocator, &state, &.{0x40000006 | 31 << 21 | 0x25F << 5}); // lda A31, #0x25F
    state.s[1] = 0x1234;
    try executeBundle(testing.allocator, &state, &.{stx31});
    try testing.expectEqual(@as(?u32, 0x1234), state.readX(0));
}

test "lda sets A1..A30, A16 included (fact 1202)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]u32{ 5, 15, 16, 20, 26, 30 }) |n| {
        state.a[n] = 0x111;
        const w = 0x40000006 | n << 21 | 0x222 << 5;
        try executeBundle(testing.allocator, &state, &.{w});
        try testing.expectEqual(@as(u32, 0x222), state.a[n]);
    }
}

test "x16ld head 7 op 5 writes s<S2[28:25]> & 7 (431, 1339, mk104)" {
    for ([_][3]u32{ .{ 0x120000b8, 9, 0x8 }, .{ 0x120000b8, 9, 0x1234 }, .{ 0x0c0000b8, 6, 0xABCDEF } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[6] = 0x623;
        state.s[9] = 0x923;
        state.s[c[1]] = c[2];
        try executeBundle(testing.allocator, &state, &.{ 0xb8631cf6, 0x0075d905, c[0] });
        try testing.expectEqual(c[2] & 7, state.s[9]);
    }
}

test "x19 xrd writes A<h[29:25]> <- AGU3 after its read (fact 654)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[4] = 0x45;
    state.a[8] = 0x48;
    state.a[6] = 0x60;
    try state.putX(testing.allocator, 0x48, 0x77);
    try state.putX(testing.allocator, 0x60, 0x222);
    // 08e00019 08028002 80003000 60530554: s7 <- X:[A8], A4 <- A6 (fn 5).
    try executeBundle(testing.allocator, &state, &.{ 0x08e00019, 0x08028002, 0x80003000, 0x60530554 });
    try testing.expectEqual(@as(u32, 0x77), state.s[7]);
    try testing.expectEqual(@as(u32, 0x60), state.a[4]);
}

test "x16 mux 0 writes e<S1[23:20]> <- #head[20:5] beside the ALU (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x38029d36, 0x00158700, 0xf2370077 });
    try testing.expectEqual(@as(u32, 0x14E9), state.e[1]);
    try testing.expectEqual(@as(u32, 3), state.s[7] & 0xFFFF);
}

test "ld0e code 3 m2: s3 <- s9 >> 3 (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    try executeBundle(testing.allocator, &state, &.{ 0x8602688e, 0x90350307 });
    try testing.expectEqual(@as(u32, 0x124), state.s[3]);
    try testing.expectEqual(@as(u32, 0x1344), state.a[15]);
}

test "x17sty k = 1 under p1 stores and runs on; fn 11 is y - i (fact 968)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[1] = 1;
    state.e[2] = 0x1020;
    state.r[4] = 0x3004;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &.{ 0x20003017, 0x600105d1, 0x61fe7800 });
    try testing.expectEqual(@as(?u32, 0x323), state.getY(0x1020));
    try testing.expectEqual(@as(u32, 0x2FFE), state.e[2]);
    try testing.expect(!state.stop_now);
}

test "x00 call's R slot fn 0 reads e<w4[8:5]> (fact 969)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x00a55000, 0x7dbc0000, 0x00000000, 0xc1000004, 0x00200020, 0x07200008, 0x00006002 });
    try testing.expectEqual(@as(u32, 0x1010), state.r[6]);
    try testing.expectEqual(@as(u32, 0x1010), state.s[6] & 0xFFFF);
}

test "x16ld head 3 keeps the S1 op (fact 404)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x5505;
    state.s[3] = 0x3303;
    // the word with its X load into s0 (head dest cleared) and no A write (head[31] cleared)
    try executeBundle(testing.allocator, &state, &.{ 0x1c032436, 0x00045335, 0x0a0000b8 });
    try testing.expectEqual(@as(u32, 0x8808), state.s[3]);
}

test "class-05 code 0x19 m5 counts leading zeros; code 6 m2 #8 shifts left (fact 970)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_][2]u32{ .{ 0x223, 14 }, .{ 0x100, 15 }, .{ 0x4000, 9 }, .{ 0xFFFFFF, 0 }, .{ 8, 20 } }) |c| {
        state.s[2] = c[0];
        try executeBundle(testing.allocator, &state, &.{0x4a810325});
        try testing.expectEqual(c[1], state.s[2]);
    }
    const h: u32 = 0xc54090d9; // x19mac head: s1 <- s1 << s2
    try testing.expectEqual(@as(?u32, 0x012340), try aluWord(h, 4, 0x1234));
    try testing.expectEqual(@as(?u32, 0xFFF000), try aluWord(h, 4, -0x100));
    try testing.expectEqual(@as(?u32, 0), try aluWord(h, 0x223, 0x123));
}

test "ptst row 001 rel 7 reads true for a positive b (fact 970)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x300;
    state.s[12] = 0x200;
    try executeBundle(testing.allocator, &state, &.{0x68f3a96d});
    try testing.expectEqual(@as(u8, 1), state.p[10]);
}

test "x02.vc: the multiply reads the s its own X read overwrites as it was (fact 1167)" {
    const gpa = testing.allocator;
    // x02.vc s3, A5, A0, A0, A0, s9, s3, s4, s11, ... (the assembler refuses it, so raw)
    const words = [_]u32{ 0x00000002, 0x0000A000, 0x00001286, 0x00000000, 0x000A2D98, 0x00004200 };
    var state = State{};
    defer state.deinit(gpa);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    state.a[5] = 0x250;
    try state.putX(gpa, 0x250, 0x105);
    try executeBundle(gpa, &state, &words);
    try testing.expectEqual(@as(u32, 0x105), state.s[3]);
    // 2 * 0x323 * 0x423, the old s3's low product.
    try testing.expectEqual(@as(u32, 0x19F392), state.s[11]);
}

test "x02.vs: the multiply and low product run beside the X store (fact 1166)" {
    const gpa = testing.allocator;
    const b = try asm_mod.assembleOne("x02.vs s0, A12, A12, A0, A12, s9, s3, s4, s11, #1, #0, #0, s0, s0, #0, #0, #7, #0, #0, R0");
    var state = State{};
    defer state.deinit(gpa);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    state.s[3] = 0x1234;
    state.s[4] = 0x4000;
    state.a[12] = 0x2C0;
    try executeBundle(gpa, &state, b.slice());
    try testing.expectEqual(@as(u32, 9), state.s[9]);
    try testing.expectEqual(@as(u32, 0x1A0000), state.s[11]);
    try testing.expectEqual(@as(u32, 0x2C1), state.a[12]);
    try testing.expect(state.getX(0x2C0) != null);
}

test "x02.vs from s0 stores the last X word read << 8, as stx does (fact 709, 1175, 1176)" {
    const gpa = testing.allocator;
    // the measured words: x02.vs s0, A8, A8, A0, A8, s0, ...
    const b = [_]u32{ 0x00000002, 0x0000A000, 0x00100000, 0x00000008, 0x00102800, 0x00004600 };
    var state = State{};
    defer state.deinit(gpa);
    try state.putX(gpa, 0x280, 0x5A5A);
    _ = state.readX(0x280);
    try executeBundle(gpa, &state, &.{0x40000005});
    state.a[8] = 0x1B8B;
    try executeBundle(gpa, &state, &b);
    try testing.expectEqual(@as(?u32, 0x5A5A00), state.getX(0x1B8B));
    // an X read in the bundle right before: 0
    try state.putX(gpa, 0x600, 0x0ABC);
    state.a[1] = 0x600;
    const ld = try asm_mod.assembleOne("xld10 s0, #1, #0, s3, #0");
    try executeBundle(gpa, &state, ld.slice());
    try testing.expectEqual(@as(u32, 0x0ABC), state.s[3]);
    state.a[8] = 0x1B8B; // the store stepped A8
    try executeBundle(gpa, &state, &b);
    try testing.expectEqual(@as(?u32, 0), state.getX(0x1B8B));
    // only the latch's bits 15:0 are stored (1176)
    try executeBundle(gpa, &state, &.{0x40000005});
    state.xd = 0xABCDEF;
    state.a[8] = 0x1B8B;
    try executeBundle(gpa, &state, &b);
    try testing.expectEqual(@as(?u32, 0xCDEF00), state.getX(0x1B8B));
}

test "x02 third slot: sub, and an OR with plo on one register (fact 1165)" {
    const gpa = testing.allocator;
    const line = "x02.vc s0, A0, A0, A0, A0, s9, s3, s4, s11, #1, #2, #2, s5, s6, #0, #0, #16, #0, R0";
    var b = try asm_mod.assembleOne(line);
    var state = State{};
    defer state.deinit(gpa);
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    try executeBundle(gpa, &state, b.slice());
    // s10 <- s5 - s6; s9 and s11 take the high and low products of s3 * s4.
    try testing.expectEqual(@as(u32, 0xFFFF00), state.s[10]);
    try testing.expectEqual(@as(u32, 0), state.s[9]);
    try testing.expectEqual(@as(u32, 0x19F392), state.s[11]);
    // and on s11 too (w4[31:30] = 3: s<2 << 2 | 3>): silicon ORs the two writes.
    b = try asm_mod.assembleOne("x02.vc s0, A0, A0, A0, A0, s9, s3, s4, s11, #1, #2, #2, s5, s6, #3, #0, #31, #0, R0");
    var w = b.slice();
    var words: [6]u32 = undefined;
    @memcpy(words[0..w.len], w);
    words[4] |= 3 << 30;
    w = words[0..b.len];
    for (1..16) |k| state.s[k] = @intCast(0x100 * k + 0x23);
    try executeBundle(gpa, &state, w);
    try testing.expectEqual(@as(u32, 0x19F7B3), state.s[11]);
}

test "x02 mode 6 writes 0xE00000 | head[31:11]; the X store takes the old s (fact 971)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[9] = 0x923;
    state.a[11] = 0x2B0;
    for ([_][2]u32{ .{ 0xfffff802, 0xFFFFFF }, .{ 0x0091A002, 0xE01234 }, .{ 0x04000002, 0xE08000 } }) |c| {
        state.s[9] = 0x923;
        try executeBundle(testing.allocator, &state, &.{ c[0], 0x20000007, 0x00000001, 0x00000000, 0x00163048, 0x00000600 });
        try testing.expectEqual(c[1], state.s[9]);
        try testing.expectEqual(@as(?u32, 0x923), state.readX(0x2B0));
    }
}

test "clz of 0 is 24; a negative count shifts right (fact 971)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[2] = 0;
    try executeBundle(testing.allocator, &state, &.{0x4a810325});
    try testing.expectEqual(@as(u32, 24), state.s[2]);
    try testing.expectEqual(@as(?u32, 0x123), try aluWord(0xc54090d9, -4, 0x1234));
}

test "stY S[16:15] = 10 writes e1 only; x0e mux 0 sel 7 is 0; jmp mode 15 on p clear falls through (fact 972)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    try executeBundle(testing.allocator, &state, &.{ 0x201ff84f, 0x20030000 });
    try testing.expectEqual(@as(u32, 0xFFC2), state.e[1]);
    for ([_]u8{ 0, 1 }) |pv| {
        state.p[10] = pv;
        state.s[1] = 0x123;
        try executeBundle(testing.allocator, &state, &.{ 0x4020000e, 0x0af48000 });
        try testing.expectEqual(@as(u32, 0), state.s[1]);
    }
    state.p[14] = 0;
    try executeBundle(testing.allocator, &state, &.{0x79e0008b});
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[14] = 1;
    // 1247: taken on p set, to q + imm, arming the halt deadline.
    try executeBundle(testing.allocator, &state, &.{0x79e0008b});
    try testing.expectEqual(@as(?i32, 4), state.pending_jmp_offset);
    try testing.expect(state.arm_now);
    state.pending_jmp_offset = null;
    state.arm_now = false;
}

test "jmp mode 12 falls through on p set (fact 974)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{0x658000cb});
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "ptst row 010 rel 10 sets p (fact 981)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]u32{ 0xC23, 0xFFFFFB, 0 }) |v| {
        state.s[12] = v;
        state.p[14] = 0;
        try executeBundle(testing.allocator, &state, &.{0x7975016d});
        try testing.expectEqual(@as(u8, 1), state.p[14]);
    }
}

test "jmp mode 22 jumps relative on p set (fact 982)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[10] = 1;
    try executeBundle(testing.allocator, &state, &.{0x6ac0080b});
    try testing.expectEqual(@as(?i32, 0x40), state.pending_jmp_offset);
    var off = State{};
    defer off.deinit(testing.allocator);
    try executeBundle(testing.allocator, &off, &.{0x6ac0080b});
    try testing.expectEqual(@as(?i32, null), off.pending_jmp_offset);
}

test "x17 xpm counts e4 into p (fact 985)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const b = [_]u32{ 0x3282ad57, 0x9802a076, 0xc6044d01 };
    state.a[12] = 0x2C0;
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 } }) |row| {
        state.e[4] = row[0];
        state.p[7] = 1 - @as(u8, @intCast(row[2]));
        try executeBundle(testing.allocator, &state, &b);
        try testing.expectEqual(row[1], state.e[4]);
        try testing.expectEqual(@as(u8, @intCast(row[2])), state.p[7]);
    }
    try testing.expectEqual(@as(u32, 0x2C3), state.a[12]);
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

test "x00 ctl 0x0F falls through on p clear; in play a park resumes, or ends the packet at packet_end_at (fact 987, 990)" {
    const b = [_]u32{ 0x00A55800, 0x00500000, 0x00443800, 0x00D0000F, 0xD021A020, 0x06000036, 0x00000000 };
    var off = State{};
    defer off.deinit(testing.allocator);
    try executeBundle(testing.allocator, &off, &b);
    try testing.expect(!off.end_pending);
    var on = State{};
    defer on.deinit(testing.allocator);
    on.p[13] = 1;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &on, &b));
    on.resume_after_wait = true;
    try executeBundle(testing.allocator, &on, &b);
    try testing.expect(!on.end_pending);
    on.packet_end_at = on.pc;
    try executeBundle(testing.allocator, &on, &b);
    try testing.expect(on.end_pending);
}

test "an st pair copies R6 into s6 (fact 989)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[6] = 0x777;
    state.e[1] = 0x555;
    state.s[12] = 0x666;
    try executeBundle(testing.allocator, &state, &.{ 0x2cc5d9cf, 0x20000202 });
    try testing.expectEqual(@as(u32, 0x777), state.s[6]);
}

test "x19k beside its X store loads A with the store pointer + 1 (fact 994)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[10] = 0x2A0;
    try executeBundle(testing.allocator, &state, &.{ 0x800213f9, 0x80140000, 0x01d40000, 0x00050000 });
    try testing.expectEqual(@as(u32, 0x2A1), state.a[1]);
    try testing.expectEqual(@as(u32, 0x2A0), state.a[10]);
    try testing.expectEqual(@as(u32, 0x109F), state.e[1]);
}

test "jmp mode 12 with p clear jumps W + imm after two slots (fact 1004)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{0x5980008b});
    try testing.expectEqual(@as(?i32, 4), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{0x5980008b});
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "x16 class 100 with an offset jumps on p<S1[6:3]> (facts 1007-1009, 1551)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00007ff6, 0x01180032, 0x80002400 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00007ff6, 0x01180032, 0x80002400 });
    try testing.expectEqual(@as(?i32, 0x12), state.pending_jmp_offset);
}

test "x17ld S1[22:15] = 5 jumps back on p<S1[5:3]> (facts 1007-1009)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x00028039, 0x61915008 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[7] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x00028039, 0x61915008 });
    try testing.expectEqual(@as(?i32, -0x1BB), state.pending_jmp_offset);
}

test "tst compares A with #S[5:3] (fact 1011)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for ([_]struct { s: u32, p: u5, k: u32 }{
        .{ .s = 0x2c080000, .p = 6, .k = 0 }, .{ .s = 0x2e080008, .p = 7, .k = 1 },
        .{ .s = 0x30080030, .p = 8, .k = 6 }, .{ .s = 0x22080038, .p = 1, .k = 7 },
    }) |c| for (0..8) |id| {
        state.a[15] = @intCast(id);
        try executeBundle(testing.allocator, &state, &.{ 0x3fc00012, c.s });
        try testing.expectEqual(@as(u8, @intFromBool(id != c.k)), state.p[c.p]);
    };
}

test "the getb x19 reads w1[23:20] + 1 stream bits into s<w1[27:24]> (facts 1014, 1015)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.stream.appendSlice(testing.allocator, &.{ 0x11, 0x22 });
    state.stream_on = true;
    state.stream_bit = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00000419, 0x53304000, 0x81008701, 0x81E78000 });
    try testing.expectEqual(@as(u32, 8), state.s[3]);
    state.stream_bit = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00000419, 0x55504000, 0x81008701, 0x81E78000 });
    try testing.expectEqual(@as(u32, 0x22), state.s[5]);
    try testing.expectEqual(@as(usize, 9), state.stream_bit);
}

test "x17 a0200017 runs every syllable up to its landing q + 0xA (1016, 1350, mk119)" {
    // The word, then seven one-syllable adds s3 += s5 (q + 3 .. q + 9): all seven run.
    var prog: [0x10]u32 = undefined;
    prog[0..3].* = .{ 0xA0200017, 0x60300002, 0x80202004 };
    for (3..0x10) |k| prog[k] = 0x40000005;
    for (3..0xA) |k| prog[k] = 0x540199C5;
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 1;
    _ = try runFrom(testing.allocator, &state, &prog, 0, 64);
    try testing.expectEqual(@as(u32, 7), state.s[3]);
}

test "x17sty op 0xE at n = 0 passes a beside its Y store (fact 1018)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0xFFF0F0;
    state.s[5] = 0x523;
    state.e[1] = 0x7A0;
    try executeBundle(testing.allocator, &state, &.{ 0x800001d7, 0xa8008800, 0x62001a0a });
    try testing.expectEqual(@as(u32, 0xF0F0), state.r[1]);
    try testing.expectEqual(@as(?u32, 0x523), state.getY(0x7A0));
}

test "0x10's class-011 pair loads R<S[14:11]> (fact 1021)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x108E;
    try state.putY(testing.allocator, 0x108E, 4);
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64460800 });
    try testing.expectEqual(@as(u32, 4), state.r[1]);
    try testing.expectEqual(@as(u32, 0), state.r[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64461000 });
    try testing.expectEqual(@as(u32, 4), state.r[2]);
}

test "0x10's class-011 pair writes s<h[24:21]> <- #h[20:5] (fact 1023)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0xFFFF;
    try executeBundle(testing.allocator, &state, &.{ 0x00200030, 0x64460800 });
    try testing.expectEqual(@as(u32, 1), state.s[1]);
}

test "x17rsub op 2 clears its p beside op 0's writes (fact 1020)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[1] = 1;
    state.r[2] = 0xFFFF;
    state.s[2] = 7;
    state.a[5] = 0x205;
    state.r[8] = 0x3008;
    try executeBundle(testing.allocator, &state, &.{ 0xaba00017, 0x0310a812, 0x26000104 });
    try testing.expectEqual(@as(u8, 0), state.p[1]);
    try testing.expectEqual(@as(u32, 0), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.a[5]);
    try testing.expectEqual(@as(u32, 0), state.r[8]);
}

test "x17ms mux 1 loads 0, writes its A and sets its p (fact 1024)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.e[9] = 0x1090;
    try state.putY(testing.allocator, 0x1090, 0xE209);
    try executeBundle(testing.allocator, &state, &.{ 0x1c229617, 0x11048a93, 0xa0000002 });
    try testing.expectEqual(@as(u32, 0), state.s[1]);
    try testing.expectEqual(@as(?u32, 0x123), state.getY(0x1090));
    try testing.expectEqual(@as(u32, 0x14B0), state.a[6]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
}

test "x19 20000019 steps e2 back by R4 (fact 1025)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.r[4] = 0x3004;
    try executeBundle(testing.allocator, &state, &.{ 0x20000019, 0x49E803A9, 0x00000000, 0xE4000001 });
    try testing.expectEqual(@as(u32, 0xE01C), state.e[2]);
}

test "x17e 00023a97 waits in play and writes e3 and e6 (fact 1026)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{ 0x00023a97, 0x0086ca00, 0x80030300 }));
    state.resume_after_wait = true;
    try executeBundle(testing.allocator, &state, &.{ 0x00023a97, 0x0086ca00, 0x80030300 });
    try testing.expectEqual(@as(u32, 0x11D4), state.e[3]);
    try testing.expectEqual(@as(u32, 0x102F), state.e[6]);
}

test "x19 00000019 00100129 loads s1 from Y:[e2] and steps e2 (fact 1027)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1030;
    try state.putY(testing.allocator, 0x1030, 0xE203);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00100129, 0x00000400, 0xE4000403 });
    try testing.expectEqual(@as(u32, 0xE203), state.s[1]);
    try testing.expectEqual(@as(u32, 0x1031), state.e[2]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xFFF00129, 0x00000403, 0xE4000403 });
    try testing.expectEqual(@as(u32, 0x1032), state.e[2]);
}

test "x15pt lut 2 with S[7] = 0 ORs its p (fact 1029)" {
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 1 }, .{ 1, 0, 1 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[8] = c[0];
        state.p[7] = c[1];
        state.p[3] = 1 - c[2];
        try executeBundle(testing.allocator, &state, &.{ 0x9c0278b5, 0x26e5ba41 });
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(@as(u32, 0x13C5), state.e[3]);
    }
}

test "x19imm fn 11 is y - i, its R load from the old e (fact 1031)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[5] = 0x10;
    state.e[3] = 0x1040;
    try state.putY(testing.allocator, 0x1040, 0xE204);
    try executeBundle(testing.allocator, &state, &.{ 0x6A000019, 0x00070816, 0x00022008, 0x27D38000 });
    try testing.expectEqual(@as(u32, 0x000C), state.e[3]);
    try testing.expectEqual(@as(u32, 0xE204), state.r[8]);
}

test "x19imm 6a000019 clears p4 (fact 1036)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x6A000019, 0x00070816, 0x00022008, 0x27D38000 });
    try testing.expectEqual(@as(u8, 0), state.p[4]);
}

test "x19 80000019 steps e13 down into R13, and jumps + 0xA33 on p1 (1037, 1484, 1545)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x80000019, 0x28CC020E, 0x000D0000, 0xFA000001 };
    state.e[13] = 0x30;
    state.r[13] = 0xE0;
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0xA33), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x2F), state.e[13]);
    try testing.expectEqual(@as(u32, 0x2F), state.r[13]);
    state.pending_jmp_offset = null;
    state.p[1] = 0;
    state.e[13] = 0x10D0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x10CF), state.e[13]);
    try testing.expectEqual(@as(u32, 0x10CF), state.r[13]);
}

test "x16 00200016 42046001 zeroes s1 and writes A2 <- A1 + R1 (fact 1038)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.a[1] = 0x210;
    state.r[1] = 0x3001;
    state.a[2] = 0x220;
    try executeBundle(testing.allocator, &state, &.{ 0x00200016, 0x42046001, 0x40000080 });
    try testing.expectEqual(@as(u32, 0), state.s[1]);
    try testing.expectEqual(@as(u32, 0x3211), state.a[2]);
}

test "x16 with S1 01005000 loads s1 from X:[A3] under p1 clear (fact 1039)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00200016, 0x01005000, 0x01FFE638 };
    state.a[3] = 0x777;
    try state.putX(testing.allocator, 0x777, 0x5A3C);
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[1]);
    try testing.expectEqual(@as(u32, 0x777), state.a[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, -13), state.pending_jmp_offset); // 1767
}

test "40000015 a36a2181 loads s3, counts e4 and sets p1 while it is above 0 (1766)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[5] = 0xF00;
    state.e[4] = 2;
    try state.putX(testing.allocator, 0xF00, 0xFFD6B5);
    for ([_]u8{ 1, 0 }) |p| {
        try executeBundle(testing.allocator, &state, &.{ 0x40000015, 0xA36A2181 });
        try testing.expectEqual(p, state.p[1]);
    }
    try testing.expectEqual(@as(u32, 0xFFD6B5), state.s[3]);
}

test "x18 80800018 loads s4 from X:[A9 + e14] and steps A9 past it (fact 1040)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[9] = 0x290;
    state.e[14] = 0x10E0;
    state.p[2] = 1;
    try state.putX(testing.allocator, 0x1370, 0x4444);
    try executeBundle(testing.allocator, &state, &.{ 0x80800018, 0x80028024, 0x0000A97B, 0x00048100 });
    try testing.expectEqual(@as(u32, 0x4444), state.s[4]);
    try testing.expectEqual(@as(u32, 0x1371), state.a[9]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[14]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
}

test "x16 44029536 loads A4 with its immediate (fact 1041)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[4] = 0x240;
    try executeBundle(testing.allocator, &state, &.{ 0x44029536, 0x00040052, 0xE1A70019 });
    try testing.expectEqual(@as(u32, 0x14A9), state.a[4]);
}

test "a jmp mode 4 call lands at the arm's base + imm and replaces an open link (1042, 1257)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.link = 0xCFE;
    state.pc = 0x2BC;
    state.call_base = 0x100;
    state.call4_base = 0x100;
    try executeBundle(testing.allocator, &state, &.{0x4083dc2b});
    try testing.expect(state.call_pending);
    try testing.expectEqual(@as(?i32, 0x100 + 0x1EE1 - 0x2BC), state.pending_jmp_offset);
}

test "x04 a0000004 loads s5 from X:[A8] and steps A3 into R5 (fact 1044)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[8] = 0x280;
    state.a[3] = 0x230;
    state.r[4] = 0x3004;
    try state.putX(testing.allocator, 0x280, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00280003, 0x00102828, 0x09404000 });
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[5]);
    try testing.expectEqual(@as(u32, 0x3004), state.e[5]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x231), state.r[5]);
    try testing.expectEqual(@as(u32, 0x280), state.a[8]);
}

test "x17 1c000017 counts e5 down into p3 (fact 1046)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.a[6] = 0x777;
        state.a[7] = 0x777;
        try state.putX(testing.allocator, 0x777, 0xEA8B);
        try executeBundle(testing.allocator, &state, &.{ 0x1C000017, 0xD802A034, 0xC0056D40 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0xEA8B), state.s[11]);
        try testing.expectEqual(@as(u32, 0x778), state.a[8]);
    }
}

test "x19 9884b9f9 runs s9 <- s6 - s7 and branches back on p3 (facts 1047, 1086)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x9884B9F9, 0x3F9C0002, 0x80D40001, 0xC0050001 };
    state.s[6] = 0x623;
    state.s[7] = 0x723;
    state.a[10] = 0x2A0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0xFFFF00), state.s[9]);
    try testing.expectEqual(@as(u32, 0x2A1), state.a[10]);
    state.p[3] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, -0x19), state.pending_jmp_offset);
}

test "01200019 0a028001 .., 10800019 08028002 .. and 10200012 a0000002 set a group's twiddles up (1763-1765)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[3] = 2;
    state.a[4] = 0x6C0;
    try state.putX(testing.allocator, 0x1606, 0xA57D86);
    try executeBundle(testing.allocator, &state, &.{ 0x01200019, 0x0A028001, 0x00003000, 0x60518B02 });
    try testing.expectEqual(@as(u32, 0x1606), state.a[8]);
    try executeBundle(testing.allocator, &state, &.{ 0x10800019, 0x08028002, 0x00003000, 0x61540080 });
    try testing.expectEqual(@as(u32, 0xA57D86), state.s[4]);
    try testing.expectEqual(@as(u32, 0x1506), state.a[8]);
    try executeBundle(testing.allocator, &state, &.{ 0x10200012, 0xA0000002 });
    try testing.expectEqual(@as(u32, 0x6BF), state.a[4]);
}

test "00200019 00045000 .. sets p2 at a stage's last group, 08406012 a0000001 jumps back 0x3B before it (1762, 1768)" {
    for ([_]struct { u32, ?i32 }{ .{ 1, -0x3B }, .{ 3, -0x3B }, .{ 4, null } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[5] = c[0];
        state.a[12] = 4;
        state.r[3] = 0x40;
        state.a[6] = 0x6C0;
        try executeBundle(testing.allocator, &state, &.{ 0x00200019, 0x00045000, 0x104E0000, 0x01D62803 });
        try executeBundle(testing.allocator, &state, &.{ 0x60830017, 0x40000000, 0x41F14406 });
        try testing.expectEqual(c[1], state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x700), state.a[6]);
    }
}

test "x17 c0960017 adds R8 into A12 and R8 (fact 1051)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[12] = 0x2C0;
    state.r[8] = 0x3008;
    try executeBundle(testing.allocator, &state, &.{ 0xC0960017, 0x100500A0, 0x40000110 });
    try testing.expectEqual(@as(u32, 0x32C8), state.a[12]);
    try testing.expectEqual(@as(u32, 0x32C8), state.r[8]);
}

test "x18 80829df8 steps A15 into A12 and reads a Y byte (fact 1052)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[13] = 0x2D0;
    state.a[15] = 0x2F0;
    state.e[6] = 0x1060;
    try state.putY(testing.allocator, 0x1060, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x80829DF8, 0x50243007, 0x0600018D, 0x4CC78000 });
    try testing.expectEqual(@as(u32, 0x14EF), state.e[2]);
    try testing.expectEqual(@as(u32, 0x2F1), state.a[15]);
    try testing.expectEqual(@as(u32, 0x5C1), state.a[12]);
    try testing.expectEqual(@as(u32, 0x3C00), state.s[4]);
    try testing.expectEqual(@as(u32, 0x1060), state.e[6]);
}

test "00000003 2000f300 negates s1 and copies A1 into A12 and A5 (fact 1053)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.e[2] = 0x1020;
    state.r[2] = 0x3002;
    state.a[1] = 0x210;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x2000F300, 0x01580270, 0x10001401, 0x00020818, 0x20900D00 });
    try testing.expectEqual(@as(u32, 0xFEDD), state.s[1] & 0xFFFF);
    try testing.expectEqual(@as(u32, 0x4022), state.s[3]);
    try testing.expectEqual(@as(u32, 0x210), state.a[12]);
    try testing.expectEqual(@as(u32, 0x211), state.a[5]);
}

test "x18 8e000018 steps e6 and e3 with old values first (fact 1054)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[4] = 0x423;
    state.s[8] = 0x823;
    state.e[3] = 0x1030;
    state.e[6] = 0x1060;
    state.a[15] = 0x2F0;
    try executeBundle(testing.allocator, &state, &.{ 0x8E000018, 0x42250831, 0x28110635, 0xEC0781D2 });
    try testing.expectEqual(@as(u32, 0x423), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1061), state.e[2]);
    try testing.expectEqual(@as(u32, 0x102F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x2F1), state.a[3]);
}

test "000000e2 00000110 reads a Y byte through e2 and sets p1 (fact 1055)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.e[6] = 0x1060;
    state.s[2] = 0x223;
    state.s[3] = 3;
    state.r[6] = 10;
    state.a[3] = 2;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x44), state.s[2]);
    try testing.expectEqual(@as(u32, 0x105F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x3D0), state.a[15]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "000000e2 00000110's p1 is the e6 count-down test (fact 1063)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 }, .{ 0xFFFF, 0xFFFE, 0 }, .{ 0x7FFF, 0x7FFE, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[6] = c[0];
        state.p[1] = @intCast(1 - c[2]);
        try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
        try testing.expectEqual(c[1], state.e[6]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "00000002 40000110 reads a Y byte through e2 and steps A3 into A2 (fact 1056)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.a[3] = 0x230;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x40000110, 0x03060000, 0x100309A3, 0x000A1808, 0x00001E00 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[1]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x501), state.a[2]);
}

test "x17 8c000017 4002a001 loads s2 from X:[A2] and steps A3 (fact 1057)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[2] = 0x220;
    state.a[3] = 0x230;
    try state.putX(testing.allocator, 0x220, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x8C000017, 0x4002A001, 0xC0004800 });
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[2]);
    try testing.expectEqual(@as(u32, 0x220), state.a[2]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
}

test "c0000003 00002003 takes the low word of the doubled product and steps A12 (fact 1058)" {
    for ([_][3]u32{ .{ 0x123, 0x223, 0x4DB92 }, .{ 0x777, 0x223, 0x1FE68A }, .{ 0x123, 0x777, 0x10F88A }, .{ 0x47, 0x87, 0x4AE2 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.s[2] = c[1];
        state.s[5] = 0x523;
        state.a[15] = 0x2F0;
        state.a[12] = 0x2C0;
        try state.putX(testing.allocator, 0x2F0, 0x5A3C);
        try executeBundle(testing.allocator, &state, &.{ 0xC0000003, 0x00002003, 0x01400A42, 0x0000300C, 0x00042A38, 0x00040102 });
        try testing.expectEqual(c[2], state.s[4]);
        try testing.expectEqual(@as(u32, 0x5A3C), state.s[7]);
        try testing.expectEqual(@as(u32, 0), state.s[5]);
        try testing.expectEqual(@as(u32, 0x2C2), state.a[12]);
    }
}

test "x18 0e000018 copies s6 into s2 and shifts s4 into s8 (facts 1059, 1757)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[6] = 0x623;
    state.s[3] = 0xFFFFFD;
    state.s[4] = 0x100;
    try executeBundle(testing.allocator, &state, &.{ 0x0E000018, 0x6804E800, 0x00040001, 0x81044118 });
    try testing.expectEqual(@as(u32, 0x623), state.s[2]);
    try testing.expectEqual(@as(u32, 0x800), state.s[8]);
}

test "00400010 65660013 loads e2 through itself from Y and s2 from X:[A12] (fact 1060)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.a[12] = 0x777;
    try state.putY(testing.allocator, 0x1020, 0x6677);
    try state.putX(testing.allocator, 0x777, 0x31A);
    try executeBundle(testing.allocator, &state, &.{ 0x00400010, 0x65660013 });
    try testing.expectEqual(@as(u32, 0x6677), state.e[2]);
    try testing.expectEqual(@as(u32, 0x31A), state.s[2]);
}

test "00144610 401401e0 sets e3 to R2 + 0x1E00 (facts 1061, 1106)" {
    for ([_][2]u32{ .{ 0x3002, 0x4E02 }, .{ 0, 0x1E00 }, .{ 5, 0x1E05 }, .{ 0x1234, 0x3034 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1E12;
        state.r[2] = c[0];
        state.r[3] = 7;
        try executeBundle(testing.allocator, &state, &.{ 0x00144610, 0x401401E0 });
        try testing.expectEqual(c[1], state.e[3]);
    }
}

test "a 7-syllable word counts e5 down into p3, steps A7 and sets s3 (fact 1116)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x3FE, 0x3FD, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.s[3] = 0x323;
        state.a[7] = 0x270;
        try executeBundle(testing.allocator, &state, &.{ 0x00004000, 0x00340000, 0x001CC400, 0x007000EF, 0x30000A0A, 0x4000000E, 0x00003002 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0x271), state.a[7]);
        try testing.expectEqual(@as(u32, 8), state.s[3]);
    }
}

test "800217b6 01180020 ..'s layout runs 800216b6 01180020 ..'s slots (1537's test; 1591 queues plain jumps)" {
    const halt = try asm_mod.assembleOne("x17.halt");
    var buf: [48]u32 = @splat(0x40000005);
    @memcpy(buf[0..3], &[_]u32{ 0x800217B6, 0x01180020, 0x80004400 }); // +0x22 on p6
    @memcpy(buf[3..10], &[_]u32{ 0x00000000, 0x00000040, 0x00000000, 0x20000000, 0x00106020, 0x06000030, 0x00001002 });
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
    const loop = [_]u32{ 0xC0000003, 0x20000001, 0x180E6000, 0x82800007, 0x00004002, 0x001CC000, 0x20F4A070, 0x406E0000, 0x6A000019, 0x00070816, 0x00022008, 0x27D38000 };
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
            try testing.expectEqual(@as(u32, if (via_c65) 0x400 else 0xE0), state.readA(7));
            try testing.expectEqual(@as(u32, if (via_c65) 0xFFFE else 0xFFFF), state.e[5]);
            try testing.expectEqual(@as(u32, 0x129C), state.e[3]);
            try testing.expectEqual(@as(u32, 0x400), state.r[8]);
        }
    }
}

test "a low5 0x08 word outside h[31:30] = 00 is not a br" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0xC0400669}));
}

test "01768800 00580098 ..'s group writes A8 <- 2 * A10 before 81248eac reads it (1397)" {
    const group = [_]u32{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004, 0x00000017, 0x77018000, 0xA0000042, 0x81248EAC };
    for ([_]u32{ 0, 0x123 }) |a10| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(10, a10);
        state.setA(8, 1);
        state.p[9] = 1; // 0x914 jumps on p9 (ctl 3, w4[31:28])
        var prog: [0x18]u32 = @splat(0x40000005);
        @memcpy(prog[0..group.len], &group);
        _ = try runLinear(testing.allocator, &state, &prog);
        try testing.expectEqual(2 * a10, state.readA(8));
        // 0x91E: p9 <- R2 0 >= A8, the new A8 (silicon's p9 1 with A10 0).
        try testing.expectEqual(@as(u8, @intFromBool(a10 == 0)), state.p[9]);
    }
}

test "x19 10a28819 jumps +0x123B loading e6, 10000016 jumps -5 on p2 with e2 - R2 (facts 1127-1131)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[6] = 0x1060;
    state.r[2] = 0x3002;
    try executeBundle(testing.allocator, &state, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(?i32, 0x123B), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x4453), state.e[6]); // 1127's seeded frame: R2 + 0x1451
    var z = State{};
    defer z.deinit(testing.allocator);
    try executeBundle(testing.allocator, &z, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(u32, 0x1451), z.e[6]); // 1321
    var b = State{};
    defer b.deinit(testing.allocator);
    b.e[2] = 0x1020;
    b.r[2] = 0x1234;
    for (1..16) |k| b.p[k] = @intFromBool(k != 2);
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, null), b.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0xFDEC), b.e[2]);
    b.p[2] = 1;
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, -5), b.pending_jmp_offset);
}

test "the x18 c9800020 trio, 300001d6 and e848e1ac on both seed sets (facts 1132, 1133)" {
    for ([_]bool{ false, true }) |rs| {
        var st = State{};
        defer st.deinit(testing.allocator);
        for (1..16) |k| {
            const kk: u32 = @intCast(k);
            st.e[k] = if (rs) (0x2400 + 0x31 * kk) else (0x1000 + 0x10 * kk);
            st.a[k] = 0x200 + 0x10 * kk;
            st.r[k] = if (rs) (0x500 + 0x23 * kk) else (0x3000 + kk);
        }
        var a = st;
        try executeBundle(testing.allocator, &a, &.{ 0x00000018, 0xC9800020, 0x002180EE, 0x0C000101 });
        try testing.expectEqual(st.e[6] + 1, a.e[6]);
        try testing.expectEqual(st.e[11] - 1, a.e[11]);
        try testing.expectEqual(@as(u8, 1), a.p[2]);
        var b = st;
        try executeBundle(testing.allocator, &b, &.{ 0x300001D6, 0x00A04306, 0x60002103 });
        try testing.expectEqual(@as(u32, if (rs) 0x2AF8 else 0x4066), b.e[12]);
        var c = st;
        c.p[2] = 1;
        try executeBundle(testing.allocator, &c, &.{0xE848E1AC});
        try testing.expectEqual(@as(u32, if (rs) 0xFD54 else 0xD2DC), c.r[13]);
        try testing.expectEqual(@as(u8, 0), c.p[2]);
    }
}

test "3801e017 steps R7 down 0x3C and jumps back 4 on p2 (facts 1134, 1135)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[7] = 0x3007;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(u32, 0x2FCB), state.r[7]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(?i32, -4), state.pending_jmp_offset);
}

test "00000ff9 clears the scale factor Y:[e2] points at before e2 is loaded (fact 1789)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x13CE;
    try state.putY(testing.allocator, 0x13CE, 0x7D);
    try state.putY(testing.allocator, 0x7F, 0x55);
    try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
    try testing.expectEqual(@as(u32, 0), state.getY(0x13CE) orelse 0xBAD);
    try testing.expectEqual(@as(u32, 0x55), state.getY(0x7F) orelse 0xBAD);
}

test "00000ff9 counts e9 down into p2 and 402c44c7's rop writes e2 (facts 1136, 1137)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[9] = 0x1090;
    try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
    try testing.expectEqual(@as(u32, 0x7F), state.e[2]);
    try testing.expectEqual(@as(u32, 0x108F), state.e[9]);
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    state.e[6] = 0x1060;
    state.r[2] = 0x3002;
    try executeBundle(testing.allocator, &state, &.{0x402C44C7});
    try testing.expectEqual(@as(u32, 0x4062), state.e[2]);
    for ([_][2]u32{ .{ 1, 0 }, .{ 0, 0xFFFF } }) |c| {
        state.e[9] = c[0];
        state.p[2] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
        try testing.expectEqual(c[1], state.e[9]);
        try testing.expectEqual(@as(u8, 0), state.p[2]);
    }
}

test "23000d00 and 40171012 on both seed sets (facts 1138, 1140)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x2493;
    state.s[4] = 0x423;
    state.r[9] = 0x3009;
    try executeBundle(testing.allocator, &state, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 });
    try testing.expectEqual(@as(u32, 0x2492), state.e[2]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
    try testing.expectEqual(@as(u32, 0), state.r[9]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
    state.r[8] = 0x618;
    try executeBundle(testing.allocator, &state, &.{ 0x40171012, 0x2BAD8CD2 });
    try testing.expectEqual(@as(u32, 0x618), state.s[4]);
    try testing.expectEqual(@as(u32, 0x618), state.e[8]);
    try testing.expectEqual(@as(u32, 0x618), state.r[13]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
}

test "the x00 product word's Y:0 load, clears and p3 jump (facts 1142, 1143, 1145)" {
    const w = [_]u32{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0, 0x5A5B);
    state.s[7] = 0x6889;
    state.s[8] = 0x6778;
    state.p[8] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1F38), state.s[8]);
    try testing.expectEqual(@as(u32, 0x2A), state.s[7]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.r[8]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.e[1]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
    try testing.expectEqual(@as(u8, 0), state.p[8]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[3] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x6EF), state.pending_jmp_offset);
}

test "0000000f clears R5 and e2, 27c401f2 sets p1 with R7 (fact 1151)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x2462;
    state.r[5] = 0x5AF;
    try executeBundle(testing.allocator, &state, &.{ 0x0000000F, 0xA0202810 });
    try testing.expectEqual(@as(u32, 0), state.e[2]);
    try testing.expectEqual(@as(u32, 0), state.r[5]);
    state.e[15] = 0x26DF;
    try executeBundle(testing.allocator, &state, &.{ 0x27C401F2, 0x22F80068 });
    try testing.expectEqual(@as(u32, 0x26E0), state.r[7]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "x03.agu sets p<w2[16:13]>, x18.min sets p1 (fact 1158)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[14] = 0x100;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000002, 0x0140E000, 0x0400180E, 0x00006838, 0x00140102 });
    try testing.expectEqual(@as(u8, 1), state.p[7]);
    try testing.expectEqual(@as(u32, 0x100), state.a[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000002, 0x0140A000, 0x0400180E, 0x00006838, 0x00140102 });
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    state.s[5] = 5;
    try executeBundle(testing.allocator, &state, &.{ 0x4C000018, 0x00010500, 0x00004014, 0x61D53805 });
    try testing.expectEqual(@as(u8, 1), state.p[1]);
    try testing.expectEqual(@as(u32, 0), state.s[5]);
}

test "c0400668 changes nothing and 00000016 54640000 clears e6 and R7 (facts 1125, 1126)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{0xC0400668});
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
    try testing.expectEqual(@as(u32, 0), state.e[6]);
    try testing.expectEqual(@as(u32, 0), state.r[7]);
    try testing.expectEqual(@as(u32, 0x1050), state.e[5]);
    try testing.expectEqual(@as(u32, 0x3008), state.r[8]);
}

test "00000016 01181848 80012800 clears R3 and nothing else (00000016 01181848 .., 1398)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.s[k] = 0x100 * @as(u32, @intCast(k)) + 0x23;
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.setA(k, 0x200 + 0x10 * @as(u32, @intCast(k)));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
        state.p[k] = @intCast(k & 1);
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(u32, 0), state.r[3]);
    var want = before.r;
    want[3] = 0;
    try testing.expectEqual(want, state.r);
    try testing.expectEqual(before.s, state.s);
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(before.p, state.p);
    try testing.expectEqual(before.readA(12), state.readA(12));
}

test "00000016 01181848 80012800 jumps to q + 0x94 on p9 (00000016 01181848 .., 1399)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, 0x94), state.pending_jmp_offset);
}

test "00000003 06000000 .. jumps q + 0x180 on p9 clear (1400, 1681)" {
    const w = [_]u32{ 0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000 };
    var clear = State{};
    defer clear.deinit(testing.allocator);
    try executeBundle(testing.allocator, &clear, &w);
    try testing.expectEqual(@as(?i32, 0x180), clear.pending_jmp_offset);
    var set = State{};
    defer set.deinit(testing.allocator);
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 9, 10, 12, 13, 14 }) |k| set.p[k] = 1;
    try executeBundle(testing.allocator, &set, &w);
    try testing.expectEqual(@as(?i32, null), set.pending_jmp_offset);
    for (1..16) |k| {
        var one = State{};
        defer one.deinit(testing.allocator);
        one.p[k] = 1;
        try executeBundle(testing.allocator, &one, &w);
        try testing.expectEqual(@as(?i32, if (k == 9) null else 0x180), one.pending_jmp_offset);
    }
}

test "00e02ff8 48010004 ..: s7 <- e5, A8 <- 0x17F, jumps q + 0x32 on p4 set (1401, 1682)" {
    const w = [_]u32{ 0x00E02FF8, 0x48010004, 0x41900001, 0x00000200 };
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 10, 12, 13, 14 }) |k| state.p[k] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1050), state.s[7]);
    try testing.expectEqual(@as(u32, 0x17F), state.readA(8));
    try testing.expectEqual(@as(?i32, 0x32), state.pending_jmp_offset);
    var clear = State{};
    defer clear.deinit(testing.allocator);
    try executeBundle(testing.allocator, &clear, &w);
    try testing.expectEqual(@as(?i32, null), clear.pending_jmp_offset);
    for (1..16) |k| {
        var one = State{};
        defer one.deinit(testing.allocator);
        one.p[k] = 1;
        try executeBundle(testing.allocator, &one, &w);
        try testing.expectEqual(@as(?i32, if (k == 4) 0x32 else null), one.pending_jmp_offset);
    }
}

test "00000003 00300120 .. crosses e3 / e4, clears s6, sets p9 (1402)" {
    const w = [_]u32{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x5000;
    state.e[4] = 0x1234;
    state.s[6] = 0x623;
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 10, 12, 13, 14, 5 }) |k| state.p[k] = 1;
    const p_before = state.p;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1233), state.e[3]);
    try testing.expectEqual(@as(u32, 0x5001), state.e[4]);
    try testing.expectEqual(@as(u32, 0), state.s[6]);
    var want = p_before;
    want[9] = 1;
    try testing.expectEqual(want, state.p);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    for ([_][2]u32{ .{ 0x0A03, 0x0A03 }, .{ 0x8123, 0xFF8123 } }) |c| {
        var all = State{};
        defer all.deinit(testing.allocator);
        all.p = @splat(1);
        all.e[3] = 0x1030;
        all.e[4] = 0x1040;
        try all.putY(testing.allocator, 0x1030, c[0]);
        try all.putY(testing.allocator, 0x1040, 0x0A04);
        try executeBundle(testing.allocator, &all, &w);
        try testing.expectEqual(c[1], all.s[6]);
        try testing.expectEqual(@as([16]u8, @splat(1)), all.p);
    }
}

test "190281e3 00180118 ..: s5 <- s6, s6 <- 0, e3 <- e4 + 1, e4 <- e3 - 1, p9 (1403)" {
    const w = [_]u32{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x5000;
    state.e[4] = 0x1234;
    state.s[5] = 0x523;
    state.s[6] = 0x623;
    state.p = @splat(1);
    try state.putY(testing.allocator, 0x1234, 0x8456);
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1235), state.e[3]);
    try testing.expectEqual(@as(u32, 0x4FFF), state.e[4]);
    try testing.expectEqual(@as(u32, 0x623), state.s[5]);
    try testing.expectEqual(@as(u32, 0xFF8456), state.s[6]);
    try testing.expectEqual(@as([16]u8, @splat(1)), state.p);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "990281e3 a0000119 .. shifts Y:[e3] through s6 / s5, looping on p9 (1404, mk185)" {
    const w = [_]u32{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 };
    const cases = [_]struct { p9: u8, e4: u32, s5: u32, s6: u32, e3: u32, e4_out: u32, a6: u32, p9_out: u8 }{
        .{ .p9 = 0, .e4 = 2, .s5 = 0x666, .s6 = 0x1110, .e3 = 0x1011, .e4_out = 1, .a6 = 0x261, .p9_out = 1 },
        .{ .p9 = 1, .e4 = 0, .s5 = 0x1110, .s6 = 0x1111, .e3 = 0x1012, .e4_out = 0xFFFE, .a6 = 0x262, .p9_out = 0 },
        .{ .p9 = 1, .e4 = 2, .s5 = 0x1111, .s6 = 0x1112, .e3 = 0x1013, .e4_out = 0xFFFF, .a6 = 0x263, .p9_out = 0 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (0..0x40) |i| try state.putY(testing.allocator, 0x1000 + @as(u32, @intCast(i)), 0x1100 + @as(u32, @intCast(i)));
        state.e[3] = 0x1010;
        state.e[4] = c.e4;
        state.setA(6, 0x260);
        state.s[5] = 0x555;
        state.s[6] = 0x666;
        state.p[9] = c.p9;
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(c.s5, state.s[5]);
        try testing.expectEqual(c.s6, state.s[6]);
        try testing.expectEqual(c.e3, state.e[3]);
        try testing.expectEqual(c.e4_out, state.e[4]);
        try testing.expectEqual(c.a6, state.readA(6));
        try testing.expectEqual(c.p9_out, state.p[9]);
    }
}

test "a2000010 be07636d: e11 - 1, e13 <- e15 + R1, no jump (1414, mk197)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[11] = 0x500;
    state.e[13] = 0x1234;
    state.e[15] = 0x2345;
    state.r[1] = 0x3001;
    try executeBundle(testing.allocator, &state, &.{ 0xA2000010, 0xBE07636D });
    try testing.expectEqual(@as(u32, 0x4FF), state.e[11]);
    try testing.expectEqual(@as(u32, 0x5346), state.e[13]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "18176ef0 41860000: e7 <- Y[e7], e12 <- R11 - 1 (1443, mk227)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x2869, 0x10);
    state.e[7] = 0x2869;
    state.r[11] = 0xB0;
    try executeBundle(testing.allocator, &state, &.{ 0x18176EF0, 0x41860000 });
    try testing.expectEqual(@as(u32, 0x10), state.e[7]);
    try testing.expectEqual(@as(u32, 0xAF), state.e[12]);
}

test "40054e0f a25e0961: R1 <- 0x2A70, e12 + 1 (1438, 1442, mk219, mk227)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x40054E0F, 0xA25E0961 });
    try testing.expectEqual(@as(u32, 0x2A70), state.r[1]);
    try testing.expectEqual(@as(u32, 0x10C1), state.e[12]);
}

test "026003f7 4283ca00 .. / 00000019 00040000 .. / 1142a817 b20ce19c ..: e14 and the band's last line (1446 - 1448, mk233 - mk235)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[10] = 4;
    state.r[1] = 0x2A70;
    try executeBundle(testing.allocator, &state, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 });
    try testing.expectEqual(@as(u32, 3), state.e[14]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 });
    try testing.expectEqual(@as(u32, 2), state.e[14]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    try testing.expectEqual(@as(?u32, 0x1F), state.getY(0x2A70));
    state.setA(1, 0x210);
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 3), state.e[12]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[14]);
    try executeBundle(testing.allocator, &state, &.{ 0x840C3592, 0xA0128510 });
    try executeBundle(testing.allocator, &state, &.{0x40C00748});
    for (0x2A70..0x2A74) |a| try testing.expectEqual(@as(?u32, 0x1F), state.getY(@intCast(a)));
    try testing.expectEqual(@as(?u32, null), state.getY(0x2A74));
    try testing.expectEqual(@as(u32, 0x2A73), state.e[10]);
    try testing.expectEqual(@as(u32, 0x213), state.readA(1));
}

test "1142a817 b20ce19c ..: e12 + 1; 1c833543 00000140 .. loops on itself (1436, 1437, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[12] = 0x123;
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 0x124), state.e[12]);
    const w1c833543 = [_]u32{ 0x1C833543, 0x00000140, 0x18008000, 0xC0800000, 0x00004838, 0x30310000 };
    state.e[1] = 0x1010;
    state.e[8] = 0x1080;
    state.p[4] = 0;
    try executeBundle(testing.allocator, &state, &w1c833543);
    try testing.expectEqual(@as(u32, 0x100F), state.e[1]);
    try testing.expectEqual(@as(u32, 0x1081), state.e[8]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &w1c833543);
    try testing.expectEqual(@as(?i32, 0), state.pending_jmp_offset);
}

test "84a00013 23ac6102: R1 <- e13 + R3; 00000d40 001c0140 .. swaps e1 / e8 (1433, 1434, mk223)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[13] = 0x11F;
    state.r[3] = 0x30;
    try executeBundle(testing.allocator, &state, &.{ 0x84A00013, 0x23AC6102 });
    try testing.expectEqual(@as(u32, 0x14F), state.r[1]);
    const w00000d40 = [_]u32{ 0x00000D40, 0x001C0140, 0x28010018, 0x80800183, 0x40000231, 0x4F800018, 0x00707062 };
    state.e[1] = 0x1010;
    state.e[8] = 0x1080;
    state.setA(12, 0x2C0);
    try executeBundle(testing.allocator, &state, &w00000d40);
    try testing.expectEqual(@as(u32, 0x107F), state.e[1]);
    try testing.expectEqual(@as(u32, 0x1011), state.e[8]);
    try testing.expectEqual(@as(u32, 0x2C0), state.readA(8));
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &w00000d40);
    try testing.expectEqual(@as(?i32, 7), state.pending_jmp_offset);
}

test "0007f800 36400000 ..: R3 <- e1, A1 <- 0xFF (1468, mk280, mk281)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x77;
    state.e[2] = 0x66;
    state.r[3] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x0007F800, 0x36400000, 0x00000000, 0x60100003, 0x90200020, 0x06200008, 0x00000000 });
    try testing.expectEqual(@as(u32, 0x77), state.r[3]);
    try testing.expectEqual(@as(u32, 0xFF), state.readA(1));
}

test "kit readout: k << 28 | 01500017 copies R6 <- A_k (1477)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(5, 0x250);
    try executeBundle(testing.allocator, &state, &.{ 0x51500017, 0x40000000, 0x400000C0 });
    try testing.expectEqual(@as(u32, 0x250), state.r[6]);
}

test "c0a294b4 42000043 / 01764c02 00000118 .. / 4400040d read one stream bit into an inverted p (1480, mk313, mk314)" {
    for ([_]u8{ 0x00, 0xFF }) |byte| {
        const bit: u32 = byte & 1;
        var state = State{};
        defer state.deinit(testing.allocator);
        state.stream_on = true;
        try state.queueStream(testing.allocator, &.{byte});
        try executeBundle(testing.allocator, &state, &.{ 0xC0A294B4, 0x42000043 });
        try testing.expectEqual(@as(u8, @intCast(1 - bit)), state.p[4]);
        try testing.expectEqual(bit, state.s[5]);
        try executeBundle(testing.allocator, &state, &.{ 0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000 });
        try testing.expectEqual(@as(u8, @intCast(1 - bit)), state.p[1]);
        state.p[1] = @intCast(bit);
        try executeBundle(testing.allocator, &state, &.{0x4400040D});
        try testing.expectEqual(@as(u8, @intCast(1 - bit)), state.p[1]);
        try testing.expectEqual(@as(usize, 3), state.stream_bit);
    }
}

test "cea294d4 0a400759 reads no stream bit: A7 <- 0x14A6, s5 <- e2, p kept (1482, mk316)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.stream_on = true;
    try state.queueStream(testing.allocator, &.{0xFF});
    state.e[2] = 0x1020;
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0xCEA294D4, 0x0A400759 });
    try testing.expectEqual(@as(u32, 0x14A6), state.a[7]);
    try testing.expectEqual(@as(u32, 0x1020), state.s[5]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(usize, 0), state.stream_bit);
}

test "1c029538 00000002 .. / 0x443: p3 <- p8 & p10; the x00 jumps + 0x15A4 on p3 (1478, mk310, mk311)" {
    for (0..4) |m| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[8] = @intCast(m & 1);
        state.p[10] = @intCast(m >> 1);
        try executeBundle(testing.allocator, &state, &.{ 0x1C029538, 0x00000002, 0x8500C0C0, 0x60000009 });
        try testing.expectEqual(@as(u8, @intFromBool(m == 3)), state.p[3]);
        state.pending_jmp_offset = null;
        try executeBundle(testing.allocator, &state, &.{ 0, 0x56900000, 0, 0x60000003, 0x30000061, 0x00000010, 0 });
        try testing.expectEqual(if (m == 3) @as(?i32, 0x15A4) else null, state.pending_jmp_offset);
    }
}

test "0d5001c3 00240040 ..: e8 <- s3, A12 <- s3, p8 <- 1 (1476, mk309)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x323;
    state.e[8] = 0x2EBF;
    try executeBundle(testing.allocator, &state, &.{ 0x0D5001C3, 0x00240040, 0x18190000, 0, 0, 0x80008030 });
    try testing.expectEqual(@as(u32, 0x323), state.e[8]);
    try testing.expectEqual(@as(u32, 0x323), state.readA(12));
    try testing.expectEqual(@as(u8, 1), state.p[8]);
}

test "1400000f a0002000 / 00200017 50010003 ..: A10 <- 0, A6 <- 0 (1466, 1467, mk278)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(10, 0x2A0);
    state.setA(6, 0x880);
    try executeBundle(testing.allocator, &state, &.{ 0x1400000F, 0xA0002000 });
    try testing.expectEqual(@as(u32, 0), state.readA(10));
    try executeBundle(testing.allocator, &state, &.{ 0x00200017, 0x50010003, 0xA0000044 });
    try testing.expectEqual(@as(u32, 0), state.readA(6));
}

test "005001c3 00480008 ..: e1 <- Y[e1], p3 <- 1, jump + 0x12 on p3 (1469, mk284 - mk292)" {
    for ([_]u8{ 0, 1 }) |p3| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try state.putY(testing.allocator, 0x2EC4, 0x77);
        state.e[1] = 0x2EC4;
        state.p[3] = p3;
        try executeBundle(testing.allocator, &state, &.{ 0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010 });
        try testing.expectEqual(@as(u32, 0x77), state.e[1]);
        try testing.expectEqual(@as(u8, 1), state.p[3]);
        try testing.expectEqual(if (p3 != 0) @as(?i32, 0x12) else null, state.pending_jmp_offset);
    }
}

test "42e40227: e1 += 1, R11 <- e1 (1470, mk295)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 5;
    state.r[11] = 0x20;
    try executeBundle(testing.allocator, &state, &.{0x42E40227});
    try testing.expectEqual(@as(u32, 6), state.e[1]);
    try testing.expectEqual(@as(u32, 6), state.r[11]);
}

test "the mid / side pass turns (M, S) into (M + S, M - S) (1770 - 1772)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x10);
    state.r[3] = 0x400;
    state.r[12] = 0x800;
    state.setA(5, 0x70);
    try executeBundle(testing.allocator, &state, &.{ 0x04406014, 0xC2000518 });
    try executeBundle(testing.allocator, &state, &.{ 0x04418014, 0xC2000510 });
    try testing.expectEqual(@as(u32, 0x480), state.readA(3));
    try testing.expectEqual(@as(u32, 0x880), state.readA(2));
    try state.putX(testing.allocator, 0x480, 0x500);
    try state.putX(testing.allocator, 0x880, 0x700);
    try executeBundle(testing.allocator, &state, &.{ 0xC0000015, 0xA56D5100 });
    try executeBundle(testing.allocator, &state, &.{ 0x80800010, 0x61640000 });
    try testing.expectEqual(@as(u32, 0x500), state.s[2]);
    try testing.expectEqual(@as(u32, 0x700), state.s[4]);
    state.s[1] = 0xC00;
    try executeBundle(testing.allocator, &state, &.{ 0x9C000019, 0x10048141, 0x00C60000, 0x00018010 });
    try testing.expectEqual(@as(?u32, 0xC00), state.getX(0x480));
    try testing.expectEqual(@as(u32, 0xFFFE00), state.s[1]);
    try testing.expectEqual(@as(u32, 0x481), state.readA(3));
}

test "the noise-shaping gate: 00000001 1bbaa01b .. makes the band index, 005001d9 0002a038 .. sets p3 (1775, 1776)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 2;
    state.s[2] = 4;
    try executeBundle(testing.allocator, &state, &.{ 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143, 0x00000000, 0xC2000110, 0x21000000 });
    try testing.expectEqual(@as(u32, 8), state.e[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x005001D9, 0x0002A038, 0x330060A6, 0xDA000280 });
    try testing.expectEqual(@as(u8, 1), state.p[3]);
}

test "the noise-shaping filter: the 48-bit accumulator and its ring (1777, kit 607)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[1] = 0x538E22;
    state.s[2] = 0xF1A5FC;
    state.s[4] = 0x2F63C4;
    state.s[10] = 0xE36BFD;
    state.setA(1, 9);
    state.setA(6, 0x1447);
    state.r[7] = 10;
    state.r[10] = 10;
    state.e[12] = 1;
    const want = (@as(i64, 0x538E22) << 24 | 0xE36BFD) + 2 * @as(i64, sx24(0xF1A5FC)) * 0x2F63C4;
    var last = state;
    last.x_mem = .{};
    last.y_mem = .{};
    defer last.deinit(gpa);
    // c0000003 20006800 ..: the index 9 steps round to 0.
    try executeBundle(gpa, &state, &.{ 0xC0000003, 0x20006800, 0x01828284, 0x060508C1, 0x00006D26, 0x00141402 });
    try testing.expectEqual(@as(u32, @intCast((want >> 24) & M24)), state.s[1]);
    try testing.expectEqual(@as(u32, @intCast(want & M24)), state.s[10]);
    try testing.expectEqual(@as(u32, 0), state.readA(1));
    try testing.expectEqual(@as(u32, 0x1447), state.readA(2));
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    // 00000003 20006800 ..: the last product lands in s1:s2.
    try executeBundle(gpa, &last, &.{ 0x00000003, 0x20006800, 0x81820284, 0x000388C1, 0x00000100, 0x00001400 });
    try testing.expectEqual(@as(u32, @intCast(want & M24)), last.s[2]);
    try testing.expectEqual(@as(u32, 0xE36BFD), last.s[10]);
}

test "the noise-shaping scale: max, shift by s3 and the rounding flag (1777, kit 607)" {
    const gpa = testing.allocator;
    // 1028: s3 <- max(s3, s1).
    for ([_][3]u32{ .{ 0x538E22, 0x8FE2BA, 0x538E22 }, .{ 0x8FE2BB, 0xCC7BBB, 0xCC7BBB } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[1] = c[0];
        state.s[3] = c[1];
        try executeBundle(gpa, &state, &.{0x46819D45});
        try testing.expectEqual(c[2], state.s[3]);
    }
    // 1057: left by s3, right with the sign when it is negative.
    for ([_][3]u32{ .{ 0x0A5957, 3, 0x52CAB8 }, .{ 0x8FE2BB, 0xCC7BBB, 0xFFFFFF }, .{ 0x538E22, 0x8FE2BA, 0 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[1] = c[0];
        state.s[3] = c[1];
        state.e[7] = 1;
        try executeBundle(gpa, &state, &.{ 0x054098D5, 0xA20BB800 });
        try testing.expectEqual(c[2], state.s[1]);
        try testing.expectEqual(@as(u8, 0), state.p[1]);
    }
    // 00000f77 60027100 ..: p4 keeps the high half as it is when the low half is under a half.
    for ([_][2]u32{ .{ 0x020223, 1 }, .{ 0xF1A5FC, 0 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[2] = c[0];
        try executeBundle(gpa, &state, &.{ 0x00000F77, 0x60027100, 0xE0080060 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[4]);
    }
}

test "00600018 c0028013 .. and c0000003 20000001 .. run again while the old flag is set (1777, ck161)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[7] = 1;
        state.p[1] = p;
        state.p[4] = p;
        const want: ?i32 = if (p != 0) 0 else null;
        try executeBundle(gpa, &state, &.{ 0x00600018, 0xC0028013, 0x0000A65D, 0x00030080 });
        try testing.expectEqual(want, state.pending_jmp_offset);
        try testing.expectEqual(@as(u8, 0), state.p[1]);
        state.pending_jmp_offset = null;
        try executeBundle(gpa, &state, &.{ 0xC0000003, 0x20000001, 0xB00E8000, 0x83800007, 0x00004003, 0x001D0000 });
        try testing.expectEqual(want, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0xFFFF), state.e[7]);
    }
}

test "the transform keeps its middle sample: 10004019 a4641d00 .. and 08600019 081f0011 .. store s3 and s2 (1780, ck162)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[2] = 0x0001F2;
    state.s[3] = 0xFD2BF2;
    state.setA(14, 0x67F);
    state.setA(4, 0x87E);
    try executeBundle(gpa, &state, &.{ 0x10004019, 0xA4641D00, 0x03802000, 0x40020000 });
    try testing.expectEqual(@as(?u32, 0xFD2BF2), state.getX(0x67F));
    try testing.expectEqual(@as(u32, 0x87F), state.readA(4));
    try executeBundle(gpa, &state, &.{ 0x08600019, 0x081F0011, 0x00001A40, 0x64230000 });
    try testing.expectEqual(@as(?u32, 0x0001F2), state.getX(0x87F));
}

test "00280000 00000000 .. picks the window table by the channel's shape (1781)" {
    for ([_]u32{ 0, 1 }) |shape| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[6] = shape;
        state.p[7] = @intCast(1 - shape);
        try executeBundle(testing.allocator, &state, &.{ 0x00280000, 0x00000000, 0xD001C000, 0xC0000000, 0x0600A080, 0xC6000030, 0x00000000 });
        try testing.expectEqual(@as(u32, 0x500), state.r[6]);
        try testing.expectEqual(@as(u8, @intCast(shape)), state.p[7]);
    }
}

test "the escape: codebook 11 clears p1 at 6a000019 000a0215 .., the pair's stores and loop (1784 to 1786)" {
    const gpa = testing.allocator;
    for ([_]u32{ 10, 11 }) |book| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[10] = book;
        try executeBundle(gpa, &state, &.{ 0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005 });
        try testing.expectEqual(@as(u8, @intFromBool(book != 11)), state.p[1]);
    }
    var state = State{};
    defer state.deinit(gpa);
    state.e[11] = 0x2A70;
    state.s[2] = 0xC;
    try executeBundle(gpa, &state, &.{ 0x1C000016, 0x00F50000, 0xE9750002 });
    try testing.expectEqual(@as(?u32, 0xC), state.getY(0x2A70));
    state.e[15] = 0xFFF4;
    state.p[1] = 1;
    try executeBundle(gpa, &state, &.{ 0x00000016, 0x90000008, 0x61F9E017 });
    try testing.expectEqual(@as(u32, 0xFFFFF4), state.s[2]);
    try testing.expectEqual(@as(?i32, -25), state.pending_jmp_offset);
}

test "the escape: the prefix's length from the stream position, then that many bits (1787, 1788)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.appendSlice(gpa, &.{ 0xA5, 0x3C });
    state.stream_bit = 3;
    try executeBundle(gpa, &state, &.{0x43020445});
    try testing.expectEqual(@as(u32, 3), state.s[4]);
    state.s[2] = 5;
    try executeBundle(gpa, &state, &.{0x40091445});
    try testing.expectEqual(@as(u32, 0x5), state.s[2]);
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
    state.p[2] = 1;
    try executeBundle(gpa, &state, &.{ 0x4140002E, 0x0204E000 });
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
    state.p[2] = 0;
    try executeBundle(gpa, &state, &.{ 0x4140002E, 0x0204E000 });
    try testing.expectEqual(@as(usize, 9), state.stream_bit);
}

test "the fill element: p8 on a count of 15, then an 8-bit read (1782, 1783)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.appendSlice(gpa, &.{ 0x12, 0x34 });
    state.s[6] = 15;
    state.s[7] = 15;
    try executeBundle(gpa, &state, &.{0x60B5396D});
    try testing.expectEqual(@as(u8, 0), state.p[8]);
    try executeBundle(gpa, &state, &.{ 0x4000000E, 0x08748700 });
    try testing.expectEqual(@as(u32, 0x12), state.s[7]);
    state.p[8] = 1;
    try executeBundle(gpa, &state, &.{ 0x4000000E, 0x08748700 });
    try testing.expectEqual(@as(u32, 0), state.s[7]);
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
}

test "100031c1 4e54058a .. sets p9 (1774)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[4] = 0x12A6;
    try state.putY(testing.allocator, 0x12A6, 1);
    try executeBundle(testing.allocator, &state, &.{ 0x100031C1, 0x4E54058A, 0x00024280, 0x80000003, 0x00000081, 0x00001800, 0x00000000 });
    try testing.expectEqual(@as(u8, 1), state.p[9]);
}

test "00007ff9 00540005 .. stores the channels' common exponent at e6 (1769)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[6] = 0x13C9;
    state.s[1] = 0x13;
    try executeBundle(testing.allocator, &state, &.{ 0x00007FF9, 0x00540005, 0x05010001, 0x0C560000 });
    try testing.expectEqual(@as(?u32, 0x13), state.getY(0x13C9));
}

test "18c5daf7 c00e0000 .. / 00c5d899 02142000 .. / 1c000015 26c383a0: the pass test (1471 - 1473, mk294 - mk299)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(12, 0x2C0);
    state.r[11] = 5;
    state.r[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x18C5DAF7, 0xC00E0000, 0x8360040A });
    try testing.expectEqual(@as(u32, 0x2ED7), state.e[4]);
    try testing.expectEqual(@as(u32, 5), state.s[6]);
    try testing.expectEqual(@as(u32, 5), state.readA(12));
    for ([_][2]u32{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 1 }, .{ 0x2C0, 1 } }) |c| {
        state.setA(12, c[0]);
        state.e[1] = 3;
        state.s[6] = 7;
        try executeBundle(testing.allocator, &state, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 });
        try testing.expectEqual(@as(?u32, 7), state.getY(0x2ED7));
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[4]);
        try testing.expectEqual(@as(u32, 3), state.s[6]);
        try testing.expectEqual(@as(u32, 0x2EC4), state.e[1]);
    }
    state.r[6] = 0x3006; // 1773
    state.e[1] = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 });
    try testing.expectEqual(@as(u8, 0), state.p[4]);
    for ([_][2]u8{ .{ 1, 0 }, .{ 0, 1 } }) |c| {
        state.p[4] = c[0];
        state.p[3] = 1 - c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x1C000015, 0x26C383A0 });
        try testing.expectEqual(c[1], state.p[3]);
        try testing.expectEqual(@as(?u32, 3), state.getY(0x2EC4));
    }
}

test "0d0999cb: p3 <- p3 & p8 (1465, mk276)" {
    for ([_][3]u8{ .{ 1, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 1, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[3] = c[0];
        state.p[8] = c[1];
        try executeBundle(testing.allocator, &state, &.{0x0D0999CB});
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(c[1], state.p[8]);
    }
}

test "618000eb / 6040d9eb: jump when p8 is clear (1474, 1475, mk305 - mk308)" {
    for ([_]u8{ 0, 1 }) |p8| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[8] = p8;
        try executeBundle(testing.allocator, &state, &.{0x618000EB});
        try testing.expectEqual(if (p8 == 0) @as(?i32, 7) else null, state.pending_jmp_offset);
        state.pending_jmp_offset = null;
        try executeBundle(testing.allocator, &state, &.{0x6040D9EB});
        try testing.expectEqual(if (p8 == 0) @as(?i32, 0x6CF) else null, state.pending_jmp_offset);
    }
}

test "9c05d895 660003c0: e1 <- 0x2EC4, p3 <- !p8 (1464, mk272 - mk293)" {
    for ([_][3]u8{ .{ 1, 1, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 1 }, .{ 0, 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[3] = c[0];
        state.p[8] = c[1];
        state.p[4] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x9C05D895, 0x660003C0 });
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(@as(u32, 0x2EC4), state.e[1]);
    }
}

test "300000f6 17065380 ..: s6 <- e8 - R6, s7 <- s7 >> s6 (1462, 1746, mk271)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 9;
    state.r[6] = 0xFFE4;
    state.s[7] = 0x723;
    state.s[6] = 0x623;
    try executeBundle(testing.allocator, &state, &.{ 0x300000F6, 0x17065380, 0x6E002034 });
    try testing.expectEqual(@as(u32, 0x25), state.s[6]);
    try testing.expectEqual(@as(u32, 0), state.s[7]);
}

test "00c00019 66041006 .. / 00e00018 08428004 ..: X[A12] <- s6, A12 <- A8; s7 <- X[A12] (1460, 1461, mk269, mk270)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putX(testing.allocator, 0x480, 0x1111);
    try state.putX(testing.allocator, 0x481, 0x2222);
    state.s[6] = 0x55;
    state.e[3] = 0x1F;
    state.r[6] = 0xFFE4;
    state.setA(12, 0x480);
    state.setA(8, 0x481);
    state.e[1] = 0x2A71;
    try executeBundle(testing.allocator, &state, &.{ 0x00C00019, 0x66041006, 0x02D80000, 0x06543000 });
    try testing.expectEqual(@as(?u32, 0x55), state.getX(0x480));
    try testing.expectEqual(@as(u32, 3), state.s[6]);
    try testing.expectEqual(@as(u32, 0x481), state.readA(12));
    try executeBundle(testing.allocator, &state, &.{ 0x00E00018, 0x08428004, 0x0002AC00, 0x02040000 });
    try testing.expectEqual(@as(u32, 0x2222), state.s[7]);
    try testing.expectEqual(@as(u32, 0x2A72), state.e[1]);
    try testing.expectEqual(@as(u32, 0x482), state.readA(8));
}

test "1d0330e3 00000018 ..: s6 <- s7 >> s6 rounded, e3 <- Y[e1], a jump to itself on p4 (1457, 1746)" {
    const w1d0330e3 = [_]u32{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010 };
    for ([_][3]u32{
        .{ 0x2929DC, 3, 0x05253C }, .{ 0x2929DC, 5, 0x01494F },   .{ 0xF9A680, 1, 0xFCD340 },
        .{ 0xF9A680, 3, 0xFF34D0 }, .{ 0xF9A680, 0xB, 0xFFFF35 }, .{ 0x005175, 1, 0x0028BB },
        .{ 0x005175, 0xA, 0x14 },   .{ 0x000123, 0xA, 0 },        .{ 0x005175, 0, 0x5175 },
        .{ 0x005175, 0x623, 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try state.putY(testing.allocator, 0x1010, 0x6601);
        state.e[1] = 0x1010;
        state.e[5] = 0x1050;
        state.s[7] = c[0];
        state.s[6] = c[1];
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(c[2], state.s[6]);
        try testing.expectEqual(@as(u32, 0x6601), state.e[3]);
        try testing.expectEqual(@as(u32, 0x104F), state.e[5]);
        try testing.expectEqual(@as(u8, 1), state.p[4]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(@as(?i32, 0), state.pending_jmp_offset);
        state.pending_jmp_offset = null;
        state.e[5] = 0;
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(@as(u32, 0xFFFF), state.e[5]);
        try testing.expectEqual(@as(u8, 0), state.p[4]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "1c007ff6 10870606 ..: s6 <- -s6, A12 <- A8, e8 <- 0x3FF (1456, mk258)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[6] = 0x1F;
    state.setA(8, 0x480);
    try executeBundle(testing.allocator, &state, &.{ 0x1C007FF6, 0x10870606, 0x4C000140 });
    try testing.expectEqual(@as(u32, 0xFFFFE1), state.s[6]);
    try testing.expectEqual(@as(u32, 0x480), state.readA(12));
    try testing.expectEqual(@as(u32, 0x3FF), state.e[8]);
}

test "10c00137 9006a800 ..: e5 <- e8 - 1, e8 <- 9, s6 <- e3 + R6 (1455, mk256, mk257)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 0x2800;
    state.e[3] = 0x1030;
    state.r[6] = 0x46;
    state.setA(8, 0x280);
    try executeBundle(testing.allocator, &state, &.{ 0x10C00137, 0x9006A800, 0x8C080839 });
    try testing.expectEqual(@as(u32, 0x27FF), state.e[5]);
    try testing.expectEqual(@as(u32, 9), state.e[8]);
    try testing.expectEqual(@as(u32, 0x281), state.readA(8));
    try testing.expectEqual(@as(u32, 0x1076), state.s[6]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
}

test "00000122 00000108 ..: e1 + 1, R6 <- s6 + 3, s7 <- X[A12] (1454, mk251 - mk255)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x2A70;
    state.s[6] = 0x1F;
    state.setA(12, 0x2C0);
    try state.putX(testing.allocator, 0x2C0, 0x2208);
    try executeBundle(testing.allocator, &state, &.{ 0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C });
    try testing.expectEqual(@as(u32, 0x2A71), state.e[1]);
    try testing.expectEqual(@as(u32, 0x22), state.r[6]);
    try testing.expectEqual(@as(u32, 0x2208), state.s[7]);
}

test "00200014 b2e40f02: e7 + 1, R2 <- e7 + 1 (1430, 1444, mk220, mk231)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[7] = 3;
    state.s[1] = 0x64;
    try executeBundle(testing.allocator, &state, &.{ 0x00200014, 0xB2E40F02 });
    try testing.expectEqual(@as(u32, 4), state.e[7]);
    try testing.expectEqual(@as(u32, 4), state.r[2]);
    try testing.expectEqual(@as(u32, 0), state.s[1]);
}

test "a run of words: a signed minimum over Y[e2 ..] (1449, mk237 - mk239)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (0..10) |i| try state.putY(testing.allocator, @intCast(0x2A70 + i), @intCast((0x10000 - (i + 1)) & 0xFFFF));
    state.e[2] = 0x2A70;
    state.e[9] = 5;
    const w0000000300340108 = [_]u32{ 0x00000003, 0x00340108, 0x78008000, 0x14800000, 0x00004834, 0x30310000 };
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &w0000000300340108));
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &w0000000300340108);
    try testing.expectEqual(@as(u32, 0x2A78), state.e[8]);
    try testing.expectEqual(@as(u32, 0xFFFFF8), state.s[6]);
    try testing.expectEqual(@as(u32, 0xFFFFF8), state.s[7]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[3]);
    try testing.expectEqual(@as(u32, 0x2A70), state.e[1]);
    try testing.expectEqual(@as(u8, 0), state.p[4]);
    try testing.expectEqual(@as(?i32, 0x16), state.pending_jmp_offset);
}

test "a run of words: the 14012808 fall-through (1424 - 1428, mk215, mk216)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[3] = 5;
    state.setA(1, 0x300);
    state.e[3] = 0x2000;
    state.e[7] = 0x20;
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 });
    try testing.expectEqual(@as(u32, 6), state.r[3]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    state.p[5] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 0x300), state.readA(5));
    try testing.expectEqual(@as(u8, 0), state.p[5]); // 1523: e14 0 -> 0xFFFF, not > 0
    try executeBundle(testing.allocator, &state, &.{0x40C00748});
    state.r[2] = 0x20;
    try executeBundle(testing.allocator, &state, &.{ 0x000001C0, 0xCCF00318, 0x00008243, 0x20000001, 0x02000060, 0x00200008, 0x00000000 });
    try testing.expectEqual(@as(u32, 0x2020), state.e[3]);
    try testing.expectEqual(@as(u32, 0x2020), state.r[1]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
    try testing.expectEqual(@as(?i32, -0xCC4), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    state.r[11] = 0xB0;
    state.e[7] = 4;
    try executeBundle(testing.allocator, &state, &.{0x42ED60E7});
    try testing.expectEqual(@as(u32, 0xB4), state.r[11]);
}

test "a2000010 be07636d: p1 <- (new e11 > 0) (1429, mk217)" {
    for ([_][2]u32{ .{ 2, 1 }, .{ 1, 0 }, .{ 0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[11] = c[0];
        state.p[1] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0xA2000010, 0xBE07636D });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[1]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "840c3592 a0128510: A1 + 1, e10 <- e12; 02c02012 a0000003: A6 <- 0 (1422, 1423, 1435, mk215, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x210);
    state.setA(6, 0x260);
    state.e[10] = 0x10A0;
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x840C3592, 0xA0128510 });
    try executeBundle(testing.allocator, &state, &.{ 0x02C02012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x211), state.readA(1));
    try testing.expectEqual(@as(u32, 0x10C0), state.e[10]);
    try testing.expectEqual(@as(u32, 0), state.readA(6));
}

test "026003f7 4283ca00 ..: s3 <- 0x1F, A1 + 1, e10 <- e12 (1421, 1435, mk214, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x1023;
    state.setA(1, 0x210);
    state.e[10] = 0x10A0;
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 });
    try testing.expectEqual(@as(u32, 0x1F), state.s[3]);
    try testing.expectEqual(@as(u32, 0x211), state.readA(1));
    try testing.expectEqual(@as(u32, 0x10C0), state.e[10]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "4c2e2107: s3 <- e8 - R1 (1418, mk203)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 0x64;
    state.r[1] = 1;
    try executeBundle(testing.allocator, &state, &.{0x4C2E2107});
    try testing.expectEqual(@as(u32, 0x63), state.s[3]);
}

test "9c05d935 24000506: p2 <- 1, e13 <- 0x2EC9 (1419, mk203)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x9C05D935, 0x24000506 });
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    try testing.expectEqual(@as(u32, 0x2EC9), state.e[13]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "b0a07fd3 20001200: e9 <- 0x3FE, A1 <- A12 (1417, 1518)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[9] = 0x2ED3;
    state.setA(1, 0x500);
    state.setA(12, 0x160);
    try executeBundle(testing.allocator, &state, &.{ 0xB0A07FD3, 0x20001200 });
    try testing.expectEqual(@as(u32, 0x3FE), state.e[9]);
    try testing.expectEqual(@as(u32, 0x160), state.readA(1));
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "70848017 43000140 ..: R2 <- -e10, A9 <- R2 + A7, jump back on p2 (1416, mk200)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[2] = 0x1234;
    state.e[10] = 0x10A0;
    state.setA(7, 0x270);
    try executeBundle(testing.allocator, &state, &.{ 0x70848017, 0x43000140, 0x41FB4644 });
    try testing.expectEqual(@as(u32, 0xEF60), state.r[2]);
    try testing.expectEqual(@as(u32, 0x14A4), state.readA(9));
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x70848017, 0x43000140, 0x41FB4644 });
    try testing.expectEqual(@as(u32, 0xF1D0), state.readA(9));
    try testing.expectEqual(@as(?i32, -0x13), state.pending_jmp_offset);
}

test "078001c3 00000050 ..: R2 <- s1, e10 <- s1, A3 <- A1, p2 (1415, mk198)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.setA(1, 0x210);
    state.e[12] = 2;
    try executeBundle(testing.allocator, &state, &.{ 0x078001C3, 0x00000050, 0x01464000, 0x56100001, 0x00004006, 0x80302410 });
    try testing.expectEqual(@as(u32, 0x123), state.r[2]);
    try testing.expectEqual(@as(u32, 0x123), state.e[10]);
    try testing.expectEqual(@as(u32, 0x210), state.readA(3));
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "9c000016 00850003 .. stores Y:[e5] <- s7, e8 <- s15 (1413, mk196)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[5] = 0x2ECC;
    state.e[8] = 0x2EC9;
    state.s[7] = 0x723;
    state.s[15] = 0xF23;
    try executeBundle(testing.allocator, &state, &.{ 0x9C000016, 0x00850003, 0xFEB50007 });
    try testing.expectEqual(@as(?u32, 0x723), state.getY(0x2ECC));
    try testing.expectEqual(@as(u32, 0xF23), state.e[8]);
    try testing.expectEqual(@as(u32, 0x2ECC), state.e[5]);
}

test "4c054e17 c037281e ..'s p4 is the decremented e9 > 0 (1407, mk196)" {
    for ([_][2]u32{ .{ 0x3FE, 1 }, .{ 1, 0 }, .{ 0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[9] = c[0];
        state.p[4] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x4C054E17, 0xC037281E, 0x81699200 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[4]);
    }
}

test "0c054e17 18069200 ..: A6 <- A12, e3 <- 0x2A70, e4 - 1, p9 (1408, mk187)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(12, 0x2C0);
    state.setA(6, 0x260);
    state.e[3] = 0x1030;
    state.e[4] = 0x1040;
    try executeBundle(testing.allocator, &state, &.{ 0x0C054E17, 0x18069200, 0x80540300 });
    try testing.expectEqual(@as(u32, 0x2C0), state.readA(6));
    try testing.expectEqual(@as(u32, 0x2A70), state.e[3]);
    try testing.expectEqual(@as(u32, 0x103F), state.e[4]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "0000f800 01800018 ..: s7 <- 0x1F, e3 <- Y:[e3], jumps to q + 0x60 on p4 (1409, mk189, kit 596)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x2EC7;
    try state.putY(testing.allocator, 0x2EC7, 0x4321);
    state.r[3] = 0x3003;
    state.e[5] = 0x2ECC;
    try executeBundle(testing.allocator, &state, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C });
    try testing.expectEqual(@as(u32, 0x1F), state.s[7]);
    try testing.expectEqual(@as(u32, 0x4321), state.e[3]);
    try testing.expectEqual(@as(u32, 0x3003), state.r[3]);
    try testing.expectEqual(@as(u32, 0x2ECC), state.e[5]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C });
    try testing.expectEqual(@as(?i32, 0x60), state.pending_jmp_offset);
}

test "0000000f a0205828 clears R11 and e5 (1410, mk188)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[11] = 0x300B;
    state.e[5] = 0x1050;
    state.r[3] = 0x1030;
    try executeBundle(testing.allocator, &state, &.{ 0x0000000F, 0xA0205828 });
    try testing.expectEqual(@as(u32, 0), state.r[11]);
    try testing.expectEqual(@as(u32, 0), state.e[5]);
    try testing.expectEqual(@as(u32, 0x1030), state.r[3]);
}

test "4c054e17 c037281e ..: A6 <- R3, e2 <- 0x2A70, e9 - 1, p4 (1407, mk186)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[3] = 0x3003;
    state.e[9] = 0x1090;
    try executeBundle(testing.allocator, &state, &.{ 0x4C054E17, 0xC037281E, 0x81699200 });
    try testing.expectEqual(@as(u32, 0x3003), state.readA(6));
    try testing.expectEqual(@as(u32, 0x2A70), state.e[2]);
    try testing.expectEqual(@as(u32, 0x108F), state.e[9]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "a run of words: the loop runs E + p9-at-0xA16 steps (1411, mk192, mk193)" {
    const a16 = [_]u32{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 };
    const w190281e3 = [_]u32{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 };
    const a22 = [_]u32{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 };
    const a28 = [_]u32{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 };
    const cases = [_]struct { p9: u8, e: u32, e3: u32, a6: u32 }{
        .{ .p9 = 0, .e = 0x20, .e3 = 0x2A92, .a6 = 0x4A1 },
        .{ .p9 = 1, .e = 0x20, .e3 = 0x2A93, .a6 = 0x4A2 },
        .{ .p9 = 1, .e = 5, .e3 = 0x2A78, .a6 = 0x487 },
        .{ .p9 = 1, .e = 1, .e3 = 0x2A74, .a6 = 0x483 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (0..0x40) |i| try state.putY(testing.allocator, 0x2A70 + @as(u32, @intCast(i)), 0x1100 + @as(u32, @intCast(i)));
        state.e[3] = 0x2A70;
        state.e[4] = c.e;
        state.setA(6, 0x480);
        state.p[9] = c.p9;
        for ([_][]const u32{ &a16, &w190281e3, &a22, &a28 }) |b| try executeBundle(testing.allocator, &state, b);
        try testing.expectEqual(c.e3, state.e[3]);
        try testing.expectEqual(c.a6, state.readA(6));
        try testing.expectEqual(c.e3 - 0x1971, state.s[6]);
        try testing.expectEqual(@as(u8, 0), state.p[9]);
    }
    var dead = State{};
    defer dead.deinit(testing.allocator);
    dead.e[3] = 0x2A70;
    dead.e[4] = 0x20;
    dead.p[9] = 1;
    for ([_][]const u32{ &a16, &w190281e3, &a22 }) |b| try executeBundle(testing.allocator, &dead, b);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &dead, &.{0x40000005}));
}

test "ptst 549a096d is p5 <- s1 != s3 (549a096d, 1412, 1420, mk194, mk211)" {
    const cases = [_][3]u32{
        .{ 0x64, 0x323, 1 }, .{ 0, 0x323, 1 },       .{ 0xFFFFFB, 0x323, 1 }, // kit 194, s3 its seed
        .{ 0x64, 0x64, 0 },  .{ 0x64, 0x63, 1 },     .{ 0x64, 0x65, 1 },
        .{ 0x64, 0x100, 1 }, .{ 0x64, 0xFFFF9C, 1 }, .{ 0xFFFF9C, 0x64, 1 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.s[3] = c[1];
        try executeBundle(testing.allocator, &state, &.{0x549A096D});
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[5]);
    }
}

test "1e000019 500d0603 .. steps A6, 86000019 00061214 .. loads e4 <- R3 + 0x13C8 (1405, 1406)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(6, 0x260);
    state.e[3] = 0x1030;
    state.e[4] = 0x1040;
    try executeBundle(testing.allocator, &state, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 });
    try testing.expectEqual(@as(u32, 0x261), state.readA(6));
    try testing.expectEqual(@as(u32, 0x1040), state.e[4]);
    state.r[3] = 0x3003;
    try executeBundle(testing.allocator, &state, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 });
    try testing.expectEqual(@as(u32, 0x43CB), state.e[4]);
    state.r[3] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 });
    try testing.expectEqual(@as(u32, 0x13C8), state.e[4]);
    try testing.expectEqual(@as(u32, 0x1030), state.e[3]);
    try testing.expectEqual(@as(u32, 0x261), state.readA(6));
}

test "00000016 54640000 4002e740 sets p1 and moves no other p (1388, mk161)" {
    for ([_]u8{ 0, 1 }) |p| {
        for ([_]u32{ 0x13CE, 0, 0x8000 }) |e6| {
            var state = State{};
            defer state.deinit(testing.allocator);
            for (1..16) |k| state.p[k] = p;
            state.e[6] = e6;
            state.r[7] = 0x3007;
            try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
            var want: [16]u8 = @splat(p);
            want[0] = 1;
            want[1] = 1;
            try testing.expectEqual(want, state.p);
            try testing.expectEqual(@as(u32, 0), state.e[6]);
        }
    }
}

test "00000019 c5d80000 jumps back 0xE8A and 80000019 60004200 sets e1 <- e4 - 1, clears p6 (facts 1119, 1124, 1492)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 });
    try testing.expectEqual(@as(?i32, -0xE8A), state.pending_jmp_offset);
    var b = State{};
    defer b.deinit(testing.allocator);
    for (1..16) |k| b.p[k] = 1;
    b.e[1] = 0x1010;
    b.e[4] = 0x1040;
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0x103F), b.e[1]);
    b.e[4] = 0;
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0xFFFF), b.e[1]);
    for (1..16) |k| try testing.expectEqual(@as(u8, if (k == 6) 0 else 1), b.p[k]);
}

test "A16 loads from Y:[e1] (fact 1118)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x700, 0x0ABC);
    state.e[1] = 0x700;
    try executeBundle(testing.allocator, &state, &.{0x8018202B});
    try testing.expectEqual(@as(u32, 0x0ABC), state.a[16]);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0x8018204B}));
}

test "9c05d7f5 sets p8 to NOT p12 (fact 1116)" {
    for ([_][3]u8{ .{ 0, 0, 1 }, .{ 0, 1, 1 }, .{ 1, 0, 0 }, .{ 1, 1, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[12] = c[0];
        state.p[8] = c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x9C05D7F5, 0x300003E0 });
        try testing.expectEqual(c[2], state.p[8]);
        try testing.expectEqual(@as(u32, 0x2EBF), state.e[1]);
    }
}

test "236c8672 adds R4 to e3 and clears p3 (fact 1115)" {
    for ([_][3]u32{ .{ 0x10AD, 0, 0x10AD }, .{ 0xFFFF, 1, 0 }, .{ 0x7FFF, 1, 0x8000 }, .{ 1, 0xFFFF, 0 }, .{ 0, 0, 0 }, .{ 0x8000, 0, 0x8000 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = c[0];
        state.r[4] = c[1];
        state.setA(8, 0x280);
        state.p[3] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x236C8672, 0x26180100 });
        try testing.expectEqual(c[2], state.e[3]);
        try testing.expectEqual(@as(u8, 0), state.p[3]);
    }
}

test "80025416 jumps +32 on p3 alone and writes e3 <- 0x12A0 (facts 1114, 1491)" {
    for ([_]struct { mask: u16, taken: bool }{
        .{ .mask = 1 << 3, .taken = true },
        .{ .mask = 0b1110, .taken = true },
        .{ .mask = 1 << 1, .taken = false },
        .{ .mask = 1 << 2, .taken = false },
        .{ .mask = (1 << 5) | (1 << 9), .taken = false },
        .{ .mask = (1 << 14) | (1 << 15), .taken = false },
        .{ .mask = 0, .taken = false },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| state.p[k] = @intCast((c.mask >> @intCast(k)) & 1);
        state.pc = 0xC51;
        try executeBundle(testing.allocator, &state, &.{ 0x80025416, 0x01180019, 0x80004000 });
        try testing.expectEqual(if (c.taken) @as(?i32, 32) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x12A0), state.e[3]);
    }
}

test "00200018 40030030 counts e5 down into p3 and clears s1 (fact 1113)" {
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.s[1] = 0x77;
        try executeBundle(testing.allocator, &state, &.{ 0x00200018, 0x40030030, 0x00028055, 0x00000000 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0), state.s[1]);
    }
}

test "00200018 1a428000 walks e9 to e3 + R3 (fact 1111)" {
    for ([_][3]u32{ .{ 0x1030, 0x3003, 0x4033 }, .{ 0x2000, 0x3003, 0x5003 }, .{ 0x1030, 0, 0x1030 }, .{ 0x1500, 0x42, 0x1542 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = c[0];
        state.r[3] = c[1];
        state.e[9] = 0x1541;
        try executeBundle(testing.allocator, &state, &.{ 0x00200018, 0x1A428000, 0x0002A700, 0x06001800 });
        try testing.expectEqual(c[2], state.e[9]);
    }
}

test "40008003 jumps back on p7 and walks e9 to e2 + R6 (facts 1110, 1111)" {
    for ([_]u8{ 0, 1 }) |p7| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.pc = 0x155F;
        state.p[7] = p7;
        state.e[2] = 0x2000;
        state.r[6] = 0x3006;
        state.a[6] = 0x260;
        state.s[2] = 0x223;
        try executeBundle(testing.allocator, &state, &.{ 0x40008003, 0x1FD8A348, 0x180C0424, 0x10000006, 0x00000000, 0x0195C008 });
        try testing.expectEqual(if (p7 == 1) @as(?i32, -10) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x5006), state.e[9]);
        try testing.expectEqual(@as(u32, 0x261), state.a[6]);
        try testing.expectEqual(@as(u32, 0), state.s[2]);
    }
}

test "80000003 40000191 sets e2 to R3 + 1 whatever e2 and R4 held (fact 1112)" {
    for ([_][2]u32{ .{ 0, 1 }, .{ 4, 5 }, .{ 0x100, 0x101 }, .{ 0x42, 0x43 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = c[0];
        state.r[4] = 0x1234;
        state.e[2] = 0x3F;
        state.e[5] = 2;
        try executeBundle(testing.allocator, &state, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 });
        try testing.expectEqual(c[1], state.e[2]);
    }
}

test "80000003 40000191 counts e5 down and sets p7 to the new e5 > 0 (fact 1110)" {
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.p[7] = @intCast(1 - c[2]);
        try executeBundle(testing.allocator, &state, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[7]);
    }
}

test "00000002 00002098 sets e3 to R1 and clears s4 (fact 1106)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    state.r[1] = 0x3001;
    state.s[4] = 0x423;
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x00002098, 0x00000868, 0x18100000, 0x00000280, 0x00401800 });
    try testing.expectEqual(@as(u32, 0x3001), state.e[3]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
}

test "00000396 copies e5 into s2, flips s3 bit 0 and jumps on p1 (facts 1065, 1084)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00000396, 0x93100008, 0x6609E012 };
    state.e[5] = 0x1050;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1050), state.s[2]);
    try testing.expectEqual(@as(u32, 0x322), state.s[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.s[3] = 0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 1), state.s[3]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x27), state.pending_jmp_offset);
}

test "8c000017 7802a021 loads s1 through A3 and counts e5 into p2 (fact 1067)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.a[3] = 0x777;
        try state.putX(testing.allocator, 0x777, 0xFDA9);
        try executeBundle(testing.allocator, &state, &.{ 0x8C000017, 0x7802A021, 0xC0054540 });
        try testing.expectEqual(@as(u32, 0xFDA9), state.s[1]);
        try testing.expectEqual(@as(u32, 0x778), state.a[3]);
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[2]);
    }
}

test "x18 80a00018 clears s5 and copies e6 and A5 (fact 1066)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    state.e[6] = 0x1060;
    state.a[5] = 0x250;
    try executeBundle(testing.allocator, &state, &.{ 0x80A00018, 0x01430001, 0x00028000, 0x0C528000 });
    try testing.expectEqual(@as(u32, 0), state.s[5]);
    try testing.expectEqual(@as(u32, 0x1060), state.e[5]);
    try testing.expectEqual(@as(u32, 0x250), state.a[3]);
}

test "an x16 loads s8 through A13 (fact 1073)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[13] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x01000016, 0x01005000, 0x01FFFCD8 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[8]);
}

test "a bcc lands q - 3 on p2: head bit 30 adds 1 (facts 1069, 1078)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x478081D0, 0x000101FF });
    try testing.expectEqual(@as(?i32, -3), state.pending_jmp_offset);
}

test "1d0330e3 00000018 .. on p4 runs the next two bundles e5 + 1 times (1459, kit 268)" {
    const inc1: u32 = 0x40000007 | 1 << 22 | 14 << 17 | 1 << 13;
    const inc2: u32 = 0x40000007 | 2 << 22 | 14 << 17 | 2 << 13;
    const inc3: u32 = 0x40000007 | 3 << 22 | 14 << 17 | 3 << 13;
    const prog = [_]u32{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010, inc1, inc2, inc3 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0, 0);
    state.p[4] = 1;
    state.e[5] = 2;
    _ = try runFrom(testing.allocator, &state, &prog, 0, 200);
    try testing.expectEqual(@as(u32, 3), state.r[1]);
    try testing.expectEqual(@as(u32, 3), state.r[2]);
    try testing.expectEqual(@as(u32, 1), state.r[3]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[5]);
}

test "the headroom scan keeps the peak, and 449a416d tells which pass scans (facts 1799 - 1801)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[1] = 0xFFFD00;
    state.e[5] = 2;
    try executeBundle(gpa, &state, &.{ 0x078081D5, 0xC40AA800 });
    try testing.expectEqual(@as(u32, 0x300), state.s[1]);
    try testing.expectEqual(@as(u32, 1), state.e[5]);
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    state.s[5] = 0x200;
    state.setA(3, 0x100);
    try state.putX(gpa, 0x100, 0x123);
    try executeBundle(gpa, &state, &.{ 0x8E82AD57, 0x7802A021, 0xC2054540 });
    try testing.expectEqual(@as(u32, 0x300), state.s[5]);
    try testing.expectEqual(@as(u32, 0x123), state.s[1]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
    try executeBundle(gpa, &state, &.{0xC682AD45});
    try testing.expectEqual(@as(u32, 0x300), state.s[5]);
    state.s[8] = 1;
    for ([_]u32{ 0, 1 }) |s3| {
        state.s[3] = s3;
        try executeBundle(gpa, &state, &.{0x449A416D});
        try testing.expectEqual(@as(u8, @intCast(1 - s3)), state.p[1]);
    }
}

test "the scan's peak is a signed maximum (fact 1800, kit 613)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0x100, 0x200, 0x200 }, .{ 0x200, 0x100, 0x200 }, .{ 0xFFFF00, 0x80, 0x80 }, .{ 0x100, 0xFFFF00, 0x100 }, .{ 0x800000, 0x100, 0x100 }, .{ 0xABCDEF, 0x0F0F0F, 0x0F0F0F } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[1] = c[0];
        state.s[5] = c[1];
        try executeBundle(gpa, &state, &.{0xC682AD45});
        try testing.expectEqual(c[2], state.s[5]);
    }
}

test "14b20970 84004000 sets p2 when no scaling is due (fact 1801)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 1, 0 }, .{ 2, 1 }, .{ 3, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[5] = 2;
        state.s[1] = c[0];
        try executeBundle(gpa, &state, &.{ 0x14B20970, 0x84004000 });
        try testing.expectEqual((2 -% c[0]) & M24, state.s[4]);
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
    }
}

/// Kit 601's frame for the words of the pass scaled by 4.
fn scaledPassFrame(gpa: std.mem.Allocator, state: *State) !void {
    const s = [_]u32{ 0, 0x538E22, 0xF1A5FC, 0x8FE2BA, 0x2E2F78, 0xCC7BBA, 0x6A94FC, 0x08D032, 0xA71C40, 0x4548B2, 0xE36BFD, 0x81BF39, 0x1FE579 };
    for (s, 0..) |v, i| state.s[i] = v;
    for ([_][3]u32{ .{ 4, 0x6C0, 0x32D9E8 }, .{ 7, 0x4C0, 0xC3F5CE }, .{ 8, 0x77F, 0x3E4532 }, .{ 10, 0x480, 0x3609B2 }, .{ 11, 0x680, 0xA515D3 } }) |a| {
        state.setA(a[0], a[1]);
        try state.putX(gpa, a[1], a[2]);
    }
}

test "2c000017 9802a034 .. to 98154899 40000002 .., a pass scaled by 4 (fact 1802, kit 601)" {
    const gpa = testing.allocator;
    const Out = struct { s: u8, v: u32 };
    const Case = struct { w: []const u32, out: []const Out };
    for ([_]Case{
        .{ .w = &.{ 0x00000002, 0x00002000, 0x00081368, 0x00000004, 0x000E2B38, 0x00004200 }, .out = &.{ .{ .s = 9, .v = 0xD271E6 }, .{ .s = 6, .v = 0x563370 }, .{ .s = 7, .v = 0xC3F5CE } } },
        .{ .w = &.{ 0x00000082, 0x40002000, 0x000C196B, 0x00000006, 0x9E4C0580, 0x0000064A }, .out = &.{ .{ .s = 10, .v = 0xF0E1E0 }, .{ .s = 12, .v = 0x32D047 }, .{ .s = 11, .v = 0x22A4D4 } } },
        .{ .w = &.{ 0x08200018, 0x80005790, 0x00501229, 0xC4742C39 }, .out = &.{ .{ .s = 7, .v = 0x138639 }, .{ .s = 9, .v = 0x3E0B8A }, .{ .s = 1, .v = 0x3E4532 } } },
        .{ .w = &.{ 0x2C000017, 0x9802A034, 0xC0056D40 }, .out = &.{.{ .s = 11, .v = 0x32D9E8 }} },
        .{ .w = &.{ 0x80000003, 0x2000F002, 0x0156122B, 0x00000008, 0x00002830, 0x00040C02 }, .out = &.{ .{ .s = 9, .v = 0x991654 }, .{ .s = 6, .v = 0x3609B2 } } },
        .{ .w = &.{ 0x98154899, 0x40000002, 0x20D40001, 0xC0050000 }, .out = &.{.{ .s = 10, .v = 0x2BF76C }} },
        .{ .w = &.{ 0xD8954899, 0x5F9C0001, 0x80CE0001, 0xC0038001 }, .out = &.{.{ .s = 10, .v = 0x095313 }} },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        try scaledPassFrame(gpa, &state);
        try executeBundle(gpa, &state, c.w);
        for (c.out) |o| try testing.expectEqual(o.v, state.s[o.s]);
    }
}

test "80000018 a1040001 .., 14000017 01842205 .. and a0000004 00000582 .. set a scaled pass up (facts 1802, 1803)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.r[1] = 0x200;
    state.r[4] = 2;
    state.setA(2, 2);
    state.setA(5, 0x880);
    try executeBundle(gpa, &state, &.{ 0x80000018, 0xA1040001, 0x00000165, 0x40512280 });
    try testing.expectEqual(@as(u32, 2), state.r[5]);
    try testing.expectEqual(@as(u32, 0x882), state.readA(11));
    try executeBundle(gpa, &state, &.{ 0x14000017, 0x01842205, 0xC0200000 });
    try testing.expectEqual(@as(u32, 0xA82), state.readA(6));
    try testing.expectEqual(@as(u32, 0xA80), state.readA(10));
    state.setA(8, 0x1504);
    try state.putX(gpa, 0x1504, 0x1234);
    try executeBundle(gpa, &state, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00180003, 0x00102820, 0x09404000 });
    try testing.expectEqual(@as(u32, 0x1234), state.s[4]);
    try testing.expectEqual(@as(u32, 2), state.e[5]);
    try testing.expectEqual(state.readA(3), state.r[3]);
}

test "88a73804 00c80508 .. jumps to the overlap-add on p1 (fact 1805)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[1] = p;
        try executeBundle(gpa, &state, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 });
        try testing.expectEqual(@as(?i32, if (p == 1) 0x32 else null), state.pending_jmp_offset);
    }
}

test "the overlap-add's load words, as kit 609 read them (fact 1806)" {
    const gpa = testing.allocator;
    const Case = struct { w: []const u32, s1: u32, s2: u32, r1: u32, r2: u32, a: u5, av: u32 };
    for ([_]Case{
        .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04481A00 }, .s1 = 0x7E3, .s2 = 0x123400, .r1 = 0x1110, .r2 = 0x1122, .a = 3, .av = 0x117 },
        .{ .w = &.{ 0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04881A00 }, .s1 = 0x7E3, .s2 = 0x123400, .r1 = 0x1121, .r2 = 0x1122, .a = 3, .av = 0x117 },
        .{ .w = &.{ 0x00000003, 0x1FF80281, 0xB0080400, 0x08080004, 0x00001808, 0x04744040 }, .s1 = 0x123400, .s2 = 0x210D, .r1 = 0x1110, .r2 = 0x1122, .a = 4, .av = 0x121 },
        .{ .w = &.{ 0x00400016, 0x04043001, 0x40201000 }, .s1 = 0x91, .s2 = 0x123400, .r1 = 0x1111, .r2 = 0x1122, .a = 2, .av = 0x111 },
        .{ .w = &.{ 0x80000003, 0x1FF80280, 0xB0040400, 0x08100002, 0x00001808, 0x04B44040 }, .s1 = 0x123400, .s2 = 0xBC5, .r1 = 0x1111, .r2 = 0x1121, .a = 2, .av = 0x111 },
        .{ .w = &.{ 0x80400016, 0x02043000, 0x40201000 }, .s1 = 0x91, .s2 = 0x123400, .r1 = 0x1111, .r2 = 0x1122, .a = 1, .av = 0x109 },
        .{ .w = &.{ 0xC0000003, 0x1FF80280, 0xB0460400, 0x08080003, 0x00001808, 0x04744040 }, .s1 = 0x123400, .s2 = 0x7E3, .r1 = 0x1110, .r2 = 0x1122, .a = 3, .av = 0x117 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[1] = 0x91;
        state.s[2] = 0x111;
        state.r[1] = 0x1111;
        state.r[2] = 0x1122;
        for ([_][2]u32{ .{ 1, 0x108 }, .{ 2, 0x110 }, .{ 3, 0x118 }, .{ 4, 0x120 } }) |a| state.setA(a[0], a[1]);
        for ([_][2]u32{ .{ 0x110, 0xBC5 }, .{ 0x118, 0x7E3 }, .{ 0x120, 0x210D } }) |x| try state.putX(gpa, x[0], x[1]);
        state.e[1] = 0x820;
        try state.putY(gpa, 0x820, 0x1234);
        try executeBundle(gpa, &state, c.w);
        try testing.expectEqual(c.s1, state.s[1]);
        try testing.expectEqual(c.s2, state.s[2]);
        try testing.expectEqual(c.r1, state.r[1]);
        try testing.expectEqual(c.r2, state.r[2]);
        try testing.expectEqual(c.av, state.readA(c.a));
    }
}

test "the overlap-add's loops count in e3 (fact 1810)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0x1A00, 1 }, .{ 2, 1 }, .{ 1, 0 } }) |c| {
        for ([_][]const u32{ &.{ 0x100C4252, 0xA2721D12 }, &.{ 0x840C2252, 0xA2709D10 }, &.{ 0x04AC2252, 0xA2711D11 } }) |w| {
            var state = State{};
            defer state.deinit(gpa);
            state.e[3] = c[0];
            state.p[1] = @intCast(1 - c[1]);
            try executeBundle(gpa, &state, w);
            try testing.expectEqual(c[0] - 1, state.e[3]);
            try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[1]);
        }
    }
    for ([_][]const u32{ &.{ 0x040091D5, 0xA0098800 }, &.{ 0x048091D5, 0xA0098800 }, &.{ 0x040091C3, 0x00000000, 0x01400000, 0x80800C03, 0x03FE0001, 0x00100100 } }) |w| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[1] = 0x14E8;
        state.e[3] = 0x1A00;
        try executeBundle(gpa, &state, w);
        try testing.expectEqual(@as(u32, 0x14E7), state.e[3]);
    }
}

test "00000019 b1000220 .. sets p1 to A2 > 1 (fact 1807)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0, 0, 0 }, .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0x8000, 0, 0 }, .{ 0, 2, 1 }, .{ 0x3002, 5, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[2] = c[0];
        state.setA(2, c[1]);
        try executeBundle(gpa, &state, &.{ 0x00000019, 0xB1000220, 0x00002000, 0x21A10001 });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "00000002 3e540000 .. stores the last sample and leaves for 40229086 (fact 1808)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[1] = 0x123456;
    state.setA(1, 0x87F);
    try executeBundle(gpa, &state, &.{ 0x00000002, 0x3E540000, 0x08000000, 0x00000000, 0x00020000, 0x00000600 });
    try testing.expectEqual(@as(?u32, 0x123456), state.getX(0x87F));
    try testing.expectEqual(@as(?i32, -0x6B), state.pending_jmp_offset);
}

test "00000002 00002310 .. takes the scaled passes off the block's shift (fact 1804)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[2] = 0xF;
    state.r[7] = 0xFFFE;
    try executeBundle(gpa, &state, &.{ 0x00000002, 0x00002310, 0x00000248, 0x10000000, 0x000A2B18, 0x01C04A00 });
    try testing.expectEqual(@as(u32, 0xD), state.e[2]);
}

test "c923016d sets p2 to s4 <= 0, signed 16 (facts 1074, 1107)" {
    for ([_][2]u32{ .{ 0, 1 }, .{ 0x8000, 1 }, .{ 0xFFFF, 1 }, .{ 1, 0 }, .{ 0x423, 0 }, .{ 0x7FFF, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[4] = c[0];
        state.s[6] = 0x623;
        state.p[2] = @intCast(1 - c[1]);
        try executeBundle(testing.allocator, &state, &.{0xC923016D});
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
        try testing.expectEqual(@as(u8, 0), state.p[1]);
    }
}

test "04000019 00044400 .. and 00000016 01000040 .. leave for the short windows' header when R2 is 0 (facts 1811, 1812)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0, 1 }, .{ 1, 0 }, .{ 0x1122, 0 }, .{ 0x3002, 0 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[2] = c[0];
        state.p[2] = @intCast(1 - c[1]);
        try executeBundle(gpa, &state, &.{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
        try executeBundle(gpa, &state, &.{ 0x00000016, 0x01000040, 0x20008A1C });
        try testing.expectEqual(@as(?i32, if (c[1] == 1) 0x45 else null), state.pending_jmp_offset);
    }
}

test "the short-window header: max_sfb, the window count, the grouping test (facts 1813 to 1815)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0xE5, 8, 0 }, .{ 0x35, 1, 1 }, .{ 0xF0, 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.stream_on = true;
        try state.stream.appendSlice(gpa, &.{ @intCast(c[0]), 0 });
        try executeBundle(gpa, &state, &.{ 0x18952416, 0x03304501, 0x60002000 });
        try testing.expectEqual(c[0] >> 4, state.s[3]);
        try testing.expectEqual(@as(usize, 4), state.stream_bit);
        state.e[2] = 0x12A5;
        try state.putY(gpa, 0x12A5, c[1]);
        try executeBundle(gpa, &state, &.{ 0x0C224850, 0x44160000 });
        try testing.expectEqual(c[1], state.e[4]);
        try testing.expectEqual(c[1], state.readA(1));
        state.r[3] = 1;
        try executeBundle(gpa, &state, &.{ 0x1F6009D7, 0x00050400, 0x46000006 });
        try testing.expectEqual(c[0] >> 4, state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "the grouping loop: windows left, the jump over a new group's store (facts 1816, 1817)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 } }) |c| {
        for ([_]u8{ 0, 1 }) |p| {
            var state = State{};
            defer state.deinit(gpa);
            state.e[4] = c[0];
            state.p[1] = p;
            try executeBundle(gpa, &state, &.{ 0x00000817, 0x30004008, 0x4001C400 });
            try testing.expectEqual(c[1], state.e[4]);
            try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
            try testing.expectEqual(@as(?i32, if (p == 0) 7 else null), state.pending_jmp_offset);
        }
    }
    var state = State{};
    defer state.deinit(gpa);
    state.e[2] = 0x14D4;
    state.s[4] = 3;
    try executeBundle(gpa, &state, &.{ 0x00040450, 0x40174000 });
    try testing.expectEqual(@as(u32, 0x14D5), state.e[2]);
    try testing.expectEqual(@as(u32, 3), state.getY(0x14D4).?);
}

test "00018410 00020000 reads a flag a pass and repeats on p4 (fact 1818)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.append(gpa, 0xA0);
    for ([_]u8{ 1, 1, 0 }, [_]u32{ 1, 0, 1 }) |p, bit| {
        state.p[4] = p;
        state.pending_jmp_offset = null;
        try executeBundle(gpa, &state, &.{ 0x00018410, 0x00020000 });
        try testing.expectEqual(bit, state.s[3]);
        try testing.expectEqual(@as(?i32, if (p == 1) 0 else null), state.pending_jmp_offset);
    }
}

test "the short-window band edges, 00823a96 01050105 .. to 00000019 0002a370 .. (facts 1819 to 1822)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 1, 0 }, .{ 2, 1 }, .{ 0, 0 }, .{ 0x0D, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[7] = c[0];
        try executeBundle(gpa, &state, &.{ 0x00000018, 0x00040180, 0xD8F00774, 0x9C000000 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[11]);
        state.e[14] = 0x10E0;
        try executeBundle(gpa, &state, &.{ 0x00800016, 0x00B70158, 0x81FFEF00 });
        try testing.expectEqual(@as(u32, 0x10E1), state.s[4]);
        try testing.expectEqual(@as(?i32, if (c[1] == 1) -9 else null), state.pending_jmp_offset);
    }
    var state = State{};
    defer state.deinit(gpa);
    try executeBundle(gpa, &state, &.{ 0x00823A96, 0x01050105, 0x80000100 });
    try testing.expectEqual(@as(u32, 0x11D4), state.e[10]);
    for ([_][4]u32{ .{ 0x00000019, 0x0002A370, 0x42000082, 0xD4000900 }, .{ 0x00000019, 0x0002A370, 0x22000082, 0xD4000900 } }) |w| {
        state.r[1] = 3;
        state.s[1] = 8;
        state.s[4] = 5;
        state.e[14] = 0;
        state.r[2] = 0;
        try executeBundle(gpa, &state, &w);
        try testing.expectEqual(@as(u32, 0x11D7), state.e[14]);
        try testing.expectEqual(@as(u32, 40), state.r[2]);
    }
}

test "20000019 49e803a9 .. leaves for the short windows' band edges on p5 (fact 1823)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[5] = p;
        state.e[2] = 0x7F;
        state.r[4] = 0x7F;
        state.r[8] = 0xE;
        try executeBundle(gpa, &state, &.{ 0x20000019, 0x49E803A9, 0x00000000, 0xE4000001 });
        try testing.expectEqual(@as(u32, 0), state.e[2]);
        try testing.expectEqual(@as(u32, 0xE), state.r[8]);
        try testing.expectEqual(@as(?i32, if (p == 1) 0x1908 - 0x68E else null), state.pending_jmp_offset);
    }
}

test "the group lengths, 50a6a004 0002a503 .. to 50860004 1fc8052b .. (facts 1824 to 1826)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.r[10] = 2;
    try executeBundle(gpa, &state, &.{ 0x50A6A004, 0x0002A503, 0x000000C2, 0x00500000, 0x00000000, 0x41000000 });
    try testing.expectEqual(@as(u32, 0x14D6), state.e[6]);
    state.r[10] = 2;
    try executeBundle(gpa, &state, &.{ 0x50860004, 0x1FC8052B, 0x10000000, 0, 0, 0x01000000 });
    try testing.expectEqual(@as(u32, 0x10C2), state.e[6]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    for ([_][3]u32{ .{ 8, 3, 5 }, .{ 0x1060, 0x3008, 0xFFE058 } }) |c| {
        state.e[6] = c[0];
        state.r[8] = c[1];
        state.setA(2, 0x220);
        try executeBundle(gpa, &state, &.{ 0x21510017, 0x171000C0, 0x40000110 });
        try testing.expectEqual(c[2], state.s[1]);
        try testing.expectEqual(@as(u32, 0x220), state.r[8]);
    }
}

test "3e240c74 loads s8 from Y:[e3] << 8 and sets e6 to e3 + 1 (facts 1107, 1809)" {
    for ([_][2]u32{ .{ 0x1234, 0x123400 }, .{ 0x4321, 0x432100 }, .{ 0x7FFF, 0x7FFF00 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1E12;
        state.s[8] = 0x823;
        try state.putY(testing.allocator, 0x1E12, c[0]);
        try executeBundle(testing.allocator, &state, &.{ 0x3E240C74, 0xDB320D2C });
        try testing.expectEqual(c[1], state.s[8]);
        try testing.expectEqual(@as(u32, 0x1E13), state.e[6]);
        try testing.expectEqual(@as(u32, 0x1E12), state.e[3]);
    }
}

test "the A <- Y:[e] form loads A<head[19:15]> through e<head[8:5]> (fact 1108)" {
    for ([_]struct { w: u32, a: u5, e: u4 }{
        .{ .w = 0x8014A0EB, .a = 9, .e = 7 },
        .{ .w = 0x8013A18B, .a = 7, .e = 12 },
        .{ .w = 0x8016212B, .a = 12, .e = 9 },
        .{ .w = 0x8010A04B, .a = 1, .e = 2 },
        .{ .w = 0x8010A0CB, .a = 1, .e = 6 },
        .{ .w = 0x8017202B, .a = 14, .e = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| {
            state.e[k] = @intCast(0x800 + k);
            try state.putY(testing.allocator, @intCast(0x800 + k), @intCast(0xA000 + k));
        }
        state.a[3] = 0xBEEF;
        try executeBundle(testing.allocator, &state, &.{c.w});
        try testing.expectEqual(@as(u32, 0xA000) + c.e, state.a[c.a]);
        if (c.a != 3) try testing.expectEqual(@as(u32, 0xBEEF), state.a[3]);
    }
}

test "the A <- Y:[e] form loads A9 through e13 and refuses A18+ (facts 1108, 1118, 1134, 1481)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x10D0, 0xE20D);
    state.e[13] = 0x10D0;
    try executeBundle(testing.allocator, &state, &.{0x8014A1AB});
    try testing.expectEqual(@as(u32, 0xE20D), state.a[9]);
    state.e[1] = 0x10D0;
    try executeBundle(testing.allocator, &state, &.{0x8018A02B});
    try testing.expectEqual(@as(u32, 0xE20D), state.a[17]);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0x8019202B}));
}

test "A11 loads from Y:[e1] in the 1090 form (fact 1107)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x801;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8015A02B});
    try testing.expectEqual(@as(u32, 0x4321), state.a[11]);
}

test "9ca00012 changes no register (fact 1077)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[6] = 0x260;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &.{ 0x9CA00012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x260), state.a[6]);
    try testing.expectEqual(@as(u32, 0x323), state.s[3]);
}

test "an x16 loads s3 through A1 like 1073's s8 through A13 (facts 1073, 1076)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[1] = 0x777;
    state.s[8] = 0x823;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[3]);
    try testing.expectEqual(@as(u32, 0x823), state.s[8]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(?i32, -2), state.pending_jmp_offset); // 1767
}

test "x18 1e200018 accumulates on s12, adds s7 + s10 and loads s1 through A8 (facts 1075, 1752)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[7] = 0x823;
    state.s[10] = 0x923;
    state.s[12] = 0xC23;
    state.a[8] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x1E200018, 0x80005AA0, 0x00500E2B, 0xC0742C39 });
    try testing.expectEqual(@as(u32, 0xC23), state.s[7]);
    try testing.expectEqual(@as(u32, 0x1146), state.s[10]);
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[1]);
}

test "9c406012 adds R3 into A7 and 0680000e halves s2 (facts 1081, 1082)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[6] = 0x260;
    state.a[7] = 0x270;
    state.r[3] = 0x3003;
    state.s[2] = 0x223;
    state.s[4] = 0x423;
    try executeBundle(testing.allocator, &state, &.{ 0x9C406012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x3273), state.a[7]);
    try testing.expectEqual(@as(u32, 0x260), state.a[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x0680000E, 0x20156200 });
    try testing.expectEqual(@as(u32, 0x111), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
}

test "A8 loads from Y:[e3] (fact 1088)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    try state.putY(testing.allocator, 0x1030, 0xE203);
    try executeBundle(testing.allocator, &state, &.{0x8014206B});
    try testing.expectEqual(@as(u32, 0xE203), state.a[8]);
    try testing.expectEqual(@as(u32, 0x1030), state.e[3]);
}

test "A5 loads from Y:[e1] in the 1090 form (fact 1102)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x801;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8012A02B});
    try testing.expectEqual(@as(u32, 0x4321), state.a[5]);
    try testing.expectEqual(@as(u32, 0), state.a[15]);
}

test "A2 loads from Y:[e1] in the 1090 form (fact 1105)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x800;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8011202B});
    try testing.expectEqual(@as(u32, 0x1234), state.a[2]);
    try testing.expectEqual(@as(u32, 0), state.a[5]);
}

test "00000010 a0064240 decrements e2 and sets p1 to the new e2 > 0 (facts 1101, 1104)" {
    for ([_]struct { e2: u32, p1: u8, e2_new: u32, p1_new: u8 }{
        .{ .e2 = 7, .p1 = 1, .e2_new = 6, .p1_new = 1 },
        .{ .e2 = 7, .p1 = 0, .e2_new = 6, .p1_new = 1 },
        .{ .e2 = 1, .p1 = 1, .e2_new = 0, .p1_new = 0 },
        .{ .e2 = 0, .p1 = 0, .e2_new = 0xFFFF, .p1_new = 0 },
        .{ .e2 = 0x88, .p1 = 0, .e2_new = 0x87, .p1_new = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[2] = c.e2;
        state.p[1] = c.p1;
        state.e[3] = 0x55;
        try executeBundle(testing.allocator, &state, &.{ 0x00000010, 0xA0064240 });
        try testing.expectEqual(c.e2_new, state.e[2]);
        try testing.expectEqual(c.p1_new, state.p[1]);
        try testing.expectEqual(@as(u32, 0x55), state.e[3]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "A15 loads from Y:[e1] in 1088's form (fact 1090)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x14EF;
    state.e[3] = 0x1030;
    try state.putY(testing.allocator, 0x14EF, 0x0008);
    try executeBundle(testing.allocator, &state, &.{0x8017A02B});
    try testing.expectEqual(@as(u32, 0x0008), state.a[15]);
    try testing.expectEqual(@as(u32, 0), state.a[8]);
}

fn sramFilled(st: *State, gpa: std.mem.Allocator, fill: u8) !*Sram {
    const sr = try gpa.create(Sram);
    sr.* = .{};
    @memset(&sr.bytes, fill);
    sr.written.setRangeValue(.{ .start = 0, .end = memmap.sram_bytes }, true);
    st.sram = sr;
    return sr;
}

test "a store writes its cell's bytes: 24 bits of a 4-byte cell, byte 3 kept; 16 of a 2-byte cell (1191a, 1191b)" {
    const gpa = testing.allocator;
    // Mode 0 plus a 2-byte Y line over X's first cells, to read the bytes back as the host did.
    var t = memmap.presetTable(0).?;
    t[13] = memmap.encode(.{ .space = .y, .lo = 0x8000, .hi = 0x807F, .base = 0x10000 });
    var st: State = .{ .map = t };
    defer st.deinit(gpa);
    const sr = try sramFilled(&st, gpa, 0xAA);
    try st.putX(gpa, 0, 0x7FFF);
    try testing.expectEqualSlices(u8, &.{ 0xFF, 0x7F, 0x00, 0xAA }, sr.bytes[0x10000..0x10004]);
    try testing.expectEqual(@as(?u32, 0x7FFF), st.getY(0x8000));
    try testing.expectEqual(@as(?u32, 0xAA00), st.getY(0x8001));
    try st.putX(gpa, 1, 0xFFFFFE);
    try testing.expectEqualSlices(u8, &.{ 0xFE, 0xFF, 0xFF, 0xAA }, sr.bytes[0x10004..0x10008]);
    // Mode 0's 4-byte Y window.
    try st.putY(gpa, 0x2E80, 0x7FFF);
    try st.putY(gpa, 0x2E81, 0xFFFFFE);
    try testing.expectEqualSlices(u8, &.{ 0xFF, 0x7F, 0x00, 0xAA, 0xFE, 0xFF, 0xFF, 0xAA }, sr.bytes[0x1DD00..0x1DD08]);
    // A 2-byte Y cell: its 2 bytes, neighbours untouched.
    try st.putY(gpa, 0x101, 0xFFFFFE);
    try testing.expectEqualSlices(u8, &.{ 0xAA, 0xAA, 0xFE, 0xFF, 0xAA, 0xAA }, sr.bytes[0x18200..0x18206]);
}

test "lines over the same SRAM bytes see each other's stores (1186, 1191)" {
    const gpa = testing.allocator;
    var t: memmap.Table = @splat(0);
    t[2] = memmap.encode(.{ .space = .x, .lo = 0, .hi = 0x7F, .base = 0x10000 });
    t[10] = memmap.encode(.{ .space = .y, .lo = 0, .hi = 0xFF, .base = 0x10000 });
    var st: State = .{ .map = t };
    defer st.deinit(gpa);
    try st.putX(gpa, 0, 0x123456);
    try testing.expectEqual(@as(?u32, 0x3456), st.getY(0));
    try testing.expectEqual(@as(?u32, 0x0012), st.getY(1));
    try st.putY(gpa, 1, 0xBEEF);
    // X:0 reads bytes 0..2: the Y store replaced byte 2 (and byte 3, which X never reads).
    try testing.expectEqual(@as(?u32, 0xEF3456), st.getX(0));
    try st.putY(gpa, 2, 0x7788);
    try testing.expectEqual(@as(?u32, 0x7788), st.getX(1).? & 0xFFFF);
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

test "an X line with 2-byte cells keeps the low 16 bits, read zero-extended (1192b)" {
    const gpa = testing.allocator;
    var t = memmap.presetTable(0).?;
    t[2] = 0xC4006E00; // X 0..0x1BFF, 2 bytes a cell at 0x10000
    var st: State = .{ .map = t };
    defer st.deinit(gpa);
    try st.putX(gpa, 0, 0x123456);
    try st.putX(gpa, 1, 0xFFFFFE);
    try testing.expectEqual(@as(?u32, 0x3456), st.getX(0));
    try testing.expectEqual(@as(?u32, 0xFFFE), st.getX(1));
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

test "every deadline armer yields; a cancelled x18 halts plainly (1196)" {
    const gpa = testing.allocator;
    const halt = (try asm_mod.assembleOne("x17.halt")).slice()[0..3].*;
    for ([_]struct { armer: []const u32, yields: bool }{
        .{ .armer = &.{ 0x00000017, 0x31008000, 0x00000000 }, .yields = true }, // bare continuing x17
        .{ .armer = &.{ 0x00000018, 0x00000004, 0x0004AC00, 0x00040000 }, .yields = true }, // x18 w2[18]
        .{ .armer = &.{ 0x00000018, 0x00000004, 0x0006AC00, 0x00040000 }, .yields = false }, // cancelled
        .{ .armer = &.{0xA0000026}, .yields = true }, // lde.arm
        .{ .armer = &.{ 0x00000003, 0x0000A000, 0x454A1116, 0x00000002, 0x00040000, 0x00000100 }, .yields = true }, // x03 w2[30]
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

test "x03.acp's A0 base right after a head immediate refuses (1206)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const lde = try asm_mod.assembleOne("lde e6, #0x120");
    const acp = try asm_mod.assembleOne("x03.acp A5, A0, e6, #0");
    const acp_y = try asm_mod.assembleOne("x03.acp A5, A0, e6, #1");
    try executeBundle(testing.allocator, &state, lde.slice());
    try executeBundle(testing.allocator, &state, acp_y.slice());
    try executeBundle(testing.allocator, &state, lde.slice());
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, acp.slice()));
    try executeBundle(testing.allocator, &state, (try asm_mod.assembleOne("alu s0, s0, s0, #0")).slice());
    try executeBundle(testing.allocator, &state, acp.slice());
}

test "an s0 store right after rimm or after an x02 store refuses (1205)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[2] = 0x300;
    state.s[5] = 0x7ABCDE;
    const stx0: u32 = 0x4030000A | 2 << 11;
    const rimm = try asm_mod.assembleOne("rimm R5, #0x1234");
    try executeBundle(testing.allocator, &state, rimm.slice());
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{stx0}));
    const pks5 = try asm_mod.assembleOne("x02.vs s0, A2, A2, A0, A2, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #5, #0, #0, R0");
    const pks0 = try asm_mod.assembleOne("x02.vs s0, A2, A2, A0, A2, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, #0, R0");
    try executeBundle(testing.allocator, &state, pks5.slice());
    try testing.expectEqual(@as(?u32, 0x7ABCDE), state.readX(0x300));
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, pks0.slice()));
    try executeBundle(testing.allocator, &state, (try asm_mod.assembleOne("alu s0, s0, s0, #0")).slice());
    try executeBundle(testing.allocator, &state, pks0.slice());
}

test "x18.macf takes an external low with a zeroed hi register as modelled (1214)" {
    const m = try asm_mod.assembleOne("x18.macf s3, #5, s1, s2, s15, s5, s13");
    var st = State{};
    defer st.deinit(testing.allocator);
    st.s[5] = 0x800000;
    try executeBundle(testing.allocator, &st, m.slice());
    try testing.expectEqual(@as(u32, 0), st.s[3]);
    try testing.expectEqual(@as(u32, 0x800000), st.s[13]);
}

test "alu sub saturates on signed overflow, add wraps (1209)" {
    const cases = [_]struct { w: u32, a: u32, b: u32, want: u32 }{
        .{ .w = 0x7400e205, .a = 0x800000, .b = 1, .want = 0x800000 },
        .{ .w = 0x7400e205, .a = 0xC7868C, .b = 0x7FFFFF, .want = 0x800000 },
        .{ .w = 0x7400e205, .a = 0, .b = 0x800000, .want = 0x7FFFFF },
        .{ .w = 0x7400e205, .a = 0x7FFFFF, .b = 0xFFFFFF, .want = 0x7FFFFF },
        .{ .w = 0x7400e205, .a = 5, .b = 7, .want = 0xFFFFFE },
        .{ .w = 0x7400e1c5, .a = 0x7FFFFF, .b = 1, .want = 0x800000 },
        .{ .w = 0x7400e1c5, .a = 0x800000, .b = 0xFFFFFF, .want = 0x7FFFFF },
        .{ .w = 0x7480e205, .a = 0xC7868C, .b = 0x800001, .want = 0x7FFFFF },
        .{ .w = 0x7680e205, .a = 0xC7868C, .b = 0x800001, .want = 0x800000 },
    };
    for (cases) |c| {
        var st = State{};
        defer st.deinit(testing.allocator);
        // a = s<[14:11]>, b = s<[29:26]>
        st.s[(c.w >> 11) & 0xF] = c.a;
        st.s[(c.w >> 26) & 0xF] = c.b;
        try executeBundle(testing.allocator, &st, &.{c.w});
        try testing.expectEqual(c.want, st.s[(c.w >> 15) & 0xF]);
    }
}

test "x16.mul's -1 x -1 saturates to 0x7FFFFF (1210)" {
    for ([_][]const u8{ "x16.mul s3, s1, s2, #5", "x16.mul s3, s1, s2, #1" }) |src| {
        const m = try asm_mod.assembleOne(src);
        var st = State{};
        defer st.deinit(testing.allocator);
        st.s[1] = 0x800000;
        st.s[2] = 0x800000;
        try executeBundle(testing.allocator, &st, m.slice());
        try testing.expectEqual(@as(u32, 0x7FFFFF), st.s[3]);
    }
}

test "on_sat reports the bundle whose alu sub saturated (1209)" {
    const Ctx = struct {
        var hits: [4]usize = undefined;
        var n: usize = 0;
        fn f(_: *anyopaque, pc: usize, _: []const u32) void {
            hits[n] = pc;
            n += 1;
        }
    };
    Ctx.n = 0;
    var st = State{};
    defer st.deinit(testing.allocator);
    var dummy: u8 = 0;
    st.on_sat = .{ .ctx = &dummy, .f = Ctx.f };
    st.s[12] = 0x800000;
    st.s[13] = 1;
    // 0x800000 - 1 saturates at q 0 and again at q 1 (a s12, b s13 -> s1).
    const prog = [_]u32{ 0x7400e205, 0x7400e205, 0x00000017, 0x31308000, 0xA0000000 };
    _ = try runFrom(testing.allocator, &st, &prog, 0, 8);
    try testing.expectEqual(@as(usize, 2), Ctx.n);
    try testing.expectEqual(@as(usize, 0), Ctx.hits[0]);
}

test "x18.macf refuses s0 as its hi or lo input (1213)" {
    for ([_][]const u8{ "x18.macf s3, #5, s1, s2, s0, s0, s13", "x18.macf s3, #5, s1, s2, s0, s6, s13", "x18.macf s3, #5, s1, s2, s4, s0, s13" }) |src| {
        const m = try asm_mod.assembleOne(src);
        var st = State{};
        defer st.deinit(testing.allocator);
        st.s[1] = 3;
        st.s[2] = 0x100;
        try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &st, m.slice()));
    }
}

test "00000003 00000000 .. sets p7, 9c029c95 30004219 ORs p3 into p8, 882151c1 00000541 .. writes p3 <- p7 & p8 (1485-1487)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120 });
    try testing.expectEqual(@as(u8, 1), state.p[7]);
    for ([_][4]u8{ .{ 0, 0, 0, 0 }, .{ 1, 0, 0, 0 }, .{ 0, 1, 0, 1 }, .{ 1, 1, 0, 1 }, .{ 1, 0, 1, 1 } }) |c| {
        // p7, p8, p3 in; p3 out after 9c029c95 30004219 then 882151c1 00000541 ...
        state.p[7] = c[0];
        state.p[8] = c[1];
        state.p[3] = c[2];
        try executeBundle(testing.allocator, &state, &.{ 0x9C029C95, 0x30004219 });
        try executeBundle(testing.allocator, &state, &.{ 0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0 });
        try testing.expectEqual(c[3] & c[0], state.p[3]);
    }
}

test "18000019 00045000 .. writes p8 <- R12 != 0 (1488)" {
    for ([_][3]u32{ .{ 0, 1, 0 }, .{ 1, 0, 1 }, .{ 0x8000, 0, 1 }, .{ 0xFFFF, 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[12] = c[0];
        state.p[8] = @intCast(c[1]);
        try executeBundle(testing.allocator, &state, &.{ 0x18000019, 0x00045000, 0x00000008, 0x27A00000 });
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[8]);
    }
}

test "080268af a0088128 writes e5 <- e1 + 1 and 88004804 00000581 .. steps e5 down (1489, 1490)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x1010;
    state.e[5] = 0x1050;
    try executeBundle(testing.allocator, &state, &.{ 0x080268AF, 0xA0088128 });
    try testing.expectEqual(@as(u32, 0x1011), state.e[5]);
    try executeBundle(testing.allocator, &state, &.{ 0x88004804, 0x00000581, 0x0000C000, 0xCAE00000, 0x00004002, 0x03000000 });
    try testing.expectEqual(@as(u32, 0x1010), state.e[5]);
}

test "0bcd20b2 23b80068 sets p1 (1493)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x0BCD20B2, 0x23B80068 });
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "10808017 20000000 .. adds R8 into A1 or jumps - 0x207 on p9, 00000017 96330060 .. adds R4 or jumps - 0x21B on !p4 (1494-1497)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x210);
    state.r[8] = 0x3008;
    state.e[3] = 0x1030;
    state.r[4] = 0x3004;
    try executeBundle(testing.allocator, &state, &.{ 0x10808017, 0x20000000, 0x417E4611 });
    try testing.expectEqual(@as(u32, 0x3218), state.readA(1));
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x96330060, 0x41794408 });
    try testing.expectEqual(@as(u32, 0x4034), state.e[3]);
    try testing.expectEqual(@as(u32, 0x4034), state.s[3]);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x10808017, 0x20000000, 0x417E4611 });
    try testing.expectEqual(@as(?i32, -0x207), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x3218), state.readA(1));
    state.pending_jmp_offset = null;
    state.p[4] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x96330060, 0x41794408 });
    try testing.expectEqual(@as(?i32, -0x21B), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x4034), state.e[3]);
}

test "609e1017 00000d32 .. writes e4 and R1 <- R12 + 0x13C2, 16 bits, off p6 (1498)" {
    for ([_][2]u32{ .{ 0, 0x13C2 }, .{ 0x100, 0x14C2 }, .{ 0x7FFF, 0x93C1 }, .{ 0xFFFF, 0x13C1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[12] = c[0];
        try executeBundle(testing.allocator, &state, &.{ 0x609E1017, 0x00000D32, 0x6001E004 });
        try testing.expectEqual(c[1], state.e[4]);
        try testing.expectEqual(c[1], state.r[1]);
    }
}

test "00000003 07880000 .. loads Y:[e4] into s7, R4, A4 and jumps + 0x1E2 on p6; 609e1017 00000d32 .. jumps + 7 on p6 (1499, 1500)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.y_mem.put(testing.allocator, 0x900, 0x8000);
    state.e[4] = 0x900;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 });
    try testing.expectEqual(@as(u32, 0xFF8000), state.s[7]);
    try testing.expectEqual(@as(u32, 0x8000), state.r[4]);
    try testing.expectEqual(@as(u32, 0x8000), state.readA(4));
    try testing.expectEqual(@as(u8, 1), state.p[8]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 });
    try testing.expectEqual(@as(?i32, 0x1E2), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    try executeBundle(testing.allocator, &state, &.{ 0x609E1017, 0x00000D32, 0x6001E004 });
    try testing.expectEqual(@as(?i32, 7), state.pending_jmp_offset);
}

test "1ca00018 0013e306 .. moves s5 to s3, clears s5 and steps A12 (1501)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    state.s[3] = 0x323;
    state.setA(12, 0x2C0);
    try executeBundle(testing.allocator, &state, &.{ 0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B });
    try testing.expectEqual(@as(u32, 0x523), state.s[3]);
    try testing.expectEqual(@as(u32, 0), state.s[5]);
    try testing.expectEqual(@as(u32, 0x2C1), state.readA(12));
}

test "5405db10 e00c5a9a moves s5 to s3 and loads e4 <- 0x2ED8 (1502)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    try executeBundle(testing.allocator, &state, &.{ 0x5405DB10, 0xE00C5A9A });
    try testing.expectEqual(@as(u32, 0x523), state.s[3]);
    try testing.expectEqual(@as(u32, 0x2ED8), state.e[4]);
}

test "10946890 4016010b loads A4 <- Y:[e4], e4 <- R3 + 0x10B1; 8016310b loads e8 and A12 <- Y:[e8] (1503, 1504)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.y_mem.put(testing.allocator, 0x900, 0x1234);
    state.e[4] = 0x900;
    state.r[3] = 0x3003;
    try executeBundle(testing.allocator, &state, &.{ 0x10946890, 0x4016010B });
    try testing.expectEqual(@as(u32, 0x1234), state.readA(4));
    try testing.expectEqual(@as(u32, 0x40B4), state.e[4]);
    state.e[8] = 0x900;
    try executeBundle(testing.allocator, &state, &.{0x8016310B});
    try testing.expectEqual(@as(u32, 0x1234), state.e[8]);
    try testing.expectEqual(@as(u32, 0x1234), state.readA(12));
}

test "the flag saves: s<k> goes to Y:[e1] and takes !p<m> (facts 1674, 1678, 1792)" {
    const gpa = testing.allocator;
    const Case = struct { w: [2]u32, s: usize, p: usize };
    for ([_]Case{
        .{ .w = .{ 0x9C45D175, 0x20438C00 }, .s = 2, .p = 1 },
        .{ .w = .{ 0x9C85D7D5, 0x20839400 }, .s = 4, .p = 2 },
        .{ .w = .{ 0x9CA5D6F5, 0x20A38C00 }, .s = 5, .p = 1 },
        .{ .w = .{ 0x9DE5D595, 0x21E39C00 }, .s = 15, .p = 3 },
        .{ .w = .{ 0x9DE5D535, 0x21E3AC00 }, .s = 15, .p = 5 },
    }) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[1] = 0x2A80;
        state.s[c.s] = 0x1234;
        @memset(&state.p, 1 - p);
        state.p[c.p] = p;
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(@as(?u32, 0x1234), state.getY(0x2A80));
        try testing.expectEqual(@as(u32, 1 - p), state.s[c.s]);
    };
}

test "0045d0b9 48010008 .. saves the flag 9c45d175 20438c00 took (fact 1794)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[1] = 0x2E87;
    state.p[1] = 0;
    state.setA(2, 0x1450);
    try executeBundle(gpa, &state, &.{ 0x9C45D175, 0x20438C00 });
    try executeBundle(gpa, &state, &.{ 0x0045D0B9, 0x48010008, 0x00004202, 0x62510000 });
    try testing.expectEqual(@as(?u32, 1), state.getY(0x2E8B));
    try testing.expectEqual(@as(u32, 0x1450), state.s[2]);
    try testing.expectEqual(@as(u32, 0x2E85), state.e[1]);
}

test "2c000019 00060c16 .. clears p6 only on A8 = 8 (fact 1793, kit 611)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0, 1 }, .{ 3, 1 }, .{ 8, 0 }, .{ 0x280, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.setA(8, c[0]);
        state.p[6] = @intCast(1 - c[1]);
        try executeBundle(gpa, &state, &.{ 0x2C000019, 0x00060C16, 0x00022000, 0x21E40004 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[6]);
    }
}

test "00a75c02 20000110 .. reads the window sequence into s1 (fact 1791, kit 611)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0x00, 0 }, .{ 0x55, 1 }, .{ 0xAA, 2 }, .{ 0xFF, 3 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.stream_on = true;
        try state.stream.append(gpa, @intCast(c[0]));
        state.s[1] = 0x123;
        try executeBundle(gpa, &state, &.{ 0x00A75C02, 0x20000110, 0x00000000, 0x03000000, 0x40021028, 0xE0020604 });
        try testing.expectEqual(c[1], state.s[1]);
    }
}

test "28000004 00000586 .. steps the TNS filter's history index round the order (fact 1790)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0xFFFF, 0 }, .{ 3, 4 }, .{ 7, 8 }, .{ 8, 0 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[5] = 9;
        state.r[7] = 9;
        state.setA(6, 0x1447);
        state.setA(1, c[0]);
        try executeBundle(gpa, &state, &.{ 0x28000004, 0x00000586, 0x01820000, 0x000514C1, 0x00000000, 0x01000000 });
        try testing.expectEqual(c[1], state.readA(1));
        try testing.expectEqual(0x1447 + c[1], state.readA(5));
    }
}

test "889dfc17 28280501 .. reads the window shape into s5 (fact 1795, kit 611)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0x7F, 0 }, .{ 0x80, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.stream_on = true;
        try state.stream.append(gpa, @intCast(c[0]));
        try executeBundle(gpa, &state, &.{ 0x889DFC17, 0x28280501, 0x00200580 });
        try testing.expectEqual(c[1], state.s[5]);
    }
}

test "00025536 01080002 .. and 80025516 01080000 .. load e4 and e1 and jump back (fact 1796)" {
    const gpa = testing.allocator;
    const Case = struct { w: [3]u32, e: usize, v: u32, at: i32, to: i32 };
    for ([_]Case{
        .{ .w = .{ 0x00025536, 0x01080002, 0x81FA6400 }, .e = 4, .v = 0x12A9, .at = 0x1F29, .to = 0x1C5B },
        .{ .w = .{ 0x80025516, 0x01080000, 0x81FA3800 }, .e = 1, .v = 0x12A8, .at = 0x1F3B, .to = 0x1C57 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(c.v, state.e[c.e]);
        try testing.expectEqual(c.to - c.at, @as(i32, @intCast(state.pending_jmp_offset.?)));
    }
}

test "017469c0 00000008 .. clears p5 unless p1 is set (fact 1797, kit 612)" {
    const gpa = testing.allocator;
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[1] = c[0];
        state.p[5] = c[1];
        try executeBundle(gpa, &state, &.{ 0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004 });
        try testing.expectEqual(c[2], state.p[5]);
    }
}

test "017519c0 00000088 .. keeps p3 only while p5 is set (facts 1592, 1797, kit 612)" {
    const gpa = testing.allocator;
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[3] = c[0];
        state.p[5] = c[1];
        try executeBundle(gpa, &state, &.{ 0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004 });
        try testing.expectEqual(c[2], state.p[3]);
    }
}

test "9c600018 00001007 .. keeps p2 only while p4 is set (facts 1593, 1797, kit 612)" {
    const gpa = testing.allocator;
    for ([_][3]u8{ .{ 0, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 1, 1, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[2] = c[0];
        state.p[4] = c[1];
        try executeBundle(gpa, &state, &.{ 0x9C600018, 0x00001007, 0x40004000, 0xC6008001 });
        try testing.expectEqual(c[2], state.p[2]);
    }
}

test "c0000010 28b87f8d goes to 59e0014b (fact 1798)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        @memset(&state.p, p);
        state.r[11] = 0x400;
        state.e[1] = 0x2E8A;
        try executeBundle(gpa, &state, &.{ 0xC0000010, 0x28B87F8D });
        try testing.expectEqual(@as(i32, 0x1308 - 0x14D1), @as(i32, @intCast(state.pending_jmp_offset.?)));
        try testing.expectEqual(@as(u32, 0x400), state.r[11]);
        try testing.expectEqual(@as(u32, 0x2E8A), state.e[1]);
    }
}
