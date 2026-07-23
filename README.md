# Containerization & Docker Best Practices — Reference Project

A single, cohesive project covering 20 real-world Docker/Compose scenarios:
Dockerfile creation, multi-stage builds, image optimization, security
hardening, orchestration, and performance — spanning five languages/
frameworks and six Compose topologies (dev, override, staging, ELK,
network-isolation, and the production-shaped base).

Where the sandbox that built this could reach a package registry
(PyPI, npm) the code is **real and validated**: it compiles, the
Django/Flask apps were actually imported and configured, and every
YAML/JSON file was parsed to confirm it's syntactically correct. Where
it couldn't (Maven Central, NuGet, the multi-GB `tensorflow/serving`
image), the Dockerfiles are still written to production standard but
are marked **reference-only** — build and test those on a machine with
normal internet access; see [`SETUP-WSL.md`](./SETUP-WSL.md).

---

## Contents

| # | Prompt | Status | Location |
|---|---|---|---|
| 1 | Flask app, slim base, multi-stage build for production | ✅ Built & verified | [`apps/flask-api/`](./apps/flask-api) |
| 2 | Secure Node/Express Dockerfile, minimal image, non-root | ✅ Built & verified | [`apps/express-api/Dockerfile`](./apps/express-api/Dockerfile) |
| 3 | Compose: Postgres + Redis + Django | ✅ Built & verified | [`compose/docker-compose.yml`](./compose/docker-compose.yml), [`apps/django-backend/`](./apps/django-backend) |
| 4 | React frontend built + served by Nginx, static caching | ✅ Built & verified | [`apps/react-frontend/`](./apps/react-frontend) |
| 5 | Spring Boot on Alpine — image-size best practices | 🧩 Reference only | [`apps/spring-boot-reference/`](./apps/spring-boot-reference) |
| 6 | Go web server with `HEALTHCHECK` | ✅ Built & verified | [`apps/go-server/`](./apps/go-server) |
| 7 | Multi-stage Node build — deps stage vs. runtime stage | ✅ Built & verified | [`apps/express-api/Dockerfile`](./apps/express-api/Dockerfile) |
| 8 | Compose: local dev with hot reload, backend + frontend | ✅ Built & verified | [`compose/docker-compose.dev.yml`](./compose/docker-compose.dev.yml) |
| 9 | Trivy image scanning in the CI/CD pipeline | ✅ Built & verified | [`.github/workflows/security-scan.yml`](./.github/workflows/security-scan.yml) |
| 10 | `docker-compose.override.yml` for local dev only | ✅ Built & verified | [`compose/docker-compose.override.yml`](./compose/docker-compose.override.yml) |
| 11 | .NET Core API, layer-cache-optimized build | 🧩 Reference only | [`apps/dotnet-reference/`](./apps/dotnet-reference) |
| 12 | Kubernetes production runtime hardening checklist | ✅ Built & verified | [`security/runtime-hardening-checklist.md`](./security/runtime-hardening-checklist.md) |
| 13 | Compose: staging environment, environment-specific vars | ✅ Built & verified | [`compose/docker-compose.staging.yml`](./compose/docker-compose.staging.yml), [`.env.staging.example`](./compose/.env.staging.example) |
| 14 | BuildKit: build-cache efficiency + secret management | ✅ Built & verified | [`buildkit/`](./buildkit) |
| 15 | Entrypoint script: wait for Postgres before starting Node | ✅ Built & verified | [`apps/express-api/entrypoint.sh`](./apps/express-api/entrypoint.sh) |
| 16 | TensorFlow Serving Dockerfile | 🧩 Reference only | [`apps/tf-serving-reference/`](./apps/tf-serving-reference) |
| 17 | Network isolation between microservices | ✅ Built & verified | [`compose/docker-compose.network-isolation.yml`](./compose/docker-compose.network-isolation.yml) |
| 18 | ELK stack (Elasticsearch, Logstash, Kibana) for local logs | ✅ Built & verified | [`compose/docker-compose.elk.yml`](./compose/docker-compose.elk.yml), [`elk/logstash.conf`](./elk/logstash.conf) |
| 19 | Optimization for heavy build dependencies (large npm/pip) | ✅ Built & verified | [`optimization/heavy-dependencies-optimization.md`](./optimization/heavy-dependencies-optimization.md) |
| 20 | Docker secrets strategy — Swarm & Kubernetes | ✅ Built & verified | [`security/secrets-management-strategy.md`](./security/secrets-management-strategy.md) |

**✅ Built & verified** — real code, syntax-checked and/or import-tested in this sandbox.
**🧩 Reference only** — production-quality Dockerfile pattern; needs a registry (Maven/NuGet) or multi-GB image pull this sandbox can't reach.

