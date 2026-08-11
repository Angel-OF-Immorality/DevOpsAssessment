variable "key_vault_name" {
  type        = string
  description = "Globally-unique Key Vault name (3-24 chars, alphanumeric + hyphens)."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group to create the vault in."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "app_principal_id" {
  type        = string
  description = "Principal ID of the workload identity granted Secrets User."
}

variable "db_password" {
  type        = string
  description = "PostgreSQL admin password to store."
  sensitive   = true
}

variable "jwt_secret" {
  type        = string
  description = "JWT signing secret to store."
  sensitive   = true
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Log Analytics workspace for diagnostic settings."
}

variable "purge_protection_enabled" {
  type        = bool
  description = "Enable purge protection (recommended for prod)."
  default     = false
}

variable "soft_delete_retention_days" {
  type        = number
  description = "Soft-delete retention window in days."
  default     = 7
}

variable "public_network_access_enabled" {
  type        = bool
  description = "Whether the vault is reachable over public network."
  default     = false
}

variable "allowed_ip_rules" {
  type        = list(string)
  description = "Optional public IP allow-list (e.g. CI egress) for the network ACL."
  default     = []
}

variable "allowed_subnet_ids" {
  type        = list(string)
  description = "Subnet IDs allowed by the network ACL (service endpoints)."
  default     = []
}

variable "private_endpoint_subnet_id" {
  type        = string
  description = "Subnet for the Key Vault private endpoint (null to skip)."
  default     = null
}

variable "private_dns_zone_id" {
  type        = string
  description = "Private DNS zone ID for vault name resolution (used with the PE)."
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to all resources."
  default     = {}
}
