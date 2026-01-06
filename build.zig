const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Get dependencies
    const tokamak_dep = b.dependency("tokamak", .{
        .target = target,
        .optimize = optimize,
    });

    // pg.zig with OpenSSL support enabled
    const pg_dep = b.dependency("pg", .{
        .target = target,
        .optimize = optimize,
        .openssl_include_path = @as([]const u8, "/opt/homebrew/opt/openssl@3/include"),
        .openssl_lib_path = @as([]const u8, "/opt/homebrew/opt/openssl@3/lib"),
    });

    const jwt_dep = b.dependency("jwt", .{
        .target = target,
        .optimize = optimize,
    });
    const logly_dep = b.dependency("logly", .{
        .target = target,
        .optimize = optimize,
    });
    const dotenv_dep = b.dependency("dotenv", .{
        .target = target,
        .optimize = optimize,
    });

    // Create executable
    const exe = b.addExecutable(.{
        .name = "zig-todo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "tokamak", .module = tokamak_dep.module("tokamak") },
                .{ .name = "pg", .module = pg_dep.module("pg") },
                .{ .name = "jwt", .module = jwt_dep.module("jwt") },
                .{ .name = "logly", .module = logly_dep.module("logly") },
                .{ .name = "dotenv", .module = dotenv_dep.module("dotenv") },
            },
        }),
    });

    // Link OpenSSL for pg.zig SSL support (required for Neon PostgreSQL)
    exe.linkSystemLibrary("ssl");
    exe.linkSystemLibrary("crypto");
    exe.linkLibC();

    b.installArtifact(exe);

    // Run step
    const run_step = b.step("run", "Run the server");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    // Test step
    const exe_tests = b.addTest(.{
        .root_module = exe.root_module,
    });
    const run_exe_tests = b.addRunArtifact(exe_tests);
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_exe_tests.step);
}
