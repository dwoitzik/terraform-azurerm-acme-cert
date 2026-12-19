# Azure ACME Certificate Automation

[![Terraform Registry](https://img.shields.io/badge/registry-dwoitzik%2Facme--cert-844FBA?logo=terraform)](https://registry.terraform.io/modules/dwoitzik/acme-cert/azurerm/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE.txt)
[![CI](https://github.com/dwoitzik/terraform-azurerm-acme-cert/actions/workflows/tf-linter.yml/badge.svg)](https://github.com/dwoitzik/terraform-azurerm-acme-cert/actions/workflows/tf-linter.yml)

> **Status: pre-1.0.** CI runs `terraform fmt`, `validate`, `tflint` and Checkov on every push, but this has never been through `terraform plan`/`apply` against a real Azure subscription. That proves syntax, not that it works. Reaching 1.0 needs a real plan-and-apply pass, which needs the operator (an Azure subscription, credentials, and someone watching the apply).

An automated, serverless Infrastructure-as-Code (IaC) deployment to manage Let's Encrypt certificates natively in Azure Key Vault.

This repository contains the Terraform automation required to deploy an ACME certificate bot.

## Overview

Managing SSL/TLS certificates manually is a security risk and an operational burden. This module deploys an automated ACME client into your Azure environment.

**Core Features:**
* **Fully Automated:** Automatic issuance and renewal of Let's Encrypt certificates.
* **Native Integration:** Certificates are directly pushed and stored securely in Azure Key Vault.
* **Managed Identity for Key Vault and DNS:** The Function App reaches the Key Vault and the DNS zone with its System-Assigned Managed Identity and two scoped role assignments. Two static credentials remain, see [Static credentials](#static-credentials).
* **VNet-Isolated:** Function App, Storage, and Key Vault all sit behind Private Endpoints on a dedicated integration subnet. Public network access is disabled on all three.
* **Default-Deny Firewall Rules:** Storage and Key Vault network ACLs deny by default, scoped open only to the integration subnet.
* **Hardened App Service Plan:** `always_on`, `vnet_route_all_enabled`, FTPS disabled, HTTP/2, and a `Deny`-default IP restriction policy on the Function App.
* **Dedicated SKU:** Runs on `P1v3` with zone balancing by default (tunable via `app_service_sku`/`app_service_worker_count`), not the single-instance Consumption plan.

* **Pinned application package:** The Function App runs a versioned upstream package (`acmebot_package_url`), not `latest.zip`.
* **Logging (opt-in):** Set `log_analytics_workspace_id` to send Key Vault audit events and Function App logs to a workspace.

## Write-up

Read the full technical breakdown of the hardening architecture, including step-by-step VNet Integration and Private Link configuration:

**[Hardening Azure Acmebot for ISO 27001 & NIS2 Compliance →](https://woitzik.dev/blog/hardening-azure-acmebot-iso27001/)**

---

## The Engine: Powered by Acmebot
The underlying application logic of this deployment is powered by the open-source [Acmebot](https://github.com/polymind-inc/acmebot) engine by Polymind.

While Polymind provides the core C# application that interacts with the Let's Encrypt API, this repository provides the **Terraform Infrastructure wrapper** to securely deploy, configure, and maintain the surrounding Azure ecosystem (Storage, Key Vault, IAM, and App Service Plans).

## Prerequisites

* [Terraform](https://developer.hashicorp.com/terraform/downloads) >= 1.5.0
* An active Azure Subscription
* An Azure DNS Zone (for DNS-01 validation)
* An existing VNet with room for two `/27` subnets, and matching Private DNS Zones for `blob`/`table`/`queue`/`file`/`vaultcore`/`azurewebsites` (pair this with [terraform-azurerm-hub-spoke](https://github.com/dwoitzik/terraform-azurerm-hub-spoke), which provisions exactly this)

## Usage

```hcl
provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
  }
}

provider "azuread" {}

module "acme_cert" {
  source  = "dwoitzik/acme-cert/azurerm"
  version = "~> 0.3"

  environment        = "prod"
  location           = "westeurope"
  existing_vnet_name = "vnet-hub"
  existing_vnet_rg   = "rg-network"
  acme_contact_email = "admin@example.com"
  dns_zone_id        = "/subscriptions/<sub-id>/resourceGroups/rg-network/providers/Microsoft.Network/dnszones/example.com"

  integration_subnet_cidr = ["10.0.1.0/27"]
  endpoints_subnet_cidr   = ["10.0.2.0/27"]

  private_dns_zone_ids = {
    blob  = "/subscriptions/<sub-id>/resourceGroups/rg-network/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"
    queue = "/subscriptions/<sub-id>/resourceGroups/rg-network/providers/Microsoft.Network/privateDnsZones/privatelink.queue.core.windows.net"
    table = "/subscriptions/<sub-id>/resourceGroups/rg-network/providers/Microsoft.Network/privateDnsZones/privatelink.table.core.windows.net"
    file  = "/subscriptions/<sub-id>/resourceGroups/rg-network/providers/Microsoft.Network/privateDnsZones/privatelink.file.core.windows.net"
    vault = "/subscriptions/<sub-id>/resourceGroups/rg-network/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
    sites = "/subscriptions/<sub-id>/resourceGroups/rg-network/providers/Microsoft.Network/privateDnsZones/privatelink.azurewebsites.net"
  }
}
```

The module declares no provider blocks of its own: the caller configures `azurerm` (with the `features {}` block) and `azuread`, as above. `random` needs no configuration. A complete, validated example lives in [`examples/basic`](examples/basic).

Then `terraform init`, `terraform plan` to review the resources, and `terraform apply`.

Once deployed, visit the Function App URL provided in the Terraform outputs to access the Acmebot Dashboard and configure your first certificate. Since the Function App has no public network access, you'll need to be on the VNet (VPN/Bastion/peered network) to reach it.

## Static credentials

Earlier versions of this README said "no hardcoded credentials". That was wrong for this module. Nothing is hardcoded in the code, but two long-lived secrets exist and both end up in the Terraform state:

* **Client secret of the app registration.** The Function App's Entra ID login needs a client secret. The module creates it with `azuread_application_password` and stores it in the app setting `MICROSOFT_PROVIDER_AUTHENTICATION_SECRET`. The default expiry is `2099-01-01`, unchanged from 0.2.x so that upgrading does not replace the secret. Set `client_secret_end_date` to a date you will rotate on, for example one year out. Changing the value replaces the secret on the next apply.
* **Storage account key.** The Function App is bound to its storage account with the account's primary access key (`storage_account_access_key`). The storage account is reachable only through private endpoints and the integration subnet, but the key itself is static.

Anyone who can read the state can read both values. Treat access to the state backend like access to the Key Vault.

## Application package

The Function App does not contain code from this repository. It runs the upstream [Acmebot](https://github.com/polymind-inc/acmebot) zip from the URL in `acmebot_package_url` (`WEBSITE_RUN_FROM_PACKAGE`).

* Up to 0.2.x the URL was `.../v4/latest.zip`, a file upstream can replace at any time. From 0.3.0 the default is `.../v4/4.3.1.zip`. On 2026-12-19 both files had the same `Content-MD5` (`r5i4Cppd6sAP0sM6YvxPNQ==`), so the change pins the version that was already running.
* App Service downloads the package from that URL and does not verify a checksum. A versioned URL on someone else's storage account is still someone else's file. If you need control over the artifact, download the zip, check it, upload it to a storage account of your own and set `acmebot_package_url` to that location.
* Upstream has moved on to Acmebot v5, published as GitHub release assets with a SHA-256 digest. v5 needs different app settings and upstream describes a migration from v4. This module still deploys v4; moving it to v5 is open.

## Logging

By default the module creates no diagnostic settings. With `log_analytics_workspace_id` set, it sends the Key Vault `AuditEvent` log and the Function App's `FunctionAppLogs` (plus metrics for both) to that workspace. The module does not create the workspace or any alerts.

## What's Included

| Feature                                                     | Included |
| ----------------------------------------------------------- | -------- |
| Automated Let's Encrypt via Acmebot                         | ✅       |
| Entra ID App Registration (Terraform-managed)               | ✅       |
| System-Assigned Managed Identity                            | ✅       |
| Scoped RBAC role assignments (DNS + Key Vault)              | ✅       |
| Dedicated App Service Plan (P1v3, zone-balanced, always-on) | ✅       |
| VNet Integration                                            | ✅       |
| Private Endpoints (Storage, Key Vault, Function)            | ✅       |
| Default-Deny Firewall Rules                                 | ✅       |
| No Public Network Access                                    | ✅       |
| HTTP/2 + FTPS Disabled + SCM Restricted                     | ✅       |
| Private DNS Zone VNet Links                                 | ✅       |
| Diagnostic settings (Key Vault, Function App)               | opt-in   |
| Secret-free authentication                                  | ❌       |

The hardening above is on by default. The module has not been through an audit, and it does not make a deployment compliant with ISO 27001, the BSIG or NIS2 on its own.

## Upgrading from 0.2.x

0.3.0 changes one default: `WEBSITE_RUN_FROM_PACKAGE` now points at `v4/4.3.1.zip` instead of `v4/latest.zip`. `terraform plan` shows an in-place update of the Function App's app settings, which restarts the app. The package content was identical on the release date. To keep the old behaviour, set `acmebot_package_url = "https://stacmebotprod.blob.core.windows.net/keyvault-acmebot/v4/latest.zip"`.

The new inputs `client_secret_end_date` and `log_analytics_workspace_id` default to the previous behaviour.

## Upgrading from 0.1.x

0.1.x kept the module in a `terraform/` subdirectory and configured the `azurerm` and `azuread` providers inside the module. Starting with 0.2.0:

* The module lives at the repository root. Change `source = "github.com/dwoitzik/terraform-azurerm-acme-cert//terraform?ref=v0.1.0"` (or a local `.../terraform` path) to `source = "dwoitzik/acme-cert/azurerm"` with `version = "~> 0.2"`.
* The module no longer contains `provider` blocks. Configure `azurerm` (including the `key_vault` features shown in [Usage](#usage) if you want the old soft-delete behaviour) and `azuread` in your root module.
* `terraform.tfvars.example` is gone; its values are in [`examples/basic/main.tf`](examples/basic/main.tf).

Resource addresses inside the module are unchanged, so no `moved` blocks or state surgery are needed.

## Module reference

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5.0 |
| <a name="requirement_azuread"></a> [azuread](#requirement\_azuread) | ~> 2.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 3.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azuread"></a> [azuread](#provider\_azuread) | ~> 2.0 |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 3.0 |
| <a name="provider_random"></a> [random](#provider\_random) | ~> 3.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azuread_application.acmebot](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/resources/application) | resource |
| [azuread_application_password.acmebot](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/resources/application_password) | resource |
| [azuread_service_principal.acmebot](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/resources/service_principal) | resource |
| [azurerm_key_vault.acmebot_kv](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault) | resource |
| [azurerm_monitor_diagnostic_setting.func](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_monitor_diagnostic_setting.kv](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_network_security_group.acmebot_endpoints_nsg](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_security_group) | resource |
| [azurerm_private_dns_zone_virtual_network_link.links](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_dns_zone_virtual_network_link) | resource |
| [azurerm_private_endpoint.func_pe](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_private_endpoint.kv_pe](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_private_endpoint.storage_pe](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_resource_group.rg](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_group) | resource |
| [azurerm_role_assignment.acmebot_dns](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.acmebot_kv](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_service_plan.acmebot_plan](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/service_plan) | resource |
| [azurerm_storage_account.acmebot_storage](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account) | resource |
| [azurerm_subnet.acmebot_endpoints](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet) | resource |
| [azurerm_subnet.acmebot_integration](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet) | resource |
| [azurerm_subnet_network_security_group_association.acmebot_endpoints_nsg](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet_network_security_group_association) | resource |
| [azurerm_windows_function_app.acmebot](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/windows_function_app) | resource |
| [random_string.suffix](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/string) | resource |
| [azurerm_client_config.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/client_config) | data source |
| [azurerm_virtual_network.vnet](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/virtual_network) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_acme_contact_email"></a> [acme\_contact\_email](#input\_acme\_contact\_email) | The email address registered with Let's Encrypt for expiry notifications. | `string` | n/a | yes |
| <a name="input_dns_zone_id"></a> [dns\_zone\_id](#input\_dns\_zone\_id) | The full Azure Resource ID of the public DNS Zone where the ACME TXT records will be created. | `string` | n/a | yes |
| <a name="input_existing_vnet_name"></a> [existing\_vnet\_name](#input\_existing\_vnet\_name) | Name of the existing Virtual Network the Function App integrates with. | `string` | n/a | yes |
| <a name="input_existing_vnet_rg"></a> [existing\_vnet\_rg](#input\_existing\_vnet\_rg) | Resource Group of the existing Virtual Network. | `string` | n/a | yes |
| <a name="input_private_dns_zone_ids"></a> [private\_dns\_zone\_ids](#input\_private\_dns\_zone\_ids) | Map of Private DNS Zone resource IDs for Private Endpoint integration. Keys required: blob, table, queue, file, vault, sites. | `map(string)` | n/a | yes |
| <a name="input_acmebot_package_url"></a> [acmebot\_package\_url](#input\_acmebot\_package\_url) | URL of the Acmebot zip package the Function App runs from (WEBSITE\_RUN\_FROM\_PACKAGE). The default pins upstream v4 release 4.3.1 instead of the moving v4/latest.zip. App Service does not verify a checksum; point this at a copy in your own storage account if you need control over the artifact. | `string` | `"https://stacmebotprod.blob.core.windows.net/keyvault-acmebot/v4/4.3.1.zip"` | no |
| <a name="input_app_service_sku"></a> [app\_service\_sku](#input\_app\_service\_sku) | App Service Plan SKU. P1v3 or higher recommended for production (B1 is not production-grade per CKV\_AZURE\_211). | `string` | `"P1v3"` | no |
| <a name="input_app_service_worker_count"></a> [app\_service\_worker\_count](#input\_app\_service\_worker\_count) | Number of App Service Plan workers. Minimum 3 recommended for production SLA (CKV\_AZURE\_212). | `number` | `3` | no |
| <a name="input_client_secret_end_date"></a> [client\_secret\_end\_date](#input\_client\_secret\_end\_date) | Expiry (RFC 3339) of the client secret used for the Function App's Entra ID login. The default is unchanged from 0.2.x and is effectively never. Set a date you will actually rotate on; changing the value replaces the secret. | `string` | `"2099-01-01T00:00:00Z"` | no |
| <a name="input_endpoints_subnet_cidr"></a> [endpoints\_subnet\_cidr](#input\_endpoints\_subnet\_cidr) | Address prefix for the Private Endpoints subnet. Must not overlap other subnets in the existing VNet. | `list(string)` | <pre>[<br/>  "10.0.2.0/27"<br/>]</pre> | no |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment identifier (e.g., dev, test, prod). | `string` | `"prod"` | no |
| <a name="input_integration_subnet_cidr"></a> [integration\_subnet\_cidr](#input\_integration\_subnet\_cidr) | Address prefix for the App Service VNet-integration subnet. Must not overlap other subnets in the existing VNet. | `list(string)` | <pre>[<br/>  "10.0.1.0/27"<br/>]</pre> | no |
| <a name="input_location"></a> [location](#input\_location) | The Azure region to deploy the resources (e.g., 'westeurope', 'eastus'). | `string` | `"westeurope"` | no |
| <a name="input_log_analytics_workspace_id"></a> [log\_analytics\_workspace\_id](#input\_log\_analytics\_workspace\_id) | Resource ID of a Log Analytics workspace. When set, the module sends Key Vault audit events and Function App logs to it. Default null: no diagnostic settings. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | A mapping of extra tags to assign to the resources. | `map(string)` | `{}` | no |
| <a name="input_zone_balancing_enabled"></a> [zone\_balancing\_enabled](#input\_zone\_balancing\_enabled) | Enable zone balancing for the App Service Plan. Requires a region with availability zones and worker\_count divisible by 3. | `bool` | `true` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_function_app_default_hostname"></a> [function\_app\_default\_hostname](#output\_function\_app\_default\_hostname) | The default URL of the Function App (Acmebot Dashboard). |
| <a name="output_function_app_name"></a> [function\_app\_name](#output\_function\_app\_name) | The name of the deployed Function App. |
| <a name="output_instruction"></a> [instruction](#output\_instruction) | Next steps for the user. |
| <a name="output_key_vault_name"></a> [key\_vault\_name](#output\_key\_vault\_name) | The name of the Key Vault where certificates are stored. |
| <a name="output_key_vault_uri"></a> [key\_vault\_uri](#output\_key\_vault\_uri) | The URI of the Key Vault. |
<!-- END_TF_DOCS -->

---
**Contact:** david@woitzik.dev | **GitHub:** @dwoitzik
