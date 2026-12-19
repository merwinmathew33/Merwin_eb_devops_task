# Enterprise Bot — DevOps / Platform Engineer Take-Home

## Repository layout

```
.
├── setup.sh                  # Part 3 — idempotent end-to-end cluster + app setup
├── README.md                 # Part 6 — setup, verification, and engineering notes
├── ANSWERS.md                # Part 5 — Ingress-to-Gateway API migration plan
├── service/                  # Part 1 — Python HTTP service, Dockerfile, .dockerignore, 
│   ├── app.py
│   ├── Dockerfile
│   └── .dockerignore
├── chart/                    # Part 2 — Helm chart ("demo")
│   ├── Chart.yaml
│   ├── values.yaml
│   └── templates/
├── lab/                      # Part 4 — pending handout files (see lab/README_PENDING.md)

```

## Prerequisites

- Docker
- `kind`
- `kubectl`
- `helm` 
- `bash` (on Windows, run `./setup.sh` inside WSL2 or Git Bash)



---

## How to run and verify

### 1. Run end-to-end setup

```bash
chmod +x setup.sh
./setup.sh
```

`setup.sh` is idempotent — running it a second time reuses the existing `demo` kind cluster, skips re-applying `ingress-nginx` if already installed, rebuilds and reloads the local image, and runs `helm upgrade --install`:

```bash
./setup.sh
echo "exit code: $?"
```

### 2. Verify cluster resources

```bash
kubectl config current-context
kubectl get nodes -o wide
kubectl get pods,svc,ingress,configmap -n demo
kubectl get pods -n ingress-nginx
```

### 3. Verify the HTTP endpoints via Ingress

```bash
curl --resolve demo.local:80:127.0.0.1 http://demo.local/
# Expected: {"app": "demo-app", "version": "1.0.0", "pod": "demo-..."}

curl --resolve demo.local:80:127.0.0.1 -i http://demo.local/healthz
# Expected: HTTP/1.1 200 OK and {"status": "ok"}
```

(Alternatively, add `127.0.0.1 demo.local` to `/etc/hosts` and run `curl http://demo.local/`.)

### 4. Verify ConfigMap updates flow to `GET /`

```bash
kubectl patch configmap demo-config -n demo \
  --type merge \
  -p '{"data":{"APP_NAME":"patched-app","VERSION":"2.0.0"}}'

# Environment variables injected via valueFrom.configMapKeyRef are read at
# container startup, so restart the Deployment to pick up a direct kubectl patch:
kubectl rollout restart deployment/demo -n demo
kubectl rollout status deployment/demo -n demo

curl --resolve demo.local:80:127.0.0.1 http://demo.local/
# Expected: {"app": "patched-app", "version": "2.0.0", "pod": "demo-..."}
```

On `helm upgrade --set config.appName=...`, pods roll automatically because `chart/templates/deployment.yaml` sets a `checksum/config` annotation computed from `configmap.yaml`.

### 5. Verify Helm chart overrides and linting

```bash
helm lint chart/
helm template demo chart/ \
  --set replicaCount=3 \
  --set config.appName=override-app \
  --set config.version=9.9.9 \
  --set ingress.host=override.local
```

### 6. Verify non-root execution and unit tests

```bash
docker run --rm --entrypoint id demo-service:1.0.0
# Expected: uid=10001(appuser) gid=10001(appgroup) groups=10001(appgroup)

kubectl exec -n demo deploy/demo -- id

# Optional local unit tests (Python 3.12+)
python3 -m unittest discover -s service -p "test_*.py"
```

---

## Resource requests and limits (and why)

```yaml
resources:
  requests:
    cpu: 50m
    memory: 64Mi
  limits:
    cpu: 200m
    memory: 128Mi
```

