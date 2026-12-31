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

/// Whether the next `count` bits can't be read (2087, 2091, 2092): the stream is off, which sets a flag, a flag stops it, or
/// they are more than a switched-on limit leaves, which sets one that does.
fn stopped(state: *State, count: usize) bool {
    if (!state.stream_on) {
        state.stream_flags |= flag_off;
        return true;
    }
    if ((state.stream_limited or state.stream_limited_by_host) and count > state.stream_left) state.stream_flags |= flag_limit;
    return state.stream_ended or state.stream_flags & flags_stop != 0;
}

/// The next `count` stream bits, right-aligned, MSB first (783) or, switched so, LSB first (2093); 0 where they can't be read (`stopped`), and
/// null with too few bits queued (784: the read waits, stream_starved set).
pub fn streamBits(state: *State, count: usize) ?u32 {
    if (stopped(state, count)) return 0;
    if (state.stream_bit + count > state.stream.items.len * 8) {
        state.stream_starved = true;
        return null;
    }
    state.stream_left -%= @intCast(count);
    var v: u32 = 0;
    for (0..count) |i| {
        const b = state.stream_bit;
        const byte = state.stream.items[b >> 3];
        const at: u3 = @intCast(b & 7);
        const low_first = if (b < state.stream_held_to) state.stream_held_lsb else state.stream_lsb;
        const bit: u32 = (byte >> if (low_first) at else 7 - at) & 1;
        v = if (state.stream_lsb) v | bit << @intCast(i) else v << 1 | bit;
        state.stream_bit += 1;
    }
    return v;
}

/// Code 0x20's value for `count` bits under m (2060, 2074, kits 701 to 703): 0 and 1 take them, 2 leaves them, 4 leaves them
/// too and reads 16 bits further on, up to 8 bits; 3, 5, 6 and 7 give 0.
pub fn code20(state: *State, m: u32, count: usize) ?u32 {
    return switch (m) {
        0, 1 => streamBits(state, count),
        2 => peekBits(state, count),
        4 => if (count > 8) 0 else farBits(state, count),
        else => 0,
    };
}

/// The `count` bits after the next 16.
fn farBits(state: *State, count: usize) ?u32 {
    const v = peekBits(state, 16 + count) orelse return null;
    return if (state.stream_lsb) v >> 16 else v & (@as(u32, 1) << @intCast(count)) - 1;
}

/// The same bits, left in the stream (2060, kit 701).  Bits past the last queued one read 0, and only an empty stream waits
/// (INFERRED: such a reader's last code can end nearer to the packet's end than the bits it looks at).
pub fn peekBits(state: *State, count: usize) ?u32 {
    if (stopped(state, count)) return 0;
    const left = state.stream.items.len * 8 -| state.stream_bit;
    if (left >= count or left == 0) return peekAll(state, count);
    const v = peekAll(state, left) orelse return null;
    return if (state.stream_lsb) v else v << @intCast(count - left);
}

fn peekAll(state: *State, count: usize) ?u32 {
    const at = state.stream_bit;
    const left = state.stream_left;
    const v = streamBits(state, count);
    state.stream_bit = at;
    state.stream_left = left;
    return v;
}

/// Code 0x22 under m 2 #2 writes b to the stream's control register a[4:0] (1969, 1984, 2090 to 2092):
///   0   the error flags 0 to 5 <- b[5:0]
///   1   three switches: 4 the stream (783), 2 LSB-first reading (2093), 1 the limit of registers 5 and 4 (2091)
///   2, 3   the history buffer's place and size
///   4, 5   the bits left to read: the low 16 of the count and the high 8
///   6 to 21   nothing, and flag 0x80;  22 to 31   nothing
pub fn streamControl(state: *State, a: u32, b: u32) RunError!void {
    switch (a & 0x1F) {
        0 => state.stream_flags = (state.stream_flags & ~flags_written) | (b & flags_written),
        1 => {
            try holdOrder(state, b & 2 != 0);
            state.stream_on = b & 4 != 0;
            state.stream_limited = b & 1 != 0;
            state.stream_switched = state.stream_switched or state.stream_on;
        },
        2, 3 => state.stream_regs[(a & 0x1F) - 2] = @truncate(b),
        4 => state.stream_left = (state.stream_left & 0xFF0000) | @as(u16, @truncate(b)),
        5 => state.stream_left = (@as(u24, @as(u8, @truncate(b))) << 16) | (state.stream_left & 0xFFFF),
        6...21 => state.stream_flags |= flag_register,
        else => {},
    }
}

/// A change of order on a stream already on (2141, kits 715, 723, 725): the four words the chip holds, from the one the
/// position is in, stay in the old order.  A second change before they are used up is measured at the same place alone.
fn holdOrder(state: *State, lsb: bool) RunError!void {
    if (lsb == state.stream_lsb) return;
    if (state.stream_on or state.stream_switched) {
        const to = (state.stream_bit & ~@as(usize, 15)) + 64;
        if (state.stream_bit >= state.stream_held_to) {
            state.stream_held_lsb = state.stream_lsb;
            state.stream_held_to = to;
        } else if (to != state.stream_held_to) return RunError.UnknownForm;
    }
    state.stream_lsb = lsb;
}

