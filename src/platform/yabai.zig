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
    @"has-focus": bool,
    frame: struct { x: f64, y: f64, w: f64, h: f64 },
};

pub fn navigate(io: std.Io, dir: platform.Direction) ?platform.Navigation {
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const allocator = fba.allocator();

    var switched = tryDirectFocus(io, allocator, dir);
    if (!switched) {
        fba.reset();
        switched = wrapToEdge(io, allocator, dir);
    }

    fba.reset();
    const app = queryFocusedApp(io, allocator) orelse return null;
    return .{ .app = app, .switched = switched };
}

fn tryDirectFocus(io: std.Io, allocator: std.mem.Allocator, dir: platform.Direction) bool {
    const dir_str = switch (dir) {
        .west => "west",
        .east => "east",
        .north => "north",
        .south => "south",
    };
    const result = std.process.run(allocator, io, .{
        .argv = &.{ "yabai", "-m", "window", "--focus", dir_str },
    }) catch return false;
    return result.term.success();
}

fn wrapToEdge(io: std.Io, allocator: std.mem.Allocator, dir: platform.Direction) bool {
    const id = findEdgeWindow(io, allocator, dir) orelse return false;
    var id_buf: [32]u8 = undefined;
    const id_str = std.fmt.bufPrint(&id_buf, "{d}", .{id}) catch return false;
    const result = std.process.run(allocator, io, .{
        .argv = &.{ "yabai", "-m", "window", "--focus", id_str },
    }) catch return false;
    return result.term.success();
}

fn queryFocusedApp(io: std.Io, allocator: std.mem.Allocator) ?[]const u8 {
    const result = std.process.run(allocator, io, .{
        .argv = &.{ "yabai", "-m", "query", "--windows", "--window" },
    }) catch return null;

    if (!result.term.success()) return null;

    const parsed = std.json.parseFromSlice(YabaiWindow, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return null;

    const app_len = @min(parsed.value.app.len, MAX_APP_NAME - 1);
    @memcpy(app_buf[0..app_len], parsed.value.app[0..app_len]);
    return app_buf[0..app_len];
}

fn findEdgeWindow(io: std.Io, allocator: std.mem.Allocator, dir: platform.Direction) ?i64 {
    const result = std.process.run(allocator, io, .{
        .argv = &.{ "yabai", "-m", "query", "--windows", "--space" },
    }) catch return null;

    if (!result.term.success()) return null;

    const parsed = std.json.parseFromSlice([]const YabaiWindow, allocator, result.stdout, .{
        .ignore_unknown_fields = true,
    }) catch return null;

    var focused: ?YabaiWindow = null;
    for (parsed.value) |w| {
        if (w.@"has-focus") focused = w;
    }
    const f = focused orelse return null;

    // wrap only within the focused window's row/column
    var best: ?YabaiWindow = null;
    for (parsed.value) |w| {
        if (!w.@"is-visible" or w.@"has-focus") continue;
        const aligned = switch (dir) {
            .west, .east => w.frame.y < f.frame.y + f.frame.h and w.frame.y + w.frame.h > f.frame.y,
            .north, .south => w.frame.x < f.frame.x + f.frame.w and w.frame.x + w.frame.w > f.frame.x,
        };
        if (!aligned) continue;
        const b = best orelse {
            best = w;
            continue;
        };
        const better = switch (dir) {
            .east => w.frame.x < b.frame.x,
            .west => w.frame.x > b.frame.x,
            .south => w.frame.y < b.frame.y,
            .north => w.frame.y > b.frame.y,
        };
        if (better) best = w;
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
