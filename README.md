# idp-module-cosmosdb

A reusable Terraform module that creates an Azure Cosmos DB for NoSQL account, serverless, with secure
defaults. It is part of the IDP self-service platform, and works on its own too.

It creates the account, its databases and containers and, if you ask for them, a private endpoint,
data roles and logging. It doesn't create items: those are data, which the account's users manage
themselves.

## Defaults

| Setting | Default | Can you change it? |
|---|---|---|
| API | NoSQL | No |
| Capacity | Serverless: billed per request and per GB, nothing while idle | No |
| Sign-in | Entra data roles only. Account keys, resource tokens and connection strings don't work | No |
| Databases and containers | Only changed through Azure Resource Manager, not with the SDK | No |
| Public network access | Off | Yes, with `public_network_access_enabled` |
| Minimum TLS | 1.2 | No |
| Consistency | Session | Yes, with `consistency_level` |
| Backup | Continuous, restorable to any point in the last 7 days (free) | Yes, 30 days with `backup_tier` (charged) |

## Usage

```hcl
module "cosmosdb" {
  source = "git::https://github.com/uncle-sola/idp-module-cosmosdb.git?ref=v1.0.0"

  name                = "dev-idp-uks-cosmos-payments"
  resource_group_name = "dev-idp-uks-rg-payments"
  location            = "uksouth"

  databases = {
    payments = {
      containers = {
        orders = { partition_key_path = "/customerId" }
      }
    }
  }

  private_endpoint = {
    name                 = "dev-idp-uks-pep-payments-cosmos"
    subnet_id            = var.subnet_id
    private_dns_zone_ids = [var.cosmosdb_dns_zone_id]
  }

  role_assignments = {
    payments_api = {
      role         = "Cosmos DB Built-in Data Contributor"
      principal_id = var.payments_api_principal_id
    }
  }
}
```

Pin `ref` to a release. See [examples/default](examples/default) for the smallest configuration and
[examples/complete](examples/complete) for every feature.

### Good to know

- **Terraform reads the account keys.** The azurerm provider asks Azure for the account's keys,
  read-only keys and connection strings every time it reads the account, and fails if it is refused.
  So whoever runs a plan, even a read-only one, needs
  `Microsoft.DocumentDB/databaseAccounts/listKeys/action`, `.../readonlykeys/action` and
  `.../listConnectionStrings/action` as well as Reader. The keys don't work, because local sign-in is
  off, but they are saved in the Terraform state.
- **Data roles aren't Azure roles.** Cosmos DB has its own role assignments for data. They apply to
  the whole account, don't show on the portal's Access control (IAM) page, and are listed with
  `az cosmosdb sql role assignment list`. Creating them needs
  `Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments/write`, not
  `Microsoft.Authorization/roleAssignments/write`.
- **The private endpoint has two addresses**, one for `<name>.documents.azure.com` and one for
  `<name>-<region>.documents.azure.com`. SDKs connect to the first and are then sent to the second, so
  both must resolve privately. If you fix the addresses, give both.
- **Changing a name or partition key deletes data.** Renaming a database or container, or changing a
  container's `partition_key_path`, makes Terraform delete it and create an empty one.
- **Restoring:** a deleted account, database or container can be restored within the backup period
  with `az cosmosdb restore` or `az cosmosdb sql database restore`. The restored account is new; import
  it or point Terraform at it.
- **Serverless limits:** one region, and up to 1 TB per container. Serverless can't be switched to
  provisioned throughput in place.
- **Permissions:** whoever runs Terraform needs to create Cosmos DB accounts, databases, containers
  and data role assignments in the resource group. Creating an account doesn't give them access to its
  data.
- **Names are global:** a plan can't tell that someone else is using a name. The apply fails if so.
- **Tools must sign in with Entra.** The Azure portal's Data Explorer needs public access, so use an
  SDK or the VS Code extension over the private network instead.

## Running it locally

`scripts/tf.sh` runs the examples and tests with your own `az login`:

