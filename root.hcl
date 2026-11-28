# -----------------------------------------------------------------------------
# Root Terragrunt configuration
# Defines remote state backend and shared provider for all units.
# -----------------------------------------------------------------------------

locals {
  project_vars = read_terragrunt_config(find_in_parent_folders("project.hcl"))
  project_name = local.project_vars.locals.project_name
}

# ---------------------------------------------------------------------------
# Remote state – all envs share one S3 bucket, keys are scoped by path.
# ---------------------------------------------------------------------------
remote_state {
  backend = "s3"
  config = {
    bucket       = "${local.project_name}-terraform-state"
    key          = "${path_relative_to_include()}/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
}

# ---------------------------------------------------------------------------
# Provider – generated into every unit directory at plan/apply time.
# Cognito custom domains require their ACM certificate in us-east-1, so
# everything in this project lives there.
# ---------------------------------------------------------------------------
generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region = "us-east-1"
    }
  EOF
}
