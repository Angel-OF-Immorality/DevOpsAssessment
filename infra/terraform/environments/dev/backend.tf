# Remote state in Azure Storage, one state file per environment. Backend values
# are supplied at init time so the code stays environment-agnostic:
#
#   terraform init -backend-config=backend.hcl
#
# See backend.hcl.example for the expected keys. Use -backend=false for a local
# syntax check (terraform validate).
terraform {
  backend "azurerm" {}
}
