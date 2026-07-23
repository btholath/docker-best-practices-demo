Here's the full sequence — from unzip to teardown — with validation checks after each phase. Run this in WSL2 (or any Linux/macOS with Docker) from the directory where you extract the zip.

## Phase 0 — Prerequisites check

```bash
docker --version
docker compose version
```
Expect: Docker 24+ and Compose v2+. If either fails, fix Docker Desktop → WSL Integration before continuing.

## Phase 1 — Unpack

```bash
cd ~
unzip docker-demo.zip -d docker-demo
cd docker-demo
find . -maxdepth 2 -type d
```
Expect: `apps`, `compose`, `security`, `buildkit`, `optimization`, `elk`, `.github` all listed.

## Phase 2 — Build each real app image standalone

```bash
docker build -t flask-api      apps/flask-api
docker build -t express-api    apps/express-api
docker build -t django-backend apps/django-backend
docker build -t react-frontend apps/react-frontend
docker build -t go-server      apps/go-server

docker images | grep -E "flask-api|express-api|django-backend|react-frontend|go-server"
```
Expect: all five build with `exporting to image` as the last line, no errors. Check the size column — slim/alpine bases should keep these in the tens-of-MB to ~150MB range, not 800MB+.

## Phase 3 — Smoke-test each image in isolation (no Compose yet)

```bash
# Flask
docker run -d --name t-flask -p 5000:5000 flask-api
sleep 2 && curl -s http://localhost:5000/healthz && echo
docker logs t-flask --tail 10
docker rm -f t-flask

# Express
docker run -d --name t-express -p 3000:3000 -e DB_HOST=nonexistent express-api
sleep 3 && docker logs t-express --tail 10   # should show it retrying/waiting on Postgres, then time out — confirms entrypoint.sh (item 15) works
docker rm -f t-express

# Go
docker run -d --name t-go -p 8090:8090 go-server
sleep 2 && curl -s http://localhost:8090/healthz && echo
docker rm -f t-go

# React/Nginx
docker run -d --name t-react -p 8080:8080 react-frontend
sleep 2 && curl -s http://localhost:8080/healthz && echo
curl -sI http://localhost:8080/ | grep -i cache-control
docker rm -f t-react
```
Expect: each `healthz` call returns `{"status":"ok"}`. The Express one deliberately fails to find Postgres — you should see it logging retries, which proves the wait-for-Postgres logic actually runs before the app.

## Phase 4 — Verify container security posture (item 2/5/12 checks)

```bash
docker run -d --name t-check express-api
docker exec t-check whoami        # should NOT print "root"
docker inspect t-check --format '{{.Config.User}}'   # should show non-root uid/user
docker rm -f t-check
```
Expect: a non-root username, confirming the `USER` directive took effect at runtime, not just in the Dockerfile.

## Phase 5 — Bring up the full stack via Compose

```bash
cd compose
export DJANGO_SECRET_KEY=$(openssl rand -hex 32)
docker compose up --build -d
docker compose ps
```
Expect: `postgres` and `redis` show `healthy` before `django-backend`/`express-api` show `running` — this proves `depends_on: condition: service_healthy` (item 3) is actually gating startup order.

```bash
docker compose logs postgres --tail 5
docker compose logs express-api --tail 15   # should show "Postgres is up - starting app"
```

## Phase 6 — Validate every service end to end

```bash
curl -s http://localhost:5000/healthz && echo   # flask
curl -s http://localhost:3000/healthz && echo   # express
curl -s http://localhost:8000/healthz && echo   # django
curl -s http://localhost:8090/healthz && echo   # go
curl -s http://localhost:8080/healthz && echo   # react/nginx

curl -s http://localhost:8000/ | python3 -m json.tool   # confirm Django DB/Redis settings loaded without error
```
Expect: five clean `{"status":"ok"}` responses and a valid JSON body from Django's root route (proves Postgres/Redis config didn't blow up on startup).

```bash
docker compose exec postgres pg_isready -U appuser
docker compose exec redis redis-cli ping
```
Expect: `accepting connections` and `PONG`.

## Phase 7 — Validate network isolation (item 17) as its own experiment

