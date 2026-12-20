# -----------------------------------------------------------------------------
# Shared Cognito configuration – identical across dev and prod.
# Values mirror the live prod pool (us-east-1_6cpPJtBG3) so dev is a faithful
# replica; env-specific values live in <env>/env.hcl.
# -----------------------------------------------------------------------------
locals {
  user_pool_tier             = "ESSENTIALS"
  mfa_configuration          = "OPTIONAL"
  username_attributes        = ["email"]
  auto_verified_attributes   = ["email"]
  allowed_first_auth_factors = ["PASSWORD", "WEB_AUTHN"]

  password_policy = {
    minimum_length                   = 8
    password_history_size            = 0
    require_lowercase                = true
    require_numbers                  = true
    require_symbols                  = true
    require_uppercase                = true
    temporary_password_validity_days = 7
  }

  recovery_mechanisms = {
    verified_phone_number = 1
    verified_email        = 2
  }

  allow_admin_create_user_only = true

  device_configuration = {
    challenge_required_on_new_device      = true
    device_only_remembered_on_user_prompt = true
  }

  # Standard attributes are implicit; the required email attribute matches the
  # live pool. slack_team_id (custom:slack_team_id) holds the Slack workspace ID
  # for the sign-in restriction, and slack_handle (custom:slack_handle) caches
  # the user's Slack @handle for the `slack_handle` claim (see the pre token
  # generation Lambda). Custom attributes can be added but never changed or
  # removed.
  schema = [
    {
      name                = "email"
      attribute_data_type = "String"
      required            = true
      string_min_length   = "0"
      string_max_length   = "2048"
    },
    {
      name                = "slack_team_id"
      attribute_data_type = "String"
      mutable             = true
      string_min_length   = "1"
      string_max_length   = "32"
    },
    {
      name                = "slack_handle"
      attribute_data_type = "String"
      mutable             = true
      string_min_length   = "1"
      string_max_length   = "64"
    },
  ]

  # SES identity shared by every env.
  email_configuration = {
    configuration_set      = "lodge104-ses"
    email_sending_account  = "DEVELOPER"
    from_email_address     = "Occoneechee Lodge <support@lodge104.net>"
    reply_to_email_address = "support@lodge104.net"
    source_arn             = "arn:aws:ses:us-east-1:423971488961:identity/support@lodge104.net"
  }

  # Sign in with Slack (OIDC). Claims: https://api.slack.com/authentication/sign-in-with-slack
  slack = {
    # Slack workspace ID (T...) allowed to sign in: lodge104.slack.com.
    allowed_team_id  = "T087CD7RP"
    authorize_scopes = "openid email profile"
    attribute_mapping = {
      email          = "email"
      email_verified = "email_verified"
      family_name    = "family_name"
      given_name     = "given_name"
      name           = "name"
      picture        = "picture"
      username       = "sub"
    }
  }
}
