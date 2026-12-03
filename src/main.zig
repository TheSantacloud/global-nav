const std = @import("std");
const platform = @import("platform.zig");
const tmux = @import("tmux.zig");
const Direction = platform.Direction;

const MAX_WINDOWS = 64;

pub fn main(init: std.process.Init) !void {
    const ctx: Context = .{
        .io = init.io,
        .arena = init.arena.allocator(),
        .in_tmux = init.environ_map.contains("TMUX"),
    };
    var args = init.minimal.args.iterate();
    _ = args.skip();
    const dir = std.meta.stringToEnum(Direction, args.next() orelse return) orelse return;
    const terminal_app = args.next() orelse "Ghostty";

    if (platform.navigate(ctx.io, dir)) |nav| {
        navigateToEdge(ctx, nav.app, dir, terminal_app, nav.switched);
        return;
    }

    var window_buf: [MAX_WINDOWS]platform.Window = undefined;
    const windows = platform.getWindows(&window_buf) catch return;
    if (windows.len == 0) return;

    const focused = windows[0];
    if (findTarget(windows, focused, dir)) |t| {
        var win_count: usize = 0;
        for (windows) |w| {
            if (w.pid == t.pid) win_count += 1;
        }
        if (win_count == 1) {
            _ = platform.activateApp(t.pid);
        } else {
            _ = platform.focusWindow(t);
        }
        navigateToEdge(ctx, t.app, dir, terminal_app, true);
    } else {
        navigateToEdge(ctx, focused.app, dir, terminal_app, false);
    }
}

fn findTarget(windows: []const platform.Window, focused: platform.Window, dir: Direction) ?platform.Window {
    var candidates: [MAX_WINDOWS]platform.Window = undefined;
    const count = filterCandidates(windows, focused, &candidates);
    if (count == 0) return null;

    return findNearest(candidates[0..count], focused, dir) orelse
        findWrapTarget(candidates[0..count], focused, dir);
}

fn filterCandidates(windows: []const platform.Window, focused: platform.Window, out: *[MAX_WINDOWS]platform.Window) usize {
    var count: usize = 0;
    for (windows) |w| {
        if (w.is_focused) continue;
        if (isHiddenUnder(w, focused)) continue;
        if (count < MAX_WINDOWS) {
            out[count] = w;
            count += 1;
        }
    }
    return count;
}

fn findNearest(candidates: []const platform.Window, focused: platform.Window, dir: Direction) ?platform.Window {
    const f_center_x = focused.frame.x + focused.frame.w / 2;
    const f_center_y = focused.frame.y + focused.frame.h / 2;

    var best: ?platform.Window = null;
    var best_aligned = false;
    var best_dist: f64 = std.math.inf(f64);

    for (candidates) |c| {
        const c_center_x = c.frame.x + c.frame.w / 2;
        const c_center_y = c.frame.y + c.frame.h / 2;

        const in_direction = switch (dir) {
            .west => c_center_x < f_center_x,
            .east => c_center_x > f_center_x,
            .north => c_center_y < f_center_y,
            .south => c_center_y > f_center_y,
        };
        if (!in_direction) continue;

        // a window sharing the focused row/column beats a closer diagonal one
        const aligned = overlapsAcross(c, focused, dir);
        const dist = @abs(c_center_x - f_center_x) + @abs(c_center_y - f_center_y);
        if ((aligned and !best_aligned) or (aligned == best_aligned and dist < best_dist)) {
            best_aligned = aligned;
            best_dist = dist;
            best = c;
        }
    }
    return best;
}

fn findWrapTarget(candidates: []const platform.Window, focused: platform.Window, dir: Direction) ?platform.Window {
    const use_x = dir == .west or dir == .east;
    const want_last = dir == .west or dir == .north;

    var wrap_candidates: [MAX_WINDOWS]platform.Window = undefined;
    var wrap_count: usize = 0;

    for (candidates) |cand| {
        if (overlapsAcross(cand, focused, dir) and wrap_count < MAX_WINDOWS) {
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

/// Whether `w` overlaps `f` on the axis perpendicular to `dir`.
fn overlapsAcross(w: platform.Window, f: platform.Window, dir: Direction) bool {
    return switch (dir) {
        .west, .east => w.frame.y < f.frame.y + f.frame.h and w.frame.y + w.frame.h > f.frame.y,
        .north, .south => w.frame.x < f.frame.x + f.frame.w and w.frame.x + w.frame.w > f.frame.x,
    };
}

fn isHiddenUnder(w: platform.Window, f: platform.Window) bool {
    return w.frame.x >= f.frame.x and
        w.frame.y >= f.frame.y and
        w.frame.x + w.frame.w <= f.frame.x + f.frame.w and
        w.frame.y + w.frame.h <= f.frame.y + f.frame.h;
}

const Context = struct {
    io: std.Io,
    arena: std.mem.Allocator,
    in_tmux: bool,
};

fn navigateToEdge(ctx: Context, app: []const u8, dir: Direction, terminal_app: []const u8, switched: bool) void {
    if (!std.mem.eql(u8, app, terminal_app)) return;
    tmux.selectEdgePane(ctx.io, ctx.arena, dir, switched, ctx.in_tmux);
}

fn win(id: u32, x: f64, y: f64, focused: bool) platform.Window {
    return .{ .id = id, .pid = 0, .app = "", .is_focused = focused, .frame = .{ .x = x, .y = y, .w = 100, .h = 100 } };
}

test "finds nearest window in direction" {
    const windows = &[_]platform.Window{ win(1, 200, 0, true), win(2, 0, 0, false), win(3, 400, 0, false) };
    try std.testing.expectEqual(3, findTarget(windows, windows[0], .east).?.id);
    try std.testing.expectEqual(2, findTarget(windows, windows[0], .west).?.id);
}

test "wraps to opposite edge when no window in direction" {
    const windows = &[_]platform.Window{ win(1, 0, 0, true), win(2, 200, 0, false) };
    try std.testing.expectEqual(2, findTarget(windows, windows[0], .west).?.id);
}

test "ignores windows completely hidden under focused" {
    const windows = &[_]platform.Window{ win(1, 100, 100, true), win(2, 100, 100, false), win(3, 300, 100, false) };
    try std.testing.expectEqual(3, findTarget(windows, windows[0], .east).?.id);
    try std.testing.expectEqual(3, findTarget(windows, windows[0], .west).?.id);
}

test "returns null when no candidates" {
    const windows = &[_]platform.Window{win(1, 100, 0, true)};
    try std.testing.expectEqual(null, findTarget(windows, windows[0], .east));
}

test "does not wrap to windows on different axis" {
    const windows = &[_]platform.Window{ win(1, 200, 0, true), win(2, 0, 0, false) };
    try std.testing.expectEqual(null, findTarget(windows, windows[0], .north));
    try std.testing.expectEqual(null, findTarget(windows, windows[0], .south));
}

test "prefers aligned window over closer diagonal one" {
    const windows = &[_]platform.Window{ win(1, 0, 0, true), win(2, 150, 200, false), win(3, 500, 0, false) };
    try std.testing.expectEqual(3, findTarget(windows, windows[0], .east).?.id);
}

test "falls back to diagonal window when none is aligned" {
    const windows = &[_]platform.Window{ win(1, 0, 0, true), win(2, 150, 200, false) };
    try std.testing.expectEqual(2, findTarget(windows, windows[0], .east).?.id);
}

test {
    _ = tmux;
}
