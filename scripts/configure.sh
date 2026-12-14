#!/usr/bin/env bash
# One-time setup: replace the placeholders with your own GitHub / DockerHub names.
# Usage: ./scripts/configure.sh <github-username> <dockerhub-username> [repo-name]
set -euo pipefail

if [ $# -lt 2 ]; then
  echo "Usage: $0 <github-username> <dockerhub-username> [repo-name]" >&2
  exit 1
fi

GH_USER="$1"
DH_USER="$2"
REPO_NAME="${3:-devops-gitops-project}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

FILES=$(grep -rlE "YOUR_GITHUB_USERNAME|YOUR_DOCKERHUB_USERNAME" \
  "$ROOT/gitops" "$ROOT/helm/webapp" "$ROOT/terraform/terraform.tfvars.example" || true)

for f in $FILES; do
  sed -i \
    -e "s|YOUR_GITHUB_USERNAME/devops-gitops-project|$GH_USER/$REPO_NAME|g" \
    -e "s|YOUR_GITHUB_USERNAME|$GH_USER|g" \
    -e "s|YOUR_DOCKERHUB_USERNAME|$DH_USER|g" "$f"
  echo "updated $f"
done

echo
echo "Next: git add -A && git commit -m 'configure' && git push"
