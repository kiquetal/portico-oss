#!/usr/bin/env bash
# validate.sh — static checks for services/. Never touches a cluster.
# Rules: ambient label on namespace, no :latest/untagged image, no Secret
# manifests, numeric ports in 1024-65535, every service listed in kustomization.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/services"
fail=0
err() { echo "FAIL: $*" >&2; fail=1; }

for dir in */; do
  svc="${dir%/}"
  [[ -f "$svc/kustomization.yaml" ]] || { err "$svc: missing kustomization.yaml"; continue; }
  grep -qE "^\s*-\s*$svc\s*$" kustomization.yaml || err "$svc: not listed in services/kustomization.yaml"
  grep -q "istio.io/dataplane-mode: ambient" "$svc/namespace.yaml" 2>/dev/null \
    || err "$svc: namespace.yaml lacks istio.io/dataplane-mode: ambient"
  if grep -rEqs "^kind:\s*Secret\s*$" "$svc"; then err "$svc: contains a Secret manifest"; fi
  while read -r img; do
    [[ "$img" == *@sha256:* ]] && continue
    tag="${img##*:}"
    if [[ "$img" != *:* || "$tag" == "latest" || "$tag" == */* ]]; then
      err "$svc: image '$img' is untagged or :latest"
    fi
  done < <(grep -rhoE "^\s*image:\s*\S+" "$svc" | awk '{print $2}' | tr -d "\"'")
  while read -r p; do
    (( p >= 1024 && p <= 65535 )) || err "$svc: containerPort $p outside 1024-65535"
  done < <(grep -rhoE "containerPort:\s*[0-9]+" "$svc" | awk '{print $2}')
done

if command -v kubectl >/dev/null; then
  kubectl kustomize . >/dev/null || err "kustomize build failed"
fi
(( fail )) && exit 1
echo "ok"
