//! # User Model Module
//!
//! Defines the User data structure and provides database operations
//! for user management including creation and lookup queries.
//!
//! ## Features
//! - User struct with all database fields
//! - Public user struct (without sensitive data)
//! - CRUD operations via pg.zig
//! - Lookup by ID, email, or username
//!
//! ## Database Table
//! ```sql
//! CREATE TABLE users (
//!     id SERIAL PRIMARY KEY,
//!     username VARCHAR(255) NOT NULL UNIQUE,
//!     email VARCHAR(255) NOT NULL UNIQUE,
//!     password_hash VARCHAR(255) NOT NULL,
//!     created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
//! );
//! ```
//!
//! ## Usage
//! ```zig
//! // Find user by email
//! if (try User.findByEmail(allocator, pool, "user@example.com")) |user| {
//!     std.debug.print("Found user: {s}\n", .{user.username});
//! }
//!
//! // Create new user
//! const user = try User.create(allocator, pool, "john", "john@example.com", hash);
//! ```

const std = @import("std");
const pg = @import("pg");
const logger = @import("../logger.zig");

/// Complete user record from the database.
///
/// Contains all fields including the password hash.
/// Use `UserPublic` when returning user data to API clients.
///
/// ## Fields
/// - `id`: Unique user identifier (auto-generated)
/// - `username`: Unique username (3+ characters)
/// - `email`: Unique email address
/// - `password_hash`: Argon2id password hash
/// - `created_at`: Unix timestamp of account creation
pub const User = struct {
    /// Unique user identifier (primary key).
    id: i32,

    /// Unique username for display and login.
    /// Must be at least 3 characters.
    username: []const u8,

    /// Unique email address for login and notifications.
    email: []const u8,

    /// Argon2id hash of the user's password.
    /// Never expose this field in API responses.
    password_hash: []const u8,

    /// Unix timestamp (seconds since epoch) of account creation.
    created_at: i64,
};

/// Public user data structure for API responses.
///
/// Contains only non-sensitive user information suitable
/// for returning to API clients.
pub const UserPublic = struct {
    /// Unique user identifier.
    id: i32,

    /// User's display name.
    username: []const u8,

    /// User's email address.
    email: []const u8,
};

/// Finds a user by their email address.
///
/// Performs a case-sensitive lookup on the email field.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `email`: Email address to search for
///
/// ## Returns
/// - `?User`: The user if found, `null` otherwise
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// if (try User.findByEmail(allocator, pool, "user@example.com")) |user| {
///     // User found, verify password
///     if (password_utils.verify(allocator, password, user.password_hash)) {
///         // Login successful
///     }
/// } else {
///     // User not found
///     return error.InvalidCredentials;
/// }
/// ```
pub fn findByEmail(allocator: std.mem.Allocator, pool: *pg.Pool, email: []const u8) !?User {
    var result = pool.queryOpts(
        \\SELECT id, username, email, password_hash, 
        \\       EXTRACT(EPOCH FROM created_at)::bigint as created_at
        \\FROM users WHERE email = $1
    ,
        .{email},
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to query user by email: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    if (try result.next()) |row| {
        return row.to(User, .{ .allocator = allocator }) catch |err| {
            logger.errf("Failed to map user row: {}", .{err}, null);
            return err;
        };
    }
    return null;
}

/// Finds a user by their username.
///
/// Performs a case-sensitive lookup on the username field.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `username`: Username to search for
///
/// ## Returns
/// - `?User`: The user if found, `null` otherwise
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// if (try User.findByUsername(allocator, pool, "johndoe")) |user| {
///     // Username already taken
///     return error.UsernameAlreadyExists;
/// }
/// ```
pub fn findByUsername(allocator: std.mem.Allocator, pool: *pg.Pool, username: []const u8) !?User {
    var result = pool.queryOpts(
        \\SELECT id, username, email, password_hash,
        \\       EXTRACT(EPOCH FROM created_at)::bigint as created_at
        \\FROM users WHERE username = $1
    ,
        .{username},
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to query user by username: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    if (try result.next()) |row| {
        return row.to(User, .{ .allocator = allocator }) catch |err| {
            logger.errf("Failed to map user row: {}", .{err}, null);
            return err;
        };
    }
    return null;
}

/// Finds a user by their ID.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `id`: User ID to search for
///
/// ## Returns
/// - `?User`: The user if found, `null` otherwise
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// if (try User.findById(allocator, pool, user_id)) |user| {
///     std.debug.print("User: {s}\n", .{user.username});
/// }
/// ```
pub fn findById(allocator: std.mem.Allocator, pool: *pg.Pool, id: i32) !?User {
    var result = pool.queryOpts(
        \\SELECT id, username, email, password_hash,
        \\       EXTRACT(EPOCH FROM created_at)::bigint as created_at
        \\FROM users WHERE id = $1
    ,
        .{id},
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to query user by id: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    if (try result.next()) |row| {
        return row.to(User, .{ .allocator = allocator }) catch |err| {
            logger.errf("Failed to map user row: {}", .{err}, null);
            return err;
        };
    }
    return null;
}

/// Creates a new user in the database.
///
/// Inserts a new user record and returns the created user with
/// the auto-generated ID and timestamp.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `username`: Unique username (3+ characters)
/// - `email`: Unique email address
/// - `password_hash`: Pre-hashed password (use `password_utils.hash()`)
///
/// ## Returns
/// The created `User` with populated `id` and `created_at` fields.
///
/// ## Errors
/// - `InsertFailed`: Database insert returned no rows
/// - `PG`: Database constraint violation (duplicate email/username)
///
/// ## Example
/// ```zig
/// const hash = try password_utils.hash(allocator, "password123");
/// const user = try User.create(allocator, pool, "john", "john@example.com", hash);
/// std.debug.print("Created user with ID: {d}\n", .{user.id});
/// ```
///
/// ## Note
/// Validate username/email uniqueness before calling this function
/// to provide better error messages than database constraint errors.
pub fn create(allocator: std.mem.Allocator, pool: *pg.Pool, username: []const u8, email: []const u8, password_hash: []const u8) !User {
    var result = pool.queryOpts(
        \\INSERT INTO users (username, email, password_hash)
        \\VALUES ($1, $2, $3)
        \\RETURNING id, username, email, password_hash,
        \\          EXTRACT(EPOCH FROM created_at)::bigint as created_at
    ,
        .{ username, email, password_hash },
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to create user: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    if (try result.next()) |row| {
        return row.to(User, .{ .allocator = allocator }) catch |err| {
            logger.errf("Failed to map created user row: {}", .{err}, null);
            return err;
        };
    }
    return error.InsertFailed;
}
