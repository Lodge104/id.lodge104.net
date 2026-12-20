locals {
  common       = read_terragrunt_config("${get_repo_root()}/_common/cognito.hcl").locals
  env_vars     = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
  project_vars = read_terragrunt_config(find_in_parent_folders("project.hcl")).locals

  env = local.env_vars.env

  # prod serves id.lodge104.net directly; other envs serve <env>.id.lodge104.net.
  custom_domain = local.env == "prod" ? local.project_vars.app_domain : "${local.env}.${local.project_vars.app_domain}"

  # Resolve each client's branding_file to the JSON contents so the module
  # doesn't depend on paths relative to the .terragrunt-cache directory.
  clients = {
    for k, c in local.env_vars.clients : k => merge(
      { for ck, cv in c : ck => cv if ck != "branding_file" },
      { branding_settings = try(file("${get_repo_root()}/_common/branding/${c.branding_file}"), null) }
    )
  }
}

terraform {
  source = "${get_repo_root()}//_modules/cognito"
}

inputs = {
  name                  = local.env_vars.user_pool_name
  existing_user_pool_id = try(local.env_vars.existing_user_pool_id, null)
  name_prefix           = "${local.project_vars.project_name}-${local.env}"
  deletion_protection   = local.env_vars.deletion_protection
  tags                  = local.env_vars.tags

  user_pool_tier               = local.common.user_pool_tier
  mfa_configuration            = local.common.mfa_configuration
  username_attributes          = local.common.username_attributes
  auto_verified_attributes     = local.common.auto_verified_attributes
  allowed_first_auth_factors   = local.common.allowed_first_auth_factors
  password_policy              = local.common.password_policy
  recovery_mechanisms          = local.common.recovery_mechanisms
  allow_admin_create_user_only = local.common.allow_admin_create_user_only
  device_configuration         = local.common.device_configuration
  schema                       = local.common.schema
  email_configuration          = local.common.email_configuration
  slack                        = local.common.slack
  slack_group_sync             = local.env_vars.slack_group_sync
  wikijs_group_sync            = try(local.env_vars.wikijs_group_sync, null)

  secret_recovery_window_in_days = local.env_vars.secret_recovery_window_in_days

  sms_configuration = local.env_vars.sms_configuration
  user_pool_kms_key_arn = local.env_vars.user_pool_kms_key_arn

  parent_zone_name = local.project_vars.parent_zone
  custom_domain    = local.custom_domain
  enable_ipv6      = true
  certificate_arn  = local.env_vars.certificate_arn
  domain_prefix    = local.env_vars.domain_prefix

  clients = local.clients
}
