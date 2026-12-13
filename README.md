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
- **Slack-only sign-in**: the `Lodge104` and `Documentation` clients accept
  Slack (OIDC) only. Local Cognito sign-in flows are disabled; refresh-token
  auth remains enabled for federated sessions.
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

The prod pool, both clients, their branding, both domains, and the
`id.lodge104.net` alias record have already been imported. The import blocks
remain as no-ops for those resources.

## Slack sign-in setup

Sign-in is **Slack only** (no local Cognito login and no other social
providers). Slack is configured as an OIDC identity provider using
[Sign in with Slack](https://api.slack.com/authentication/sign-in-with-slack)
(`https://slack.com`). Terraform creates one **empty** Secrets Manager secret
per env (already created in dev and prod). Fill it in by hand; it is never
stored in HCL, and Terraform doesn't manage the secret version.

| Secret                                  | Value                                                |
| --------------------------------------- | ---------------------------------------------------- |
| `net-lodge104-thundyid-<env>/idp/slack` | JSON: `{"client_id": "...", "client_secret": "..."}` |

```sh
aws secretsmanager put-secret-value \
  --secret-id net-lodge104-thundyid-prod/idp/slack \
  --secret-string file://slack.json
```

In the Slack app (api.slack.com/apps), enable **Sign in with Slack** and add
the Cognito redirect URL for each env:
`https://id.lodge104.net/oauth2/idpresponse` and
`https://dev.id.lodge104.net/oauth2/idpresponse`. Use a separate Slack app per
env if you want dev credentials kept apart from prod.

To restrict sign-in to the Lodge104 workspace, install the Slack app only in
that workspace and keep it non-distributed. Sign-ins from other workspaces
are not rejected by Cognito itself, so also keep the pool admin-created-only
(`allow_admin_create_user_only`) as it is today.

### Workspace restriction

Only one Slack workspace may sign in. The Slack provider maps Slack's
`https://slack.com/team_id` claim to the `custom:slack_team_id` attribute, and
a pre sign-up Lambda (`_modules/cognito/lambda/pre_sign_up.py`) rejects any
federated sign-in from another workspace. Set the allowed workspace ID in
`_common/cognito.hcl` (`slack.allowed_team_id`, starts with `T`); planning fails
until it's set.

Limits to know about:

- The check runs only when a federated user is first created, so users that
  already exist in the pool are not re-checked.
- Admin-created local users are not subject to it.
- Cognito pool schemas can't be changed after creation, and this module ignores
  schema changes. Dev gets `custom:slack_team_id` on creation. For the existing
  prod pool, add it once (additive and permanent) before applying:

  ```sh
  aws cognito-idp add-custom-attributes \
    --user-pool-id us-east-1_6cpPJtBG3 \
    --custom-attributes Name=slack_team_id,AttributeDataType=String,Mutable=true,StringAttributeConstraints={MinLength=1,MaxLength=32}
  ```

### PKCE

The Slack app has PKCE enabled. Nothing in this repo implements it for the
Slack leg: the Cognito identity provider resource has no PKCE setting, and
Cognito's docs don't say it sends a `code_challenge` to external OIDC
providers. Slack documents PKCE arguments as optional once enabled, so the
plain code + client secret exchange Cognito performs should still work. Treat
that as unverified until a dev sign-in succeeds. Note PKCE on your own apps
talking to Cognito is separate and supported by Cognito's authorize endpoint.

Until the secret has a value, a full `terragrunt plan` fails at its data
source. Once it's filled in, plan and apply as usual. To rotate the client
secret, update the secret and run
`terragrunt apply -replace='aws_cognito_identity_provider.slack[0]'`, since
Cognito never returns it on read.

New environments need the secret created first:
`terragrunt apply -target='aws_secretsmanager_secret.slack'`.

## Not managed here

These are deliberately left outside this repo: the KMS key the prod pool
uses (`alias/lodge104_thundyid`), the SES identity and configuration set,
the `lodge104.net` hosted zone, and the shared ACM certificate. They are
shared or account-level resources that are only referenced here.
