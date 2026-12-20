data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

data "aws_route53_zone" "parent" {
  name         = var.parent_zone_name
  private_zone = false
}

locals {
  # When existing_user_pool_id is set the pool is NOT managed here (prod: its
  # customer-managed multi-region KMS key can't be expressed by the AWS
  # provider, so any pool update fails). Everything else attaches to it by ID.
  manage_pool   = var.existing_user_pool_id == null
  user_pool_id  = local.manage_pool ? aws_cognito_user_pool.this[0].id : var.existing_user_pool_id
  user_pool_arn = local.manage_pool ? aws_cognito_user_pool.this[0].arn : "arn:aws:cognito-idp:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userpool/${var.existing_user_pool_id}"
  user_pool_url = local.manage_pool ? aws_cognito_user_pool.this[0].endpoint : "cognito-idp.${data.aws_region.current.region}.amazonaws.com/${var.existing_user_pool_id}"

  create_sms_role = local.manage_pool && var.sms_configuration == null
  create_cert     = var.certificate_arn == null

  sms_external_id = local.create_sms_role ? "${var.name_prefix}-cognito-sms" : try(var.sms_configuration.external_id, null)
  sms_caller_arn  = local.create_sms_role ? aws_iam_role.sms[0].arn : try(var.sms_configuration.sns_caller_arn, null)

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
# User pool (skipped when existing_user_pool_id is set)
# -----------------------------------------------------------------------------
moved {
  from = aws_cognito_user_pool.this
  to   = aws_cognito_user_pool.this[0]
}

resource "aws_cognito_user_pool" "this" {
  count = local.manage_pool ? 1 : 0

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

  dynamic "lambda_config" {
    for_each = var.slack == null ? [] : [1]
    content {
      pre_sign_up          = aws_lambda_function.pre_sign_up[0].arn
      pre_token_generation = aws_lambda_function.pre_token_generation[0].arn
    }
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
  # every user in it). The imported prod pool also reports ~20 built-in
  # attributes that the config deliberately doesn't list. Consequence: schema
  # edits never apply to an existing pool -- custom attributes must be added
  # with `aws cognito-idp add-custom-attributes` (see README).
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [schema]
  }
}

# -----------------------------------------------------------------------------
# Workspace restriction: pre sign-up Lambda
# -----------------------------------------------------------------------------
data "archive_file" "pre_sign_up" {
  count = var.slack == null ? 0 : 1

  type        = "zip"
  source_file = "${path.module}/lambda/pre_sign_up.py"
  output_path = "${path.module}/lambda/pre_sign_up.zip"
}

resource "aws_iam_role" "pre_sign_up" {
  count = var.slack == null ? 0 : 1

  name = "${var.name_prefix}-cognito-pre-sign-up"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "pre_sign_up_logs" {
  count = var.slack == null ? 0 : 1

  role       = aws_iam_role.pre_sign_up[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_lambda_function" "pre_sign_up" {
  count = var.slack == null ? 0 : 1

  function_name    = "${var.name_prefix}-cognito-pre-sign-up"
  role             = aws_iam_role.pre_sign_up[0].arn
  handler          = "pre_sign_up.handler"
  runtime          = "python3.12"
  filename         = data.archive_file.pre_sign_up[0].output_path
  source_code_hash = data.archive_file.pre_sign_up[0].output_base64sha256
  timeout          = 5
  tags             = var.tags

  environment {
    variables = {
      ALLOWED_SLACK_TEAM_ID = var.slack.allowed_team_id
    }
  }

  depends_on = [aws_iam_role_policy_attachment.pre_sign_up_logs]
}

resource "aws_lambda_permission" "cognito_pre_sign_up" {
  count = var.slack == null ? 0 : 1

  statement_id  = "AllowCognitoInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.pre_sign_up[0].function_name
  principal     = "cognito-idp.amazonaws.com"
  source_arn    = local.user_pool_arn
}

# -----------------------------------------------------------------------------
# Slack handle claim: pre token generation Lambda
# -----------------------------------------------------------------------------
# Slack's OIDC userInfo doesn't expose the @handle, so the Lambda reads it from
# the Slack Web API (users.info), caches it as custom:slack_handle, and adds it
# to ID tokens as the `slack_handle` claim. The bot token is a separate secret
# (xoxb-..., users:read) from the OIDC client credentials.
data "archive_file" "pre_token_generation" {
  count = var.slack == null ? 0 : 1

  type        = "zip"
  source_file = "${path.module}/lambda/pre_token_generation.py"
  output_path = "${path.module}/lambda/pre_token_generation.zip"
}

# The Lambda tolerates a missing value: it falls back to the cached handle, so
# plan/apply doesn't require the secret to be populated first.
resource "aws_secretsmanager_secret" "slack_bot" {
  count = var.slack == null ? 0 : 1

  name                    = "${var.name_prefix}/idp/slack-bot"
  description             = "Slack bot token for handle lookup. JSON: {\"bot_token\":\"xoxb-...\"}"
  recovery_window_in_days = var.secret_recovery_window_in_days
  tags                    = var.tags
}

resource "aws_iam_role" "pre_token_generation" {
  count = var.slack == null ? 0 : 1

  name = "${var.name_prefix}-cognito-pre-token-generation"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "pre_token_generation_logs" {
  count = var.slack == null ? 0 : 1

  role       = aws_iam_role.pre_token_generation[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "pre_token_generation" {
  count = var.slack == null ? 0 : 1

  name = "slack-handle-claims"
  role = aws_iam_role.pre_token_generation[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = aws_secretsmanager_secret.slack_bot[0].arn
      },
      {
        Effect   = "Allow"
        Action   = "cognito-idp:AdminUpdateUserAttributes"
        Resource = var.existing_user_pool_id != null ? "arn:aws:cognito-idp:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userpool/${var.existing_user_pool_id}" : "arn:aws:cognito-idp:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userpool/*"
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
        Resource = var.user_pool_kms_key_arn != null ? var.user_pool_kms_key_arn : "arn:aws:kms:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:key/*"
      },
    ]
  })
}

resource "aws_lambda_function" "pre_token_generation" {
  count = var.slack == null ? 0 : 1

  function_name    = "${var.name_prefix}-cognito-pre-token-generation"
  role             = aws_iam_role.pre_token_generation[0].arn
  handler          = "pre_token_generation.handler"
  runtime          = "python3.12"
  filename         = data.archive_file.pre_token_generation[0].output_path
  source_code_hash = data.archive_file.pre_token_generation[0].output_base64sha256
  timeout          = 5
  tags             = var.tags

  environment {
    variables = {
      SLACK_BOT_SECRET_ID = aws_secretsmanager_secret.slack_bot[0].name
    }
  }

  depends_on = [aws_iam_role_policy_attachment.pre_token_generation_logs]
}

resource "aws_lambda_permission" "cognito_pre_token_generation" {
  count = var.slack == null ? 0 : 1

  statement_id  = "AllowCognitoInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.pre_token_generation[0].function_name
  principal     = "cognito-idp.amazonaws.com"
  source_arn    = local.user_pool_arn
}
# Empty container only -- the Slack app's credentials are entered manually
# (console/CLI) so they never live in HCL. Terraform does not manage the secret
# version. Expected value: JSON {"client_id":"...","client_secret":"..."}
resource "aws_secretsmanager_secret" "slack" {
  count = var.slack == null ? 0 : 1

  name                    = "${var.name_prefix}/idp/slack"
  description             = "Slack app OAuth credentials for Cognito. JSON: {\"client_id\":\"...\",\"client_secret\":\"...\"}"
  recovery_window_in_days = var.secret_recovery_window_in_days
  tags                    = var.tags
}

# Reads the manually entered value. Fails until a value has been stored, so on
# a first run apply the secret alone:
#   terragrunt apply -target='aws_secretsmanager_secret.slack'
data "aws_secretsmanager_secret_version" "slack" {
  count = var.slack == null ? 0 : 1

  secret_id = aws_secretsmanager_secret.slack[0].id
}

locals {
  slack_credentials = var.slack == null ? null : jsondecode(data.aws_secretsmanager_secret_version.slack[0].secret_string)
}

# Cognito has no native Slack type; Slack is a standard OIDC provider
# (discovery document at https://slack.com/.well-known/openid-configuration).
resource "aws_cognito_identity_provider" "slack" {
  count = var.slack == null ? 0 : 1

  user_pool_id  = local.user_pool_id
  provider_name = "Slack"
  provider_type = "OIDC"

  provider_details = {
    client_id                 = local.slack_credentials.client_id
    client_secret             = local.slack_credentials.client_secret
    oidc_issuer               = "https://slack.com"
    authorize_scopes          = var.slack.authorize_scopes
    attributes_request_method = "GET"

    # Cognito sets this itself on OIDC providers; declaring it avoids a
    # perpetual diff that would try to remove it.
    attributes_url_add_attributes = "false"
  }

  attribute_mapping = merge(var.slack.attribute_mapping, {
    "custom:slack_team_id" = "https://slack.com/team_id"
  })

  # Cognito never returns the client secret on read. To rotate it, update the
  # secret and run:
  #   terragrunt apply -replace='aws_cognito_identity_provider.slack[0]'
  lifecycle {
    ignore_changes = [provider_details["client_secret"]]
  }
}

# -----------------------------------------------------------------------------
# App clients
# -----------------------------------------------------------------------------
resource "aws_cognito_user_pool_client" "this" {
  for_each = var.clients

  user_pool_id = local.user_pool_id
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

  depends_on = [aws_cognito_identity_provider.slack]
}

# -----------------------------------------------------------------------------
# Managed login branding (one per client)
# -----------------------------------------------------------------------------
resource "aws_cognito_managed_login_branding" "this" {
  for_each = var.clients

  user_pool_id = local.user_pool_id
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
  user_pool_id          = local.user_pool_id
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
  user_pool_id          = local.user_pool_id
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

# Cognito's CloudFront distribution serves the same content over IPv6 (it
# publishes AAAA records), so mirror the alias as AAAA. This only affects DNS:
# clients choose IPv6 when available and fall back to the A record otherwise.
resource "aws_route53_record" "custom_domain_ipv6" {
  count = var.enable_ipv6 ? 1 : 0

  zone_id = data.aws_route53_zone.parent.zone_id
  name    = var.custom_domain
  type    = "AAAA"

  alias {
    name                   = aws_cognito_user_pool_domain.custom.cloudfront_distribution
    zone_id                = aws_cognito_user_pool_domain.custom.cloudfront_distribution_zone_id
    evaluate_target_health = false
  }
}

# -----------------------------------------------------------------------------
# Slack usergroup -> Cognito group sync (scheduled Lambda, one-way)
# -----------------------------------------------------------------------------
# Slack usergroups are the source of truth. Each usergroup becomes a Cognito
# group named by its handle, and membership is only applied to users who have
# already signed in to the pool (matched by Slack user ID). The Lambda owns
# only groups carrying its description marker; groups managed by Terraform
# (e.g. `docs`) or created by hand are left untouched.
locals {
  slack_group_sync_enabled = var.slack != null && var.slack_group_sync != null
}

data "archive_file" "sync_slack_groups" {
  count = local.slack_group_sync_enabled ? 1 : 0

  type        = "zip"
  source_file = "${path.module}/lambda/sync_slack_groups.py"
  output_path = "${path.module}/lambda/sync_slack_groups.zip"
}

resource "aws_iam_role" "sync_slack_groups" {
  count = local.slack_group_sync_enabled ? 1 : 0

  name = "${var.name_prefix}-cognito-sync-slack-groups"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "sync_slack_groups_logs" {
  count = local.slack_group_sync_enabled ? 1 : 0

  role       = aws_iam_role.sync_slack_groups[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "sync_slack_groups" {
  count = local.slack_group_sync_enabled ? 1 : 0

  name = "slack-group-sync"
  role = aws_iam_role.sync_slack_groups[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = aws_secretsmanager_secret.slack_bot[0].arn
      },
      {
        Effect = "Allow"
        Action = [
          "cognito-idp:ListGroups",
          "cognito-idp:ListUsers",
          "cognito-idp:ListUsersInGroup",
          "cognito-idp:CreateGroup",
          "cognito-idp:DeleteGroup",
          "cognito-idp:AdminAddUserToGroup",
          "cognito-idp:AdminRemoveUserFromGroup",
        ]
        Resource = var.existing_user_pool_id != null ? "arn:aws:cognito-idp:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userpool/${var.existing_user_pool_id}" : "arn:aws:cognito-idp:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userpool/*"
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
        Resource = var.user_pool_kms_key_arn != null ? var.user_pool_kms_key_arn : "arn:aws:kms:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:key/*"
      },
    ]
  })
}

resource "aws_lambda_function" "sync_slack_groups" {
  count = local.slack_group_sync_enabled ? 1 : 0

  function_name    = "${var.name_prefix}-cognito-sync-slack-groups"
  role             = aws_iam_role.sync_slack_groups[0].arn
  handler          = "sync_slack_groups.handler"
  runtime          = "python3.12"
  filename         = data.archive_file.sync_slack_groups[0].output_path
  source_code_hash = data.archive_file.sync_slack_groups[0].output_base64sha256
  timeout          = 60
  tags             = var.tags

  environment {
    variables = {
      SLACK_BOT_SECRET_ID = aws_secretsmanager_secret.slack_bot[0].name
      USER_POOL_ID        = local.user_pool_id
    }
  }

  depends_on = [aws_iam_role_policy_attachment.sync_slack_groups_logs]
}

resource "aws_cloudwatch_event_rule" "sync_slack_groups" {
  count = local.slack_group_sync_enabled ? 1 : 0

  name                = "${var.name_prefix}-sync-slack-groups"
  description         = "One-way sync of Slack usergroups into Cognito groups"
  schedule_expression = var.slack_group_sync.schedule_expression
  tags                = var.tags
}

resource "aws_cloudwatch_event_target" "sync_slack_groups" {
  count = local.slack_group_sync_enabled ? 1 : 0

  rule      = aws_cloudwatch_event_rule.sync_slack_groups[0].name
  target_id = "sync-slack-groups"
  arn       = aws_lambda_function.sync_slack_groups[0].arn
}

resource "aws_lambda_permission" "sync_slack_groups" {
  count = local.slack_group_sync_enabled ? 1 : 0

  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.sync_slack_groups[0].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.sync_slack_groups[0].arn
}

# -----------------------------------------------------------------------------
# Cognito groups -> Wiki.js groups (scheduled Lambda, one-way)
# -----------------------------------------------------------------------------
# Mirrors every Cognito group (the Slack usergroups synced above) into Wiki.js
# by name. Membership is intentionally not managed: the Wiki.js OIDC strategy
# maps the `cognito:groups` claim onto these groups at sign-in. New groups copy
# permissions and page rules from the template group; only groups carrying the
# sync marker rule are ever deleted.
locals {
  wikijs_group_sync_enabled = var.wikijs_group_sync != null
}

data "archive_file" "sync_wikijs_groups" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  type        = "zip"
  source_file = "${path.module}/lambda/sync_wikijs_groups.py"
  output_path = "${path.module}/lambda/sync_wikijs_groups.zip"
}

resource "aws_iam_role" "sync_wikijs_groups" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  name = "${var.name_prefix}-cognito-sync-wikijs-groups"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "sync_wikijs_groups_logs" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  role       = aws_iam_role.sync_wikijs_groups[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "sync_wikijs_groups" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  name = "wikijs-group-sync"
  role = aws_iam_role.sync_wikijs_groups[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = "arn:aws:secretsmanager:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:secret:${var.wikijs_group_sync.secret_id}-*"
      },
      {
        Effect   = "Allow"
        Action   = "cognito-idp:ListGroups"
        Resource = var.existing_user_pool_id != null ? "arn:aws:cognito-idp:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userpool/${var.existing_user_pool_id}" : "arn:aws:cognito-idp:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userpool/*"
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
        Resource = var.user_pool_kms_key_arn != null ? var.user_pool_kms_key_arn : "arn:aws:kms:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:key/*"
      },
    ]
  })
}

