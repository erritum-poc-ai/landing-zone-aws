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
2. After merge, review the exact actionable `erritum-lz-org` plan. Confirm & Apply requires separate owner approval; neither a merged PR nor a speculative plan grants that approval.
3. Record the verified account bindings in the authorized private inventory, not in public Git or comments. Use the [membership and migration standard](../workload-migration.md) to update each environment's stage as its baseline and deployment are verified.

### Resume after a partial Org apply

- **Do not retry vending.** Read the failed HCP run and reconcile the Terraform state addresses with AWS Organizations and the private inventory. Confirm the intended project's status and OU. Verify the management-account SSM publications separately; a parameter containing a deploy-role ARN is not evidence that the role exists in the workload account.
- For `ssm:DescribeParameters` denials, check the identity that applied, not just the identity that planned. The Org apply role is managed by `erritum-lz-bootstrap`. `DescribeParameters` reads metadata and does not support parameter ARN scoping; the Org policy allows it only in the selected Region via `aws:RequestedRegion`. Keep parameter values and writes scoped to the existing path. Verify the applied role policy as well as the merged code. Neither policy validation nor a successful speculative plan proves the apply path works.
- Check live values and tags against the approved configuration without exposing them. If a fresh plan proposes replacing tainted parameters that already match, stop and review a state-only reconciliation instead of automatically recreating them. Verify a readable recovery point and workspace locking, journal the narrowed change privately, and get explicit approval before any state operation. Follow the [state recovery runbook](state-break-glass.md) if a restore is needed.
- After reconciliation, review a fresh plan-only run. Record proposed changes, reported external drift, and whether policy checks actually ran as separate results. A no-change plan is not proof of no drift and is not approval to retry the apply.

---

## 3. Confirm the selected Region

For this rollout use the project's selected Region, Sydney (`ap-southeast-2`). Confirm it under AWS Settings → View all projects → Overview → Additional Info → Region. Stop and review requirements if the workload needs a different Region; do not enable another Region as part of onboarding.

---

## 4. Provision Per-Account Baseline (OIDC, S3 Block & Local SSM)

Use [`terraform/modules/workload-account-baseline/`](../../terraform/modules/workload-account-baseline/) against the verified member account from a platform-owned root with its own approved remote state. Before planning, inventory existing resources and state ownership; do not create duplicates or import resources without review. Set the root AWS provider's `allowed_account_ids` to the verified member account ID (supplied privately) to fail closed on a wrong account. Also pin the module's `expected_account_id`, but do not rely on it alone: it is a Terraform `check` and reports a warning rather than blocking an apply. Use the reviewed [Region boundary](../../policies/region-boundary.json) for `selected_region`, `primary_region`, and the AWS provider.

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

In the authorized private handoff, record the verified account binding, IAM Identity Center sign-in confirmation, HCP workspace links, and workload-local SSM prefix. Keep public PR comments limited to public-safe onboarding status and links such as the [`app-repo-consumer` example](../../examples/app-repo-consumer/).
