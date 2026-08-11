# Dev environment. Sized for cost: burstable DB, no HA/geo-backup, small app.
# The heavy lifting lives in modules/platform; this file just states dev's shape.
module "platform" {
  source = "../../modules/platform"

  project     = "vexar-fleet"
  environment = "dev"
  location    = var.location

  # Networking (dev address space).
  vnet_address_space        = "10.10.0.0/16"
  aca_subnet_prefix         = "10.10.0.0/23"
  postgres_subnet_prefix    = "10.10.2.0/24"
  privatelink_subnet_prefix = "10.10.3.0/24"

  # Monitoring.
  log_retention_days = 30
  alert_email        = var.alert_email

  # Registry + image.
  acr_sku          = "Standard"
  image_repository = "vexar-fleet-ping"
  image_tag        = var.image_tag

  # Key Vault (lighter for dev).
  kv_purge_protection_enabled      = false
  kv_soft_delete_retention_days    = 7
  kv_public_network_access_enabled = false

  # PostgreSQL (burstable, single instance).
  postgres_sku_name              = "B_Standard_B1ms"
  postgres_storage_mb            = 32768
  postgres_backup_retention_days = 7
  postgres_geo_redundant_backup  = false
  postgres_high_availability     = false

  # Container App (small, scale to a few replicas).
  app_cpu                       = 0.5
  app_memory                    = "1Gi"
  app_min_replicas              = 1
  app_max_replicas              = 3
  app_scale_concurrent_requests = 50

  tags = {
    cost_center = "engineering"
  }
}
