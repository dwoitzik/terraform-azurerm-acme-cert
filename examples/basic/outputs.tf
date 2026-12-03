output "function_app_name" {
  description = "Name of the Acmebot Function App."
  value       = module.acme_cert.function_app_name
}

output "dashboard_url" {
  description = "Acmebot dashboard URL, reachable from inside the VNet only."
  value       = module.acme_cert.function_app_default_hostname
}

output "key_vault_uri" {
  description = "URI of the Key Vault that stores the issued certificates."
  value       = module.acme_cert.key_vault_uri
}
