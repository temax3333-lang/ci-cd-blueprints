# GitLab CI/CD starter kit

Status: **starter kit, not yet run against a real GitLab, registry or Argo CD.** Treat every `TBC` as something to confirm before use.

## How it works

1. A developer opens a merge request. The pipeline scans for secrets, builds and tests, scans dependencies, builds an image, scans it, and pushes it to `registry.example.com` tagged with the commit ID.
2. After merge to `main`, the pipeline commits the new tag into the **manifests repo** (UAT overlay). Argo CD in the UAT cluster applies it. A smoke test checks the health endpoint.
3. To release, a maintainer creates a tag `vX.Y.Z` on the tested commit. The pipeline **re-tags the same image** (no rebuild) and waits.
4. A named person runs the manual `deploy-prod` job. It checks the maintenance window (Tier 1: 02:00-04:00 Addis Ababa, plus blackout dates), commits the tag to the prod overlay, and waits for Argo CD. `verify-prod` then watches health for 10 minutes. `rollback-prod` (manual) restores the previous tag.

CI never talks to the Kubernetes API. Argo CD, running inside each cluster, pulls the change from Git.

## Contents

| Path | Purpose |
|---|---|
| `ci-templates/java-service.gitlab-ci.yml` | Shared pipeline, included by every service |
| `ci-templates/scripts/` | `update-manifest.sh`, `check-window.sh`, `smoke-test.sh`, `wait-argocd.sh` |
| `ci-templates/Dockerfile.ci-tools` | Tools image used by the deploy jobs |
| `service-example/` | `.gitlab-ci.yml` and `Dockerfile` for one service (ussd-gateway) |
| `k8s-manifests/` | Manifests repo layout: `apps/<namespace>/<service>/{base,overlays/uat,overlays/prod}` and `argocd/` |

## Assumptions to confirm

- GitLab (self-hosted) is the Git server and CI. If you use something else, the scripts and manifests still apply; only the pipeline file changes.
- Services are Java/Spring Boot built with Maven or Gradle (the `/actuator/health` endpoints suggest it).
- UAT and production are separate clusters, each with its own Argo CD. Where UAT runs is not in your documents.
- The runner can reach `registry.example.com`, the manifests repo, the Argo CD servers, and the UAT and prod health URLs.

## Setup order

1. **Rotate the exposed admin passwords first.** Do not put credentials into CI before that.
2. Create two projects: `ci-templates` (this folder's `ci-templates/`) and `k8s-manifests` (this folder's `k8s-manifests/`). Tag `ci-templates` as `v1.0.0`.
3. Build `Dockerfile.ci-tools` where you have internet access, pin and verify the tool versions, add the bank CA if needed, and push it to `registry.example.com/acme/ci-tools:1.0.0`.
4. Mirror the upstream tool images (gitleaks, trivy, kaniko, maven, temurin) into `registry.example.com/mirror/` and pin versions. Check Kaniko's current maintenance status; buildah is an alternative. Trivy needs a mirrored vulnerability database if the runner has no internet.
5. Install a GitLab Runner (Docker or Kubernetes executor) on a host **outside** 10.0.0.1/24, with a firewall rule for only the destinations above.
6. In the `k8s-manifests` project add a **deploy key with write access**. Install Argo CD in the UAT and prod clusters, give it read access, and apply `argocd/` (`appproject-prod.yaml` and the ApplicationSet for that cluster).
7. Set the CI/CD variables below, protect the `main` branch and protect tags `v*` so only maintainers can release.
8. Copy `service-example/` into one pilot service repo, adjust the `TBC` values, and run it.

## CI/CD variables

| Variable | Scope | Notes |
|---|---|---|
| `REGISTRY_USER`, `REGISTRY_PASSWORD` | Group, masked | A registry robot account with push rights on `apps/*`, not an admin |
| `REGISTRY_CA_CERT` | Group, file | Only if the registry uses an internal CA |
| `MANIFESTS_REPO_URL` | Group | SSH URL of `k8s-manifests` |
| `MANIFESTS_SSH_KEY`, `MANIFESTS_KNOWN_HOSTS` | Group, file, protected | Deploy key and host key |
| `ARGOCD_SERVER`, `ARGOCD_AUTH_TOKEN` | **Per environment** (`uat`, `production`), masked | Token for a CI account that can only get and sync apps |
| `BLACKOUT_DATES` | Group | Comma list of `MM-DD` or `YYYY-MM-DD`: salary days, month-end, holiday eves |
| `EMERGENCY_APPROVER` | Set only when running the job | Bypasses the window and is printed in the job log |

## Adopting the live cluster safely

Do not point Argo CD at production until the manifests match what runs today.
1. Export each live Deployment, Service and ConfigMap into `base/` (the ussd-gateway files are only skeletons).
2. Install Argo CD with `prune: false` and no automated sync, then run `argocd app diff` for each app. Continue only when the diff is empty.
3. Raise Tier 1 replicas to at least 2 (risk R-02) and make sure every service has a readiness probe before enabling automatic rollouts.

## Not covered

- **Database changes** (YugabyteDB) need their own approval step and backward-compatible migrations, so rollback stays possible.
- **Secrets** stay in Kubernetes Secrets. Use Sealed Secrets or External Secrets if you want them managed from Git; none are stored in this kit.
- **Approvals:** GitLab required approvals and protected-environment approvers are Premium features. Without them, use protected tags and "allowed to run" on protected environments.
- Pilot order: Tier 3 services first, then Tier 2, then Tier 1 one at a time inside the window.
