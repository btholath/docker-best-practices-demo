# Item 14 — BuildKit secrets and cache mounts

Two separate BuildKit features that solve different problems:

- `--mount=type=cache` — persist a directory (e.g. pip/npm cache)
  BETWEEN builds without baking it into any image layer. Speeds up
  rebuilds a lot; has zero effect on final image size or security.
- `--mount=type=secret` — make a secret available DURING a RUN step
  without it ever landing in a layer, image history, or `docker history`.
  Contrast with `ARG`/`ENV`, which persist in image history/layers even
  if later "removed" - a classic and still very common vulnerability.

Build with: `DOCKER_BUILDKIT=1 docker build --secret id=pip_index,src=./pip.conf .`
