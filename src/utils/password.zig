//! Password Utilities
//!
//! Provides secure password hashing and verification using the Argon2id
//! algorithm, which is the recommended choice for password hashing due to
//! its resistance to GPU and side-channel attacks.
//!
//! ## Algorithm Parameters
//! - **Time cost (t)**: 3 iterations
//! - **Memory cost (m)**: 64 MB (65536 KB)
//! - **Parallelism (p)**: 4 threads
//!
//! These parameters provide a good balance between security and performance
//! for most applications.
//!
//! ## Usage
//! ```zig
//! // Hash a password for storage
//! const hash = try password.hash(allocator, "user_password");
//!
//! // Verify a password against stored hash
//! if (password.verify(allocator, "user_password", stored_hash)) {
//!     // Password is correct
//! }
//! ```
//!
//! ## Security Notes
//! - Never store plaintext passwords
//! - Each hash includes a unique salt (handled automatically)
//! - Timing-safe comparison is used during verification

const std = @import("std");
const logger = @import("../logger.zig");

/// Hashes a password using Argon2id.
///
/// Generates a secure hash suitable for storage in the database. The hash
/// includes the salt and algorithm parameters, making it self-contained
/// for later verification.
///
/// ## Parameters
/// - `allocator`: Memory allocator for the resulting hash string
/// - `password`: The plaintext password to hash
///
/// ## Returns
/// A heap-allocated string containing the encoded hash in PHC format:
/// `$argon2id$v=19$m=65536,t=3,p=4$<salt>$<hash>`
///
/// The caller owns the returned memory and should free it when done
/// (or let the arena allocator handle it in request context).
///
/// ## Errors
/// Returns the underlying crypto error if hashing fails (e.g., memory
/// allocation failure).
///
/// ## Example
/// ```zig
/// const hash = try password.hash(allocator, "secretpass123");
/// defer allocator.free(hash);
/// // Store hash in database
/// try User.create(allocator, pool, username, email, hash);
/// ```
pub fn hash(allocator: std.mem.Allocator, password: []const u8) ![]const u8 {
    var buf: [128]u8 = undefined;
    const result = std.crypto.pwhash.argon2.strHash(password, .{
        .allocator = allocator,
        .params = .{ .t = 3, .m = 65536, .p = 4 },
    }, &buf) catch |err| {
        logger.errf("Failed to hash password: {}", .{err}, null);
        return err;
    };
    return allocator.dupe(u8, result) catch |err| {
        logger.errf("Failed to duplicate hash: {}", .{err}, null);
        return err;
    };
}

/// Verifies a password against a stored hash.
///
/// Uses constant-time comparison to prevent timing attacks. The hash
/// string contains all information needed for verification (algorithm,
/// parameters, salt).
///
/// ## Parameters
/// - `allocator`: Memory allocator for internal operations
/// - `password`: The plaintext password to verify
/// - `hash_str`: The stored hash string (from database)
///
/// ## Returns
/// - `true` if the password matches the hash
/// - `false` if the password is incorrect or verification fails
///
/// ## Example
/// ```zig
/// const user = try User.findByEmail(allocator, pool, email);
/// if (password.verify(allocator, input_password, user.password_hash)) {
///     // Login successful
///     const token = try jwt.createToken(...);
/// } else {
///     return error.InvalidCredentials;
/// }
/// ```
pub fn verify(allocator: std.mem.Allocator, password: []const u8, hash_str: []const u8) bool {
    // Parse the hash string into a fixed-size array
    var hash_buf: [128]u8 = undefined;
    const hash_len = @min(hash_str.len, hash_buf.len);
    @memcpy(hash_buf[0..hash_len], hash_str[0..hash_len]);

    std.crypto.pwhash.argon2.strVerify(hash_buf[0..hash_len], password, .{
        .allocator = allocator,
    }) catch {
        return false;
    };
    return true;
}

test "password hash and verify" {
    const allocator = std.testing.allocator;
    const password = "test_password_123";

    const hashed = try hash(allocator, password);
    defer allocator.free(hashed);

    try std.testing.expect(verify(allocator, password, hashed));
    try std.testing.expect(!verify(allocator, "wrong_password", hashed));
}
