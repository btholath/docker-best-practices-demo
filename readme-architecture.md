# Architecture Reference

This document explains **what each piece is, how they talk to each
other, and why they're built the way they are.** Read this before the
runbook if you're new to the project — the runbook tells you *what to
type*, this tells you *what it means*.

---

## 1. System overview

This project is five independently-built application services, fronted
by an Nginx-served React app, backed by Postgres and Redis, all wired
together with Docker Compose. There are six different Compose
"topologies" (files) layered on top of the same base — one for local
dev, one for staging, one for a network-isolation demo, one for
centralized logging — because in a real job you rarely run just one
fixed configuration; you run different shapes of the same system
depending on the environment.

```
                          ┌──────────────────┐
        browser ─────────▶│  react-frontend   │  Nginx :8080
                          └─────────┬─────────┘
                                    │
           ┌────────────────────────┼────────────────────────┐
           ▼                        ▼                        ▼
  ┌──────────────────┐    ┌──────────────────┐    ┌──────────────────┐
  │  django-backend    │   │   express-api     │   │  flask-api /      │
  │      :8000         │   │      :3000        │   │  go-server        │
  │                     │   │                    │   │  :5000 / :8090    │
  └─────────┬───────────┘   └─────────┬──────────┘   └──────────────────┘
            │                         │
            ▼                         ▼
  ┌───────────────────┐    ┌───────────────────┐
  │      postgres       │   │       redis         │
  │       :5432         │   │       :6379          │
  └───────────────────┘    └───────────────────┘
```

`flask-api` and `go-server` are standalone services with no database
dependency — included to demonstrate multi-stage builds and
`HEALTHCHECK` patterns in two more languages, not because they're
functionally wired into the rest of the stack.

---

## 2. Service-by-service breakdown

### `flask-api` (Python / Flask)
- **Purpose**: minimal REST service, demonstrates a slim multi-stage
  Python build.
- **Build**: `builder` stage creates a venv and installs deps;
  `runtime` stage copies just the venv + `app.py` into a fresh
  `python:3.12-slim` image. The compiler toolchain used to build any
  wheels never ships in the final image.
- **Runs as**: non-root `appuser`.
- **Serves via**: gunicorn, 2 workers.
- **Port**: 5000.

### `express-api` (Node / Express)
- **Purpose**: REST service backed by Postgres, demonstrates a
  wait-for-dependency startup pattern.
- **Build**: three stages —
  - `deps`: installs **production-only** dependencies (`npm install
    --omit=dev`) for the real runtime image.
  - `dev`: installs **all** dependencies including `nodemon`, used
    only by `docker-compose.dev.yml` for hot reload. Kept as a
    separate stage so the production image never carries dev tooling.
  - `runtime`: the actual production image. Copies only the `deps`
    stage's `node_modules`, strips the base image's bundled npm CLI
    (never needed — the container only ever execs `node server.js`
    directly), runs as non-root `nodeuser`.
- **Startup gate**: `entrypoint.sh` polls Postgres on `postgres:5432`
  before handing off to `node server.js` via `exec "$@"` — so the app
  process becomes PID 1 and receives signals correctly (important for
  graceful shutdown under `docker stop`).
- **Port**: 3000.

### `django-backend` (Python / Django)
- **Purpose**: REST service demonstrating Postgres + Redis
  integration in a single app.
- **Build**: `builder` stage compiles `psycopg2` (needs `gcc`/
  `libpq-dev`), `runtime` stage only carries the compiled venv plus
  the lightweight `libpq5` runtime library — the compiler never ships.
- **Config**: all settings driven by environment variables
  (`POSTGRES_*`, `REDIS_*`, `DJANGO_*`) — no secrets or environment
  assumptions hardcoded into `settings.py`.
- **Note**: Django connects to Postgres/Redis lazily, on first request
  that needs them — the process can boot and bind its port
  successfully even before the DB is reachable. Don't mistake "gunicorn
  started" for "DB connection confirmed."
- **Port**: 8000.

