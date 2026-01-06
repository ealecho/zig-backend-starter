//! # Todo Model Module
//!
//! Defines the Todo data structure and provides database operations
//! for todo management including CRUD operations.
//!
//! ## Features
//! - Todo struct with all database fields
//! - Response struct for API output
//! - Full CRUD operations (Create, Read, Update, Delete)
//! - User-scoped queries (todos are private to each user)
//! - Partial update support (PATCH operations)
//!
//! ## Database Table
//! ```sql
//! CREATE TABLE todos (
//!     id SERIAL PRIMARY KEY,
//!     user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
//!     title VARCHAR(255) NOT NULL,
//!     description TEXT,
//!     is_done BOOLEAN NOT NULL DEFAULT FALSE,
//!     created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
//!     updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
//! );
//! ```
//!
//! ## Usage
//! ```zig
//! // Create a todo
//! const todo = try Todo.create(allocator, pool, user_id, "Buy groceries", "Milk, eggs");
//!
//! // List all todos for a user
//! const todos = try Todo.findAllByUser(allocator, pool, user_id);
//!
//! // Update a todo
//! if (try Todo.update(allocator, pool, todo_id, user_id, "Updated title", null, true)) |updated| {
//!     // Todo updated successfully
//! }
//! ```

const std = @import("std");
const pg = @import("pg");
const logger = @import("../logger.zig");

/// Complete todo record from the database.
///
/// Contains all fields including the user_id foreign key.
/// Used internally; `TodoResponse` is returned to API clients.
pub const Todo = struct {
    /// Unique todo identifier (primary key).
    id: i32,

    /// ID of the user who owns this todo.
    user_id: i32,

    /// Todo title/summary (required).
    title: []const u8,

    /// Optional detailed description.
    description: ?[]const u8,

    /// Completion status (true = done).
    is_done: bool,

    /// Unix timestamp of creation.
    created_at: i64,

    /// Unix timestamp of last update.
    updated_at: i64,
};

/// Todo response structure for API output.
///
/// Excludes the `user_id` field since todos are always
/// returned in the context of the authenticated user.
pub const TodoResponse = struct {
    /// Unique todo identifier.
    id: i32,

    /// Todo title/summary.
    title: []const u8,

    /// Optional detailed description.
    description: ?[]const u8,

    /// Completion status.
    is_done: bool,

    /// Unix timestamp of creation.
    created_at: i64,

    /// Unix timestamp of last update.
    updated_at: i64,
};

