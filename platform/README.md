# platform/

What the platform owns. Teams do not edit this directory — that is the point of
keeping it separate from `services/`.

| path | contents |
| --- | --- |
| `flux/` | the GitRepository + Kustomization that make `services/` real |
| `gateway/` | the shared Gateway (Gateway API), TLS listener and certificate reference |
| `identity/` | `ClusterSPIFFEID` template, SPIRE wiring notes |

## Two repos, or two directories?

Two **directories** in one repo is fine while the platform has one owner. It
stops being fine the moment a team can edit the trust boundary in the same PR
that onboards their service. If that becomes a real risk, split `services/` into
its own repo with its own CODEOWNERS — the manifests do not change.

## Status

These are scaffolds, not a working install. Each file says what is proven and
what is not; nothing here should be applied to a cluster that matters before

