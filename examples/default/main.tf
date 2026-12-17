# The smallest configuration: no public access and no private endpoint, so nothing can reach the
# account until you add one or the other. No databases either. Serverless, so it costs nothing while
# idle.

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

# Account names are unique across Azure
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "example" {
  name     = "rg-cosmosdb-default-${random_string.suffix.result}"
  location = "uksouth"
}

module "cosmosdb" {
  source = "../../"

  name                = "cosmos-default-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.example.name
  location            = azurerm_resource_group.example.location
}

output "endpoint" {
  description = "Address of the example account."
  value       = module.cosmosdb.endpoint
}
