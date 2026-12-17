locals {
  # Built-in Cosmos DB data roles. They are Cosmos's own roles, not Azure RBAC roles, so they are
  # assigned with sqlRoleAssignments and don't show in the portal's Access control (IAM) page
  data_role_ids = {
    "Cosmos DB Built-in Data Reader"      = "00000000-0000-0000-0000-000000000001"
    "Cosmos DB Built-in Data Contributor" = "00000000-0000-0000-0000-000000000002"
  }

  containers = merge([
    for database_name, database in var.databases : {
      for container_name, container in database.containers :
      "${database_name}/${container_name}" => merge(container, { database_name = database_name, name = container_name })
    }
  ]...)

  # Azure gives a Cosmos DB private endpoint two addresses: one for the account and one for its region
  account_member  = var.name
  regional_member = "${var.name}-${lower(replace(var.location, " ", ""))}"
}

resource "azurerm_cosmosdb_account" "this" {
  #checkov:skip=CKV_AZURE_99:Public access is off unless the caller turns it on, and data roles are still needed
  #checkov:skip=CKV_AZURE_100:Microsoft's keys encrypt the data. A customer-managed key needs a vault that outlives the account
  #checkov:skip=CKV_AZURE_140:Local sign-in is off. The check looks for local_authentication_disabled, which azurerm 5 renamed to local_authentication_enabled
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  kind       = "GlobalDocumentDB" # The NoSQL API
  offer_type = "Standard"

  # Serverless: billed per request and per GB stored, nothing when idle. It is one region only
  capabilities {
    name = "EnableServerless"
  }

  consistency_policy {
    consistency_level = var.consistency_level
  }

  geo_location {
    location          = var.location
    failover_priority = 0
  }

  # Entra data roles are the only way in: no account keys, resource tokens or connection strings
  local_authentication_enabled = false

  # Databases and containers can only be changed through Azure Resource Manager (here, Terraform),
  # not with the SDK
  access_key_metadata_writes_enabled = false

  public_network_access_enabled = var.public_network_access_enabled
  minimal_tls_version           = "Tls12"

  # Point-in-time restore of the account, or of a deleted database or container
  backup {
    type = "Continuous"
    tier = var.backup_tier
  }
}

resource "azurerm_cosmosdb_sql_database" "this" {
  for_each = var.databases

  name                = each.key
  resource_group_name = var.resource_group_name
  account_name        = azurerm_cosmosdb_account.this.name
}

resource "azurerm_cosmosdb_sql_container" "this" {
  for_each = local.containers

  name                  = each.value.name
  resource_group_name   = var.resource_group_name
  account_name          = azurerm_cosmosdb_account.this.name
  database_name         = azurerm_cosmosdb_sql_database.this[each.value.database_name].name
  partition_key_paths   = [each.value.partition_key_path]
  partition_key_kind    = "Hash"
  partition_key_version = 2 # Allows partition key values longer than 100 bytes
  default_ttl           = each.value.default_ttl
}

resource "azurerm_cosmosdb_sql_role_assignment" "this" {
  for_each = var.role_assignments

  resource_group_name = var.resource_group_name
  account_name        = azurerm_cosmosdb_account.this.name
  role_definition_id  = "${azurerm_cosmosdb_account.this.id}/sqlRoleDefinitions/${local.data_role_ids[each.value.role]}"
  principal_id        = each.value.principal_id
  scope               = azurerm_cosmosdb_account.this.id
}

resource "azurerm_private_endpoint" "this" {
  count = var.private_endpoint == null ? 0 : 1

  name                = var.private_endpoint.name
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = var.private_endpoint.name
    private_connection_resource_id = azurerm_cosmosdb_account.this.id
    subresource_names              = ["Sql"]
    is_manual_connection           = false
  }

  dynamic "ip_configuration" {
    for_each = var.private_endpoint.private_ip_address == null ? {} : {
      account  = { member = local.account_member, address = var.private_endpoint.private_ip_address }
      regional = { member = local.regional_member, address = var.private_endpoint.regional_private_ip_address }
    }

    content {
      name               = ip_configuration.key
      private_ip_address = ip_configuration.value.address
      subresource_name   = "Sql"
      member_name        = ip_configuration.value.member
    }
  }

  dynamic "private_dns_zone_group" {
    for_each = length(var.private_endpoint.private_dns_zone_ids) > 0 ? [1] : []

    content {
      name                 = "default"
      private_dns_zone_ids = var.private_endpoint.private_dns_zone_ids
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  count = var.diagnostic_settings == null ? 0 : 1

  name                           = var.diagnostic_settings.name
  target_resource_id             = azurerm_cosmosdb_account.this.id
  log_analytics_workspace_id     = var.diagnostic_settings.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated" # One table per category, e.g. CDBDataPlaneRequests

  dynamic "enabled_log" {
    for_each = toset(["DataPlaneRequests", "QueryRuntimeStatistics", "ControlPlaneRequests"])

    content {
      category = enabled_log.value
    }
  }
}
