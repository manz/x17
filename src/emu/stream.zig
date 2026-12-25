//! The bit stream: MSB-first reads, the cursor's moves and the code-table lookup.

const std = @import("std");
const asm_mod = @import("asm");
const testing = std.testing;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;

const run_zig = @import("run.zig");
const runFrom = run_zig.runFrom;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// The next `count` stream bits, MSB first, right-aligned (783); 0 with the stream off, and
/// null with too few bits queued (784: the read waits, stream_starved set).
pub fn streamBits(state: *State, count: usize) ?u32 {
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
pub fn streamMove(state: *State, head: u32) bool {
    const n = state.s[(head >> 11) & 0xF] & M24;
    const dest = (head >> 15) & 0xF;
    switch (head & 0x7FFF87FF) {
        // 1829 (kits 590, 623): the words but for s<a> and s<dest>.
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

/// Code 0x22 under m 2 #2 writes b to the stream's control register a, and m 3 #2 reads it (1969).  Bit 2 of register 1
/// switches the stream on (783: with bits 1:0 clear; 01 and 11 leave it off, and 10 starts elsewhere: refused).
/// What the other registers do is OPEN: a write to them changes nothing here.
pub fn streamControl(state: *State, m: u32, n: u32, a: u32, b: u32) RunError!void {
    if (m != 2 or n != 2 or a & M24 != 1 or b & 4 == 0) return;
    switch (b & 3) {
        0 => state.stream_on = true,
        2 => return RunError.UnknownForm,
        else => {},
    }
}

/// Whether the ALU's code 0x22 reads the stream (1710, 1727, 1736, 1967): m 0 #1 and m 1 #3.
pub fn readsStream(m: u32, n: u32) bool {
    return (m == 0 and n == 1) or (m == 1 and n == 3);
}

/// Code 0x22's read: #1 the next a bits, 0 for a width of 0 or over 16 (565); #3 a symbol by the table at X:a.
pub fn streamCode22(state: *State, n: u32, a: u32) ?u32 {
    if (n == 3) return streamVlc(state, a);
    const width = a & 0xFFFFFF;
    return if (width == 0 or width > 16) 0 else streamBits(state, width);
}

/// 1727, 1828 (kit 622): the variable-length decode.  The table is in X at `table`, two 12-bit
/// entries a word, counted from the first word's high half (even: high, odd: low); entry 0 is the
/// root.  An entry with its low two bits clear is a leaf, the symbol above them; else those bits are
/// how many stream bits to take next and entry[11:2] + the code they spell is the next entry.  A table
/// that never reaches a leaf wedges the stream (kits 580, 585): it waits here.
pub fn streamVlc(state: *State, table: u32) ?u32 {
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

test "code 0x22 m 2 #2 switches the stream on through register 1, in either word (783, 1969)" {
    const gpa = testing.allocator;
    // s0 <- code 0x22 m 2 #2 of a = s1, b = s3; and 0x0E's, with s1 <- #1 beside it.
    for ([_][]const u32{ &.{0x4D100C45}, &.{ 0x4420002E, 0x30256010 } }) |w| {
        for ([_]struct { a: u32, b: u32, on: bool }{
            .{ .a = 1, .b = 4, .on = true },
            .{ .a = 1, .b = 0, .on = false },
            .{ .a = 2, .b = 4, .on = false },
        }) |c| {
            var state = State{};
            defer state.deinit(gpa);
            state.s[1] = c.a;
            state.s[3] = c.b;
            try executeBundle(gpa, &state, w);
            try testing.expectEqual(c.on, state.stream_on);
        }
    }
}
