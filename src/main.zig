//! # Zig Todo API - Main Entry Point
//!
//! This is the main entry point for the Zig Todo API server.
//! It initializes all components (logger, database, server) and defines the route structure.
//!
//! ## Architecture Overview
//! - Uses Tokamak web framework for HTTP handling
//! - PostgreSQL database via pg.zig for data persistence
//! - JWT-based authentication for protected endpoints
//! - Structured error handling via custom middleware
//!
//! ## Route Structure
//! - `/health` - Health check endpoint
//! - `/docs` - Swagger UI documentation
//! - `/api/auth/*` - Authentication endpoints (public)
//! - `/api/todos/*` - Todo CRUD endpoints (protected)

const std = @import("std");
const tk = @import("tokamak");
const pg = @import("pg");

const config = @import("config.zig");
const logger = @import("logger.zig");
const errors = @import("errors.zig");
const pool_mod = @import("db/pool.zig");
const migrations = @import("db/migrations.zig");
const auth_handlers = @import("handlers/auth.zig");
const todo_handlers = @import("handlers/todos.zig");

/// Application route definitions.
///
/// Routes are organized into groups:
/// - Root level: Health check and documentation
/// - `/api`: All API endpoints wrapped with error handling middleware
///   - `/api/auth`: Public authentication endpoints
///   - `/api/todos`: Protected todo CRUD endpoints
///
/// The `errors.withErrorHandler()` middleware wraps all API routes to provide
/// structured error responses instead of raw error names.
const routes: []const tk.Route = &.{
    // Health check - simple endpoint to verify server is running
    tk.Route.get("/health", tk.Route.send(.{ .status = "ok" })),

    // Swagger documentation - serves OpenAPI UI and spec
    // Placed outside /api group to avoid path conflicts with error middleware
    tk.Route.get("/docs", tk.swagger.ui(.{ .url = "/docs/openapi.json" })),
    tk.Route.get("/docs/openapi.json", tk.swagger.json(.{
        .info = .{
            .title = "Zig Todo API",
            .version = "1.0.0",
        },
    })),

    // API routes wrapped with error handling middleware
    // All errors thrown in handlers are caught and converted to structured JSON responses
    errors.withErrorHandler(&.{
        tk.Route.group("/api", &.{
            // Auth routes (public - no authentication required)
            tk.Route.post("/auth/register", auth_handlers.register),
            tk.Route.post("/auth/login", auth_handlers.login),
            // Todo routes (protected - requires valid JWT in Authorization header)
            tk.Route.get("/todos", todo_handlers.list),
            tk.Route.post("/todos", todo_handlers.create),
            tk.Route.get("/todos/:id", todo_handlers.get),
            tk.Route.put("/todos/:id", todo_handlers.update),
            tk.Route.patch("/todos/:id", todo_handlers.patch),
            tk.Route.delete("/todos/:id", todo_handlers.remove),
        }),
    }),
};

/// Main entry point for the Zig Todo API server.
///
/// This function performs the following initialization sequence:
/// 1. Sets up the general purpose allocator
/// 2. Initializes the logging system (console output, optional file logging)
/// 3. Loads configuration from environment variables (.env file)
/// 4. Establishes database connection pool
/// 5. Runs database migrations (creates tables if they don't exist)
/// 6. Configures dependency injection for handlers
/// 7. Creates and starts the HTTP server
///
/// ## Errors
/// Returns an error if any initialization step fails:
/// - Logger initialization failure
/// - Missing required environment variables (DATABASE_URL, JWT_SECRET)
/// - Database connection failure
/// - Migration execution failure
/// - Server binding failure
///
/// ## Example
/// ```bash
/// # Start the server (default port 8080)
/// zig build run
///
/// # With custom port
/// PORT=3000 zig build run
/// ```
pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize logger (file logging disabled by default)
    try logger.init(allocator, .{
        .enable_file_logging = false,
    });
    defer logger.deinit();

    // Load configuration
    const cfg = try config.Config.load(allocator);
    defer cfg.deinit(allocator);
    logger.info("Starting zig-todo server...", null);

    // Initialize database pool
    logger.info("Connecting to database...", null);
    var db_pool = try pool_mod.init(allocator, cfg.database_url);
    defer db_pool.deinit();
    logger.success("Database connected successfully", null);

    // Test database connection before running migrations
    _ = db_pool.exec("SELECT 1", .{}) catch |err| {
        logger.errf("Database connection test failed: {}", .{err}, null);
        logger.err("Check your DATABASE_URL and ensure the database is accessible", null);
        return err;
    };
    logger.success("Database connection verified", null);

    // Run migrations
    try migrations.run(db_pool);

    // Create injector with dependencies
    var injector = tk.Injector.init(&.{
        .ref(db_pool),
    }, null);

    // Create and start server
    var server = try tk.Server.init(allocator, routes, .{
        .listen = .{
            .port = cfg.port,
            .hostname = "0.0.0.0",
        },
        .injector = &injector,
    });
    defer server.deinit();

    logger.infof("Server running on http://0.0.0.0:{d}", .{cfg.port}, null);
    logger.info("Endpoints:", null);
    logger.info("  GET  /health", null);
    logger.info("  GET  /docs (Swagger UI)", null);
    logger.info("  GET  /docs/openapi.json", null);
    logger.info("  POST /api/auth/register", null);
    logger.info("  POST /api/auth/login", null);
    logger.info("  GET  /api/todos", null);
    logger.info("  POST /api/todos", null);
    logger.info("  GET  /api/todos/:id", null);
    logger.info("  PUT  /api/todos/:id", null);
    logger.info("  PATCH /api/todos/:id", null);
    logger.info("  DELETE /api/todos/:id", null);

    // Start server (blocks)
    try server.start();
}
