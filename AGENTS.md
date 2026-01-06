# AI Agent Context for Zig Todo API

This document provides context for AI coding assistants working on this project.

## Project Overview

**Name:** zig-todo  
**Type:** RESTful API Backend  
**Language:** Zig 0.15.2  
**Purpose:** Todo management API with user authentication

## Technology Stack

| Component | Package | Version/Source |
|-----------|---------|----------------|
| Web Framework | Tokamak | `git+https://github.com/cztomsik/tokamak` |
| Database Driver | pg.zig | `git+https://github.com/karlseguin/pg.zig` |
| JWT | zig-jwt | `git+https://github.com/leroycep/zig-jwt` |
| Logging | logly.zig | v0.1.0 |
| Env Config | dotenv-zig | `git+https://github.com/ealecho/dotenv-zig` |

## Architecture

### Directory Structure

```
src/
├── main.zig              # Entry point, route definitions
├── config.zig            # Environment config loader
├── logger.zig            # Logly wrapper with sync output
├── errors.zig            # Error handling middleware + error mapping
├── db/
│   ├── pool.zig          # pg.zig connection pool initialization
│   └── migrations.zig    # Schema migrations (CREATE TABLE IF NOT EXISTS)
├── models/
│   ├── user.zig          # User struct + CRUD queries
│   └── todo.zig          # Todo struct + CRUD queries
├── handlers/
│   ├── auth.zig          # POST /api/auth/register, /api/auth/login
│   └── todos.zig         # GET/POST/PUT/PATCH/DELETE /api/todos
├── middleware/
│   └── auth.zig          # JWT validation middleware (not currently used)
└── utils/
    ├── jwt.zig           # JWT create/validate with HS256
    └── password.zig      # Argon2id hash/verify
```

### Request Flow

1. Request hits Tokamak server
2. Routes matched in `main.zig`
3. `errors.withErrorHandler()` middleware sets custom error handler
4. Handler function executes (with dependency injection)
5. Errors are caught and mapped to structured JSON responses

### Key Patterns

#### Dependency Injection
Tokamak uses compile-time dependency injection. Handlers declare what they need:
```zig
pub fn list(allocator: std.mem.Allocator, req: *tk.Request, pool: *pg.Pool) ![]Todo.TodoResponse
```

#### Error Handling
Handlers return specific error types that get mapped to user-friendly messages:
```zig
// In handler
return error.UsernameTooShort;

// Mapped in errors.zig to:
// { "error": { "code": "validation_failed", "message": "Username must be at least 3 characters" } }
```

#### Authentication
JWT tokens are validated manually in handlers via `authenticate()` helper:
```zig
const user_id = try authenticate(allocator, req);
```

## Database

### PostgreSQL with Neon DB

- Uses `pg.zig` for connection pooling
- SSL required for Neon DB connections
- Connection pool size: 10

### Tables

**users:**
- `id` (SERIAL PRIMARY KEY)
- `username` (VARCHAR UNIQUE)
- `email` (VARCHAR UNIQUE)
- `password_hash` (VARCHAR)
- `created_at` (TIMESTAMP)

**todos:**
- `id` (SERIAL PRIMARY KEY)
- `user_id` (INTEGER, FK to users)
- `title` (VARCHAR)
- `description` (TEXT, nullable)
- `is_done` (BOOLEAN)
- `created_at`, `updated_at` (TIMESTAMP)

### Timestamp Handling

PostgreSQL timestamps are extracted as Unix epoch (bigint) in queries:
```sql
EXTRACT(EPOCH FROM created_at)::bigint as created_at
```

## API Endpoints

