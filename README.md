# Zig Todo API

A RESTful Todo API built with Zig 0.15.2, featuring JWT authentication, PostgreSQL database, and comprehensive error handling.

## Features

- User registration and authentication with JWT tokens
- CRUD operations for todos (per-user isolation)
- Password hashing with Argon2id
- PostgreSQL database with connection pooling
- Automatic database migrations
- Structured logging with Logly
- Swagger/OpenAPI documentation
- Comprehensive error handling with descriptive messages

## Tech Stack

| Component | Technology |
|-----------|------------|
| Language | Zig 0.15.2 |
| Web Framework | [Tokamak](https://github.com/cztomsik/tokamak) |
| Database | PostgreSQL (any provider) |
| DB Driver | [pg.zig](https://github.com/karlseguin/pg.zig) |
| JWT | [zig-jwt](https://github.com/leroycep/zig-jwt) |
| Logging | [logly.zig](https://github.com/muhammad-fiaz/logly.zig) |
| Env Config | [dotenv-zig](https://github.com/ealecho/dotenv-zig) |

## Project Structure

```
zig-todo/
├── src/
│   ├── main.zig              # Application entry point, routes
│   ├── config.zig            # Environment configuration
│   ├── logger.zig            # Logging setup
│   ├── errors.zig            # Error handling middleware
│   ├── db/
│   │   ├── pool.zig          # Database connection pool
│   │   └── migrations.zig    # Schema migrations
│   ├── models/
│   │   ├── user.zig          # User model and queries
│   │   └── todo.zig          # Todo model and queries
│   ├── handlers/
│   │   ├── auth.zig          # Auth endpoints (register, login)
│   │   └── todos.zig         # Todo CRUD endpoints
│   ├── middleware/
│   │   └── auth.zig          # Authentication middleware
│   └── utils/
│       ├── jwt.zig           # JWT token utilities
│       └── password.zig      # Password hashing utilities
├── build.zig                 # Build configuration
├── build.zig.zon             # Dependencies
├── .env.example              # Example environment variables
└── README.md
```

## Quick Start

### Prerequisites

- [Zig 0.15.2](https://ziglang.org/download/)
- PostgreSQL database (see [Database Providers](#database-providers) below)

### Setup

1. Clone the repository:
   ```bash
   git clone <repository-url>
   cd zig-todo
   ```

2. Create `.env` file from example:
   ```bash
   cp .env.example .env
   ```

3. Configure environment variables in `.env`:
   ```env
   DATABASE_URL=postgresql://user:password@host:5432/database?sslmode=require
   JWT_SECRET=your-secret-key-here-change-in-production
   PORT=8080
   ```

4. Build and run:
   ```bash
   zig build run
   ```

The server will start on `http://0.0.0.0:8080` (or your configured port).

## API Endpoints

### Health Check

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/health` | Health check |

### Documentation

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/docs` | Swagger UI |
| GET | `/docs/openapi.json` | OpenAPI specification |

### Authentication

| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | `/api/auth/register` | Register a new user |
| POST | `/api/auth/login` | Login and get JWT token |

### Todos (Requires Authentication)

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/todos` | List all todos for user |
| POST | `/api/todos` | Create a new todo |
| GET | `/api/todos/:id` | Get a specific todo |
| PUT | `/api/todos/:id` | Update a todo (full) |
| PATCH | `/api/todos/:id` | Update a todo (partial) |
| DELETE | `/api/todos/:id` | Delete a todo |

## Usage Examples

### Register a User

```bash
curl -X POST http://localhost:8080/api/auth/register \
  -H "Content-Type: application/json" \
  -d '{
    "username": "johndoe",
    "email": "john@example.com",
    "password": "securepass123"
  }'
```

Response:
```json
{
  "id": 1,
  "username": "johndoe",
  "email": "john@example.com",
  "message": "User registered successfully"
}
```

### Login

```bash
curl -X POST http://localhost:8080/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{
    "email": "john@example.com",
    "password": "securepass123"
  }'
```

Response:
```json
{
  "token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "user": {
    "id": 1,
    "username": "johndoe",
    "email": "john@example.com"
  }
}
```

### Create a Todo

```bash
curl -X POST http://localhost:8080/api/todos \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <your-token>" \
  -d '{
    "title": "Buy groceries",
    "description": "Milk, eggs, bread"
  }'
```

Response:
```json
{
  "id": 1,
  "title": "Buy groceries",
  "description": "Milk, eggs, bread",
  "is_done": false,
  "created_at": 1735912345,
  "updated_at": 1735912345
}
```

### List Todos

```bash
curl http://localhost:8080/api/todos \
  -H "Authorization: Bearer <your-token>"
```

### Update a Todo

```bash
curl -X PUT http://localhost:8080/api/todos/1 \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <your-token>" \
  -d '{
    "title": "Buy groceries",
    "description": "Milk, eggs, bread, butter",
    "is_done": true
  }'
```

### Partial Update (PATCH)

```bash
curl -X PATCH http://localhost:8080/api/todos/1 \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <your-token>" \
  -d '{"is_done": true}'
```

### Delete a Todo

```bash
curl -X DELETE http://localhost:8080/api/todos/1 \
  -H "Authorization: Bearer <your-token>"
```

## Error Responses

The API returns structured error responses:

```json
{
  "error": {
    "code": "validation_failed",
    "message": "Username must be at least 3 characters",
    "details": null
  }
}
```

### Error Codes

| Code | HTTP Status | Description |
|------|-------------|-------------|
| `validation_failed` | 400 | Invalid request data |
| `missing_field` | 400 | Required field is missing |
| `unauthorized` | 401 | Authentication required |
| `invalid_credentials` | 401 | Invalid email or password |
| `token_expired` | 401 | JWT token has expired |
| `token_invalid` | 401 | Invalid JWT token |
| `not_found` | 404 | Resource not found |
| `already_exists` | 409 | Resource already exists |
| `conflict` | 409 | Resource conflict |
| `database_error` | 500 | Database operation failed |
| `internal_error` | 500 | Unexpected server error |

## Database Schema

### Users Table

```sql
CREATE TABLE users (
    id SERIAL PRIMARY KEY,
    username VARCHAR(255) NOT NULL UNIQUE,
    email VARCHAR(255) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);
```

### Todos Table

```sql
CREATE TABLE todos (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title VARCHAR(255) NOT NULL,
    description TEXT,
    is_done BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX idx_todos_user_id ON todos(user_id);
```

## Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `DATABASE_URL` | Yes | - | PostgreSQL connection string |
| `JWT_SECRET` | Yes | - | Secret key for JWT signing |
| `PORT` | No | 8080 | Server port |

JWT tokens expire after 7 days by default.

## Database Providers

This project works with any PostgreSQL database. Here are recommended serverless providers:

| Provider | Free Tier | Setup Link |
|----------|-----------|------------|
| **Neon** | 0.5 GB storage | [neon.tech](https://neon.tech) |
| **Supabase** | 500 MB, 2 projects | [supabase.com](https://supabase.com) |
| **Vercel Postgres** | 256 MB | [vercel.com/storage/postgres](https://vercel.com/storage/postgres) |
| **Railway** | $5 credit/month | [railway.app](https://railway.app) |

### Connection String Format

```
postgresql://user:password@host:port/database?sslmode=require
```

**Important**: Use `sslmode=require` for all cloud providers. Avoid `sslmode=verify-full` as it requires CA certificate configuration.

### Provider Examples

```bash
# Neon
DATABASE_URL="postgresql://user:pass@ep-cool-name-123456.us-east-2.aws.neon.tech/neondb?sslmode=require"

# Supabase
DATABASE_URL="postgresql://postgres:pass@db.abcdefghijkl.supabase.co:5432/postgres?sslmode=require"

# Vercel Postgres
DATABASE_URL="postgresql://user:pass@ep-cool-name-123456.us-east-1.postgres.vercel-storage.com/verceldb?sslmode=require"

# Railway
DATABASE_URL="postgresql://postgres:pass@containers-us-west-123.railway.app:5432/railway?sslmode=require"

# Local PostgreSQL
DATABASE_URL="postgresql://postgres:postgres@localhost:5432/zig_todo"
```

See `.env.example` for a ready-to-use template.

## Development

### Build

```bash
zig build
```

### Run

```bash
zig build run
```

### Run Tests

```bash
zig build test
```

## License

MIT
