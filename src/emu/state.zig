//! The machine: registers, latches, memories, the hooks a run reports to, and what a run can fail with.

const std = @import("std");
const asm_mod = @import("asm");
const memmap = asm_mod.memmap;
const testing = std.testing;

const mem_zig = @import("mem.zig");
const Mem = mem_zig.Mem;

const run_zig = @import("run.zig");
const UnknownHook = run_zig.UnknownHook;

/// Words between an armer and the halt: the halt completes while they stay within the armer's
/// limit (fact 484, 485: after an x18 armer 7 nops complete, and so do 5 nops and a
/// two-word st pair, while 6 and the pair park). The unit may be cycles (OPEN).
pub const DeadlineGap = struct {
    limit: usize,
    /// Where the arming bundle starts.
    at: usize,
    words: usize = 0,
    /// Carried over a yield (2137): a halt inside it is then a plain one (OPEN: not measured on its own).
    resumed: bool = false,

    pub fn completes(g: DeadlineGap) bool {
        return g.words <= g.limit;
    }

    /// Syllables from the arming bundle's start to `end`, as the program lies, loops between them or not (2178, kit 614).
    pub fn reach(g: DeadlineGap, end: usize) usize {
        return end -| g.at;
    }
};

/// The registers as an 0x17 that jumps to itself leaves them.
pub const SelfLoop = struct { q: usize, s: [16]u32, e: [16]u32, r: [16]u32, a: [32]u32, p: [16]u8, bit: usize };

/// The longest history buffer x17 keeps: MP3's 511 bytes and one.
const max_history = 512;

/// While a bundle runs (`on`), a bit for each register of a bank it has written.
const Wrote = struct { on: bool = false, s: u32 = 0, e: u32 = 0, r: u32 = 0, a: u32 = 0 };

