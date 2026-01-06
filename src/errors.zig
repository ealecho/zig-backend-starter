//! # Error Handling Module
//!
//! Provides structured error handling for the API, converting Zig errors into
//! user-friendly JSON responses with appropriate HTTP status codes.
//!
//! ## Features
//! - Maps Zig error types to descriptive error messages
//! - Provides consistent JSON error response format
//! - Includes middleware for Tokamak route error handling
//! - Logs errors with appropriate severity levels
//!
//! ## Error Response Format
//! All errors are returned in this JSON structure:
//! ```json
//! {
//!   "error": {
//!     "code": "validation_failed",
//!     "message": "Username must be at least 3 characters",
//!     "details": null
//!   }
//! }
//! ```
//!
//! ## Usage
//! Wrap your routes with the error handler middleware:
//! ```zig
//! const routes = &.{
//!     errors.withErrorHandler(&.{
//!         tk.Route.group("/api", &.{ ... }),
//!     }),
//! };
//! ```

const std = @import("std");
const tk = @import("tokamak");
const logger = @import("logger.zig");

/// Structured application error with code, message, and optional details.
///
/// Used to convert internal Zig errors into user-friendly API responses.
/// Each `AppError` maps to a specific HTTP status code and JSON response.
///
/// ## Example
/// ```zig
/// const err = AppError{
///     .code = .validation_failed,
///     .message = "Username must be at least 3 characters",
///     .details = null,
/// };
/// const status = err.statusCode(); // 400
/// const json = err.toJson(); // ErrorResponse struct
/// ```
pub const AppError = struct {
    /// The error code category (e.g., validation_failed, unauthorized).
    code: ErrorCode,

    /// Human-readable error message for API consumers.
    message: []const u8,

    /// Optional additional details about the error.
    /// Used for debugging information or specific error context.
    details: ?[]const u8 = null,

    /// Error code categories for API responses.
    ///
    /// These codes are included in the JSON response and can be used
    /// by API clients for programmatic error handling.
    pub const ErrorCode = enum {
        // Authentication errors (HTTP 401)
        /// Invalid username/password combination
        invalid_credentials,
        /// JWT token has expired
        token_expired,
        /// JWT token is malformed or invalid
        token_invalid,
        /// No authentication provided or insufficient permissions
        unauthorized,

        // Validation errors (HTTP 400)
        /// Request data failed validation
        validation_failed,
        /// Required field is missing from request
        missing_field,
        /// Field value has invalid format
        invalid_format,

        // Resource errors (HTTP 404, 409)
        /// Requested resource does not exist
        not_found,
        /// Resource already exists (e.g., duplicate email)
        already_exists,
        /// Operation conflicts with current resource state
        conflict,

        // Database errors (HTTP 500)
        /// Database query or operation failed
        database_error,
        /// Failed to connect to database
        connection_failed,

        // Server errors (HTTP 500)
        /// Unexpected internal server error
        internal_error,
    };

    /// Returns the HTTP status code for this error.
    ///
    /// ## Status Code Mapping
    /// - 400: validation_failed, missing_field, invalid_format
    /// - 401: invalid_credentials, token_expired, token_invalid, unauthorized
    /// - 404: not_found
    /// - 409: already_exists, conflict
    /// - 500: database_error, connection_failed, internal_error
    ///
    /// ## Returns
    /// HTTP status code as u16
    pub fn statusCode(self: AppError) u16 {
        return switch (self.code) {
            .invalid_credentials, .token_expired, .token_invalid, .unauthorized => 401,
            .validation_failed, .missing_field, .invalid_format => 400,
            .not_found => 404,
            .already_exists, .conflict => 409,
            .database_error, .connection_failed, .internal_error => 500,
        };
    }

    /// Converts the error to a JSON-serializable response structure.
    ///
    /// ## Returns
    /// An `ErrorResponse` struct that can be serialized to JSON.
    ///
    /// ## Example Output
    /// ```json
    /// {
    ///   "error": {
    ///     "code": "validation_failed",
    ///     "message": "Username must be at least 3 characters",
    ///     "details": null
    ///   }
    /// }
    /// ```
    pub fn toJson(self: AppError) ErrorResponse {
        return .{
            .@"error" = .{
                .code = @tagName(self.code),
                .message = self.message,
                .details = self.details,
            },
        };
    }
};

