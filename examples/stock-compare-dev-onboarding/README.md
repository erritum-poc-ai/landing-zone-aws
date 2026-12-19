# Stock Compare dev onboarding review

[Landing-zone issue #40](https://github.com/erritum-poc-ai/landing-zone-aws/issues/40) · [Application pilot plan](https://github.com/erritum-poc-ai/stock-compare/blob/main/docs/testing/landing-zone-dev-pilot.md)

This example is a review artifact, not active configuration. The working assumption is that `erritum-stock-compare-dev` has never been vended. Keep the public registry stage `planned` and its account binding as a placeholder. Do not copy this example into an auto-loaded variable file or start an HCP run from this directory.

## Discovery as of 2026-12-19

A read-only, paginated Organizations `ListAccounts` check using an already-authorized management profile found no exact account-name match. In the `erritum-lz-org` HCP browser UI, no workspace variable named `workload_accounts` or attached variable sets were shown, and the latest recorded state had no `stock-compare-dev` workload instance. The owner separately confirmed no pending project request and that the intended email alias is available; those two statements were not independently verified. These point-in-time checks do not cover every possible alias, private mapping, manual creation or future change. Repeat the operator checks immediately before proposing any live operation.

## 1. Verify the target before vending

- Have a platform operator with existing Organizations inventory access check for the intended name and apply-time email alias, including pending or non-active accounts. Reconcile that search with the approved private inventory and the current `erritum-lz-org` workspace inputs/state addresses. Do not grant inventory permissions just to run this check. If a match or an ambiguous pending request exists, stop and reconcile; do not create a second project.
- Verify the `Workloads/dev` destination, intended private email alias and platform ownership. Confirm the project is intended for Sydney (`ap-southeast-2`) only. The example requests no account Region opt-in. Do not add `opt_in_regions` or use the deprecated `enable_melbourne_region` flag for this project. The [Region migration runbook](../../docs/runbooks/region-boundary-migration.md) describes the platform boundary and legacy compatibility. For a new project, confirm the selected Region, project plan and spend-limit status in AWS Settings once the project exists and before any workload baseline or runtime is approved.
- If the duplicate check is clear, merge **only** the `stock-compare-dev` entry from [`workload-accounts.tfvars.example`](./workload-accounts.tfvars.example) into the existing private HCP Terraform `workload_accounts` map in the future approved operation. Preserve all existing entries. Keep the alias and resolved account identifiers out of public Git and issue comments.
- Review the `erritum-lz-org` plan for one new workload account under `Workloads/dev` and only its expected account metadata/SSM publications. Reject unrelated additions, changes, replacements, deletions, Region enablement or access expansion. The operator must journal the proposed live operation privately before changing workspace inputs or starting the live operation, and obtain separate approval for manual **Confirm & Apply** on the reviewed plan.

## 2. Review baseline and budget after the binding is verified

- Record and verify the actual binding in the approved private inventory. Target the existing workload baseline module at the verified project, pin the expected account ID privately, and use scoped plan/apply OIDC roles. Check account-local SSM, S3 Public Access Block, inherited operations access, and HCP run alerts and state-backup coverage. No static credentials or new broad human grants.
- Propose `stock-compare-dev` under the existing HCP workloads project with auto-apply off, global remote state off, and VCS disconnected until the app has a reviewed `infra/` configuration and the OIDC, notification and backup checks are complete. Verify the workspace settings after any separately approved apply.
- In a separate reviewed billing change, add an alert-only monthly **USD 20** AWS Budget scoped by linked account to the verified dedicated project, not by tag. Use the existing private platform billing alert destination. Match the baseline thresholds: 50% actual, 80% and 100% actual and forecast. Confirm cost/headroom, scope and delivery; leave the organization-wide budget untouched. This is not a hard limit, there are no budget actions, and this example does not create a budget.

## 3. Keep hosting out of this slice

No app artifact publication, public endpoint, database, provider calls, DNS cutover or production changes. Evaluate hosting separately only after verifying that the existing authorized dev viewers can reach both web and API through an inherited private route without making another entrypoint public. Use synthetic data only. If private access is unverified, leave hosting out.

Before applying anything, dropping the proposed input is sufficient to abandon this example. After an approved operation, use a separately reviewed dev-only rollback plan. Do not close or recreate an AWS account as a routine rollback. Reconcile partial vending or configuration from authoritative AWS/HCP records and keep the private operations journal updated.
