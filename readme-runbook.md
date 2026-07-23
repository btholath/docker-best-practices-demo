# Runbook

A complete, in-order walkthrough: build every image, run the full
stack, validate each piece actually works (not just "container is
up"), exercise every Compose variant, scan for vulnerabilities, and
tear everything down cleanly.

**Read `readme-architecture.md` first** if you haven't — this document
assumes you know what each service is and why the network/build shapes
look the way they do.

**Conventions used below:**
- Run one command block at a time. Don't paste multiple `docker run` /
  `sleep` / `curl` lines together as one block — fast multi-line pastes
  have been observed to garble in some terminals and cause confusing,
  hard-to-diagnose failures that have nothing to do with the actual
  commands.
- Every phase has an **expected result**. If what you see doesn't
  match, stop and diagnose before moving to the next phase — later
  phases assume earlier ones genuinely passed, not just "looked close
  enough."
- `⚠` marks a real bug this project's own images/config had at some
  point, already fixed in this copy, included so you recognize the
  symptom if you ever see it again while modifying the code yourself.

---

## Phase 0 — Prerequisites

```bash
docker --version
docker compose version
```
**Expect**: Docker 24+, Compose v2+. If either command isn't found,
install Docker Desktop (with WSL2 integration enabled, if you're on
Windows) before continuing.

---

## Phase 1 — Get the code

Unzip into your **Linux filesystem**, not `/mnt/c/...` if you're on
WSL2 — bind-mount and build performance is significantly worse across
the Windows/Linux filesystem boundary.

```bash
cd ~
unzip docker-demo.zip -d docker-demo
cd docker-demo
find . -maxdepth 2 -type d
```
**Expect**: `apps`, `compose`, `security`, `buildkit`, `optimization`,
`elk`, `.github` all listed.

`⚠` **Known issue**: `apps/express-api/entrypoint.sh` has repeatedly
lost its Unix execute bit across different zip download/extraction
paths, even when explicitly set in the source archive. This project's
Dockerfile and `docker-compose.dev.yml` now invoke it as `sh
entrypoint.sh` rather than `./entrypoint.sh` specifically so this
can't break your build — you should **not** need to `chmod +x`
anything manually. If you ever see `permission denied:
"./entrypoint.sh"`, it means something re-introduced a bare
`./entrypoint.sh` invocation somewhere — check `apps/express-api/Dockerfile`'s
`ENTRYPOINT` line and `docker-compose.dev.yml`'s `entrypoint:` override.

---

## Phase 2 — Build every image standalone

```bash
docker build -t flask-api      apps/flask-api
```
```bash
docker build -t express-api    apps/express-api
```
```bash
docker build -t django-backend apps/django-backend
```
```bash
docker build -t react-frontend apps/react-frontend
```
```bash
docker build -t go-server      apps/go-server
```
```bash
docker images | grep -E "flask-api|express-api|django-backend|react-frontend|go-server"
```
**Expect**: all five build cleanly, ending in `exporting to image`.
Sizes should roughly match: flask-api ~200MB, express-api ~300MB,
django-backend ~275MB, react-frontend ~75MB, go-server ~24MB. If any
image is dramatically larger than this, the multi-stage build likely
isn't discarding the builder stage correctly — check the Dockerfile's
`FROM ... AS runtime` stage only copies compiled artifacts, not source.

---

## Phase 3 — Smoke-test each image standalone (no Compose yet)

**Flask:**
```bash
docker run -d --name t-flask -p 5000:5000 flask-api
```
```bash
sleep 2 && curl -s http://localhost:5000/healthz && echo
```
**Expect**: `{"status":"ok"}`
```bash
docker logs t-flask --tail 10
```
```bash
docker rm -f t-flask
```

**Express** (deliberately given a bad DB host to confirm the
wait-for-Postgres logic actually engages):
```bash
docker run -d --name t-express -p 3000:3000 -e DB_HOST=nonexistent express-api
```
```bash
sleep 3 && docker logs t-express --tail 10
```
**Expect**: `Waiting for postgres at nonexistent:5432 (timeout 30s)...`
— it's supposed to be stuck retrying; that's correct behavior, not a
failure.
```bash
docker rm -f t-express
```

**Django** (also expected to run without a live Postgres — Django
connects lazily, only on a request that touches the DB):
```bash
docker run -d --name t-django -p 8001:8000 django-backend
```
```bash
sleep 2 && curl -s http://localhost:8001/healthz && echo
```
**Expect**: `{"status": "ok"}`
```bash
docker logs t-django --tail 10
```
```bash
docker rm -f t-django
```

**Go:**
```bash
docker run -d --name t-go -p 8090:8090 go-server
```
```bash
sleep 2 && curl -s http://localhost:8090/healthz && echo
```
**Expect**: `{"status":"ok"}`
```bash
docker rm -f t-go
```

**React/Nginx:**
```bash
docker run -d --name t-react -p 8080:8080 react-frontend
```
```bash
sleep 2 && curl -s http://localhost:8080/healthz && echo
```
**Expect**: `{"status":"ok"}`
```bash
curl -sI http://localhost:8080/ | grep -i cache-control
```
**Expect**: `Cache-Control: no-cache` — this is correct for
`index.html` specifically (see `readme-architecture.md` §2 on the
caching strategy); it does not mean caching is broken.
```bash
docker rm -f t-react
```

**Cleanup check:**
```bash
docker ps -a --format '{{.Names}}\t{{.Status}}' | grep -E 't-flask|t-express|t-go|t-react|t-django'
```
**Expect**: empty output. If anything's still listed, `docker rm -f`
it before moving on.

---

## Phase 4 — Verify non-root execution

```bash
docker run -d --name t-check express-api
```
```bash
docker exec t-check whoami
```
**Expect**: a non-root username (e.g. `nodeuser`), **not** `root`.
```bash
docker rm -f t-check
```

---

## Phase 5 — Bring up the full stack via Compose

Before running: if you have other Docker projects on this machine,
check for port collisions on **3000, 5000, 5432, 6379, 8000, 8080**:
```bash
docker ps --format '{{.Names}}: {{.Ports}}' | grep -E ':(3000|5000|5432|6379|8000|8080)->'
```
If anything else already owns one of these ports, either stop it or
remap the conflicting service's host port in `compose/docker-compose.yml`.

```bash
cd compose
```
```bash
export DJANGO_SECRET_KEY=$(openssl rand -hex 32)
```
```bash
docker compose up --build -d
```
```bash
docker compose ps
```
**Expect**: all 8 services (`postgres`, `redis`, `flask-api`,
`express-api`, `django-backend`, `react-frontend`, `go-server`,
`pgadmin`) `Up`, and every one except `pgadmin` (which has no
healthcheck defined) showing `(healthy)`. Postgres and Redis should
report healthy *before* django-backend/express-api start — that's
`depends_on: condition: service_healthy` actually gating startup
order, not a coincidence.

If `express-api` or `django-backend` show `Restarting` instead, give
it 15–20 more seconds — first boot includes a real DB-migration/connect
step — then re-check.

---

## Phase 6 — Validate every service end to end

```bash
curl -s http://localhost:5000/healthz && echo
```
```bash
curl -s http://localhost:3000/healthz && echo
```
```bash
curl -s http://localhost:8000/healthz && echo
```
```bash
curl -s http://localhost:8090/healthz && echo
```
```bash
curl -s http://localhost:8080/healthz && echo
```
**Expect**: five clean `{"status":"ok"}` (or `{"status": "ok"}`)
responses.

```bash
docker compose exec postgres pg_isready -U appuser
```
**Expect**: `accepting connections`
```bash
docker compose exec redis redis-cli ping
```
**Expect**: `PONG`

**A note on odd HTML responses**: if a `curl` to one of these ports
returns an HTML login page or a redirect to an unrelated app instead
of JSON, before assuming a real bug — check `docker ps` for something
*else* on your machine already bound to that host port (a corporate
VPN/proxy agent intercepting a failed bind can also produce
misleading HTML). Confirm the container's own healthcheck status
(`docker compose ps`) and test from *inside* the container
(`docker compose exec <service> wget -qO- http://127.0.0.1:<port>/healthz`)
before concluding the app itself is broken.

---

## Phase 7 — Network isolation

Tear down the base stack first (network-isolation runs as its own
project):
```bash
docker compose down
```
```bash
docker compose -p netiso -f docker-compose.network-isolation.yml up --build -d
```
```bash
sleep 10 && docker compose -p netiso ps
```

**Test 1 — frontend must NOT reach postgres:**
```bash
docker compose -p netiso exec react-frontend wget -qO- --timeout=2 postgres:5432 2>&1 && echo "FAIL: reached postgres" || echo "PASS: unreachable, as intended"
```
**Expect**: `PASS`

**Test 2 — express-api SHOULD reach postgres** (it's on both networks):
```bash
docker compose -p netiso exec express-api node -e "require('net').createConnection({host:'postgres',port:5432}).on('connect',()=>{console.log('PASS: express reached postgres');process.exit(0)}).on('error',(e)=>{console.log('FAIL:',e.message);process.exit(1)})"
```
**Expect**: `PASS: express reached postgres`

```bash
docker compose -p netiso down
```

---

## Phase 8 — Hot-reload dev stack

```bash
docker compose -f docker-compose.yml -f docker-compose.dev.yml up --build -d
```
```bash
sleep 20 && docker compose ps
```
**Expect**: all healthy, plus `react-frontend` now exposing port 5173
(Vite dev server) alongside 8080.

`⚠` **Known issue (already fixed in this copy)**: an earlier version of
`docker-compose.dev.yml` pointed `react-frontend` at the Dockerfile's
default final stage (the Nginx production image, which has no `npm`
binary at all) and pointed `express-api` at the production `runtime`
stage (which deliberately excludes `nodemon`, a dev dependency). Both
crash-looped as a result. The fix was adding a proper `dev` build
stage to `apps/express-api/Dockerfile` with dev dependencies
pre-installed, and pointing `react-frontend`'s dev override at the
existing `builder` stage (which already has `npm`/Vite). If you ever
add a new service to the dev compose file, make sure its `build:
target:` actually points at a stage that has what the dev `command:`
needs installed.

```bash
curl -s http://localhost:3000/healthz && echo
```
**Expect**: `{"status":"ok"}`
```bash
curl -sI http://localhost:5173 | head -5
```
**Expect**: `HTTP/1.1 200 OK`, `Content-Type: text/html` — this is
Vite's own dev server, not the Nginx build.

**Prove hot reload actually reloads:**
```bash
echo "// reload test" >> ../apps/express-api/server.js
```
```bash
sleep 2 && docker compose logs express-api --tail 5
```
**Expect**: nodemon logging a restart in response to the file change.

Revert the test edit:
```bash
sed -i '/reload test/d' ../apps/express-api/server.js
```

```bash
docker compose -f docker-compose.yml -f docker-compose.dev.yml down
```

---

## Phase 9 — Staging overlay (dry run — no containers started)

```bash
cp .env.staging.example .env.staging
```
```bash
docker compose -f docker-compose.yml -f docker-compose.staging.yml --env-file .env.staging config
```
**Expect**: the rendered, merged YAML. Check `django-backend`'s
`environment` block specifically for `DJANGO_ALLOWED_HOSTS:
staging.example.com` and `DJANGO_DEBUG: "false"` — confirms the
staging file is genuinely overriding the base, not silently no-opping.

`config` only renders YAML; it never starts anything, so there's
nothing to tear down here.

---

## Phase 10 — ELK stack (Elasticsearch, Logstash, Kibana)

```bash
docker compose -f docker-compose.yml -f docker-compose.elk.yml up --build -d
```
This pulls ~4GB of Elastic images on first run — expect several
minutes if they're not already cached.
```bash
sleep 40
```
(Elasticsearch genuinely needs this long to report healthy — don't
shortcut it.)
```bash
docker compose ps
```
**Expect**: all services `Up`/`healthy`, including `logstash` and
`kibana`.

`⚠` **Known issue (already fixed in this copy)**: an earlier version of
`docker-compose.elk.yml` mounted `logstash.conf` via a relative path
(`./elk/logstash.conf`) that resolved against the compose file's own
directory (`compose/`) instead of the project root, where `elk/`
actually lives. Since the source path didn't exist, Docker silently
created an empty directory there instead of failing immediately, then
crashed trying to mount a directory where Logstash expected a file.
If you ever see `mount ... not a directory` errors on a bind mount,
check whether the relative path in the compose file is actually
correct **relative to that specific compose file's location**, not
the project root.

```bash
curl -s http://localhost:9200/_cluster/health | python3 -m json.tool
```
**Expect**: `"status": "green"` or `"yellow"` (yellow is normal for a
single-node cluster). `red` would indicate a real problem.
```bash
docker compose -f docker-compose.yml -f docker-compose.elk.yml logs logstash --tail 20
```
**Expect**: pipeline startup messages, no errors, ending with
`Pipelines running`.
```bash
curl -sI http://localhost:5601 | head -5
```
**Expect**: `HTTP/1.1 302 Found`, `location: /spaces/enter` — Kibana's
normal first-load redirect.

```bash
docker compose -f docker-compose.yml -f docker-compose.elk.yml down -v
```

---

## Phase 11 — Security scanning (Trivy)

Install Trivy if you don't have it:
```bash
sudo apt-get install -y wget apt-transport-https gnupg lsb-release
```
```bash
wget -qO - https://aquasecurity.github.io/trivy-repo/deb/public.key | sudo apt-key add -
```
```bash
echo "deb https://aquasecurity.github.io/trivy-repo/deb $(lsb_release -sc) main" | sudo tee /etc/apt/sources.list.d/trivy.list
```
```bash
sudo apt-get update && sudo apt-get install -y trivy
```

Bring the base stack back up so images exist to scan (or reuse the
`compose-*` images from Phase 5 if they're still present):
```bash
docker compose up --build -d
```

Scan each app image:
```bash
for img in compose-flask-api compose-express-api compose-django-backend compose-react-frontend compose-go-server; do
  echo "=== $img ==="
  trivy image --severity CRITICAL,HIGH --exit-code 0 "$img"
done
```

**How to read the results** — most findings will be upstream
OS-package CVEs (Debian/Alpine base images) with `Status: affected` or
`fix_deferred` and a blank `Fixed Version` column. That means the OS
vendor itself hasn't shipped a patch yet — there is nothing you can do
about those from this project's Dockerfiles. Only act on findings
where:
1. The `Fixed Version` column has an actual value, **and**
2. The library is something this project actually controls (an
   application dependency in `requirements.txt`/`package.json`, or a
   pinned base-image tag you can bump).

`⚠` **Known findings from a real scan of this project (already fixed
in this copy)**:
- `go-server`'s pinned `golang:1.22-alpine` shipped a Go stdlib with a
  CRITICAL TLS certificate-validation bug (CVE-2025-68121). Fixed by
  bumping to `golang:1.24-alpine` (`apps/go-server/Dockerfile`) and
  `alpine:3.20` → `3.21` (Trivy flagged 3.20 as EOL).
- `django-backend`'s pinned `Django==5.0.7` carried two CRITICAL SQL
  injection CVEs (CVE-2024-42005, CVE-2025-64459) — the second was
  never backported to the now-EOL 5.0.x branch. Fixed by bumping to
  `Django==5.2.8` in `apps/django-backend/requirements.txt` (verified
  the app still boots and configures correctly at the new version
  before shipping the change).
- `express-api`'s image findings mostly traced back to the **globally
  bundled npm CLI** inside the `node:20-slim` base image (packages
  like `tar`, `minimatch`, `glob`), not this project's actual
  dependencies (`express`, `pg`). Since the production container never
  runs `npm` — it execs `node server.js` directly — the fix was
  stripping npm from the `runtime` build stage entirely
  (`apps/express-api/Dockerfile`).

If you're scanning after pulling newer upstream base images, expect
the specific CVE numbers to differ from what's listed above — this is
normal; re-run the loop above periodically, which is exactly what
`.github/workflows/security-scan.yml` automates on every push.

Tear down:
```bash
docker compose down -v
```

---

## Phase 12 — Full teardown

```bash
docker compose down -v
```
```bash
docker compose -f docker-compose.yml -f docker-compose.elk.yml down -v
```
```bash
docker network ls | grep compose
```
**Expect**: empty. If a network shows as still in use, find what's
attached and remove it:
```bash
docker ps -a --filter network=compose_backend-net
```
```bash
docker rm -f $(docker ps -aq --filter network=compose_backend-net) 2>/dev/null
```

Remove the app images:
```bash
docker images | grep -E "compose-"
```
```bash
docker rmi compose-django-backend compose-express-api compose-flask-api compose-go-server compose-react-frontend
```

Optionally remove the ELK images too (they're large — several GB
total; skip this if you'll run Phase 10 again soon and want them
cached):
```bash
docker rmi docker.elastic.co/elasticsearch/elasticsearch:8.14.3 docker.elastic.co/logstash/logstash:8.14.3 docker.elastic.co/kibana/kibana:8.14.3
```

**If this machine runs other Docker projects too** (common on a shared
dev box), do **not** run a blanket `docker system prune` here — it
will also remove dangling images/cache belonging to those other
projects. Scope cleanup to what's actually safe:
```bash
docker images --filter "dangling=true"
```
Review the list, then:
```bash
docker image prune -f
```
Leave `docker volume prune` and `docker builder prune` alone unless
you specifically know what's in them across every project on the
machine — those commands aren't scoped per-project the way image
removal by name is.

```bash
docker system df
```
Confirm docker-demo's own footprint (containers: 0, its named images:
gone) without assuming the whole "reclaimable" number in this output
belongs to this project.

---

## Quick-reference: full phase list

| Phase | What it proves |
|---|---|
| 0 | Docker/Compose are installed and working |
| 1 | Code extracted correctly, no permission surprises |
| 2 | Every custom image builds cleanly, reasonable size |
| 3 | Every service runs and responds correctly in isolation |
| 4 | Non-root execution is real, not just declared |
| 5 | Full stack orchestrates correctly, healthchecks gate startup order |
| 6 | Every service is reachable and functioning together |
| 7 | Network isolation actually isolates at the network layer |
| 8 | Hot reload genuinely reloads on file change, in both stacks |
| 9 | Staging config genuinely overrides base config |
| 10 | Centralized logging stack is fully operational |
| 11 | Images are scanned, real fixable CVEs are identified and fixed |
| 12 | Everything tears down cleanly, no orphaned resources |

If all 12 phases pass, the project is validated end to end — not just
"it builds," but "it builds, runs, isolates, reloads, scans, and
cleans up correctly, with evidence at every step."
