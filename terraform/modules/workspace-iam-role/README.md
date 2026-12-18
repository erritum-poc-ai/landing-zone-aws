# Module: `workspace-iam-role`

Creates an AWS IAM OIDC Identity Provider for HCP Terraform (`https://app.terraform.io`, optional if already created in the target account) and least-privilege IAM deploy role(s) scoped strictly to **one HCP Terraform workspace** using dynamic provider credentials (see [ADR 0004](../../../docs/decisions/0004-oidc-dynamic-provider-credentials.md)).

## Features

- **Zero static keys:** Uses `sts:AssumeRoleWithWebIdentity` with exact `aud` (`aws.workload.identity`) and `sub` (`organization:<org>:project:<project>:workspace:<ws>:run_phase:<phase>`) claim matching.
- **Optional Plan/Apply Split (`enable_plan_apply_split = true`):** Creates a dedicated read-only `plan` role (`run_phase:plan`) and a scoped `apply` role (`run_phase:apply`) — recommended for `prod` and platform workspaces.
- **Session cap:** `max_session_duration = 3600` (1 hour), matching AWS STS role-chaining limits.
- **Permissions boundary support:** Pass `permissions_boundary_arn` to cap maximum effective permissions for application deploy roles.

> **Mandatory pre-apply validation:** Before attaching any custom IAM policy JSON in a live AWS account, run `aws accessanalyzer validate-policy --policy-type IDENTITY_POLICY --policy-document file://<policy>.json` and ensure `iam:PassRole` is never granted on `Resource: "*"`.