resource "aws_lambda_function" "sync_wikijs_groups" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  function_name    = "${var.name_prefix}-cognito-sync-wikijs-groups"
  role             = aws_iam_role.sync_wikijs_groups[0].arn
  handler          = "sync_wikijs_groups.handler"
  runtime          = "python3.12"
  filename         = data.archive_file.sync_wikijs_groups[0].output_path
  source_code_hash = data.archive_file.sync_wikijs_groups[0].output_base64sha256
  timeout          = 60
  tags             = var.tags

  environment {
    variables = {
      WIKIJS_SECRET_ID    = var.wikijs_group_sync.secret_id
      USER_POOL_ID        = local.user_pool_id
      TEMPLATE_GROUP_NAME = var.wikijs_group_sync.template_group_name
      PROTECTED_GROUPS    = join(",", var.wikijs_group_sync.protected_groups)
    }
  }

  depends_on = [aws_iam_role_policy_attachment.sync_wikijs_groups_logs]
}

resource "aws_cloudwatch_event_rule" "sync_wikijs_groups" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  name                = "${var.name_prefix}-sync-wikijs-groups"
  description         = "One-way sync of Cognito groups into Wiki.js groups"
  schedule_expression = var.wikijs_group_sync.schedule_expression
  tags                = var.tags
}

resource "aws_cloudwatch_event_target" "sync_wikijs_groups" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  rule      = aws_cloudwatch_event_rule.sync_wikijs_groups[0].name
  target_id = "sync-wikijs-groups"
  arn       = aws_lambda_function.sync_wikijs_groups[0].arn
}

resource "aws_lambda_permission" "sync_wikijs_groups" {
  count = local.wikijs_group_sync_enabled ? 1 : 0

  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.sync_wikijs_groups[0].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.sync_wikijs_groups[0].arn
}