/// JSON response structure for API errors.
///
/// This structure is serialized to JSON and returned to API clients
/// when an error occurs. The `error` field contains the error details.
pub const ErrorResponse = struct {
    /// The error object containing code, message, and optional details.
    @"error": struct {
        /// Error code string (e.g., "validation_failed", "unauthorized")
        code: []const u8,
        /// Human-readable error message
        message: []const u8,
        /// Optional additional error context
        details: ?[]const u8,
    },
};

/// Maps a Zig error to a descriptive AppError.
///
/// Converts internal error types (from handlers, models, etc.) into
/// user-friendly error responses with appropriate messages.
///
/// ## Parameters
/// - `err`: Any Zig error type
///
/// ## Returns
/// An `AppError` with code, message, and optional details.
///
/// ## Supported Errors
///
/// ### HTTP-like Errors
/// - `BadRequest` → "Invalid request data" (400)
/// - `Unauthorized` → "Authentication required" (401)
/// - `NotFound` → "Resource not found" (404)
/// - `Conflict` → "Resource already exists" (409)
///
/// ### Validation Errors
/// - `UsernameTooShort` → "Username must be at least 3 characters"
/// - `PasswordTooShort` → "Password must be at least 8 characters"
/// - `InvalidEmail` → "Invalid email format"
/// - `EmptyTitle` → "Title cannot be empty"
/// - `InvalidId` → "Invalid ID format"
///
/// ### Resource Errors
/// - `EmailAlreadyExists` → "Email is already registered"
/// - `UsernameAlreadyExists` → "Username is already taken"
/// - `TodoNotFound` → "Todo not found"
///
/// ### Authentication Errors
/// - `InvalidCredentials` → "Invalid email or password"
/// - `InvalidToken` → "Invalid authentication token"
/// - `TokenExpired` → "Authentication token has expired"
///
/// ### Database Errors
/// - `PG` → "Database operation failed"
/// - `ConnectionRefused` → "Database connection failed"
/// - `ConnectionTimedOut` → "Database connection timed out"
/// - `InsertFailed` → "Failed to insert record"
///
/// Unknown errors are mapped to a generic internal error with the
/// error name included in the details field.
pub fn mapError(err: anyerror) AppError {
    return switch (err) {
        // Standard HTTP-like errors
        error.BadRequest => .{
            .code = .validation_failed,
            .message = "Invalid request data",
        },
        error.MissingField => .{
            .code = .missing_field,
            .message = "Required field is missing",
        },
        error.Unauthorized => .{
            .code = .unauthorized,
            .message = "Authentication required",
        },
        error.Forbidden => .{
            .code = .unauthorized,
            .message = "Access denied",
        },
        error.NotFound => .{
            .code = .not_found,
            .message = "Resource not found",
        },
        error.Conflict => .{
            .code = .conflict,
            .message = "Resource already exists",
        },

        // Validation-specific errors
        error.UsernameTooShort => .{
            .code = .validation_failed,
            .message = "Username must be at least 3 characters",
        },
        error.PasswordTooShort => .{
            .code = .validation_failed,
            .message = "Password must be at least 8 characters",
        },
        error.InvalidEmail => .{
            .code = .validation_failed,
            .message = "Invalid email format",
        },
        error.EmailAlreadyExists => .{
            .code = .already_exists,
            .message = "Email is already registered",
        },
        error.UsernameAlreadyExists => .{
            .code = .already_exists,
            .message = "Username is already taken",
        },
        error.InvalidCredentials => .{
            .code = .invalid_credentials,
            .message = "Invalid email or password",
        },
        error.EmptyTitle => .{
            .code = .validation_failed,
            .message = "Title cannot be empty",
        },
        error.TodoNotFound => .{
            .code = .not_found,
            .message = "Todo not found",
        },
        error.InvalidId => .{
            .code = .validation_failed,
            .message = "Invalid ID format",
        },

        // Database errors from pg.zig
        error.PG => .{
            .code = .database_error,
            .message = "Database operation failed",
            .details = "A database error occurred. Check server logs for details.",
        },
        error.ConnectionRefused => .{
            .code = .connection_failed,
            .message = "Database connection failed",
        },
        error.ConnectionTimedOut => .{
            .code = .connection_failed,
            .message = "Database connection timed out",
        },

        // Application-specific errors
        error.InsertFailed => .{
            .code = .database_error,
            .message = "Failed to insert record",
        },
        error.InvalidToken => .{
            .code = .token_invalid,
            .message = "Invalid authentication token",
        },
        error.TokenExpired => .{
            .code = .token_expired,
            .message = "Authentication token has expired",
        },

        // Catch-all
        else => .{
            .code = .internal_error,
            .message = "An unexpected error occurred",
            .details = @errorName(err),
        },
    };
}

