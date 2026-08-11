terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.20"
    }
  }
}

# One user-assigned managed identity for the workload. It is granted AcrPull on
# the registry and Key Vault Secrets User on the vault (role assignments live in
# those modules, keeping each grant next to the resource it targets). No client
# secrets exist anywhere.
resource "azurerm_user_assigned_identity" "this" {
  name                = "id-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}
