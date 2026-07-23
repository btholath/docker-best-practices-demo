# Running & testing this on Windows via WSL2

This sandbox can't reach a Docker daemon, Docker Hub, Maven Central, or
NuGet, so nothing here has been built into an actual image yet. This is
the walkthrough for doing that on your machine.

## 1. Prerequisites

- Windows 10/11 with WSL2 enabled
- Docker Desktop for Windows, with **"Use the WSL 2 based engine"** and
  your WSL distro enabled under Settings → Resources → WSL Integration
- Inside your WSL distro (Ubuntu recommended): `docker --version` and
  `docker compose version` should both work without `sudo`

If `docker` isn't found inside WSL even with Docker Desktop running,
open Docker Desktop → Settings → Resources → WSL Integration → enable
your distro → Apply & Restart.

## 2. Get the code into WSL

Unzip this project **inside the Linux filesystem** (e.g. `~/docker-demo`),
not under `/mnt/c/...`. Docker Desktop's WSL2 engine performs much better
against the native Linux filesystem, and you avoid Windows/Linux
line-ending and permission surprises.

```bash
cd ~
unzip docker-demo.zip -d docker-demo
cd docker-demo
```

## 3. Build every real app image and sanity-check it standalone

```bash
docker build -t flask-api      apps/flask-api
docker build -t express-api    apps/express-api
docker build -t django-backend apps/django-backend
docker build -t react-frontend apps/react-frontend
docker build -t go-server      apps/go-server

# quick standalone smoke test for one of them
docker run --rm -p 5000:5000 flask-api &
sleep 2 && curl http://localhost:5000/healthz
kill %1
```

Each image should build without errors. `docker images` should show all
five with reasonable sizes (the slim/alpine multi-stage bases keep these
well under what a naive single-stage build would produce — compare by
temporarily building `FROM python:3.12` instead of `-slim` in
`apps/flask-api/Dockerfile` if you want to see the difference for yourself).

## 4. Bring up the full stack

```bash
cd compose
export DJANGO_SECRET_KEY=$(openssl rand -hex 32)
docker compose up --build
```

This merges `docker-compose.yml` + `docker-compose.override.yml`
automatically (Compose's built-in convention — no flags needed). Watch
the logs: Postgres and Redis should report healthy before
`django-backend` and `express-api` start (that's the `depends_on:
condition: service_healthy` gate, plus `entrypoint.sh`'s explicit
wait-for-Postgres loop on the Express side — item 15).

Verify each service:

```bash
curl http://localhost:5000/healthz   # flask-api
curl http://localhost:3000/healthz   # express-api
curl http://localhost:8000/healthz   # django-backend
curl http://localhost:8090/healthz   # go-server
curl http://localhost:8080/healthz   # react-frontend (nginx)
```

Bring it down: `docker compose down -v` (the `-v` also drops the
Postgres volume — omit it if you want data to persist between runs).

## 5. Try the other compose variants

```bash
# Explicit hot-reload dev stack (item 8)
docker compose -f docker-compose.yml -f docker-compose.dev.yml up --build

# Staging (item 13) - copy the example env file first
cp .env.staging.example .env.staging   # then edit real values
docker compose -f docker-compose.yml -f docker-compose.staging.yml --env-file .env.staging up -d

# Network isolation demo (item 17) - run standalone, separate project name
docker compose -p netiso -f docker-compose.network-isolation.yml up --build
# From inside react-frontend's container, confirm it CANNOT reach postgres:
docker compose -p netiso exec react-frontend wget -qO- --timeout=2 postgres:5432 || echo "confirmed unreachable, as intended"

# ELK stack (item 18) - heavier; give Elasticsearch a minute to become healthy
docker compose -f docker-compose.yml -f docker-compose.elk.yml up --build
# then open http://localhost:5601 for Kibana
```

## 6. Security scanning locally (item 9, without needing GitHub Actions)

Install Trivy inside WSL, then scan any built image:

```bash
sudo apt-get install -y wget apt-transport-https gnupg lsb-release
wget -qO - https://aquasecurity.github.io/trivy-repo/deb/public.key | sudo apt-key add -
echo "deb https://aquasecurity.github.io/trivy-repo/deb $(lsb_release -sc) main" | sudo tee /etc/apt/sources.list.d/trivy.list
sudo apt-get update && sudo apt-get install -y trivy

trivy image --severity CRITICAL,HIGH flask-api
trivy image --severity CRITICAL,HIGH express-api
```

The `.github/workflows/security-scan.yml` workflow runs the same check
automatically on every push/PR once this repo is pushed to GitHub — no
extra setup needed there beyond having the repo on GitHub.

## 7. Common WSL-specific gotchas

- **Slow builds / high CPU on file changes**: if the repo ended up under
  `/mnt/c/...` instead of the native WSL filesystem, move it — this is
  the #1 cause of sluggish `docker compose up` and bind-mount performance
  on Windows.
- **`entrypoint.sh` "no such file or directory" despite existing**: usually
  CRLF line endings from a Windows editor. Fix with `dos2unix
  apps/express-api/entrypoint.sh` or `git config --global core.autocrlf
  input` before checking files back out.
- **Port already in use**: WSL and Windows share the loopback network by
  default; check `netstat -ano | findstr :5000` on the Windows side if a
  port seems stuck.
- **Docker Desktop resource limits**: the ELK stack (item 18) in
  particular wants real memory — bump WSL's memory limit in `.wslconfig`
  (`%UserProfile%\.wslconfig`) if Elasticsearch keeps restarting.

## 8. Building the reference-only stacks (items 5, 11, 16)

These need registries unreachable from the sandbox that built this repo,
but should build fine from a normal machine with internet access:

```bash
# Spring Boot - needs a real Maven project (mvnw, pom.xml, src/) alongside the Dockerfile
docker build -t spring-boot-reference apps/spring-boot-reference

# .NET - needs a real .csproj + source alongside the Dockerfile
docker build -t dotnet-reference apps/dotnet-reference

# TF Serving - needs a real ./saved_model directory alongside the Dockerfile
docker build -t tf-serving-reference apps/tf-serving-reference
```
