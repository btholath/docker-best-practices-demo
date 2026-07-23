# Item 20 — Secrets management strategy: Swarm, Kubernetes, Vault/Sealed Secrets

## Docker Swarm
- Use `docker secret create` + `secrets:` in the stack file. Secrets are
  mounted read-only under `/run/secrets/<name>` inside the container's
  tmpfs — never on disk, never in `docker inspect` env output.
- Never pass secrets via `environment:` in a Swarm stack file — env vars
  are visible via `docker inspect` to anyone with daemon access.

## Kubernetes (baseline)
- Native `Secret` objects are only base64-encoded, not encrypted at
  rest by default — enable etcd encryption at rest as a floor, not a
  solution.
- Mount as files via `volumeMounts`, not `envFrom`, where possible —
  env vars leak more easily (process listings, crash dumps, child
  process inheritance).

## Kubernetes + Vault
- HashiCorp Vault + the Vault Agent Injector sidecar pattern: pod
  requests a short-lived token via its ServiceAccount, Vault issues
  dynamic/leased credentials (e.g. a Postgres user that auto-expires),
  injected as files into the pod at startup. Removes long-lived static
  credentials entirely for anything Vault can broker dynamically.

## Kubernetes + Sealed Secrets
- For GitOps workflows where the Secret manifest itself needs to live
  in git: `kubeseal` encrypts a Secret client-side against the
  cluster's public key. The resulting `SealedSecret` is safe to commit
  — only the in-cluster controller (holding the private key) can
  decrypt it back into a real `Secret` at apply time.

## Cross-cutting rules regardless of platform
- Rotate on a schedule, not "when we remember to"
- Never bake secrets into image layers or build args (see item 14 —
  use BuildKit `--mount=type=secret` instead)
- Principle of least privilege: one secret/credential per workload,
  not one shared credential reused everywhere