| Method | Path | Handler | Auth |
|--------|------|---------|------|
| GET | `/health` | static response | No |
| GET | `/docs` | Swagger UI | No |
| GET | `/docs/openapi.json` | OpenAPI spec | No |
| POST | `/api/auth/register` | `auth.register` | No |
| POST | `/api/auth/login` | `auth.login` | No |
| GET | `/api/todos` | `todos.list` | Yes |
| POST | `/api/todos` | `todos.create` | Yes |
| GET | `/api/todos/:id` | `todos.get` | Yes |
| PUT | `/api/todos/:id` | `todos.update` | Yes |
| PATCH | `/api/todos/:id` | `todos.patch` | Yes |
| DELETE | `/api/todos/:id` | `todos.remove` | Yes |

## Error Types

### Custom Application Errors

| Error | Maps To | HTTP Status |
|-------|---------|-------------|
| `UsernameTooShort` | "Username must be at least 3 characters" | 400 |
| `PasswordTooShort` | "Password must be at least 8 characters" | 400 |
| `InvalidEmail` | "Invalid email format" | 400 |
| `EmailAlreadyExists` | "Email is already registered" | 409 |
| `UsernameAlreadyExists` | "Username is already taken" | 409 |
| `InvalidCredentials` | "Invalid email or password" | 401 |
| `EmptyTitle` | "Title cannot be empty" | 400 |
| `TodoNotFound` | "Todo not found" | 404 |
| `InvalidId` | "Invalid ID format" | 400 |
| `PG` | "Database operation failed" | 500 |
| `Unauthorized` | "Authentication required" | 401 |

## Known Issues & Considerations

### Logly Async Output
Logly defaults to `async_write: true` which buffers output. We use sync mode:
```zig
try logger.initWithConfig(.{ .auto_sink = false, ... });
logger.addSink(console_sink);  // with async_write: false
```

### pg.zig Error Details
When `error.PG` occurs, detailed error info is in `connection.err` (PostgreSQL error code, message, hint). Currently we return a generic database error message. To access details, you'd need to capture them during the query execution.

### Swagger UI CDN
Swagger UI loads from cdnjs.cloudflare.com. If it shows blank:
- Check browser console for blocked resources
- Verify `/docs/openapi.json` returns valid JSON

## Build Commands

```bash
# Build
zig build

# Build and run
zig build run

# Run tests
zig build test
```

## Environment Variables

| Variable | Required | Example |
|----------|----------|---------|
| `DATABASE_URL` | Yes | `postgresql://user:pass@host/db?sslmode=require` |
| `JWT_SECRET` | Yes | `your-secret-key` |
| `PORT` | No | `8080` |

## Common Tasks

### Adding a New Endpoint

1. Create/update handler in `src/handlers/`
2. Add route in `src/main.zig` routes array
3. If protected, use `authenticate()` helper in handler

### Adding a New Error Type

1. Add error case in `src/errors.zig` `mapError()` function
2. Use new error in handler: `return error.YourNewError;`

### Adding a New Model

1. Create `src/models/yourmodel.zig`
2. Add migration in `src/db/migrations.zig`
3. Create handler in `src/handlers/`
4. Add routes in `src/main.zig`

### Modifying Database Schema

1. Add SQL in `src/db/migrations.zig`
2. Migrations use `CREATE TABLE IF NOT EXISTS` (safe to re-run)
3. For production, use proper migration versioning

## Testing Locally

```bash
# Start server
zig build run

# Test health
curl http://localhost:8080/health

# Register user
curl -X POST http://localhost:8080/api/auth/register \
  -H "Content-Type: application/json" \
  -d '{"username":"test","email":"test@test.com","password":"password123"}'

# Login
curl -X POST http://localhost:8080/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"test@test.com","password":"password123"}'

# Use returned token for todo operations
curl http://localhost:8080/api/todos \
  -H "Authorization: Bearer <token>"
```

## Code Style

- Use descriptive error types over generic ones
- Log at appropriate levels (info for requests, warn for client errors, error for server errors)
- Use `try` for error propagation
- Prefer compile-time checks where possible
- Keep handlers focused on request/response logic; business logic in models/utils
