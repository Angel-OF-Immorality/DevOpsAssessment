# Security Model

The security model for the Fleet Ping Service and its Azure infrastructure. It
describes how secrets, identity, access, and networking are managed, and defines
the network boundaries — what is public, what is private, and how services talk to
each other securely.

Most of this is already implemented across the earlier work; this document is the
coherent whole. Cross-references: [ADR-0003](decisions/0003-otp-auth-flow.md) (auth),
[ADR-0004](decisions/0004-production-container.md) (container), [ADR-0005](decisions/0005-azure-architecture-terraform.md)
(infra), [CONTAINERIZATION.md](CONTAINERIZATION.md), [infra/terraform](../infra/terraform/).

## Principles

1. **Least privilege** — every identity gets the narrowest role, scoped to the
   specific resource, never the subscription.
2. **No standing secrets** — machine-to-machine auth uses managed identity / OIDC
   tokens, not passwords. The few real secrets live only in Key Vault.
3. **No secrets in code, images, logs, or state** — enforced by `.gitignore`,
   `.dockerignore`, generated-not-authored secrets, gitleaks in CI, and runtime-only
   secret mounting.
4. **Private by default** — the database, vault, and registry have no public
   endpoint; only the application ingress is public.
5. **Defense in depth** — network isolation *and* identity *and* encryption, so no
   single control is the only thing standing between an attacker and data.
6. **Fail closed** — missing required config aborts startup; unconfigured CORS blocks
   cross-origin; a failed deploy verify rolls back.

## 1. Application secrets

**What secrets exist**

| Secret | Purpose | Source of truth |
| ------ | ------- | --------------- |
| DB password | PostgreSQL admin login | Key Vault (`db-password`) |
| JWT secret | Signs/verifies session tokens | Key Vault (`jwt-secret`) |
| OTP pepper | HMAC key for OTP hashing | derived from JWT secret (or its own KV secret) |
| App Insights connection string | Telemetry | non-sensitive, set as config |
| Registry / cloud credentials | Image pull, deploy | **none stored** — managed identity / OIDC |

**Lifecycle**

- **Generated, not authored.** Terraform creates the DB password and JWT secret with
  `random_password` — no human ever types them ([modules/platform](../infra/terraform/modules/platform/main.tf)).
- **Stored once** in Key Vault; nothing else holds the plaintext.
- **Delivered without exposure:**
  - In Azure: the Container App references the Key Vault secrets (versionless IDs) and
    pulls them at runtime via its managed identity — they surface as env vars inside the
    running container only.
  - Locally: `docker compose` mounts **file-based secrets** at `/run/secrets/*`; the app
    reads them via the `<NAME>_FILE` convention in [`config.js`](../config.js).
  - The app supports **both** env-var and `_FILE` secrets, so it runs unchanged on
    Container Apps (env refs) and under Compose/Kubernetes (file mounts).
- **Rotation:** update the value in Key Vault → a new secret *version* is created → the
  Container App resolves the **versionless** reference, so the next revision/restart
  picks it up with no code or config change. DB-password rotation is a Key-Vault update
  plus a server credential change; the old value stays valid until the new one is live.
- **Never:** logged in production (the OTP delivery stub logs the code only outside
  prod), placed in URLs, committed, or baked into images.

## 2. Azure Key Vault

- **RBAC-authorized** (`rbac_authorization_enabled`), not legacy access policies —
  one consistent authorization model, auditable via Azure role assignments.
- **Network default-deny** + **private endpoint** into the `snet-privatelink` subnet;
  `public_network_access_enabled = false`. The vault is reachable only from inside the
  VNet.
- **Soft-delete + purge protection** (purge protection on in prod) so secrets can't be
  permanently lost or maliciously purged.
- **Diagnostics** → Log Analytics (`AuditEvent`), so every secret access is logged.
- **Separation of duties on the data plane:**
  - The workload identity holds **Key Vault Secrets User** → *read only*.
  - The deploying principal (Terraform/CI) holds **Key Vault Secrets Officer** → may
    *write* secrets, but is a different identity from the runtime one.
- Implemented in [modules/key_vault](../infra/terraform/modules/key_vault/main.tf).

## 3. Managed Identity

