output "id" {
  description = "Resource ID of the Cosmos DB account."
  value       = azurerm_cosmosdb_account.this.id
}

output "name" {
  description = "Name of the Cosmos DB account."
  value       = azurerm_cosmosdb_account.this.name
}

output "endpoint" {
  description = "Address applications use to reach the account, e.g. https://example.documents.azure.com:443/."
  value       = azurerm_cosmosdb_account.this.endpoint
}

output "private_ip_addresses" {
  description = "Private endpoint's addresses by host name, e.g. { \"example.documents.azure.com\" = \"10.0.1.4\", \"example-uksouth.documents.azure.com\" = \"10.0.1.5\" }. Empty if there is no private endpoint."
  value = var.private_endpoint == null ? {} : merge(
    { for config in azurerm_private_endpoint.this[0].custom_dns_configs : config.fqdn => config.ip_addresses[0] },
    merge(flatten([
      for zone in azurerm_private_endpoint.this[0].private_dns_zone_configs : [
        for record in zone.record_sets : { (replace(trimsuffix(record.fqdn, "."), ".privatelink.", ".")) = record.ip_addresses[0] }
      ]
    ])...)
  )
}
