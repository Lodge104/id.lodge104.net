# -----------------------------------------------------------------------------
# User pool
# -----------------------------------------------------------------------------
variable "name" {
  description = "User pool name."
  type        = string
}

variable "name_prefix" {
  description = "Prefix used to name supporting resources (IAM role, etc.)."
  type        = string
}

variable "existing_user_pool_id" {
  description = <<-EOT
    ID of a user pool that already exists and is NOT managed by this module.
    Leave null to create and manage the pool. Used for prod, whose pool uses a
    customer-managed multi-region KMS key that the AWS provider can't express
    (updating it through Terraform fails). When set, the pool-level settings
    below (password policy, MFA, schema, Lambda trigger, ...) are ignored; they
    must be changed with the AWS CLI/console.
  EOT
  type        = string
  default     = null
}

variable "deletion_protection" {
  description = "ACTIVE or INACTIVE."
  type        = string
  default     = "ACTIVE"
}

variable "user_pool_tier" {
  description = "LITE, ESSENTIALS, or PLUS."
  type        = string
  default     = "ESSENTIALS"
}

variable "mfa_configuration" {
  description = "OFF, ON, or OPTIONAL."
  type        = string
  default     = "OPTIONAL"
}

variable "username_attributes" {
  type    = list(string)
  default = ["email"]
}

variable "auto_verified_attributes" {
  type    = list(string)
  default = ["email"]
}

variable "allowed_first_auth_factors" {
  type    = list(string)
  default = ["PASSWORD"]
}

variable "password_policy" {
  type = object({
    minimum_length                   = number
    password_history_size            = optional(number, 0)
    require_lowercase                = bool
    require_numbers                  = bool
    require_symbols                  = bool
    require_uppercase                = bool
    temporary_password_validity_days = number
  })
}

variable "recovery_mechanisms" {
  description = "Account recovery mechanisms, name => priority."
  type        = map(number)
  default     = { verified_email = 1 }
}

variable "allow_admin_create_user_only" {
  type    = bool
  default = true
}

variable "device_configuration" {
  type = object({
    challenge_required_on_new_device      = bool
    device_only_remembered_on_user_prompt = bool
  })
}

variable "email_configuration" {
  description = "SES email sending configuration. Null uses the Cognito default sender."
  type = object({
    configuration_set      = optional(string)
    email_sending_account  = string
    from_email_address     = optional(string)
    reply_to_email_address = optional(string)
    source_arn             = optional(string)
  })
  default = null
}

variable "default_email_option" {
  type    = string
  default = "CONFIRM_WITH_CODE"
}

