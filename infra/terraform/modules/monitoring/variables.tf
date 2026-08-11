variable "name_prefix" {
  type        = string
  description = "Prefix for resource names."
}

variable "environment" {
  type        = string
  description = "Environment name (dev/prod), used for the short action-group name."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group to create monitoring resources in."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "log_retention_days" {
  type        = number
  description = "Log Analytics retention in days."
  default     = 30
}

variable "alert_email" {
  type        = string
  description = "Optional email for the alert action group ('' to disable)."
  default     = ""
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to all resources."
  default     = {}
}
