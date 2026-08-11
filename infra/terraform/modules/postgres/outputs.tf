output "fqdn" {
  description = "Private FQDN of the PostgreSQL server (the app's DB_HOST)."
  value       = azurerm_postgresql_flexible_server.this.fqdn
}

output "server_name" {
  description = "Flexible server name."
  value       = azurerm_postgresql_flexible_server.this.name
}

output "database_name" {
  description = "Application database name."
  value       = azurerm_postgresql_flexible_server_database.app.name
}

output "administrator_login" {
  description = "Admin login name (the app's DB_USER)."
  value       = azurerm_postgresql_flexible_server.this.administrator_login
}
