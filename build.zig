const std = @import("std");

const Backend = enum { native, yabai };

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.builtin.OptimizeMode, "optimize", "Optimization mode") orelse .ReleaseFast;
    const backend = b.option(Backend, "backend", "Window manager backend (native or yabai)") orelse .native;

    const exe = b.addExecutable(.{
        .name = "global-nav",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const options = b.addOptions();
    options.addOption(Backend, "backend", backend);
    exe.root_module.addOptions("build_options", options);

    if (target.result.os.tag == .macos and backend == .native) {
        exe.linkFramework("CoreGraphics");
        exe.linkFramework("ApplicationServices");
    }

    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| run_cmd.addArgs(args);

    b.step("run", "Run the app").dependOn(&run_cmd.step);

    const test_step = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    test_step.root_module.addOptions("build_options", options);

    if (target.result.os.tag == .macos and backend == .native) {
        test_step.linkFramework("CoreGraphics");
        test_step.linkFramework("ApplicationServices");
    }

    const run_test = b.addRunArtifact(test_step);
    b.step("test", "Run tests").dependOn(&run_test.step);
}
