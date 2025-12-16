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

const Frame = struct { x: f64, y: f64 };
const Window = struct { id: i64, app: []const u8, @"is-visible": bool, frame: Frame };

pub fn main() !void {
    var buf: [BUF_SIZE]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const allocator = fba.allocator();

    var args = std.process.args();
    _ = args.skip();
    const dir_arg = args.next() orelse return;
    const dir = std.meta.stringToEnum(Direction, dir_arg) orelse return;

    if (yabai_focus(@tagName(dir))) {
        navigate_to_edge(allocator, dir);
        return;
    }

    if (get_wrap_target(allocator, dir)) |wrap_id| {
        var id_buf: [32]u8 = undefined;
        const id_str = std.fmt.bufPrint(&id_buf, "{d}", .{wrap_id}) catch return;
        _ = yabai_focus(id_str);
        navigate_to_edge(allocator, dir);
    }
}

// TODO: I actually don't think I need yabai anymore.
fn yabai_focus(target: []const u8) bool {
    const result = std.process.Child.run(.{
        .allocator = std.heap.page_allocator,
        .argv = &.{ "yabai", "-m", "window", "--focus", target },
    }) catch return false;
    return result.term == .Exited and result.term.Exited == 0;
}

fn get_wrap_target(allocator: std.mem.Allocator, dir: Direction) ?i64 {
    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "query", "--windows", "--space" },
    }) catch return null;

    const parsed = std.json.parseFromSlice([]const Window, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return null;

    var visible: [MAX_WINDOWS]Window = undefined;
    var count: usize = 0;

    for (parsed.value) |w| {
        if (w.@"is-visible" and count < MAX_WINDOWS) {
            visible[count] = w;
            count += 1;
        }
    }
    if (count == 0) return null;

    const use_x = dir == .west or dir == .east;
    const want_last = dir == .west or dir == .north;

    std.mem.sort(Window, visible[0..count], use_x, struct {
        fn cmp(use_x_inner: bool, a: Window, b: Window) bool {
            return if (use_x_inner) a.frame.x < b.frame.x else a.frame.y < b.frame.y;
        }
    }.cmp);

    return if (want_last) visible[count - 1].id else visible[0].id;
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