- **Why `50m` CPU / `64Mi` memory requests:** The service uses Python 3.12's standard library `ThreadingHTTPServer` with zero external dependencies and no background workers or caches. Idle RSS is typically ~20–30 MiB, so `64Mi` leaves comfortable baseline headroom while keeping two replicas lightweight on a single-node `kind` cluster. `50m` CPU is enough for health checks and light JSON serving without starving other workloads (like `ingress-nginx` and Part 4's lab pods).
- **Why `200m` CPU / `128Mi` memory limits:** `200m` allows short bursts for concurrent requests or container startup without letting a runaway loop monopolize the node. `128Mi` gives ~4x headroom over idle RSS to prevent spurious OOMKills under concurrency spikes while bounding memory impact if a leak occurs.


---

## What I deliberately skipped, and the risk of skipping it

- **TLS / HTTPS on Ingress:** Plain HTTP on `demo.local` avoids local self-signed cert friction, but in any non-local environment traffic would be unencrypted and vulnerable to interception/tampering.
- **Live ConfigMap reload without pod restart:** `APP_NAME` and `VERSION` are wired as environment variables via `valueFrom.configMapKeyRef` to follow the Part 1 contract strictly. A direct `kubectl patch configmap` therefore requires `kubectl rollout restart` (unlike a volume-mounted ConfigMap watched in-process).
- **Production WSGI/ASGI server:** Used Python stdlib `ThreadingHTTPServer` instead of Gunicorn/Uvicorn + FastAPI/Flask to keep dependencies at zero (smaller attack surface, fewer CVEs, faster builds). Risk: `http.server` is explicitly not hardened for internet-facing traffic (limited HTTP/1.1 connection handling, request smuggling defenses, worker lifecycle management, and concurrency tuning).
- **NetworkPolicy, PodDisruptionBudget, and HPA:** Omitted to keep the chart minimal for a single-node `kind` cluster. Risk: unrestricted east-west pod traffic, potential downtime during voluntary node drains, and no automatic scaling under load.
- **Observability (structured JSON logs, Prometheus `/metrics`, OpenTelemetry):** Only basic stdout access logs and `/healthz` exist. Risk: poor debugging signal and no SLO alerting on error rate, latency, or saturation.
- **Separate `/readyz` vs `/livez`:** Both probes point to `/healthz` as requested. Once dependencies (DB/cache) exist, tying liveness to dependency health would cause cascading restart loops.

---

## What I would change to make this production-ready

1. **Application layer:** Replace stdlib `http.server` with FastAPI/Flask behind Gunicorn or Uvicorn, add structured JSON logging, Prometheus `/metrics`, separate `/livez` and `/readyz` probes, and strict timeouts/request size limits.

2. **Traffic & security:** Replace EOL `ingress-nginx` with Gateway API, enforce TLS via `cert-manager`, add `NetworkPolicy` (default-deny ingress/egress), and consider read-only/minimal RBAC and admission policies (Kyverno/OPA).
3. **Resilience & scaling:** Add `PodDisruptionBudget`, `topologySpreadConstraints` / pod anti-affinity across AZs, `HorizontalPodAutoscaler`, and graceful `preStop` sleep hooks so endpoints drain before `SIGTERM` completes.
4. **Delivery:** Deploy through GitOps (Argo CD or Flux) with environment-specific values files, external secrets management (External Secrets Operator / Vault), and automated smoke/canary rollbacks.
5. **Runtime environment:** Replace single-node `kind` with a managed or HA multi-AZ cluster with proper backup, audit logging, and resource quotas.

---


## How I used AI

> **Important before submitting:** Update this section so it accurately reflects *your* own verification, edits, and any Part 4 debugging work you perform.

- **Tool used:** Antigravity (AI coding assistant).
- **Used for:** Scaffolding the Part 1 Python HTTP service, multi-stage `Dockerfile`, `.dockerignore`, and unit tests; the Part 2 Helm chart (`chart/`); the Part 3 idempotent `setup.sh`; the Part 5 draft in `ANSWERS.md`; the Part 6 draft in `README.md`; and troubleshooting local Windows/WSL2 environment setup (curl.exe, Docker TLS pull error, Smart App Control blocking helm.exe, WSL2 Docker socket permissions, and kubeconfig).