/// Logs an error and maps it to an AppError.
///
/// Combines logging with error mapping for consistent error handling.
/// Logs the error at ERROR level with code and message, plus details if present.
///
/// ## Parameters
/// - `err`: The Zig error to handle
///
/// ## Returns
/// An `AppError` ready for JSON serialization.
///
/// ## Example
/// ```zig
/// const app_err = handleError(error.UsernameTooShort);
/// // Logs: "Error: validation_failed - Username must be at least 3 characters"
/// ```
pub fn handleError(err: anyerror) AppError {
    const app_err = mapError(err);
    logger.errf("Error: {s} - {s}", .{ @tagName(app_err.code), app_err.message }, null);
    if (app_err.details) |details| {
        logger.errf("Details: {s}", .{details}, null);
    }
    return app_err;
}

/// Tokamak error handler callback.
///
/// This function matches the `tk.ErrorHandler` signature and is called
/// by Tokamak when an error occurs in a route handler. It converts the
/// error to a structured JSON response.
///
/// ## Parameters
/// - `ctx`: The Tokamak request context
/// - `err`: The error that occurred
///
/// ## Behavior
/// 1. Maps the error to an AppError using `handleError()`
/// 2. Sets the response HTTP status code
/// 3. Writes the JSON error response
///
/// ## Note
/// This function is not called directly; it's set on the context by
/// the `withErrorHandler()` middleware.
pub fn errorHandler(ctx: *tk.Context, err: anyerror) anyerror!void {
    const app_err = handleError(err);
    ctx.res.status = app_err.statusCode();
    try ctx.res.json(app_err.toJson(), .{});
}

/// Creates a middleware route that wraps child routes with error handling.
///
/// This middleware sets a custom error handler on the Tokamak context,
/// ensuring all errors from child routes are converted to structured
/// JSON responses instead of raw error names.
///
/// ## Parameters
/// - `children`: Array of child routes to wrap
///
/// ## Returns
/// A `tk.Route` that can be included in your route definitions.
///
/// ## Usage
/// ```zig
/// const routes: []const tk.Route = &.{
///     errors.withErrorHandler(&.{
///         tk.Route.group("/api", &.{
///             tk.Route.post("/users", createUser),
///             tk.Route.get("/users/:id", getUser),
///         }),
///     }),
/// };
/// ```
///
/// ## Before (without middleware)
/// ```json
/// {"error": "UsernameTooShort"}
/// ```
///
/// ## After (with middleware)
/// ```json
/// {
///   "error": {
///     "code": "validation_failed",
///     "message": "Username must be at least 3 characters",
///     "details": null
///   }
/// }
/// ```
pub fn withErrorHandler(children: []const tk.Route) tk.Route {
    const H = struct {
        fn handle(ctx: *tk.Context) anyerror!void {
            // Set the custom error handler for this context
            ctx.error_handler = &errorHandler;
            // Continue to next route
            try ctx.next();
        }
    };

    return .{
        .handler = H.handle,
        .children = children,
    };
}
