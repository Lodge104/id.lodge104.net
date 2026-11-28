data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

data "aws_route53_zone" "parent" {
  name         = var.parent_zone_name
  private_zone = false
}

locals {
  create_sms_role = var.sms_configuration == null
  create_cert     = var.certificate_arn == null

  sms_external_id = local.create_sms_role ? "${var.name_prefix}-cognito-sms" : var.sms_configuration.external_id
  sms_caller_arn  = local.create_sms_role ? aws_iam_role.sms[0].arn : var.sms_configuration.sns_caller_arn

  certificate_arn = local.create_cert ? aws_acm_certificate_validation.this[0].certificate_arn : var.certificate_arn
}

# -----------------------------------------------------------------------------
# SMS role (only when an existing role isn't supplied)
# -----------------------------------------------------------------------------
resource "aws_iam_role" "sms" {
  count = local.create_sms_role ? 1 : 0

  name = "${var.name_prefix}-cognito-sms"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cognito-idp.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = {
          "sts:ExternalId"    = "${var.name_prefix}-cognito-sms"
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy" "sms" {
  count = local.create_sms_role ? 1 : 0

  name = "sns-publish"
  role = aws_iam_role.sms[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sns:Publish"
      Resource = "*"
    }]
  })
}

# -----------------------------------------------------------------------------
# User pool
# -----------------------------------------------------------------------------
resource "aws_cognito_user_pool" "this" {
  name                     = var.name
  deletion_protection      = var.deletion_protection
  user_pool_tier           = var.user_pool_tier
  mfa_configuration        = var.mfa_configuration
  username_attributes      = var.username_attributes
  auto_verified_attributes = var.auto_verified_attributes
  tags                     = var.tags

  username_configuration {
    case_sensitive = false
  }

  sign_in_policy {
    allowed_first_auth_factors = var.allowed_first_auth_factors
  }

  password_policy {
    minimum_length                   = var.password_policy.minimum_length
    password_history_size            = var.password_policy.password_history_size
    require_lowercase                = var.password_policy.require_lowercase
    require_numbers                  = var.password_policy.require_numbers
    require_symbols                  = var.password_policy.require_symbols
    require_uppercase                = var.password_policy.require_uppercase
    temporary_password_validity_days = var.password_policy.temporary_password_validity_days
  }

  account_recovery_setting {
    dynamic "recovery_mechanism" {
      for_each = var.recovery_mechanisms
      content {
        name     = recovery_mechanism.key
        priority = recovery_mechanism.value
      }
    }
  }

  admin_create_user_config {
    allow_admin_create_user_only = var.allow_admin_create_user_only
  }

  device_configuration {
    challenge_required_on_new_device      = var.device_configuration.challenge_required_on_new_device
    device_only_remembered_on_user_prompt = var.device_configuration.device_only_remembered_on_user_prompt
  }

  dynamic "email_configuration" {
    for_each = var.email_configuration == null ? [] : [var.email_configuration]
    content {
      configuration_set      = email_configuration.value.configuration_set
      email_sending_account  = email_configuration.value.email_sending_account
      from_email_address     = email_configuration.value.from_email_address
      reply_to_email_address = email_configuration.value.reply_to_email_address
      source_arn             = email_configuration.value.source_arn
    }
  }

  sms_configuration {
    external_id    = local.sms_external_id
    sns_caller_arn = local.sms_caller_arn
    sns_region     = data.aws_region.current.region
  }

  software_token_mfa_configuration {
    enabled = true
  }

  user_attribute_update_settings {
    attributes_require_verification_before_update = var.auto_verified_attributes
  }

  verification_message_template {
    default_email_option = var.default_email_option
  }

  dynamic "schema" {
    for_each = var.schema
    content {
      name                     = schema.value.name
      attribute_data_type      = schema.value.attribute_data_type
      developer_only_attribute = schema.value.developer_only_attribute
      mutable                  = schema.value.mutable
      required                 = schema.value.required

      dynamic "string_attribute_constraints" {
        for_each = schema.value.attribute_data_type == "String" ? [1] : []
        content {
          min_length = schema.value.string_min_length
          max_length = schema.value.string_max_length
        }
      }
    }
  }

  # Cognito does not allow modifying schema attributes after creation; any
  # change here would otherwise force a destroy/recreate of the pool (and
  # every user in it).
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [schema]
  }
}

# -----------------------------------------------------------------------------
# Federation – Sign in with Apple
# -----------------------------------------------------------------------------
data "aws_secretsmanager_secret_version" "apple_private_key" {
  count     = try(var.apple.private_key_secret_id, null) != null ? 1 : 0
  secret_id = var.apple.private_key_secret_id
}

