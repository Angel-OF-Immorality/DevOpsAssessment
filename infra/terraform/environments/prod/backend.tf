# Remote state in Azure Storage, separate state file from dev.
#   terraform init -backend-config=backend.hcl
terraform {
  backend "azurerm" {}
}