/// Control register a as code 0x22 under m 3 #2 reads it, the stream on or off (1984, 2092, kits 687, 725).
pub fn streamStatus(state: *const State, a: u32) RunError!u32 {
    // 1984 (kit 687): 0x8F5DA1 read 4 as well; which bits name the register is OPEN.
    if (a & 0x1F == 1)
        return @as(u32, @intFromBool(state.stream_on)) << 2 | @as(u32, @intFromBool(state.stream_lsb)) << 1 | @intFromBool(state.stream_limited);
    return switch (a) {
        0 => state.stream_flags & flags_written,
        2, 3 => state.stream_regs[a - 2],
        4 => state.stream_left & 0xFFFF,
        5 => state.stream_left >> 16,
        6...9, 13, 14 => inputStatus(state, a),
        else => 0,
    };
}

/// Control registers 6 to 9, the first four words of the input, 13, 8, and 14, the bits taken (2140, kits 691, 721).  Measured
/// inside the first word alone: how they move past it is OPEN, and refused.
fn inputStatus(state: *const State, a: u32) RunError!u32 {
    const queued = state.stream.items;
    if (!state.stream_on or state.stream_ended or state.stream_lsb or state.stream_bit >= 16 or queued.len < 8) return RunError.UnknownForm;
    if (a == 13) return 8;
    if (a == 14) return @intCast(state.stream_bit);
    const at = 2 * (a - 6);
    return @as(u32, queued[at]) << 8 | queued[at + 1];
}

/// Code 0x22 m 4 #0 on a live stream (2139, kits 721, 722): an odd a stops it, position 0 and flag 0x40.
fn endStream(state: *State, a: u32) void {
    if (!state.stream_on or a & 1 == 0) return;
    state.stream_ended = true;
    state.stream_flags |= flag_ended;
}

/// The flag code 0x22 m 7 #2 raises on a live stream (2201, kit 824): 0x80 for a from 2 to 6, 0x200 for an a with its low
/// five bits clear and an odd b.
fn flagOf72(a: u32, b: u32) u32 {
    if (a >= 2 and a <= 6) return flag_register;
    return if (a & 0x1F == 0 and b & 1 == 1) 0x200 else 0;
}

/// Code 0x21 under m, for a and b, where its # adds (2202, kits 767, 768, 824): 0 takes the next a bits, 1 leaves them, 2 leaves
/// them and reads 16 bits further on, 4 is the symbol by the table at X:a, 5 a unary code, the others 0.
pub fn streamCode21(state: *State, m: u32, s: [2]u32) RunError!?u32 {
    return switch (m) {
        0 => streamCode22(state, 0, 1, s),
        1 => streamCode22(state, 2, 1, s),
        2 => streamCode22(state, 4, 1, s),
        4 => streamCode22(state, 1, 3, s),
        5 => streamCode22(state, 3, 3, s),
        else => 0,
    };
}

/// Whether code 0x22 under m and # works the stream (streamCode22); under the others it gives 0.  Only #[1:0] counts (2086, kit 721).
pub fn code22Streams(m: u32, n: u32) bool {
    return switch (m << 4 | (n & 3)) {
        0x01, 0x02, 0x10, 0x12, 0x13, 0x20, 0x21, 0x22, 0x30, 0x32, 0x33, 0x40, 0x41, 0x60, 0x61, 0x71, 0x72 => true,
        else => false,
    };
}

/// Whether a width a reads nothing: 0, or over the most there is, which sets flag 4 (2086, kits 721, 722; INFERRED for m 0 #1).
fn tooWide(state: *State, a: u32, most: u32) bool {
    if (a > most and state.stream_on) state.stream_flags |= flag_width;
    return a == 0 or a > most;
}

