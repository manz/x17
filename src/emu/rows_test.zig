//! Single instructions as an iPod runs them (kit 696): each row's word on one of two register frames, and every register it
//! changes.  All the others must keep the frame's value.

const std = @import("std");
const testing = std.testing;

const executeBundle = @import("bundle.zig").executeBundle;
const State = @import("state.zig").State;

const Frame = enum { a, c };
const Row = struct { frame: Frame, w: []const u32, want: []const u8 };

/// Frame c's s: 24-bit words of both signs but for s13 and s14.
const big = [16]u32{ 0, 0x5A3C71, 0xC1E54B, 0x2B7D19, 0xE90A37, 0x73F2A5, 0x9D4683, 0x0C5B6F, 0xF7812D, 0x46E9D3, 0xB2370F, 0x18C4E7, 0x8F5DA1, 0, 0x711, 0x61B80B };

/// Register `k` of `file` before the row's word.
fn seed(frame: Frame, file: u8, k: u32) u32 {
    const first = frame == .a;
    return switch (file) {
        's' => if (first) 0x100 * k + 0x23 else big[k],
        'e' => if (first) 0x1000 + 0x10 * k else 0x800 + 0x20 * k,
        'R' => if (first) 0x3000 + k else 0x1100 + 0x11 * k,
        'A' => if (first) 0x200 + 0x10 * k else 0x100 + 8 * k,
        'Y' => (if (first) @as(u32, 0xA00) else 0xD00) + k,
        'X' => 0xE0000 + k,
        else => @intFromBool(!first),
    };
}

fn framed(frame: Frame) !State {
    var state = State{};
    errdefer state.deinit(testing.allocator);
    for (1..16) |i| {
        const k: u32 = @intCast(i);
        state.s[k] = seed(frame, 's', k);
        state.e[k] = seed(frame, 'e', k);
        state.r[k] = seed(frame, 'R', k);
        state.p[k] = @intCast(seed(frame, 'p', k));
        state.setA(k, seed(frame, 'A', k));
        try state.putY(testing.allocator, state.e[k], seed(frame, 'Y', k));
        try state.putX(testing.allocator, seed(frame, 'A', k), seed(frame, 'X', k));
    }
    return state;
}

/// What the row wants in the register: its own entry, else the frame's value.
fn wanted(row: Row, file: u8, k: u32) !u32 {
    var it = std.mem.tokenizeScalar(u8, row.want, ' ');
    while (it.next()) |entry| {
        const eq = std.mem.indexOfScalar(u8, entry, '=').?;
        if (entry[0] == file and try std.fmt.parseInt(u32, entry[1..eq], 10) == k) return std.fmt.parseInt(u32, entry[eq + 1 ..], 16);
    }
    return seed(row.frame, file, k);
}

/// e1, s13 and s14 are not in the kit's readout.
fn hidden(file: u8, k: u32) bool {
    return (file == 'e' and k == 1) or (file == 's' and (k == 13 or k == 14));
}

test "kit 696's words change the registers they change on an iPod" {
    for (rows) |row| {
        var state = try framed(row.frame);
        defer state.deinit(testing.allocator);
        executeBundle(testing.allocator, &state, row.w) catch |e| {
            std.debug.print("{any}: {s}\n", .{ row.w, @errorName(e) });
            return e;
        };
        for ("seRAp") |file| for (1..16) |i| {
            const k: u32 = @intCast(i);
            if (hidden(file, k)) continue;
            const got: u32 = switch (file) {
                's' => state.s[k],
                'e' => state.e[k],
                'R' => state.r[k],
                'A' => state.a[k],
                else => state.p[k],
            };
            testing.expectEqual(try wanted(row, file, k), got) catch |e| {
                std.debug.print("{any} frame {t}: {c}{d}\n", .{ row.w, row.frame, file, k });
                return e;
            };
        };
    }
}

