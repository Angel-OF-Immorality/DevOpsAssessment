output "vnet_id" {
  description = "Resource ID of the VNet."
  value       = azurerm_virtual_network.this.id
}

output "aca_subnet_id" {
  description = "Subnet ID for the Container Apps environment."
  value       = azurerm_subnet.aca.id
}

output "postgres_subnet_id" {
  description = "Delegated subnet ID for PostgreSQL Flexible Server."
  value       = azurerm_subnet.postgres.id
}

output "privatelink_subnet_id" {
  description = "Subnet ID for private endpoints."
  value       = azurerm_subnet.privatelink.id
}

output "postgres_private_dns_zone_id" {
  description = "Private DNS zone ID for PostgreSQL."
  value       = azurerm_private_dns_zone.postgres.id
}

output "keyvault_private_dns_zone_id" {
  description = "Private DNS zone ID for Key Vault."
  value       = azurerm_private_dns_zone.keyvault.id
}

# Exposed so dependent modules can wait on the DNS links being in place.
output "dns_link_ids" {
  description = "Private DNS zone VNet link IDs (for explicit ordering)."
  value = [
    azurerm_private_dns_zone_virtual_network_link.postgres.id,
    azurerm_private_dns_zone_virtual_network_link.keyvault.id,
  ]
}
