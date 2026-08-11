# Architecture

High-level view of the proposed Azure setup for the Fleet Ping Service and how the
major components interact. One environment is shown; `dev` and `prod` are identical
in shape and isolated from each other (separate subscription/RG/VNet/state — see
[infra/terraform](../infra/terraform/)).

![Azure architecture](images/architecture.png)

<details>
<summary>Diagram source (Mermaid — renders on GitHub)</summary>

```mermaid
flowchart TB
  vehicles["Fleet vehicles / clients"]
  cicd["CI/CD - GitHub Actions - OIDC"]

  subgraph azure["Azure subscription - one per environment"]
    direction TB

    subgraph vnet["Virtual Network - Networking"]
      direction TB
      ingress["Application ingress - HTTPS/TLS"]

      subgraph snet_aca["snet-aca"]
        app["Compute: Container App - fleet-ping"]
      end
      subgraph snet_pg["snet-postgres"]
        pg["PostgreSQL Flexible Server - PRIVATE"]
      end
      subgraph snet_pl["snet-privatelink"]
        kvpe["Key Vault private endpoint"]
      end
    end

    mi["Managed Identity - user-assigned"]
    kv["Key Vault - db-password, jwt-secret"]
    acr["Container Registry - ACR"]
    mon["Monitoring - Log Analytics + App Insights"]
  end

  %% Request path
  vehicles -->|HTTPS| ingress --> app

  %% CI/CD path
  cicd -->|build, scan, push image| acr
  cicd -->|deploy image / terraform| app

  %% Identity + least-privilege grants
  app -->|assumes| mi
  mi -. AcrPull .-> acr
  mi -. Key Vault Secrets User .-> kv

  %% Service-to-service - all authenticated + TLS
  app -->|pull image, TLS| acr
  app -->|secret refs, TLS| kvpe
  kvpe -. private DNS .- kv
  app -->|TLS, private DNS| pg

  %% Telemetry
  app --> mon
  kv --> mon
  pg --> mon
```

</details>

## How to read it

**Request path:** fleet devices/clients call the service over **HTTPS**; the Container
Apps **ingress** terminates TLS and forwards to the **Container App** (compute).

**Delivery path:** **CI/CD** (GitHub Actions, OIDC — no stored credentials) builds,
scans, and pushes the image to **ACR**, then deploys it to the Container App (and applies
Terraform for infrastructure).

**Identity & access:** the app assumes a **user-assigned managed identity** with
least-privilege roles — **AcrPull** (pull the image) and **Key Vault Secrets User** (read
secrets). No passwords are stored anywhere.

**Data & secrets:** the app reads **Key Vault** secrets (DB password, JWT secret) via the
managed identity over a **private endpoint**, and talks to **PostgreSQL** over TLS on a
private IP. Both the database and the vault are **private** — not reachable from the
internet.

**Monitoring:** the app, Key Vault, and PostgreSQL send logs/metrics to **Log Analytics /
Application Insights**.

## Public vs private

- **Public (one surface only):** the application ingress, HTTPS. (Front with a WAF for
  prod — noted in [SECURITY.md](SECURITY.md).)
- **Private:** compute, PostgreSQL, Key Vault, and the container registry (Premium +
  private endpoint in prod) — all inside the VNet / reached via private endpoints.

Full detail: [SECURITY.md](SECURITY.md) (boundaries), [infra README](../infra/terraform/README.md)
(resources), [CICD.md](CICD.md) (pipeline).
