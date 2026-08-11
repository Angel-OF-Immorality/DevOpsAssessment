# Fleet Ping Service — Azure Infrastructure (Terraform)

Infrastructure as Code for running the Fleet Ping Service on Azure. A live
deployment is **not** required for this assessment; the code is written to be
correct, idiomatic, and easy for another engineer to read, maintain, and extend.
It is `terraform fmt`-clean and `terraform validate`-clean against **azurerm
v4.81** for both environments (see [Verification](#verification)).

## Architecture

```mermaid
flowchart LR
  client([Client / Devices]) -->|HTTPS| ingress

  subgraph RG[Resource Group per environment]
    subgraph VNet
      subgraph snet_aca[snet-aca]
        ingress[Container Apps Environment] --> app[Container App: fleet-ping]
      end
      subgraph snet_pg[snet-postgres]
        pg[(PostgreSQL Flexible Server\nprivate access)]
      end
      subgraph snet_pl[snet-privatelink]
        kvpe[Key Vault private endpoint]
      end
    end

    id{{User-assigned\nManaged Identity}}
    acr[Container Registry]
    kv[Key Vault\ndb-password / jwt-secret]
    law[Log Analytics + App Insights]
  end

  app -->|AcrPull via MI| acr
  app -->|Secrets User via MI| kv
  kvpe -. private DNS .- kv
  app -->|TLS, private DNS| pg
  app -->|logs / metrics / traces| law
  kv --> law
  pg --> law
  id -. federates .- app
```

- Ingress is TLS-terminated by the Container Apps environment.
- The app authenticates to ACR, Key Vault, and (optionally) other services with a
  **user-assigned managed identity** — there are no stored credentials.
- PostgreSQL and Key Vault are **private** (VNet integration / private endpoint);
  neither is exposed to the public internet.
- All resources emit logs/metrics to a Log Analytics workspace; the app also has
  Application Insights.

## Compute decision: Azure Container Apps (not AKS)

**Chosen: Azure Container Apps (ACA).**

This is a single, stateless, HTTP container. ACA is the right-sized fit:

- **Operational simplicity** — no control plane, node pools, OS patching, or
  cluster upgrades to own. AKS would mean running Kubernetes for one service.
- **Built-in platform features** we'd otherwise assemble ourselves on AKS:
  managed TLS ingress, revisions/traffic-splitting for blue-green, KEDA-based
  autoscaling (incl. scale-to-zero), and native **Key Vault secret references**
  + **managed-identity image pulls**.
- **Cost & footprint** — consumption billing and scale-to-zero suit a service
  whose load is bursty device pings, without paying for idle nodes.
- **Security posture** — VNet injection, private networking, and managed identity
  give the same isolation we'd want from AKS with far less surface to secure.

**When I'd revisit and pick AKS:** many interdependent services needing a shared
mesh/networking model, workloads needing DaemonSets/GPUs/custom schedulers, or an
existing Kubernetes platform/team standard. None apply here. The module boundary
(`modules/container_app`) means swapping compute later touches one module, not the
whole stack.

## Layout

```
infra/terraform/
├── modules/
│   ├── networking/          VNet, subnets (aca/postgres/privatelink), NSGs, private DNS
│   ├── monitoring/          Log Analytics, App Insights, action group
│   ├── identity/            user-assigned managed identity
│   ├── container_registry/  ACR (admin disabled) + AcrPull role assignment
│   ├── key_vault/           RBAC vault, secrets, private endpoint, role assignments, diagnostics
│   ├── postgres/            Flexible Server (private), database, TLS enforce, diagnostics
│   ├── container_app/       ACA environment + app (MI, KV secret refs, probes, autoscale)
│   └── platform/            composition: wires all the above for one environment
└── environments/
    ├── dev/                 thin root: calls platform with dev sizing + its own state
    └── prod/                thin root: calls platform with prod sizing + its own state
```

Small, single-purpose modules compose into a `platform` module; each environment
is a thin root that instantiates `platform` with its own inputs and state. Adding
`staging` is a copy of `environments/dev` with different values — no module edits.

## How the required areas are addressed

| Area | Where | Notes |
| --- | --- | --- |
| **Application compute** | `container_app` | ACA env + app, MI, probes (`/` liveness, `/healthz` readiness), HTTP autoscale |
| **Azure Database for PostgreSQL** | `postgres` | Flexible Server, **private** access, TLS enforced, per-env HA/geo-backup |
| **Azure Key Vault** | `key_vault` | RBAC-auth, network default-deny + **private endpoint**, secrets, diagnostics |
| **Networking** | `networking` | VNet, delegated subnets, NSGs, private DNS zones + links |
| **Identity & access** | `identity` + role assignments | one user-assigned MI; **AcrPull** + **Key Vault Secrets User**; no secrets in code |
| **Logging & monitoring** | `monitoring` + diagnostics | Log Analytics, App Insights, action group; diag settings on KV/PostgreSQL/ACA |
| **Environment separation** | `environments/*` | separate roots, state files, RGs, address spaces, and sizing |

## Prerequisites

- Terraform >= 1.6, Azure CLI, and an authenticated principal
  (`az login`) with rights to create the resources.
- A **remote state** backend (bootstrapped once, out-of-band): a storage account
  + container. Reference it per environment via `-backend-config`.

## Deploy

```bash
cd environments/dev            # or environments/prod

# 1) Configure remote state (copy the example, fill in your storage account).
cp backend.hcl.example backend.hcl && $EDITOR backend.hcl

# 2) Set your subscription (edit terraform.tfvars) and init.
terraform init -backend-config=backend.hcl

# 3) Review and apply.
terraform plan  -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars
```

Outputs include the app URL, ACR login server, Key Vault URI, and PostgreSQL FQDN.

## Environment separation

Each environment is isolated by construction: its own **state file** (backend
`key`), **resource group**, **VNet address space** (`10.10/16` dev, `10.20/16`
prod), globally-unique resource names (random suffix), and sizing. Prod adds
zone-redundant HA, geo-redundant backups, purge-protected Key Vault, longer log
retention, and always-on replicas. There is no shared mutable state between them.

## Extending

- **Add an environment** — copy `environments/dev`, adjust values + backend `key`.
- **Swap compute** — replace `modules/container_app`; the rest is unchanged.
- **Shared/central registry** — drop `container_registry` from `platform` and pass
  an existing `login_server` + grant AcrPull to the identity instead.
- **CI/CD via OIDC** — create a separate identity/app registration with a federated
  credential for GitHub Actions and grant it AcrPush + Container Apps Contributor
  (kept out of the runtime identity by design).

## Security notes

- No secrets in code or state inputs: the DB password and JWT secret are
  **generated** by Terraform (`random_password`) and stored in Key Vault; the app
  reads them at runtime via managed identity.
- PostgreSQL and Key Vault have **no public exposure**; the app reaches them over
  private networking.
- ACR admin user is disabled; image pulls use the managed identity (AcrPull).
- `.gitignore` excludes state, `.terraform/`, and real `backend.hcl`; the provider
  lock files (`.terraform.lock.hcl`) are committed for reproducible provider
  versions.

## Verification

- `terraform fmt -recursive -check` — clean.
- `terraform validate` — **Success, no warnings** for both `environments/dev` and
  `environments/prod` against azurerm v4.81 / random v3.9.
- Not run: `terraform apply` (no live Azure subscription; not required). A real
  rollout also needs the one-time state-backend bootstrap and image push to ACR.
