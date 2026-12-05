#!/usr/bin/env bash
# One-command deploy: installs ArgoCD (if missing) and registers the
# WanderLust app. From then on ArgoCD keeps the cluster in sync with gitops/.
#
#   ./deploy.sh          # use the current kubectl context
#   ./deploy.sh --kind   # create a local kind cluster first (ports 31000/31100 on localhost)
#   ./deploy.sh --destroy
set -euo pipefail

ARGOCD_VERSION="${ARGOCD_VERSION:-stable}"
CLUSTER_NAME="wanderlust"
cd "$(dirname "$0")"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

if [[ "${1:-}" == "--destroy" ]]; then
  log "Removing the WanderLust app (ArgoCD prunes its resources)"
  kubectl delete -f argocd/application.yaml -f argocd/traefik.yaml --ignore-not-found --wait=true
  kubectl delete namespace wanderlust --ignore-not-found
  exit 0
fi

if [[ "${1:-}" == "--kind" ]]; then
  if ! kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"; then
    log "Creating kind cluster '$CLUSTER_NAME'"
    kind create cluster --name "$CLUSTER_NAME" --config - <<KIND
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    extraPortMappings:
      - {containerPort: 30080, hostPort: 80}     # ingress → http://wanderlust.localhost
      - {containerPort: 31000, hostPort: 31000}  # frontend (direct)
      - {containerPort: 31100, hostPort: 31100}  # backend (direct)
KIND
  fi
  kubectl config use-context "kind-$CLUSTER_NAME"
fi

kubectl cluster-info >/dev/null || { echo "No reachable cluster. Run with --kind or set your kubectl context."; exit 1; }

log "Installing ArgoCD ($ARGOCD_VERSION)"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml" >/dev/null
kubectl -n argocd rollout status deploy/argocd-server --timeout=300s
kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=300s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

log "Registering the ingress controller (Traefik) and the WanderLust application"
kubectl apply -f argocd/traefik.yaml
kubectl apply -f argocd/application.yaml

log "Waiting for ArgoCD to sync (first image pulls can take a few minutes)"
for _ in $(seq 1 60); do
  status=$(kubectl -n argocd get application wanderlust -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)
  echo "  sync/health: ${status:-pending}"
  [[ "$status" == "Synced/Healthy" ]] && break
  sleep 10
done

pass=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || echo "<already rotated>")
cat <<DONE

Done.
  App:      http://<node-ip>:30080              (through the ingress)
            on --kind: http://wanderlust.localhost
            backend check: <app-url>/api/posts
  ArgoCD:   kubectl -n argocd port-forward svc/argocd-server 8080:443
            then https://localhost:8080   user: admin   password: $pass

Change anything under gitops/ and push to main: ArgoCD applies it.
DONE
