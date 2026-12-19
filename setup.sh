#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CLUSTER_NAME="${CLUSTER_NAME:-demo}"
NAMESPACE="${NAMESPACE:-demo}"
RELEASE_NAME="${RELEASE_NAME:-demo}"
IMAGE_REPO="${IMAGE_REPO:-demo-service}"
IMAGE_TAG="${IMAGE_TAG:-1.0.0}"
IMAGE="${IMAGE_REPO}:${IMAGE_TAG}"
INGRESS_NGINX_VERSION="${INGRESS_NGINX_VERSION:-controller-v1.12.1}"
INGRESS_NGINX_MANIFEST="https://raw.githubusercontent.com/kubernetes/ingress-nginx/${INGRESS_NGINX_VERSION}/deploy/static/provider/kind/deploy.yaml"

log() {
  printf '\n==> %s\n' "$*"
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    printf 'ERROR: required command "%s" is not installed or not in PATH.\n' "$1" >&2
    exit 1
  fi
}

log "Checking required tools"
for cmd in docker kind kubectl helm; do
  require_cmd "$cmd"
done

log "Ensuring kind cluster '${CLUSTER_NAME}' exists"
if kind get clusters | grep -qx "${CLUSTER_NAME}"; then
  echo "kind cluster '${CLUSTER_NAME}' already exists — reusing it."
else
  kind create cluster --name "${CLUSTER_NAME}" --config - <<'EOF'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:
      - containerPort: 80
        hostPort: 80
        protocol: TCP
      - containerPort: 443
        hostPort: 443
        protocol: TCP
EOF
fi

kubectl config use-context "kind-${CLUSTER_NAME}" >/dev/null
kubectl wait --for=condition=Ready node --all --timeout=120s

log "Ensuring ingress-nginx controller is installed"
if kubectl get deployment -n ingress-nginx ingress-nginx-controller >/dev/null 2>&1; then
  echo "ingress-nginx controller is already installed — skipping manifest apply."
else
  kubectl apply -f "${INGRESS_NGINX_MANIFEST}"
fi

kubectl wait --namespace ingress-nginx \
  --for=condition=available deployment/ingress-nginx-controller \
  --timeout=180s

kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=180s

log "Waiting for ingress-nginx admission webhook endpoint"
webhook_ready=false
for _ in $(seq 1 30); do
  endpoints="$(kubectl get endpoints -n ingress-nginx ingress-nginx-controller-admission -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true)"
  if [[ -n "${endpoints}" ]]; then
    webhook_ready=true
    break
  fi
  sleep 2
done
if [[ "${webhook_ready}" != "true" ]]; then
  echo "ERROR: ingress-nginx admission webhook endpoint did not become ready in time." >&2
  exit 1
fi

log "Building container image '${IMAGE}'"
docker build -t "${IMAGE}" "${SCRIPT_DIR}/service"

log "Loading image '${IMAGE}' into kind cluster '${CLUSTER_NAME}'"
kind load docker-image "${IMAGE}" --name "${CLUSTER_NAME}"

log "Deploying Helm release '${RELEASE_NAME}' into namespace '${NAMESPACE}'"
helm upgrade --install "${RELEASE_NAME}" "${SCRIPT_DIR}/chart" \
  --namespace "${NAMESPACE}" \
  --create-namespace \
  --set "image.repository=${IMAGE_REPO}" \
  --set "image.tag=${IMAGE_TAG}" \
  --wait \
  --timeout 180s

log "Setup complete"
cat <<EOF
Verify with:
  kubectl get pods,svc,ingress,configmap -n ${NAMESPACE}
  curl --resolve demo.local:80:127.0.0.1 http://demo.local/
  curl --resolve demo.local:80:127.0.0.1 -i http://demo.local/healthz
EOF