/// What a slot sends its destination: one with no value here fails only where a register takes it.
pub fn sentTo(dest: u32, v: RunError!u32) RunError!u32 {
    return v catch |e| if (dest == 0) 0 else e;
}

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
    /// A0 is a bus: as an X address it reads what the bundle before put there, else 0 (2206).  Set only by the words measured
    /// to feed it.
    a0_now: u32 = 0,
    a0_prev: u32 = 0,
    /// 1326: what a compare on A0 reads, 0 behind all but the words measured to feed it.  Not the bus (2207, kits 776, 786).
    a0_compared_now: u32 = 0,
    a0_compared: u32 = 0,
    /// Whether the bus is known, for this bundle and for the next one.
    a0_known: bool = true,
    a0_fed: bool = true,
    /// 1379: the pending jump runs one delay bundle, not two.
    jump_one_slot: bool = false,
    /// 1449: the pending jump lands at once, running no delay bundle (a block modelled whole).
    jump_no_slot: bool = false,
    /// 1854: x18's loop is open: its branches run no delay slots.
    loop_mode: bool = false,
    /// 1862: in that mode, p as the last two bundles found it.
    loop_p: [2][16]u8 = @splat(@splat(0)),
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
    /// 842: set by an x00 with w2[17:14] = 1, w4[4:1] = 2 and w5[3]; until the run halts the
    /// x18 class-000 step + store and ystm bundles execute twice (not the plain step, 1218).
    x00_double: bool = false,
    /// 889: a persistent register no known form writes (0x920D after boot history, 0 in a
    /// measured packet run); read by the class-0A z move.
    z: u32 = 0,
    /// The running bundle's syllable index, for absolute jumps.
    pc: usize = 0,
    /// 888 / 911: set by an x00 call; when its jump fires the bundle after the two delay
    /// bundles becomes `link`, where an x00 return (control 5) resumes.
    call_pending: bool = false,
    /// 928: calls land at this base + their field; the arm sets it (decode: +0x988, pass-1: 0).
    call_base: usize = 0,
    /// 1257: a jmp mode-4 call's base, the entry of the arm that started this run (0 under
    /// pass 1), configure-armed packet 0 included (1597).  1042's bare-imm landing was in
    /// RetailOS's own player flow, not modelled.
    call4_base: usize = 0,
    /// The return points, a ring of eight; entry 0 always reads 0 (2205, 2213).  Null: x17 saw nothing write it.
    links: [8]?usize = .{0} ++ @as([7]?usize, @splat(null)),
    /// The calls less the returns, so the ring's top; below 0 it comes in at entry 7.
    link_depth: i32 = 0,
    /// This run has made a call.
    called: bool = false,
    /// This run has made a return.
    returned: bool = false,
    /// What the link register holds: the last call's return point, which a return leaves there and the next run starts with.
    link_left: ?usize = null,
    /// Bit k set: A<k>, k = 25..31, was written by the bundle before this one, so this one reads that value (1907).
    a_held: u32 = 0,
    /// The same for the bundle running now, which the next one will see.
    a_new: u32 = 0,
    /// The registers the bundle running now has written, a bit each.
    wrote: Wrote = .{},
    /// The value the last X read left (fact 241).
    xd: u32 = 0,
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
    /// The first four words of the running bundle, and of the one before it: a store from s0 depends on them (2107).
    words_now: [4]u32 = .{ 0x40000005, 0, 0, 0 },
    words_last: [4]u32 = .{ 0x40000005, 0, 0, 0 },
    /// The next bundle may read s0's bus, so what the running one sends s0 is worked out (2145).
    s0_asked: bool = true,
    /// What the running bundle, and the one before it, sent s0; null where it was not worked out.
    s0_now: ?u32 = null,
    s0_last: ?u32 = null,
    /// A copy that runs one bundle for its result: its stores do not land.
    dry: bool = false,
    /// The Y read latch yagu loads (fact 100, 105, 110).
    yd: u32 = 0,
    /// Set when runLinear met a stop; a run without one is a wedge on silicon.
    halted: bool = false,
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
    /// The halt deadline as it stood at that yield (2137).
    yield_gap: ?DeadlineGap = null,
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
    /// The registers at the last pass of an 0x17 that jumps to itself, null once it falls through.
    self_loop: ?SelfLoop = null,
    /// When set, a bundle refused as UnknownForm is reported here and skipped as a nop instead
    /// of ending the run (`x17 play --trap-list`).  The state after a skip is a guess.
    on_unknown: ?UnknownHook = null,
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
    /// The host's own SRAM, set with `map`: X, Y and P then live there and nowhere else, so the host may change it
    /// between any two bundles and sees each store at once.  x_mem, y_mem, sram and p_patches stay empty.
    live: ?*[memmap.sram_bytes]u8 = null,
    /// With `live`: the syllables stores rewrote just ahead of the run, as fetch-ahead still holds them (1191c).
    live_old: [32]LiveOld = @splat(.{}),
    live_old_at: u5 = 0,
    /// The straight-line stretch its newest entry belongs to: in any other, none counts.
    live_old_flow: u32 = 0,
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
    /// When set (`x17 replay --fill`), every byte of the memory nothing stored holds this.
    fill: ?u8 = null,
    /// When set (`x17 play --after`), the SRAM bytes another image left: what a byte nothing stored holds.
    left: ?*const [memmap.sram_bytes]u8 = null,
    /// The P rows the host loaded, once it has loaded any: the others hold no program, only what was there.
    p_rows: ?std.StaticBitSet(asm_mod.layout.p_rows) = null,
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
    /// What the running bundle sends e0 (2171).
    e0_sent: ?u32 = null,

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
    /// The bits 0x00's or 0x01's ALU slot took, while its bundle runs (1986).
    wide_read: ?u32 = null,
    /// The stream's control registers 2 and 3: where its history buffer is and how long.
    stream_regs: [2]u16 = .{ 0, 0 },
    /// Control registers 5 and 4 as one 24-bit count, down by every bit read and on through 0 (1985, 2091).
    stream_left: u24 = 0,
    /// Whether a read past that count stops the stream: bit 0 of control register 1 (2091).
    stream_limited: bool = false,
    /// The host gave the packet's length: the count limits reads whatever that switch holds (2091, kit 723).
    stream_limited_by_host: bool = false,
    /// Whether reads take each byte's low bit first: bit 1 of control register 1 (2093).
    stream_lsb: bool = false,
    /// Whether the program has switched the stream on through control register 1.
    stream_switched: bool = false,
    /// The 64 bits the chip holds keep the order they came in with (2141): up to this bit, `stream_held_lsb` says which.
    stream_held_to: usize = 0,
    stream_held_lsb: bool = false,
    /// The last bytes the byte skips passed over, and where the next goes (2077).  The chip keeps them in X, from control
    /// register 2; how they pack into its words is OPEN, so they are not there.
    stream_history: [max_history]u8 = @splat(0),
    stream_history_at: usize = 0,
    /// Where in `stream` the bytes put back from it end.
    stream_back_end: usize = 0,
    /// The stream's error flags.
    stream_flags: u32 = 0,
    /// Code 0x22 m 4 #0 stopped the stream (2139): every read gives 0 from there on.
    stream_ended: bool = false,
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

    /// A call's jump has fired: `q`, past its two slots, goes on top of the ring (2205); what goes to entry 0 is lost (2213).
    pub fn pushLink(self: *State, q: usize) RunError!void {
        if (self.link_depth == self.links.len - 1) return RunError.UnknownForm;
        self.link_depth += 1;
        if (self.linkTop() != 0) self.links[self.linkTop()] = q;
        self.called = true;
        self.link_left = q;
    }

    pub fn linkTop(self: *const State) u3 {
        return @intCast(self.link_depth & 7);
    }

    /// Where the newest open call returns to, null with none open.
    pub fn link(self: *const State) ?usize {
        return if (self.link_depth > 0) self.links[self.linkTop()] else null;
    }

    pub fn deinit(self: *State, gpa: std.mem.Allocator) void {
        self.y_mem.deinit(gpa);
        self.x_mem.deinit(gpa);
        self.p_patches.deinit(gpa);
        if (self.sram) |sr| gpa.destroy(sr);
        self.stream.deinit(gpa);
    }

    /// Take the bytes already read out of the front of the stream.
    pub fn dropRead(self: *State) void {
        // whole 16-bit words: holdOrder counts from the word the position is in
        const read = @min(self.stream_bit / 8, self.stream.items.len) & ~@as(usize, 1);
        self.stream.replaceRangeAssumeCapacity(0, read, &.{});
        self.stream_bit -= 8 * read;
        self.stream_held_to -|= 8 * read;
        self.stream_skipped -%= 8 * read;
        self.stream_back_end -|= read;
    }

    /// The host's bytes join the stream behind the ones not read yet (2079, kits 708, 709): an arm drops none.  Leaves room for
    /// the bytes putBack inserts.
    pub fn queueStream(self: *State, gpa: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}!void {
        self.dropRead();
        try self.stream.ensureUnusedCapacity(gpa, bytes.len + max_history);
        self.stream.appendSliceAssumeCapacity(bytes);
    }

    /// Y words are 16 bits (700): a store keeps s[15:0], so only those bits read back.
    /// A<i> as a slot reads it.  A25..A31 are not registers (1907, kits 668, 673): a write to one is seen by the next bundle
    /// alone, and any other read gives A<i-8> | A24.
    pub inline fn readA(self: *const State, i: anytype) u32 {
        const k: u5 = @intCast(i);
        if (k <= 24 or self.a_held >> k & 1 != 0) return self.a[k];
        return self.a[k - 8] | self.a[24];
    }

    /// A<k> as an X address: A0 is the bus (2206).  In an AGU's sum A0 stays 0.
    pub inline fn xAddr(self: *const State, i: anytype) u32 {
        const k: u5 = @intCast(i);
        return if (k == 0) self.a0_prev else self.readA(k);
    }

    /// Where a store through A<k> lands.  Through A0 only behind the words whose bus is measured (2206): a nop, an stx, an
    /// immediate and 0x12 class 101.  Behind the others the address is OPEN.
    pub fn storeA(self: *const State, k: u32) RunError!u32 {
        if (k == 0 and !self.a0_known) return RunError.UnknownForm;
        return self.xAddr(k);
    }

    /// Puts v on the A0 bus for the next bundle.
    pub inline fn feedA0(self: *State, v: u32) void {
        self.a0_now = v & 0xFFFF;
        self.a0_fed = true;
    }

    // Two slots of one bundle that write the same register leave the OR of their values (2118, kits 648, 654, 740).  0 names
    // no register.

    pub inline fn setS(self: *State, k: u32, v: u32) void {
        if (k != 0) self.s[k] = (v & 0xFFFFFF) | self.earlier(&self.wrote.s, @intCast(k), self.s[k]);
    }

    /// The first word on its way to e0 is the one e0 reads (2171).
    pub inline fn sendE0(self: *State, v: u32) void {
        if (self.e0_sent == null) self.e0_sent = v & 0xFFFF;
    }

    /// A counter's e<n>, also an address unit's q: n = 0 is 0, whatever e0 reads (2171, kit 756).
    pub fn counterE(self: *const State, n: u32) u32 {
        return if (n == 0) 0 else self.e[n];
    }

    pub fn countDown(self: *const State, n: u32) u32 {
        return (self.counterE(n) -% 1) & 0xFFFF;
    }

    /// An e counter that names no register.
    pub inline fn sendIdleCount(self: *State) void {
        self.sendE0(0xFFFF);
    }

    pub inline fn setE(self: *State, k: u32, v: u32) void {
        if (k == 0) self.sendE0(v) else self.e[k] = (v & 0xFFFF) | self.earlier(&self.wrote.e, @intCast(k), self.e[k]);
    }

    pub inline fn setR(self: *State, k: u32, v: u32) void {
        if (k != 0) self.r[k] = (v & 0xFFFF) | self.earlier(&self.wrote.r, @intCast(k), self.r[k]);
    }

    pub inline fn setA(self: *State, i: anytype, v: u32) void {
        const k: u5 = @intCast(i);
        if (k > 24) self.a_new |= @as(u32, 1) << k;
        self.a[k] = v | self.earlier(&self.wrote.a, k, self.a[k]);
    }

    /// What a slot sends A<k>: A0 keeps nothing, and the word is on its bus in the next bundle (2212).
    pub inline fn sendA(self: *State, k: u32, v: u32) void {
        if (k != 0) self.setA(k, v) else self.feedA0(v);
    }

    /// The two A writes of a word, `one` null where it is not known.  A0's bus takes the first that names it, else 0 (2212).
    pub inline fn sendTwoA(self: *State, k1: u32, one: ?u32, k2: u32, two: u32) void {
        if (k2 != 0) self.setA(k2, two);
        if (k1 != 0) {
            if (one) |v| self.setA(k1, v);
            self.feedA0(if (k2 == 0) two else 0);
        } else if (one) |v| self.feedA0(v);
    }

    /// As setA, but a write to A25..A31 is lost: the next bundle does not see 0x14's (2200, kit 819).
    pub inline fn setAUnheld(self: *State, i: anytype, v: u32) void {
        const k: u5 = @intCast(i);
        if (k <= 24) self.setA(k, v);
    }

    /// What this bundle already put in register k, else 0.
    inline fn earlier(self: *const State, done: *u32, k: u5, now: u32) u32 {
        if (!self.wrote.on) return 0;
        const bit = @as(u32, 1) << k;
        defer done.* |= bit;
        return if (done.* & bit != 0) now else 0;
    }

    /// Sets A<k> from outside a program, so that the next bundle reads it.
    pub fn presetA(self: *State, k: u5, v: u32) void {
        self.a[k] = v;
        if (k > 24) self.a_held |= @as(u32, 1) << k;
    }

    /// Every A as a slot would read it now.
    pub fn readAs(self: *const State) [32]u32 {
        var all: [32]u32 = undefined;
        for (&all, 0..) |*v, k| v.* = self.readA(k);
        return all;
    }

    /// What it wrote to A25..A31 is there for the next one, what the bundle before wrote is gone.
    pub inline fn endBundle(self: *State) void {
        self.a_held = self.a_new;
        self.a_new = 0;
        self.wrote = .{};
    }

    /// Y:[addr], 24 bits, left in the Y latch as every unit's Y read does (571, 2173).
    pub fn loadY(self: *State, addr: u32) u32 {
        self.yd = (self.getY(addr) orelse 0) & 0xFF_FFFF;
        return self.yd;
    }

    pub fn getY(self: *const State, addr: u32) ?u32 {
        if (!self.yMapped(addr)) {
            if (self.read_log) |l| l.add(.y, addr, 0);
            return 0;
        }
        const v = if (self.live) |m| self.liveWord(m, .y, addr) else self.y_mem.get(addr) orelse self.pWord(.y, addr);
        if (self.read_log) |l| l.add(.y, addr, v);
        if (self.unset_reads) |u| if (v == null or self.partlySet(.y, addr)) u.add(.y, addr, self.pc);
        if (v == null) return self.unsetWord(.y, addr);
        return if (v) |w| self.yCellValue(addr, w) else null;
    }

    /// What Y:[addr] gives of its stored word: 16 bits, or 24 from a 4-byte cell (2062: a codec keeps 24-bit constants and
    /// negative differences there and reads them back signed).
    fn yCellValue(self: *const State, addr: u32, v: u32) u32 {
        if (v <= 0xFFFF) return v;
        const t = &(self.map orelse return v & 0xFFFF);
        const c = memmap.cell(t, .y, addr) orelse return v & 0xFFFF;
        return if (c.width == 4) v & 0xFF_FFFF else v & 0xFFFF;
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
        const v = if (self.live) |m| self.liveWord(m, .x, addr) else self.x_mem.get(addr) orelse self.pWord(.x, addr);
        if (self.read_log) |l| l.add(.x, addr, v);
        if (self.unset_reads) |u| if (v == null or self.partlySet(.x, addr)) u.add(.x, addr, self.pc);
        if (v == null) return self.unsetWord(.x, addr);
        return v;
    }

    /// The host gives the length of the packet in `stream` (2091): it goes into the count of control registers 5 and 4.
    pub fn limitStream(self: *State) void {
        self.stream_limited_by_host = true;
        self.stream_left = @truncate(self.stream.items.len * 8);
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
        if (self.dry or !self.xMapped(addr)) return;
        if (self.live) |m| return self.liveStore(m, .x, addr, v);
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
        if (self.dry or !self.yMapped(addr)) return;
        if (self.live) |m| return self.liveStore(m, .y, addr, v);
        if (self.write_log) |l| l.add(.y, addr, self.y_mem.get(addr));
        try self.y_mem.put(gpa, addr, self.yCellValue(addr, v));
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
        if (self.p_rows == null) self.p_rows = .empty;
        for (first_row..first_row + n_rows) |r| {
            if (r < asm_mod.layout.p_rows) self.p_rows.?.set(r);
        }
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
    fn refreshWord(self: *State, gpa: std.mem.Allocator, sr: *Sram, sp: memmap.Space, a: u32, c: memmap.Cell) error{OutOfMemory}!void {
        const m = if (sp == .x) &self.x_mem else &self.y_mem;
        const known = m.get(a);
        const old = known orelse self.pWord(sp, a) orelse blk: {
            sr.part[@intFromBool(sp == .y)].set(a % sr_words);
            break :blk self.unsetWord(sp, a) orelse 0;
        };
        var w: u32 = 0;
        for (0..memmap.storeBytes(c.width)) |k| {
            const o = (c.off + @as(u32, @intCast(k))) % memmap.sram_bytes;
            const byte: u32 = if (sr.written.isSet(o)) sr.bytes[o] else (old >> @intCast(8 * k)) & 0xFF;
            w |= byte << @intCast(8 * k);
        }
        try m.put(gpa, a, w);
    }

    /// What an X / Y read finds in a word nothing stored: the bytes another image left, junk under poison, else null.
    fn unsetWord(self: *const State, sp: memmap.Space, a: u32) ?u32 {
        if (self.left == null and self.poison == null and self.fill == null) return null;
        const all: u32 = if (sp == .x) 0xFFFFFF else 0xFFFF;
        // Mode 0 has no X from 0x1C00 on: it reads 0 there (653).
        if (self.map == null) if (self.fill) |b| return if (inMode0(sp, a)) @as(u32, b) * 0x010101 & all else 0;
        const t = &(self.map orelse return junk(self.poison orelse return null, if (sp == .x) .x else .y, a) & all);
        const c = memmap.cell(t, sp, a) orelse return null;
        var w: u32 = 0;
        for (0..memmap.storeBytes(c.width)) |k| {
            const o = (c.off + @as(u32, @intCast(k))) % memmap.sram_bytes;
            const kept: ?u32 = if (self.sram) |sr| if (sr.written.isSet(o)) sr.bytes[o] else null else null;
            w |= (kept orelse pByte(self, o) orelse self.unsetByte(o)) << @intCast(8 * k);
        }
        return w;
    }

    pub fn unsetByte(self: *const State, o: u32) u32 {
        if (self.left) |m| return m[o];
        if (self.fill) |b| return b;
        return if (self.poison) |seed| junk(seed, .sram, o) & 0xFF else 0;
    }

    /// Whether a word was only written in part, through another line over some of its bytes.
    fn partlySet(self: *const State, sp: memmap.Space, a: u32) bool {
        const sr = self.sram orelse return false;
        if (a >= sr_words or !sr.part[@intFromBool(sp == .y)].isSet(a)) return false;
        const c = memmap.cell(&(self.map orelse return false), sp, a) orelse return false;
        for (0..memmap.storeBytes(c.width)) |k| if (!sr.written.isSet((c.off + k) % memmap.sram_bytes)) return true;
        return false;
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
        if (self.live) |m| return self.liveSyllable(m, @intCast(pq));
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

    /// The word a mapped X / Y load reads from the host's SRAM (fact 1191).
    fn liveWord(self: *const State, m: *const [memmap.sram_bytes]u8, sp: memmap.Space, addr: u32) ?u32 {
        const c = memmap.cell(&self.map.?, sp, addr) orelse return null;
        var w: u32 = 0;
        for (0..memmap.storeBytes(c.width)) |k|
            w |= @as(u32, m[(c.off + @as(u32, @intCast(k))) % memmap.sram_bytes]) << @intCast(8 * k);
        return w;
    }

    /// A mapped store into the host's SRAM (fact 1191); a syllable it rewrites inside the fetch-ahead window runs old.
    fn liveStore(self: *State, m: *[memmap.sram_bytes]u8, sp: memmap.Space, addr: u32, v: u32) void {
        const c = memmap.cell(&self.map.?, sp, addr) orelse return;
        const q = pQ(c.off);
        if (q > self.bundle_end and q - self.bundle_end - 1 <= fetch_ahead) {
            self.live_old[self.live_old_at] = .{ .q = q, .value = self.liveSyllable(m, q), .store_end = self.bundle_end, .flow = self.p_flow };
            self.live_old_at +%= 1;
            self.live_old_flow = self.p_flow;
        }
        for (0..memmap.storeBytes(c.width)) |k|
            m[(c.off + @as(u32, @intCast(k))) % memmap.sram_bytes] = @truncate(v >> @intCast(8 * k));
    }

    fn liveSyllable(self: *const State, m: *const [memmap.sram_bytes]u8, q: u32) u32 {
        if (self.live_old_flow == self.p_flow) for (&self.live_old) |*o| {
            if (o.q == q and q != 0 and o.flow == self.p_flow and q - o.store_end - 1 <= fetch_ahead) return o.value;
        };
        return std.mem.readInt(u32, m[memmap.pSramByte(q)..][0..4], .little);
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
        self.x_read_now = true;
        return v;
    }

    /// A read no slot of the bundle takes (2153): into the latch alone, so an unset word there is not reported.
    pub fn latchX(self: *State, addr: u32) void {
        const watch = self.unset_reads;
        self.unset_reads = null;
        defer self.unset_reads = watch;
        _ = self.readX(addr);
    }
};

/// The SRAM P, X and Y share under a map (facts 1186, 1191).
pub const Sram = struct {
    bytes: [memmap.sram_bytes]u8 = @splat(0),
    written: std.StaticBitSet(memmap.sram_bytes) = .empty,
    /// The X and Y words first seen with some of their bytes unwritten.
    part: [2]std.StaticBitSet(sr_words) = @splat(.empty),
};
const sr_words = 0x10000;

/// A P syllable a store rewrote: its new word, and where and when the store ran.
pub const PPatch = struct { value: u32, store_end: usize, flow: u32 };

/// A P syllable as it was before a store into the host's SRAM rewrote it; q 0 is never ahead of a run, so it marks none.
const LiveOld = struct { q: u32 = 0, value: u32 = 0, store_end: usize = 0, flow: u32 = 0 };

/// Syllables between a store and a P syllable it rewrote that still run old (fact 1191c: with 20
/// between the old word runs, with 21 the new).
pub const fetch_ahead: usize = 20;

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
    if (st.p_rows) |*rows| if (!rows.isSet((b % 0x10000 % memmap.lane_bytes) / 4 + (b / 0x10000) * 0x1000)) return null;
    return (st.fetch(st.cur_prog, q) >> @intCast(8 * (b % 4))) & 0xFF;
}