variable "schema" {
  description = "User pool schema attributes."
  type = list(object({
    name                     = string
    attribute_data_type      = string
    developer_only_attribute = optional(bool, false)
    mutable                  = optional(bool, true)
    required                 = optional(bool, false)
    string_min_length        = optional(string)
    string_max_length        = optional(string)
  }))
  default = []
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "user_pool_kms_key_arn" {
  description = <<-EOT
    KMS key ARN used by the user pool (only for existing pools managed outside
    this module, e.g. prod). The pre token generation Lambda needs
    kms:Decrypt to write the cached custom:slack_handle attribute. Leave null
    for Terraform-managed pools (no explicit key policy is required there).
  EOT
  type        = string
  default     = null
}

variable "slack_group_sync" {
  description = <<-EOT
    One-way sync of Slack usergroups into Cognito user pool groups. Each
    usergroup becomes a Cognito group named by its handle. Membership is only
    applied to users who already exist in the pool (matched by Slack user ID);
    new users are picked up on later runs. Null disables the sync.
  EOT
  type = object({
    schedule_expression = optional(string, "rate(15 minutes)")
  })
  default = null
}

variable "wikijs_group_sync" {
  description = <<-EOT
    One-way sync of Cognito groups into Wiki.js groups. The API key is read
    from a Secrets Manager secret with {"api_url": "...", "api_key": "..."}.
    New groups copy permissions/rules from the template group; sync-managed
    groups get refreshed when the template changes. Groups in
    protected_groups (e.g. admins) are never modified or deleted. Membership
    is left to the Wiki.js OIDC strategy, which maps the cognito:groups claim.
    Null disables the sync.
  EOT
  type = object({
    secret_id           = string
    schedule_expression = optional(string, "rate(15 minutes)")
    template_group_name = optional(string, "Group Manager")
    protected_groups    = optional(list(string), [])
  })
  default = null
}

variable "slack" {
  description = <<-EOT
    Slack ("Sign in with Slack", OIDC) federation. Null disables it. The module
    creates an empty Secrets Manager secret (<name_prefix>/idp/slack); fill it
    in manually with JSON {"client_id": "...", "client_secret": "..."} before
    the identity provider can be applied.

    allowed_team_id is the Slack workspace ID (starts with "T") that is allowed
    to sign in. A pre sign-up Lambda rejects any other workspace; the pool must
    also declare a mutable custom attribute named slack_team_id.
  EOT
  type = object({
    allowed_team_id   = string
    authorize_scopes  = optional(string, "openid email profile")
    attribute_mapping = map(string)
  })
  default = null

  validation {
    condition     = var.slack == null ? true : can(regex("^T[A-Z0-9]{7,}$", var.slack.allowed_team_id))
    error_message = "slack.allowed_team_id must be your Slack workspace ID (starts with T, e.g. T0123ABC456). Set it in _common/cognito.hcl."
  }
}

variable "secret_recovery_window_in_days" {
  description = "Recovery window for the Slack credentials secret (0 = delete immediately, for disposable envs)."
  type        = number
  default     = 30
}

# -----------------------------------------------------------------------------
# SMS (MFA / account recovery)
# -----------------------------------------------------------------------------
variable "sms_configuration" {
  description = <<-EOT
    Existing SNS caller role to use for SMS. When null, the module creates a
    dedicated IAM role for Cognito to publish SMS via SNS.
  EOT
  type = object({
    sns_caller_arn = string
    external_id    = string
  })
  default = null
}

# -----------------------------------------------------------------------------
# Domains / DNS
# -----------------------------------------------------------------------------
variable "parent_zone_name" {
  description = "Existing public Route53 zone that hosts the custom domain records (e.g. lodge104.net)."
  type        = string
}

variable "custom_domain" {
  description = "Custom domain for managed login (e.g. id.lodge104.net)."
  type        = string
}

variable "enable_ipv6" {
  description = "Publish an AAAA alias for the custom domain (Cognito's CloudFront distribution supports IPv6)."
  type        = bool
  default     = true
}

variable "certificate_arn" {
  description = "Existing us-east-1 ACM certificate ARN for the custom domain. When null, the module creates and DNS-validates one."
  type        = string
  default     = null
}

variable "domain_prefix" {
  description = "Optional Cognito prefix domain (<prefix>.auth.us-east-1.amazoncognito.com). Null to skip."
  type        = string
  default     = null
}

variable "managed_login_version" {
  type    = number
  default = 2
}

# -----------------------------------------------------------------------------
# App clients + managed login branding
# -----------------------------------------------------------------------------
variable "clients" {
  description = <<-EOT
    App clients keyed by a stable identifier. branding_settings is a
    managed-login branding settings JSON document (string); when null the
    client uses Cognito-provided branding values.
  EOT
  type = map(object({
    name                                          = string
    generate_secret                               = optional(bool, true)
    callback_urls                                 = optional(list(string), [])
    logout_urls                                   = optional(list(string), [])
    allowed_oauth_flows                           = optional(list(string), ["code"])
    allowed_oauth_scopes                          = optional(list(string), ["email", "openid", "phone", "profile"])
    explicit_auth_flows                           = optional(list(string), ["ALLOW_REFRESH_TOKEN_AUTH"])
    supported_identity_providers                  = optional(list(string), ["Slack"])
    access_token_validity                         = optional(number, 60)
    id_token_validity                             = optional(number, 60)
    refresh_token_validity                        = optional(number, 5)
    auth_session_validity                         = optional(number, 3)
    prevent_user_existence_errors                 = optional(string, "ENABLED")
    enable_token_revocation                       = optional(bool, true)
    enable_propagate_additional_user_context_data = optional(bool, false)
    branding_settings                             = optional(string)
  }))
  default = {}
}
