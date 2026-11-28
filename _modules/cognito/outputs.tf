output "user_pool_id" {
  value = aws_cognito_user_pool.this.id
}

output "user_pool_arn" {
  value = aws_cognito_user_pool.this.arn
}

output "issuer_url" {
  description = "OIDC issuer URL."
  value       = "https://${aws_cognito_user_pool.this.endpoint}"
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
