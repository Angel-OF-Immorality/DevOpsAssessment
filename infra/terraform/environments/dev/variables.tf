variable "subscription_id" {
  type        = string
  description = "Target Azure subscription ID for the dev environment."
}

variable "location" {
  type        = string
  description = "Azure region."
  default     = "westeurope"
}

variable "image_tag" {
  type        = string
  description = "Container image tag to deploy (typically the commit SHA)."
  default     = "latest"
}

variable "alert_email" {
  type        = string
  description = "Optional email for alerts."
  default     = ""
}
