variable "name_prefix" {
  type        = string
  description = "Prefix for resource names, e.g. vexar-fleet-dev."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group to create network resources in."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "vnet_address_space" {
  type        = string
  description = "CIDR for the VNet, e.g. 10.10.0.0/16."
}

variable "aca_subnet_prefix" {
  type        = string
  description = "CIDR for the Container Apps subnet (Consumption envs need /23)."
}

variable "postgres_subnet_prefix" {
  type        = string
  description = "CIDR for the delegated PostgreSQL subnet."
}

variable "privatelink_subnet_prefix" {
  type        = string
  description = "CIDR for the private-endpoints subnet."
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to all resources."
  default     = {}
}
