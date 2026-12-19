# Worked Example: Application Repo Consuming `landing-zone-aws`

Copy this directory into `infra/` (or `terraform/`) inside your own application repository in `erritum-poc-ai`.

## Key Rules Illustrated Here

1. **No static AWS keys:** The `aws` provider authenticates automatically via **HCP Terraform Dynamic Provider Credentials (OIDC)** inside the `erritum-workloads` HCP project using workspace environment variables set by `landing-zone-aws/terraform/bootstrap/workloads.tf` (`TFC_AWS_PROVIDER_AUTH=true`, `TFC_AWS_RUN_ROLE_ARN` or split `TFC_AWS_PLAN_ROLE_ARN`/`TFC_AWS_APPLY_ROLE_ARN` on `prod`, `AWS_REGION=ap-southeast-2`). For application artifact deploys (e.g. `s3 sync`, CloudFront invalidation, Lambda code push), request opt-in **GitHub Actions OIDC** via `workload-account-baseline`.
2. **No S3/DynamoDB backend boilerplate:** Remote state, locking, versioning, and encryption are managed by HCP Terraform via the `cloud {}` block.
3. **No direct reads of landing-zone state or Management Account:** Platform-owned outputs (account ID, deploy role ARN, primary region, future Phase 2 shared VPC ID, and optional plan/GitHub deploy role ARNs) are published **into your own workload AWS account's SSM Parameter Store** (`/erritum/repos/<repo>/<env>/*`) by `terraform/modules/workload-account-baseline/` and read locally at plan time via `data "aws_ssm_parameter"`.
4. **All 7 mandatory tags applied automatically** via `default_tags` on the `aws` provider so every resource passes AWS Tag Policies and OPA/Sentinel checks.
