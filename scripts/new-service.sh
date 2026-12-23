#!/usr/bin/env bash
# new-service.sh — scaffold a service that the platform will accept.
#
# Usage:
#   ./scripts/new-service.sh <name> [--team <team>] [--port <port>] \
#                            [--host <host>] [--image <image>] [--auth oidc|none]
#
# Why a script and not a controller: it emits plain manifests (Kustomize), so
# there is no generator to own, and swapping Flux for Argo CD later stays a
# one-day job. The team edits the output; the platform never runs
# anything on their behalf.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICES="$ROOT/services"

NAME="${1:-}"
[[ -z "$NAME" ]] && { echo "usage: $0 <name> [--team t] [--port p] [--host h] [--image i] [--auth oidc|none]" >&2; exit 1; }
shift

TEAM="$NAME"; PORT="8080"; HOST="${NAME}.example.com"
IMAGE="hashicorp/http-echo:1.0"; AUTH="none"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --team)  TEAM="$2";  shift 2 ;;
    --port)  PORT="$2";  shift 2 ;;
    --host)  HOST="$2";  shift 2 ;;
    --image) IMAGE="$2"; shift 2 ;;
    --auth)  AUTH="$2";  shift 2 ;;
    *) echo "unknown flag: $1" >&2; exit 1 ;;
  esac
done

[[ "$AUTH" =~ ^(oidc|none)$ ]] || { echo "--auth must be oidc or none" >&2; exit 1; }
[[ "$PORT" =~ ^[0-9]+$ ]]      || { echo "--port must be numeric" >&2; exit 1; }

DIR="$SERVICES/$NAME"
[[ -e "$DIR" ]] && { echo "already exists: $DIR" >&2; exit 1; }
mkdir -p "$DIR"

# Namespace
cat > "$DIR/namespace.yaml" <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: $NAME
  labels:
    istio.io/dataplane-mode: ambient
    portico.io/managed: "true"
    portico.io/team: $TEAM
EOF

# Workload
cat > "$DIR/deployment.yaml" <<EOF
apiVersion: v1
kind: ServiceAccount
metadata:
  name: $NAME
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $NAME
  labels:
    app.kubernetes.io/name: $NAME
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: $NAME
  template:
    metadata:
      labels:
        app.kubernetes.io/name: $NAME
        portico.io/onboarded: "true"
    spec:
      serviceAccountName: $NAME
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: app
          image: $IMAGE
          ports:
            - name: http
              containerPort: $PORT
          resources:
            requests:
              cpu: 25m
              memory: 32Mi
            limits:
              memory: 128Mi
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          readinessProbe:
            httpGet:
              path: /
              port: http
EOF

# Service + NetworkPolicy (the policy is what makes auth headers trustworthy)
cat > "$DIR/service.yaml" <<EOF
apiVersion: v1
kind: Service
metadata:
  name: $NAME
spec:
  selector:
    app.kubernetes.io/name: $NAME
  ports:
    - name: http
      port: $PORT
      targetPort: http
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: $NAME-allow-ingress
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/name: $NAME
  policyTypes: ["Ingress"]
  ingress:
    - from:
        - podSelector:
            matchLabels:
              portico.io/auth-proxy: "$NAME"
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: portico-ingress
      ports:
        - port: $PORT
          protocol: TCP
EOF

if [[ "$AUTH" == "oidc" ]]; then
  UPSTREAM="http://$NAME.$NAME.svc.cluster.local:$PORT/"
  cat > "$DIR/oauth2-proxy.yaml" <<EOF
# Login for humans. Two rules this file exists to satisfy:
#   1. /oauth2/* must NOT be behind auth, or the callback loops forever;
#   2. --reverse-proxy + explicit --redirect-url, or the redirect is built as http://
#
# The client secret is NOT here. Create it out of band:
#   kubectl -n $NAME create secret generic $NAME-oauth2 \\
#     --from-literal=client-secret=... --from-literal=cookie-secret="\$(openssl rand -base64 32)"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $NAME-auth
  labels:
    portico.io/auth-proxy: "$NAME"
spec:
  replicas: 1
  selector:
    matchLabels:
      portico.io/auth-proxy: "$NAME"
  template:
    metadata:
      labels:
        portico.io/auth-proxy: "$NAME"
    spec:
      containers:
        - name: oauth2-proxy
          image: quay.io/oauth2-proxy/oauth2-proxy:v7.6.0
          args:
            - --provider=oidc
            - --oidc-issuer-url=http://keycloak.platform.svc:8080/realms/platform
            - --email-domain=*
            - --upstream=$UPSTREAM
            - --redirect-url=https://$HOST/oauth2/callback
            - --reverse-proxy=true
            - --cookie-secure=true
            - --cookie-expire=1h
            - --cookie-name=_portico_$NAME
            - --set-xauthrequest=true
          env:
            - name: OAUTH2_PROXY_CLIENT_ID
              value: $NAME
            - name: OAUTH2_PROXY_CLIENT_SECRET
              valueFrom:
                secretKeyRef: {name: $NAME-oauth2, key: client-secret}
            - name: OAUTH2_PROXY_COOKIE_SECRET
              valueFrom:
                secretKeyRef: {name: $NAME-oauth2, key: cookie-secret}
          ports:
            - name: http
              containerPort: 4180
          resources:
            requests: {cpu: 10m, memory: 32Mi}
            limits:   {memory: 64Mi}
---
apiVersion: v1
kind: Service
metadata:
  name: $NAME-auth
spec:
  selector:
    portico.io/auth-proxy: "$NAME"
  ports:
    - name: http
      port: 4180
      targetPort: http
EOF
  ROUTE_BACKEND="$NAME-auth"
  ROUTE_PORT="4180"
  EXTRA_RESOURCE="  - oauth2-proxy.yaml"
else
  ROUTE_BACKEND="$NAME"
  ROUTE_PORT="$PORT"
  EXTRA_RESOURCE=""
fi

cat > "$DIR/httproute.yaml" <<EOF
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: $NAME
spec:
  parentRefs:
    - name: portico
      namespace: portico-ingress
      sectionName: https
  hostnames:
    - $HOST
  rules:
    - matches:
        - path: {type: PathPrefix, value: /}
      backendRefs:
        - name: $ROUTE_BACKEND
          port: $ROUTE_PORT
EOF

cat > "$DIR/kustomization.yaml" <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: $NAME
resources:
  - namespace.yaml
  - deployment.yaml
  - service.yaml
  - httproute.yaml
$EXTRA_RESOURCE
EOF

# Register the service in the services root, idempotently. This one line is the
# reviewable control-plane diff.
python3 - "$SERVICES/kustomization.yaml" "$NAME" <<'PY'
import sys, re
path, name = sys.argv[1], sys.argv[2]
text = open(path).read()
if re.search(rf"^\s*-\s*{re.escape(name)}\s*$", text, re.M):
    sys.exit(0)
lines = text.rstrip("\n").split("\n")
last = max(i for i, l in enumerate(lines) if l.strip().startswith("- "))
lines.insert(last + 1, f"  - {name}")
open(path, "w").write("\n".join(lines) + "\n")
PY

cat <<MSG

created services/$NAME  (team=$TEAM port=$PORT host=$HOST auth=$AUTH)

next:
  1. git diff                     # the kustomization line IS the change
  2. kubectl kustomize services/  # render locally before pushing
  3. open a PR                    # CI validates, never touches the cluster
MSG
