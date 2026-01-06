//! Authentication Middleware
//!
//! Provides authentication utilities for extracting and validating JWT
//! tokens from HTTP requests. This module can be used as reusable middleware
//! components for protecting routes.
//!
//! ## Current Usage
//! Note: The handlers in this project currently use inline authentication
//! via the `authenticate()` helper in `handlers/todos.zig`. This middleware
//! module provides an alternative, more modular approach.
//!
//! ## Example
//! ```zig
//! const auth_user = try auth.validateRequest(allocator, req);
//! // auth_user.id contains the user ID
//! // auth_user.email contains the user email
//! ```

const std = @import("std");
const tk = @import("tokamak");
const jwt_utils = @import("../utils/jwt.zig");
const config = @import("../config.zig");

/// Authenticated user information extracted from JWT.
///
/// Contains the essential user data from the validated token claims.
pub const AuthUser = struct {
    /// User's database ID
    id: i32,
    /// User's email address (from JWT `sub` claim)
    email: []const u8,
};

/// Extracts the Bearer token from an Authorization header.
///
/// Parses the Authorization header value and extracts the token portion
/// after the "Bearer " prefix.
///
/// ## Parameters
/// - `auth_header`: The full Authorization header value
///
/// ## Returns
/// The token string (without "Bearer " prefix), or `null` if:
/// - Header is too short (less than 7 characters)
/// - Header doesn't start with "Bearer "
///
/// ## Example
/// ```zig
/// const header = "Bearer eyJhbGciOiJIUzI1NiIs...";
/// if (extractBearerToken(header)) |token| {
///     // token = "eyJhbGciOiJIUzI1NiIs..."
/// }
/// ```
pub fn extractBearerToken(auth_header: []const u8) ?[]const u8 {
    if (auth_header.len < 7) return null;
    if (!std.mem.startsWith(u8, auth_header, "Bearer ")) return null;
    return auth_header[7..];
}

/// Validates a request and returns the authenticated user.
///
/// Extracts the JWT from the Authorization header, validates it against
/// the configured secret, and returns the authenticated user information.
///
/// ## Parameters
/// - `allocator`: Memory allocator for config loading and JWT validation
/// - `req`: The incoming HTTP request
///
/// ## Returns
/// An `AuthUser` struct containing the user's ID and email.
///
/// ## Errors
/// - `Unauthorized`: No Authorization header, invalid format, or invalid token
///
/// ## Example
/// ```zig
/// pub fn protectedHandler(allocator: std.mem.Allocator, req: *tk.Request) !Response {
///     const user = try auth.validateRequest(allocator, req);
///     // User is authenticated, proceed with user.id
///     return .{ .user_id = user.id };
/// }
/// ```
pub fn validateRequest(allocator: std.mem.Allocator, req: *tk.Request) !AuthUser {
    const cfg = try config.Config.load(allocator);
    const auth_header = req.header("authorization") orelse return error.Unauthorized;
    const token = extractBearerToken(auth_header) orelse return error.Unauthorized;

    const claims = jwt_utils.validateToken(allocator, cfg.jwt_secret, token) catch {
        return error.Unauthorized;
    };

    return AuthUser{
        .id = claims.user_id,
        .email = claims.sub,
    };
}
