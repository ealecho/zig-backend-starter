//! # Logger Module
//!
//! Provides a global logging interface wrapping the Logly logging library.
//! Configured for synchronous console output to ensure immediate log visibility.
//!
//! ## Features
//! - Console logging with ANSI color support
//! - Optional file logging
//! - Multiple log levels (trace, debug, info, success, warn, error, critical, fatal)
//! - Format string support for dynamic log messages
//!
//! ## Usage
//! ```zig
//! const logger = @import("logger.zig");
//!
//! // Initialize at application startup
//! try logger.init(allocator, .{});
//! defer logger.deinit();
//!
//! // Log messages
//! logger.info("Server starting...", null);
//! logger.infof("Listening on port {d}", .{8080}, null);
//! logger.err("Failed to connect", null);
//! ```
//!
//! ## Note on Async Output
//! By default, Logly uses async buffered output which can delay log visibility.
//! This module configures synchronous output (`async_write: false`) for immediate display.

const std = @import("std");
const logly = @import("logly");

/// Global logger instance.
/// Initialized via `init()` and cleaned up via `deinit()`.
var global_logger: ?*logly.Logger = null;

/// Allocator used for logger initialization.
/// Stored to ensure proper cleanup.
var logger_allocator: ?std.mem.Allocator = null;

/// Logger configuration options.
///
/// Controls logging behavior including output destinations and minimum log level.
pub const Config = struct {
    /// Enable file logging in addition to console output.
    ///
    /// When true, logs are written to both console and the file specified
    /// by `log_file_path`. File logging uses buffered async writes for performance.
    ///
    /// Default: false
    enable_file_logging: bool = false,

    /// Path to the log file.
    ///
    /// Only used when `enable_file_logging` is true.
    /// The directory must exist; the file will be created if it doesn't exist.
    ///
    /// Default: "logs/app.log"
    log_file_path: []const u8 = "logs/app.log",

    /// Minimum log level to display.
    ///
    /// Messages below this level are ignored.
    /// Levels in order: trace < debug < info < success < warn < error < critical < fatal
    ///
    /// Default: .info
    min_level: logly.Level = .info,
};

/// Initializes the global logger with the specified configuration.
///
/// Must be called before using any logging functions.
/// Call `deinit()` when the logger is no longer needed to clean up resources.
///
/// ## Parameters
/// - `allocator`: Memory allocator for logger internal allocations
/// - `config`: Logger configuration options
///
/// ## Errors
/// Returns an error if logger initialization or sink creation fails.
///
/// ## Example
/// ```zig
/// try logger.init(allocator, .{
///     .enable_file_logging = true,
///     .log_file_path = "logs/server.log",
///     .min_level = .debug,
/// });
/// defer logger.deinit();
/// ```
pub fn init(allocator: std.mem.Allocator, config: Config) !void {
    // Enable ANSI colors on Windows (no-op on Linux/macOS)
    _ = logly.Terminal.enableAnsiColors();

    // Create logger with custom config (auto_sink disabled so we can add our own)
    var log_config = logly.Config.default();
    log_config.level = config.min_level;
    log_config.auto_sink = false; // We'll add our own console sink
    log_config.show_filename = false;
    log_config.show_lineno = false;
    log_config.check_for_updates = false; // Disable update checks

    var logger = try logly.Logger.initWithConfig(allocator, log_config);

    // Add console sink with immediate output (async_write: false)
    _ = try logger.addSink(.{
        .path = null, // Console output
        .async_write = false, // Immediate output, no buffering
        .color = true,
        .enabled = true,
    });

    // Add file sink if enabled
    if (config.enable_file_logging) {
        _ = try logger.addSink(.{
            .path = config.log_file_path,
            .async_write = true, // File can be buffered
            .color = false,
        });
    }

    global_logger = logger;
    logger_allocator = allocator;
}

/// Deinitializes the global logger and releases resources.
///
/// Should be called when the application is shutting down.
/// After calling this, logging functions become no-ops until `init()` is called again.
pub fn deinit() void {
    if (global_logger) |logger| {
        logger.deinit();
        global_logger = null;
        logger_allocator = null;
    }
}

