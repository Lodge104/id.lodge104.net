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
# Federation
# -----------------------------------------------------------------------------
variable "apple" {
  description = <<-EOT
    Sign in with Apple configuration. Null disables the provider.
    private_key_secret_id is the Secrets Manager secret holding the .p8
    private key (PEM text). It is only read when set, and changes to the key
    are ignored after creation (rotate via the secret + taint, or console).
  EOT
  type = object({
    client_id             = string
    team_id               = string
    key_id                = string
    authorize_scopes      = optional(string, "email name")
    private_key_secret_id = optional(string)
    attribute_mapping     = map(string)
  })
  default = null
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
    explicit_auth_flows                           = optional(list(string), ["ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_AUTH"])
    supported_identity_providers                  = optional(list(string), ["COGNITO"])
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
