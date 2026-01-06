//! # Database Connection Pool Module
//!
//! Manages PostgreSQL database connections using pg.zig's connection pooling.
//! Supports SSL connections for cloud-hosted databases like Neon DB.
//!
//! ## Features
//! - Connection pooling (default 10 connections)
//! - SSL/TLS support for secure connections
//! - URI-based configuration
//! - Automatic connection management
//!
//! ## Usage
//! ```zig
//! const pool = try pool_mod.init(allocator, "postgresql://user:pass@host/db");
//! defer pool.deinit();
//!
//! // Use pool in queries
//! var result = pool.query("SELECT * FROM users", .{});
//! ```

const std = @import("std");
const pg = @import("pg");
const logger = @import("../logger.zig");

/// Type alias for pg.zig's connection pool.
///
/// Exposed for use in handler function signatures where the pool
/// is injected as a dependency.
pub const Pool = pg.Pool;

/// Initializes a new database connection pool.
///
/// Parses the database URL and creates a connection pool with the
/// configured size and timeout settings.
///
/// ## Parameters
/// - `allocator`: Memory allocator for pool internals
/// - `database_url`: PostgreSQL connection string
///
/// ## Connection URL Format
/// ```
/// postgresql://username:password@host:port/database?sslmode=require
/// ```
///
/// For Neon DB and other cloud providers, SSL mode is typically required:
/// ```
/// postgresql://user:pass@ep-cool-name.region.aws.neon.tech/neondb?sslmode=require
/// ```
///
/// ## Pool Configuration
/// - Size: 10 connections
/// - Timeout: 10 seconds
///
/// ## Returns
/// A pointer to the initialized connection pool.
///
/// ## Errors
/// - `InvalidDatabaseUrl`: URL parsing failed
/// - Connection errors from pg.zig
///
/// ## Example
/// ```zig
/// var pool = try pool_mod.init(allocator, cfg.database_url);
/// defer pool.deinit();
/// ```
pub fn init(allocator: std.mem.Allocator, database_url: []const u8) !*Pool {
    const uri = std.Uri.parse(database_url) catch |err| {
        logger.errf("Failed to parse DATABASE_URL: {}", .{err}, null);
        return error.InvalidDatabaseUrl;
    };

    return Pool.initUri(allocator, uri, .{
        .size = 10,
        .timeout = 10_000,
    });
}
