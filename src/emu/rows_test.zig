//! Single instructions as an iPod runs them (kit 696): each row's word on one of two register frames, and every register it
//! changes.  All the others must keep the frame's value.

const std = @import("std");
const testing = std.testing;

const executeBundle = @import("bundle.zig").executeBundle;
const State = @import("state.zig").State;

/// n is a with every Y word negative.
const Frame = enum { a, c, n };
const Row = struct { frame: Frame, w: []const u32, want: []const u8 };

/// Frame c's s: 24-bit words of both signs but for s13 and s14.
const big = [16]u32{ 0, 0x5A3C71, 0xC1E54B, 0x2B7D19, 0xE90A37, 0x73F2A5, 0x9D4683, 0x0C5B6F, 0xF7812D, 0x46E9D3, 0xB2370F, 0x18C4E7, 0x8F5DA1, 0, 0x711, 0x61B80B };

/// Register `k` of `file` before the row's word.
fn seed(frame: Frame, file: u8, k: u32) u32 {
    const first = frame != .c;
    return switch (file) {
        's' => if (first) 0x100 * k + 0x23 else big[k],
        'e' => if (first) 0x1000 + 0x10 * k else 0x800 + 0x20 * k,
        'R' => if (first) 0x3000 + k else 0x1100 + 0x11 * k,
        'A' => if (first) 0x200 + 0x10 * k else 0x100 + 8 * k,
        'Y' => @as(u32, switch (frame) {
            .a => 0xA00,
            .c => 0xD00,
            .n => 0xFA00,
        }) + k,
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
    try expectRows(&rows);
}

test "each load's sign on a Y word with bit 15 set (2103, 2105, kit 731)" {
    try expectRows(&signed_loads);
}

fn expectRows(list: []const Row) !void {
    for (list) |row| {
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
                'A' => state.readA(k),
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
    .{ .frame = .c, .w = &.{ 0x00000162, 0x0000A210, 0x00006890, 0x10000000, 0x44882810, 0x00004A58 }, .want = "s1=985726 s2=e0004 s4=1861c e2=83f" },
    .{ .frame = .a, .w = &.{ 0x00000216, 0x91705018, 0x62002041 }, .want = "s1=fffedd s8=1030" },
    .{ .frame = .a, .w = &.{ 0x00000502, 0x00000010, 0x000A0000, 0x00002068, 0x04022848, 0x80024350 }, .want = "s9=e0001 e2=123 A5=281 A8=4b1" },
    .{ .frame = .c, .w = &.{ 0x00000502, 0x00000010, 0x000A0000, 0x00002068, 0x04022848, 0x80024350 }, .want = "s9=e0001 e2=3c71 A5=141 A8=259" },
    .{ .frame = .a, .w = &.{ 0x00000502, 0x00000030, 0x00482000, 0x03002865, 0x18004002, 0x80020950 }, .want = "e4=105f e6=623 A4=24f A10=47f p1=1" },
    .{ .frame = .c, .w = &.{ 0x00000502, 0x00000030, 0x00482000, 0x03002865, 0x18004002, 0x80020950 }, .want = "e4=8bf e6=4 A4=127 A10=23f" },
    .{ .frame = .a, .w = &.{ 0x00000502, 0x00002028, 0x00001B52, 0x00000000, 0x200428C0, 0x80024350 }, .want = "s1=b93b92 s8=e0002 e5=823" },
    .{ .frame = .c, .w = &.{ 0x00000502, 0x00002028, 0x00001B52, 0x00000000, 0x200428C0, 0x80024350 }, .want = "s1=3410ba s8=e0002 e5=4" },
    .{ .frame = .a, .w = &.{ 0x00000502, 0xC0000008, 0x000C4000, 0x80800000, 0x240A701A, 0x80060F50 }, .want = "s3=0 e5=100f A6=923 p2=1" },
    .{ .frame = .c, .w = &.{ 0x00000502, 0xC0000008, 0x000C4000, 0x80800000, 0x240A701A, 0x80060F50 }, .want = "s3=0 e5=81f A6=e9d3" },
    .{ .frame = .a, .w = &.{ 0x00000C02, 0x40000030, 0x00000001, 0x00000000, 0x00021010, 0xC002060C }, .want = "s2=1 e6=1" },
    .{ .frame = .c, .w = &.{ 0x00000C02, 0x40000030, 0x00000001, 0x00000000, 0x00021010, 0xC002060C }, .want = "s2=1 e6=1" },
    .{ .frame = .a, .w = &.{ 0x00004002, 0x40000068, 0x00000000, 0x38000000, 0x00041010, 0x00000E00 }, .want = "s2=8 e13=1070" },
    .{ .frame = .c, .w = &.{ 0x00004002, 0x40000068, 0x00000000, 0x38000000, 0x00041010, 0x00000E00 }, .want = "s2=8 e13=8e0" },
    .{ .frame = .a, .w = &.{ 0x00004002, 0xE0000068, 0x00000000, 0x38000000, 0x00021038, 0x00000E00 }, .want = "s7=8 e13=1070" },
    .{ .frame = .c, .w = &.{ 0x00004002, 0xE0000068, 0x00000000, 0x38000000, 0x00021038, 0x00000E00 }, .want = "s7=8 e13=8e0" },
    .{ .frame = .a, .w = &.{ 0x00004502, 0x00022010, 0x0600404C, 0x00000001, 0x3400F310, 0x80620150 }, .want = "s2=8 s6=d1cc9 e2=d23 p2=1" },
    .{ .frame = .c, .w = &.{ 0x00004502, 0x00022010, 0x0600404C, 0x00000001, 0x3400F310, 0x80620150 }, .want = "s2=8 s6=e9d761 e2=4" },
    .{ .frame = .a, .w = &.{ 0x000048A0, 0x03862088, 0x00000254, 0x20300003, 0x31200000, 0x16200008, 0x28000230 }, .want = "s2=1162c9 s3=2 A3=9" },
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
    .{ .frame = .c, .w = &.{ 0x01200460, 0x0002A008, 0x08004008, 0x006000C0, 0x20100040, 0xD6000010, 0x6373702A }, .want = "s2=c5b6f s3=ef3a99 s7=d02 A6=12f" },
    .{ .frame = .c, .w = &.{ 0x01200460, 0x0002A018, 0x08004008, 0x007000E0, 0x30100040, 0xD6000010, 0x6848204A }, .want = "s2=d02 s8=346b4 e3=2400 A7=137" },
    .{ .frame = .a, .w = &.{ 0x014480F7, 0x800E8200, 0x8E040338 }, .want = "s10=e02e e3=2407 e4=103f p1=1" },
    .{ .frame = .c, .w = &.{ 0x014480F7, 0x800E8200, 0x8E040338 }, .want = "s10=f73e e3=2407 e4=87f" },
    .{ .frame = .a, .w = &.{ 0x02041150, 0x20004001 }, .want = "A1=208a" },
    .{ .frame = .c, .w = &.{ 0x02041150, 0x20004001 }, .want = "A1=208a" },
    .{ .frame = .a, .w = &.{ 0x040003E0, 0x00032800, 0xC0004008, 0x20000020, 0x02010000, 0xEC000001, 0xB700280C }, .want = "s2=8000 s8=4f82ec R1=d p1=1" },
    .{ .frame = .c, .w = &.{ 0x040003E0, 0x00032800, 0xC0004008, 0x20000020, 0x02010000, 0xEC000001, 0xB700280C }, .want = "s2=8000 s8=86fe56 R1=1" },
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
    .{ .frame = .a, .w = &.{ 0x128003F0, 0x80204000 }, .want = "R1=c" },
    .{ .frame = .c, .w = &.{ 0x128003F0, 0x80204000 }, .want = "R1=2" },
    .{ .frame = .a, .w = &.{ 0x131FFFF8, 0x82365000, 0x00015002, 0x80EAF800 }, .want = "s2=126 s5=300 s7=ffff00 s8=ffff" },
    .{ .frame = .c, .w = &.{ 0x131FFFF8, 0x82365000, 0x00015002, 0x80EAF800 }, .want = "s2=5a3c74 s5=b20d5a s7=14da41 s8=ffff" },
    .{ .frame = .a, .w = &.{ 0x18DFB2B8, 0x05F83022, 0x00000A00, 0x2DB01058 }, .want = "s4=f23 e6=fd95" },
    .{ .frame = .c, .w = &.{ 0x18DFB2B8, 0x05F83022, 0x00000A00, 0x2DB01058 }, .want = "s4=f9cef7 e6=fd95 p6=0" },
    .{ .frame = .c, .w = &.{ 0x1A000018, 0xE0008080, 0x07004A38, 0xC1341419 }, .want = "s5=3ee433 s7=4802b6" },
    .{ .frame = .a, .w = &.{ 0x1AA00018, 0x00010000, 0x000082E8, 0x61A00805 }, .want = "s5=1 p2=1" },
    .{ .frame = .c, .w = &.{ 0x1AA00018, 0x00010000, 0x000082E8, 0x61A00805 }, .want = "s5=1" },
    .{ .frame = .a, .w = &.{ 0x1AE41238, 0x00010001, 0x000042DC, 0x61A0100D }, .want = "s7=1 A2=2091 p1=1" },
    .{ .frame = .c, .w = &.{ 0x1AE41238, 0x00010001, 0x000042DC, 0x61A0100D }, .want = "s7=1 A2=2091" },
    .{ .frame = .a, .w = &.{ 0x1C000016, 0x82C60E00, 0xD403DC6E }, .want = "s7=422 s12=d33c91" },
    .{ .frame = .c, .w = &.{ 0x1C000016, 0x82C60E00, 0xD403DC6E }, .want = "s7=e4d76c s12=c3a39d" },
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
    .{ .frame = .a, .w = &.{ 0x1E000018, 0x04248223, 0x32173000, 0xE4130040 }, .want = "s2=500 s3=d6792 e2=101f A6=25f" },
    .{ .frame = .c, .w = &.{ 0x1E000018, 0x04248223, 0x32173000, 0xE4130040 }, .want = "s2=4a7624 s3=fc06a6 e2=83f A6=12f" },
    .{ .frame = .a, .w = &.{ 0x1EA00318, 0x00016602, 0x218080D8, 0x60000009 }, .want = "s5=18 A4=18" },
    .{ .frame = .c, .w = &.{ 0x1F400018, 0xC0016200, 0x000060AE, 0xC0B4CA09 }, .want = "s2=5a3c71 s10=0 p3=0" },
    .{ .frame = .a, .w = &.{ 0x20008456, 0x26007580, 0x60002040 }, .want = "s6=0 s8=2ff4" },
    .{ .frame = .c, .w = &.{ 0x20008456, 0x26007580, 0x60002040 }, .want = "s6=0 s8=1134" },
    .{ .frame = .a, .w = &.{ 0x2024C58F, 0x20040200 }, .want = "s1=1020" },
    .{ .frame = .c, .w = &.{ 0x2024C58F, 0x20040200 }, .want = "s1=840" },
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
    .{ .frame = .a, .w = &.{0x40000288}, .want = "" },
    .{ .frame = .c, .w = &.{0x40000288}, .want = "" },
    .{ .frame = .a, .w = &.{ 0x41600034, 0x32003DB8 }, .want = "s11=1" },
    .{ .frame = .c, .w = &.{ 0x41600034, 0x32003DB8 }, .want = "s11=1 p7=0" },
    .{ .frame = .a, .w = &.{ 0x42E00014, 0x32410198 }, .want = "s7=0 A1=a02" },
    .{ .frame = .c, .w = &.{ 0x42E00014, 0x32410198 }, .want = "s7=0 A1=d02" },
    .{ .frame = .a, .w = &.{ 0x43038451, 0x84000008 }, .want = "s1=e0001 s7=0" },
    .{ .frame = .c, .w = &.{ 0x43038451, 0x84000008 }, .want = "s1=e0001 s7=0" },
    .{ .frame = .a, .w = &.{ 0x44DFB076, 0x007610B0, 0xE0D60000 }, .want = "s6=a06 e7=fd83" },
    .{ .frame = .c, .w = &.{ 0x44DFB076, 0x007610B0, 0xE0D60000 }, .want = "s6=d06 e7=fd83" },
    .{ .frame = .a, .w = &.{0x452117E5}, .want = "s2=0" },
    .{ .frame = .c, .w = &.{0x452117E5}, .want = "s2=0" },
    .{ .frame = .a, .w = &.{ 0x46A00018, 0x4001EA61, 0xA0000008, 0xA5600850 }, .want = "s5=0 s10=a24 A2=3001" },
    .{ .frame = .c, .w = &.{ 0x46A00018, 0x4001EA61, 0xA0000008, 0xA5600850 }, .want = "s5=0 s10=9d4683 A2=1111" },
    .{ .frame = .a, .w = &.{0x478148E5}, .want = "s2=0" },
    .{ .frame = .c, .w = &.{0x478148E5}, .want = "s2=0" },
    .{ .frame = .a, .w = &.{0x48241046}, .want = "e2=2082 A1=2082" },
    .{ .frame = .c, .w = &.{0x48241046}, .want = "e2=2082 A1=2082" },
    .{ .frame = .a, .w = &.{ 0x4A401018, 0xA0026120, 0x45000F0C, 0xCF209C11 }, .want = "s1=fffddc s2=80 s5=823 s7=623" },
    .{ .frame = .c, .w = &.{ 0x4A401018, 0xA0026120, 0x45000F0C, 0xCF209C11 }, .want = "s1=c1e54b s2=80 s5=c5b6f s7=73f2a5" },
    .{ .frame = .a, .w = &.{0x4B80C8E5}, .want = "s1=0" },
    .{ .frame = .c, .w = &.{0x4B80C8E5}, .want = "s1=0" },
    .{ .frame = .a, .w = &.{0x4D2227E5}, .want = "s4=0" },
    .{ .frame = .c, .w = &.{0x4D2227E5}, .want = "s4=0" },
    .{ .frame = .a, .w = &.{0x4D408905}, .want = "s1=0" },
    .{ .frame = .c, .w = &.{0x4D408905}, .want = "s1=0" },
    .{ .frame = .a, .w = &.{0x578298E5}, .want = "s5=0" },
    .{ .frame = .c, .w = &.{0x578298E5}, .want = "s5=0" },
    .{ .frame = .a, .w = &.{0x6380C8E5}, .want = "s1=0" },
    .{ .frame = .c, .w = &.{0x6380C8E5}, .want = "s1=0" },
    .{ .frame = .a, .w = &.{0x638448E5}, .want = "s8=0" },
    .{ .frame = .c, .w = &.{0x638448E5}, .want = "s8=0" },
    .{ .frame = .a, .w = &.{ 0x800000F6, 0x87885101, 0x7A002102 }, .want = "s7=7fffff e3=1051" },
    .{ .frame = .c, .w = &.{ 0x800000F6, 0x87885101, 0x7A002102 }, .want = "s7=0 e3=8a1" },
    .{ .frame = .a, .w = &.{ 0x86C411B6, 0x00052500, 0xEAE60020 }, .want = "s5=148 s6=a07 A1=208d" },
    .{ .frame = .c, .w = &.{ 0x86C411B6, 0x00052500, 0xEAE60020 }, .want = "s5=1cfca9 s6=d07 A1=208d" },
    .{ .frame = .a, .w = &.{ 0x9C0411F6, 0x00840420, 0xC8110114 }, .want = "s4=646 s8=527ac9 A1=208f" },
    .{ .frame = .c, .w = &.{ 0x9C0411F6, 0x00840420, 0xC8110114 }, .want = "s4=aaef82 s8=8b3ca3 A1=208f" },
    .{ .frame = .a, .w = &.{ 0x9E000018, 0x04248283, 0x28148000, 0xE4138040 }, .want = "s2=fffc00 s8=22c592 e2=101f A7=26f" },
    .{ .frame = .c, .w = &.{ 0x9E000018, 0x04248283, 0x28148000, 0xE4138040 }, .want = "s2=f1890a s8=fa325e e2=83f A7=137" },
    .{ .frame = .a, .w = &.{ 0xA3E0048F, 0x22026A00 }, .want = "s15=1010 e5=24 p1=1" },
    .{ .frame = .c, .w = &.{ 0xA3E0048F, 0x22026A00 }, .want = "s15=820 e5=24" },
    .{ .frame = .a, .w = &.{ 0xBE0411D6, 0x140504A0, 0xD3400200 }, .want = "s4=b23 A1=208e" },
    .{ .frame = .c, .w = &.{ 0xBE0411D6, 0x140504A0, 0xD3400200 }, .want = "s4=f6ffdf A1=208e" },
    .{ .frame = .a, .w = &.{ 0xC4641158, 0x0000F100, 0x40028000, 0x04000000 }, .want = "s3=1020 A1=208a" },
    .{ .frame = .c, .w = &.{ 0xC4641158, 0x0000F100, 0x40028000, 0x04000000 }, .want = "s3=840 A1=208a" },
    .{ .frame = .a, .w = &.{ 0xD02411D8, 0x0460040D, 0x00000215, 0x21201988 }, .want = "s1=0 e4=208e e5=100f R3=3004" },
    .{ .frame = .c, .w = &.{ 0xD02411D8, 0x0460040D, 0x00000215, 0x21201988 }, .want = "s1=0 e4=208e e5=81f R3=1134" },
};

const signed_loads = [_]Row{
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02400 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02440 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02480 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C024C0 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02500 }, .want = "s7=546 s9=0 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02540 }, .want = "s7=546 s9=0 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02580 }, .want = "s7=546 s9=fffa06 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C025C0 }, .want = "s7=546 s9=fffa06 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02600 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02640 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02680 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C026C0 }, .want = "s7=546 s9=3013 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02700 }, .want = "s7=546 s9=0 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02740 }, .want = "s7=546 s9=0 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C02780 }, .want = "s7=546 s9=0 e8=3013" },
    .{ .frame = .n, .w = &.{ 0x60003837, 0x28390504, 0x06C027C0 }, .want = "s7=546 s9=0 e8=3013" },
    .{ .frame = .n, .w = &.{0x44710A4A}, .want = "s1=fffa02 R1=fa02" },
    .{ .frame = .n, .w = &.{ 0x019FB070, 0xE2420084 }, .want = "s12=fffa01 e8=fd83" },
    .{ .frame = .n, .w = &.{ 0x01844090, 0xF2820082 }, .want = "s12=fa09 e4=2204" },
    .{ .frame = .n, .w = &.{ 0x1D000016, 0x00951000, 0xF1340000 }, .want = "s8=fffa09 e9=823" },
    .{ .frame = .n, .w = &.{ 0x00000002, 0x00000020, 0x000E0000, 0x48300000, 0x00001010, 0x30061000 }, .want = "s2=fa09 e4=fa09 R6=fa09 A7=fa09" },
};
