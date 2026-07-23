# Item 12 — Container runtime security hardening checklist (Kubernetes production)

## Pod / container security context
- [ ] `runAsNonRoot: true` and a fixed, non-zero `runAsUser`
- [ ] `readOnlyRootFilesystem: true`; mount writable `emptyDir` only where truly needed (e.g. `/tmp`)
- [ ] `allowPrivilegeEscalation: false`
- [ ] Drop all Linux capabilities, add back only what's required: `capabilities: {drop: ["ALL"]}`
- [ ] No `privileged: true` containers, ever
- [ ] `seccompProfile: {type: RuntimeDefault}` (or a tighter custom profile)

## Image supply chain
- [ ] Pin base images by digest, not just tag (`image@sha256:...`)
- [ ] Scan images in CI (Trivy/Grype) and block on CRITICAL/HIGH
- [ ] Sign images (cosign) and verify signatures at admission (Kyverno/Sigstore policy)
- [ ] SBOM generated and stored per image build

## Resource & availability limits
- [ ] `resources.requests` and `resources.limits` set on every container
- [ ] `PodDisruptionBudget` for anything with >1 replica
- [ ] Liveness/readiness/startup probes distinct and correctly tuned (avoid probe-induced restart loops)

## Network
- [ ] Default-deny `NetworkPolicy` per namespace, explicit allow rules only
- [ ] mTLS between services (service mesh, or manual cert rotation)
- [ ] No unnecessary `hostNetwork`/`hostPID`/`hostIPC`

## Secrets
- [ ] Secrets from a vault/external-secrets operator, not raw `Secret` manifests in git
- [ ] `automountServiceAccountToken: false` unless the pod actually calls the API server
- [ ] RBAC scoped per-workload ServiceAccount, least privilege

## Admission & runtime policy
- [ ] Pod Security Admission set to `restricted` (or OPA/Kyverno equivalent)
- [ ] Runtime anomaly detection (Falco or similar) on the node/cluster
- [ ] Audit logging enabled on the API server
