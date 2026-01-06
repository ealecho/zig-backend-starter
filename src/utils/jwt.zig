//! JWT Utilities
//!
//! Provides JSON Web Token (JWT) creation and validation using the HS256
//! algorithm. Tokens are used for authenticating API requests after login.
//!
//! ## Token Structure
//! The JWT payload (claims) includes:
//! - `sub`: Subject (user email)
//! - `user_id`: User's database ID
//! - `exp`: Expiration timestamp (Unix epoch)
//! - `iat`: Issued at timestamp (Unix epoch)
//!
//! ## Usage
//! ```zig
//! // Create a token
//! const token = try jwt.createToken(allocator, secret, user_id, email, 3600);
//!
//! // Validate and extract claims
//! const claims = try jwt.validateToken(allocator, secret, token);
//! std.debug.print("User ID: {d}\n", .{claims.user_id});
//! ```
//!
//! ## Security Notes
//! - Store JWT_SECRET securely (environment variable)
//! - Use HTTPS in production to protect tokens in transit
//! - Tokens expire after the configured `jwt_expiry_seconds`

const std = @import("std");
const jwt = @import("jwt");
const logger = @import("../logger.zig");

/// JWT claims payload structure.
///
/// Contains the data encoded in the JWT token. These claims are signed
/// and can be trusted after successful validation.
pub const Claims = struct {
    /// Subject - the user's email address
    sub: []const u8,
    /// User's database ID for authorization checks
    user_id: i32,
    /// Expiration time as Unix timestamp (seconds since epoch)
    exp: i64,
    /// Issued at time as Unix timestamp (seconds since epoch)
    iat: i64,
};

/// Errors that can occur during JWT operations.
pub const JwtError = error{
    /// Token has passed its expiration time
    TokenExpired,
    /// Token format is invalid or cannot be decoded
    InvalidToken,
    /// Token signature does not match (tampered or wrong secret)
    InvalidSignature,
    /// Required claims are missing from the token
    MissingClaims,
};

/// Creates a new JWT token for a user.
///
/// Generates a signed JWT containing user identification and expiration
/// information. The token should be returned to the client for use in
/// subsequent authenticated requests.
///
/// ## Parameters
/// - `allocator`: Memory allocator for the encoded token string
/// - `secret`: HMAC secret key for signing (from JWT_SECRET env var)
/// - `user_id`: User's database ID to embed in token
/// - `email`: User's email address (stored as `sub` claim)
/// - `expiry_seconds`: Token lifetime in seconds from now
///
/// ## Returns
/// The encoded JWT token string (base64url encoded).
///
/// ## Errors
/// - `InvalidToken`: Failed to encode the token
///
/// ## Example
/// ```zig
/// const token = try createToken(
///     allocator,
///     "my-secret-key",
///     42,
///     "user@example.com",
///     3600, // 1 hour
/// );
/// // Returns: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9..."
/// ```
pub fn createToken(
    allocator: std.mem.Allocator,
    secret: []const u8,
    user_id: i32,
    email: []const u8,
    expiry_seconds: i64,
) ![]const u8 {
    const now = std.time.timestamp();

    const claims = Claims{
        .sub = email,
        .user_id = user_id,
        .exp = now + expiry_seconds,
        .iat = now,
    };

    return jwt.encode(allocator, .HS256, claims, .{ .key = secret }) catch |err| {
        logger.errf("Failed to encode JWT: {}", .{err}, null);
        return error.InvalidToken;
    };
}

/// Validates a JWT token and extracts the claims.
///
/// Verifies the token signature using the provided secret and checks
/// that the token has not expired. Returns the decoded claims on success.
///
/// ## Parameters
/// - `allocator`: Memory allocator for parsing
/// - `secret`: HMAC secret key used to sign the token
/// - `token`: The JWT token string to validate
///
/// ## Returns
/// The decoded `Claims` struct containing user information.
///
/// ## Errors
/// - `InvalidToken`: Token format is invalid or signature doesn't match
/// - `TokenExpired`: Token's `exp` claim is in the past
///
/// ## Example
/// ```zig
/// const claims = try validateToken(allocator, secret, token);
/// if (claims.user_id == expected_user_id) {
///     // User is authorized
/// }
/// ```
pub fn validateToken(
    allocator: std.mem.Allocator,
    secret: []const u8,
    token: []const u8,
) !Claims {
    var parsed = jwt.validate(Claims, allocator, .HS256, token, .{ .key = secret }) catch |err| {
        logger.errf("Failed to validate JWT: {}", .{err}, null);
        return error.InvalidToken;
    };
    defer parsed.deinit();

    const now = std.time.timestamp();
    if (parsed.value.exp < now) {
        return error.TokenExpired;
    }

    return parsed.value;
}

/// Extracts the user ID from a valid token.
///
/// Convenience function that validates the token and returns only the
/// user ID. Useful when you only need the user ID for authorization.
///
/// ## Parameters
/// - `allocator`: Memory allocator for parsing
/// - `secret`: HMAC secret key used to sign the token
/// - `token`: The JWT token string to validate
///
/// ## Returns
/// The user ID (`i32`) from the token claims.
///
/// ## Errors
/// - `InvalidToken`: Token format is invalid or signature doesn't match
/// - `TokenExpired`: Token has expired
///
/// ## Example
/// ```zig
/// const user_id = try getUserIdFromToken(allocator, secret, token);
/// const todos = try Todo.findAllByUser(allocator, pool, user_id);
/// ```
pub fn getUserIdFromToken(
    allocator: std.mem.Allocator,
    secret: []const u8,
    token: []const u8,
) !i32 {
    const claims = try validateToken(allocator, secret, token);
    return claims.user_id;
}
