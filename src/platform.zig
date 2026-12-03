const builtin = @import("builtin");
const build_options = @import("build_options");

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
    .macos => switch (build_options.backend) {
        .native => @import("platform/macos.zig"),
        .yabai => @import("platform/yabai.zig"),
    },
    else => @compileError("Unsupported OS"),
};

pub const Direction = enum { west, east, north, south };

/// Result of a backend that moves focus itself.
pub const Navigation = struct {
    app: []const u8,
    /// Whether focus moved to another window.
    switched: bool,
};

pub const getWindows = impl.getWindows;
pub const focusWindow = impl.focusWindow;
pub const activateApp = impl.activateApp;
pub const navigate = impl.navigate;
