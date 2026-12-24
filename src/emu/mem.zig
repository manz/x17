//! X and Y data memory: the words stored, by address.

const std = @import("std");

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
