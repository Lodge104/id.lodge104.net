include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "cognito" {
  path   = "${get_repo_root()}/_common/cognito-unit.hcl"
  expose = true
}

# -----------------------------------------------------------------------------
# One-time adoption of the pre-existing prod user pool (created via console
# before v2). Terraform import blocks are idempotent: once these addresses
# are in state they are no-ops, so they can stay here safely. Remove them
# after the first successful apply if you prefer.
# -----------------------------------------------------------------------------
generate "imports" {
  path      = "imports.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    import {
      to = aws_cognito_user_pool.this
      id = "us-east-1_6cpPJtBG3"
    }

    import {
      to = aws_cognito_identity_provider.apple[0]
      id = "us-east-1_6cpPJtBG3:SignInWithApple"
    }

    import {
      to = aws_cognito_user_pool_client.this["lodge104"]
      id = "us-east-1_6cpPJtBG3/jk1ih95tn3v9rhmov1s9mortf"
    }

    import {
      to = aws_cognito_user_pool_client.this["documentation"]
      id = "us-east-1_6cpPJtBG3/5p9rh5035ijpljdcpgcd5bbvv0"
    }

    import {
      to = aws_cognito_managed_login_branding.this["lodge104"]
      id = "us-east-1_6cpPJtBG3,09a76990-1ea7-4c4f-84e6-2f2353813d67"
    }

    import {
      to = aws_cognito_managed_login_branding.this["documentation"]
      id = "us-east-1_6cpPJtBG3,17dd8d8d-9d9c-4647-bbdc-03357498280a"
    }

    import {
      to = aws_cognito_user_pool_domain.prefix[0]
      id = "us-east-16cppjtbg3"
    }

    import {
      to = aws_cognito_user_pool_domain.custom
      id = "id.lodge104.net"
    }

    import {
      to = aws_route53_record.custom_domain
      id = "Z02518842QX1X2K88785A_id.lodge104.net_A"
    }
  EOF
}
