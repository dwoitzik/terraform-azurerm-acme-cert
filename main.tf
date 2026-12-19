locals {
  tags = merge(var.tags, {
    ManagedBy = "Terraform"
    Project   = "Acmebot"
  })
}

data "azurerm_client_config" "current" {}

data "azurerm_virtual_network" "vnet" {
  name                = var.existing_vnet_name
  resource_group_name = var.existing_vnet_rg
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-acmebot-${var.environment}"
  location = var.location
  tags     = local.tags
}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

## ===========================================================
## Entra ID (Azure AD) App Registration for Acmebot Auth
## ===========================================================

resource "azuread_application" "acmebot" {
  display_name = "app-acmebot-${var.environment}"

  web {
    redirect_uris = ["https://func-acmebot-${var.environment}-${random_string.suffix.result}.azurewebsites.net/.auth/login/aad/callback"]
    implicit_grant {
      id_token_issuance_enabled = true
    }
  }
}

resource "azuread_service_principal" "acmebot" {
  client_id = azuread_application.acmebot.client_id
}

# Client secret for the Function App's Entra ID login (Easy Auth). This is a
# static credential: its value is stored in the Terraform state and in the
# app setting MICROSOFT_PROVIDER_AUTHENTICATION_SECRET. Shorten its lifetime
# with var.client_secret_end_date and rotate it by changing that value.
resource "azuread_application_password" "acmebot" {
  application_id = azuread_application.acmebot.id
  end_date       = var.client_secret_end_date
}

## ===========================================================
## Networking (Subnets)
## ===========================================================

resource "azurerm_subnet" "acmebot_integration" {
  #checkov:skip=CKV2_AZURE_31: VNet integration subnet for App Service delegation — NSG attachment requires specific allow rules for Azure platform traffic and is managed separately per deployment topology.
  name                 = "snet-acmebot-integration"
  resource_group_name  = var.existing_vnet_rg
  virtual_network_name = var.existing_vnet_name
  address_prefixes     = var.integration_subnet_cidr

  delegation {
    name = "delegation-acmebot"
    service_delegation {
      name    = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
  service_endpoints = ["Microsoft.Storage", "Microsoft.KeyVault"]
}

resource "azurerm_subnet" "acmebot_endpoints" {
  name                 = "snet-acmebot-endpoints"
  resource_group_name  = var.existing_vnet_rg
  virtual_network_name = var.existing_vnet_name
  address_prefixes     = var.endpoints_subnet_cidr
}

resource "azurerm_network_security_group" "acmebot_endpoints_nsg" {
  name                = "nsg-acmebot-endpoints"
  location            = var.location
  resource_group_name = var.existing_vnet_rg
  tags                = local.tags

  security_rule {
    name                       = "deny-inbound-internet"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "acmebot_endpoints_nsg" {
  subnet_id                 = azurerm_subnet.acmebot_endpoints.id
  network_security_group_id = azurerm_network_security_group.acmebot_endpoints_nsg.id
}

## ===========================================================
## Storage Account & Private Endpoints
## ===========================================================

resource "azurerm_storage_account" "acmebot_storage" {
  #checkov:skip=CKV_AZURE_206: ZRS (zone-redundant) is appropriate for cert automation workloads; geo-redundancy (GRS/GZRS) is out of scope.
  #checkov:skip=CKV2_AZURE_40: Function App requires Shared Key via storage_account_access_key — MSI-based storage auth is not supported by azurerm_windows_function_app.
  #checkov:skip=CKV2_AZURE_1: Customer-Managed Key encryption is out of scope; implement via azurerm_storage_account_customer_managed_key if required by policy.
  #checkov:skip=CKV2_AZURE_41: SAS expiration policy is not applicable — the storage account is locked down to private endpoints and VNet service endpoints only; no SAS tokens are issued.
  name                            = "stacmebot${lower(var.environment)}${random_string.suffix.result}"
  resource_group_name             = azurerm_resource_group.rg.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "ZRS"
  min_tls_version                 = "TLS1_2"
  public_network_access_enabled   = false
  allow_nested_items_to_be_public = false
  tags                            = local.tags

  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices"]
    virtual_network_subnet_ids = [azurerm_subnet.acmebot_integration.id]
  }

  blob_properties {
    delete_retention_policy {
      days = 7
    }
  }

  queue_properties {
    logging {
      delete                = true
      read                  = true
      write                 = true
      version               = "1.0"
      retention_policy_days = 7
    }
  }
}

resource "azurerm_private_endpoint" "storage_pe" {
  for_each            = toset(["blob", "table", "queue", "file"])
  name                = "pe-acmebot-st-${each.key}"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  subnet_id           = azurerm_subnet.acmebot_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-acmebot-st-${each.key}"
    private_connection_resource_id = azurerm_storage_account.acmebot_storage.id
    subresource_names              = [each.key]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.private_dns_zone_ids[each.key]]
  }
}

## ===========================================================
## Key Vault for Certificates & Private Endpoint
## ===========================================================

resource "azurerm_key_vault" "acmebot_kv" {
  name                          = "kv-acmebot-${var.environment}-${random_string.suffix.result}"
  location                      = var.location
  resource_group_name           = azurerm_resource_group.rg.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  enable_rbac_authorization     = true
  public_network_access_enabled = false
  soft_delete_retention_days    = 90
  purge_protection_enabled      = true
  tags                          = local.tags

  network_acls {
    default_action             = "Deny"
    bypass                     = "AzureServices"
    virtual_network_subnet_ids = [azurerm_subnet.acmebot_integration.id]
  }
}

resource "azurerm_private_endpoint" "kv_pe" {
  name                = "pe-acmebot-kv"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  subnet_id           = azurerm_subnet.acmebot_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-acmebot-kv"
    private_connection_resource_id = azurerm_key_vault.acmebot_kv.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.private_dns_zone_ids["vault"]]
  }
}

