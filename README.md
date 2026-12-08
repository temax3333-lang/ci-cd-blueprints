# CI/CD Blueprints

Production-grade continuous delivery patterns, extracted from a real
banking platform and generalized to be **organization-agnostic**.
Two complementary approaches to the same problem: *how does a tested
image safely reach production?*

> **Sanitized public copy.** Bank names, registry hostnames, and cluster
> details have been replaced with generic placeholders (`registry.example.com`,
> `acme`). All credentials are env vars / CI variables — nothing hardcoded.

## The two blueprints

### 1. `gitlab-argocd-cicd/` — GitOps pull-based CD (recommended)

**Philosophy:** CI builds and scans; Git is the source of truth; Argo CD
applies. CI never touches the Kubernetes API.

```
MR opened → secrets scan → build+test → dep scan → image build →
image scan → push to registry (commit-SHA tag)
        │
merge to main → pipeline commits new tag into manifests repo (UAT overlay)
        │
Argo CD (in cluster) detects drift → applies → smoke test
        │
release tag vX.Y.Z → re-tag SAME image (no rebuild) → manual approval
        │
deploy-prod job (maintenance window enforced) → verify-prod (10-min watch)
        │
rollback-prod (manual) → restores previous tag
```

- Shared GitLab CI template (`ci-templates/java-service.gitlab-ci.yml`)
  included by every service — one pipeline definition, many repos
- Maintenance-window guard (configurable blackout dates)
- `k8s-manifests/` — sample app with `base/overlays/{uat,prod}` layout
  + Argo CD `ApplicationSet` definitions
- `service-example/` — minimal service showing how to adopt the template

### 2. `harbor-polling-cd/` — Polling-based CD (no GitOps required)

**Philosophy:** a controller polls the container registry for new semantic
version tags and rolls them out directly. Works on any cluster without
Argo CD / Flux.

- Detects new `vX.Y.Z` tags in Harbor, ignores `latest`/`dev`/etc.
- Updates the Deployment, waits for health, **auto-rolls back on failure**
- **Failed-tag tracking** — records bad tags and skips them until a newer
  one appears (prevents rollback loops)
- Per-service pause/resume via ConfigMap, automatic pre-deploy backup,
  comprehensive logging
- Python 3, kubectl-only — installable on any Linux host in minutes

## Which one should you use?

| | GitOps (Argo CD) | Polling (Harbor CD) |
|---|---|---|
| Requires | Argo CD in cluster | Just kubectl access |
| Audit trail | Git history = deploy history | Script logs |
| Rollback | Git revert | Automatic/manual |
| Best for | Regulated envs, teams | Simple clusters, quick wins |

Many shops run **both**: polling CD for speed, GitOps for audit-critical
paths.

## Repo layout

```
ci-cd-blueprints/
├── gitlab-argocd-cicd/
│   ├── ci-templates/        # shared GitLab CI + helper scripts + tools image
│   ├── k8s-manifests/       # sample app (base/uat/prod) + Argo CD apps
│   ├── service-example/     # minimal adoption example
│   └── README.md            # full docs, required CI variables, assumptions
└── harbor-polling-cd/
    ├── scripts/             # installer + polling controller + helpers
    ├── docs/                # design notes
    └── README.md            # quick start, config reference
```

## License

MIT — see [LICENSE](LICENSE).
