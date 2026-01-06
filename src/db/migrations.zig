//! # Database Migrations Module
//!
//! Handles database schema setup and migrations.
//! Creates tables and indexes if they don't exist.
//!
//! ## Tables Created
//! - `users`: User accounts with authentication data
//! - `todos`: Todo items linked to users
//!
//! ## Migration Strategy
//! Uses `CREATE TABLE IF NOT EXISTS` for idempotent migrations.
//! Safe to run multiple times without side effects.
//!
//! ## Usage
//! ```zig
//! try migrations.run(pool);
//! ```
//!
//! ## Note
//! For production systems with evolving schemas, consider using
//! a versioned migration system instead of this simple approach.

const std = @import("std");
const pg = @import("pg");
const logger = @import("../logger.zig");

/// Runs all database migrations.
///
/// Creates the required database tables and indexes if they don't exist.
/// This function is idempotent and safe to call on every application startup.
///
/// ## Tables Created
///
/// ### users
/// | Column | Type | Constraints |
/// |--------|------|-------------|
/// | id | SERIAL | PRIMARY KEY |
/// | username | VARCHAR(255) | NOT NULL, UNIQUE |
/// | email | VARCHAR(255) | NOT NULL, UNIQUE |
/// | password_hash | VARCHAR(255) | NOT NULL |
/// | created_at | TIMESTAMPTZ | DEFAULT NOW() |
///
/// ### todos
/// | Column | Type | Constraints |
/// |--------|------|-------------|
/// | id | SERIAL | PRIMARY KEY |
/// | user_id | INTEGER | NOT NULL, FK → users(id) ON DELETE CASCADE |
/// | title | VARCHAR(255) | NOT NULL |
/// | description | TEXT | nullable |
/// | is_done | BOOLEAN | NOT NULL, DEFAULT FALSE |
/// | created_at | TIMESTAMPTZ | DEFAULT NOW() |
/// | updated_at | TIMESTAMPTZ | DEFAULT NOW() |
///
/// ## Indexes Created
/// - `idx_todos_user_id`: Index on `todos.user_id` for faster lookups
///
/// ## Parameters
/// - `pool`: Database connection pool
///
/// ## Errors
/// Returns an error if any migration SQL statement fails.
///
/// ## Example
/// ```zig
/// var pool = try pool_mod.init(allocator, cfg.database_url);
/// defer pool.deinit();
///
/// try migrations.run(pool);
/// logger.info("Migrations completed", null);
/// ```
pub fn run(pool: *pg.Pool) !void {
    logger.info("Running database migrations...", null);

    // Acquire a connection to run migrations and capture errors
    var conn = pool.acquire() catch |err| {
        logger.errf("Failed to acquire database connection: {}", .{err}, null);
        return err;
    };
    defer pool.release(conn);

    // Create users table
    _ = conn.exec(
        \\CREATE TABLE IF NOT EXISTS users (
        \\    id SERIAL PRIMARY KEY,
        \\    username VARCHAR(255) NOT NULL UNIQUE,
        \\    email VARCHAR(255) NOT NULL UNIQUE,
        \\    password_hash VARCHAR(255) NOT NULL,
        \\    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
        \\)
    , .{}) catch |err| {
        logConnError(conn, "Failed to create users table");
        return err;
    };

    // Create todos table
    _ = conn.exec(
        \\CREATE TABLE IF NOT EXISTS todos (
        \\    id SERIAL PRIMARY KEY,
        \\    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        \\    title VARCHAR(255) NOT NULL,
        \\    description TEXT,
        \\    is_done BOOLEAN NOT NULL DEFAULT FALSE,
        \\    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
        \\    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
        \\)
    , .{}) catch |err| {
        logConnError(conn, "Failed to create todos table");
        return err;
    };

    // Create index on todos.user_id for faster lookups
    _ = conn.exec(
        \\CREATE INDEX IF NOT EXISTS idx_todos_user_id ON todos(user_id)
    , .{}) catch |err| {
        logConnError(conn, "Failed to create index");
        return err;
    };

    logger.success("Database migrations completed successfully", null);
}

/// Logs detailed PostgreSQL error information from a connection.
///
/// Extracts and logs the error message, code, detail, and hint
/// from the connection's last error for debugging purposes.
fn logConnError(conn: *pg.Conn, context: []const u8) void {
    if (conn.err) |pg_err| {
        logger.errf("{s}: {s}", .{ context, pg_err.message }, null);
        if (pg_err.code.len > 0) {
            logger.errf("  Error code: {s}", .{pg_err.code}, null);
        }
        if (pg_err.detail) |detail| {
            logger.errf("  Detail: {s}", .{detail}, null);
        }
        if (pg_err.hint) |hint| {
            logger.errf("  Hint: {s}", .{hint}, null);
        }
    } else {
        logger.errf("{s}: Unknown PostgreSQL error", .{context}, null);
    }
}
