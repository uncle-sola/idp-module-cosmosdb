# Every feature: private endpoint with DNS, a database with two containers, a data role for the
# person running it and logs. Serverless, so it costs nothing while idle apart from the private
# endpoint.

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.12.0, < 6.0.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
}

data "azurerm_client_config" "current" {}

# Account names are unique across Azure
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "example" {
  name     = "rg-cosmosdb-complete-${random_string.suffix.result}"
  location = "uksouth"
}

resource "azurerm_virtual_network" "example" {
  name                = "vnet-cosmosdb-complete"
  location            = azurerm_resource_group.example.location
  resource_group_name = azurerm_resource_group.example.name
  address_space       = ["192.168.201.0/24"]
}

resource "azurerm_subnet" "private_endpoints" {
  name                 = "snet-private-endpoints"
  resource_group_name  = azurerm_resource_group.example.name
  virtual_network_name = azurerm_virtual_network.example.name
  address_prefixes     = ["192.168.201.0/27"]
}

resource "azurerm_private_dns_zone" "cosmosdb" {
  name                = "privatelink.documents.azure.com"
  resource_group_name = azurerm_resource_group.example.name
}

resource "azurerm_log_analytics_workspace" "example" {
  name                = "law-cosmosdb-complete"
  location            = azurerm_resource_group.example.location
  resource_group_name = azurerm_resource_group.example.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

module "cosmosdb" {
  source = "../../"

  name                = "cosmos-complete-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.example.name
  location            = azurerm_resource_group.example.location

  databases = {
    shop = {
      containers = {
        orders   = { partition_key_path = "/customerId" }
        sessions = { partition_key_path = "/userId", default_ttl = 3600 }
      }
    }
  }

  private_endpoint = {
    name                        = "pep-cosmosdb-complete"
    subnet_id                   = azurerm_subnet.private_endpoints.id
    private_dns_zone_ids        = [azurerm_private_dns_zone.cosmosdb.id]
    private_ip_address          = "192.168.201.4" # The first addresses Azure leaves free. Leave both out to let Azure choose
    regional_private_ip_address = "192.168.201.5"
  }

  role_assignments = {
    me = {
      role         = "Cosmos DB Built-in Data Contributor"
      principal_id = data.azurerm_client_config.current.object_id
    }
  }

  diagnostic_settings = {
    name                       = "to-log-analytics"
    log_analytics_workspace_id = azurerm_log_analytics_workspace.example.id
  }

  tags = {
    example = "complete"
  }
}

output "endpoint" {
  description = "Address of the example account."
  value       = module.cosmosdb.endpoint
}

output "private_ip_addresses" {
  description = "Private endpoint's addresses by host name."
  value       = module.cosmosdb.private_ip_addresses
}
