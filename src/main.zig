const std = @import("std");
const builtin = @import("builtin");
const platform = @import("platform.zig");

const is_debug = builtin.mode == .Debug;

fn debugTimer() ?std.time.Timer {
    if (is_debug) return std.time.Timer.start() catch null;
    return null;
}

fn debugLog(comptime fmt: []const u8, args: anytype) void {
    if (is_debug) std.debug.print(fmt, args);
}

const Direction = enum {
    west,
    east,
    north,
    south,

    fn tmuxEdge(self: Direction) []const u8 {
        return switch (self) {
            .west => "{right}",
            .east => "{left}",
            .north => "{bottom}",
            .south => "{top}",
        };
    }
};

const MAX_WINDOWS = 64;

pub fn main() !void {
    var timer = debugTimer();

    var args = std.process.args();
    _ = args.skip();
    const dir_arg = args.next() orelse return;
    const dir = std.meta.stringToEnum(Direction, dir_arg) orelse return;

    var window_buf: [MAX_WINDOWS]platform.Window = undefined;
    const windows = platform.getWindows(&window_buf) catch return;
    const t1 = if (timer) |*t| t.lap() else 0;

    if (windows.len == 0) return;

    const focused = windows[0];
    if (find_target(windows, focused, dir)) |t| {
        var win_count: usize = 0;
        for (windows) |w| {
            if (w.pid == t.pid) win_count += 1;
        }

        if (win_count == 1) {
            _ = platform.activateApp(t.pid);
        } else {
            _ = platform.focusWindow(t);
        }
        const t2 = if (timer) |*tm| tm.lap() else 0;
        navigate_to_edge(t.app, dir);
        debugLog("getWindows: {d:.1}ms, focus: {d:.1}ms, total: {d:.1}ms\n", .{
            @as(f64, @floatFromInt(t1)) / 1_000_000,
            @as(f64, @floatFromInt(t2)) / 1_000_000,
            @as(f64, @floatFromInt(t1 + t2)) / 1_000_000,
        });
    } else {
        navigate_to_edge(focused.app, dir);
    }
}

fn find_target(windows: []const platform.Window, focused: platform.Window, dir: Direction) ?platform.Window {
    var candidates: [MAX_WINDOWS]platform.Window = undefined;
    var count: usize = 0;

    for (windows) |w| {
        if (w.is_focused) continue;
        if (isHiddenUnder(w, focused)) continue;
        if (count < MAX_WINDOWS) {
            candidates[count] = w;
            count += 1;
        }
    }
    if (count == 0) return null;

    const f_center_x = focused.frame.x + focused.frame.w / 2;
    const f_center_y = focused.frame.y + focused.frame.h / 2;

    var best: ?platform.Window = null;
    var best_dist: f64 = std.math.inf(f64);

    for (candidates[0..count]) |c| {
        const c_center_x = c.frame.x + c.frame.w / 2;
        const c_center_y = c.frame.y + c.frame.h / 2;

        const in_direction = switch (dir) {
            .west => c_center_x < f_center_x,
            .east => c_center_x > f_center_x,
            .north => c_center_y < f_center_y,
            .south => c_center_y > f_center_y,
        };
        if (!in_direction) continue;

        const dist = @abs(c_center_x - f_center_x) + @abs(c_center_y - f_center_y);
        if (dist < best_dist) {
            best_dist = dist;
            best = c;
        }
    }

    if (best) |b| return b;

    const use_x = dir == .west or dir == .east;
    const want_last = dir == .west or dir == .north;

    var wrap_candidates: [MAX_WINDOWS]platform.Window = undefined;
    var wrap_count: usize = 0;

    for (candidates[0..count]) |cand| {
        const dominated = if (use_x)
            cand.frame.y + cand.frame.h <= focused.frame.y or cand.frame.y >= focused.frame.y + focused.frame.h
        else
            cand.frame.x + cand.frame.w <= focused.frame.x or cand.frame.x >= focused.frame.x + focused.frame.w;

        if (!dominated and wrap_count < MAX_WINDOWS) {
            wrap_candidates[wrap_count] = cand;
            wrap_count += 1;
        }
    }

    if (wrap_count == 0) return null;

    std.mem.sort(platform.Window, wrap_candidates[0..wrap_count], use_x, struct {
        fn cmp(use_x_inner: bool, a: platform.Window, b: platform.Window) bool {
            if (use_x_inner) {
                return if (a.frame.x != b.frame.x) a.frame.x < b.frame.x else a.frame.y < b.frame.y;
            } else {
                return if (a.frame.y != b.frame.y) a.frame.y < b.frame.y else a.frame.x < b.frame.x;
            }
        }
    }.cmp);

    return if (want_last) wrap_candidates[wrap_count - 1] else wrap_candidates[0];
}

fn isHiddenUnder(w: platform.Window, f: platform.Window) bool {
    return w.frame.x >= f.frame.x and
        w.frame.y >= f.frame.y and
        w.frame.x + w.frame.w <= f.frame.x + f.frame.w and
        w.frame.y + w.frame.h <= f.frame.y + f.frame.h;
}

fn navigate_to_edge(app: []const u8, dir: Direction) void {
    if (!std.mem.eql(u8, app, "Ghostty")) return;

    var child = std.process.Child.init(&.{ "tmux", "select-pane", "-t", dir.tmuxEdge() }, std.heap.page_allocator);
    _ = child.spawn() catch {};
}

fn win(id: u32, x: f64, y: f64, focused: bool) platform.Window {
    return .{ .id = id, .pid = 0, .app = "", .is_focused = focused, .frame = .{ .x = x, .y = y, .w = 100, .h = 100 } };
}

test "finds nearest window in direction" {
    const windows = &[_]platform.Window{ win(1, 200, 0, true), win(2, 0, 0, false), win(3, 400, 0, false) };
    try std.testing.expectEqual(3, find_target(windows, windows[0], .east).?.id);
    try std.testing.expectEqual(2, find_target(windows, windows[0], .west).?.id);
}

test "wraps to opposite edge when no window in direction" {
    const windows = &[_]platform.Window{ win(1, 0, 0, true), win(2, 200, 0, false) };
    try std.testing.expectEqual(2, find_target(windows, windows[0], .west).?.id);
}

test "ignores windows completely hidden under focused" {
    const windows = &[_]platform.Window{ win(1, 100, 100, true), win(2, 100, 100, false), win(3, 300, 100, false) };
    try std.testing.expectEqual(3, find_target(windows, windows[0], .east).?.id);
    try std.testing.expectEqual(3, find_target(windows, windows[0], .west).?.id);
}

test "returns null when no candidates" {
    const windows = &[_]platform.Window{win(1, 100, 0, true)};
    try std.testing.expectEqual(null, find_target(windows, windows[0], .east));
}

test "does not wrap to windows on different axis" {
    const windows = &[_]platform.Window{ win(1, 200, 0, true), win(2, 0, 0, false) };
    try std.testing.expectEqual(null, find_target(windows, windows[0], .north));
    try std.testing.expectEqual(null, find_target(windows, windows[0], .south));
}
