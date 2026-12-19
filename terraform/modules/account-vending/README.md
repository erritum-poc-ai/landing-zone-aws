# Module: `account-vending`

Reusable module that provisions a member AWS account inside AWS Organizations, places it into the target Organisational Unit (OU), applies the 7 mandatory organisation tags, and optionally opts the account into its approved selected Region.

## Notes & Guardrails

- `close_on_deletion` defaults to `false` to prevent accidental irreversible account closure during Terraform refactors.
- Per AWS Organizations behaviour, a suspended/closed account cannot be removed from an organisation until permanent closure (~90 days); always follow AWS offboarding order before deleting accounts.
- `opt_in_regions` defaults to empty and only accepts `selected_region`. An opt-in is not permission to deploy: AWS-managed SCP/RCP and platform policies still apply. Do not opt in a second Region or use this to bypass the project's constraints.
- `enable_melbourne_region` is deprecated. Where it already manages `aws_account_region.melbourne[0]`, migrate by setting `selected_region = "ap-southeast-4"` and `opt_in_regions = ["ap-southeast-4"]` while turning the old boolean off in the **same reviewed plan**. The existing resource address is retained; do not apply if the plan changes or deletes the Region resource. Both Region resources use `prevent_destroy`; removing an opt-in deliberately requires a separate migration. If the legacy Region is not the project's selected Region, stop: variable validation intentionally blocks the plan rather than allowing new cross-Region enablement.
- After an account is vended, provision its HCP Terraform OIDC provider and workspace deploy role using [`../workspace-iam-role/`](../workspace-iam-role/).
