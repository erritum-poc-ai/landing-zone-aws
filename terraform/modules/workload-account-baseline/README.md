# Module: `workload-account-baseline`

Establishes the account-local foundation inside each newly vended application workload AWS account:

1. **HCP Terraform OIDC provider + scoped workspace IAM role(s)** via [`../workspace-iam-role`](../workspace-iam-role/) (split read-only `plan` and write `apply` roles required for `prod`).
2. **Opt-in GitHub Actions OIDC provider + environment-pinned artifact-deploy role** (`token.actions.githubusercontent.com`, `sub` strictly pinned to `repo:<org>/<repo>:environment:<env>`) for keyless application artifact deploys (e.g. `s3 sync`, CloudFront invalidations, Lambda package updates).
3. **S3 account-level Public Access Block** with all 4 flags set to `true`.
4. **Account-local Standard SecureString routing entries** under `/<prefix>/repos/<repo>/<env>/*` so application workspaces read landing-zone metadata locally without any cross-account dependency on the Management Account.

## Usage

```hcl
module "abs_explorer_prod_baseline" {
  source = "../modules/workload-account-baseline"

  repo                = "abs-explorer"
  environment         = "prod"
  owner               = "@erritum-poc-ai/platform"
  cost_centre         = "cc-abs-explorer"
  data_classification = "public"
  expected_account_id = "123456789012"
  # Both values must match the reviewed platform Region boundary and provider.
  selected_region = "ap-southeast-2"
  primary_region  = "ap-southeast-2"

  hcp_project              = "erritum-workloads"
  enable_plan_apply_split  = true
  apply_inline_policy_json = data.aws_iam_policy_document.abs_explorer_apply.json

  enable_github_oidc               = true
  github_environment               = "production"
  github_deploy_inline_policy_json = data.aws_iam_policy_document.abs_explorer_gha_deploy.json
}
```

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->
