const std = @import("std");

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
const BUF_SIZE = 64 * 1024;

const Frame = struct { x: f64, y: f64, w: f64, h: f64 };
const Window = struct { id: i64, app: []const u8, @"has-focus": bool, @"is-visible": bool, @"is-floating": bool, frame: Frame };

pub fn main() !void {
    var buf: [BUF_SIZE]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const allocator = fba.allocator();

    var args = std.process.args();
    _ = args.skip();
    const dir_arg = args.next() orelse return;
    const dir = std.meta.stringToEnum(Direction, dir_arg) orelse return;

    if (get_focus_target(allocator, dir)) |target_id| {
        var id_buf: [32]u8 = undefined;
        const id_str = std.fmt.bufPrint(&id_buf, "{d}", .{target_id}) catch return;
        _ = yabai_focus(id_str);
    }
    navigate_to_edge(allocator, dir);
}

// BUG: focus wrapping stopped working between tmux and other apps
// TODO: I actually don't think I need yabai anymore.
fn yabai_focus(target: []const u8) bool {
    const result = std.process.Child.run(.{
        .allocator = std.heap.page_allocator,
        .argv = &.{ "yabai", "-m", "window", "--focus", target },
    }) catch return false;
    return result.term == .Exited and result.term.Exited == 0;
}

fn get_focus_target(allocator: std.mem.Allocator, dir: Direction) ?i64 {
    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "query", "--windows", "--space" },
    }) catch return null;

    const parsed = std.json.parseFromSlice([]const Window, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return null;

    return find_target(parsed.value, dir);
}

fn find_target(windows: []const Window, dir: Direction) ?i64 {
    var focused: ?Window = null;
    var candidates: [MAX_WINDOWS]Window = undefined;
    var count: usize = 0;

    for (windows) |w| {
        if (!w.@"is-visible" or w.@"is-floating") continue;
        if (w.@"has-focus") focused = w;
    }

    const f = focused orelse return null;

    for (windows) |w| {
        if (!w.@"is-visible" or w.@"is-floating" or w.@"has-focus") continue;
        if (@abs(w.frame.x - f.frame.x) < 10 and @abs(w.frame.y - f.frame.y) < 10) continue;
        if (count < MAX_WINDOWS) {
            candidates[count] = w;
            count += 1;
        }
    }
    if (count == 0) return null;

    const f_center_x = f.frame.x + f.frame.w / 2;
    const f_center_y = f.frame.y + f.frame.h / 2;

    var best: ?Window = null;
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

    if (best) |b| return b.id;

    const use_x = dir == .west or dir == .east;
    const want_last = dir == .west or dir == .north;

    std.mem.sort(Window, candidates[0..count], use_x, struct {
        fn cmp(use_x_inner: bool, a: Window, b: Window) bool {
            return if (use_x_inner) a.frame.x < b.frame.x else a.frame.y < b.frame.y;
        }
    }.cmp);

    return if (want_last) candidates[count - 1].id else candidates[0].id;
}

fn navigate_to_edge(allocator: std.mem.Allocator, dir: Direction) void {
    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "query", "--windows", "--window" },
    }) catch return;

    const parsed = std.json.parseFromSlice(Window, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return;

    if (!std.mem.eql(u8, parsed.value.app, "Ghostty")) return;

    _ = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "tmux", "select-pane", "-t", dir.tmuxEdge() },
    }) catch {};

    if (is_vim_pane(allocator)) {
        _ = std.process.Child.run(.{
            .allocator = allocator,
            .argv = &.{ "tmux", "send-keys", "C-w", dir.vimEdge() },
        }) catch {};
    }
}

fn is_vim_pane(allocator: std.mem.Allocator) bool {
    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "tmux", "display-message", "-p", "#{pane_current_command}" },
    }) catch return false;

    var lower_buf: [256]u8 = undefined;
    const len = @min(result.stdout.len, lower_buf.len);
    const lower = std.ascii.lowerString(lower_buf[0..len], result.stdout[0..len]);
    return std.mem.indexOf(u8, lower, "vim") != null;
}

fn win(id: i64, x: f64, y: f64, focused: bool) Window {
    return .{ .id = id, .app = "", .@"has-focus" = focused, .@"is-visible" = true, .@"is-floating" = false, .frame = .{ .x = x, .y = y, .w = 100, .h = 100 } };
}

test "finds nearest window in direction" {
    const windows = &[_]Window{ win(1, 200, 0, true), win(2, 0, 0, false), win(3, 400, 0, false) };
    try std.testing.expectEqual(3, find_target(windows, .east));
    try std.testing.expectEqual(2, find_target(windows, .west));
}

test "wraps to opposite edge when no window in direction" {
    const windows = &[_]Window{ win(1, 0, 0, true), win(2, 200, 0, false) };
    try std.testing.expectEqual(2, find_target(windows, .west));
}

test "ignores windows at same position" {
    const windows = &[_]Window{ win(1, 100, 100, true), win(2, 100, 100, false), win(3, 300, 100, false) };
    try std.testing.expectEqual(3, find_target(windows, .east));
    try std.testing.expectEqual(3, find_target(windows, .west));
}

test "ignores floating and invisible windows" {
    const windows = &[_]Window{
        win(1, 100, 0, true),
        .{ .id = 2, .app = "", .@"has-focus" = false, .@"is-visible" = true, .@"is-floating" = true, .frame = .{ .x = 200, .y = 0, .w = 100, .h = 100 } },
        .{ .id = 3, .app = "", .@"has-focus" = false, .@"is-visible" = false, .@"is-floating" = false, .frame = .{ .x = 300, .y = 0, .w = 100, .h = 100 } },
    };
    try std.testing.expectEqual(null, find_target(windows, .east));
}