## ===========================================================
## App Service Plan & Function App (The Acmebot Engine)
## ===========================================================

resource "azurerm_service_plan" "acmebot_plan" {
  name                   = "asp-acmebot-${var.environment}"
  resource_group_name    = azurerm_resource_group.rg.name
  location               = var.location
  os_type                = "Windows"
  sku_name               = var.app_service_sku
  worker_count           = var.app_service_worker_count
  zone_balancing_enabled = var.zone_balancing_enabled
  tags                   = local.tags
}

resource "azurerm_windows_function_app" "acmebot" {
  name                          = "func-acmebot-${var.environment}-${random_string.suffix.result}"
  resource_group_name           = azurerm_resource_group.rg.name
  location                      = var.location
  service_plan_id               = azurerm_service_plan.acmebot_plan.id
  storage_account_name          = azurerm_storage_account.acmebot_storage.name
  storage_account_access_key    = azurerm_storage_account.acmebot_storage.primary_access_key
  virtual_network_subnet_id     = azurerm_subnet.acmebot_integration.id
  public_network_access_enabled = false
  https_only                    = true
  tags                          = local.tags

  identity {
    type = "SystemAssigned"
  }

  auth_settings_v2 {
    auth_enabled           = true
    require_authentication = true
    default_provider       = "azureactivedirectory"
    unauthenticated_action = "RedirectToLoginPage"

    active_directory_v2 {
      client_id                  = azuread_application.acmebot.client_id
      tenant_auth_endpoint       = "https://sts.windows.net/${data.azurerm_client_config.current.tenant_id}/v2.0"
      client_secret_setting_name = "MICROSOFT_PROVIDER_AUTHENTICATION_SECRET"
    }
    login {
      token_store_enabled = true
    }
  }

  site_config {
    always_on                     = true
    vnet_route_all_enabled        = true
    scm_use_main_ip_restriction   = true
    http2_enabled                 = true
    ftps_state                    = "Disabled"
    ip_restriction_default_action = "Deny"

    application_stack {
      dotnet_version = "v8.0"
    }
  }

  # Runs the upstream Acmebot package (github.com/polymind-inc/acmebot,
  # formerly shibayan/keyvault-acmebot) straight from the URL in
  # var.acmebot_package_url. App Service downloads the zip on every cold
  # start and does not verify a checksum, so the publisher of that URL
  # decides what code runs with this app's identity. The default pins a
  # versioned v4 package instead of latest.zip; see README for hosting your
  # own copy. Egress from the integration subnet is not restricted by this
  # module, which is why the download works with public network access off
  # (that setting controls inbound access only).
  app_settings = {
    "WEBSITE_RUN_FROM_PACKAGE"                 = var.acmebot_package_url
    "MICROSOFT_PROVIDER_AUTHENTICATION_SECRET" = azuread_application_password.acmebot.value
    "WEBSITE_VNET_ROUTE_ALL"                   = "1"
    "WEBSITE_DNS_SERVER"                       = "168.63.129.16" # Azure DNS
    "WEBSITE_CONTENTOVERVNET"                  = "1"
    "FUNCTIONS_EXTENSION_VERSION"              = "~4"
    "FUNCTIONS_INPROC_NET8_ENABLED"            = "1"
    "Acmebot:VaultBaseUrl"                     = azurerm_key_vault.acmebot_kv.vault_uri
    "Acmebot:Contacts"                         = var.acme_contact_email
    "Acmebot:Endpoint"                         = "https://acme-v02.api.letsencrypt.org/"
    "Acmebot:Environment"                      = "AzureCloud"
    "Acmebot:AzureDns:SubscriptionId"          = data.azurerm_client_config.current.subscription_id
  }
}

resource "azurerm_private_endpoint" "func_pe" {
  name                = "pe-acmebot-func"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  subnet_id           = azurerm_subnet.acmebot_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-acmebot-func"
    private_connection_resource_id = azurerm_windows_function_app.acmebot.id
    subresource_names              = ["sites"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.private_dns_zone_ids["sites"]]
  }
}

## ===========================================================
## RBAC Role Assignments (Managed Identity)
## ===========================================================

resource "azurerm_role_assignment" "acmebot_dns" {
  scope                = var.dns_zone_id
  role_definition_name = "DNS Zone Contributor"
  principal_id         = azurerm_windows_function_app.acmebot.identity[0].principal_id
}

resource "azurerm_role_assignment" "acmebot_kv" {
  scope                = azurerm_key_vault.acmebot_kv.id
  role_definition_name = "Key Vault Certificates Officer"
  principal_id         = azurerm_windows_function_app.acmebot.identity[0].principal_id
}

resource "azurerm_private_dns_zone_virtual_network_link" "links" {
  for_each              = var.private_dns_zone_ids
  name                  = "link-${each.key}"
  resource_group_name   = split("/", each.value)[4]
  private_dns_zone_name = split("/", each.value)[8]
  virtual_network_id    = data.azurerm_virtual_network.vnet.id
  registration_enabled  = false
}

## ===========================================================
## Logging (opt-in)
## ===========================================================

resource "azurerm_monitor_diagnostic_setting" "kv" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "diag-acmebot-kv"
  target_resource_id         = azurerm_key_vault.acmebot_kv.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "AuditEvent"
  }

  metric {
    category = "AllMetrics"
  }
}

resource "azurerm_monitor_diagnostic_setting" "func" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "diag-acmebot-func"
  target_resource_id         = azurerm_windows_function_app.acmebot.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "FunctionAppLogs"
  }

  metric {
    category = "AllMetrics"
  }
}
