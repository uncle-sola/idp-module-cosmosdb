# ---------- Required ----------

variable "name" {
  description = "Name of the Cosmos DB account. Names are unique across the whole of Azure."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,42}[a-z0-9]$", var.name))
    error_message = "name must be 3-44 characters: lower-case letters, digits and hyphens, starting and ending with a letter or digit."
  }
}

variable "resource_group_name" {
  description = "Name of the existing resource group to create the account in."
  type        = string
  nullable    = false
}

variable "location" {
  description = "Azure region, e.g. uksouth. A serverless account is in one region only."
  type        = string
  nullable    = false
}

# ---------- Account settings ----------

variable "consistency_level" {
  description = "Default consistency for reads: Session (each client reads its own writes, the usual choice), Eventual, ConsistentPrefix or Strong."
  type        = string
  default     = "Session"
  nullable    = false

  validation {
    condition     = contains(["Session", "Eventual", "ConsistentPrefix", "Strong"], var.consistency_level)
    error_message = "consistency_level must be Session, Eventual, ConsistentPrefix or Strong."
  }
}

variable "backup_tier" {
  description = "How far back the account can be restored to: Continuous7Days (free) or Continuous30Days (charged per GB). A deleted account, database or container can be restored within this time."
  type        = string
  default     = "Continuous7Days"
  nullable    = false

  validation {
    condition     = contains(["Continuous7Days", "Continuous30Days"], var.backup_tier)
    error_message = "backup_tier must be Continuous7Days or Continuous30Days."
  }
}

variable "tags" {
  description = "Tags for the account and its private endpoint."
  type        = map(string)
  default     = {}
}

# ---------- Data ----------

variable "databases" {
  description = <<-EOT
    Databases and their containers. The map keys are the names, and changing one deletes the database
    or container and everything in it.

    - `containers` - map of container name to:
      - `partition_key_path` - the property that spreads items across partitions, e.g. `/customerId`.
        It can't be changed later without recreating the container.
      - `default_ttl` - seconds after which items expire. -1 lets each item set its own expiry, with
        none by default. null (the default) turns expiry off.
  EOT
  type = map(object({
    containers = optional(map(object({
      partition_key_path = string
      default_ttl        = optional(number)
    })), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue(concat(
      [for name in keys(var.databases) : can(regex("^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$", name))],
      flatten([for database in values(var.databases) : [for name in keys(database.containers) : can(regex("^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$", name))]])
    ))
    error_message = "Database and container names must be 1-63 characters: letters, digits, hyphens, underscores and dots, starting with a letter or digit."
  }

  validation {
    condition = alltrue(flatten([
      for database in values(var.databases) : [
        for container in values(database.containers) : can(regex("^(/[A-Za-z0-9_-]+){1,8}$", container.partition_key_path))
      ]
    ]))
    error_message = "partition_key_path must be a property path such as /customerId or /address/city."
  }

  validation {
    condition = alltrue(flatten([
      for database in values(var.databases) : [
        for container in values(database.containers) :
        container.default_ttl == null ? true : try(container.default_ttl == -1 || (container.default_ttl >= 1 && container.default_ttl <= 2147483647 && floor(container.default_ttl) == container.default_ttl), false)
      ]
    ]))
    error_message = "default_ttl must be null (no expiry), -1 (items choose) or a whole number of seconds from 1 to 2147483647."
  }
}

# ---------- Network ----------

variable "public_network_access_enabled" {
  description = "Whether the account can be reached from the internet, by anyone with a data role on it. Leave it off and use private_endpoint where you can."
  type        = bool
  default     = false
  nullable    = false
}

variable "private_endpoint" {
  description = <<-EOT
    Private endpoint for the account, or null for none. It has two addresses: one for the account
    (`<name>.documents.azure.com`) and one for its region (`<name>-<region>.documents.azure.com`).

    - `name` - name of the private endpoint.
    - `subnet_id` - subnet to create it in.
    - `private_dns_zone_ids` - privatelink.documents.azure.com zones to register both addresses in.
    - `private_ip_address` and `regional_private_ip_address` - fixed addresses in the subnet for the
      account and its region, or both null to let Azure choose. Changing them recreates the endpoint,
      not the account. If any endpoint in a subnet has a fixed address, give them all one, so that
      Azure can't choose an address you have reserved.
  EOT
  type = object({
    name                        = string
    subnet_id                   = string
    private_dns_zone_ids        = optional(list(string), [])
    private_ip_address          = optional(string)
    regional_private_ip_address = optional(string)
  })
  default = null

  validation {
    condition = alltrue([
      for address in [try(var.private_endpoint.private_ip_address, null), try(var.private_endpoint.regional_private_ip_address, null)] :
      address == null || can(cidrnetmask("${address}/32"))
    ])
    error_message = "private_endpoint.private_ip_address and regional_private_ip_address must be IPv4 addresses, e.g. 10.0.1.4."
  }

  validation {
    condition     = (try(var.private_endpoint.private_ip_address, null) == null) == (try(var.private_endpoint.regional_private_ip_address, null) == null)
    error_message = "Give both private_endpoint.private_ip_address and regional_private_ip_address, or neither."
  }

  validation {
    condition     = try(var.private_endpoint.private_ip_address, null) == null || try(var.private_endpoint.private_ip_address != var.private_endpoint.regional_private_ip_address, true)
    error_message = "private_endpoint.private_ip_address and regional_private_ip_address must be different addresses."
  }
}

# ---------- Access ----------

variable "role_assignments" {
  description = <<-EOT
    Who can read and write the account's data. The map key is a name you choose and must not change
    later, because it identifies the assignment. These are Cosmos DB data roles, which apply to every
    database and container in the account.

    - `role` - Cosmos DB Built-in Data Reader or Cosmos DB Built-in Data Contributor.
    - `principal_id` - object ID of the user, group or service principal in Entra ID.
  EOT
  type = map(object({
    role         = string
    principal_id = string
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for assignment in values(var.role_assignments) : contains(["Cosmos DB Built-in Data Reader", "Cosmos DB Built-in Data Contributor"], assignment.role)])
    error_message = "role must be Cosmos DB Built-in Data Reader or Cosmos DB Built-in Data Contributor."
  }

  validation {
    condition = alltrue([
      for assignment in values(var.role_assignments) :
      can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", assignment.principal_id))
    ])
    error_message = "principal_id must be an Entra object ID (a GUID)."
  }
}

# ---------- Logging ----------

variable "diagnostic_settings" {
  description = <<-EOT
    Where to send a log of data requests, queries and account changes, or null for nowhere. Logs go
    to their own tables, e.g. CDBDataPlaneRequests.

    - `name` - name of the diagnostic setting.
    - `log_analytics_workspace_id` - workspace to send them to.
  EOT
  type = object({
    name                       = string
    log_analytics_workspace_id = string
  })
  default = null
}