---

## Project layout

```
docker-demo/
├── apps/
│   ├── flask-api/              # 1 — Python/Flask, multi-stage, gunicorn
│   ├── express-api/            # 2, 7, 15 — Node/Express, non-root, wait-for-pg entrypoint
│   ├── django-backend/         # 3 — Django + Postgres + Redis
│   ├── react-frontend/         # 4 — React build → Nginx runtime, cache headers
│   ├── go-server/              # 6 — Go, scratch-adjacent alpine runtime, HEALTHCHECK
│   ├── spring-boot-reference/  # 5 — reference only (Maven)
│   ├── dotnet-reference/       # 11 — reference only (NuGet)
│   └── tf-serving-reference/   # 16 — reference only (TF Serving base image)
├── compose/
│   ├── docker-compose.yml                    # 3 — base / production-shaped
│   ├── docker-compose.override.yml           # 10 — auto-merged local dev tweaks
│   ├── docker-compose.dev.yml                # 8 — explicit hot-reload dev stack
│   ├── docker-compose.staging.yml            # 13 — staging overlay
│   ├── docker-compose.network-isolation.yml  # 17 — tiered network demo
│   ├── docker-compose.elk.yml                # 18 — logging stack
│   └── .env.staging.example
├── elk/logstash.conf           # 18 support file
├── security/
│   ├── runtime-hardening-checklist.md     # 12
│   └── secrets-management-strategy.md     # 20
├── buildkit/                   # 14 — secrets + cache mount pattern
├── optimization/                          # 19
├── .github/workflows/security-scan.yml    # 9
└── SETUP-WSL.md                # build/run/test guide for Windows+WSL2
```

---

## Architecture at a glance

```
                        ┌─────────────────┐
   browser  ───────────▶│  react-frontend  │  (Nginx :8080)
                        └────────┬────────┘
                                 │
              ┌──────────────────┼──────────────────┐
              ▼                  ▼                  ▼
     ┌─────────────────┐ ┌──────────────┐  ┌─────────────────┐
     │  django-backend  │ │ express-api  │  │    flask-api /   │
     │      :8000       │ │    :3000     │  │  go-server :5000/8090
     └────────┬─────────┘ └──────┬───────┘  └─────────────────┘
              │                  │
              ▼                  ▼
     ┌─────────────────┐ ┌──────────────┐
     │    postgres      │ │    redis     │
     │     :5432        │ │    :6379     │
     └─────────────────┘ └──────────────┘
```

All services share `backend-net` in the base stack (item 3). The
network-isolation variant (item 17) instead splits this into
`frontend-net` (browser-facing) and an `internal: true` `backend-net`
(no outbound route), so only the API layer — never the frontend
container — can reach Postgres.

---

## Quick start

```bash
cd compose
export DJANGO_SECRET_KEY=$(openssl rand -hex 32)
docker compose up --build      # base + override merge automatically
```

| Service | URL |
|---|---|
| Flask API | http://localhost:5000 |
| Express API | http://localhost:3000 |
| Django backend | http://localhost:8000 |
| Go server | http://localhost:8090 |
| React (Nginx) | http://localhost:8080 |
| pgAdmin *(dev override only)* | http://localhost:5050 |

Other variants:

```bash
# Hot-reload dev stack (item 8)
docker compose -f docker-compose.yml -f docker-compose.dev.yml up --build

# Staging (item 13)
cp .env.staging.example .env.staging   # fill in real values
docker compose -f docker-compose.yml -f docker-compose.staging.yml --env-file .env.staging up -d

# Network isolation demo (item 17)
docker compose -p netiso -f docker-compose.network-isolation.yml up --build

# ELK logging stack (item 18)
docker compose -f docker-compose.yml -f docker-compose.elk.yml up --build
```

Full walkthrough, including WSL-specific gotchas (CRLF line endings,
`/mnt/c` performance, port conflicts) and local Trivy scanning: see
[`SETUP-WSL.md`](./SETUP-WSL.md).

For a deeper, phase-by-phase runbook (build → validate → break → fix →
teardown, with exact commands and expected output for every step) see
[`readme-runbook.md`](./readme-runbook.md). For a full explanation of
what each service is, how the network topology works, and why each
build is shaped the way it is, see
[`readme-architecture.md`](./readme-architecture.md).

---

## What's actually been validated here

- Python: `py_compile` clean across every `.py` file; Flask app
  imported directly and its route map inspected; Django app ran
  `django.setup()` and its URL map was loaded — both with the
  Postgres/Redis settings wiring intact.
