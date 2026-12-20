locals {
  env = "dev"

  user_pool_name = "Thundy ID (dev)"

  # Dev is disposable; allow `terragrunt destroy`.
  deletion_protection = "INACTIVE"

  # null => module creates a dedicated SMS role / ACM cert / no prefix domain.
  certificate_arn   = null
  sms_configuration = null
  domain_prefix     = null

  # Dev's pool is Terraform-managed and has no customer-managed KMS key.
  user_pool_kms_key_arn = null

  tags = {}

  # Dev is disposable: delete the Slack credentials secret immediately on destroy.
  secret_recovery_window_in_days = 0

  clients = {
    support = {
      name                         = "Support"
      generate_secret              = true
      callback_urls                = ["http://localhost:3000/api/auth/oauth2"]
      explicit_auth_flows          = ["ALLOW_REFRESH_TOKEN_AUTH"]
      supported_identity_providers = ["Slack"]
      branding_file                = "lodge104.json"
    }
    documentation = {
      name                         = "Documentation"
      callback_urls                = ["http://localhost:3000/callback"]
      logout_urls                  = ["http://localhost:3000"]
      explicit_auth_flows          = ["ALLOW_REFRESH_TOKEN_AUTH"]
      supported_identity_providers = ["Slack"]
    }
  }

  # Group membership is exposed to apps as the `cognito:groups` ID-token claim.
  groups = {
    docs = {
      name        = "docs"
      description = "Docs (docs.lodge104.net) readers"
    }
  }

  # One-way sync of Slack usergroups into Cognito groups (every 15 minutes).
  slack_group_sync = {
    schedule_expression = "rate(15 minutes)"
  }
}
