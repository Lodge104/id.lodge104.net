locals {
  env = "dev"

  user_pool_name = "Thundy ID (dev)"

  # Dev is disposable; allow `terragrunt destroy`.
  deletion_protection = "INACTIVE"

  # null => module creates a dedicated SMS role / ACM cert / no prefix domain.
  certificate_arn   = null
  sms_configuration = null
  domain_prefix     = null

  tags = {}

  clients = {
    lodge104 = {
      name                         = "Lodge104"
      callback_urls                = ["http://localhost:3000"]
      supported_identity_providers = ["COGNITO"]
      branding_file                = "lodge104.json"
    }
    documentation = {
      name                         = "Documentation"
      callback_urls                = ["http://localhost:3000/callback"]
      logout_urls                  = ["http://localhost:3000"]
      explicit_auth_flows          = ["ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_AUTH", "ALLOW_USER_PASSWORD_AUTH", "ALLOW_USER_SRP_AUTH"]
      supported_identity_providers = ["COGNITO"]
    }
  }
}
