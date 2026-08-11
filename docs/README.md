# Assessment Documentation

Living documentation for the VexarDrive Fleet Ping Service assessment.

| Doc | Purpose |
| --- | ------- |
| [`DECISIONS.md`](DECISIONS.md) | **Consolidated decision log** — every decision across all steps, with rationale, cross-referencing the ADRs and register. |
| [`ISSUES.md`](ISSUES.md) | Issue register — every finding with severity × likelihood, disposition, and "what I chose not to change and why". |
| [`AI_USAGE.md`](AI_USAGE.md) | AI-usage declaration, logged as work happens (required by assessment rules). |
| [`CONTAINERIZATION.md`](CONTAINERIZATION.md) | Production container setup mapped to the brief's seven areas, with verification. |
| [`../infra/terraform/`](../infra/terraform/) | Azure infrastructure as Terraform (Container Apps, PostgreSQL, Key Vault, networking, IAM, monitoring, dev/prod). |
| [`CICD.md`](CICD.md) | CI/CD pipeline (Test→Build→Scan→Containerize→Deploy→Verify), multi-env promotion, gates, rollback. |
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | Architecture diagram of the Azure setup and how the major components interact. |
| [`SECURITY.md`](SECURITY.md) | Security model — secrets, Key Vault, managed identity, RBAC, service-to-service, network boundaries (public vs private). |
| [`OPERATIONS.md`](OPERATIONS.md) | Operations & troubleshooting — health/readiness endpoints, structured logging, metrics, alerts (what/condition/why), runbook. |
| [`decisions/`](decisions/) | Architecture Decision Records (ADRs). |
| [`evidence/`](evidence/) | Captured proof (curl output, logs) backing the register. |

## Status

- **Step 1 — Application Review (audit only):** complete. See `ISSUES.md`.
- Remediation (Fix-now items) happens in later steps on `fix/*` / `feat/*` branches.

## Branch / change model

See [ADR-0002](decisions/0002-branch-strategy.md). The pristine starting point is
tagged **`assessment-baseline`**; audit + docs live on `docs/audit-baseline`.
