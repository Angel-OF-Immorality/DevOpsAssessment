# --- Identity of the deployment --------------------------------------------
variable "project" {
  type        = string
  description = "Project slug used in resource names, e.g. vexar-fleet."
  default     = "vexar-fleet"
}

variable "environment" {
  type        = string
  description = "Environment name (dev/staging/prod)."
}

variable "location" {
  type        = string
  description = "Azure region, e.g. westeurope."
}

variable "tags" {
  type        = map(string)
  description = "Extra tags merged onto every resource."
  default     = {}
}

# --- Networking -------------------------------------------------------------
variable "vnet_address_space" {
  type        = string
  description = "VNet CIDR."
  default     = "10.10.0.0/16"
}

variable "aca_subnet_prefix" {
  type        = string
  description = "Container Apps subnet CIDR (Consumption envs need /23)."
  default     = "10.10.0.0/23"
}

variable "postgres_subnet_prefix" {
  type        = string
  description = "PostgreSQL delegated subnet CIDR."
  default     = "10.10.2.0/24"
}

variable "privatelink_subnet_prefix" {
  type        = string
  description = "Private-endpoints subnet CIDR."
  default     = "10.10.3.0/24"
}

# --- Monitoring -------------------------------------------------------------
variable "log_retention_days" {
  type        = number
  description = "Log Analytics retention in days."
  default     = 30
}

variable "alert_email" {
  type        = string
  description = "Optional email for the alert action group."
  default     = ""
}

# --- Container registry -----------------------------------------------------
variable "acr_sku" {
  type        = string
  description = "ACR SKU (Basic/Standard/Premium)."
  default     = "Standard"
}

variable "image_repository" {
  type        = string
  description = "Image repository name within the registry."
  default     = "vexar-fleet-ping"
}

variable "image_tag" {
  type        = string
  description = "Image tag to deploy (typically the commit SHA)."
  default     = "latest"
}

# --- Key Vault --------------------------------------------------------------
variable "kv_purge_protection_enabled" {
  type        = bool
  description = "Enable Key Vault purge protection."
  default     = false
}

variable "kv_soft_delete_retention_days" {
  type        = number
  description = "Key Vault soft-delete retention in days."
  default     = 7
}

variable "kv_public_network_access_enabled" {
  type        = bool
  description = "Whether the vault is reachable over public network."
  default     = false
}

variable "jwt_secret" {
  type        = string
  description = "Override the generated JWT secret ('' = generate one)."
  default     = ""
  sensitive   = true
}

# --- PostgreSQL -------------------------------------------------------------
variable "postgres_version" {
  type        = string
  description = "PostgreSQL major version."
  default     = "16"
}

variable "postgres_sku_name" {
  type        = string
  description = "Flexible Server SKU."
  default     = "B_Standard_B1ms"
}

variable "postgres_storage_mb" {
  type        = number
  description = "Storage in MB."
  default     = 32768
}

variable "postgres_backup_retention_days" {
  type        = number
  description = "Backup retention in days."
  default     = 7
}

variable "postgres_geo_redundant_backup" {
  type        = bool
  description = "Geo-redundant backups."
  default     = false
}

variable "postgres_high_availability" {
  type        = bool
  description = "Zone-redundant HA."
  default     = false
}

# --- Container App ----------------------------------------------------------
variable "app_internal_ingress" {
  type        = bool
  description = "If true, the app has internal-only ingress (front with a gateway/WAF)."
  default     = false
}

variable "app_cpu" {
  type        = number
  description = "vCPU per replica."
  default     = 0.5
}

variable "app_memory" {
  type        = string
  description = "Memory per replica (must pair with app_cpu, e.g. 0.5/1Gi)."
  default     = "1Gi"
}

variable "app_min_replicas" {
  type        = number
  description = "Minimum replicas (0 = scale to zero)."
  default     = 1
}

variable "app_max_replicas" {
  type        = number
  description = "Maximum replicas."
  default     = 5
}

variable "app_scale_concurrent_requests" {
  type        = number
  description = "Concurrent requests per replica that triggers scale-out."
  default     = 50
}