### `react-frontend` (React / Nginx)
- **Purpose**: static SPA build, served by a hardened Nginx config.
- **Build**: `builder` stage runs `npm run build` (Vite); `runtime`
  stage copies only the built `dist/` output into `nginx:1.27-alpine`
  — no Node runtime, no `node_modules`, no build tooling in the final
  image at all.
- **Caching strategy**: hashed JS/CSS/image assets get
  `Cache-Control: public, immutable` for a year (safe — their
  filenames change on every rebuild); `index.html` itself gets
  `no-cache` so a fresh deploy is picked up on next load instead of
  being stuck behind a stale cached shell page.
- **`HEALTHCHECK` note**: uses `127.0.0.1`, not `localhost` —
  Alpine's musl/`wget` resolves `localhost` to IPv6 (`::1`) first, and
  nginx here only binds IPv4 (`0.0.0.0`), so `localhost` would fail
  even with a perfectly healthy server.
- **Port**: 8080 (production build); 5173 (Vite dev server, dev-mode
  only — see `docker-compose.dev.yml`).

### `go-server` (Go)
- **Purpose**: standalone service, demonstrates the smallest possible
  production image in this project.
- **Build**: `builder` stage (`golang:1.24-alpine`) compiles a static
  binary (`CGO_ENABLED=0`); `runtime` stage is bare `alpine:3.21` plus
  just `wget` (needed so `HEALTHCHECK` has something to call — the Go
  binary itself has no HTTP client tooling baked into the shell).
- **Result**: ~24MB total image, of which ~7MB is genuinely new
  content (the rest is the shared Alpine base layer).
- **Port**: 8090.

### `postgres` / `redis`
- Off-the-shelf `postgres:16-alpine` / `redis:7-alpine` images, not
  custom-built. Both have real `HEALTHCHECK`s wired into Compose's
  `depends_on: condition: service_healthy`, so dependent services
  don't start racing an unready database.

---

## 3. Compose topologies — what each file is for

All files live in `compose/` and are meant to be layered with `-f`
flags; later files override/extend earlier ones.

