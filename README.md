# portico-oss

**A service joins the mesh by opening a pull request.**

A small, generic scaffold for a GitOps "paved road" on Kubernetes: a team adds one
directory under `services/`, CI validates it, and Flux reconciles it. The result is
an ambient-mesh namespace, a Service, a Gateway API route and an optional
oauth2-proxy login, with no ticket and no imperative path. Rollback is `git revert`.

## Layout

| path | contents |
| --- | --- |
| `platform/` | shared Gateway, Flux sync, SPIFFE identity template (platform-owned) |
| `services/` | one directory per service (team-owned) |
| `scripts/new-service.sh` | scaffolds a service the platform will accept |
| `docs/onboarding.md` | what a PR produces and who owns what |
| `docs/authn.md` | login proxy rules and trade-offs |
| `scripts/validate.sh` | static CI checks, never touches a cluster |

## Try it

```bash
./scripts/new-service.sh orders-api --team orders --port 8080 --auth oidc
kubectl kustomize services/
```

## Status

Scaffolds, not a hardened install. Hostnames use `example.com` placeholders;
replace them before applying anything to a real cluster.
