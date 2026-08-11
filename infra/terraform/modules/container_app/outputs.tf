output "environment_id" {
  description = "Resource ID of the Container Apps environment."
  value       = azurerm_container_app_environment.this.id
}

output "app_id" {
  description = "Resource ID of the Container App."
  value       = azurerm_container_app.this.id
}

output "fqdn" {
  description = "Public FQDN of the app ingress (null when ingress is internal)."
  value       = try(azurerm_container_app.this.ingress[0].fqdn, null)
}
