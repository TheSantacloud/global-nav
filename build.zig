const std = @import("std");

const Backend = enum { native, yabai };

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.builtin.OptimizeMode, "optimize", "Optimization mode") orelse .fast;
    const backend = b.option(Backend, "backend", "Window manager backend (native or yabai)") orelse .native;

    const options = b.addOptions();
    options.addOption(Backend, "backend", backend);

    const root = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    root.addOptions("build_options", options);

    if (target.result.os.tag == .macos and backend == .native) {
        const c = b.addTranslateC(.{
            .root_source_file = b.path("src/platform/macos.h"),
            .target = target,
            .optimize = optimize,
        });
        root.addImport("c", c.createModule());
        root.linkFramework("CoreGraphics", .{});
        root.linkFramework("ApplicationServices", .{});
    }

    const exe = b.addExecutable(.{ .name = "global-nav", .root_module = root });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run the app").dependOn(&run_cmd.step);

    const run_test = b.addRunArtifact(b.addTest(.{ .root_module = root }));
    b.step("test", "Run tests").dependOn(&run_test.step);
}
