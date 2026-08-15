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

variable "tags" {
  type        = map(string)
  description = "A mapping of extra tags to assign to the resources."
  default     = {}
}
