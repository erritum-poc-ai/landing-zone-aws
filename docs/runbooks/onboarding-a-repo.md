# Runbook: Onboarding an Application Repo (Platform Operator)

This is the platform-team operational checklist complementing the developer guide in [`docs/onboarding-a-repo.md`](../onboarding-a-repo.md).

---

## 1. Review the Onboarding PR in `landing-zone-aws`

Verify the incoming PR includes:
- [ ] Valid entry in `registry/repos.yaml` (`status: active`, valid `environments`, `cost_centre`, `data_classification`, `owner`, `cloud: aws`).
- [ ] `prod` has its own dedicated AWS account (never shared with `dev`/`staging`).
- [ ] `registry/catalogue.md` updated and passing `python3 registry/scripts/render_catalogue.py --check`.
- [ ] Corresponding entries added to `workload_accounts` in `terraform/org/` with email aliases following `aws+<prefix>-<repo>-<env>@<domain>`.
- [ ] Verify per-environment `onboarding_stage`, the app's `.landing-zone.json` and the project's selected Region in AWS Settings.

---

## 2. Merge & Apply `erritum-lz-org`

1. Review the HCP Terraform speculative plan on the PR:
   - Confirms `aws_organizations_account` creation in the right `Workloads/<env>` OU.
   - Confirms SSM Parameter Store entries under `/erritum/repos/<repo>/<env>/*`.
2. Merge PR -> confirm apply in `erritum-lz-org`.
3. Record the verified account bindings in the authorized private inventory, not in public Git or comments. Use the [membership and migration standard](../workload-migration.md) to update each environment's stage as its baseline and deployment are verified.

---

## 3. Confirm the selected Region

For this rollout use the project's selected Region, Sydney (`ap-southeast-2`). Confirm it under AWS Settings → View all projects → Overview → Additional Info → Region. Stop and review requirements if the workload needs a different Region; do not enable another Region as part of onboarding.

---

## 4. Provision Per-Account Baseline (OIDC, S3 Block & Local SSM)

Use [`terraform/modules/workload-account-baseline/`](../../terraform/modules/workload-account-baseline/) against each newly vended member account with `OrganizationAccountAccessRole`. Pin `expected_account_id` and use the reviewed [Region boundary](../../policies/region-boundary.json) for `selected_region`, `primary_region`, and the AWS provider. The baseline checks the provider Region before publishing account-local metadata.

1. Creates the HCP Terraform OIDC provider (`https://app.terraform.io`, audience `aws.workload.identity`) and workspace-scoped deploy role(s) pinned to `organization:erritum-poc-ai:project:erritum-workloads:workspace:<repo>-<env>:run_phase:<plan|apply|*>`.
   - For `prod`, `enable_plan_apply_split = true` is enforced by module precondition (separate read-only plan role and least-privilege apply role).
   - Validate all custom IAM policies with `aws accessanalyzer validate-policy` before attachment.
2. If the app repo needs GitHub Actions to deploy built artifacts (e.g. `s3 sync`, CloudFront invalidation, Lambda code push), set `enable_github_oidc = true` and `github_environment` (e.g. `production` when AWS env is `prod`) to create an environment-pinned `token.actions.githubusercontent.com` OIDC deploy role with zero static keys.
3. Enforces S3 account-level Public Access Block (all 4 flags `true`).
4. Publishes **account-local** SSM parameters under `/erritum/repos/<repo>/<env>/*` inside the member account so app workspaces never need cross-account access to the Management Account.

---

## 5. Vend & Reconcile HCP Terraform Workspace(s)

Add each `<repo>-<env>` entry to `var.workload_workspaces` in `erritum-lz-bootstrap` ([`terraform/bootstrap/workloads.tf`](../../terraform/bootstrap/workloads.tf)) and apply:

1. Provisions the shared `erritum-workloads` HCP project (if not yet created) and each `<repo>-<env>` workspace with `working_directory = "infra"`, `global_remote_state = false`, and `auto_apply = false` enforced on `prod`.
2. Sets `TFC_AWS_PROVIDER_AUTH = "true"`, `AWS_REGION = "ap-southeast-2"`, and `TFC_AWS_PLAN_ROLE_ARN` + `TFC_AWS_APPLY_ROLE_ARN` (mandatory for `prod`) or `TFC_AWS_RUN_ROLE_ARN`.
3. Automatically grants read-only `state-backup-readers` access (`state_backup_hcp.tf`). Re-apply `erritum-lz-bootstrap` once the workspace exists so `notifications.tf` reconciles `platform-run-alerts`.
4. Attach the 5-policy platform Policy Set to the `erritum-workloads` project (scoping `allowed-regions` to AWS workloads without blocking `erritum-lz-identity`).
5. Add the new workspace IDs to [`terraform/operations/state-backup`](../../terraform/operations/state-backup/) and the [daily posture reporter](daily-posture.md) inventory (`backup_workspace_ids`), and apply `erritum-lz-identity` so IAM Identity Center assigns access to the new account(s).
6. Set team permissions when on HCP Essentials+:
   - `platform-admins`: Admin
   - Repo owning team: Plan/Apply on their own workspaces only (state pull restricted to platform admins + owning team)
   - All other teams: Read-only (no state access).

---

## 6. Hand Off to App Team

Comment on the onboarding PR with:
- AWS Account ID(s) and IAM Identity Center portal sign-in confirmation.
- HCP Terraform workspace URL(s).
- SSM Parameter Store prefix `/erritum/repos/<repo>/<env>/`.
- Link to [`examples/app-repo-consumer/`](../../examples/app-repo-consumer/).