/// What code 0x22 does to the stream, and the value it leaves (565, 1710, 1727, 1736, 1829, 1967, 1969, 2086, 2087):
///   m 0 #1   the next a bits, 0 and no move for a width of 0 or over 16
///   m 0 #2, m 1 #2   skips a bytes, a unsigned: past the end the next read waits (1987, kit 687)
///   both put the skipped bytes in the history buffer
///   m 1 #0   the error flags;  m 2 #0 sets those of a[11:0]
///   m 1 #3   a symbol by the table at X:a
///   m 3 #0   clears the error flags of a[11:0] (2138)
///   m 2 #1   the next a bits, left in the stream;  m 4 #1 the a bits 16 further on, a up to 8
///   m 2 #2   control register a <- b;  m 3 #2 reads it
///   m 3 #3   a unary code: streamUnary(a, b)
///   m 4 #0   nothing for an even a; an odd one stops the stream (endStream)
///   m 6 #0   the bits taken so far, 16 bits of them, skipped bytes left out
///   m 6 #1   the history buffer's last a bytes again, before the rest of the stream (putBack)
///   m 7 #1   back to the byte's first bit, and the position counts from there (2080, kits 708, 722)
///   m 7 #2   flag 0x80 or 0x200 by a and b (flagOf72)
/// null while the stream has too few bits.
pub fn streamCode22(state: *State, m: u32, n: u32, s: [2]u32) RunError!?u32 {
    const a = s[0] & M24;
    switch (m << 4 | (n & 3)) {
        0x01 => return if (tooWide(state, a, 16)) 0 else streamBits(state, a),
        0x10 => return state.stream_flags,
        0x13 => return streamVlc(state, a),
        0x20 => state.stream_flags |= a & 0xFFF,
        0x30 => state.stream_flags &= ~(a & 0xFFF),
        0x21 => return if (tooWide(state, a, 16)) 0 else peekBits(state, a),
        0x22 => try streamControl(state, a, s[1]),
        0x32 => return try streamStatus(state, a),
        0x33 => return streamUnary(state, a, @intCast(s[1] & 1)),
        0x60 => {
            if (state.stream_ended) return 0;
            // 2136: after a byte skip past the last queued byte the position waits, as a read does.
            if (state.stream_on and state.stream_bit > state.stream.items.len * 8) {
                state.stream_starved = true;
                return null;
            }
            return @intCast((state.stream_bit -% state.stream_skipped) & 0xFFFF);
        },
        0x40 => endStream(state, a),
        0x41 => return if (tooWide(state, a, 8)) 0 else code20(state, 4, a),
        0x72 => if (state.stream_on) {
            state.stream_flags |= flagOf72(a, s[1]);
        },
        0x71 => {
            state.stream_bit &= ~@as(usize, 7);
            state.stream_skipped = state.stream_bit;
        },
        0x61 => try putBack(state, a),
        else => if (!state.stream_on) {
            state.stream_flags |= flag_off;
        } else if (a != 0) {
            dropBack(state);
            keep(state, a);
            state.stream_bit += 8 * a;
            state.stream_skipped +%= 8 * a;
        },
    }
    return 0;
}

/// The error flags (2077, 2087, 2091, 2092): a read past the limit, too wide a read, more bytes back than the history
/// holds, a read with the stream off, no such control register, a symbol or a unary code cut short.
const flag_limit: u32 = 1;
const flag_width: u32 = 4;
const flag_history: u32 = 8;
const flag_off: u32 = 0x20;
const flag_ended: u32 = 0x40;
const flag_register: u32 = 0x80;
const flag_symbol: u32 = 0x400;
const flag_unary: u32 = 0x800;
/// Every read gives 0 and moves nothing while one of these is set (2087, kit 722).
const flags_stop: u32 = 0x11;
/// The flags control register 0 holds (2090).
const flags_written: u32 = 0x3F;

/// 2077 (kit 713): the next `count` bytes go into the history buffer, control register 3 bytes long, on past its end from
/// its start.  Bytes a read takes don't.
fn keep(state: *State, count: usize) void {
    const size = state.stream_regs[1];
    if (size == 0 or size > state.stream_history.len) return;
    const from = state.stream_bit / 8;
    const queued = state.stream.items;
    for (queued[@min(from, queued.len)..@min(from + count, queued.len)]) |byte| {
        state.stream_history[state.stream_history_at] = byte;
        state.stream_history_at = (state.stream_history_at + 1) % size;
    }
}

/// 2078 (kit 714): the bytes put back and not read yet go; the position stays.  A byte skip does it before it skips, a
/// second putBack before it inserts.
fn dropBack(state: *State) void {
    const end = 8 * state.stream_back_end;
    if (state.stream_bit >= end) return;
    state.stream_skipped +%= end - state.stream_bit;
    state.stream_bit = end;
}

/// 2077 (kits 712, 713): the history buffer's last `count` bytes come before the rest of the stream, and the position goes
/// back by them.  More than the buffer holds sets a flag and changes nothing.  First the stream goes back to the byte's
/// first bit, for 0 bytes too, and the position with it (2094, kit 724).
fn putBack(state: *State, count: usize) RunError!void {
    const size = state.stream_regs[1];
    if (count > size) {
        state.stream_flags |= flag_history;
        return;
    }
    state.stream_bit &= ~@as(usize, 7);
    if (count == 0) return;
    if (size > state.stream_history.len) return RunError.UnknownForm;
    dropBack(state);
    // The bytes read so far make room, however often a packet puts bytes back.
    state.dropRead();
    const at = state.stream_bit / 8;
    if (at + count > state.stream.capacity or at > state.stream.items.len) return RunError.UnknownForm;
    const room = state.stream.addManyAtAssumeCapacity(at, count);
    for (room, 0..) |*byte, i| byte.* = state.stream_history[(state.stream_history_at + size - count + i) % size];
    state.stream_skipped +%= 8 * count;
    state.stream_back_end = at + count;
}

