# Plan tests: what the module would create, and which inputs it refuses. The provider is mocked, so
# they need no Azure access and create nothing.

mock_provider "azurerm" {
  # The data roles' IDs are built from the account's ID, which a plan doesn't know otherwise
  override_resource {
    target          = azurerm_cosmosdb_account.this
    override_during = plan
    values = {
      id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-plan-test/providers/Microsoft.DocumentDB/databaseAccounts/cosmos-plan-test"
    }
  }
}

variables {
  name                = "cosmos-plan-test"
  resource_group_name = "rg-plan-test"
  location            = "uksouth"
}

# ---------- Defaults ----------

run "defaults_are_secure" {
  command = plan

  assert {
    condition     = !azurerm_cosmosdb_account.this.local_authentication_enabled
    error_message = "Entra data roles must be the only way in: no account keys."
  }
  assert {
    condition     = !azurerm_cosmosdb_account.this.access_key_metadata_writes_enabled
    error_message = "Databases and containers must only be changed through Azure Resource Manager."
  }
  assert {
    condition     = !azurerm_cosmosdb_account.this.public_network_access_enabled
    error_message = "Public access must be off by default."
  }
  assert {
    condition     = azurerm_cosmosdb_account.this.minimal_tls_version == "Tls12"
    error_message = "TLS 1.2 must be the minimum."
  }
}

run "defaults_make_a_serverless_nosql_account" {
  command = plan

  assert {
    condition     = azurerm_cosmosdb_account.this.kind == "GlobalDocumentDB" && toset([for capability in azurerm_cosmosdb_account.this.capabilities : capability.name]) == toset(["EnableServerless"])
    error_message = "The account must be serverless NoSQL."
  }
  assert {
    condition     = azurerm_cosmosdb_account.this.consistency_policy[0].consistency_level == "Session"
    error_message = "Session must be the default consistency."
  }
  assert {
    condition     = length(azurerm_cosmosdb_account.this.geo_location) == 1 && one(azurerm_cosmosdb_account.this.geo_location).location == "uksouth"
    error_message = "The account must be in its one region."
  }
  assert {
    condition     = azurerm_cosmosdb_account.this.backup[0].type == "Continuous" && azurerm_cosmosdb_account.this.backup[0].tier == "Continuous7Days"
    error_message = "Continuous backup for 7 days, the free tier, must be the default."
  }
}

run "defaults_create_only_the_account" {
  command = plan

  assert {
    condition = (
      length(azurerm_cosmosdb_sql_database.this) == 0 && length(azurerm_cosmosdb_sql_container.this) == 0 &&
      length(azurerm_cosmosdb_sql_role_assignment.this) == 0 && length(azurerm_private_endpoint.this) == 0 &&
      length(azurerm_monitor_diagnostic_setting.this) == 0
    )
    error_message = "Databases, roles, the private endpoint and the diagnostic setting must be optional."
  }
}

# ---------- Overrides ----------

run "settings_can_be_overridden" {
  command = plan

  variables {
    consistency_level             = "Strong"
    backup_tier                   = "Continuous30Days"
    public_network_access_enabled = true
  }

  assert {
    condition     = azurerm_cosmosdb_account.this.consistency_policy[0].consistency_level == "Strong" && azurerm_cosmosdb_account.this.backup[0].tier == "Continuous30Days"
    error_message = "Consistency and backup must follow the inputs."
  }
  assert {
    condition     = azurerm_cosmosdb_account.this.public_network_access_enabled && !azurerm_cosmosdb_account.this.local_authentication_enabled
    error_message = "Public access must follow the input, and keys must stay off."
  }
}

run "databases_and_containers_are_created" {
  command = plan

  variables {
    databases = {
      shop = {
        containers = {
          orders   = { partition_key_path = "/customerId" }
          sessions = { partition_key_path = "/user/id", default_ttl = 3600 }
        }
      }
      empty = {}
    }
  }

  assert {
    condition     = toset(keys(azurerm_cosmosdb_sql_database.this)) == toset(["shop", "empty"])
    error_message = "Each database must be created."
  }
  assert {
    condition     = toset(keys(azurerm_cosmosdb_sql_container.this)) == toset(["shop/orders", "shop/sessions"])
    error_message = "Each container must be created in its database."
  }
  assert {
    condition = (
      azurerm_cosmosdb_sql_container.this["shop/orders"].database_name == "shop" &&
      azurerm_cosmosdb_sql_container.this["shop/orders"].partition_key_paths == tolist(["/customerId"]) &&
      azurerm_cosmosdb_sql_container.this["shop/orders"].default_ttl == null &&
      azurerm_cosmosdb_sql_container.this["shop/orders"].partition_key_version == 2
    )
    error_message = "A container must use its own partition key, with expiry off by default."
  }
  assert {
    condition     = azurerm_cosmosdb_sql_container.this["shop/sessions"].partition_key_paths == tolist(["/user/id"]) && azurerm_cosmosdb_sql_container.this["shop/sessions"].default_ttl == 3600
    error_message = "A container must use its own partition key and expiry."
  }
}

