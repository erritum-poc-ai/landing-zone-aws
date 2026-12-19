# Policy-as-Code Guardrails (`policies/`)

Five core platform policies are implemented in **both OPA (`.rego`) and Sentinel (`.sentinel`)**:

| # | Policy | Enforcement Intent |
| --- | --- | --- |
| 1 | `mandatory_tags` / `mandatory-tags` | Every taggable resource has all 7 mandatory tags (`org`, `repo`, `owner`, `environment`, `cost-centre`, `managed-by`, `data-classification`) with valid values. Complements AWS Tag Policies (which enforce casing/values only). |
| 2 | `no_public_s3` / `no-public-s3` | Blocks public S3 ACLs and ensures S3 Public Access Block flags are all `true`. |
| 3 | `no_unrestricted_ingress` / `no-unrestricted-ingress` | Blocks `0.0.0.0/0` and `::/0` ingress on security groups and VPC security group ingress rules. |
| 4 | `allowed_regions` / `allowed-regions` | Rejects known AWS provider/resource Regions outside the reviewed selected Region. Unknown or omitted Regions are not proven safe; review the resolved plan and AWS-managed controls. |
| 5 | `no_static_keys` / `no-static-keys` | Blocks creation of `aws_iam_access_key` and `aws_iam_user` (enforces OIDC + IAM Identity Center). |

## Policy Scoping Guidance (Organisation vs. Project vs. Workspace)

| Scope | What Belongs Here | Recommended Policies | Notes |
| --- | --- | --- | --- |
| **Organisation-wide** *(all workspaces)* | Universal, non-negotiable security & tagging rules across every repo and cloud | `mandatory-tags` (`hard`), `no-static-keys` (`hard`), `no-public-s3` (`hard`), `no-unrestricted-ingress` (`soft`) | Inherited automatically by every new workspace. Rules filter `aws_*` resources so future `azurerm_*` workspaces are unaffected until Azure rules are added. |
| **Project-level** *(selected projects)* | Cloud-specific residency rules, or environment-tier rules (`prod` vs `sandbox`, platform vs app) | `allowed-regions` (the reviewed selected Region on AWS workload projects); future `prod` encryption/deletion-protection or `sandbox` instance-size caps | Accounts activated via AWS Settings advanced features host IAM Identity Center in `us-east-1`; keep `allowed-regions` scoped to regional resources / AWS app projects so `erritum-lz-identity` is never blocked. |
| **Workspace-level** *(exceptions only)* | Temporary canary testing of a new policy in `advisory` mode on a single `dev` workspace | None permanently | Per-workspace attachments do not scale and are easy to miss during repo onboarding. |

## Region boundary source and limits

[`region-boundary.json`](region-boundary.json) is the reviewed source for the selected workload Region; currently Sydney (`ap-southeast-2`). Run `python policies/sync_region_boundary.py` to update the OPA and Sentinel constants, and `--check` in CI. Bootstrap and org validate their selected Region against that file; the SCP's deny condition uses the same value as its only permitted regional endpoint. This narrows the old two-Region SCP ceiling and must not be applied without checking existing workloads and the exact HCP plan. Existing AWS-managed SCPs/RCPs still take precedence; opting in a Region does not authorize deployment. AWS global-service exceptions in the existing SCP are unchanged and require separate review. OPA/Sentinel only evaluate Region values present in their plan inputs; a provider's unknown or omitted Region is **unverified**, not proof of compliance. Validate resolved provider configurations and service availability before an apply.

The baseline module is reusable and accepts a caller-supplied selected Region; the caller must pass the reviewed boundary and ensure the AWS provider uses it. The HCP workspace and account-local SSM metadata must agree. Do not use a synthetic test Region for live AWS calls.

## HCP Terraform Plan Compatibility

- **HCP Terraform Free tier** supports **1 policy set of up to 5 policies** — this suite is intentionally scoped to **exactly 5 policies**.
- **HCP Terraform Standard+ tier** unlocks VCS-connected unlimited policy sets (attach `policies/opa/` or `policies/sentinel/` directly).
- **Every tier (including Free/Essentials):** `.github/workflows/terraform-ci.yml` validates the OPA Rego policies on every PR so policy syntax and tests are always verified.
