const std = @import("std");
const platform = @import("platform.zig");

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

    fn vimEdge(self: Direction) []const u8 {
        return switch (self) {
            .west, .south => "b",
            .east, .north => "t",
        };
    }
};

const MAX_WINDOWS = 64;

pub fn main() !void {
    var args = std.process.args();
    _ = args.skip();
    const dir_arg = args.next() orelse return;
    const dir = std.meta.stringToEnum(Direction, dir_arg) orelse return;

    var window_buf: [MAX_WINDOWS]platform.Window = undefined;
    const windows = platform.getWindows(&window_buf) catch return;

    const target = find_target(windows, dir);
    const focused = getFocused(windows);

    if (target) |t| {
        _ = platform.focusWindow(t);
    }

    if (focused) |f| {
        navigate_to_edge(f.app, dir);
    }
}

fn getFocused(windows: []const platform.Window) ?platform.Window {
    for (windows) |w| {
        if (w.is_focused) return w;
    }
    return null;
}

fn find_target(windows: []const platform.Window, dir: Direction) ?platform.Window {
    var focused: ?platform.Window = null;
    var candidates: [MAX_WINDOWS]platform.Window = undefined;
    var count: usize = 0;

    for (windows) |w| {
        if (w.is_focused) focused = w;
    }

    const f = focused orelse return null;

    for (windows) |w| {
        if (w.is_focused) continue;
        if (isHiddenUnder(w, f)) continue;
        if (count < MAX_WINDOWS) {
            candidates[count] = w;
            count += 1;
        }
    }
    if (count == 0) return null;

    const f_center_x = f.frame.x + f.frame.w / 2;
    const f_center_y = f.frame.y + f.frame.h / 2;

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

    std.mem.sort(platform.Window, candidates[0..count], use_x, struct {
        fn cmp(use_x_inner: bool, a: platform.Window, b: platform.Window) bool {
            if (use_x_inner) {
                return if (a.frame.x != b.frame.x) a.frame.x < b.frame.x else a.frame.y < b.frame.y;
            } else {
                return if (a.frame.y != b.frame.y) a.frame.y < b.frame.y else a.frame.x < b.frame.x;
            }
        }
    }.cmp);

    return if (want_last) candidates[count - 1] else candidates[0];
}

fn isHiddenUnder(w: platform.Window, f: platform.Window) bool {
    return w.frame.x >= f.frame.x and
        w.frame.y >= f.frame.y and
        w.frame.x + w.frame.w <= f.frame.x + f.frame.w and
        w.frame.y + w.frame.h <= f.frame.y + f.frame.h;
}

fn navigate_to_edge(app: []const u8, dir: Direction) void {
    if (!std.mem.eql(u8, app, "Ghostty")) return;

    _ = std.process.Child.run(.{
        .allocator = std.heap.page_allocator,
        .argv = &.{ "tmux", "select-pane", "-t", dir.tmuxEdge() },
    }) catch {};

    if (is_vim_pane()) {
        _ = std.process.Child.run(.{
            .allocator = std.heap.page_allocator,
            .argv = &.{ "tmux", "send-keys", "C-w", dir.vimEdge() },
        }) catch {};
    }
}

fn is_vim_pane() bool {
    const result = std.process.Child.run(.{
        .allocator = std.heap.page_allocator,
        .argv = &.{ "tmux", "display-message", "-p", "#{pane_current_command}" },
    }) catch return false;

    var lower_buf: [256]u8 = undefined;
    const len = @min(result.stdout.len, lower_buf.len);
    const lower = std.ascii.lowerString(lower_buf[0..len], result.stdout[0..len]);
    return std.mem.indexOf(u8, lower, "vim") != null;
}

fn win(id: u32, x: f64, y: f64, focused: bool) platform.Window {
    return .{ .id = id, .pid = 0, .app = "", .is_focused = focused, .frame = .{ .x = x, .y = y, .w = 100, .h = 100 } };
}

test "finds nearest window in direction" {
    const windows = &[_]platform.Window{ win(1, 200, 0, true), win(2, 0, 0, false), win(3, 400, 0, false) };
    try std.testing.expectEqual(3, find_target(windows, .east).?.id);
    try std.testing.expectEqual(2, find_target(windows, .west).?.id);
}

test "wraps to opposite edge when no window in direction" {
    const windows = &[_]platform.Window{ win(1, 0, 0, true), win(2, 200, 0, false) };
    try std.testing.expectEqual(2, find_target(windows, .west).?.id);
}

test "ignores windows completely hidden under focused" {
    const windows = &[_]platform.Window{ win(1, 100, 100, true), win(2, 100, 100, false), win(3, 300, 100, false) };
    try std.testing.expectEqual(3, find_target(windows, .east).?.id);
    try std.testing.expectEqual(3, find_target(windows, .west).?.id);
}

test "returns null when no candidates" {
    const windows = &[_]platform.Window{win(1, 100, 0, true)};
    try std.testing.expectEqual(null, find_target(windows, .east));
}