| File | Purpose | Typical invocation |
|---|---|---|
| `docker-compose.yml` | The base, production-shaped definition. Every service, healthcheck, and network defined here. | `docker compose up` |
| `docker-compose.override.yml` | **Auto-merges** with the base file with no `-f` flag needed (Compose's own convention). Adds local-dev conveniences: exposed Postgres port, bind-mounted source for live edits, pgAdmin. | `docker compose up` (automatic) |
| `docker-compose.dev.yml` | A fuller dev environment than the override file — Express runs under `nodemon`, Django under its autoreloading `runserver`, React runs Vite's own dev server (port 5173) instead of the Nginx-served production build. | `docker compose -f docker-compose.yml -f docker-compose.dev.yml up` |
| `docker-compose.staging.yml` | Staging-specific env vars and resource limits, layered on the base. No containers of its own — just overrides. | `docker compose -f docker-compose.yml -f docker-compose.staging.yml --env-file .env.staging up` |
| `docker-compose.network-isolation.yml` | Standalone demo (not layered on the base) showing tiered network isolation: `frontend-net` (browser-facing) vs. an `internal: true` `backend-net` (no outbound route) that only API services can join. | `docker compose -p netiso -f docker-compose.network-isolation.yml up` |
| `docker-compose.elk.yml` | Adds Elasticsearch + Logstash + Kibana, layered on the base. Elasticsearch is genuinely resource-hungry (`ES_JAVA_OPTS` capped at 512MB here for a laptop-friendly footprint). | `docker compose -f docker-compose.yml -f docker-compose.elk.yml up` |

**Why layering instead of one file with profiles?** Layering keeps
each concern (dev conveniences, staging config, logging stack) in its
own file that a reviewer can read in isolation, and lets you combine
only the pieces you need for a given task instead of maintaining one
increasingly-conditional mega-file.

---

## 4. Network topology

### Base stack (`docker-compose.yml`)
Every service shares a single bridge network, `backend-net`. Simple,
appropriate for a small demo stack where every service is trusted.

### Network-isolation demo (`docker-compose.network-isolation.yml`)
Deliberately more restrictive, to demonstrate defense-in-depth:

```
   frontend-net (bridge, has outbound route)
   ┌─────────────────────────────────────────┐
   │  react-frontend        express-api        │
   └─────────────────────────────────────────┘
                                │
                                │ (express-api is on BOTH networks)
                                ▼
   backend-net (bridge, internal: true — NO outbound route)
   ┌─────────────────────────────────────────┐
   │  express-api            postgres           │
   └─────────────────────────────────────────┘
```

`react-frontend` is only ever attached to `frontend-net` — it has no
path to Postgres at all, at the network layer, regardless of anything
the application code does. `express-api` bridges both networks, so it
*can* reach Postgres, but Postgres itself lives on the `internal: true`
network, meaning nothing on that network can reach the outside internet
either — a second layer of containment even if `express-api` were
compromised.

This was verified directly during validation:
```
docker compose -p netiso exec react-frontend wget ... postgres:5432
→ PASS: unreachable, as intended

docker compose -p netiso exec express-api node -e "...connect to postgres..."
→ PASS: express reached postgres
```

---

## 5. Data flow: a request through the stack

Example: browser hits `react-frontend`, which (in a real, non-demo
build) would call `express-api`, which reads/writes Postgres.

1. Browser → `react-frontend:8080` (Nginx serves the static SPA shell
   and JS bundle).
2. SPA JS → `express-api:3000` (an XHR/fetch call the frontend code
   would make — not wired up in this minimal demo, but this is the
   intended shape).
3. `express-api` → `postgres:5432` for any persisted data.
4. Response flows back the same path.

`django-backend` is a parallel, independent path — it's not chained
behind `express-api` or `react-frontend`; it's a second backend
service demonstrating a different framework/DB-integration pattern,
reachable directly on its own port.

---

## 6. Security posture (as actually built and verified)

- **Every custom-built image runs as a non-root user** — verified at
  runtime (`docker exec ... whoami`), not just declared in the
  Dockerfile, since a `USER` directive can be silently defeated by
  base-image defaults or entrypoint scripts that re-elevate.
- **Multi-stage builds throughout** — no compiler toolchain, no dev
  dependencies, and (for `express-api`) not even the base image's own
  bundled `npm` CLI ships in the production image.
- **Secrets never baked into image layers** — `DJANGO_SECRET_KEY` is
  required at `docker compose up` time via `${DJANGO_SECRET_KEY:?...}`,
  which fails fast if unset rather than silently defaulting to
  something insecure.
- **`docker-compose.network-isolation.yml`** demonstrates network-layer
  containment beyond application-layer trust.
- **Trivy (item 9)** scans every built image in CI
  (`.github/workflows/security-scan.yml`) and blocks the pipeline on
  CRITICAL/HIGH findings. See `readme-runbook.md` §11 for what a real
  scan found and how two genuine CVEs were fixed via dependency
  version bumps (not every finding is fixable — see that section for
  how to tell the difference).
- **`security/runtime-hardening-checklist.md`** and
  **`security/secrets-management-strategy.md`** cover the production
  Kubernetes/Swarm hardening this local Compose demo doesn't itself
  need to implement (e.g. Pod Security Admission, Vault-issued dynamic
  credentials) but that a real deployment of this system would.

---

## 7. Known limitations / non-goals

- `flask-api` and `go-server` are not functionally wired into the rest
  of the stack — they exist to demonstrate build patterns in those
  languages, not to serve a real feature.
- `django-backend` and `express-api` don't share a schema or actually
  call each other — each is a self-contained demonstration of a
  framework + datastore integration pattern.
- The reference-only stacks (`apps/spring-boot-reference/`,
  `apps/dotnet-reference/`, `apps/tf-serving-reference/`) have never
  been built or run — see `readme-runbook.md` §12 for what's needed to
  actually validate them.
- This is a local-dev/demo topology. Production deployment specifics
  (ingress, TLS termination, autoscaling, persistent volume backup)
  are intentionally out of scope — see the `security/` docs for the
  adjacent production-hardening guidance that *is* included.