const JunkKind = enum(u8) { x, y, s, e, r, a, p, v, misc, sram };

/// splitmix64 over (seed, kind, index): fixed per seed, unrelated across kinds and indices.
fn junk(seed: u64, kind: JunkKind, i: u32) u32 {
    var z = seed +% (@as(u64, @backingInt(kind)) << 32 | i) *% 0x9E3779B97F4A7C15;
    z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
    z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
    return @truncate(z ^ (z >> 31));
}

/// Each address read unset and the q that read it, in the order first seen, with the number of reads.
pub const UnsetList = struct {
    pub const Read = struct { bank: ReadLog.Bank, addr: u32, pc: u32 };
    gpa: std.mem.Allocator,
    reads: std.array_hash_map.Auto(Read, u64) = .empty,
    /// Reads left out for want of memory.
    lost: u64 = 0,

    pub fn deinit(l: *UnsetList) void {
        l.reads.deinit(l.gpa);
    }

    fn add(l: *UnsetList, r: Read) void {
        const e = l.reads.getOrPut(l.gpa, r) catch {
            l.lost += 1;
            return;
        };
        if (!e.found_existing) e.value_ptr.* = 0;
        e.value_ptr.* += 1;
    }
};

/// X / Y reads of never-written addresses (and OPEN p skips), counted while `State.unset_reads` is set.
pub const UnsetReads = struct {
    x: u64 = 0,
    y: u64 = 0,
    first_x: ?u32 = null,
    first_y: ?u32 = null,
    /// x18 class-011 p writes left alone because their compare is OPEN (776).
    open_p: u64 = 0,
    /// When set, every address read unset, with the bundle that read it.
    list: ?*UnsetList = null,
    /// End the run after the bundle that reads one (UnsetRead).
    stop: bool = false,
    hit: bool = false,

    fn add(u: *UnsetReads, comptime bank: ReadLog.Bank, addr: u32, pc: usize) void {
        if (bank == .x) u.x += 1 else u.y += 1;
        const first = if (bank == .x) &u.first_x else &u.first_y;
        if (first.* == null) first.* = addr;
        u.hit = true;
        if (u.list) |l| l.add(.{ .bank = bank, .addr = addr, .pc = @intCast(pc) });
    }
};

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
    LdiDestOpen, // ldi dest = 2..15 (marked OPEN in isa.toml)
    OutOfMemory,
    UnknownBundleLength,
    RunawayProgram,
    /// A halt too far after the latest armer never completes (fact 98, 477, 484).
    HaltDeadline,
    /// The bundle repeats itself and never ends (fact 2130, 2150).
    NeverEnds,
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
    /// UnsetReads.stop: the bundle at state.pc read an X / Y word nothing stored.
    UnsetRead,
};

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

