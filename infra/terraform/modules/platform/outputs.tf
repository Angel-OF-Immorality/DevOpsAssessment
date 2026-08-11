output "resource_group_name" {
  description = "Resource group holding all environment resources."
  value       = azurerm_resource_group.this.name
}

output "app_fqdn" {
  description = "Public FQDN of the Container App (null when internal ingress)."
  value       = module.container_app.fqdn
}

output "app_url" {
  description = "Public URL of the service (null when internal ingress)."
  value       = module.container_app.fqdn == null ? null : "https://${module.container_app.fqdn}"
}

output "acr_login_server" {
  description = "Registry login server for CI image pushes."
  value       = module.container_registry.login_server
}

output "key_vault_uri" {
  description = "Key Vault URI."
  value       = module.key_vault.uri
}

output "postgres_fqdn" {
  description = "Private FQDN of the PostgreSQL server."
  value       = module.postgres.fqdn
}

output "workload_identity_client_id" {
  description = "Client ID of the workload managed identity."
  value       = module.identity.client_id
}
