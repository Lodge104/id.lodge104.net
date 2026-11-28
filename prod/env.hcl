locals {
  env = "prod"

  user_pool_name      = "Thundy ID"
  deletion_protection = "ACTIVE"

  # Pre-existing resources adopted as-is (created outside Terraform before v2).
  certificate_arn = "arn:aws:acm:us-east-1:423971488961:certificate/76629d78-fc91-4b9c-bddf-90ee64551c34" # lodge104.net + *.lodge104.net
  sms_configuration = {
    sns_caller_arn = "arn:aws:iam::423971488961:role/service-role/service-cognito-sms"
    external_id    = "1632a6b6-e70c-46bf-9afc-daf387e1e933"
  }
  domain_prefix = "us-east-16cppjtbg3"

  tags = {
    AmazonConnectEnabled = "True"
  }

  # The prod Apple IdP already exists with its key; Terraform ignores
  # private_key after creation, so no secret is needed to manage it.
  apple_private_key_secret_id = null
  apple_enabled               = true

  clients = {
    lodge104 = {
      name                         = "Lodge104"
      callback_urls                = ["https://lodge104.net"]
      supported_identity_providers = ["SignInWithApple"]
      branding_file                = "lodge104.json"
    }
    documentation = {
      name                         = "Documentation"
      callback_urls                = ["https://docs.lodge104.net/login/807d12f1-1e16-432a-b76f-2547dbf16b6e/callback"]
      logout_urls                  = ["https://docs.lodge104.net"]
      explicit_auth_flows          = ["ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_AUTH", "ALLOW_USER_PASSWORD_AUTH", "ALLOW_USER_SRP_AUTH"]
      supported_identity_providers = ["COGNITO", "SignInWithApple"]
    }
  }
}