test "a 4-byte Y cell keeps 24 bits, a 2-byte one 16 (2062)" {
    const gpa = testing.allocator;
    var st: State = .{ .map = memmap.presetTable(3).? };
    defer st.deinit(gpa);
    try st.putY(gpa, 0x2400, 0xFFFFFE);
    try st.putY(gpa, 0x100, 0xFFFFFE);
    try testing.expectEqual(@as(?u32, 0xFFFFFE), st.getY(0x2400));
    try testing.expectEqual(@as(?u32, 0xFFFE), st.getY(0x100));
}

test "a counter's e field 0 is 0, whatever e0 reads (2171, kit 756)" {
    var state = State{};
    state.e[0] = 0x8A0;
    state.e[4] = 0x120;
    try std.testing.expectEqual([2]u32{ 0xFFFF, 0x11F }, [2]u32{ state.countDown(0), state.countDown(4) });
}

/// Whether mode 0's table, the kits', has X / Y:[a]; a load of any other word reads 0 (760, 960, 961).
fn inMode0(sp: memmap.Space, a: u32) bool {
    const table = comptime blk: {
        @setEvalBranchQuota(100_000);
        break :blk memmap.presetTable(0).?;
    };
    return memmap.resolve(&table, sp, a) != null;
}

test "a fill reaches only the words mode 0's map has (kits 848 to 851)" {
    const state = State{ .fill = 0xB5 };
    for ([_]struct { a: u32, want: u32 }{
        .{ .a = 0x1000, .want = 0xB5B5 }, .{ .a = 0xFD94, .want = 0xB5B5 }, .{ .a = 0xFEF2, .want = 0 }, .{ .a = 0xFFD2, .want = 0 },
    }) |c| try std.testing.expectEqual(c.want, state.getY(c.a).?);
    try std.testing.expectEqual(@as(?u32, 0xB5B5B5), state.getX(0x1BFF));
    try std.testing.expectEqual(@as(?u32, 0), state.getX(0x1C00));
}
