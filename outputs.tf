output "function_app_name" {
  description = "The name of the deployed Function App."
  value       = azurerm_windows_function_app.acmebot.name
}

output "function_app_default_hostname" {
  description = "The default URL of the Function App (Acmebot Dashboard)."
  value       = "https://${azurerm_windows_function_app.acmebot.default_hostname}/dashboard"
}

output "key_vault_name" {
  description = "The name of the Key Vault where certificates are stored."
  value       = azurerm_key_vault.acmebot_kv.name
}

output "key_vault_uri" {
  description = "The URI of the Key Vault."
  value       = azurerm_key_vault.acmebot_kv.vault_uri
}

output "instruction" {
  description = "Next steps for the user."
  value       = "Deployment successful! Due to the VNet isolation, access the dashboard from within your VNet (VPN/Bastion/peered network), not the public internet."
}
