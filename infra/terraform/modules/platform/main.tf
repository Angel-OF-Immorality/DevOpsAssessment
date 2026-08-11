terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.20"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.6"
    }
  }
}

# The "platform" composition wires the building-block modules together for one
# environment. Each environment (environments/<env>) instantiates this with its
# own sizing/state, so dev and prod share code and differ only by inputs.

# Short suffix for globally-unique names (Key Vault, ACR, PostgreSQL).
resource "random_string" "suffix" {
  length  = 4
  upper   = false
  special = false
}

# Generated secrets — never committed, stored in Key Vault.
resource "random_password" "db_admin" {
  length           = 24
  special          = true
  override_special = "!#%*-_=+"
  min_lower        = 2
  min_upper        = 2
  min_numeric      = 2
}

resource "random_password" "jwt" {
  length  = 48
  special = false
}

locals {
  name_prefix = "${var.project}-${var.environment}"
  base_alnum  = lower(replace(var.project, "/[^a-zA-Z0-9]/", ""))
  suffix      = random_string.suffix.result

  # Names for globally-unique resources, within Azure's length/charset rules.
  kv_name  = substr("kv-${local.base_alnum}-${var.environment}-${local.suffix}", 0, 24)
  acr_name = substr("acr${local.base_alnum}${var.environment}${local.suffix}", 0, 50)
  pg_name  = "psql-${local.base_alnum}-${var.environment}-${local.suffix}"

  jwt_secret = var.jwt_secret != "" ? var.jwt_secret : random_password.jwt.result
  image      = "${module.container_registry.login_server}/${var.image_repository}:${var.image_tag}"

  tags = merge(var.tags, {
    environment = var.environment
    project     = var.project
    managed_by  = "terraform"
  })
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${local.name_prefix}"
  location = var.location
  tags     = local.tags
}

module "networking" {
  source                    = "../networking"
  name_prefix               = local.name_prefix
  resource_group_name       = azurerm_resource_group.this.name
  location                  = var.location
  vnet_address_space        = var.vnet_address_space
  aca_subnet_prefix         = var.aca_subnet_prefix
  postgres_subnet_prefix    = var.postgres_subnet_prefix
  privatelink_subnet_prefix = var.privatelink_subnet_prefix
  tags                      = local.tags
}

module "monitoring" {
  source              = "../monitoring"
  name_prefix         = local.name_prefix
  environment         = var.environment
  resource_group_name = azurerm_resource_group.this.name
  location            = var.location
  log_retention_days  = var.log_retention_days
  alert_email         = var.alert_email
  tags                = local.tags
}

module "identity" {
  source              = "../identity"
  name_prefix         = local.name_prefix
  resource_group_name = azurerm_resource_group.this.name
  location            = var.location
  tags                = local.tags
}

module "container_registry" {
  source              = "../container_registry"
  registry_name       = local.acr_name
  resource_group_name = azurerm_resource_group.this.name
  location            = var.location
  sku                 = var.acr_sku
  pull_principal_id   = module.identity.principal_id
  tags                = local.tags
}

module "key_vault" {
  source                        = "../key_vault"
  key_vault_name                = local.kv_name
  resource_group_name           = azurerm_resource_group.this.name
  location                      = var.location
  app_principal_id              = module.identity.principal_id
  db_password                   = random_password.db_admin.result
  jwt_secret                    = local.jwt_secret
  log_analytics_workspace_id    = module.monitoring.log_analytics_workspace_id
  purge_protection_enabled      = var.kv_purge_protection_enabled
  soft_delete_retention_days    = var.kv_soft_delete_retention_days
  public_network_access_enabled = var.kv_public_network_access_enabled
  allowed_subnet_ids            = [module.networking.aca_subnet_id]
  private_endpoint_subnet_id    = module.networking.privatelink_subnet_id
  private_dns_zone_id           = module.networking.keyvault_private_dns_zone_id
  tags                          = local.tags

  depends_on = [module.networking]
}

module "postgres" {
  source                       = "../postgres"
  server_name                  = local.pg_name
  resource_group_name          = azurerm_resource_group.this.name
  location                     = var.location
  postgres_version             = var.postgres_version
  administrator_password       = random_password.db_admin.result
  sku_name                     = var.postgres_sku_name
  storage_mb                   = var.postgres_storage_mb
  backup_retention_days        = var.postgres_backup_retention_days
  geo_redundant_backup_enabled = var.postgres_geo_redundant_backup
  high_availability_enabled    = var.postgres_high_availability
  delegated_subnet_id          = module.networking.postgres_subnet_id
  private_dns_zone_id          = module.networking.postgres_private_dns_zone_id
  log_analytics_workspace_id   = module.monitoring.log_analytics_workspace_id
  tags                         = local.tags

  depends_on = [module.networking]
}

module "container_app" {
  source                         = "../container_app"
  name_prefix                    = local.name_prefix
  resource_group_name            = azurerm_resource_group.this.name
  location                       = var.location
  log_analytics_workspace_id     = module.monitoring.log_analytics_workspace_id
  infrastructure_subnet_id       = module.networking.aca_subnet_id
  internal_ingress               = var.app_internal_ingress
  user_assigned_identity_id      = module.identity.id
  registry_login_server          = module.container_registry.login_server
  image                          = local.image
  db_host                        = module.postgres.fqdn
  db_user                        = module.postgres.administrator_login
  db_name                        = module.postgres.database_name
  db_password_secret_id          = module.key_vault.db_password_secret_id
  jwt_secret_secret_id           = module.key_vault.jwt_secret_secret_id
  app_insights_connection_string = module.monitoring.app_insights_connection_string
  cpu                            = var.app_cpu
  memory                         = var.app_memory
  min_replicas                   = var.app_min_replicas
  max_replicas                   = var.app_max_replicas
  scale_concurrent_requests      = var.app_scale_concurrent_requests
  tags                           = local.tags

  depends_on = [module.container_registry, module.key_vault, module.postgres]
}
