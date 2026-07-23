#!/usr/bin/env sh
# Item 15: wait-for-postgres entrypoint.
# Blocks container startup until Postgres accepts connections, then
# execs the real command (so it becomes PID 1 and signals propagate).
set -e

HOST="${DB_HOST:-postgres}"
# NOTE: deliberately named PG_PORT, not PORT - the app's own PORT env var
# (e.g. 3000 for Express) is already exported into this shell's environment
# via the Dockerfile's `ENV PORT=3000`. Reassigning a bare `PORT` here would
# silently clobber it for the `exec "$@"` at the bottom of this script,
# causing the app to boot on the Postgres port instead of its own port.
PG_PORT="${DB_PORT:-5432}"
TIMEOUT="${DB_WAIT_TIMEOUT:-30}"

echo "Waiting for postgres at ${HOST}:${PG_PORT} (timeout ${TIMEOUT}s)..."
elapsed=0
until node -e "require('net').createConnection({host:process.argv[1],port:process.argv[2]}).on('connect', () => process.exit(0)).on('error', () => process.exit(1))" "$HOST" "$PG_PORT" 2>/dev/null; do
  elapsed=$((elapsed + 1))
  if [ "$elapsed" -ge "$TIMEOUT" ]; then
    echo "Timed out waiting for postgres" >&2
    exit 1
  fi
  sleep 1
done

echo "Postgres is up - starting app"
exec "$@"
