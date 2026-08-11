variable "server_name" {
  type        = string
  description = "Globally-unique flexible server name (lowercase alphanumeric + hyphens)."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group to create the server in."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "postgres_version" {
  type        = string
  description = "PostgreSQL major version."
  default     = "16"
}

variable "administrator_login" {
  type        = string
  description = "Admin login name."
  default     = "vexaradmin"
}

variable "administrator_password" {
  type        = string
  description = "Admin password (generated upstream, also stored in Key Vault)."
  sensitive   = true
}

variable "sku_name" {
  type        = string
  description = "Flexible Server SKU, e.g. B_Standard_B1ms (dev) or GP_Standard_D2ds_v5 (prod)."
}

variable "storage_mb" {
  type        = number
  description = "Storage size in MB."
  default     = 32768
}

variable "backup_retention_days" {
  type        = number
  description = "Backup retention in days (7-35)."
  default     = 7
}

variable "geo_redundant_backup_enabled" {
  type        = bool
  description = "Enable geo-redundant backups (recommended for prod)."
  default     = false
}

variable "high_availability_enabled" {
  type        = bool
  description = "Enable zone-redundant HA (recommended for prod)."
  default     = false
}

variable "database_name" {
  type        = string
  description = "Application database name."
  default     = "vexar_fleet"
}

variable "delegated_subnet_id" {
  type        = string
  description = "Delegated subnet ID for private access."
}

variable "private_dns_zone_id" {
  type        = string
  description = "Private DNS zone ID for the server FQDN."
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Log Analytics workspace for diagnostic settings."
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to all resources."
  default     = {}
}
