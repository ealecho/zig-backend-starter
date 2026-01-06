//! Todo Handlers
//!
//! HTTP handlers for todo CRUD operations. All endpoints require JWT
//! authentication via the Authorization header. Todos are scoped to the
//! authenticated user.
//!
//! ## Endpoints
//! - `GET /api/todos` - List all todos for the authenticated user
//! - `POST /api/todos` - Create a new todo
//! - `GET /api/todos/:id` - Get a specific todo by ID
//! - `PUT /api/todos/:id` - Full update of a todo
//! - `PATCH /api/todos/:id` - Partial update of a todo
//! - `DELETE /api/todos/:id` - Delete a todo
//!
//! ## Authentication
//! All endpoints require a valid JWT token in the Authorization header:
//! ```
//! Authorization: Bearer <token>
//! ```
//!
//! ## Example Usage
//! ```bash
//! # List todos
//! curl http://localhost:8080/api/todos \
//!   -H "Authorization: Bearer <token>"
//!
//! # Create todo
//! curl -X POST http://localhost:8080/api/todos \
//!   -H "Authorization: Bearer <token>" \
//!   -H "Content-Type: application/json" \
//!   -d '{"title":"Buy groceries","description":"Milk, eggs, bread"}'
//! ```

const std = @import("std");
const tk = @import("tokamak");
const pg = @import("pg");

const config = @import("../config.zig");
const logger = @import("../logger.zig");
const Todo = @import("../models/todo.zig");
const jwt_utils = @import("../utils/jwt.zig");

/// Request body for creating a new todo.
pub const CreateTodoRequest = struct {
    /// Title of the todo (required, cannot be empty)
    title: []const u8,
    /// Optional description providing additional details
    description: ?[]const u8 = null,
};

/// Request body for full todo update (PUT).
///
/// All fields must be provided for a complete replacement.
pub const UpdateTodoRequest = struct {
    /// New title (required, cannot be empty)
    title: []const u8,
    /// New description (can be null to clear)
    description: ?[]const u8 = null,
    /// Completion status
    is_done: bool,
};

/// Request body for partial todo update (PATCH).
///
/// Only provided fields will be updated; null fields are left unchanged.
pub const PatchTodoRequest = struct {
    /// New title (if provided, cannot be empty)
    title: ?[]const u8 = null,
    /// New description
    description: ?[]const u8 = null,
    /// New completion status
    is_done: ?bool = null,
};

/// Validates the JWT token from the request and returns the user ID.
///
/// Extracts the Authorization header, validates the Bearer token format,
/// and verifies the JWT signature and expiration.
///
/// ## Parameters
/// - `allocator`: Memory allocator for JWT validation
/// - `req`: The incoming HTTP request
///
/// ## Returns
/// The authenticated user's ID extracted from the JWT claims.
///
/// ## Errors
/// - `Unauthorized`: Missing header, invalid format, or invalid/expired token
fn authenticate(allocator: std.mem.Allocator, req: *tk.Request) !i32 {
    const cfg = try config.Config.load(allocator);
    const auth_header = req.header("authorization") orelse {
        logger.warn("Authentication failed: missing authorization header", null);
        return error.Unauthorized;
    };

    if (!std.mem.startsWith(u8, auth_header, "Bearer ")) {
        logger.warn("Authentication failed: invalid authorization header format", null);
        return error.Unauthorized;
    }

    const token = auth_header[7..];
    const claims = jwt_utils.validateToken(allocator, cfg.jwt_secret, token) catch {
        logger.warn("Authentication failed: invalid or expired token", null);
        return error.Unauthorized;
    };

    return claims.user_id;
}

