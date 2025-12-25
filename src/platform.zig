const builtin = @import("builtin");

pub const Window = struct {
    id: u32,
    pid: i32,
    app: []const u8,
    frame: Frame,
    is_focused: bool,
};

pub const Frame = struct {
    x: f64,
    y: f64,
    w: f64,
    h: f64,
};

const impl = switch (builtin.os.tag) {
    .macos => @import("platform/macos.zig"),
    else => @compileError("Unsupported OS"),
};

pub const getWindows = impl.getWindows;
pub const focusWindow = impl.focusWindow;
pub const activateApp = impl.activateApp;
