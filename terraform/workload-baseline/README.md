# Platform Root: `workload-baseline`

Reusable platform-owned Terraform root that applies [`../modules/workload-account-baseline`](../modules/workload-account-baseline/) to a single verified workload project using isolated HCP Terraform remote state (`tags = ["lz-workload-baseline"]`).

## Safety controls

- **Fail-closed account targeting:** `provider "aws"` sets `allowed_account_ids = [var.expected_account_id]` (supplied privately via a sensitive HCP workspace variable) so Terraform aborts before any read or write if the caller does not land in the expected account. The module's `expected_account_id` `check` block acts as a secondary diagnostic.
- **Reviewed Region boundary:** The provider Region and module `selected_region` / `primary_region` are read directly from [`../../policies/region-boundary.json`](../../policies/region-boundary.json).
- **Keyless cross-account execution (Option A):** `erritum-lz-bootstrap` can optionally provision a dedicated platform workspace (`erritum-lz-baseline-<repo>-<env>`) and split OIDC roles in the Management Account whose only permission is `sts:AssumeRole` into that single target account's `OrganizationAccountAccessRole`.
- **Least-privilege default apply role:** When `var.apply_inline_policy_json` is omitted, the workload's HCP apply role receives only read access (`ssm:GetParameter`, `ssm:GetParameters`) to its own `/<prefix>/repos/<repo>/<env>/*` SSM parameters in the selected Region. Expand permissions only after the application runtime architecture and IAM policy are separately reviewed and validated with IAM Access Analyzer.