/// Lists all todos for the authenticated user.
///
/// Returns an array of all todos owned by the user, ordered by creation
/// date (newest first).
///
/// ## Parameters
/// - `allocator`: Memory allocator for response data
/// - `req`: The incoming HTTP request (for authentication)
/// - `pool`: Database connection pool
///
/// ## Returns
/// Array of `TodoResponse` objects belonging to the authenticated user.
///
/// ## Errors
/// - `Unauthorized`: Authentication failed
/// - `PG`: Database query failed
///
/// ## Example Response
/// ```json
/// [
///   {
///     "id": 1,
///     "title": "Buy groceries",
///     "description": "Milk, eggs, bread",
///     "is_done": false,
///     "created_at": 1704067200,
///     "updated_at": 1704067200
///   }
/// ]
/// ```
pub fn list(allocator: std.mem.Allocator, req: *tk.Request, pool: *pg.Pool) ![]Todo.TodoResponse {
    logger.info("GET /api/todos", null);
    const user_id = try authenticate(allocator, req);
    logger.infof("Listing todos for user_id: {d}", .{user_id}, null);
    const todos = try Todo.findAllByUser(allocator, pool, user_id);
    logger.successf("Found {d} todos for user_id: {d}", .{ todos.len, user_id }, null);
    return todos;
}

/// Creates a new todo for the authenticated user.
///
/// ## Parameters
/// - `allocator`: Memory allocator for response data
/// - `req`: The incoming HTTP request (for authentication)
/// - `pool`: Database connection pool
/// - `body`: Create request containing title and optional description
///
/// ## Returns
/// The created `TodoResponse` with generated ID and timestamps.
///
/// ## Errors
/// - `Unauthorized`: Authentication failed
/// - `EmptyTitle`: Title is empty string
/// - `PG`: Database insert failed
///
/// ## Example
/// ```zig
/// const todo = try todos.create(allocator, req, pool, .{
///     .title = "Complete project",
///     .description = "Finish by Friday",
/// });
/// ```
pub fn create(allocator: std.mem.Allocator, req: *tk.Request, pool: *pg.Pool, body: CreateTodoRequest) !Todo.TodoResponse {
    logger.infof("POST /api/todos - title: {s}", .{body.title}, null);
    const user_id = try authenticate(allocator, req);

    if (body.title.len == 0) {
        logger.warn("Create todo failed: empty title", null);
        return error.EmptyTitle;
    }

    const todo = try Todo.create(allocator, pool, user_id, body.title, body.description);
    logger.successf("Todo created - id: {d}, user_id: {d}", .{ todo.id, user_id }, null);
    return todo;
}

/// Retrieves a specific todo by ID.
///
/// Only returns the todo if it belongs to the authenticated user.
///
/// ## Parameters
/// - `allocator`: Memory allocator for response data
/// - `req`: The incoming HTTP request (for authentication)
/// - `pool`: Database connection pool
/// - `id`: Todo ID as a string (from URL path parameter)
///
/// ## Returns
/// The `TodoResponse` matching the ID.
///
/// ## Errors
/// - `Unauthorized`: Authentication failed
/// - `InvalidId`: ID is not a valid integer
/// - `TodoNotFound`: Todo doesn't exist or belongs to another user
/// - `PG`: Database query failed
pub fn get(allocator: std.mem.Allocator, req: *tk.Request, pool: *pg.Pool, id: []const u8) !Todo.TodoResponse {
    logger.infof("GET /api/todos/{s}", .{id}, null);
    const user_id = try authenticate(allocator, req);

    const todo_id = std.fmt.parseInt(i32, id, 10) catch {
        logger.warnf("Get todo failed: invalid id format - {s}", .{id}, null);
        return error.InvalidId;
    };

    const todo = try Todo.findById(allocator, pool, todo_id, user_id) orelse {
        logger.warnf("Get todo failed: not found - id: {d}, user_id: {d}", .{ todo_id, user_id }, null);
        return error.TodoNotFound;
    };
    logger.successf("Todo retrieved - id: {d}", .{todo_id}, null);
    return todo;
}

