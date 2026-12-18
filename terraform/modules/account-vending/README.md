# Module: `account-vending`

Reusable module that provisions a member AWS account inside AWS Organizations, places it into the target Organisational Unit (OU), applies the 7 mandatory organisation tags, and optionally enables the `ap-southeast-4` (Melbourne) opt-in region.

## Notes & Guardrails

- `close_on_deletion` defaults to `false` to prevent accidental irreversible account closure during Terraform refactors.
- Per AWS Organizations behaviour, a suspended/closed account cannot be removed from an organisation until permanent closure (~90 days); always follow AWS offboarding order before deleting accounts.
- `ap-southeast-4` is an opt-in AWS region. Set `enable_melbourne_region = true` only for accounts that require Melbourne workloads (cross-account `AssumeRole` into an opt-in region requires the target account to enable that region).
- After an account is vended, provision its HCP Terraform OIDC provider and workspace deploy role using [`../workspace-iam-role/`](../workspace-iam-role/).
