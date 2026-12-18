# Gate 0 — Inputs & Prerequisites Record

This document records the exact prerequisites status, confirmed inputs, and unresolved placeholders agreed at Gate 0 before scaffolding `erritum-poc-ai/landing-zone-aws`.

> **Security rule:** No passwords, root credentials, API keys, AWS access keys, MFA seeds, Slack webhook URLs, or billing details are ever recorded here or committed to Git. Enter all secrets directly into the AWS, HCP Terraform, or GitHub consoles or your password manager.

---

## A. Prerequisites Status

### 1. Operator Workstation

| Tool | Status | Verify Command | Notes / Pinned Version |
| --- | --- | --- | --- |
| `git` | `have` (`2.56.1.windows.2`) | `git --version` | Verified on operator workstation. |
| `OpenCode` | `have` (`v2.5.1`) | `opencode --version` | Verified on operator workstation. |
| `Terraform` | `have` (`1.17.3`) | `terraform version` | **Pinned to `>= 1.17.0, < 1.18.0` (`~> 1.17.0`)** (exact `1.17.3` installed via `winget`, hash-verified). |
| `AWS CLI v2` | `have` (`2.44.3`) | `aws --version` | Verified on operator workstation. |
| `GitHub CLI (gh)` | `have` (`2.106.1`) — verify auth scopes | `gh auth status` | Confirm scopes before pushing: `repo`, `admin:org`, `workflow`. |
| `tflint` | `have` (`0.66.0`) | `tflint --version` | Installed via `winget` (hash-verified); runs locally and in PR CI. |
| `pre-commit` | `have` (`4.7.0`) | `pre-commit --version` | Installed via `uv tool install`; run `pre-commit install` after `git init`. |
| `checkov` *(optional)* | `missing` | `checkov --version` | Optional locally; runs automatically in `.github/workflows/terraform-ci.yml`. |

### 2. Accounts & Manual Access (Required before ANY live/bootstrap step)

