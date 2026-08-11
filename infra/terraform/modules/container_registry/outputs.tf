output "id" {
  description = "Resource ID of the container registry."
  value       = azurerm_container_registry.this.id
}

output "login_server" {
  description = "Login server hostname, e.g. acrxxxx.azurecr.io."
  value       = azurerm_container_registry.this.login_server
}

output "name" {
  description = "Registry name."
  value       = azurerm_container_registry.this.name
}
