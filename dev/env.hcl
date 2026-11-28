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

  # Sign in with Apple requires the .p8 private key at create time and the
  # dev return URL (https://dev.id.lodge104.net/oauth2/idpresponse) registered
  # on the Apple Services ID. Set to the Secrets Manager secret ID holding the
  # key to enable it, then add "SignInWithApple" to the clients below.
  apple_private_key_secret_id = null
  apple_enabled               = local.apple_private_key_secret_id != null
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
