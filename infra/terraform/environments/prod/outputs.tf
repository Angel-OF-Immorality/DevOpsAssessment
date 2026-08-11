output "app_url" {
  description = "Public URL of the service."
  value       = module.platform.app_url
}

output "resource_group_name" {
  description = "Resource group for the prod environment."
  value       = module.platform.resource_group_name
}

output "acr_login_server" {
  description = "Registry login server (for CI image pushes)."
  value       = module.platform.acr_login_server
}

output "key_vault_uri" {
  description = "Key Vault URI."
  value       = module.platform.key_vault_uri
}

output "postgres_fqdn" {
  description = "Private FQDN of the PostgreSQL server."
  value       = module.platform.postgres_fqdn
}
