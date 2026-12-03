const std = @import("std");
const Direction = @import("platform.zig").Direction;

const MAX_PANES = 64;
const FOCUS_POLL_TRIES = 20;
const FOCUS_POLL_MS = 25;

pub const Pane = struct {
    id: []const u8,
    active: bool,
    left: u32,
    top: u32,
    right: u32,
    bottom: u32,
};

/// Selects the pane on the edge we arrive from, in the active pane's row/column.
/// tmux's own {top}/{left}/... targets resolve from the window's center instead.
/// After a window switch, acts on the session of the tmux client that gains
/// focus, not on the one that ran us; gives up if none does.
pub fn selectEdgePane(io: std.Io, arena: std.mem.Allocator, dir: Direction, switched: bool, in_tmux: bool) void {
    const session = if (switched) waitForFocusedSession(io, arena, in_tmux) orelse return else null;

    const format = "#{pane_active}\t#{pane_id}\t#{pane_left}\t#{pane_top}\t#{pane_right}\t#{pane_bottom}";
    const out = if (session) |s|
        run(io, arena, &.{ "tmux", "list-panes", "-t", s, "-F", format })
    else
        run(io, arena, &.{ "tmux", "list-panes", "-F", format });

    var buf: [MAX_PANES]Pane = undefined;
    const target = edgePane(parsePanes(out orelse return, &buf), dir) orelse return;
    if (target.active) return;
    _ = run(io, arena, &.{ "tmux", "select-pane", "-t", target.id });
}

fn waitForFocusedSession(io: std.Io, arena: std.mem.Allocator, in_tmux: bool) ?[]const u8 {
    const prev = if (in_tmux) run(io, arena, &.{ "tmux", "display-message", "-p", "#{client_name}" }) else null;

    // the focus-in from the newly focused window reaches tmux asynchronously
    for (0..FOCUS_POLL_TRIES) |_| {
        const clients = run(io, arena, &.{ "tmux", "list-clients", "-F", "#{client_flags}\t#{client_name}\t#{session_id}" }) orelse return null;
        if (focusedSession(clients, prev)) |s| return s;
        io.sleep(.fromMilliseconds(FOCUS_POLL_MS), .awake) catch return null;
    }
    return null;
}

/// Session of the first focused client in `list-clients` output, other than `prev`.
fn focusedSession(clients: []const u8, prev: ?[]const u8) ?[]const u8 {
    var lines = std.mem.tokenizeScalar(u8, clients, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, '\t');
        const flags = fields.next() orelse continue;
        const name = fields.next() orelse continue;
        const session = fields.next() orelse continue;
        if (prev) |p| if (std.mem.eql(u8, name, p)) continue;

        var it = std.mem.splitScalar(u8, flags, ',');
        while (it.next()) |flag| {
            if (std.mem.eql(u8, flag, "focused")) return session;
        }
    }
    return null;
}

fn parsePanes(out: []const u8, buf: []Pane) []Pane {
    var n: usize = 0;
    var lines = std.mem.tokenizeScalar(u8, out, '\n');
    while (lines.next()) |line| {
        if (n == buf.len) break;
        var f = std.mem.splitScalar(u8, line, '\t');
        const active = f.next() orelse continue;
        const id = f.next() orelse continue;
        buf[n] = .{
            .active = std.mem.eql(u8, active, "1"),
            .id = id,
            .left = parseField(&f) orelse continue,
            .top = parseField(&f) orelse continue,
            .right = parseField(&f) orelse continue,
            .bottom = parseField(&f) orelse continue,
        };
        n += 1;
    }
    return buf[0..n];
}

fn parseField(f: *std.mem.SplitIterator(u8, .scalar)) ?u32 {
    return std.fmt.parseInt(u32, f.next() orelse return null, 10) catch null;
}

/// The pane on the edge opposite `dir` closest to the active pane's row/column.
fn edgePane(panes: []const Pane, dir: Direction) ?Pane {
    var active: ?Pane = null;
    var edge: u32 = switch (dir) {
        .south, .east => std.math.maxInt(u32),
        .north, .west => 0,
    };
    for (panes) |p| {
        if (p.active) active = p;
        edge = switch (dir) {
            .south => @min(edge, p.top),
            .north => @max(edge, p.bottom),
            .east => @min(edge, p.left),
            .west => @max(edge, p.right),
        };
    }
    const a = active orelse return null;
    const vertical = dir == .north or dir == .south;
    const center = if (vertical) (a.left + a.right) / 2 else (a.top + a.bottom) / 2;

    var best: ?Pane = null;
    var best_dist: u32 = std.math.maxInt(u32);
    for (panes) |p| {
        const at_edge = switch (dir) {
            .south => p.top == edge,
            .north => p.bottom == edge,
            .east => p.left == edge,
            .west => p.right == edge,
        };
        if (!at_edge) continue;

        const lo, const hi = if (vertical) .{ p.left, p.right } else .{ p.top, p.bottom };
        const dist = if (center < lo) lo - center else if (center > hi) center - hi else 0;
        if (dist < best_dist) {
            best_dist = dist;
            best = p;
        }
    }
    return best;
}

fn run(io: std.Io, arena: std.mem.Allocator, argv: []const []const u8) ?[]const u8 {
    const result = std.process.run(arena, io, .{ .argv = argv }) catch return null;
    if (!result.term.success()) return null;
    return std.mem.trimEnd(u8, result.stdout, "\n");
}

// left | top-right / bottom-right, as `list-panes` reports a 200x50 window
const layout =
    "0\t%0\t0\t0\t99\t49\n" ++
    "0\t%1\t101\t0\t199\t24\n" ++
    "1\t%2\t101\t26\t199\t49\n";

test "wrapping south from bottom-right stays in the right column" {
    var buf: [MAX_PANES]Pane = undefined;
    const panes = parsePanes(layout, &buf);
    try std.testing.expectEqual(3, panes.len);
    try std.testing.expectEqualStrings("%1", edgePane(panes, .south).?.id);
}

test "wrapping east lands on the left pane" {
    var buf: [MAX_PANES]Pane = undefined;
    try std.testing.expectEqualStrings("%0", edgePane(parsePanes(layout, &buf), .east).?.id);
}

test "wrapping north from top-right stays in the right column" {
    const top_active =
        "0\t%0\t0\t0\t99\t49\n" ++
        "1\t%1\t101\t0\t199\t24\n" ++
        "0\t%2\t101\t26\t199\t49\n";
    var buf: [MAX_PANES]Pane = undefined;
    try std.testing.expectEqualStrings("%2", edgePane(parsePanes(top_active, &buf), .north).?.id);
}

test "single pane is its own edge" {
    var buf: [MAX_PANES]Pane = undefined;
    try std.testing.expect(edgePane(parsePanes("1\t%0\t0\t0\t199\t49\n", &buf), .south).?.active);
}

test "focused session skips the client we came from" {
    const clients =
        "attached,focused,UTF-8\t/dev/ttys001\t$0\n" ++
        "attached,UTF-8\t/dev/ttys002\t$1\n" ++
        "attached,focused,UTF-8\t/dev/ttys003\t$2\n";
    try std.testing.expectEqualStrings("$2", focusedSession(clients, "/dev/ttys001").?);
    try std.testing.expectEqualStrings("$0", focusedSession(clients, null).?);
    try std.testing.expectEqual(null, focusedSession("attached,UTF-8\t/dev/ttys002\t$1\n", null));
}