- **One user-assigned managed identity per environment** for the workload
  ([modules/identity](../infra/terraform/modules/identity/main.tf)).
- **Why user-assigned** (not system-assigned): a stable identity that exists before the
  app and survives app re-creation, so role assignments can be granted ahead of time and
  don't churn with revisions.
- Used for **all** of the app's outbound authentication:
  - pulling its image from ACR (AcrPull),
  - reading secrets from Key Vault (Secrets User),
  - (extension) authenticating to PostgreSQL via Entra ID instead of a password.
- **No client secrets or passwords** exist for it. CI uses a **separate** identity with
  **OIDC federated credentials** (short-lived tokens), not a stored service-principal
  secret.

## 4. RBAC

**Azure (infrastructure) RBAC** — scoped to the specific resource, least privilege:

| Principal | Role | Scope | Why |
| --------- | ---- | ----- | --- |
| Workload managed identity | AcrPull | the registry | pull the image |
| Workload managed identity | Key Vault Secrets User | the vault | read secrets |
| Deployer / Terraform | Key Vault Secrets Officer | the vault | write secrets (separate from runtime) |
| CI deploy identity (OIDC) | AcrPush + Container Apps Contributor | registry / app | push images, update the app |

- **No `Owner`/`Contributor` at subscription scope**; roles target the individual
  resource. Runtime (read), deploy (write), and human-operator duties are separated.
- **GitHub OIDC** federated credentials are subject-scoped to the repo/environment, so a
  token minted for `dev` can't deploy `prod`.

**Application-level RBAC** — inside the service ([ADR-0003](decisions/0003-otp-auth-flow.md)):

- `requireAuth` gates authenticated endpoints; `requireAdmin` (a minimal `is_admin`
  claim) gates the admin PII endpoint — an authenticated *driver* cannot list all
  drivers.
- Short-lived JWTs (1h) limit the blast radius of a leaked token.

## 5. Service-to-service access

Every hop is **authenticated and encrypted**, over private networking where possible:

| From → To | AuthN | Transport | Network |
| --------- | ----- | --------- | ------- |
| App → Key Vault | Managed identity token | TLS | Private endpoint (in-VNet) |
| App → PostgreSQL | Credential from Key Vault (→ Entra token, extension) | TLS enforced (`require_secure_transport=ON`) | VNet-integrated private IP + private DNS |
| App → ACR | Managed identity (AcrPull) | TLS | Public (Std) / private endpoint (Premium, prod) |
| CI → ACR / Azure | OIDC federated token | TLS | Public control plane |
| Client → App | App-level JWT (after OTP) | HTTPS/TLS | Public ingress |

- No shared secret is passed *between* services except the DB credential, which is
  per-environment and sourced from Key Vault (never hard-wired).
- There is no implicit trust: even in-VNet callers to Key Vault present an identity
  token; the network boundary is a layer, not the only control.

## 6. Environment-specific configuration

- **Non-secret config** (DB host, ports, replica counts, SKUs) is set per environment by
  **Terraform** (`environments/dev` vs `environments/prod`) and, for the pipeline, by
  **GitHub Environment variables**.
- **Secret config** is per-environment: each environment has its **own Key Vault and its
  own generated secrets** — no secret is shared across environments.
- **Isolation:** separate resource groups, VNets/address spaces, Terraform state, and
  (recommended) subscriptions. Prod is hardened independently (purge protection,
  private-only, HA, longer retention).
- **Promotion moves the artifact, not the config:** CD deploys the same image SHA to each
  environment; each environment supplies its own configuration and secrets. See
  [CICD.md](CICD.md).

## 7. Network boundaries

### What is public vs private

| Component | Exposure | Rationale |
| --------- | -------- | --------- |
| **Container App ingress** | **Public** (HTTPS only) | It's the API clients/devices call. TLS-terminated by the platform; front with WAF/Front Door for prod (extension). |
| Container Apps environment infra | Private (VNet-injected) | Only the ingress endpoint is reachable |
| **PostgreSQL Flexible Server** | **Private** — no public endpoint | Database must never be internet-reachable |
| **Key Vault** | **Private** — public access disabled, private endpoint | Secrets store; in-VNet only |
| **Container Registry** | Private (Premium + PE in prod) / restricted | Images shouldn't be world-pullable |
| Log Analytics / App Insights | Azure-managed ingestion | Telemetry sink |

