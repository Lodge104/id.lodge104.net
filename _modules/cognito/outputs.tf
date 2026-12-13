output "user_pool_id" {
  value = local.user_pool_id
}

output "user_pool_arn" {
  value = local.user_pool_arn
}

output "issuer_url" {
  description = "OIDC issuer URL."
  value       = "https://${local.user_pool_url}"
}

output "custom_domain" {
  value = aws_cognito_user_pool_domain.custom.domain
}

output "client_ids" {
  description = "App client IDs keyed by client key."
  value       = { for k, c in aws_cognito_user_pool_client.this : k => c.id }
}

output "client_secrets" {
  description = "App client secrets keyed by client key (empty for public clients)."
  value       = { for k, c in aws_cognito_user_pool_client.this : k => c.client_secret }
  sensitive   = true
}
