variable "name_prefix" {
  type        = string
  description = "Prefix for resource names."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group to create the app in."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Log Analytics workspace for the Container Apps environment."
}

variable "infrastructure_subnet_id" {
  type        = string
  description = "Delegated subnet for the Container Apps environment."
}

variable "internal_ingress" {
  type        = bool
  description = "If true, ingress is internal-only (no public FQDN)."
  default     = false
}

variable "user_assigned_identity_id" {
  type        = string
  description = "User-assigned managed identity resource ID."
}

variable "registry_login_server" {
  type        = string
  description = "ACR login server for image pulls."
}

variable "image" {
  type        = string
  description = "Fully-qualified container image, e.g. acr.azurecr.io/vexar-fleet-ping:<sha>."
}

variable "container_port" {
  type        = number
  description = "Port the app listens on."
  default     = 3000
}

variable "db_host" {
  type        = string
  description = "PostgreSQL FQDN."
}

variable "db_user" {
  type        = string
  description = "Database user."
}

variable "db_name" {
  type        = string
  description = "Database name."
}

variable "db_password_secret_id" {
  type        = string
  description = "Key Vault versionless secret ID for the DB password."
}

variable "jwt_secret_secret_id" {
  type        = string
  description = "Key Vault versionless secret ID for the JWT secret."
}

variable "app_insights_connection_string" {
  type        = string
  description = "Application Insights connection string."
  sensitive   = true
}

variable "cpu" {
  type        = number
  description = "vCPU per replica (e.g. 0.5)."
  default     = 0.5
}

variable "memory" {
  type        = string
  description = "Memory per replica (e.g. 1Gi). Must pair with cpu per ACA rules."
  default     = "1Gi"
}

variable "min_replicas" {
  type        = number
  description = "Minimum replicas (0 allows scale-to-zero)."
  default     = 1
}

variable "max_replicas" {
  type        = number
  description = "Maximum replicas."
  default     = 5
}

variable "scale_concurrent_requests" {
  type        = number
  description = "Concurrent requests per replica that triggers scale-out."
  default     = 50
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to all resources."
  default     = {}
}