/// Retrieves all todos for a specific user.
///
/// Returns todos ordered by creation date (newest first).
/// Only returns todos belonging to the specified user.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `user_id`: ID of the user whose todos to retrieve
///
/// ## Returns
/// Slice of `TodoResponse` structs. Caller owns the memory.
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// const todos = try Todo.findAllByUser(allocator, pool, user_id);
/// for (todos) |todo| {
///     std.debug.print("{s}: {s}\n", .{
///         if (todo.is_done) "[x]" else "[ ]",
///         todo.title,
///     });
/// }
/// ```
pub fn findAllByUser(allocator: std.mem.Allocator, pool: *pg.Pool, user_id: i32) ![]TodoResponse {
    var result = pool.queryOpts(
        \\SELECT id, title, description, is_done,
        \\       EXTRACT(EPOCH FROM created_at)::bigint as created_at,
        \\       EXTRACT(EPOCH FROM updated_at)::bigint as updated_at
        \\FROM todos WHERE user_id = $1 ORDER BY created_at DESC
    ,
        .{user_id},
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to query todos: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    var todos: std.ArrayList(TodoResponse) = .empty;
    errdefer todos.deinit(allocator);

    var mapper = result.mapper(TodoResponse, .{ .allocator = allocator });
    while (try mapper.next()) |todo| {
        try todos.append(allocator, todo);
    }

    return todos.toOwnedSlice(allocator);
}

/// Finds a specific todo by ID for a user.
///
/// Only returns the todo if it belongs to the specified user.
/// This ensures users can only access their own todos.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `id`: Todo ID to find
/// - `user_id`: ID of the user (for ownership verification)
///
/// ## Returns
/// - `?TodoResponse`: The todo if found and owned by user, `null` otherwise
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// if (try Todo.findById(allocator, pool, todo_id, user_id)) |todo| {
///     // Todo found and belongs to user
///     std.debug.print("Title: {s}\n", .{todo.title});
/// } else {
///     return error.TodoNotFound;
/// }
/// ```
pub fn findById(allocator: std.mem.Allocator, pool: *pg.Pool, id: i32, user_id: i32) !?TodoResponse {
    var result = pool.queryOpts(
        \\SELECT id, title, description, is_done,
        \\       EXTRACT(EPOCH FROM created_at)::bigint as created_at,
        \\       EXTRACT(EPOCH FROM updated_at)::bigint as updated_at
        \\FROM todos WHERE id = $1 AND user_id = $2
    ,
        .{ id, user_id },
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to query todo by id: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    if (try result.next()) |row| {
        return row.to(TodoResponse, .{ .allocator = allocator }) catch |err| {
            logger.errf("Failed to map todo row: {}", .{err}, null);
            return err;
        };
    }
    return null;
}

/// Creates a new todo for a user.
///
/// Creates a todo with the specified title and optional description.
/// The todo starts with `is_done = false`.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `user_id`: ID of the user creating the todo
/// - `title`: Todo title (required, non-empty)
/// - `description`: Optional detailed description
///
/// ## Returns
/// The created `TodoResponse` with populated `id` and timestamps.
///
/// ## Errors
/// - `InsertFailed`: Database insert returned no rows
/// - `PG`: Database error
///
/// ## Example
/// ```zig
/// const todo = try Todo.create(
///     allocator,
///     pool,
///     user_id,
///     "Buy groceries",
///     "Milk, eggs, bread",
/// );
/// std.debug.print("Created todo #{d}\n", .{todo.id});
/// ```
pub fn create(allocator: std.mem.Allocator, pool: *pg.Pool, user_id: i32, title: []const u8, description: ?[]const u8) !TodoResponse {
    var result = pool.queryOpts(
        \\INSERT INTO todos (user_id, title, description)
        \\VALUES ($1, $2, $3)
        \\RETURNING id, title, description, is_done,
        \\          EXTRACT(EPOCH FROM created_at)::bigint as created_at,
        \\          EXTRACT(EPOCH FROM updated_at)::bigint as updated_at
    ,
        .{ user_id, title, description },
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to create todo: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    if (try result.next()) |row| {
        return row.to(TodoResponse, .{ .allocator = allocator }) catch |err| {
            logger.errf("Failed to map created todo row: {}", .{err}, null);
            return err;
        };
    }
    return error.InsertFailed;
}

/// Fully updates a todo (PUT operation).
///
/// Replaces all mutable fields of the todo. All fields are required.
/// Use `patch()` for partial updates.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `id`: Todo ID to update
/// - `user_id`: ID of the user (for ownership verification)
/// - `title`: New title (required)
/// - `description`: New description (can be null)
/// - `is_done`: New completion status
///
/// ## Returns
/// - `?TodoResponse`: Updated todo if found, `null` if not found or not owned
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// if (try Todo.update(allocator, pool, 1, user_id, "New title", null, true)) |todo| {
///     std.debug.print("Updated: {s}\n", .{todo.title});
/// } else {
///     return error.TodoNotFound;
/// }
/// ```
pub fn update(allocator: std.mem.Allocator, pool: *pg.Pool, id: i32, user_id: i32, title: []const u8, description: ?[]const u8, is_done: bool) !?TodoResponse {
    var result = pool.queryOpts(
        \\UPDATE todos SET title = $1, description = $2, is_done = $3, updated_at = NOW()
        \\WHERE id = $4 AND user_id = $5
        \\RETURNING id, title, description, is_done,
        \\          EXTRACT(EPOCH FROM created_at)::bigint as created_at,
        \\          EXTRACT(EPOCH FROM updated_at)::bigint as updated_at
    ,
        .{ title, description, is_done, id, user_id },
        .{ .column_names = true },
    ) catch |err| {
        logger.errf("Failed to update todo: {}", .{err}, null);
        return err;
    };
    defer result.deinit();

    if (try result.next()) |row| {
        return row.to(TodoResponse, .{ .allocator = allocator }) catch |err| {
            logger.errf("Failed to map updated todo row: {}", .{err}, null);
            return err;
        };
    }
    return null;
}

/// Partially updates a todo (PATCH operation).
///
/// Only updates fields that are provided (non-null).
/// Fields set to `null` retain their current values.
///
/// ## Parameters
/// - `allocator`: Memory allocator for result data
/// - `pool`: Database connection pool
/// - `id`: Todo ID to update
/// - `user_id`: ID of the user (for ownership verification)
/// - `title`: New title, or null to keep current
/// - `description`: New description, or null to keep current
/// - `is_done`: New completion status, or null to keep current
///
/// ## Returns
/// - `?TodoResponse`: Updated todo if found, `null` if not found or not owned
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// // Only update the is_done field
/// if (try Todo.patch(allocator, pool, 1, user_id, null, null, true)) |todo| {
///     std.debug.print("Marked as done: {s}\n", .{todo.title});
/// }
/// ```
pub fn patch(allocator: std.mem.Allocator, pool: *pg.Pool, id: i32, user_id: i32, title: ?[]const u8, description: ?[]const u8, is_done: ?bool) !?TodoResponse {
    // First get the current todo
    const current = try findById(allocator, pool, id, user_id) orelse return null;

    // Apply patches
    const new_title = title orelse current.title;
    const new_description = if (description) |d| d else current.description;
    const new_is_done = is_done orelse current.is_done;

    return update(allocator, pool, id, user_id, new_title, new_description, new_is_done);
}

/// Deletes a todo.
///
/// Permanently removes the todo from the database.
/// Only deletes if the todo belongs to the specified user.
///
/// ## Parameters
/// - `pool`: Database connection pool
/// - `id`: Todo ID to delete
/// - `user_id`: ID of the user (for ownership verification)
///
/// ## Returns
/// - `true`: Todo was deleted
/// - `false`: Todo not found or not owned by user
///
/// ## Errors
/// Returns database errors if the query fails.
///
/// ## Example
/// ```zig
/// if (try Todo.delete(pool, todo_id, user_id)) {
///     std.debug.print("Todo deleted\n", .{});
/// } else {
///     return error.TodoNotFound;
/// }
/// ```
pub fn delete(pool: *pg.Pool, id: i32, user_id: i32) !bool {
    const affected = pool.exec(
        \\DELETE FROM todos WHERE id = $1 AND user_id = $2
    , .{ id, user_id }) catch |err| {
        logger.errf("Failed to delete todo: {}", .{err}, null);
        return err;
    };

    return if (affected) |count| count > 0 else false;
}