/// Performs a full update of a todo (PUT semantics).
///
/// Replaces all fields of the todo. All fields in the request body are
/// required.
///
/// ## Parameters
/// - `allocator`: Memory allocator for response data
/// - `req`: The incoming HTTP request (for authentication)
/// - `pool`: Database connection pool
/// - `id`: Todo ID as a string (from URL path parameter)
/// - `body`: Update request with all fields
///
/// ## Returns
/// The updated `TodoResponse`.
///
/// ## Errors
/// - `Unauthorized`: Authentication failed
/// - `InvalidId`: ID is not a valid integer
/// - `EmptyTitle`: Title is empty string
/// - `TodoNotFound`: Todo doesn't exist or belongs to another user
/// - `PG`: Database update failed
pub fn update(allocator: std.mem.Allocator, req: *tk.Request, pool: *pg.Pool, id: []const u8, body: UpdateTodoRequest) !Todo.TodoResponse {
    logger.infof("PUT /api/todos/{s}", .{id}, null);
    const user_id = try authenticate(allocator, req);

    const todo_id = std.fmt.parseInt(i32, id, 10) catch {
        logger.warnf("Update todo failed: invalid id format - {s}", .{id}, null);
        return error.InvalidId;
    };

    if (body.title.len == 0) {
        logger.warn("Update todo failed: empty title", null);
        return error.EmptyTitle;
    }

    const todo = try Todo.update(allocator, pool, todo_id, user_id, body.title, body.description, body.is_done) orelse {
        logger.warnf("Update todo failed: not found - id: {d}, user_id: {d}", .{ todo_id, user_id }, null);
        return error.TodoNotFound;
    };
    logger.successf("Todo updated - id: {d}", .{todo_id}, null);
    return todo;
}

/// Performs a partial update of a todo (PATCH semantics).
///
/// Only updates fields that are provided in the request body. Fields set
/// to null are left unchanged.
///
/// ## Parameters
/// - `allocator`: Memory allocator for response data
/// - `req`: The incoming HTTP request (for authentication)
/// - `pool`: Database connection pool
/// - `id`: Todo ID as a string (from URL path parameter)
/// - `body`: Patch request with optional fields
///
/// ## Returns
/// The updated `TodoResponse`.
///
/// ## Errors
/// - `Unauthorized`: Authentication failed
/// - `InvalidId`: ID is not a valid integer
/// - `TodoNotFound`: Todo doesn't exist or belongs to another user
/// - `PG`: Database update failed
///
/// ## Example
/// ```bash
/// # Mark todo as done without changing other fields
/// curl -X PATCH http://localhost:8080/api/todos/1 \
///   -H "Authorization: Bearer <token>" \
///   -H "Content-Type: application/json" \
///   -d '{"is_done": true}'
/// ```
pub fn patch(allocator: std.mem.Allocator, req: *tk.Request, pool: *pg.Pool, id: []const u8, body: PatchTodoRequest) !Todo.TodoResponse {
    logger.infof("PATCH /api/todos/{s}", .{id}, null);
    const user_id = try authenticate(allocator, req);

    const todo_id = std.fmt.parseInt(i32, id, 10) catch {
        logger.warnf("Patch todo failed: invalid id format - {s}", .{id}, null);
        return error.InvalidId;
    };

    const todo = try Todo.patch(allocator, pool, todo_id, user_id, body.title, body.description, body.is_done) orelse {
        logger.warnf("Patch todo failed: not found - id: {d}, user_id: {d}", .{ todo_id, user_id }, null);
        return error.TodoNotFound;
    };
    logger.successf("Todo patched - id: {d}", .{todo_id}, null);
    return todo;
}

/// Deletes a todo by ID.
///
/// Permanently removes the todo from the database. Only the owner can
/// delete their todos.
///
/// ## Parameters
/// - `allocator`: Memory allocator for authentication
/// - `req`: The incoming HTTP request (for authentication)
/// - `pool`: Database connection pool
/// - `id`: Todo ID as a string (from URL path parameter)
///
/// ## Returns
/// `void` on successful deletion.
///
/// ## Errors
/// - `Unauthorized`: Authentication failed
/// - `InvalidId`: ID is not a valid integer
/// - `TodoNotFound`: Todo doesn't exist or belongs to another user
/// - `PG`: Database delete failed
pub fn remove(allocator: std.mem.Allocator, req: *tk.Request, pool: *pg.Pool, id: []const u8) !void {
    logger.infof("DELETE /api/todos/{s}", .{id}, null);
    const user_id = try authenticate(allocator, req);

    const todo_id = std.fmt.parseInt(i32, id, 10) catch {
        logger.warnf("Delete todo failed: invalid id format - {s}", .{id}, null);
        return error.InvalidId;
    };

    const deleted = try Todo.delete(pool, todo_id, user_id);
    if (!deleted) {
        logger.warnf("Delete todo failed: not found - id: {d}, user_id: {d}", .{ todo_id, user_id }, null);
        return error.TodoNotFound;
    }
    logger.successf("Todo deleted - id: {d}", .{todo_id}, null);
}