/// 2072 (kits 702, 703): takes bits up to and with the first one equal to `stop`, at most `limit` (unsigned), and gives how
/// many: a unary code's prefix.  Out of bits it waits (INFERRED).  Where the limit or the stream being off ends it, it gives
/// 0 and sets a flag, the bits before that taken (2091, 2092).
fn streamUnary(state: *State, limit: u32, stop: u1) ?u32 {
    const start = state.stream_bit;
    const left = state.stream_left;
    var count: u32 = 0;
    while (count < limit) {
        if (stopped(state, 1)) {
            state.stream_flags |= flag_unary;
            return 0;
        }
        const bit = streamBits(state, 1) orelse {
            state.stream_bit = start;
            state.stream_left = left;
            return null;
        };
        count += 1;
        if (bit == stop) break;
    }
    return count;
}

test "code 0x22 m 3 #3 counts a unary code's bits (2072, kits 702, 703)" {
    for ([_]struct { at: usize, limit: u32, b: u32, want: u32 }{
        .{ .at = 0, .limit = 0, .b = 1, .want = 0 },  .{ .at = 0, .limit = 30, .b = 0, .want = 1 },
        .{ .at = 0, .limit = 30, .b = 1, .want = 4 }, .{ .at = 0, .limit = 30, .b = 2, .want = 1 },
        .{ .at = 0, .limit = 3, .b = 1, .want = 3 },  .{ .at = 8, .limit = 30, .b = 0, .want = 5 },
        .{ .at = 12, .limit = 7, .b = 1, .want = 7 }, .{ .at = 12, .limit = M24, .b = M24, .want = 8 },
    }) |c| {
        var state = State{ .stream_on = true, .stream_bit = c.at };
        defer state.deinit(testing.allocator);
        try state.queueStream(testing.allocator, &.{ 0x12, 0xF0, 0x12 });
        try testing.expectEqual(@as(?u32, c.want), try streamCode22(&state, 3, 3, .{ c.limit, c.b }));
        try testing.expectEqual(c.at + c.want, state.stream_bit);
    }
}

/// A state with the stream on, a history of `size` bytes and `bytes` queued.
fn streamState(size: u16, bytes: []const u8) !State {
    var state = State{ .stream_on = true };
    errdefer state.deinit(testing.allocator);
    state.stream_regs[1] = size;
    try state.queueStream(testing.allocator, bytes);
    return state;
}

test "skipped bytes come back in front of the next packet's, and the position with them (2077, kit 713)" {
    var state = try streamState(0x200, &.{ 0x12, 0x34, 0x56, 0x78 });
    defer state.deinit(testing.allocator);
    _ = streamBits(&state, 8);
    _ = try streamCode22(&state, 0, 2, .{ 3, 0 });
    try state.queueStream(testing.allocator, &.{ 0xFF, 0xAB, 0xCD });
    _ = streamBits(&state, 8);
    _ = try streamCode22(&state, 7, 1, .{ 0, 0 });
    _ = try streamCode22(&state, 6, 1, .{ 2, 0 });
    try testing.expectEqual(@as(?u32, 0xFFF0), try streamCode22(&state, 6, 0, .{ 0, 0 }));
    try testing.expectEqual(@as(?u32, 0x5678), streamBits(&state, 16));
    try testing.expectEqual(@as(?u32, 0xABCD), streamBits(&state, 16));
    try testing.expectEqual(@as(?u32, 16), try streamCode22(&state, 6, 0, .{ 0, 0 }));
}

test "a byte skip drops the bytes put back and not read yet, and keeps the ones it skips (2078, kit 714)" {
    for ([_]u32{ 0, 1 }, [_]u32{ 0x3456, 0xBC }) |skip, want| {
        var state = try streamState(0x200, &.{ 0x12, 0x34, 0x56, 0xAB, 0xBC, 0xCD });
        defer state.deinit(testing.allocator);
        _ = try streamCode22(&state, 0, 2, .{ 3, 0 });
        _ = try streamCode22(&state, 6, 1, .{ 3, 0 });
        _ = streamBits(&state, 8);
        _ = try streamCode22(&state, 0, 2, .{ skip, 0 });
        try testing.expectEqual(@as(?u32, want), streamBits(&state, if (skip == 0) 16 else 8));
        if (skip == 0) continue;
        _ = try streamCode22(&state, 6, 1, .{ 2, 0 });
        try testing.expectEqual(@as(?u32, 0x56AB), streamBits(&state, 16));
        try testing.expectEqual(@as(?u32, 0xCD), streamBits(&state, 8));
    }
}

test "more bytes back than the history holds set flag 8 and move nothing (2077, kits 712, 713)" {
    var state = try streamState(0x10, &.{ 0x12, 0x34 });
    defer state.deinit(testing.allocator);
    _ = try streamCode22(&state, 6, 1, .{ 0x11, 0 });
    try testing.expectEqual(@as(?u32, 8), try streamCode22(&state, 1, 0, .{ 0, 0 }));
    try testing.expectEqual(@as(?u32, 0x12), streamBits(&state, 8));
}