resource "aws_cognito_identity_provider" "apple" {
  count = var.apple == null ? 0 : 1

  user_pool_id  = aws_cognito_user_pool.this.id
  provider_name = "SignInWithApple"
  provider_type = "SignInWithApple"

  provider_details = merge(
    {
      attributes_url_add_attributes = "false"
      authorize_scopes              = var.apple.authorize_scopes
      authorize_url                 = "https://appleid.apple.com/auth/authorize"
      client_id                     = var.apple.client_id
      key_id                        = var.apple.key_id
      oidc_issuer                   = "https://appleid.apple.com"
      team_id                       = var.apple.team_id
      token_request_method          = "POST"
      token_url                     = "https://appleid.apple.com/auth/token"
    },
    length(data.aws_secretsmanager_secret_version.apple_private_key) > 0 ? {
      private_key = data.aws_secretsmanager_secret_version.apple_private_key[0].secret_string
    } : {}
  )

  attribute_mapping = var.apple.attribute_mapping

  # Cognito never returns private_key on read, so ignore it after creation.
  lifecycle {
    ignore_changes = [provider_details["private_key"]]
  }
}

# -----------------------------------------------------------------------------
# App clients
# -----------------------------------------------------------------------------
resource "aws_cognito_user_pool_client" "this" {
  for_each = var.clients

  user_pool_id = aws_cognito_user_pool.this.id
  name         = each.value.name

  generate_secret                               = each.value.generate_secret
  callback_urls                                 = each.value.callback_urls
  logout_urls                                   = each.value.logout_urls
  allowed_oauth_flows_user_pool_client          = true
  allowed_oauth_flows                           = each.value.allowed_oauth_flows
  allowed_oauth_scopes                          = each.value.allowed_oauth_scopes
  explicit_auth_flows                           = each.value.explicit_auth_flows
  supported_identity_providers                  = each.value.supported_identity_providers
  access_token_validity                         = each.value.access_token_validity
  id_token_validity                             = each.value.id_token_validity
  refresh_token_validity                        = each.value.refresh_token_validity
  auth_session_validity                         = each.value.auth_session_validity
  prevent_user_existence_errors                 = each.value.prevent_user_existence_errors
  enable_token_revocation                       = each.value.enable_token_revocation
  enable_propagate_additional_user_context_data = each.value.enable_propagate_additional_user_context_data

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }

  # generate_secret is ForceNew and is not populated on import -- without
  # this, importing an existing confidential client would plan a replacement
  # (new client ID + secret).
  lifecycle {
    ignore_changes = [generate_secret]
  }

  depends_on = [aws_cognito_identity_provider.apple]
}

# -----------------------------------------------------------------------------
# Managed login branding (one per client)
# -----------------------------------------------------------------------------
resource "aws_cognito_managed_login_branding" "this" {
  for_each = var.clients

  user_pool_id = aws_cognito_user_pool.this.id
  client_id    = aws_cognito_user_pool_client.this[each.key].id

  settings                    = each.value.branding_settings == null ? null : jsonencode(jsondecode(each.value.branding_settings))
  use_cognito_provided_values = each.value.branding_settings == null ? true : null
}

# -----------------------------------------------------------------------------
# Domains
# -----------------------------------------------------------------------------
resource "aws_cognito_user_pool_domain" "prefix" {
  count = var.domain_prefix == null ? 0 : 1

  domain                = var.domain_prefix
  user_pool_id          = aws_cognito_user_pool.this.id
  managed_login_version = var.managed_login_version
}

resource "aws_acm_certificate" "this" {
  count = local.create_cert ? 1 : 0

  domain_name       = var.custom_domain
  validation_method = "DNS"
  tags              = var.tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each = local.create_cert ? {
    for dvo in aws_acm_certificate.this[0].domain_validation_options : dvo.domain_name => dvo
  } : {}

  zone_id         = data.aws_route53_zone.parent.zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "this" {
  count = local.create_cert ? 1 : 0

  certificate_arn         = aws_acm_certificate.this[0].arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}

resource "aws_cognito_user_pool_domain" "custom" {
  domain                = var.custom_domain
  certificate_arn       = local.certificate_arn
  user_pool_id          = aws_cognito_user_pool.this.id
  managed_login_version = var.managed_login_version
}

resource "aws_route53_record" "custom_domain" {
  zone_id = data.aws_route53_zone.parent.zone_id
  name    = var.custom_domain
  type    = "A"

  alias {
    name                   = aws_cognito_user_pool_domain.custom.cloudfront_distribution
    zone_id                = aws_cognito_user_pool_domain.custom.cloudfront_distribution_zone_id
    evaluate_target_health = false
  }
}
