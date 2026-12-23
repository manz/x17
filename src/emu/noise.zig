//! The noise-shaping block's words (fact 1777), with 1780's stores and 1781's window shape.

const std = @import("std");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const sx16 = num_zig.sx16;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const state_zig = @import("state.zig");
const State = state_zig.State;

const transform_zig = @import("transform.zig");
const add1613 = transform_zig.add1613;
const sub1613 = transform_zig.sub1613;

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

    pub fn apply(self: *const NoisePatch, state: *State) void {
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
pub fn noiseShaping(state: *const State, bundle: []const u32) ?NoisePatch {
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
    // 1777 (kit 606): the block's words, each whole.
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