test "a packet can put bytes back many times (2077)" {
    var state = try streamState(0x200, &.{ 0x12, 0x34, 0x56 });
    defer state.deinit(testing.allocator);
    _ = try streamCode22(&state, 0, 2, .{ 2, 0 });
    for (0..1000) |_| {
        _ = try streamCode22(&state, 6, 1, .{ 2, 0 });
        try testing.expectEqual(@as(?u32, 0x1234), streamBits(&state, 16));
    }
    try testing.expectEqual(@as(?u32, 0x56), streamBits(&state, 8));
}

test "code 0x20 under m 4 looks 16 bits ahead, 8 bits wide at most (2074, kit 703)" {
    var state = State{ .stream_on = true };
    defer state.deinit(testing.allocator);
    try state.queueStream(testing.allocator, &.{ 0x12, 0x34, 0x56, 0x78, 0x9A });
    for ([_]usize{ 1, 2, 3, 4, 5, 8, 9, 16 }, [_]u32{ 0, 1, 2, 5, 0xA, 0x56, 0, 0 }) |n, want|
        try testing.expectEqual(@as(?u32, want), code20(&state, 4, n));
    for ([_]u32{ 3, 5, 6, 7 }) |m| try testing.expectEqual(@as(?u32, 0), code20(&state, m, 4));
    try testing.expectEqual(@as(usize, 0), state.stream_bit);
}

