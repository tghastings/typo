#!/bin/bash
set -e

# Remove any stale PID file
rm -f /app/tmp/pids/server.pid

# Ensure storage directories exist and are writable
echo "Checking storage directories..."
mkdir -p /app/storage /app/tmp/cache /app/log /app/public/uploads

# Test write permissions for Active Storage
if ! touch /app/storage/.write_test 2>/dev/null; then
    echo "WARNING: /app/storage is not writable. Active Storage uploads will fail."
    echo "If using Docker volumes, ensure proper permissions on the host directory."
else
    rm -f /app/storage/.write_test
    echo "Storage directory is writable"
fi

# Generate secret key if not set
if [ -z "$SECRET_KEY_BASE" ]; then
    export SECRET_KEY_BASE=$(bundle exec rails secret)
    echo "Warning: SECRET_KEY_BASE was not set. Generated a temporary one."
    echo "For production, set SECRET_KEY_BASE environment variable."
fi

# Database setup
echo "Checking database..."
if [ "$DATABASE_URL" ]; then
    echo "Using DATABASE_URL for database connection"
elif [ "$TYPO_DB_ADAPTER" = "postgresql" ]; then
    echo "Using PostgreSQL database"
else
    echo "Using SQLite database"
    # Ensure SQLite database directory exists
    mkdir -p /app/db
fi

# Wait for database to be ready (for PostgreSQL)
if [ "$DATABASE_URL" ] || [ "$TYPO_DB_ADAPTER" = "postgresql" ]; then
    echo "Waiting for database..."
    for i in {1..30}; do
        bundle exec rails db:version 2>/dev/null && break
        echo "Waiting for database connection... (attempt $i/30)"
        sleep 2
    done
fi

# Run database setup
echo "Running database setup..."

# Probe the database in three distinguishable states rather than one boolean.
#
# The previous version asked a single yes/no question and swallowed stderr, so a
# container that failed to boot for ANY reason -- a syntax error in a model, a
# missing gem, an unreadable volume -- was indistinguishable from "this database
# is new". The remedy it then applied was db:schema:load, which drops and
# recreates every table. A transient boot fault would silently destroy the blog.
#
# Exit status now means "did the app boot and reach the database", and the
# printed token means "what state is the schema in". They are separate questions
# and must not be collapsed.
#
# Note the `if` wrapper. This script runs under `set -e`, and a bare
# `probe_output=$(...)` assignment inherits the command's exit status, so a
# failing probe would abort the script instantly -- before the handler below
# could explain why. Command substitution inside an `if` condition is exempt.
if probe_output=$(bundle exec rails runner '
  conn  = ActiveRecord::Base.connection
  other = (conn.tables - %w[schema_migrations ar_internal_metadata]).size
  print(conn.table_exists?("blogs") ? "READY" : (other.zero? ? "EMPTY" : "PARTIAL"))
' 2>&1); then
    probe_status=0
else
    probe_status=$?
fi

if [ $probe_status -ne 0 ]; then
    echo "FATAL: the application could not boot or could not reach its database." >&2
    echo "Refusing to modify the database, because a boot failure is not evidence" >&2
    echo "that the database is empty. Nothing has been changed." >&2
    echo "--- error from the probe ---" >&2
    echo "$probe_output" >&2
    exit 1
fi

case "$probe_output" in
    *READY*)
        echo "Existing database detected. Running migrations..."
        bundle exec rails db:migrate
        ;;
    *EMPTY*)
        # Only reached when the app booted cleanly AND the database holds no
        # tables of its own, so there is provably nothing here to destroy.
        echo "Database is empty. Loading schema and seeding..."
        DISABLE_DATABASE_ENVIRONMENT_CHECK=1 bundle exec rails db:schema:load
        bundle exec rails db:seed
        ;;
    *PARTIAL*)
        echo "FATAL: the database has tables but no 'blogs' table." >&2
        echo "This is a half-initialised or foreign database. Loading the schema" >&2
        echo "would destroy whatever is in it, so this is being left alone." >&2
        echo "Inspect it, then either restore a backup or start from an empty volume." >&2
        exit 1
        ;;
    *)
        echo "FATAL: unrecognised probe result: ${probe_output}" >&2
        exit 1
        ;;
esac

# Seed only a schema-loaded but contentless database. Never destructive.
if bundle exec rails runner 'exit(Blog.count.zero? ? 0 : 1)'; then
    echo "No blog record found. Seeding..."
    bundle exec rails db:seed || true
fi

# Clear Rails cache if requested
if [ "$CLEAR_CACHE" = "true" ]; then
    echo "Clearing Rails cache..."
    bundle exec rails runner "Rails.cache.clear rescue nil; PageCache.sweep_all rescue nil" 2>/dev/null || true
    echo "Cache cleared"
fi

echo "Starting Typo Blog..."
exec "$@"