run "roles_and_logging_are_created" {
  command = plan

  variables {
    role_assignments = {
      writer = {
        role         = "Cosmos DB Built-in Data Contributor"
        principal_id = "22222222-2222-2222-2222-222222222222"
      }
      reader = {
        role         = "Cosmos DB Built-in Data Reader"
        principal_id = "33333333-3333-3333-3333-333333333333"
      }
    }
    diagnostic_settings = {
      name                       = "logs"
      log_analytics_workspace_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/law"
    }
  }

  assert {
    condition     = endswith(azurerm_cosmosdb_sql_role_assignment.this["writer"].role_definition_id, "/databaseAccounts/cosmos-plan-test/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002")
    error_message = "Data Contributor must be the built-in role ...0002 on the account."
  }
  assert {
    condition     = endswith(azurerm_cosmosdb_sql_role_assignment.this["reader"].role_definition_id, "/sqlRoleDefinitions/00000000-0000-0000-0000-000000000001") && azurerm_cosmosdb_sql_role_assignment.this["reader"].principal_id == "33333333-3333-3333-3333-333333333333"
    error_message = "Data Reader must be the built-in role ...0001, for its own principal."
  }
  assert {
    condition     = azurerm_cosmosdb_sql_role_assignment.this["reader"].scope == azurerm_cosmosdb_account.this.id
    error_message = "Data roles must apply to the whole account."
  }
  assert {
    condition     = toset([for log in azurerm_monitor_diagnostic_setting.this[0].enabled_log : log.category]) == toset(["DataPlaneRequests", "QueryRuntimeStatistics", "ControlPlaneRequests"])
    error_message = "Data requests, queries and account changes must all be logged."
  }
}

run "private_endpoint_is_created" {
  command = plan

  variables {
    private_endpoint = {
      name                 = "pep-plan-test"
      subnet_id            = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_dns_zone_ids = ["/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/privatelink.documents.azure.com"]
    }
  }

  assert {
    condition     = azurerm_private_endpoint.this[0].private_service_connection[0].subresource_names == tolist(["Sql"]) && !azurerm_private_endpoint.this[0].private_service_connection[0].is_manual_connection
    error_message = "The endpoint must connect to the NoSQL API and be approved automatically."
  }
  assert {
    condition     = length(azurerm_private_endpoint.this[0].private_dns_zone_group) == 1
    error_message = "The endpoint's addresses must be registered in the DNS zone."
  }
  assert {
    condition     = length(azurerm_private_endpoint.this[0].ip_configuration) == 0
    error_message = "Callers who set no addresses must let Azure choose them."
  }
  assert {
    condition     = !azurerm_cosmosdb_account.this.public_network_access_enabled
    error_message = "A private endpoint must not turn public access on."
  }
}

run "the_private_addresses_can_be_fixed" {
  command = plan

  variables {
    private_endpoint = {
      name                        = "pep-plan-test"
      subnet_id                   = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address          = "10.0.1.4"
      regional_private_ip_address = "10.0.1.5"
    }
  }

  assert {
    condition = toset([for config in azurerm_private_endpoint.this[0].ip_configuration : "${config.member_name}=${config.private_ip_address}/${config.subresource_name}"]) == toset([
      "cosmos-plan-test=10.0.1.4/Sql",
      "cosmos-plan-test-uksouth=10.0.1.5/Sql",
    ])
    error_message = "The account and its region must each get their own fixed address."
  }
}

# ---------- Refused inputs ----------

run "refuses_a_name_under_3_characters" {
  command = plan
  variables {
    name = "co"
  }
  expect_failures = [var.name]
}

run "refuses_a_name_over_44_characters" {
  command = plan
  variables {
    name = "a${join("", [for i in range(44) : "b"])}"
  }
  expect_failures = [var.name]
}

run "refuses_capitals_in_the_name" {
  command = plan
  variables {
    name = "Cosmos-Plan"
  }
  expect_failures = [var.name]
}

run "refuses_a_name_ending_in_a_hyphen" {
  command = plan
  variables {
    name = "cosmos-plan-"
  }
  expect_failures = [var.name]
}

run "refuses_bounded_staleness" {
  command = plan
  variables {
    consistency_level = "BoundedStaleness"
  }
  expect_failures = [var.consistency_level]
}

run "refuses_periodic_backup" {
  command = plan
  variables {
    backup_tier = "Periodic"
  }
  expect_failures = [var.backup_tier]
}

run "refuses_a_database_name_with_a_slash" {
  command = plan
  variables {
    databases = {
      "shop/eu" = {}
    }
  }
  expect_failures = [var.databases]
}

run "refuses_a_partition_key_without_a_slash" {
  command = plan
  variables {
    databases = {
      shop = { containers = { orders = { partition_key_path = "customerId" } } }
    }
  }
  expect_failures = [var.databases]
}

run "refuses_a_zero_expiry" {
  command = plan
  variables {
    databases = {
      shop = { containers = { orders = { partition_key_path = "/customerId", default_ttl = 0 } } }
    }
  }
  expect_failures = [var.databases]
}

run "refuses_a_single_fixed_address" {
  command = plan
  variables {
    private_endpoint = {
      name               = "pep-plan-test"
      subnet_id          = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address = "10.0.1.4"
    }
  }
  expect_failures = [var.private_endpoint]
}

run "refuses_the_same_address_twice" {
  command = plan
  variables {
    private_endpoint = {
      name                        = "pep-plan-test"
      subnet_id                   = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address          = "10.0.1.4"
      regional_private_ip_address = "10.0.1.4"
    }
  }
  expect_failures = [var.private_endpoint]
}

run "refuses_a_malformed_private_address" {
  command = plan
  variables {
    private_endpoint = {
      name                        = "pep-plan-test"
      subnet_id                   = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address          = "10.0.1.4"
      regional_private_ip_address = "10.0.1"
    }
  }
  expect_failures = [var.private_endpoint]
}

run "refuses_an_azure_rbac_role" {
  command = plan
  variables {
    role_assignments = {
      team = {
        role         = "Contributor"
        principal_id = "22222222-2222-2222-2222-222222222222"
      }
    }
  }
  expect_failures = [var.role_assignments]
}

run "refuses_a_principal_that_is_not_an_object_id" {
  command = plan
  variables {
    role_assignments = {
      team = {
        role         = "Cosmos DB Built-in Data Reader"
        principal_id = "payments-team"
      }
    }
  }
  expect_failures = [var.role_assignments]
}
