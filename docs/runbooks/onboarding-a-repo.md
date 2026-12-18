# Runbook: Onboarding an Application Repo (Platform Operator)

This is the platform-team operational checklist complementing the developer guide in [`docs/onboarding-a-repo.md`](../onboarding-a-repo.md).

---

## 1. Review the Onboarding PR in `landing-zone-aws`

Verify the incoming PR includes:
- [ ] Valid entry in `registry/repos.yaml` (`status: active`, valid `environments`, `cost_centre`, `data_classification`, `owner`, `cloud: aws`).
- [ ] `prod` has its own dedicated AWS account (never shared with `dev`/`staging`).
- [ ] `registry/catalogue.md` updated and passing `python3 registry/scripts/render_catalogue.py --check`.
- [ ] Corresponding entries added to `workload_accounts` in `terraform/org/` with email aliases following `aws+<prefix>-<repo>-<env>@<domain>`.
- [ ] If the team requires `ap-southeast-4` (Melbourne), note the opt-in region enablement step below.

---

## 2. Merge & Apply `erritum-lz-org`

1. Review the HCP Terraform speculative plan on the PR:
   - Confirms `aws_organizations_account` creation in the right `Workloads/<env>` OU.
   - Confirms SSM Parameter Store entries under `/erritum/repos/<repo>/<env>/*`.
2. Merge PR -> confirm apply in `erritum-lz-org`.
3. Note the newly created 12-digit AWS account ID(s) from workspace outputs and update `registry/repos.yaml` with the real account ID(s) in a follow-up PR (so the registry mirrors SSM).

---

## 3. Enable Opt-in Region (If Requested)

If the app repo needs `ap-southeast-4`:
- Enable `ap-southeast-4` on each target member account via AWS Account Management (`aws account enable-region --account-id <id> --region-name ap-southeast-4`) and wait until status is `ENABLED`.

---

## 4. Provision Per-Account OIDC Provider & Deploy Role

Using `terraform/modules/workspace-iam-role/` (executed against each newly vended account using the initial `OrganizationAccountAccessRole` or platform account-baseline automation):

1. Create the HCP Terraform OIDC provider (`https://app.terraform.io`, audience `aws.workload.identity`) in the new member account.
2. Create the workspace-scoped deploy role:
   - Trust policy pinned strictly to `organization:<HCP_ORG>:project:<HCP_PROJECT>:workspace:<repo>-<env>:run_phase:<plan|apply|*>`.
   - For `prod`, enable `enable_plan_apply_split = true` (separate read-only plan role and scoped apply role).
   - Validate all custom IAM policies with `aws accessanalyzer validate-policy` before attachment.
3. Verify the resulting role ARN is published to `/erritum/repos/<repo>/<env>/deploy_role_arn`.

---

## 5. Create & Configure HCP Terraform Workspace(s)

For each `<repo>-<env>` workspace:
1. Connect VCS to `erritum-poc-ai/<repo>` with working directory `infra/` (or team's chosen directory).
2. Set **Remote State Sharing** to **OFF** (never global).
3. Attach the environment variable set and workspace variables:
   - `TFC_AWS_PROVIDER_AUTH = "true"`
   - `TFC_AWS_RUN_ROLE_ARN = <role-arn>` (or `TFC_AWS_PLAN_ROLE_ARN` + `TFC_AWS_APPLY_ROLE_ARN`)
   - `AWS_REGION = "ap-southeast-2"`
4. Configure notifications to the platform alert channel and team channel (enter Slack webhook URLs directly in the HCP console — never in Git).
5. Enable policy set attachment (the 5 mandatory platform policies).
6. Add the workspace to the [daily posture reporter](daily-posture.md) inventory and enable Health Assessments if supported. The report marks drift unverified if no recent assessment is available.
7. Set team permissions (requires HCP Essentials+):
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
