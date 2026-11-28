# id.lodge104.net

Terraform/Terragrunt infrastructure for **Thundy ID**, the Lodge104
identity provider, built on **Amazon Cognito** user pools with managed login.

| Env  | User pool                                | Managed login domain  |
| ---- | ---------------------------------------- | --------------------- |
| prod | `us-east-1_6cpPJtBG3` (`Thundy ID`)      | `id.lodge104.net`     |
| dev  | created by Terraform (`Thundy ID (dev)`) | `dev.id.lodge104.net` |

v1 of this repo (Zitadel on EKS) has been removed. It is still in git history
(`release/v1.0.0`).

## What's managed

`_modules/cognito` manages all of the following for each env:

- **User pool**: email username, the password policy, optional MFA (TOTP + SMS),
  passkeys (`WEB_AUTHN`), admin-only sign-up, SES email via
  `support@lodge104.net`, and the Essentials tier. `prevent_destroy` is set,
  and `schema` is ignored after creation because Cognito schema is immutable.
- **SMS**: prod reuses the existing `service-cognito-sms` role. Dev gets its
  own IAM role.
- **App clients** (`Lodge104`, `Documentation`). Each client has its own
  managed-login branding. Lodge104's branding settings live in
  `_common/branding/lodge104.json`.
- **Domains**: the custom domain plus a Route53 alias `A` record in the
  `lodge104.net` zone. Prod also keeps its Cognito prefix domain. Prod reuses
  the existing `lodge104.net`/`*.lodge104.net` ACM cert. Dev creates a
  DNS-validated cert for `dev.id.lodge104.net`.

## Layout

```
project.hcl                 # project constants (state bucket name, domains)
root.hcl                    # remote state (S3) + provider generation
_common/
  cognito.hcl               # settings shared by every env (mirrors live prod)
  cognito-unit.hcl          # shared unit wiring (included by each env)
  branding/lodge104.json    # managed-login branding settings
_modules/cognito/           # user pool, clients, branding, domains, DNS
dev/
  env.hcl                   # dev-specific values (clients, callbacks, etc.)
  us-east-1/cognito/
prod/
  env.hcl                   # prod-specific values (adopted resource IDs)
  us-east-1/cognito/        # also contains the import blocks for the live pool
```

## Deploying

```sh
cd prod/us-east-1/cognito   # or dev/us-east-1/cognito
terragrunt plan
terragrunt apply
```

### Prod import

The prod unit generates `import` blocks that adopt the existing pool, both
clients, their branding, both domains, and the `id.lodge104.net`
alias record. The first `terragrunt apply` only writes state:

```
Plan: 8 to import, 0 to add, 0 to change, 0 to destroy.
```

Import blocks are no-ops once the resources are in state. You can delete the
`generate "imports"` block afterwards.

## Not managed here

These are deliberately left outside this repo: the KMS key the prod pool
uses (`alias/lodge104_thundyid`), the SES identity and configuration set,
the `lodge104.net` hosted zone, and the shared ACM certificate. They are
shared or account-level resources that are only referenced here.
