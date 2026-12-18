# Worked Example: Application Repo Consuming `landing-zone-aws`

Copy this directory into `infra/` (or `terraform/`) inside your own application repository in `erritum-poc-ai`.

## Key Rules Illustrated Here

1. **No static AWS keys:** The `aws` provider authenticates automatically via **HCP Terraform Dynamic Provider Credentials (OIDC)** using workspace environment variables set by the platform team (`TFC_AWS_PROVIDER_AUTH=true`, `TFC_AWS_RUN_ROLE_ARN` or split `TFC_AWS_PLAN_ROLE_ARN`/`TFC_AWS_APPLY_ROLE_ARN`, `AWS_REGION=ap-southeast-2`).
2. **No S3/DynamoDB backend boilerplate:** Remote state, locking, versioning, and encryption are managed by HCP Terraform via the `cloud {}` block.
3. **No direct reads of landing-zone state:** Platform-owned outputs (account ID, deploy role ARN, future shared VPC/subnet IDs) are read at plan time from **AWS SSM Parameter Store** (`/erritum/repos/<repo>/<env>/*`), never via `terraform_remote_state` against `erritum-lz-*`.
4. **All 7 mandatory tags applied automatically** via `default_tags` on the `aws` provider so every resource passes AWS Tag Policies and OPA/Sentinel checks.
