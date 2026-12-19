## ===========================================================
## Acmebot Variables
## ===========================================================

variable "environment" {
  type        = string
  description = "Environment identifier (e.g., dev, test, prod)."
  default     = "prod"
}

variable "location" {
  type        = string
  description = "The Azure region to deploy the resources (e.g., 'westeurope', 'eastus')."
  default     = "westeurope"
}

variable "existing_vnet_name" {
  type        = string
  description = "Name of the existing Virtual Network the Function App integrates with."
}

variable "existing_vnet_rg" {
  type        = string
  description = "Resource Group of the existing Virtual Network."
}

variable "integration_subnet_cidr" {
  type        = list(string)
  description = "Address prefix for the App Service VNet-integration subnet. Must not overlap other subnets in the existing VNet."
  default     = ["10.0.1.0/27"]
}

variable "endpoints_subnet_cidr" {
  type        = list(string)
  description = "Address prefix for the Private Endpoints subnet. Must not overlap other subnets in the existing VNet."
  default     = ["10.0.2.0/27"]
}

variable "private_dns_zone_ids" {
  type        = map(string)
  description = "Map of Private DNS Zone resource IDs for Private Endpoint integration. Keys required: blob, table, queue, file, vault, sites."
  # Example:
  # {
  #   blob  = "/subscriptions/xxx/resourceGroups/xxx/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"
  #   vault = "/subscriptions/xxx/resourceGroups/xxx/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
  #   sites = "/subscriptions/xxx/resourceGroups/xxx/providers/Microsoft.Network/privateDnsZones/privatelink.azurewebsites.net"
  # }
}

variable "dns_zone_id" {
  type        = string
  description = "The full Azure Resource ID of the public DNS Zone where the ACME TXT records will be created."
}

variable "acme_contact_email" {
  type        = string
  description = "The email address registered with Let's Encrypt for expiry notifications."
}

variable "app_service_sku" {
  description = "App Service Plan SKU. P1v3 or higher recommended for production (B1 is not production-grade per CKV_AZURE_211)."
  type        = string
  default     = "P1v3"
}

variable "app_service_worker_count" {
  description = "Number of App Service Plan workers. Minimum 3 recommended for production SLA (CKV_AZURE_212)."
  type        = number
  default     = 3
}

variable "zone_balancing_enabled" {
  description = "Enable zone balancing for the App Service Plan. Requires a region with availability zones and worker_count divisible by 3."
  type        = bool
  default     = true
}

variable "acmebot_package_url" {
  type        = string
  description = "URL of the Acmebot zip package the Function App runs from (WEBSITE_RUN_FROM_PACKAGE). The default pins upstream v4 release 4.3.1 instead of the moving v4/latest.zip. App Service does not verify a checksum; point this at a copy in your own storage account if you need control over the artifact."
  default     = "https://stacmebotprod.blob.core.windows.net/keyvault-acmebot/v4/4.3.1.zip"

  validation {
    condition     = startswith(var.acmebot_package_url, "https://")
    error_message = "acmebot_package_url must be an https:// URL."
  }
}

variable "client_secret_end_date" {
  type        = string
  description = "Expiry (RFC 3339) of the client secret used for the Function App's Entra ID login. The default is unchanged from 0.2.x and is effectively never. Set a date you will actually rotate on; changing the value replaces the secret."
  default     = "2099-01-01T00:00:00Z"
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Resource ID of a Log Analytics workspace. When set, the module sends Key Vault audit events and Function App logs to it. Default null: no diagnostic settings."
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "A mapping of extra tags to assign to the resources."
  default     = {}
}
