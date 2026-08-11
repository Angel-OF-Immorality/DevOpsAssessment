# Prod environment. Resilient + hardened: zone-redundant DB with geo-backup,
# purge-protected Key Vault, multiple always-on replicas, longer log retention.
# Same modules as dev — only the inputs differ.
module "platform" {
  source = "../../modules/platform"

  project     = "vexar-fleet"
  environment = "prod"
  location    = var.location

  # Networking (distinct address space from dev to allow future peering).
  vnet_address_space        = "10.20.0.0/16"
  aca_subnet_prefix         = "10.20.0.0/23"
  postgres_subnet_prefix    = "10.20.2.0/24"
  privatelink_subnet_prefix = "10.20.3.0/24"

  # Monitoring (longer retention for prod).
  log_retention_days = 90
  alert_email        = var.alert_email

  # Registry + image. Premium enables private endpoints / geo-replication.
  acr_sku          = "Premium"
  image_repository = "vexar-fleet-ping"
  image_tag        = var.image_tag

  # Key Vault (hardened for prod).
  kv_purge_protection_enabled      = true
  kv_soft_delete_retention_days    = 90
  kv_public_network_access_enabled = false

  # PostgreSQL (general-purpose, zone-redundant HA, geo-backup).
  postgres_sku_name              = "GP_Standard_D2ds_v5"
  postgres_storage_mb            = 131072
  postgres_backup_retention_days = 35
  postgres_geo_redundant_backup  = true
  postgres_high_availability     = true

  # Container App (always-on, headroom to scale).
  app_cpu                       = 1.0
  app_memory                    = "2Gi"
  app_min_replicas              = 2
  app_max_replicas              = 10
  app_scale_concurrent_requests = 80

  tags = {
    cost_center = "engineering"
  }
}
