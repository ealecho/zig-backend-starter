//! Authentication Handlers
//!
//! HTTP handlers for user authentication operations including registration
//! and login. These handlers validate input, interact with the User model,
//! and return appropriate JSON responses.
//!
//! ## Endpoints
//! - `POST /api/auth/register` - Create a new user account
//! - `POST /api/auth/login` - Authenticate and receive JWT token
//!
//! ## Example Usage
//! ```bash
//! # Register a new user
//! curl -X POST http://localhost:8080/api/auth/register \
//!   -H "Content-Type: application/json" \
//!   -d '{"username":"john","email":"john@example.com","password":"secret123"}'
//!
//! # Login
//! curl -X POST http://localhost:8080/api/auth/login \
//!   -H "Content-Type: application/json" \
//!   -d '{"email":"john@example.com","password":"secret123"}'
//! ```

const std = @import("std");
const tk = @import("tokamak");
const pg = @import("pg");

const config = @import("../config.zig");
const logger = @import("../logger.zig");
const User = @import("../models/user.zig");
const password_utils = @import("../utils/password.zig");
const jwt_utils = @import("../utils/jwt.zig");

/// Request body for user registration.
///
/// All fields are required for creating a new user account.
pub const RegisterRequest = struct {
    /// Unique username (minimum 3 characters)
    username: []const u8,
    /// Email address (must contain @)
    email: []const u8,
    /// Password (minimum 8 characters)
    password: []const u8,
};

/// Response returned after successful registration.
pub const RegisterResponse = struct {
    /// Auto-generated user ID
    id: i32,
    /// The registered username
    username: []const u8,
    /// The registered email
    email: []const u8,
    /// Success message
    message: []const u8,
};

/// Request body for user login.
pub const LoginRequest = struct {
    /// Email address of the account
    email: []const u8,
    /// Account password
    password: []const u8,
};

/// Response returned after successful login.
pub const LoginResponse = struct {
    /// JWT token for authenticating subsequent requests
    token: []const u8,
    /// Basic user information
    user: UserInfo,
};

/// User information included in login response.
pub const UserInfo = struct {
    /// User's unique identifier
    id: i32,
    /// User's username
    username: []const u8,
    /// User's email address
    email: []const u8,
};

/// Generic error response structure.
pub const ErrorResponse = struct {
    @"error": []const u8,
};

/// Handles user registration requests.
///
/// Creates a new user account after validating input and checking for
/// duplicate email/username. The password is hashed using Argon2id before
/// storage.
///
/// ## Parameters
/// - `allocator`: Memory allocator for response data
/// - `pool`: Database connection pool
/// - `body`: Registration request containing username, email, and password
///
/// ## Returns
/// `RegisterResponse` with the created user's ID, username, email, and
/// a success message.
///
/// ## Errors
/// - `UsernameTooShort`: Username is less than 3 characters
/// - `PasswordTooShort`: Password is less than 8 characters
/// - `InvalidEmail`: Email does not contain @ symbol
/// - `EmailAlreadyExists`: Email is already registered
/// - `UsernameAlreadyExists`: Username is already taken
/// - `PG`: Database operation failed
///
/// ## Example
/// ```zig
/// const response = try auth.register(allocator, pool, .{
///     .username = "john",
///     .email = "john@example.com",
///     .password = "secretpass123",
/// });
/// // response.id contains the new user ID
/// ```
pub fn register(allocator: std.mem.Allocator, pool: *pg.Pool, body: RegisterRequest) !RegisterResponse {
    logger.infof("POST /api/auth/register - username: {s}, email: {s}", .{ body.username, body.email }, null);

    // Validate input
    if (body.username.len < 3) {
        logger.warn("Registration failed: username too short", null);
        return error.UsernameTooShort;
    }

    if (body.password.len < 8) {
        logger.warn("Registration failed: password too short", null);
        return error.PasswordTooShort;
    }

    if (std.mem.indexOf(u8, body.email, "@") == null) {
        logger.warn("Registration failed: invalid email format", null);
        return error.InvalidEmail;
    }

    // Check if email already exists
    if (try User.findByEmail(allocator, pool, body.email)) |_| {
        logger.warnf("Registration failed: email already exists - {s}", .{body.email}, null);
        return error.EmailAlreadyExists;
    }

    // Check if username already exists
    if (try User.findByUsername(allocator, pool, body.username)) |_| {
        logger.warnf("Registration failed: username already exists - {s}", .{body.username}, null);
        return error.UsernameAlreadyExists;
    }

    // Hash password
    const password_hash = try password_utils.hash(allocator, body.password);

    // Create user
    const user = try User.create(allocator, pool, body.username, body.email, password_hash);

    logger.successf("User registered successfully - id: {d}, username: {s}", .{ user.id, user.username }, null);

    return RegisterResponse{
        .id = user.id,
        .username = user.username,
        .email = user.email,
        .message = "User registered successfully",
    };
}

/// Handles user login requests.
///
/// Authenticates a user by email and password, then generates a JWT token
/// for subsequent authenticated requests.
///
/// ## Parameters
/// - `allocator`: Memory allocator for response data and JWT encoding
/// - `pool`: Database connection pool
/// - `body`: Login request containing email and password
///
/// ## Returns
/// `LoginResponse` containing the JWT token and basic user information.
///
/// ## Errors
/// - `InvalidCredentials`: Email not found or password incorrect
/// - `PG`: Database operation failed
/// - `InvalidToken`: Failed to generate JWT token
///
/// ## Example
/// ```zig
/// const response = try auth.login(allocator, pool, .{
///     .email = "john@example.com",
///     .password = "secretpass123",
/// });
/// // Use response.token in Authorization header: "Bearer {token}"
/// ```
pub fn login(allocator: std.mem.Allocator, pool: *pg.Pool, body: LoginRequest) !LoginResponse {
    logger.infof("POST /api/auth/login - email: {s}", .{body.email}, null);

    const cfg = try config.Config.load(allocator);

    // Find user by email
    const user = try User.findByEmail(allocator, pool, body.email) orelse {
        logger.warnf("Login failed: user not found - {s}", .{body.email}, null);
        return error.InvalidCredentials;
    };

    // Verify password
    if (!password_utils.verify(allocator, body.password, user.password_hash)) {
        logger.warnf("Login failed: invalid password for user - {s}", .{body.email}, null);
        return error.InvalidCredentials;
    }

    // Generate JWT
    const token = try jwt_utils.createToken(
        allocator,
        cfg.jwt_secret,
        user.id,
        user.email,
        cfg.jwt_expiry_seconds,
    );

    logger.successf("User logged in successfully - id: {d}, email: {s}", .{ user.id, user.email }, null);

    return LoginResponse{
        .token = token,
        .user = UserInfo{
            .id = user.id,
            .username = user.username,
            .email = user.email,
        },
    };
}
