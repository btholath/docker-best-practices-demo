# ---------- Stage 1: dependencies ----------
FROM node:20-slim AS deps
WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm install --omit=dev --no-audit --no-fund

# ---------- Stage: dev (used only by docker-compose.dev.yml) ----------
# Installs devDependencies (nodemon) at BUILD time so `docker-compose.dev.yml`
# never needs to fetch anything from the npm registry at container start -
# that's what was failing before (EACCES trying to write a cache dir for
# an on-the-fly `npx nodemon` fetch against the production `runtime` stage,
# which deliberately excludes devDependencies).
FROM node:20-slim AS dev
WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm install --no-audit --no-fund
COPY server.js entrypoint.sh ./
RUN chmod +x entrypoint.sh
ENV NODE_ENV=development PORT=3000
EXPOSE 3000
ENTRYPOINT ["sh", "entrypoint.sh"]
CMD ["npx", "nodemon", "server.js"]

# ---------- Stage 2: runtime ----------
FROM node:20-slim AS runtime
RUN groupadd -r nodeuser && useradd -r -g nodeuser nodeuser
WORKDIR /app
# Remove the globally-bundled npm CLI - this container only ever execs
# `node server.js` directly, never `npm`. Most of this image's Trivy
# findings (tar, minimatch, glob, cross-spawn, sigstore, brace-expansion)
# traced back to npm's own vendored dependencies under
# /usr/local/lib/node_modules/npm, not our actual app deps (express, pg).
# Removing it shrinks both the image and its real attack surface.
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx
COPY --from=deps /app/node_modules ./node_modules
COPY server.js entrypoint.sh ./
# chmod at build time (works for the baked-in image). Note: the dev
# override (docker-compose.override.yml) bind-mounts the host copy of
# this directory over /app at runtime - if that host copy lost its
# execute bit (e.g. via zip extraction on some platforms), this
# build-time chmod alone won't help, since the mount shadows it. If you
# hit "permission denied" on entrypoint.sh under the dev override, run
# `chmod +x apps/express-api/entrypoint.sh` on the host and re-up.
RUN chmod +x entrypoint.sh && chown -R nodeuser:nodeuser /app
ENV NODE_ENV=production PORT=3000
USER nodeuser
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD node -e "require('http').get('http://localhost:3000/healthz', r => process.exit(r.statusCode===200?0:1)).on('error', () => process.exit(1))"
# NOTE: invoked as `sh entrypoint.sh`, not `./entrypoint.sh`, so this
# does not depend on the file's executable bit at all. That bit was
# observed to get stripped by some zip download/extraction paths even
# when correctly set in the source archive - invoking through the
# shell explicitly sidesteps the problem entirely, on any platform.
ENTRYPOINT ["sh", "entrypoint.sh"]
CMD ["node", "server.js"]
