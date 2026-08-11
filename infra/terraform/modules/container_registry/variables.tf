variable "registry_name" {
  type        = string
  description = "Globally-unique ACR name (alphanumeric only, 5-50 chars)."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group to create the registry in."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "sku" {
  type        = string
  description = "ACR SKU. Premium is required for private endpoints / geo-replication."
  default     = "Standard"
}

variable "public_network_access_enabled" {
  type        = bool
  description = "Whether the registry is reachable over public network."
  default     = true
}

variable "pull_principal_id" {
  type        = string
  description = "Principal ID granted AcrPull (the workload's managed identity)."
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to all resources."
  default     = {}
}
