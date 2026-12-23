# Onboarding — what a PR produces

Onboarding is a **Git change, not a request to a person**. The team never opens a
ticket and never waits for the platform owner. They open a pull request that
declares their service, and merging it is what puts them in the mesh.

## What the team writes

One file, in the services repo (not the platform repo):

```yaml
kind: ServiceOnboarding
spec:
  team: payments
  namespace: payments
  port: 8080
  image: registry.example/payments-api:1.4.2   # or their own Deployment
  auth:
    human: oidc            # oidc | none
    realm: platform
  rollout:
    canary: true
    steps: [10, 50, 100]
```

## What the platform generates

| generated | why |
| --- | --- |
| `Namespace` with `istio.io/dataplane-mode: ambient` | in the mesh, mTLS from the first packet |
| `ClusterSPIFFEID` | identity with no static credential |
| `Service`, `ServiceAccount` | stable name and identity for policy |
| `HTTPRoute` on the shared Gateway | routing by host/path, canary weights |
| `oauth2-proxy` Deployment + Secret + route split | login, when `auth.human: oidc` |
| `RequestAuthentication` + `AuthorizationPolicy` | tokens validated, audience enforced |
| `NetworkPolicy` | only the proxy/gateway may reach the app |

## What the team owns

- the image and its lifecycle (or their own `Deployment`);
- `resources.requests/limits` — capacity is the team's problem, not the platform's;
- their `ServiceOnboarding` file, and only that file.

The platform owns everything derived from it. **Two repos, on purpose:** if teams
can edit the trust boundary in the same PR that onboards their service, the
boundary is not a boundary.

## The PR is the control plane

1. **CI validates** — schema, port range, referenced policy exists, SLO fields
   present, no `latest` tag, image signed. It never touches the cluster.
2. **A human reviews** only what needs judgement: does `payments-api` really get
   this trust boundary?
3. **Merge triggers reconciliation** — Flux (inside the cluster, outbound git
   access only) renders and applies. GitHub holds **zero** cluster credentials.
4. **Status flows back** on the PR — `Synced` / `Healthy` from
   `notification-controller`, so the team sees it worked without asking anyone.

## Rollback

`git revert`. That is the whole procedure, and it is the strongest argument for
GitOps in a review: rollback is a commit, audit is `git log`, and there is no
imperative path that leaves the cluster in a state the repo does not describe.

## Measured

- **Onboarding lead time** — from PR opened to first `200` through the Gateway,
  measured *before* Portico existed for the pilot team, and after.
- **Tickets per onboarding** — target 0.
- **Time to rollback** — from decision to reverted traffic.


## Anti-patterns this design refuses

- **A UI first.** Backstage is heavier to build and easier to bypass. Add a UI only
  after teams ask for one; the PR is the interface until then.
- **Secrets in Git.** The manifest references a Secret (External Secrets or
  SOPS/SealedSecrets), it never contains one.
- **One repo for platform and services.** See above.
- **Per-team bespoke manifests.** The moment two teams' files diverge structurally,
  the platform has stopped being a platform and become a review queue.
