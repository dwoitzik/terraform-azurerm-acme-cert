provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
  }
}

provider "azuread" {}

locals {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  dns_rg_id       = "/subscriptions/${local.subscription_id}/resourceGroups/rg-network"
  private_zone    = "${local.dns_rg_id}/providers/Microsoft.Network/privateDnsZones"
}

module "acme_cert" {
  source = "../../"

  environment        = "prod"
  location           = "westeurope"
  existing_vnet_name = "vnet-hub"
  existing_vnet_rg   = "rg-network"
  acme_contact_email = "admin@example.com"
  dns_zone_id        = "${local.dns_rg_id}/providers/Microsoft.Network/dnszones/example.com"

  integration_subnet_cidr = ["10.0.1.0/27"]
  endpoints_subnet_cidr   = ["10.0.2.0/27"]

  # The module default is 2099-01-01. Pick a date you will rotate on.
  client_secret_end_date = "2027-12-31T00:00:00Z"

  private_dns_zone_ids = {
    blob  = "${local.private_zone}/privatelink.blob.core.windows.net"
    queue = "${local.private_zone}/privatelink.queue.core.windows.net"
    table = "${local.private_zone}/privatelink.table.core.windows.net"
    file  = "${local.private_zone}/privatelink.file.core.windows.net"
    vault = "${local.private_zone}/privatelink.vaultcore.azure.net"
    sites = "${local.private_zone}/privatelink.azurewebsites.net"
  }

  tags = {
    Project = "Acmebot-Automation"
  }
}
