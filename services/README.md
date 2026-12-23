# services/

What teams own. One directory per service; the platform generates everything
inside it from the scaffolding script, and a team's PR should only ever touch
their own directory plus one line in `kustomization.yaml`.

## Onboarding a service

```bash
./scripts/new-service.sh orders-api --team orders --port 8080 --auth oidc
```

That creates `services/orders-api/` with a Deployment, Service, HTTPRoute and
(if `--auth oidc`) an oauth2-proxy in front. Then:

1. add the new directory to `kustomization.yaml` — **one line**, this is the diff
   a reviewer reads;
2. open a PR;
3. CI validates (schema, port range, no `latest`, image signed) — it never
   touches the cluster;
4. merge → Flux syncs → status comes back on the PR.

Rollback is `git revert`.

## The rules

- **One directory, one service.** No cross-service resources here.
- **Never edit `platform/`** from a service PR.
- **No secrets.** Reference a Secret (External Secrets or SOPS/SealedSecrets).
- **No `latest` tags.** An onboarded service must be reproducible.
- `resources.requests/limits` are the team's responsibility. Capacity is not the
  platform's problem, and pretending otherwise is how platforms die.