| Item | Status | Manual Action Required Before Live Bootstrap |
| --- | --- | --- |
| **AWS management (root) account** | `have` *(ID stored in HCP workspace vars, not public Git)* | Created via **Activate advanced AWS features** (`settings.aws.com`). Ensure root password + MFA (Passkey/TOTP) are stored in your password manager and Alternate Contacts (Billing, Operations, Security) are set. |
| **Member-account email convention** | `confirmed` *(`<prefix>+<account>@<domain>`, stored in HCP workspace vars)* | Mail provider supports RFC 5233 `+` subaddressing natively. Ensure the AWS management account root email is unique from member aliases. Before handing off to a larger org, migrate root emails to a shared company domain distribution list. |
| **HCP Terraform account & org owner** | `have` | Confirm MFA is enabled on your HCP Terraform account and note your exact organisation slug (item #7 below). Verify your HCP plan tier (see [ADR 0002](decisions/0002-remote-state-and-hcp-workspaces.md)). |
| **GitHub org `erritum-poc-ai` admin** | `have` | Create private repo `landing-zone-aws`, create `@erritum-poc-ai/platform` team, enable `main` branch protection rulesets, and later authorise the HCP Terraform GitHub App VCS integration. |
| **Identity Provider for IAM Identity Center** | `missing` *(choice confirmed: built-in directory)* | Built-in IAM Identity Center directory selected for POC. Enable IAM Identity Center in `ap-southeast-2` once the AWS management account exists. |
| **Password manager** | `have` | Store AWS root credentials, MFA recovery codes, and break-glass account details in a dedicated vault. |

---

## B. Confirmed Gate 0 Inputs

| # | Input | Confirmed Value |
| --- | --- | --- |
| 1 | GitHub org / repo / visibility / default branch | `erritum-poc-ai` / `landing-zone-aws` / `public` *(read-only except `@erritum`)* / `main` |
| 2 | Platform team (CODEOWNERS & HCP admin team) | GitHub: `@erritum-poc-ai/platform`; HCP Terraform team: `platform-admins` |
| 3 | Primary AWS region & allowed-region list | Primary: **`ap-southeast-2`** (Sydney); Allowed: **`["ap-southeast-2", "ap-southeast-4"]`** (Australia: Sydney + Melbourne). Note: `ap-southeast-4` is an opt-in AWS region — see [ADR 0003](decisions/0003-account-vending-and-ou-structure.md). |
| 4 | Naming prefix | **`erritum`** |
| 5 | Environment set & prod isolation | **`dev \| staging \| prod \| sandbox`**; confirmed **`prod` always gets its own dedicated AWS account**. |
| 6a | AWS Management Account ID | **Confirmed** *(provisioned via AWS Settings advanced features; supplied at runtime via HCP workspace variables / git-ignored `*.tfvars` — omitted from public Git)* |
| 6b | Member-account email convention | **Confirmed** *(`<prefix>+<account-name>@<domain>` with `+` addressing; supplied via HCP workspace variables — omitted from public Git)* |
| 7 | HCP Terraform organisation slug | **`erritum-poc-ai`** |
| 8a | IAM Identity Center identity source | **Built-in Identity Center directory** *(note: AWS Settings advanced features creates an `Identity Delegated Admin` account — verify instance region before `identity` apply)* |
| 8b | Break-glass contact email | **Confirmed** *(supplied in password manager & AWS console — omitted from public Git)* |
| 10a | Monthly POC budget, thresholds & alert email | **`50 USD`** / month, thresholds **`50% / 80% / 100%`** *(alert email supplied in AWS/HCP console — omitted from public Git)* |
| 10c | Platform default cost-centre tag | **`platform-poc`** |
| 11 | Log/audit retention & compliance | **365 days** with S3 Object Lock (**Governance** mode for POC; upgrade to Compliance mode for regulated prod). No extra compliance standard beyond Australia-only region residency (`ap-southeast-2`, `ap-southeast-4`). |
| 12 | DNS delegation | **`none for Phase 1`** (deferred to Phase 2). |
| 13 | Phase 2 networking requirements | **No VPN/on-prem or pre-allocated CIDRs yet**; networking layer stays stub-only with `REPLACE_ME` CIDRs and all hourly-cost resources defaulting to OFF. |
| 14 | Platform alert notification channel | **Email + Slack webhook** *(both email address and webhook URL entered directly in HCP Terraform / AWS console — omitted from public Git)*. |

---

## C. Unresolved Inputs & Active Placeholders

Every item below MUST be resolved and replaced before running `terraform apply` on any live environment. Search the repository for `REPLACE_ME` to locate all occurrences.

| # | Input | Placeholder in Code / Docs | Where to Replace | Blocking Step |
| --- | --- | --- | --- | --- |
| 8c | Existing Identity Center group IDs *(only if `create_identity_store_groups = false`)* | `REPLACE_ME_PLATFORM_ADMIN_GROUP_ID` | `terraform/identity/variables.tf` (unused when `create_identity_store_groups = true`) | Only if switching to external SCIM IdP |
| 9 | Initial app repos to onboard | `EXAMPLE` entries in `registry/repos.yaml` (`example-payments-api`, `example-internal-portal`) | `registry/repos.yaml` + `terraform/org/` workload account map | Before onboarding first real app repo |
| 13 | Phase 2 VPC / hub-spoke CIDR allocations | `REPLACE_ME_SHARED_VPC_CIDR`, `REPLACE_ME_SPOKE_CIDR_POOL` | `terraform/networking/` (Phase 2 only — never invent CIDRs) | Before Phase 2 networking build |
| — | Log-archive S3 bucket name & cross-account role ARNs | `replace-me-erritum-log-archive-bucket`, `REPLACE_ME_LOG_ARCHIVE_ACCOUNT_ID`, `REPLACE_ME_AUDIT_ACCOUNT_ID` | `terraform/security/variables.tf` (populated once `terraform/org/` vends `log-archive` & `audit`) | Before live `security` apply |
| — | IAM Access Analyzer policy validation | *(Not yet run — no live AWS account)* | Run `aws accessanalyzer validate-policy` on all generated IAM policies before first live attachment (see [bootstrap runbook](runbooks/bootstrap.md)) | Before live apply |
