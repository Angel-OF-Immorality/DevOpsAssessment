output "id" {
  description = "Resource ID of the Key Vault."
  value       = azurerm_key_vault.this.id
}

output "uri" {
  description = "Vault URI."
  value       = azurerm_key_vault.this.vault_uri
}

# Versionless IDs so the Container App always resolves the current secret value
# (supports rotation without a redeploy).
output "db_password_secret_id" {
  description = "Versionless secret ID for the DB password."
  value       = azurerm_key_vault_secret.db_password.versionless_id
}

output "jwt_secret_secret_id" {
  description = "Versionless secret ID for the JWT secret."
  value       = azurerm_key_vault_secret.jwt_secret.versionless_id
}
