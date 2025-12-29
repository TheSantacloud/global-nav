const std = @import("std");
const platform = @import("../platform.zig");
const Window = platform.Window;
const Frame = platform.Frame;

const c = @cImport({
    @cInclude("CoreGraphics/CoreGraphics.h");
    @cInclude("ApplicationServices/ApplicationServices.h");
});

const MAX_WINDOWS = 64;
const MAX_APP_NAME = 128;

var app_name_storage: [MAX_WINDOWS][MAX_APP_NAME]u8 = undefined;

fn cfstr(s: [*:0]const u8) c.CFStringRef {
    return @ptrCast(@alignCast(c.__CFStringMakeConstantString(s)));
}

pub fn getWindows(out: []Window) ![]Window {
    const window_list = c.CGWindowListCopyWindowInfo(
        c.kCGWindowListOptionOnScreenOnly | c.kCGWindowListExcludeDesktopElements,
        c.kCGNullWindowID,
    ) orelse return out[0..0];
    defer c.CFRelease(window_list);

    const count: usize = @intCast(c.CFArrayGetCount(window_list));
    var out_count: usize = 0;
    var first_window: bool = true;

    for (0..count) |i| {
        if (out_count >= out.len) break;

        const dict: c.CFDictionaryRef = @ptrCast(c.CFArrayGetValueAtIndex(window_list, @intCast(i)));

        const layer = getDictInt(dict, c.kCGWindowLayer) orelse continue;
        if (layer != 0) continue;

        const wid = getDictInt(dict, c.kCGWindowNumber) orelse continue;
        const pid = getDictInt(dict, c.kCGWindowOwnerPID) orelse continue;
        const bounds = getDictRect(dict, c.kCGWindowBounds) orelse continue;
        const app = getDictStringBuf(dict, c.kCGWindowOwnerName, &app_name_storage[out_count]) orelse continue;

        if (std.mem.eql(u8, app, "yabai") or std.mem.eql(u8, app, "borders")) continue;

        const is_focused = first_window;
        first_window = false;

        out[out_count] = .{
            .id = @intCast(wid),
            .pid = @intCast(pid),
            .app = app,
            .frame = .{ .x = bounds.x, .y = bounds.y, .w = bounds.w, .h = bounds.h },
            .is_focused = is_focused,
        };
        out_count += 1;
    }

    return out[0..out_count];
}

pub fn activateApp(pid: i32) bool {
    var psn: c.ProcessSerialNumber = undefined;
    if (c.GetProcessForPID(@intCast(pid), &psn) != 0) return false;
    return c.SetFrontProcessWithOptions(&psn, c.kSetFrontProcessFrontWindowOnly) == 0;
}

extern fn _AXUIElementGetWindow(c.AXUIElementRef, *c.CGWindowID) c.AXError;

pub fn focusWindow(window: Window) bool {
    const app_ref = c.AXUIElementCreateApplication(@intCast(window.pid));
    defer c.CFRelease(app_ref);

    var windows_ref: c.CFTypeRef = null;
    if (c.AXUIElementCopyAttributeValue(app_ref, cfstr("AXWindows"), &windows_ref) != c.kAXErrorSuccess) {
        return false;
    }
    defer c.CFRelease(windows_ref);

    const windows_array: c.CFArrayRef = @ptrCast(windows_ref);
    const win_count: usize = @intCast(c.CFArrayGetCount(windows_array));

    for (0..win_count) |i| {
        const win_ref: c.AXUIElementRef = @ptrCast(c.CFArrayGetValueAtIndex(windows_array, @intCast(i)));
        var wid: c.CGWindowID = 0;
        if (_AXUIElementGetWindow(win_ref, &wid) == c.kAXErrorSuccess and wid == window.id) {
            _ = c.AXUIElementPerformAction(win_ref, cfstr("AXRaise"));
            _ = activateApp(window.pid);
            return true;
        }
    }
    return false;
}

fn getDictInt(dict: c.CFDictionaryRef, key: c.CFStringRef) ?i64 {
    var value: ?*const anyopaque = null;
    if (c.CFDictionaryGetValueIfPresent(dict, key, &value) == 0) return null;
    var num: i64 = 0;
    if (c.CFNumberGetValue(@ptrCast(value), c.kCFNumberSInt64Type, &num) == 0) return null;
    return num;
}

fn getDictRect(dict: c.CFDictionaryRef, key: c.CFStringRef) ?Frame {
    var value: ?*const anyopaque = null;
    if (c.CFDictionaryGetValueIfPresent(dict, key, &value) == 0) return null;
    var rect: c.CGRect = undefined;
    if (!c.CGRectMakeWithDictionaryRepresentation(@ptrCast(value), &rect)) return null;
    return .{ .x = rect.origin.x, .y = rect.origin.y, .w = rect.size.width, .h = rect.size.height };
}

fn getDictStringBuf(dict: c.CFDictionaryRef, key: c.CFStringRef, buf: []u8) ?[]const u8 {
    var value: ?*const anyopaque = null;
    if (c.CFDictionaryGetValueIfPresent(dict, key, &value) == 0) return null;
    const cf_str: c.CFStringRef = @ptrCast(value);
    if (c.CFStringGetCString(cf_str, buf.ptr, @intCast(buf.len), c.kCFStringEncodingUTF8) == 0) return null;
    return std.mem.sliceTo(@as([*:0]const u8, @ptrCast(buf.ptr)), 0);
}

pub fn navigate(_: platform.Direction) ?[]const u8 {
    return null;
}
