# ADR-0002: Branch strategy — protected `main`, short-lived feature branches

- **Status:** Accepted
- **Date:** 2026-08-11
- **Deciders:** Candidate (VexarDrive DevOps assessment)

## Context

The assessment (D4) expects a branch strategy that can be pointed at as evidence of
disciplined change management. The existing `deploy.yml` deploys on **every push to
`main`**, so `main` must never receive unreviewed, broken, or secret-bearing commits.

## Decision

**Trunk-based with short-lived feature branches:**

- **`main`** — the protected trunk. Deployable at all times. No direct pushes;
  changes land only via reviewed Pull Requests.
- **Feature branches** — named by type: `feat/*`, `fix/*`, `docs/*`, `chore/*`,
  `ci/*`. One logical change per branch, kept short-lived and rebased on `main`.
- The pristine starting commit is tagged **`assessment-baseline`** so every later
  change can be diffed against the untouched original.

**Branch protection on `main`** (to be enabled on the candidate's own remote; the
upstream assessment repo is read-only to the candidate):

- Require a Pull Request before merging; require ≥1 approving review.
- Require status checks to pass (CI: lint / test / `npm audit` / image build) before merge.
- Require branches to be up to date before merging.
- Disallow force-push and deletion of `main`.

## Notes on enforcement in this environment

- Real branch protection is a **server-side GitHub setting**, not something a local
  repo can enforce. The upstream `VexarDrive-Careers/devops-assessment` repo is owned
  by the assessment provider, so protection rules would be applied on the candidate's
  fork/remote. This ADR + the branch/tag structure is the local evidence; the
  protection ruleset above is the intended server-side configuration.
- Because `deploy.yml` currently triggers on push to `main` with no gates, tightening
  that pipeline (tests/scan/approval before deploy) is tracked as a separate finding
  in `docs/ISSUES.md`.

## Consequences

- **+** `main` stays releasable; all change is reviewable and revertible.
- **+** `assessment-baseline` tag gives a clean before/after diff for grading.
- **−** Slight overhead per change (branch + PR). Appropriate for a service that
  auto-deploys from `main`.
