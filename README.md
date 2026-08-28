# 🔒 Azure ACME Certificate Automation

[![CI](https://github.com/dwoitzik/terraform-azurerm-acme-cert/actions/workflows/tf-linter.yml/badge.svg)](https://github.com/dwoitzik/terraform-azurerm-acme-cert/actions/workflows/tf-linter.yml)

> **Status: v0.1.0 — pre-1.0.** CI runs `terraform fmt`, `validate`, and `tflint` on every push, but this has never been through `terraform plan`/`apply` against a real Azure subscription. That proves syntax, not that it works. Reaching 1.0 needs a real plan-and-apply pass, which needs the operator (an Azure subscription, credentials, and someone watching the apply).

An automated, serverless Infrastructure-as-Code (IaC) deployment to manage Let's Encrypt certificates natively in Azure Key Vault.

This repository contains the Terraform automation required to deploy a fully functional, zero-maintenance certificate bot.

## 🚀 Overview

Managing SSL/TLS certificates manually is a security risk and an operational burden. This module deploys an automated ACME client into your Azure environment using a cost-effective Serverless (Consumption) architecture.

**Core Features:**
* **Fully Automated:** Automatic issuance and renewal of Let's Encrypt certificates.
* **Native Integration:** Certificates are directly pushed and stored securely in Azure Key Vault.
* **Zero-Trust Identity:** Uses System-Assigned Managed Identities for Key Vault and DNS Zone access. No hardcoded credentials.
* **VNet-Isolated:** Function App, Storage, and Key Vault all sit behind Private Endpoints on a dedicated integration subnet — no public network access anywhere in the data path.
* **Default-Deny Firewall Rules:** Storage and Key Vault network ACLs deny by default, scoped open only to the integration subnet.
* **Hardened App Service Plan:** `always_on`, `vnet_route_all_enabled`, FTPS disabled, HTTP/2, and a `Deny`-default IP restriction policy on the Function App.
* **Production SKU:** Runs on `P1v3` with zone balancing by default (tunable via `app_service_sku`/`app_service_worker_count`), not the single-instance Consumption plan.

## 📖 Deep Dive

Read the full technical breakdown of the hardening architecture, including step-by-step VNet Integration and Private Link configuration:

**[Hardening Azure Acmebot for ISO 27001 & NIS2 Compliance →](https://woitzik.dev/blog/hardening-azure-acmebot-iso27001)**

---

## ⚙️ The Engine: Powered by Acmebot
The underlying application logic of this deployment is powered by the excellent open-source [Acmebot](https://github.com/shibayan/keyvault-acmebot) engine by Polymind.

While Polymind provides the core C# application that interacts with the Let's Encrypt API, this repository provides the **Terraform Infrastructure wrapper** to securely deploy, configure, and maintain the surrounding Azure ecosystem (Storage, Key Vault, IAM, and App Service Plans).

## 🛠️ Prerequisites

* [Terraform](https://developer.hashicorp.com/terraform/downloads) >= 1.5.0
* An active Azure Subscription
* An Azure DNS Zone (for DNS-01 validation)
* An existing VNet with room for two `/27` subnets, and matching Private DNS Zones for `blob`/`table`/`queue`/`file`/`vaultcore`/`azurewebsites` (pair this with [azure-network-hub-spoke](https://github.com/dwoitzik/azure-network-hub-spoke), which provisions exactly this)

## 📦 Quick Start

**1. Clone the repository and navigate to the terraform directory**
```bash
git clone https://github.com/dwoitzik/terraform-azurerm-acme-cert.git
cd terraform-azurerm-acme-cert/terraform
```
**2. Configure your variables**
```bash
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: acme_contact_email, dns_zone_id, existing_vnet_name/rg,
# integration_subnet_cidr, endpoints_subnet_cidr, private_dns_zone_ids
```
**3. Initialize Terraform**
```bash
terraform init
```
**4. Run the plan to review the resources**
```bash
terraform plan
```
**5. Deploy the infrastructure**
```bash
terraform apply
```
Once deployed, visit the Function App URL provided in the Terraform outputs to access the Acmebot Dashboard and configure your first certificate. Since the Function App has no public network access, you'll need to be on the VNet (VPN/Bastion/peered network) to reach it.

## ✅ What's Included

| Feature | Included |
|---|---|
| Automated Let's Encrypt via Acmebot | ✅ |
| Entra ID App Registration (Terraform-managed) | ✅ |
| System-Assigned Managed Identity | ✅ |
| RBAC Zero-Trust (DNS + Key Vault) | ✅ |
| Dedicated App Service Plan (P1v3, zone-balanced, always-on) | ✅ |
| VNet Integration | ✅ |
| Private Endpoints (Storage, Key Vault, Function) | ✅ |
| Default-Deny Firewall Rules | ✅ |
| No Public Network Access | ✅ |
| HTTP/2 + FTPS Disabled + SCM Restricted | ✅ |
| Private DNS Zone VNet Links | ✅ |

Built for corporate environments targeting compliance frameworks like ISO 27001, KRITIS, and NIS2 — hardened and audit-ready by default, not as an add-on.

---
📧 **Contact:** david@woitzik.dev | 🌐 **GitHub:** @dwoitzik