/// 1727, 1828 (kit 622): the variable-length decode.  The table is in X at `table`, two 12-bit
/// entries a word, counted from the first word's high half (even: high, odd: low); entry 0 is the
/// root.  An entry with its low two bits clear is a leaf, the symbol above them; else those bits are
/// how many stream bits to take next and entry[11:2] + the code they spell is the next entry.  A table
/// that never reaches a leaf wedges the stream (kits 580, 585): it waits here.  A step the stream can't read ends it with 0
/// and a flag (2092).
pub fn streamVlc(state: *State, table: u32) ?u32 {
    const start = state.stream_bit;
    const left = state.stream_left;
    var entry: u32 = (state.getX(table & 0xFFFF) orelse 0) >> 12 & 0xFFF;
    var steps: u32 = 0;
    while (entry & 3 != 0 and steps < 24) : (steps += 1) {
        if (stopped(state, entry & 3)) {
            state.stream_flags |= flag_symbol;
            return 0;
        }
        const v = streamBits(state, entry & 3) orelse break;
        const at = (entry >> 2) + v;
        const word = state.getX((table +% (at >> 1)) & 0xFFFF) orelse 0;
        entry = (if (at & 1 == 0) word >> 12 else word) & 0xFFF;
    } else if (entry & 3 == 0) return entry >> 2;
    state.stream_bit = start;
    state.stream_left = left;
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

test "stream enable (783): other values leave it off, and an ALU destination beside it refuses" {
    const gpa = std.testing.allocator;
    const sen = [_]u32{ 0xC400000E, 0xE02500C0 };
    for ([_][2]u32{ .{ 1, 8 }, .{ 2, 4 }, .{ 0, 12 } }) |v| {
        var state = State{};
        state.s[12] = v[0];
        state.s[14] = v[1];
        try executeBundle(gpa, &state, &sen);
        try testing.expect(!state.stream_on);
    }
    var state = State{};
    state.s[12] = 1;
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

test "code 0x20 m 2 looks at bits and leaves them, 0 past the last (2060)" {
    const gpa = testing.allocator;
    // s1 <- the next 9 bits.
    const w = [_]u32{0x5 | 0x20 << 5 | 1 << 15 | 8 << 19 | 2 << 23 | 1 << 30};
    for ([_]struct { at: usize, want: u32 }{ .{ .at = 0, .want = 0b000100100 }, .{ .at = 12, .want = 0b010000000 } }) |c| {
        var state = State{ .stream_on = true, .stream_bit = c.at };
        defer state.deinit(gpa);
        try state.stream.appendSlice(gpa, &.{ 0x12, 0x34 });
        try executeBundle(gpa, &state, &w);
        try testing.expectEqual(c.want, state.s[1]);
        try testing.expectEqual(c.at, state.stream_bit);
        try testing.expect(!state.stream_starved);
    }
}

fn liveStream(state: *State) !void {
    state.stream_on = true;
    try state.stream.appendSlice(testing.allocator, &.{ 0x4E, 0xD3, 0x5E, 0xB0, 0xF7, 0xD6 });
    _ = streamBits(state, 5);
}

test "0x22's peeks leave the bits, and only #[1:0] counts (2086)" {
    const Case = struct { m: u32, n: u32, a: u32, want: u32, flags: u32 = 0 };
    for ([_]Case{
        .{ .m = 2, .n = 1, .a = 5, .want = 0x1B },
        .{ .m = 2, .n = 13, .a = 9, .want = 0x1B4 },
        .{ .m = 2, .n = 5, .a = 16, .want = 0xDA6B },
        .{ .m = 2, .n = 1, .a = 17, .want = 0, .flags = 4 },
        .{ .m = 4, .n = 9, .a = 8, .want = 0xD6 },
        .{ .m = 4, .n = 1, .a = 9, .want = 0, .flags = 4 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try liveStream(&state);
        try testing.expectEqual(@as(?u32, c.want), try streamCode22(&state, c.m, c.n, .{ c.a, 3 }));
        try testing.expectEqual(@as(?u32, 5), try streamCode22(&state, 6, 12, .{ 0, 0 }));
        try testing.expectEqual(@as(?u32, c.flags), try streamCode22(&state, 1, 0, .{ 0, 0 }));
    }
}

/// Control register a <- b, through code 0x22.
fn control(state: *State, a: u32, b: u32) !void {
    _ = try streamCode22(state, 2, 2, .{ a, b });
}

test "flags add up, 1 and 0x10 stop every read, and register 0 holds the low six (2087, 2090)" {
    for ([_]u32{ 0x01, 0x10, 0x2A2 }, [_]u32{ 0, 0, 0xDA6B }) |flag, want| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try liveStream(&state);
        _ = try streamCode22(&state, 2, 0, .{ flag, 0 });
        _ = try streamCode22(&state, 2, 0, .{ 0, 0 });
        try testing.expectEqual(flag, state.stream_flags);
        try testing.expectEqual(@as(?u32, want), streamBits(&state, 16));
        try control(&state, 0, 0x7FE4);
        try testing.expectEqual((flag & 0x3C0) | 0x24, state.stream_flags);
        try testing.expectEqual(@as(?u32, 0x24), try streamCode22(&state, 3, 2, .{ 0, 0 }));
        try testing.expect(streamBits(&state, 4).? != 0);
    }
}

test "registers 5 and 4 limit the bits of a read, and a wider one stops the stream (2091, kits 723, 724)" {
    const Case = struct { m: u32, n: u32, a: u32, b: u32 = 0, left: u32, want: u32, flags: u32 = 0, at: usize = 5 };
    for ([_]Case{
        .{ .m = 0, .n = 1, .a = 16, .left = 15, .want = 0, .flags = 1 },
        .{ .m = 0, .n = 1, .a = 16, .left = 16, .want = 0xDA6B, .at = 21 },
        .{ .m = 0, .n = 1, .a = 16, .left = 0x10003, .want = 0xDA6B, .at = 21 },
        .{ .m = 2, .n = 1, .a = 16, .left = 8, .want = 0, .flags = 1 },
        .{ .m = 2, .n = 1, .a = 16, .left = 16, .want = 0xDA6B },
        .{ .m = 4, .n = 1, .a = 8, .left = 20, .want = 0, .flags = 1 },
        .{ .m = 4, .n = 1, .a = 8, .left = 24, .want = 0xD6 },
        .{ .m = 0, .n = 2, .a = 2, .left = 0, .want = 0, .at = 21 },
        .{ .m = 3, .n = 3, .a = 7, .b = 0, .left = 1, .want = 0, .flags = 0x801, .at = 6 },
        .{ .m = 3, .n = 3, .a = 7, .b = 1, .left = 1, .want = 1, .at = 6 },
        .{ .m = 3, .n = 3, .a = 7, .b = 0, .left = 2, .want = 0, .flags = 0x801, .at = 7 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try liveStream(&state);
        try control(&state, 1, 5);
        try control(&state, 5, c.left >> 16);
        try control(&state, 4, c.left);
        try testing.expectEqual(@as(?u32, c.want), try streamCode22(&state, c.m, c.n, .{ c.a, c.b }));
        try testing.expectEqual(c.flags, state.stream_flags);
        try testing.expectEqual(c.at, state.stream_bit);
    }
}

test "with the stream off a read gives 0 and sets a flag, and the bits stay (2092, kit 724)" {
    const Case = struct { m: u32, n: u32, a: u32, flags: u32 };
    for ([_]Case{
        .{ .m = 0, .n = 1, .a = 8, .flags = 0x20 }, .{ .m = 2, .n = 1, .a = 8, .flags = 0x20 },
        .{ .m = 0, .n = 2, .a = 1, .flags = 0x20 }, .{ .m = 3, .n = 3, .a = 7, .flags = 0x820 },
        .{ .m = 2, .n = 0, .a = 2, .flags = 2 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try liveStream(&state);
        try control(&state, 33, 0); // register 1
        try testing.expectEqual(@as(?u32, 0), try streamCode22(&state, c.m, c.n, .{ c.a, 0 }));
        try testing.expectEqual(c.flags, state.stream_flags);
        try control(&state, 1, 4);
        try testing.expectEqual(@as(?u32, 0xDA6B), streamBits(&state, 16));
    }
}

test "register 1 is three switches and reads back, whether it was on or not (2091 to 2093, kit 725)" {
    for ([_]u32{ 0, 1, 4, 5, 6, 7, 0x1C, 0xFFF4 }, [_]u32{ 0, 1, 4, 5, 6, 7, 4, 4 }) |b, want| {
        var state = State{};
        try control(&state, 1, b);
        try testing.expectEqual(@as(?u32, want), try streamCode22(&state, 3, 2, .{ 1, 0 }));
    }
}

test "LSB first, every read takes the low bits first (2093, kit 725)" {
    const Case = struct { m: u32, n: u32, a: u32, b: u32 = 0, want: u32, next: u32 = 0xF69A };
    for ([_]Case{
        .{ .m = 2, .n = 1, .a = 5, .want = 0x1A },
        .{ .m = 2, .n = 1, .a = 16, .want = 0xF69A },
        .{ .m = 4, .n = 1, .a = 8, .want = 0x82 },
        .{ .m = 4, .n = 1, .a = 3, .want = 2 },
        .{ .m = 0, .n = 1, .a = 7, .want = 0x1A, .next = 0x05ED },
        .{ .m = 0, .n = 2, .a = 1, .want = 0, .next = 0x82F6 },
        .{ .m = 3, .n = 3, .a = 7, .b = 0, .want = 1, .next = 0x7B4D },
        .{ .m = 3, .n = 3, .a = 7, .b = 1, .want = 2, .next = 0xBDA6 },
        .{ .m = 7, .n = 1, .a = 0, .want = 0, .next = 0xD34E },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try control(&state, 1, 6);
        try state.stream.appendSlice(testing.allocator, &.{ 0x4E, 0xD3, 0x5E, 0xB0, 0xF7, 0xD6 });
        _ = streamBits(&state, 5);
        try testing.expectEqual(@as(?u32, c.want), try streamCode22(&state, c.m, c.n, .{ c.a, c.b }));
        try testing.expectEqual(@as(?u32, c.next), streamBits(&state, 16));
    }
}

test "a change of order leaves the 64 bits the chip holds in the old one (2141, kits 715, 725)" {
    var state = try streamState(0, &.{ 0x4E, 0xD3, 0x5E, 0xB0, 0xF7, 0xD6, 0xED, 0x48, 0xB5, 0x7B, 0x9C });
    defer state.deinit(testing.allocator);
    _ = streamBits(&state, 5);
    try control(&state, 1, 6);
    // bits 5 to 20 high bit first, the value reversed
    try testing.expectEqual(@as(?u32, 0xD65B), streamBits(&state, 16));
    try testing.expectEqual(@as(?u32, 0x786B), streamBits(&state, 16));
    state.stream_bit = 64;
    try testing.expectEqual(@as(?u32, 0x7BB5), streamBits(&state, 16));
}

test "changing the order there and back between reads changes nothing (2141, kit 723)" {
    var state = try streamState(0, &.{ 0x4E, 0xD3, 0x5E, 0xB0, 0xF7, 0xD6, 0xED, 0x48 });
    defer state.deinit(testing.allocator);
    _ = streamBits(&state, 5);
    try control(&state, 1, 6);
    try control(&state, 1, 4);
    try testing.expectEqual(@as(?u32, 0xDA6B), streamBits(&state, 16));
    try testing.expectError(RunError.UnknownForm, control(&state, 1, 6));
}

test "putting bytes back goes to the byte's first bit, for 0 bytes too (2094, kit 724)" {
    for ([_]u32{ 0, 1 }, [_]u32{ 0x56, 0x34 }, [_]u32{ 16, 8 }) |count, want, at| {
        var state = try streamState(0x10, &.{ 0x12, 0x34, 0x56 });
        defer state.deinit(testing.allocator);
        _ = try streamCode22(&state, 0, 2, .{ 2, 0 });
        state.stream_skipped = 0;
        _ = streamBits(&state, 5);
        _ = try streamCode22(&state, 6, 1, .{ count, 0 });
        try testing.expectEqual(@as(?u32, at), try streamCode22(&state, 6, 0, .{ 0, 0 }));
        try testing.expectEqual(@as(?u32, want), streamBits(&state, 8));
    }
}

test "control registers past 5 take nothing, and 6 to 21 set a flag (2087, 2092)" {
    for ([_]u32{ 6, 21, 22, 31, 63 }, [_]u32{ 0x80, 0x80, 0, 0, 0 }) |a, flags| {
        var state = State{};
        try control(&state, a, 9);
        try testing.expectEqual(flags, state.stream_flags);
        try testing.expectEqual(@as(u24, 0), state.stream_left);
    }
}

test "the position waits after a byte skip past the last queued byte, a negative one too (2136, kit 623)" {
    for ([_]struct { a: u32, waits: bool }{ .{ .a = 4, .waits = false }, .{ .a = 5, .waits = true }, .{ .a = 0xFFFFFF, .waits = true } }) |c| {
        var state = State{ .stream_on = true };
        defer state.deinit(testing.allocator);
        try state.stream.appendSlice(testing.allocator, &.{ 1, 2, 3, 4 });
        try testing.expect(try streamCode22(&state, 0, 2, .{ c.a, 0 }) != null);
        try testing.expect(!state.stream_starved);
        const got = try streamCode22(&state, 6, 0, .{ 0, 0 });
        try testing.expectEqual(c.waits, got == null);
        try testing.expectEqual(c.waits, state.stream_starved);
    }
}

test "code 0x22 under m 3 #0 clears the error flags its a names, and reads go on (2138, kit 716)" {
    for ([_]struct { a: u32, flags: u32, read: u32 }{
        .{ .a = 0, .flags = 1, .read = 0 }, .{ .a = 2, .flags = 1, .read = 0 },
        .{ .a = 8, .flags = 1, .read = 0 }, .{ .a = 1, .flags = 0, .read = 0xA5 },
    }) |c| {
        var state = State{ .stream_on = true, .stream_flags = 1 };
        defer state.deinit(testing.allocator);
        try state.stream.appendSlice(testing.allocator, &.{ 0xA5, 0, 0 });
        _ = try streamCode22(&state, 3, 0, .{ c.a, 0 });
        try testing.expectEqual(c.flags, state.stream_flags);
        try testing.expectEqual(@as(?u32, c.read), streamBits(&state, 8));
    }
}

test "a length the host gave limits reads with the program's switch off (2091, kit 723)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.stream.appendSlice(testing.allocator, &.{ 0xA5, 0x5A });
    state.limitStream();
    try streamControl(&state, 1, 4);
    try testing.expectEqual(@as(?u32, 0xA5), streamBits(&state, 8));
    try testing.expectEqual(@as(u32, 8), state.stream_left);
    try streamControl(&state, 4, 0);
    try testing.expectEqual(@as(?u32, 0), streamBits(&state, 8));
    try testing.expectEqual(@as(u32, 1), state.stream_flags);
}

test "an odd a under code 0x22 m 4 #0 stops the stream (2139, kits 721, 722)" {
    var state = try streamState(0, &.{ 0xA5, 0x5A, 0x12, 0x34 });
    defer state.deinit(testing.allocator);
    try testing.expectEqual(@as(?u32, 0), try streamCode22(&state, 4, 0, .{ 16, 0 }));
    try testing.expectEqual(@as(?u32, 0xA), streamBits(&state, 4));
    try testing.expectEqual(@as(?u32, 0), try streamCode22(&state, 4, 0, .{ 5, 0 }));
    try testing.expectEqual(@as(u32, 0x40), state.stream_flags);
    try testing.expectEqual(@as(?u32, 0), try streamCode22(&state, 6, 0, .{ 0, 0 }));
    try testing.expectEqual(@as(?u32, 0), streamBits(&state, 8));
}

test "control registers 6 to 9, 13 and 14 show the input (2140, kit 691)" {
    var state = try streamState(0, &.{ 0x87, 0x35, 0x44, 0xE2, 0xEC, 0x23, 0xB9, 0xC7 });
    defer state.deinit(testing.allocator);
    _ = streamBits(&state, 5);
    for ([_][2]u32{ .{ 6, 0x8735 }, .{ 7, 0x44E2 }, .{ 9, 0xB9C7 }, .{ 13, 8 }, .{ 14, 5 } }) |c| {
        try testing.expectEqual(c[1], try streamStatus(&state, c[0]));
    }
    _ = streamBits(&state, 11);
    try testing.expectError(RunError.UnknownForm, streamStatus(&state, 6));
}

test "code 0x22 m 7 #2 raises flag 0x80 for a from 2 to 6, 0x200 for a[4:0] = 0 and an odd b (2201, kit 824)" {
    var state = try streamState(0, &.{0xA5});
    defer state.deinit(testing.allocator);
    for ([_][3]u32{ .{ 2, 0, 0x80 }, .{ 6, 7, 0x80 }, .{ 7, 1, 0 }, .{ 0, 1, 0x200 }, .{ 0, 4, 0 }, .{ 32, 1, 0x200 }, .{ 34, 1, 0 }, .{ 0x100, 1, 0x200 }, .{ 16, 1, 0 } }) |c| {
        state.stream_flags = 0;
        _ = try streamCode22(&state, 7, 2, .{ c[0], c[1] });
        try testing.expectEqual(c[2], state.stream_flags);
    }
}

test "code 0x21's m picks the read (2202, kits 767, 768)" {
    for ([_][3]u32{ .{ 0, 2, 5 }, .{ 1, 2, 0 }, .{ 2, 0xA, 0 }, .{ 3, 0, 0 }, .{ 4, 0x38, 0 }, .{ 5, 4, 4 }, .{ 6, 0, 0 }, .{ 7, 0, 0 } }) |c| {
        var state = try streamState(0, &.{ 0x12, 0x34, 0x56, 0x78 });
        defer state.deinit(testing.allocator);
        try state.putX(testing.allocator, 5, 0x0E0005);
        try testing.expectEqual(@as(?u32, c[1]), try streamCode21(&state, c[0], .{ 5, 1 }));
        try testing.expectEqual(@as(usize, c[2]), state.stream_bit);
    }
}