const rows = [_]Row{
    .{ .frame = .a, .w = &.{ 0x00000016, 0x15640000, 0xC0310250 }, .want = "s6=1162c9" },
    .{ .frame = .c, .w = &.{ 0x00000016, 0x15640000, 0xC0310250 }, .want = "s6=fd192f" },
    .{ .frame = .c, .w = &.{ 0x000000F7, 0x63835280, 0xF4060000 }, .want = "s3=800000 s5=0 p3=0" },
    .{ .frame = .a, .w = &.{ 0x00000216, 0x91705018, 0x62002041 }, .want = "s1=fffedd s8=1030" },
    .{ .frame = .a, .w = &.{ 0x00000502, 0x00002028, 0x00001B52, 0x00000000, 0x200428C0, 0x80024350 }, .want = "s1=b93b92 s8=e0002 e5=823" },
    .{ .frame = .c, .w = &.{ 0x00000502, 0x00002028, 0x00001B52, 0x00000000, 0x200428C0, 0x80024350 }, .want = "s1=3410ba s8=e0002 e5=4" },
    .{ .frame = .a, .w = &.{ 0x00000C02, 0x40000030, 0x00000001, 0x00000000, 0x00021010, 0xC002060C }, .want = "s2=1 e6=1" },
    .{ .frame = .c, .w = &.{ 0x00000C02, 0x40000030, 0x00000001, 0x00000000, 0x00021010, 0xC002060C }, .want = "s2=1 e6=1" },
    .{ .frame = .a, .w = &.{ 0x00004002, 0xE0000068, 0x00000000, 0x38000000, 0x00021038, 0x00000E00 }, .want = "s7=8 e13=1070" },
    .{ .frame = .c, .w = &.{ 0x00004002, 0xE0000068, 0x00000000, 0x38000000, 0x00021038, 0x00000E00 }, .want = "s7=8 e13=8e0" },
    .{ .frame = .a, .w = &.{ 0x00004502, 0x00022010, 0x0600404C, 0x00000001, 0x3400F310, 0x80620150 }, .want = "s2=8 s6=d1cc9 e2=d23 p2=1" },
    .{ .frame = .c, .w = &.{ 0x00004502, 0x00022010, 0x0600404C, 0x00000001, 0x3400F310, 0x80620150 }, .want = "s2=8 s6=e9d761 e2=4" },
    .{ .frame = .a, .w = &.{ 0x00008502, 0x00000010, 0x06006000, 0x00000002, 0x1C00F038, 0x80620150 }, .want = "s7=10 e2=723 p3=1" },
    .{ .frame = .c, .w = &.{ 0x00008502, 0x00000010, 0x06006000, 0x00000002, 0x1C00F038, 0x80620150 }, .want = "s7=10 e2=5b6f" },
    .{ .frame = .a, .w = &.{ 0x00040416, 0x00540001, 0xC01100EA }, .want = "s5=24a8c9 A2=2020" },
    .{ .frame = .c, .w = &.{ 0x00040416, 0x00540001, 0xC01100EA }, .want = "s5=42dc8b A2=2020" },
    .{ .frame = .a, .w = &.{ 0x00040416, 0x00940001, 0xC0110052 }, .want = "s9=1385c9 A2=2020" },
    .{ .frame = .c, .w = &.{ 0x00040416, 0x00940001, 0xC0110052 }, .want = "s9=33fd1 A2=2020" },
    .{ .frame = .a, .w = &.{ 0x00040896, 0x00A40001, 0xC01101D4 }, .want = "s10=8f4cc9 A2=2044" },
    .{ .frame = .c, .w = &.{ 0x00040896, 0x00A40001, 0xC01101D4 }, .want = "s10=5710ff A2=2044" },
    .{ .frame = .a, .w = &.{ 0x001801D6, 0x0002A280, 0xA0A60640 }, .want = "s1=a05" },
    .{ .frame = .c, .w = &.{ 0x001801D6, 0x0002A280, 0xA0A60640 }, .want = "s1=d05" },
    .{ .frame = .a, .w = &.{ 0x001801D6, 0x0002A2A0, 0xA0AA0840 }, .want = "s1=a05" },
    .{ .frame = .c, .w = &.{ 0x001801D6, 0x0002A2A0, 0xA0AA0840 }, .want = "s1=d05" },
    .{ .frame = .a, .w = &.{ 0x002001D6, 0x0002A680, 0xA0680440 }, .want = "s3=a03" },
    .{ .frame = .c, .w = &.{ 0x002001D6, 0x0002A680, 0xA0680440 }, .want = "s3=d03" },
    .{ .frame = .a, .w = &.{ 0x002001D6, 0x01002D20, 0xA14C8F00 }, .want = "s6=1 e4=10a0 R4=10a0" },
    .{ .frame = .a, .w = &.{ 0x00800036, 0x36006000, 0x00004638 }, .want = "s3=e0003 s4=1" },
    .{ .frame = .c, .w = &.{ 0x00C68976, 0x1C042000, 0xA46A6100 }, .want = "R3=f74f p5=0" },
    .{ .frame = .a, .w = &.{ 0x02041150, 0x20004001 }, .want = "A1=208a" },
    .{ .frame = .c, .w = &.{ 0x02041150, 0x20004001 }, .want = "A1=208a" },
    .{ .frame = .a, .w = &.{ 0x083B89F0, 0x88044000 }, .want = "s7=346 p4=1" },
    .{ .frame = .c, .w = &.{ 0x083B89F0, 0x88044000 }, .want = "s7=1c21bc p4=0" },
    .{ .frame = .c, .w = &.{ 0x08B88970, 0x86004000 }, .want = "s1=67a8da" },
    .{ .frame = .a, .w = &.{ 0x090481F7, 0x10002001, 0xD2010040 }, .want = "A2=221" },
    .{ .frame = .c, .w = &.{ 0x090481F7, 0x10002001, 0xD2010040 }, .want = "A2=111" },
    .{ .frame = .a, .w = &.{ 0x09380177, 0x10002011, 0xCA0100C0 }, .want = "e3=100f A2=221 p1=1" },
    .{ .frame = .c, .w = &.{ 0x09380177, 0x10002011, 0xCA0100C0 }, .want = "e3=81f A2=111" },
    .{ .frame = .c, .w = &.{ 0x0D42A8F0, 0x86004000 }, .want = "s5=7fffff p3=0" },
    .{ .frame = .a, .w = &.{ 0x10B90977, 0x00002022, 0xC4000000 }, .want = "s2=100 A4=241 p2=1" },
    .{ .frame = .c, .w = &.{ 0x10B90977, 0x00002022, 0xC4000000 }, .want = "s2=67a8da A4=121" },
    .{ .frame = .a, .w = &.{ 0x18DFB2B8, 0x05F83022, 0x00000A00, 0x2DB01058 }, .want = "s4=f23 e6=fd95" },
    .{ .frame = .c, .w = &.{ 0x18DFB2B8, 0x05F83022, 0x00000A00, 0x2DB01058 }, .want = "s4=f9cef7 e6=fd95 p6=0" },
    .{ .frame = .a, .w = &.{ 0x1AA00018, 0x00010000, 0x000082E8, 0x61A00805 }, .want = "s5=1 p2=1" },
    .{ .frame = .c, .w = &.{ 0x1AA00018, 0x00010000, 0x000082E8, 0x61A00805 }, .want = "s5=1" },
    .{ .frame = .a, .w = &.{ 0x1AE41238, 0x00010001, 0x000042DC, 0x61A0100D }, .want = "s7=1 A2=2091 p1=1" },
    .{ .frame = .c, .w = &.{ 0x1AE41238, 0x00010001, 0x000042DC, 0x61A0100D }, .want = "s7=1 A2=2091" },
    .{ .frame = .c, .w = &.{ 0x1C000018, 0x40000731, 0x00028004, 0x00010180 }, .want = "A2=111 p3=0" },
    .{ .frame = .a, .w = &.{ 0x1C0411B8, 0x00000001, 0xB944A000, 0xC6028005 }, .want = "s9=e0002 A2=208d" },
    .{ .frame = .c, .w = &.{ 0x1C0411B8, 0x00000001, 0xB944A000, 0xC6028005 }, .want = "s9=e0002 A2=208d" },
    .{ .frame = .a, .w = &.{ 0x1C3909F0, 0x90044000 }, .want = "s2=846 p8=1" },
    .{ .frame = .c, .w = &.{ 0x1C3909F0, 0x90044000 }, .want = "s2=6697e0 p8=0" },
    .{ .frame = .a, .w = &.{ 0x1D200016, 0x0074A8A0, 0x4A000000 }, .want = "s8=fffb00 s9=0 e7=0" },
    .{ .frame = .c, .w = &.{ 0x1D200016, 0x0074A8A0, 0x4A000000 }, .want = "s8=c1bb96 s9=0 e7=0" },
    .{ .frame = .a, .w = &.{ 0x1D400056, 0x8064A1A0, 0x42060680 }, .want = "s1=fff700 s10=2 e6=2 p3=1" },
    .{ .frame = .c, .w = &.{ 0x1D400056, 0x8064A1A0, 0x42060680 }, .want = "s1=a80562 s10=2 e6=2" },
    .{ .frame = .c, .w = &.{ 0x1E000016, 0xC0040330, 0x4A040600 }, .want = "s3=7fffff p2=0" },
    .{ .frame = .a, .w = &.{ 0x1EA00318, 0x00016602, 0x218080D8, 0x60000009 }, .want = "s5=18 A4=18" },
    .{ .frame = .a, .w = &.{ 0x20008456, 0x26007580, 0x60002040 }, .want = "s6=0 s8=2ff4" },
    .{ .frame = .c, .w = &.{ 0x20008456, 0x26007580, 0x60002040 }, .want = "s6=0 s8=1134" },
    .{ .frame = .a, .w = &.{ 0x243889F0, 0x88064000 }, .want = "s1=a46 p4=1" },
    .{ .frame = .c, .w = &.{ 0x243889F0, 0x88064000 }, .want = "s1=7fffff p4=0" },
    .{ .frame = .a, .w = &.{ 0x243889F0, 0x88084000 }, .want = "s1=a46 p4=1" },
    .{ .frame = .c, .w = &.{ 0x243889F0, 0x88084000 }, .want = "s1=7fffff p4=0" },
    .{ .frame = .c, .w = &.{ 0x2544C0F0, 0x86004000 }, .want = "s9=0" },
    .{ .frame = .c, .w = &.{ 0x354140F0, 0x84004000 }, .want = "s2=0" },
    .{ .frame = .a, .w = &.{ 0x3EA00010, 0xEE963498 }, .want = "s3=723 s5=a07" },
    .{ .frame = .c, .w = &.{ 0x3EA00010, 0xEE963498 }, .want = "s3=7bffbd s5=d07" },
    .{ .frame = .a, .w = &.{ 0x3F200016, 0x08056192, 0x42000000 }, .want = "s1=923 s9=0 A4=241" },
    .{ .frame = .c, .w = &.{ 0x3F200016, 0x08056192, 0x42000000 }, .want = "s1=5efdf3 s9=0 A4=121" },
    .{ .frame = .a, .w = &.{ 0x41600034, 0x32003DB8 }, .want = "s11=1" },
    .{ .frame = .c, .w = &.{ 0x41600034, 0x32003DB8 }, .want = "s11=1 p7=0" },
    .{ .frame = .a, .w = &.{ 0x43038451, 0x84000008 }, .want = "s1=e0001 s7=0" },
    .{ .frame = .c, .w = &.{ 0x43038451, 0x84000008 }, .want = "s1=e0001 s7=0" },
    .{ .frame = .a, .w = &.{ 0x44DFB076, 0x007610B0, 0xE0D60000 }, .want = "s6=a06 e7=fd83" },
    .{ .frame = .c, .w = &.{ 0x44DFB076, 0x007610B0, 0xE0D60000 }, .want = "s6=d06 e7=fd83" },
    .{ .frame = .a, .w = &.{0x578298E5}, .want = "s5=0" },
    .{ .frame = .c, .w = &.{0x578298E5}, .want = "s5=0" },
    .{ .frame = .a, .w = &.{ 0x800000F6, 0x87885101, 0x7A002102 }, .want = "s7=7fffff e3=1051" },
    .{ .frame = .c, .w = &.{ 0x800000F6, 0x87885101, 0x7A002102 }, .want = "s7=0 e3=8a1" },
    .{ .frame = .a, .w = &.{ 0x86C411B6, 0x00052500, 0xEAE60020 }, .want = "s5=148 s6=a07 A1=208d" },
    .{ .frame = .c, .w = &.{ 0x86C411B6, 0x00052500, 0xEAE60020 }, .want = "s5=1cfca9 s6=d07 A1=208d" },
    .{ .frame = .a, .w = &.{ 0x9C0411F6, 0x00840420, 0xC8110114 }, .want = "s4=646 s8=527ac9 A1=208f" },
    .{ .frame = .c, .w = &.{ 0x9C0411F6, 0x00840420, 0xC8110114 }, .want = "s4=aaef82 s8=8b3ca3 A1=208f" },
    .{ .frame = .a, .w = &.{ 0xA3E0048F, 0x22026A00 }, .want = "s15=1010 e5=24 p1=1" },
    .{ .frame = .c, .w = &.{ 0xA3E0048F, 0x22026A00 }, .want = "s15=820 e5=24" },
    .{ .frame = .a, .w = &.{ 0xBE0411D6, 0x140504A0, 0xD3400200 }, .want = "s4=b23 A1=208e" },
    .{ .frame = .c, .w = &.{ 0xBE0411D6, 0x140504A0, 0xD3400200 }, .want = "s4=f6ffdf A1=208e" },
};