### Trust zones

```mermaid
flowchart TB
  subgraph internet[Internet - untrusted]
    client([Clients / Fleet devices])
    ci([GitHub Actions - OIDC])
  end

  subgraph edge[Public edge]
    ingress[[Container Apps ingress - HTTPS/TLS]]
  end

  subgraph vnet[Private VNet - trusted]
    direction TB
    app[Container App: fleet-ping]
    subgraph pl[snet-privatelink]
      kvpe[Key Vault private endpoint]
    end
    subgraph pg[snet-postgres]
      db[(PostgreSQL - private)]
    end
  end

  kv[Key Vault]
  acr[Container Registry]

  client -->|HTTPS| ingress --> app
  ci -->|OIDC: push image / update app| acr
  app -->|MI token, TLS| kvpe -. private DNS .- kv
  app -->|TLS, private DNS| db
  app -->|MI AcrPull, TLS| acr
  app --> law[Log Analytics / App Insights]
```

### How communication is secured

- **Client → app:** HTTPS/TLS (managed certificate); application auth is a short-lived
  JWT issued only after OTP verification.
- **App → database:** TLS enforced server-side; resolves a **private** IP via private DNS
  — traffic never leaves the VNet.
- **App → Key Vault:** via the **private endpoint**, TLS, authenticated with the managed
  identity token; the public vault endpoint is disabled.
- **App → registry:** managed-identity (AcrPull), TLS; Premium + private endpoint keeps
  pulls in-network for prod.
- **Ingress hardening (recommended for prod):** place Azure Front Door / Application
  Gateway **WAF** in front of the public ingress and restrict the Container App to accept
  traffic only from it.
- **Egress (extension):** route outbound through a NAT gateway / Azure Firewall with an
  allow-list if strict egress control is required.

## 8. No sensitive information in the repo or images

**Repository**

- `.gitignore` excludes `.env`, `.env.*`, `secrets/`, `*.tfstate`, and real
  `backend.hcl`. Secret files are never committed.
- The only "identifiers" committed are non-secret placeholders (e.g. a placeholder
  subscription ID in `terraform.tfvars`).
- Real secrets are **generated by Terraform and stored in Key Vault** — they never exist
  as repo content.
- **gitleaks** runs in CI ([`ci.yml`](../.github/workflows/ci.yml)) to catch accidental
  commits.
- The originally-committed demo credentials are treated as **burned/rotated**; a
  git-history scrub is the one remaining cleanup (tracked as SEC-03 in
  [ISSUES.md](ISSUES.md)).

**Container images**

- `.dockerignore` + **explicit `COPY`** of only runtime files; the Dockerfile never uses
  build args for secrets.
- The runtime image is **distroless** and carries no shell/package manager.
- Secrets are **mounted at runtime only** — verified earlier that `/run/secrets/*`,
  `.env`, and `secrets/` are **absent from the image** ([CONTAINERIZATION.md](CONTAINERIZATION.md)).

**CI/CD**

- **OIDC** to Azure — no long-lived cloud/registry credentials stored in GitHub.
- Per-environment secrets/vars are scoped to GitHub Environments; secret values are
  masked in logs.

## 9. Residual risks & assumptions (tracked)

| Item | Status | Where |
| ---- | ------ | ----- |
| App connects as the DB **admin** login | least-privilege app role deferred (needs a SQL migration step) | infra README / [DECISIONS §8](DECISIONS.md) |
| No **WAF** in front of ingress yet | recommended for prod | this doc §7 |
| **Git-history** still contains the old demo secrets | rotate-first done; scrub pending | SEC-03 |
| OTP delivery is a **placeholder** | real SMS provider pending | ADR-0003 |
| Third-party GitHub Actions pinned by tag, not SHA | hardening pending | CICD-05 |

## Summary

Public surface is **one** endpoint (the HTTPS app ingress); everything stateful — the
database, the secrets vault, and the registry — is **private**. Identity, not shared
secrets, is the primary auth mechanism (managed identity + OIDC), the few real secrets
live only in Key Vault and reach the app at runtime, and no sensitive data exists in the
repository, container images, or Terraform state.
