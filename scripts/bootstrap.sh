#!/usr/bin/env bash
# Run ON the backend VM (Terraform user_data does this automatically if git_repo_url is set).
# 1) installs Argo CD with Helm (UI on NodePort 30080)
# 2) applies the root Application, so Argo CD deploys Prometheus + the web app from Git.
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-/etc/kubernetes/admin.conf}"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

echo ">> Installing Argo CD (Helm)"
helm dependency build "$REPO_ROOT/helm/argocd"
helm upgrade --install argocd "$REPO_ROOT/helm/argocd" \
  --namespace argocd --create-namespace --wait --timeout 10m

echo ">> Applying root application (app-of-apps)"
kubectl apply -f "$REPO_ROOT/gitops/root-app.yaml"

echo ">> Done. Argo CD initial admin password:"
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d; echo