// ============================================================================
// Simple logging methods (no format arguments)
// ============================================================================

/// Logs a trace-level message (most verbose).
///
/// Use for detailed debugging information that is typically only needed
/// when diagnosing specific issues.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn trace(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.trace(msg, src) catch {};
    }
}

/// Logs a debug-level message.
///
/// Use for information useful during development and debugging.
/// Not typically shown in production.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn debug(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.debug(msg, src) catch {};
    }
}

/// Logs an info-level message.
///
/// Use for general informational messages about application state.
/// Examples: server started, configuration loaded, user logged in.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn info(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.info(msg, src) catch {};
    }
}

/// Logs a success-level message.
///
/// Use to indicate successful completion of important operations.
/// Examples: database connected, migration completed, user registered.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn success(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.success(msg, src) catch {};
    }
}

/// Logs a warning-level message.
///
/// Use for potentially problematic situations that don't prevent operation.
/// Examples: deprecated feature used, retry attempt, rate limit approaching.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn warn(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.warning(msg, src) catch {};
    }
}

/// Logs an error-level message.
///
/// Use for error conditions that affect a specific operation but don't crash the app.
/// Examples: database query failed, invalid user input, authentication failed.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn err(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.err(msg, src) catch {};
    }
}

/// Logs a critical-level message.
///
/// Use for severe error conditions that may affect multiple operations.
/// Examples: database connection lost, out of memory, configuration error.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn critical(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.critical(msg, src) catch {};
    }
}

/// Logs a fatal-level message.
///
/// Use for unrecoverable errors that will cause application termination.
/// Examples: required service unavailable, corrupted state detected.
///
/// ## Parameters
/// - `msg`: The message to log
/// - `src`: Optional source location for the log (usually pass `null`)
pub fn fatal(msg: []const u8, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.fatal(msg, src) catch {};
    }
}

// ============================================================================
// Formatted logging methods (with format arguments)
// ============================================================================

/// Logs a formatted trace-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.tracef("Processing item {d} of {d}", .{i, total}, null);
/// ```
pub fn tracef(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.tracef(fmt, args, src) catch {};
    }
}

/// Logs a formatted debug-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.debugf("Request headers: {any}", .{headers}, null);
/// ```
pub fn debugf(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.debugf(fmt, args, src) catch {};
    }
}

/// Logs a formatted info-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.infof("Server listening on port {d}", .{port}, null);
/// ```
pub fn infof(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.infof(fmt, args, src) catch {};
    }
}

/// Logs a formatted success-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.successf("User {s} registered with ID {d}", .{username, id}, null);
/// ```
pub fn successf(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.successf(fmt, args, src) catch {};
    }
}

/// Logs a formatted warning-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.warnf("Rate limit at {d}% for user {s}", .{percent, user_id}, null);
/// ```
pub fn warnf(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.warningf(fmt, args, src) catch {};
    }
}

/// Logs a formatted error-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.errf("Failed to query user: {}", .{err}, null);
/// ```
pub fn errf(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.errf(fmt, args, src) catch {};
    }
}

/// Logs a formatted critical-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.criticalf("Database connection lost: {s}", .{reason}, null);
/// ```
pub fn criticalf(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.criticalf(fmt, args, src) catch {};
    }
}

/// Logs a formatted fatal-level message.
///
/// ## Parameters
/// - `fmt`: Format string (same syntax as `std.fmt`)
/// - `args`: Arguments to format into the string
/// - `src`: Optional source location (usually pass `null`)
///
/// ## Example
/// ```zig
/// logger.fatalf("Unrecoverable error: {s}", .{message}, null);
/// ```
pub fn fatalf(comptime fmt: []const u8, args: anytype, src: ?std.builtin.SourceLocation) void {
    if (global_logger) |logger| {
        logger.fatalf(fmt, args, src) catch {};
    }
}