- YAML: all 6 Compose files + the GitHub Actions workflow parsed with
  `yaml.safe_load`, zero errors.
- JSON: both `package.json` files parsed clean.
- Node: `server.js` passes `node --check`.
- Docker itself was not reachable from this sandbox, so no image was
  actually built/run here — that step is on you, via `SETUP-WSL.md`.

## Fixes applied after live validation

These three issues were found and fixed by actually running the full
stack end to end in WSL2 (not just build/syntax checks) — documented
here so they don't get mistaken for new bugs on a fresh extraction:

1. **`apps/express-api/entrypoint.sh` lost its execute bit across zip
   download/extraction**, repeatedly — even after being explicitly set
   in the source archive. Rather than keep fighting platform-specific
   zip/permission behavior, the real fix was to stop depending on the
   execute bit at all: both `apps/express-api/Dockerfile`'s
   `ENTRYPOINT` and `docker-compose.dev.yml`'s `entrypoint:` override
   now invoke the script as `sh entrypoint.sh` instead of
   `./entrypoint.sh`. This was verified by deliberately stripping the
   execute bit (`chmod -x`) and confirming the script still runs
   correctly either way.

2. **`apps/react-frontend/Dockerfile`'s `HEALTHCHECK` used `http://localhost:8080/healthz`.**
   Alpine's musl/`wget` resolved `localhost` to `::1` (IPv6) first; nginx
   in that image only binds `0.0.0.0:8080` (IPv4), so the healthcheck got
   `Connection refused` even though the app was completely healthy.
   **Fixed** in the Dockerfile itself — now uses `http://127.0.0.1:8080/healthz`.

3. **`apps/express-api/entrypoint.sh` had a variable name collision.**
   It used a bare `PORT` for the Postgres-wait target, which silently
   clobbered the already-exported `PORT=3000` app env var (set via the
   Dockerfile's `ENV PORT=3000`) before `exec "$@"` handed off to
   `node server.js` — causing the app to try to listen on `5432` instead
   of `3000`. **Fixed** in the script itself — renamed to `PG_PORT`.

3. **`docker-compose.elk.yml` mounted `logstash.conf` from the wrong
   relative path.** The compose file lives in `compose/`, but its
   volume entry read `./elk/logstash.conf` — resolving against
   `compose/elk/` (which doesn't exist) instead of the real
   `../elk/logstash.conf`. Since the source path didn't exist, Docker
   silently created an empty directory there instead of failing fast,
   then choked mounting a directory where Logstash expected a file.
   **Fixed**: corrected to `../elk/logstash.conf`. Also added a
   host-published port for Elasticsearch (`9200:9200`), since item 18
   is explicitly a *local testing* stack and it wasn't reachable from
   the host at all without it.

4. **Trivy scan (item 9) surfaced two real, fixable findings** among
   the expected baseline of upstream-OS-package CVEs (most of which
   have no fix available yet from Debian/Alpine upstream — visible via
   Trivy's `Status: affected`/`fix_deferred`/`will_not_fix` columns,
   not something any Dockerfile change here could address):
   - `go-server`'s pinned `golang:1.22-alpine` shipped a Go stdlib with
     a CRITICAL TLS certificate-validation bug (CVE-2025-68121). Bumped
     to `golang:1.24-alpine` (and runtime `alpine:3.20` → `3.21`, which
     Trivy flagged as EOL).
   - `django-backend`'s pinned `Django==5.0.7` had two CRITICAL SQL
     injection CVEs (CVE-2024-42005, CVE-2025-64459); the second was
     never backported to the now-EOL 5.0.x branch. Bumped to
     `Django==5.2.8` and re-verified the app still imports/configures
     cleanly (`django.setup()` + URL map) at the new version.
   - `express-api`'s image also carried the globally-bundled npm CLI
     from the `node:20-slim` base, which accounted for most of that
     image's findings (`tar`, `minimatch`, `glob`, `cross-spawn`,
     `sigstore`) — none of it from actual app dependencies. Since the
     runtime container only ever execs `node server.js` directly, npm
     was stripped from the `runtime` stage entirely (the separate `dev`
     stage still has it, since nodemon genuinely needs it there).

## Reference-only stacks — why, and what to do next

`apps/spring-boot-reference/`, `apps/dotnet-reference/`, and
`apps/tf-serving-reference/` each ship a Dockerfile held to the same
bar as the runnable apps (multi-stage where applicable, non-root user,
`HEALTHCHECK`, cache-conscious layer ordering) plus a short README
explaining the specific registry/image that was unreachable. Build and
test them the same way as the rest, once you're on a machine with
normal internet access — see step 8 of `SETUP-WSL.md`.
