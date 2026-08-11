# CI/CD Pipeline

How a change moves safely from a commit to a deployed environment, and the
controls around it. Detailed rationale is in
[ADR-0006](decisions/0006-cicd-pipeline.md).

## Workflows

| File | Trigger | Purpose |
| ---- | ------- | ------- |
| [`ci.yml`](../.github/workflows/ci.yml) | every PR + push to `main` | **Test → Security Scan → Build** — the merge gate |
| [`cd.yml`](../.github/workflows/cd.yml) | push to `main`, manual dispatch | **Containerize → Deploy → Verify** — build once, promote dev → prod |
| [`deploy-env.yml`](../.github/workflows/deploy-env.yml) | called by `cd.yml` | reusable deploy+verify+rollback for one environment |
| [`infra.yml`](../.github/workflows/infra.yml) | PR touching `infra/`, dispatch | Terraform fmt/validate; gated plan/apply |

The previous single `deploy.yml` (deploy-on-every-push, no gates) was **replaced** —
see [ADR-0006](decisions/0006-cicd-pipeline.md).

## The pipeline: Test → Build → Security Scan → Containerize → Deploy → Verify

```mermaid
flowchart LR
  subgraph CI[ci.yml — PR / push]
    T[Test\nunit + compose smoke] --> B[Build\nimage builds]
    S[Security scan\naudit · gitleaks · hadolint · Trivy fs/IaC] --> B
    B --> BS[Image scan\nTrivy HIGH/CRIT]
  end
  CI -->|merge to main| CD
  subgraph CD[cd.yml — main]
    C[Containerize\nbuild + Trivy gate + push SHA] --> D1[Deploy dev]
    D1 --> V1[Verify dev\nsmoke test] --> G{{Approval gate}}
    G -->|approved| D2[Deploy production] --> V2[Verify prod\nsmoke test]
  end
  V1 -.rollback on fail.-> D1
  V2 -.rollback on fail.-> D2
```

- **Test** — `npm ci`, syntax check, `npm test`, then an **integration smoke test**:
  boot the real `docker compose` stack and run [`scripts/smoke-test.sh`](../scripts/smoke-test.sh)
  (health, DB readiness, auth-enforced 401s).
- **Security Scan** — dependency audit (`npm audit`), secret scan (gitleaks),
  Dockerfile lint (hadolint), and filesystem/IaC scan (Trivy). HIGH/CRITICAL fails.
- **Build** — build the image and scan it (Trivy); emit an SBOM.
- **Containerize** — in CD, build once, **Trivy-gate**, and push with an immutable
  `:<git-sha>` tag to the shared registry.
- **Deploy** — `az containerapp update --image …:<sha>` via OIDC.
- **Verify** — the **same smoke test** against the deployed URL; failure triggers
  rollback.

## How I approach the required areas

### Multiple environments
Build the artifact **once**, promote the **same image digest** through environments
(`dev` → `production`). Deployment logic lives in one reusable workflow
(`deploy-env.yml`) invoked per environment, so environments never drift in *how* they
deploy — only in their configuration. Infra is likewise one set of Terraform modules
with per-environment roots (see [infra README](../infra/terraform/README.md)).

### Production release controls
- `production` is a **GitHub Environment with required reviewers** — the prod deploy
  job pauses until a human approves.
- Production only ever receives an image that already **passed CI, the Trivy gate,
  and a successful dev deploy + verify** (promotion path).
- Images are deployed by **immutable SHA**, never `latest`, so what's running is
  always traceable to a commit.
- `concurrency` prevents overlapping releases.

### Environment-specific configuration
- **App config & secrets** are set on the Container App by **Terraform** (env vars +
  Key Vault-backed secrets via managed identity). CD only swaps the image — it never
  handles secrets. `ignore_changes` on the image lets the two coexist.
- **Pipeline config** comes from **GitHub Environment secrets/vars**, resolved because
  each deploy job targets `environment: <name>`:
  - secrets: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` (the env's
    deploy identity, OIDC — no stored passwords)
  - vars: `RESOURCE_GROUP`, `CONTAINER_APP_NAME`, `ACR_LOGIN_SERVER`
  - the shared registry (`ACR_NAME`/`ACR_LOGIN_SERVER`) is a **repo-level** var so the
    build-once step is environment-agnostic.

### Deployment approvals / gates
Layered gates, each blocking promotion:
1. **CI must pass** (branch protection requires it) before merge.
2. **Trivy image scan** gate before push.
3. **dev verify** must pass before prod is offered.
4. **Required-reviewer approval** on the `production` environment.

### Failed deployments
- Any failing step fails the job; `concurrency` stops a broken change from racing a
  fix. `if: failure()` steps capture container logs.
- A failed **dev** verify blocks production entirely (promotion halts).
- The Container App keeps the previous revision, so a bad deploy never leaves the
  service down for long — see rollback.

### Rollback
`deploy-env.yml` records the **currently-running image** before updating. If deploy or
verify fails, an `if: failure()` step re-runs `az containerapp update` with that
previous image and re-checks health. Because Container Apps retains the old revision,
rollback is a fast image swap, not a rebuild. Manual rollback is the same one-liner, or
`workflow_dispatch` with a known-good `image_tag`.

## Required GitHub configuration (one-time)

Because these are repo settings (not code), set them once:

- **Environments**: `dev` and `production`. On `production`, enable **Required
  reviewers** (and optionally a wait timer / branch restriction).
- **Environment secrets** (per env): `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`,
  `AZURE_SUBSCRIPTION_ID` for that env's OIDC deploy identity.
- **Environment vars** (per env): `RESOURCE_GROUP`, `CONTAINER_APP_NAME`,
  `ACR_LOGIN_SERVER`.
- **Repo vars**: `ACR_NAME`, `ACR_LOGIN_SERVER` (shared registry for build-push).
- **Branch protection** on `main`: require the CI checks + a review before merge.
- Federated credentials on the Azure identities for GitHub OIDC (subject scoped to the
  repo/environment).

## Verification

- `actionlint` — clean across all four workflows (it caught a real `needs` bug during
  authoring, since fixed).
- `shellcheck` — clean on `scripts/smoke-test.sh`.
- The smoke test was **run against the live `docker compose` stack: 5/5 checks pass** —
  this is the exact logic the CI integration step and CD verify step execute.
- Not run: the deploy jobs themselves (no live Azure subscription; not required).

## Assumptions / extension points
- **Shared registry** for build-once/deploy-many. The current Terraform provisions a
  registry per environment; consolidate to a shared ACR (or use `az acr import` to
  promote) — noted in the infra README.
- SHA-pinning of third-party Actions and adding DAST/load tests to `Verify` are natural
  next hardening steps.
