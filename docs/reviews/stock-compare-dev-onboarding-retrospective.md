# Retrospective & Recommendations: `stock-compare-dev` Onboarding Pilot

- **Issue:** [#53](https://github.com/erritum-poc-ai/landing-zone-aws/issues/53) (companion to [#54](https://github.com/erritum-poc-ai/landing-zone-aws/issues/54), [#40](https://github.com/erritum-poc-ai/landing-zone-aws/issues/40), and [#38](https://github.com/erritum-poc-ai/landing-zone-aws/issues/38))
- **Date:** 2026-12-20
- **Scope:** Public Git history and platform architecture for `erritum-poc-ai/landing-zone-aws` (PRs #41–#52) and `erritum-poc-ai/stock-compare` (PRs #38–#43). Private account IDs, email aliases, and internal operational records are intentionally excluded.

---

## 1. Executive Summary

Onboarding `stock-compare` (`dev`) as the first workload pilot (#40) succeeded technically — it proved keyless HCP Terraform OIDC, isolated account-local SSM discovery, budget isolation, and GitHub Actions OIDC artifact deployment with zero static AWS keys — **but the end-to-end process was far too heavy for a single `dev` environment**:

- **17 merged PRs across two repositories** (11 in `landing-zone-aws` #41–#52; 6 in `stock-compare` #38–#43).
- **5+ HCP Terraform workspaces touched in strict sequential order** (`erritum-lz-org` → `erritum-lz-bootstrap` → `erritum-lz-baseline-stock-compare-dev` → `erritum-lz-bootstrap` again for app workspace & notification reconciliation → `stock-compare-dev`, plus optional `erritum-lz-identity`, `erritum-lz-cloudflare`, `erritum-lz-state-backup`, and `erritum-lz-posture`).
- **Two-phase IAM policy round-trip** between the application repo (`infra/iam-apply-policy.example.json`) and the platform baseline workspace (`erritum-lz-baseline-stock-compare-dev`) before the app could even plan hosting resources.
- **Manual copy/paste of Terraform outputs** into GitHub Actions `dev` Environment variables (`AWS_DEV_DEPLOY_ROLE_ARN`, `DEV_API_URL`, `DEV_WEB_BUCKET`, `DEV_CLOUDFRONT_DISTRIBUTION_ID`) for `deploy-dev.yml`.

Roughly **half** of the total PR count was **one-time platform hardening** that future apps will not repeat. However, even after subtracting those one-time fixes, **6 recurring per-workload friction hotspots remain** — meaning Wave 2 (`abs-explorer` and additional team repos) will still require ~6–8 sequential operator steps, multiple manual HCP variable edits, and repeated platform-team apply waits unless we simplify the onboarding model now.

---

## 2. End-to-End Audit of the `stock-compare-dev` Pilot

### 2.1 One-time platform fixes (will NOT recur for future workloads)

These PRs fixed missing first-pilot foundations in `landing-zone-aws` and are now reusable for all future workloads:

| PR | Change | Why it happened | Reusable now? |
| --- | --- | --- | --- |
| [#44](https://github.com/erritum-poc-ai/landing-zone-aws/pull/44) | Location-independent Region configuration | Policies, modules, and docs previously hard-coded Melbourne/Sydney flags | Yes |
| [#45](https://github.com/erritum-poc-ai/landing-zone-aws/pull/45) | Org apply role `ssm:DescribeParameters` | Org apply failed mid-run when reading SSM metadata during first vending | Yes |
| [#46](https://github.com/erritum-poc-ai/landing-zone-aws/pull/46) | Partial Org apply recovery & provider account guard docs | Codified safe recovery after #45 | Yes |
| [#47](https://github.com/erritum-poc-ai/landing-zone-aws/pull/47) | Opt-in linked-account monthly workload budgets | Org layer lacked per-workload alert budgets | Yes |
| [#48](https://github.com/erritum-poc-ai/landing-zone-aws/pull/48) | Reusable `terraform/workload-baseline` root + `workload_baselines.tf` | Only the module existed; no runnable HCP root or keyless cross-account AssumeRole wiring existed | Yes |
| [#49](https://github.com/erritum-poc-ai/landing-zone-aws/pull/49) | Write-only `value_wo` for baseline `expected_account_id` | Prevented sensitive account IDs from leaking in bootstrap state | Yes |
| [#51](https://github.com/erritum-poc-ai/landing-zone-aws/pull/51) | Opt-in shared Cloudflare platform layer (`erritum-lz-cloudflare`) | Shared root zone baseline for onboarded apps | Yes |
| [#52](https://github.com/erritum-poc-ai/landing-zone-aws/pull/52) | GitHub Actions immutable OIDC subject claims (`job_workflow_ref` / custom `sub` prefix) | GitHub org/repo OIDC subject format required explicit support in the baseline module | Yes |

### 2.2 Recurring per-workload friction (WILL recur for every new repo/environment)

Even with PRs #44–#52 merged, onboarding the **next** single `dev` environment still requires the following recurring sequence:

| # | Recurring Step | Where | Friction / Failure Mode |
| --- | --- | --- | --- |
| 1 | Register `planned` entry + re-render catalogue (`#41`, `#42`) | `landing-zone-aws` PR #1 | Registry is updated at least twice per env (`planned` → `provisioned` → `validated`/`live`, e.g. `#50`), each needing a PR + catalogue script run. |
| 2 | Add private `workload_accounts` + `workload_budgets` inputs in HCP & apply `erritum-lz-org` | HCP UI (`erritum-lz-org`) | Requires manual Organizations inventory check, unique email alias, editing HCL map variables in the HCP UI, and waiting for manual Confirm & Apply. |
| 3 | Add `workload_baseline_workspaces` + `workload_baseline_account_ids` in HCP & apply `erritum-lz-bootstrap` | HCP UI (`erritum-lz-bootstrap`) | First bootstrap pass creates `erritum-lz-baseline-<repo>-<env>` and its Management Account AssumeRole OIDC roles. |
| 4 | Apply `erritum-lz-baseline-<repo>-<env>` (initial SSM-only placeholder apply role) | HCP UI (`baseline` WS) | Creates OIDC providers, S3 Public Access Block, account-local SSM params, and a placeholder apply role that **cannot provision any hosting resources yet**. |
| 5 | Add `workload_workspaces` entry in HCP & re-apply `erritum-lz-bootstrap` (twice if notifications need reconciliation) | HCP UI (`erritum-lz-bootstrap`) | Second bootstrap pass creates `<repo>-<env>` workspace + variables + `state-backup-readers` access; `notifications.tf` only discovers workspaces **after** they exist, requiring a reconciliation apply. |
| 6 | Update explicit workspace allowlists in `state-backup` and `posture` + apply `erritum-lz-identity` | 3 additional HCP workspaces | Every new workspace/account must be manually added to `hcp_workspaces` / `backup_workspace_ids` allowlists or backup/posture coverage silently misses it. |
| 7 | Author Slice 4A SSM consumer + Slice 4B hosting Terraform + bespoke `infra/iam-apply-policy.example.json` (`#38`–`#41` in `stock-compare`) | App repo PRs | App team writes raw S3/CloudFront/Lambda/API Gateway/ACM/Cloudflare Terraform and drafts a custom IAM policy JSON. |
| 8 | **IAM policy round-trip:** validate `iam-apply-policy` with Access Analyzer, paste into `erritum-lz-baseline-<repo>-<env>` variables, and re-apply baseline | HCP UI (`baseline` WS) | App team is blocked until platform validates and manually attaches both `apply_inline_policy_json` and `github_deploy_inline_policy_json` in the baseline workspace. |
| 9 | Wait for platform Confirm & Apply on `<repo>-<env>` (`stock-compare-dev`) | HCP UI (`stock-compare-dev`) | Platform team handoff required for every infra apply (tracked in [#54](https://github.com/erritum-poc-ai/landing-zone-aws/issues/54)). |
| 10 | Copy Terraform outputs into GitHub Actions Environment variables (`AWS_DEV_DEPLOY_ROLE_ARN`, `DEV_API_URL`, `DEV_WEB_BUCKET`, `DEV_CLOUDFRONT_DISTRIBUTION_ID`) | GitHub Settings + `deploy-dev.yml` (`#42`) | Manual copy/paste between HCP outputs and GitHub repo variables; drifts whenever resources are recreated. |

**Bottom line:** Onboarding a single stateless `dev` app currently requires **~10 sequential steps across 5–7 HCP workspaces, 2 repos, and 3 UIs (AWS, HCP, GitHub)** — with manual variable editing and platform-team apply waits in the critical path.

---

## 3. Alternatives Evaluated

| Dimension | Option A: Consolidated Manifest + IAM Profiles + SSM Deploy (Keep Account-per-Env) | Option B: Shared Non-Prod Account (`Workloads/dev`) + Dedicated `prod` Accounts | Option C: Pre-Warmed Account Pool + Reusable App Archetype Modules | Option D: Managed PaaS / Amplify-First (No Bespoke App Terraform) |
| --- | --- | --- | --- | --- |
| **Core idea** | Keep dedicated AWS accounts per env, but replace scattered manual inputs with a single workload manifest/scaffolder, versioned IAM permission profiles, automated workspace catalog wiring, and SSM-driven GitHub deploys. | Provision one shared `erritum-workloads-dev` account for `public`/`internal` dev workloads (isolated via IAM permissions boundaries, resource prefixes, and cost-centre tags); keep dedicated accounts for `prod` and `confidential`/`restricted` workloads. | Pre-vend a small pool of baselined AWS accounts ahead of time; assign one on demand and give apps platform-maintained archetype modules (`spa-http-api`, `worker`) paired with matching IAM profiles. | Standardize web/API apps on a managed platform (e.g., AWS Amplify Gen 3) with minimal per-app IaC; drop raw S3/CloudFront/API Gateway/Lambda authoring from app repos. |
| **Steps to onboard next `dev` app** | ~4 steps (1 scaffolded PR, 1 Org apply, 1 combined bootstrap/baseline pass, 1 app PR). | **~2 steps** (1 PR adding workload entry + IAM profile to shared dev baseline/workspace; 1 app PR). Zero Organizations vending or new baseline workspace. | ~3 steps (claim pooled account, wire workspace + archetype module, open app PR). | ~2 steps (connect app repo + Amplify config), where workloads fit Amplify's runtime model. |
| **Security & blast-radius isolation** | **Highest:** hard AWS account boundary for every env (`dev`, `staging`, `prod`). | **High for `prod`/sensitive, Medium for `dev`:** shared `dev` account relies on IAM permissions boundaries, resource-prefix policies, and SCPs; cross-app blast radius inside `dev` is non-zero (quotas, accidental prefix overlap). | **Highest:** dedicated account boundary preserved without on-demand vending latency. | **Medium:** depends on managed service tenancy and Amplify IAM role scoping; less flexible for non-web workloads (e.g., `abs-explorer` scheduled ingest, custom Workers/jobs). |
| **Platform operator toil** | **Low–Medium:** eliminates IAM JSON round-trips, manual GitHub var copying, and 3× allowlist edits; still vends an AWS account per dev env. | **Lowest for `dev`:** eliminates per-dev AWS account creation, email aliases, separate baseline workspaces, and per-dev OIDC providers. | **Medium:** low latency at onboarding time, but requires maintaining pool replenishment and clean account reclamation. | **Low for standard web apps**, but creates a **second bespoke onboarding path** for non-Amplify apps (jobs, data pipelines, custom APIs). |
| **Cost & AWS/HCP constraints** | Fits AWS Organizations; each dev env adds 2 HCP workspaces (`baseline-*` + app) and 1 account toward RUM/account count. | Minimizes AWS account proliferation, KMS/budget/baseline workspace count, and HCP RUM overhead. | Idle pooled accounts add small management/posture overhead; overkill at `<10` workloads. | Simplifies hosting cost, but Amplify Gen 3 constraints and non-web workloads still require the Terraform path anyway. |
| **Compatibility with existing ADRs** | Fully compatible with ADRs 0001–0005. | Compatible with ADR 0003 (`prod` always dedicated); requires minor clarification for `Workloads/dev` shared-account guardrails. | Compatible with ADRs 0001–0005; premature until org scale exceeds ~10–15 active repos. | Partially shifts ADR 0001 (less Terraform in app repos); insufficient as the sole standard. |

---

## 4. Recommendation

Adopt a **two-part recommendation**: execute **four no-regret simplifications immediately** (from Option A + Option C's profiles/modules) before Wave 2 (`abs-explorer`), and make **one explicit owner decision** on **Option B (shared `dev` account vs. dedicated `dev` account)**.

### 4.1 Immediate improvements (recommended regardless of account model)

1. **Replace bespoke `iam-apply-policy.example.json` round-trips with versioned IAM permission profiles in `workload-account-baseline`**
   - Add an `iam_profiles = list(string)` input to `terraform/modules/workload-account-baseline` (and `terraform/workload-baseline`) with pre-reviewed, IAM Access Analyzer–validated profiles scoped to `${var.naming_prefix}-${var.repo}-${var.environment}-*` resource prefixes:
     - `ssm-only` (default bootstrap verification)
     - `spa-cloudfront-s3` (private S3 + OAC + CloudFront + ACM in `us-east-1` + optional GitHub S3/CloudFront deploy)
     - `http-api-lambda-apigw` (Lambda + API Gateway HTTP API + CloudWatch Logs/Alarms + ACM + optional GitHub Lambda update)
     - `scheduled-job` (EventBridge Scheduler + Lambda + DynamoDB/S3 for workloads like `abs-explorer`)
   - **Impact:** Eliminates Step 8 completely for standard workloads. App teams declare `iam_profiles = ["spa-cloudfront-s3", "http-api-lambda-apigw"]` up front at onboarding instead of waiting for a second baseline PR + manual JSON paste.

2. **Eliminate manual GitHub Environment variable copying via SSM Parameter Store discovery**
   - Have app Terraform publish its runtime deployment targets to account-local SSM Parameter Store under `/erritum/repos/<repo>/<env>/deploy/*` (`api_url`, `web_bucket`, `cloudfront_distribution_id`, `lambda_function_name`).
   - Update reusable deploy workflows (starting with `stock-compare/.github/workflows/deploy-dev.yml`) to read `/erritum/repos/<repo>/<env>/deploy/*` via `aws ssm get-parameters-by-path` immediately after GitHub OIDC authentication.
   - **Impact:** Eliminates Step 10 (`DEV_API_URL`, `DEV_WEB_BUCKET`, `DEV_CLOUDFRONT_DISTRIBUTION_ID` drift and manual copying); GitHub only needs the deterministic deploy role ARN (or repository/environment convention).

3. **Unify post-vending workspace wiring (`notifications`, `state-backup`, `posture`)**
   - Replace the two-pass `notifications.tf` reconciliation (which relies on a `data` source that cannot see newly created workspaces in the same apply) with explicit references to the managed workspace maps created in `bootstrap` (merged with existing data-discovered workspaces so nothing is dropped).
   - Export a single `managed_backup_workspaces` map output from `erritum-lz-bootstrap` (consumed via explicit named-workspace remote state by `erritum-lz-state-backup` and `erritum-lz-posture`, keeping `global_remote_state = false`) so new workspaces are automatically registered in backup and posture inventories instead of hand-edited in three places.
   - **Impact:** Eliminates Step 5's second apply and Step 6's manual allowlist drift.

4. **Provide a single workload onboarding scaffolder + reusable app archetype modules**
   - Add a lightweight `scripts/onboard_workload.py` (or template generator) that, given `repo`, `env`, `cost_centre`, `owner`, `data_classification`, and `iam_profiles`:
     - Updates `registry/repos.yaml` and runs `render_catalogue.py`.
     - Prints the exact sanitized HCP input snippet (never committing secrets or account IDs).
     - Generates the app repo's `.landing-zone.json`, `infra/` consumer scaffold, and starter GitHub Actions workflow (aligned with [#54](https://github.com/erritum-poc-ai/landing-zone-aws/issues/54)).
   - Offer optional opinionated Terraform modules (e.g., `modules/app-spa-hosting` and `modules/app-http-api`) so app repos can instantiate a compliant, tagged, alarm-wired SPA + API in ~30 lines instead of ~350 lines of boilerplate.

5. **Pair onboarding with self-service app applies ([#54](https://github.com/erritum-poc-ai/landing-zone-aws/issues/54))**
   - Removing the platform-team handoff for routine app-repo `dev` plans/applies cuts the remaining human wait cycles in half.

### 4.2 Explicit Owner Decision Gate: Shared `dev` Account (Option B) vs. Dedicated `dev` Account (Option A)

| Question | Option A (Dedicated `dev` account per repo) | Option B (Shared `erritum-workloads-dev` account for `public`/`internal` dev; dedicated accounts for `prod` & sensitive workloads) |
| --- | --- | --- |
| **When to pick** | You want every `dev` pilot to mirror `prod`'s exact account isolation and don't mind ~1 Organizations vending + baseline cycle per new repo. | You expect to onboard multiple small/experimental repos (`abs-explorer`, dashboards, POCs) quickly and want a new `dev` app online in **under 30 minutes** without creating a new AWS account, email alias, and baseline workspace each time. |
| **Guardrails required** | Existing account-level SCPs + `workload-account-baseline`. | Mandatory IAM permissions boundary per app restricting writes to `${prefix}-${repo}-dev-*` resources and `/erritum/repos/${repo}/dev/*` SSM paths; mandatory `cost-centre` tags for AWS Cost Explorer split; **strict rule that `prod` and `confidential`/`restricted` workloads ALWAYS get dedicated AWS accounts**. |
| **Recommendation** | Safe default if onboarding `<3` repos/year. | **Recommended if onboarding `>=3` repos/year** — gives the single biggest reduction in onboarding friction while preserving hard account isolation for `prod`. |

---

## 5. Target Onboarding Flow (After Recommendations + #54)

With Section 4.1 + #54 implemented (and Option B chosen for non-sensitive `dev`), onboarding a new `dev` app drops from **10 sequential steps across 5–7 workspaces** to **3 steps**:

1. **App team opens 1 PR in `landing-zone-aws`** (generated by `scripts/onboard_workload.py`): registers the repo in `registry/repos.yaml` and selects `iam_profiles` (e.g., `["spa-cloudfront-s3", "http-api-lambda-apigw"]`).
2. **Platform reviews, merges, and runs 1 apply** (provisions the app's prefix-scoped OIDC role + SSM parameters + workspace/state registration; notifications/backup/posture stay in sync automatically).
3. **App team opens 1 PR in their own repo** using the scaffolded `infra/` + reusable GitHub Actions workflow: PR runs static checks + speculative plan with traceback; merge deploys both infra and artifacts via GitHub Actions without waiting on the platform team.

For `prod` (or dedicated-account onboarding under Option A), only one extra step is inserted before Step 2: `erritum-lz-org` account vending + linked-account budget.

---

## 6. Proposed Follow-Up Implementation Backlog (Pending Owner Sign-Off)

1. Owner decision on **Option A vs. Option B** for `dev` accounts (and on **Path 3A vs. 3B** in [Proposed ADR 0007](../decisions/0007-github-actions-terraform-traceback-and-self-service.md)).
2. Add versioned `iam_profiles` (`spa-cloudfront-s3`, `http-api-lambda-apigw`, `scheduled-job`) to `terraform/modules/workload-account-baseline` with `aws accessanalyzer validate-policy` tests.
3. Convert `stock-compare`'s `deploy-dev.yml` to read `/erritum/repos/stock-compare/dev/deploy/*` from SSM as the reference pattern.
4. Wire `bootstrap` → `notifications`, `state-backup`, and `posture` workspace lists dynamically (removing manual allowlist drift).
5. Add `scripts/onboard_workload.py` scaffolder and update `docs/onboarding-a-repo.md` + `docs/runbooks/onboarding-a-repo.md` before Wave 2 (`abs-explorer`).
