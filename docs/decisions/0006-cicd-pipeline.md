# ADR-0006: CI/CD pipeline

- **Status:** Accepted
- **Date:** 2026-08-11
- **Deciders:** Candidate (VexarDrive DevOps assessment — Step 4: CI/CD)
- **Detail:** [`docs/CICD.md`](../CICD.md)

## Context

The starting `deploy.yml` built and deployed to production on **every push to
`main`** with no tests, scans, approvals, or rollback. The service needs a pipeline
that moves a change safely from source to a deployed environment, covering
Test → Build → Security Scan → Containerize → Deploy → Verify, plus multi-environment
promotion, release controls, and rollback.

## Decisions

1. **Replace `deploy.yml` with four focused workflows**: `ci.yml` (merge gate),
   `cd.yml` (delivery), `deploy-env.yml` (reusable per-env deploy), `infra.yml`
   (Terraform). Separation keeps each concern legible and independently triggerable.
2. **Build the artifact once; promote the same image** (`dev` → `production`) by
   immutable `:<git-sha>` tag. No per-environment rebuilds → what's tested is what
   ships.
3. **One reusable deploy workflow** (`workflow_call`) invoked per environment, so the
   deploy/verify/rollback logic exists in exactly one place and environments can't
   drift in *how* they deploy.
4. **Gates layered**: CI green (branch protection) → Trivy image scan → dev verify →
   **required-reviewer approval** on the `production` GitHub Environment.
5. **Verify with the same smoke test** used in CI integration
   (`scripts/smoke-test.sh`), against the deployed URL. One source of truth for "is it
   healthy".
6. **Automatic rollback**: capture the running image before deploy; on deploy/verify
   failure, re-deploy the previous image. Container Apps retains the old revision, so
   rollback is a fast image swap.
7. **Terraform owns config, CD owns the image**: app env vars + Key Vault secrets are
   set by Terraform; CD only calls `az containerapp update --image`. `ignore_changes`
   on the container image prevents the two from fighting.
8. **OIDC everywhere** (`azure/login`), no stored cloud/registry passwords;
   environment-scoped GitHub secrets/vars supply per-env config.

## Alternatives considered

- **Keep improving the single workflow** — rejected; one file mixing PR checks and
  prod deploys is hard to reason about and gate.
- **Deploy via `terraform apply` in CD** — rejected for the routine image roll; image
  updates are faster and safer as a targeted `az containerapp update`, with Terraform
  reserved for infrastructure changes (its own `infra.yml`).
- **Per-environment image builds** — rejected; breaks "test what you ship" and doubles
  build/scan cost.
- **Deploy straight to prod on merge** — rejected; prod goes through dev + approval.

## Consequences

- **+** Safe, auditable promotion with real gates, verification, and rollback; DRY
  deploy logic; traceable SHA-tagged releases.
- **−** Requires one-time GitHub config (environments, required reviewers, secrets/vars,
  OIDC federation) — documented in CICD.md.
- **−** Assumes a **shared registry** for build-once/deploy-many; the current Terraform
  provisions a registry per environment (consolidate, or use `az acr import`) — noted
  as an extension point.
- Not executed against live Azure (no subscription; not required). Workflows are
  `actionlint`-clean and the smoke test passes against the live compose stack.