```bash
./scripts/tf.sh validate                  # formatting, the module and both examples
./scripts/tf.sh test                      # plan tests, no Azure needed
EXAMPLE=complete ./scripts/tf.sh plan     # plan an example
EXAMPLE=complete ./scripts/tf.sh apply    # shows the saved plan and asks first
EXAMPLE=complete ./scripts/tf.sh destroy-non-protected   # keep the account and its data, destroy the rest
EXAMPLE=complete ./scripts/tf.sh destroy                 # destroy everything, data included
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to change the module and how releases work.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.12.0, < 6.0.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.12.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azurerm_cosmosdb_account.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cosmosdb_account) | resource |
| [azurerm_cosmosdb_sql_container.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cosmosdb_sql_container) | resource |
| [azurerm_cosmosdb_sql_database.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cosmosdb_sql_database) | resource |
| [azurerm_cosmosdb_sql_role_assignment.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cosmosdb_sql_role_assignment) | resource |
| [azurerm_monitor_diagnostic_setting.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_private_endpoint.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_location"></a> [location](#input\_location) | Azure region, e.g. uksouth. A serverless account is in one region only. | `string` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Name of the Cosmos DB account. Names are unique across the whole of Azure. | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Name of the existing resource group to create the account in. | `string` | n/a | yes |
| <a name="input_backup_tier"></a> [backup\_tier](#input\_backup\_tier) | How far back the account can be restored to: Continuous7Days (free) or Continuous30Days (charged per GB). A deleted account, database or container can be restored within this time. | `string` | `"Continuous7Days"` | no |
| <a name="input_consistency_level"></a> [consistency\_level](#input\_consistency\_level) | Default consistency for reads: Session (each client reads its own writes, the usual choice), Eventual, ConsistentPrefix or Strong. | `string` | `"Session"` | no |
| <a name="input_databases"></a> [databases](#input\_databases) | Databases and their containers. The map keys are the names, and changing one deletes the database<br/>or container and everything in it.<br/><br/>- `containers` - map of container name to:<br/>  - `partition_key_path` - the property that spreads items across partitions, e.g. `/customerId`.<br/>    It can't be changed later without recreating the container.<br/>  - `default_ttl` - seconds after which items expire. -1 lets each item set its own expiry, with<br/>    none by default. null (the default) turns expiry off. | <pre>map(object({<br/>    containers = optional(map(object({<br/>      partition_key_path = string<br/>      default_ttl        = optional(number)<br/>    })), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_diagnostic_settings"></a> [diagnostic\_settings](#input\_diagnostic\_settings) | Where to send a log of data requests, queries and account changes, or null for nowhere. Logs go<br/>to their own tables, e.g. CDBDataPlaneRequests.<br/><br/>- `name` - name of the diagnostic setting.<br/>- `log_analytics_workspace_id` - workspace to send them to. | <pre>object({<br/>    name                       = string<br/>    log_analytics_workspace_id = string<br/>  })</pre> | `null` | no |
| <a name="input_private_endpoint"></a> [private\_endpoint](#input\_private\_endpoint) | Private endpoint for the account, or null for none. It has two addresses: one for the account<br/>(`<name>.documents.azure.com`) and one for its region (`<name>-<region>.documents.azure.com`).<br/><br/>- `name` - name of the private endpoint.<br/>- `subnet_id` - subnet to create it in.<br/>- `private_dns_zone_ids` - privatelink.documents.azure.com zones to register both addresses in.<br/>- `private_ip_address` and `regional_private_ip_address` - fixed addresses in the subnet for the<br/>  account and its region, or both null to let Azure choose. Changing them recreates the endpoint,<br/>  not the account. If any endpoint in a subnet has a fixed address, give them all one, so that<br/>  Azure can't choose an address you have reserved. | <pre>object({<br/>    name                        = string<br/>    subnet_id                   = string<br/>    private_dns_zone_ids        = optional(list(string), [])<br/>    private_ip_address          = optional(string)<br/>    regional_private_ip_address = optional(string)<br/>  })</pre> | `null` | no |
| <a name="input_public_network_access_enabled"></a> [public\_network\_access\_enabled](#input\_public\_network\_access\_enabled) | Whether the account can be reached from the internet, by anyone with a data role on it. Leave it off and use private\_endpoint where you can. | `bool` | `false` | no |
| <a name="input_role_assignments"></a> [role\_assignments](#input\_role\_assignments) | Who can read and write the account's data. The map key is a name you choose and must not change<br/>later, because it identifies the assignment. These are Cosmos DB data roles, which apply to every<br/>database and container in the account.<br/><br/>- `role` - Cosmos DB Built-in Data Reader or Cosmos DB Built-in Data Contributor.<br/>- `principal_id` - object ID of the user, group or service principal in Entra ID. | <pre>map(object({<br/>    role         = string<br/>    principal_id = string<br/>  }))</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags for the account and its private endpoint. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_endpoint"></a> [endpoint](#output\_endpoint) | Address applications use to reach the account, e.g. https://example.documents.azure.com:443/. |
| <a name="output_id"></a> [id](#output\_id) | Resource ID of the Cosmos DB account. |
| <a name="output_name"></a> [name](#output\_name) | Name of the Cosmos DB account. |
| <a name="output_private_ip_addresses"></a> [private\_ip\_addresses](#output\_private\_ip\_addresses) | Private endpoint's addresses by host name, e.g. { "example.documents.azure.com" = "10.0.1.4", "example-uksouth.documents.azure.com" = "10.0.1.5" }. Empty if there is no private endpoint. |
<!-- END_TF_DOCS -->
