const std = @import("std");
const platform = @import("../platform.zig");
const Window = platform.Window;

const MAX_APP_NAME = 128;
const BUF_SIZE = 16 * 1024;

var buf: [BUF_SIZE]u8 = undefined;
var app_buf: [MAX_APP_NAME]u8 = undefined;

const YabaiWindow = struct {
    id: i64,
    app: []const u8,
    @"is-visible": bool,
    frame: struct { x: f64, y: f64 },
};

pub fn navigate(dir: platform.Direction) ?[]const u8 {
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const allocator = fba.allocator();

    if (!tryDirectFocus(allocator, dir)) {
        fba.reset();
        wrapToEdge(allocator, dir);
    }

    fba.reset();
    return queryFocusedApp(allocator);
}

fn tryDirectFocus(allocator: std.mem.Allocator, dir: platform.Direction) bool {
    const dir_str = switch (dir) {
        .west => "west",
        .east => "east",
        .north => "north",
        .south => "south",
    };
    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "window", "--focus", dir_str },
    }) catch return false;
    return result.term == .Exited and result.term.Exited == 0;
}

fn wrapToEdge(allocator: std.mem.Allocator, dir: platform.Direction) void {
    const id = findEdgeWindow(allocator, dir) orelse return;
    var id_buf: [32]u8 = undefined;
    const id_str = std.fmt.bufPrint(&id_buf, "{d}", .{id}) catch return;
    _ = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "window", "--focus", id_str },
    }) catch {};
}

fn queryFocusedApp(allocator: std.mem.Allocator) ?[]const u8 {
    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "query", "--windows", "--window" },
    }) catch return null;

    if (result.term != .Exited or result.term.Exited != 0) return null;

    const parsed = std.json.parseFromSlice(YabaiWindow, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return null;

    const app_len = @min(parsed.value.app.len, MAX_APP_NAME - 1);
    @memcpy(app_buf[0..app_len], parsed.value.app[0..app_len]);
    return app_buf[0..app_len];
}

fn findEdgeWindow(allocator: std.mem.Allocator, dir: platform.Direction) ?i64 {
    const result = std.process.Child.run(.{
        .allocator = allocator,
        .argv = &.{ "yabai", "-m", "query", "--windows", "--space" },
    }) catch return null;

    if (result.term != .Exited or result.term.Exited != 0) return null;

    const parsed = std.json.parseFromSlice([]const YabaiWindow, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return null;

    var best: ?YabaiWindow = null;
    for (parsed.value) |w| {
        if (!w.@"is-visible") continue;
        if (best == null) {
            best = w;
            continue;
        }
        const dominated = switch (dir) {
            .east => w.frame.x < best.?.frame.x,
            .west => w.frame.x > best.?.frame.x,
            .south => w.frame.y < best.?.frame.y,
            .north => w.frame.y > best.?.frame.y,
        };
        if (dominated) best = w;
    }
    return if (best) |b| b.id else null;
}

pub fn getWindows(out: []Window) ![]Window {
    return out[0..0];
}

pub fn focusWindow(_: Window) bool {
    return false;
}

pub fn activateApp(_: i32) bool {
    return false;
}