```bash
docker compose down    # tear down phase 5's stack first
docker compose -p netiso -f docker-compose.network-isolation.yml up --build -d
docker compose -p netiso ps

# frontend should NOT be able to reach postgres:
docker compose -p netiso exec react-frontend wget -qO- --timeout=2 postgres:5432 \
  && echo "FAIL: frontend reached postgres" \
  || echo "PASS: frontend cannot reach postgres, as intended"

# express-api SHOULD be able to reach it, since it's on both networks:
docker compose -p netiso exec express-api node -e \
  "require('net').createConnection({host:'postgres',port:5432}).on('connect',()=>{console.log('PASS: express reached postgres');process.exit(0)}).on('error',()=>{console.log('FAIL');process.exit(1)})"

docker compose -p netiso down
```

## Phase 8 — Validate hot reload (item 8)

```bash
docker compose -f docker-compose.yml -f docker-compose.dev.yml up --build -d
# edit a file live and confirm the running container picks it up:
echo "// touch $(date)" >> ../apps/express-api/server.js
sleep 2
docker compose -f docker-compose.yml -f docker-compose.dev.yml logs express-api --tail 5
# expect nodemon to log a restart
docker compose -f docker-compose.yml -f docker-compose.dev.yml down
```

## Phase 9 — Validate staging overlay (item 13)

```bash
cp .env.staging.example .env.staging
# edit .env.staging with real values first in practice
docker compose -f docker-compose.yml -f docker-compose.staging.yml --env-file .env.staging config
```
This last command doesn't start anything — `docker compose config` renders the fully merged YAML so you can eyeball that staging env vars actually override the base file correctly before running it for real.

## Phase 10 — Validate ELK stack (item 18)

```bash
docker compose -f docker-compose.yml -f docker-compose.elk.yml up --build -d
sleep 30   # elasticsearch needs real time to become healthy
curl -s http://localhost:9200/_cluster/health | python3 -m json.tool
# open http://localhost:5601 in a browser for Kibana
docker compose -f docker-compose.yml -f docker-compose.elk.yml down
```

## Phase 11 — Security scan every image (item 9)

```bash
# install trivy once (see SETUP-WSL.md §6 for the apt commands), then:
for img in flask-api express-api django-backend react-frontend go-server; do
  echo "=== $img ==="
  trivy image --severity CRITICAL,HIGH --exit-code 0 "$img"
done
```
Note `--exit-code 0` here just so the loop doesn't stop on the first finding — flip it to `1` (matching the CI workflow) once you're checking pass/fail rather than surveying results.

## Phase 12 — Full teardown

```bash
cd compose
docker compose down -v          # -v also drops the postgres volume
docker rmi flask-api express-api django-backend react-frontend go-server
docker system df                # confirm reclaimed space
```

If every phase above passes, you've validated: builds, image size/non-root hardening, standalone runtime behavior, the wait-for-Postgres entrypoint, Compose health-check gating, all five services live end to end, network isolation actually isolating, hot reload actually reloading, staging var overrides, ELK coming up, and Trivy scanning — i.e. all 20 items exercised, not just built.


All 8 containers came up `healthy` on the first try, from a completely fresh unzip, with no manual `chmod` intervention. That confirms the `sh entrypoint.sh` fix is genuinely durable — the execute-bit stripping issue can no longer break the build no matter what your zip/download pipeline does to file permissions.

**Full validation now complete, end to end, from a clean extraction:**

| Service | Status |
|---|---|
| django-backend | healthy |
| express-api | healthy |
| flask-api | healthy |
| go-server | healthy |
| pgadmin | up |
| postgres | healthy |
| react-frontend | healthy |
| redis | healthy |

Three real bugs found through actual hands-on execution (not just static review), root-caused with hard evidence, and now permanently fixed in the project:

1. Execute-bit dependency on `entrypoint.sh` → eliminated by invoking via `sh entrypoint.sh`
2. `react-frontend` `HEALTHCHECK` IPv6/`localhost` resolution → switched to `127.0.0.1`
3. `entrypoint.sh` variable collision clobbering the app's `PORT` → renamed to `PG_PORT`

This is a solid place to close out Phase 5. From here, the remaining phases in the original validation guide are still open if you want to keep going:

- **Phase 6** — you've already curl'd all 5 `/healthz` endpoints successfully in earlier steps, so this is effectively done too
- **Phase 7** — network isolation demo (`docker-compose.network-isolation.yml`)
- **Phase 8** — hot reload validation (`docker-compose.dev.yml`) — worth doing now specifically, since that file had the same entrypoint bug and hasn't been tested since the fix
- **Phase 9** — staging overlay (`docker compose config` dry-run)
- **Phase 10** — ELK stack
- **Phase 11** — Trivy security scan
- **Phase 12** — teardown

Want to continue through those, or are you satisfied stopping here with the core stack validated?