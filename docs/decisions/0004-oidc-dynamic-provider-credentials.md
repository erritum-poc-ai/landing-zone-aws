# ADR 0004: HCP Terraform OIDC Dynamic Provider Credentials

- **Status:** Accepted
- **Date:** 2026-12-18
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)

## Context

CI/CD and Terraform runs must authenticate to AWS across multiple accounts. Storing long-lived AWS IAM access keys (`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY`) in HCP Terraform or GitHub Secrets creates credential-sprawl, rotation burden, and exfiltration risk.

## Decision

Mandate **HCP Terraform Dynamic Provider Credentials (OIDC Workload Identity)** for all Terraform workspaces — both platform layers in `landing-zone-aws` and every onboarded application repo. Static IAM users and access keys are prohibited by SCP (`iam:CreateUser`, `iam:CreateAccessKey` denied in member accounts) and by OPA/Sentinel (`no_static_keys`).

### Technical Specification (Verified against HashiCorp Docs)
1. **OIDC Identity Provider (one per AWS account):**
   - Provider URL: `https://app.terraform.io` (no trailing slash).
   - Client ID (Audience): `aws.workload.identity` (default; overridable via `TFC_AWS_WORKLOAD_IDENTITY_AUDIENCE`).
   - Thumbprints: AWS IAM verifies `app.terraform.io` via trusted root CAs; `thumbprint_list` is not required on modern AWS accounts (kept optional in `modules/workspace-iam-role` if an environment requires explicit thumbprints).
2. **Scoped IAM Role Trust Policy (one deploy role per workspace per account):**
   - Action: `sts:AssumeRoleWithWebIdentity`.
   - Conditions:
     - `StringEquals`: `"app.terraform.io:aud" = "aws.workload.identity"`
     - `StringLike` (single role) or `StringEquals` (split plan/apply roles):
       `"app.terraform.io:sub" = "organization:<HCP_ORG>:project:<HCP_PROJECT>:workspace:<WORKSPACE_NAME>:run_phase:<plan|apply|*>"`
   - Maximum session duration: `3600` seconds (1 hour; aligns with AWS STS role-chaining limit).
3. **Optional Plan vs. Apply Role Separation:**
   - Supported natively by `modules/workspace-iam-role` via `enable_plan_apply_split`:
     - `plan` role trusts `...:run_phase:plan` with read-only permissions (`TFC_AWS_PLAN_ROLE_ARN`).
     - `apply` role trusts `...:run_phase:apply` with least-privilege write permissions (`TFC_AWS_APPLY_ROLE_ARN`).
   - Recommended for `prod` workspaces and platform layers; single scoped role (`TFC_AWS_RUN_ROLE_ARN`, `run_phase:*`) acceptable for POC `dev`/`sandbox` workspaces.
4. **HCP Workspace Environment Variables:**
   - `TFC_AWS_PROVIDER_AUTH = "true"`
   - `TFC_AWS_RUN_ROLE_ARN = "arn:aws:iam::<account-id>:role/<role-name>"` (or `TFC_AWS_PLAN_ROLE_ARN` + `TFC_AWS_APPLY_ROLE_ARN`)
   - `AWS_REGION = "ap-southeast-2"`
5. **Cross-Account Platform Layers (e.g. `terraform/security/`):**
   - `terraform/security/` requires access to `management`, `log-archive`, and `audit`.
   - Pattern used in Phase 1: HCP dynamic credentials authenticate into the Management Account security-layer OIDC role, which assumes narrowly scoped platform roles in `log-archive` and `audit` via provider aliases (session capped <= 1h due to STS chaining).
   - **Alternative documented:** HCP Terraform's multi-configuration dynamic credentials (`TFC_AWS_PROVIDER_AUTH_<TAG>` + `tfc_aws_dynamic_credentials` variable) allow direct OIDC authentication to each account without role chaining, avoiding the 1-hour STS chaining cap if runs ever exceed 1 hour.

## Consequences

- Zero static AWS secrets to rotate or leak.
- Compromising one app repo's PR or workspace cannot assume roles in any other account or environment.
- IAM policies created for deploy roles must avoid `iam:PassRole` on `Resource: "*"` and must be validated via `aws accessanalyzer validate-policy` before live attachment.
