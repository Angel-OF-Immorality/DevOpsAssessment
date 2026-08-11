terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.20"
    }
  }
}

# Managed Container Apps environment, VNet-injected and wired to Log Analytics.
resource "azurerm_container_app_environment" "this" {
  name                           = "cae-${var.name_prefix}"
  location                       = var.location
  resource_group_name            = var.resource_group_name
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  infrastructure_subnet_id       = var.infrastructure_subnet_id
  internal_load_balancer_enabled = var.internal_ingress
  tags                           = var.tags
}

resource "azurerm_container_app" "this" {
  name                         = "ca-${var.name_prefix}"
  container_app_environment_id = azurerm_container_app_environment.this.id
  resource_group_name          = var.resource_group_name
  revision_mode                = "Single"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.user_assigned_identity_id]
  }

  # Pull the image using the managed identity (AcrPull), no registry password.
  registry {
    server   = var.registry_login_server
    identity = var.user_assigned_identity_id
  }

  # Secrets pulled from Key Vault at runtime via the managed identity. The
  # versionless IDs mean rotation is picked up without changing this config.
  secret {
    name                = "db-password"
    key_vault_secret_id = var.db_password_secret_id
    identity            = var.user_assigned_identity_id
  }
  secret {
    name                = "jwt-secret"
    key_vault_secret_id = var.jwt_secret_secret_id
    identity            = var.user_assigned_identity_id
  }

  ingress {
    external_enabled = !var.internal_ingress
    target_port      = var.container_port
    transport        = "auto"

    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  template {
    min_replicas = var.min_replicas
    max_replicas = var.max_replicas

    container {
      name   = "fleet-ping"
      image  = var.image
      cpu    = var.cpu
      memory = var.memory

      env {
        name  = "NODE_ENV"
        value = "production"
      }
      env {
        name  = "PORT"
        value = tostring(var.container_port)
      }
      env {
        name  = "DB_HOST"
        value = var.db_host
      }
      env {
        name  = "DB_PORT"
        value = "5432"
      }
      env {
        name  = "DB_USER"
        value = var.db_user
      }
      env {
        name  = "DB_NAME"
        value = var.db_name
      }
      # Injected from the Key Vault-backed secrets above.
      env {
        name        = "DB_PASSWORD"
        secret_name = "db-password"
      }
      env {
        name        = "JWT_SECRET"
        secret_name = "jwt-secret"
      }
      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = var.app_insights_connection_string
      }

      # Liveness (/healthz): is the process up? Restarts the replica on failure —
      # deliberately no dependency checks. Readiness (/readyz): is the DB reachable?
      # Drains the replica from rotation on failure without restarting it.
      liveness_probe {
        transport        = "HTTP"
        port             = var.container_port
        path             = "/healthz"
        initial_delay    = 10
        interval_seconds = 30
      }
      readiness_probe {
        transport               = "HTTP"
        port                    = var.container_port
        path                    = "/readyz"
        interval_seconds        = 10
        success_count_threshold = 1
      }
    }

    # Scale on concurrent HTTP requests (KEDA under the hood).
    http_scale_rule {
      name                = "http-concurrency"
      concurrent_requests = var.scale_concurrent_requests
    }
  }

  # Terraform owns the app's configuration; the CD pipeline owns the running
  # image tag (it deploys by SHA via `az containerapp update`). Ignoring the
  # image here prevents Terraform from reverting a deploy on the next apply.
  lifecycle {
    ignore_changes = [template[0].container[0].image]
  }
}
