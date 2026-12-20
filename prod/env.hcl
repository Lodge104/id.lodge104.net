locals {
  env = "prod"

  user_pool_name      = "Thundy ID"
  deletion_protection = "ACTIVE"

  # Prod's pool is NOT managed by Terraform: it encrypts with a customer-managed
  # multi-region KMS key that the AWS provider can't set, so every pool update
  # fails with "Using an AWS owned KMS key is not supported". Terraform manages
  # everything attached to the pool (clients, branding, domain, Slack IdP,
  # Lambda) by ID. Change pool settings with the AWS CLI/console.
  existing_user_pool_id = "us-east-1_6cpPJtBG3"

  # Pre-existing resources adopted as-is (created outside Terraform before v2).
  certificate_arn = "arn:aws:acm:us-east-1:423971488961:certificate/76629d78-fc91-4b9c-bddf-90ee64551c34" # lodge104.net + *.lodge104.net
  sms_configuration = {
    sns_caller_arn = "arn:aws:iam::423971488961:role/service-role/service-cognito-sms"
    external_id    = "1632a6b6-e70c-46bf-9afc-daf387e1e933"
  }
  domain_prefix = "us-east-16cppjtbg3"

  # The existing prod pool encrypts with this customer-managed multi-region
  # KMS key; the pre token generation Lambda needs kms:Decrypt on it to write
  # the cached custom:slack_handle attribute.
  user_pool_kms_key_arn = "arn:aws:kms:us-east-1:423971488961:key/mrk-f9780160316b4c1ea9b4d1c6301de323"

  tags = {
    AmazonConnectEnabled = "True"
  }

  secret_recovery_window_in_days = 30

  clients = {
    # Server-side web app: confidential client with a secret, authorization
    # code flow. Reuses the Lodge104 managed-login branding.
    support = {
      name                         = "Support"
      generate_secret              = true
      callback_urls                = ["https://support.lodge104.net/api/auth/oauth2"]
      explicit_auth_flows          = ["ALLOW_REFRESH_TOKEN_AUTH"]
      supported_identity_providers = ["Slack"]
      branding_file                = "lodge104.json"
    }
    # Wiki.js docs site: confidential client with a secret, authorization
    # code flow. Uses Cognito-provided managed login branding.
    docs = {
      name                         = "Documentation"
      generate_secret              = true
      callback_urls                = ["https://docs.lodge104.net/_api/auth/8ba697f8-a909-423e-84cd-9c1bbb0b5cdc/callback"]
      logout_urls                  = ["https://docs.lodge104.net"]
      explicit_auth_flows          = ["ALLOW_REFRESH_TOKEN_AUTH"]
      supported_identity_providers = ["Slack"]
    }
    # Traditional (server-side) web app: confidential client with a secret,
    # authorization code flow. Uses Cognito-provided managed login branding.
    wordpress = {
      name                         = "WordPress"
      generate_secret              = true
      callback_urls                = ["https://lodge104.net/wp-admin/admin-ajax.php?action=openid-connect-authorize"]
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
