//! # Configuration Module
//!
//! Handles loading and parsing of application configuration from environment variables.
//! Supports loading from a `.env` file with fallback to system environment variables.
//!
//! ## Required Environment Variables
//! - `DATABASE_URL`: PostgreSQL connection string (e.g., `postgresql://user:pass@host/db?sslmode=require`)
//! - `JWT_SECRET`: Secret key used for signing JWT tokens (should be a strong, random string)
//!
//! ## Optional Environment Variables
//! - `PORT`: Server port (default: 8080)

const std = @import("std");
const Env = @import("dotenv");

/// Application configuration structure.
///
/// Contains all configuration values needed to run the application.
/// Values are loaded from environment variables via the `load()` function.
///
/// ## Fields
/// - `database_url`: PostgreSQL connection string with SSL mode
/// - `jwt_secret`: Secret key for JWT token signing/verification
/// - `port`: HTTP server port
/// - `jwt_expiry_seconds`: JWT token lifetime in seconds (default: 7 days)
///
/// ## Memory Management
/// The `database_url` and `jwt_secret` fields are allocated using the provided
/// allocator and should be freed when no longer needed.
pub const Config = struct {
    /// PostgreSQL connection URL.
    ///
    /// Format: `postgresql://user:password@host:port/database?sslmode=require`
    ///
    /// For Neon DB, SSL mode is required. Example:
    /// ```
    /// postgresql://user:pass@ep-cool-name-123.us-east-2.aws.neon.tech/neondb?sslmode=require
    /// ```
    database_url: []const u8,

    /// Secret key used for signing and verifying JWT tokens.
    ///
    /// This should be a strong, random string of at least 32 characters.
    /// Keep this secret and never commit it to version control.
    ///
    /// ## Security Note
    /// Changing this value will invalidate all existing JWT tokens,
    /// forcing all users to re-authenticate.
    jwt_secret: []const u8,

    /// HTTP server port.
    ///
    /// Default: 8080
    /// Can be overridden via the `PORT` environment variable.
    port: u16,

    /// JWT token expiry time in seconds.
    ///
    /// Default: 604800 (7 days)
    /// After this time, tokens become invalid and users must re-authenticate.
    jwt_expiry_seconds: i64,

    /// Frees memory allocated by `load()`.
    ///
    /// Call this function when the configuration is no longer needed,
    /// typically via `defer` after loading.
    ///
    /// ## Parameters
    /// - `self`: The config instance to clean up
    /// - `allocator`: The same allocator used in `load()`
    ///
    /// ## Example
    /// ```zig
    /// const cfg = try Config.load(allocator);
    /// defer cfg.deinit(allocator);
    /// ```
    pub fn deinit(self: Config, allocator: std.mem.Allocator) void {
        allocator.free(self.database_url);
        allocator.free(self.jwt_secret);
    }

    /// Loads configuration from environment variables.
    ///
    /// Attempts to read from a `.env` file first, then falls back to
    /// system environment variables. Required variables must be present
    /// or an error is returned.
    ///
    /// ## Parameters
    /// - `allocator`: Allocator used for string duplication. The caller is
    ///   responsible for calling `deinit()` when done.
    ///
    /// ## Returns
    /// A `Config` struct populated with values from the environment.
    ///
    /// ## Errors
    /// - Returns error if required environment variables are missing
    /// - Returns error if `.env` file parsing fails
    ///
    /// ## Example
    /// ```zig
    /// const cfg = try Config.load(allocator);
    /// defer cfg.deinit(allocator);
    ///
    /// std.debug.print("Server running on port {d}\n", .{cfg.port});
    /// ```
    pub fn load(allocator: std.mem.Allocator) !Config {
        // Initialize dotenv - falls back to process env if .env file not found
        var env = try Env.initWithPath(allocator, ".env", 1024 * 1024, true);
        defer env.deinit();

        // Duplicate strings since env will be freed after this function
        const database_url = try allocator.dupe(u8, try env.getRequired("DATABASE_URL"));
        const jwt_secret = try allocator.dupe(u8, try env.getRequired("JWT_SECRET"));

        return .{
            .database_url = database_url,
            .jwt_secret = jwt_secret,
            .port = env.parseU16WithDefault("PORT", 8080),
            .jwt_expiry_seconds = 7 * 24 * 60 * 60, // 7 days
        };
    }
};
