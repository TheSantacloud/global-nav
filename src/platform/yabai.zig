const std = @import("std");
const platform = @import("../platform.zig");
const Window = platform.Window;
const Frame = platform.Frame;

const MAX_WINDOWS = 64;
const MAX_APP_NAME = 128;
const BUF_SIZE = 64 * 1024;

var app_name_storage: [MAX_WINDOWS][MAX_APP_NAME]u8 = undefined;
var query_buf: [BUF_SIZE]u8 = undefined;

const YabaiWindow = struct {
    id: i64,
    pid: i64,
    app: []const u8,
    @"has-focus": bool,
    @"is-visible": bool,
    @"is-floating": bool,
    frame: struct { x: f64, y: f64, w: f64, h: f64 },
};

fn addWindow(out: []Window, count: *usize, w: YabaiWindow) void {
    const app_len = @min(w.app.len, MAX_APP_NAME - 1);
    @memcpy(app_name_storage[count.*][0..app_len], w.app[0..app_len]);
    app_name_storage[count.*][app_len] = 0;

    out[count.*] = .{
        .id = @intCast(w.id),
        .pid = @intCast(w.pid),
        .app = app_name_storage[count.*][0..app_len],
        .frame = .{ .x = w.frame.x, .y = w.frame.y, .w = w.frame.w, .h = w.frame.h },
        .is_focused = w.@"has-focus",
    };
    count.* += 1;
}

var focused_buf: [16 * 1024]u8 = undefined;

pub fn getWindows(out: []Window) ![]Window {
    const focused_id = getFocusedWindowId();

    var fba = std.heap.FixedBufferAllocator.init(&query_buf);
    const allocator = fba.allocator();

    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "query", "--windows" },
    }) catch return out[0..0];

    if (result.term != .Exited or result.term.Exited != 0) return out[0..0];

    const parsed = std.json.parseFromSlice([]const YabaiWindow, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return out[0..0];

    var out_count: usize = 0;

    // Focused window first (main.zig expects windows[0] to be focused)
    if (focused_id) |fid| {
        for (parsed.value) |w| {
            if (w.id != fid) continue;
            if (!w.@"is-visible") continue;
            addWindow(out, &out_count, w);
            break;
        }
    }

    for (parsed.value) |w| {
        if (out_count >= out.len) break;
        if (focused_id != null and w.id == focused_id.?) continue;
        if (!w.@"is-visible") continue;
        addWindow(out, &out_count, w);
    }

    return out[0..out_count];
}

fn getFocusedWindowId() ?i64 {
    var fba = std.heap.FixedBufferAllocator.init(&focused_buf);

    const result = std.process.Child.run(.{
        .allocator = fba.allocator(),
        .argv = &.{ "yabai", "-m", "query", "--windows", "--window" },
    }) catch return null;

    if (result.term != .Exited or result.term.Exited != 0) return null;

    const parsed = std.json.parseFromSlice(YabaiWindow, fba.allocator(), result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return null;

    return parsed.value.id;
}

pub fn focusWindow(window: Window) bool {
    var id_buf: [32]u8 = undefined;
    const id_str = std.fmt.bufPrint(&id_buf, "{d}", .{window.id}) catch return false;

    var cmd_buf: [4096]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&cmd_buf);

    const result = std.process.Child.run(.{
        .allocator = fba.allocator(),
        .argv = &.{ "yabai", "-m", "window", "--focus", id_str },
    }) catch return false;

    return result.term == .Exited and result.term.Exited == 0;
}

pub fn activateApp(pid: i32) bool {
    var fba = std.heap.FixedBufferAllocator.init(&focused_buf);
    const allocator = fba.allocator();

    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "query", "--windows" },
    }) catch return false;

    if (result.term != .Exited or result.term.Exited != 0) return false;

    const parsed = std.json.parseFromSlice([]const YabaiWindow, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return false;

    for (parsed.value) |w| {
        if (w.pid == pid and w.@"is-visible") {
            return focusWindow(.{
                .id = @intCast(w.id),
                .pid = @intCast(w.pid),
                .app = "",
                .frame = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
                .is_focused = false,
            });
        }
    }
    return false;
}
