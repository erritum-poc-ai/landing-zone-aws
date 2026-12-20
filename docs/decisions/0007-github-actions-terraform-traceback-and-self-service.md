# ADR 0007: GitHub Actions Traceback & App-Team Self-Service Terraform Applies

- **Status:** Proposed (draft for owner review — see [#54](https://github.com/erritum-poc-ai/landing-zone-aws/issues/54))
- **Date:** 2026-12-20
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)
- **Amends:** [ADR 0002](0002-remote-state-and-hcp-workspaces.md) §6 (Execution Boundary for application repositories only; platform layers in `landing-zone-aws` remain unchanged)

---

## Context

[ADR 0002](0002-remote-state-and-hcp-workspaces.md) §6 established a strict split:

- **GitHub Actions** runs credential-free static checks (`terraform fmt`, `validate`, `tflint`, OPA/Checkov) and later artifact deploys (`deploy-dev.yml`).
- **HCP Terraform (VCS-driven)** runs `plan` and `apply` directly from GitHub webhooks with manual **Confirm & Apply** in the HCP UI.

That boundary remains strong for `landing-zone-aws` itself (a public platform repository with high-privilege Org/IAM/Security workspaces). However, during the `stock-compare-dev` pilot ([#40](https://github.com/erritum-poc-ai/landing-zone-aws/issues/40), reviewed in [#53](https://github.com/erritum-poc-ai/landing-zone-aws/issues/53)), applying the exact same VCS-only model to onboarded application repositories surfaced two scaling problems:

1. **No end-to-end GitHub Actions ↔ Terraform traceback:** Infrastructure plans/applies happen out-of-band in HCP Terraform via VCS webhooks while CI tests, security scans, and Lambda/SPA artifact deployments run in GitHub Actions. Operators cannot trace from a single GitHub Actions workflow run or GitHub Deployment directly to the exact Terraform `plan` and `apply` run (run ID, plan diff, apply outcome, actor) that changed the underlying infrastructure — nor chain an infra apply cleanly into an artifact deploy.
2. **Platform-team apply bottleneck:** Handing off to `@erritum-poc-ai/platform` to log into HCP Terraform and click **Confirm & Apply** on every onboarded app workspace is cumbersome and does not scale once additional teams onboard repositories ([#38](https://github.com/erritum-poc-ai/landing-zone-aws/issues/38)).

### Critical Security Constraint on HCP Terraform API Tokens

Before evaluating GitHub Actions–to–HCP integration, note a verified HCP Terraform entitlement rule ([HashiCorp API Tokens](https://developer.hashicorp.com/terraform/cloud-docs/users-teams-organizations/api-tokens), [HCP Plans](https://developer.hashicorp.com/terraform/cloud-docs/overview)):

- **Organization API tokens cannot start Terraform runs or upload configuration versions.**
- **Only User tokens and Team API tokens can trigger plans and applies.**
- On **HCP Terraform Free** (no `teams` entitlement), the **only** team that exists is the **`owners`** team, which has full administrator permissions over **every** workspace in the organization (including `erritum-lz-org`, `erritum-lz-bootstrap`, and `erritum-lz-security`).
- **Hard security invariant:** An `owners` team token or personal user token **must NEVER** be placed into an application repository's GitHub Actions secrets. Any GitHub Actions → HCP Terraform run integration **strictly requires** a dedicated per-app/per-workspace HCP Team (`tfe_team`) with least-privilege `plan`/`apply` access on that app's workspace(s) only (and zero access to platform or other teams' workspaces). Verify the organization's `teams` entitlement before enabling API-driven HCP runs.

---

## Options Evaluated

| Criterion | Option 1: GitHub Actions–Driven HCP API Runs (`tfc-workflows-github`) Everywhere | Option 2: Keep HCP VCS-Driven Runs + HCP Teams/RBAC + GitHub Correlation | Option 3 (Recommended): Hybrid — Keep `landing-zone-aws` VCS-Driven; Reusable GitHub Actions Workflow for App Repos (**3A** HCP API-driven or **3B** Account-Local S3 + GitHub OIDC) | Option 4: Direct GitHub Actions Terraform + AWS OIDC Everywhere (Drop HCP) |
| --- | --- | --- | --- | --- |
| **GitHub Actions ↔ Terraform traceback** | **Strong:** every workflow run logs exact HCP Run ID, Run URL, plan summary, apply status, and commit SHA in PR comments, Job Summary, and GitHub Deployments. | **Weak–Moderate:** GitHub commit checks link to HCP runs on PR/push, but runs remain detached from GitHub Actions artifact deploy workflows unless custom webhooks/dispatch glue is built. | **Strong for app repos:** one reusable GitHub Actions pipeline links static checks → plan → approval → apply → artifact deploy with full run/deployment traceback. Platform repo keeps HCP's native audit trail. | **Strong:** plan, apply, and artifact deploy all execute inside GitHub Actions with native Deployment history. |
| **App-team self-service applies (no platform handoff)** | **Yes:** GitHub Environments enforce app-team approvals (`dev` auto or team reviewer; `prod` required reviewers). | **Yes, inside HCP only:** requires HCP Essentials+ Teams/RBAC so app teams log into HCP and approve their own workspaces (or `auto_apply = true` on `dev`). Teams must manage two RBAC planes (GitHub + HCP). | **Yes, inside GitHub:** app teams stay in GitHub (PRs + GitHub Environments) for both infra and app deploys; platform team is removed from routine app applies. | **Yes, inside GitHub:** app teams self-service via GitHub Environments. |
| **Public-repo & fork PR safety** | **Risky for `landing-zone-aws`:** puts an HCP apply-capable token into the public platform repo's CI. | **High:** zero secrets in GitHub Actions on all repos. | **High:** `landing-zone-aws` stays **zero-credential** in GitHub Actions. App repos isolate apply tokens/roles inside protected GitHub Environments (never exposed to fork PRs). | **Lower for platform repo:** exposes high-privilege platform AWS OIDC assume-role wiring to GitHub Actions workflow changes on a public repo. |
| **Plan vs. Apply IAM separation** | **Preserved** (`run_phase:plan` vs. `run_phase:apply` in HCP). | **Preserved** (`run_phase:plan` vs. `run_phase:apply` in HCP). | **3A:** Preserved natively in HCP. **3B:** Approximated cleanly via split GitHub Environments (`<env>-plan` read-only OIDC role vs. `<env>-apply` write OIDC role with required reviewers). | Must be re-built via split GitHub Environments on every repo including platform layers. |
| **Central OPA/Sentinel policy & state backups (#28)** | **Preserved** in HCP (100% compatible with #28). | **Preserved** in HCP (100% compatible with #28). | **3A:** Preserved natively in HCP (100% compatible with #28). **3B:** Enforced via centralized reusable workflow (`conftest`/OPA + `checkov`) + AWS SCPs/permissions boundaries; S3 versioning + KMS + cross-account backup handles DR. | Loses HCP Policy Sets and existing #28 state-backup collector; requires rebuilding state DR across every account. |
| **HCP Terraform tier / cost impact** | Requires HCP `teams` entitlement (Essentials PAYG) for scoped Team API tokens. | Requires HCP Essentials+ for multi-team RBAC in HCP UI. | **3A:** Requires HCP `teams` entitlement (Essentials PAYG). **3B:** **$0 HCP cost** — keeps platform layers comfortably inside HCP Free (500 RUM) while app repos use native S3 lockfiles (`use_lockfile = true`, Terraform >= 1.10) in their own AWS account. | $0 HCP cost, but discards already-built and tested HCP bootstrap, notifications, posture, and state-backup layers. |

---

## Decision (Proposed Recommendation)

Adopt **Option 3 (Hybrid Model)**:

### 1. Platform layers (`erritum-poc-ai/landing-zone-aws`): **Keep HCP Terraform VCS-driven**
- No change to `erritum-lz-bootstrap`, `erritum-lz-org`, `erritum-lz-identity`, `erritum-lz-security`, `erritum-lz-cloudflare`, `erritum-lz-baseline-*`, or `operations/*`.
- `landing-zone-aws` stays **zero-credential in GitHub Actions** (critical because it is a public repository controlling AWS Organizations and cross-account IAM).
- Platform runs keep manual **Confirm & Apply** in HCP Terraform (with approval-inbox improvements tracked separately in [#34](https://github.com/erritum-poc-ai/landing-zone-aws/issues/34)).

### 2. Onboarded application repositories (`stock-compare`, `abs-explorer`, future team repos): **GitHub Actions–orchestrated Terraform via a central reusable workflow**
Publish a platform-maintained, SHA-pinned **reusable GitHub Actions workflow** (e.g. `erritum-poc-ai/landing-zone-aws/.github/workflows/reusable-app-terraform.yml` or a dedicated `erritum-poc-ai/.github` repository) so app repos inherit standardized checks, traceback, and approvals in ~20 lines of YAML.

Choose **one** of the two execution backends for that reusable workflow based on the owner's HCP tier decision:

#### Path 3A (Preferred when HCP `teams` entitlement / Essentials is enabled) — **API-driven HCP Terraform runs from GitHub Actions**
- Disconnect direct HCP VCS triggers on app workspaces (`vcs_enabled = false` in `terraform/bootstrap/workloads.tf`) so GitHub Actions is the single orchestrator (avoiding duplicate runs).
- `erritum-lz-bootstrap` provisions a dedicated per-app HCP Team (`team-<repo>-<env>`) with `runs = apply` and `state_versions = read-outputs` (or `read`) **on that workspace only**, and zero organization/platform permissions. A short-lived Team API token (e.g., 90-day expiry, tracked for rotation) is stored in the app repo's protected GitHub Environment (`dev` / `staging` / `prod`).
- Workflow flow (using pinned `hashicorp/tfc-workflows-github` actions):
  1. **On PR (same-repo branches):** runs `fmt`, `validate`, `tflint`, `conftest` (same 5 platform OPA policies), then `upload-configuration` (`speculative = true`) → `create-run` (`plan_only = true`) → `plan-output`. Upserts one PR comment and writes a `$GITHUB_STEP_SUMMARY` with the **plan summary + direct HCP Run ID & URL**. (Fork PRs run credential-free static checks only.)
  2. **On merge to `main` (or `workflow_dispatch`):**
     - **Plan job:** `upload-configuration` → `create-run` (with run message embedding `GitHub Actions Run URL + commit SHA + actor` so HCP links straight back to GitHub Actions!). Writes the HCP Run ID/URL and plan diff to the GitHub Actions job summary.
     - **Apply job** (`environment: <env>`, `needs: plan`): gated by GitHub Environment protection rules (`dev`: optional auto-approve or app-team reviewer; `prod`: mandatory app-team/owner reviewer + `main` branch restriction). Calls `apply-run` on the **exact `run_id` planned in the prior job** (fail-closed if `IsConfirmable` is false or policy checks failed), then writes apply status and state-version link into the job summary.
     - **Artifact deploy job** (`needs: apply`): immediately runs the repo's keyless AWS OIDC artifact deploy (e.g., Lambda zip + S3 sync + CloudFront invalidation) reading deploy targets from account-local SSM Parameter Store.
- **Why 3A is preferred when `teams` entitlement is available:** keeps HCP remote state, automatic locking, native `run_phase:plan` vs. `run_phase:apply` AWS OIDC separation, central HCP Policy Sets, and existing #28 off-platform state backup with zero backend migration — while delivering full bidirectional GitHub Actions ↔ HCP traceback and app-team self-service applies.

#### Path 3B (Preferred if staying strictly on HCP Free without `teams` entitlement) — **Account-local S3 backend (`use_lockfile = true`) + GitHub OIDC in app repos**
- Do **not** compromise by putting an HCP `owners` token in GitHub Actions.
- Instead, keep **HCP Free** exclusively for `landing-zone-aws` platform workspaces, and let `terraform/modules/workload-account-baseline` automatically provision a private, KMS-encrypted, versioned, Public-Access-Blocked S3 state bucket inside each workload account alongside **split GitHub OIDC IAM roles**:
  - `<prefix>-<repo>-<env>-gh-plan` (read-only permissions, trusted by GitHub Environment `<env>-plan` or repo `main`/PR refs from the same repo only — never fork PRs).
  - `<prefix>-<repo>-<env>-gh-apply` (scoped write permissions from `iam_profiles`, trusted **only** by protected GitHub Environment `<env>` pinned to branch `main` with required reviewers).
- App repos use Terraform >= 1.10 native S3 locking (`use_lockfile = true` — no DynamoDB table required) inside the same reusable GitHub Actions workflow:
  - Static checks (`fmt`, `validate`, `tflint`, `conftest` with the central platform OPA rules, `checkov`) run first.
  - `plan` job saves a signed/hashed plan artifact (or re-plans with `-detailed-exitcode` inside the gated `apply` job after checking commit SHA) and posts plan summary + workflow run link on the PR / Job Summary.
  - `apply` job runs inside the protected GitHub Environment (`dev` / `prod`), applies with the `<env>-apply` OIDC role, and chains directly into artifact deployment.
- **Trade-offs to accept under 3B:** removes HCP Policy Sets and HCP #28 state-backup coverage for app repos (compensated by running the exact same OPA Rego policies in the centralized reusable workflow, enforcing AWS SCPs + IAM permissions boundaries at runtime, and enabling S3 bucket versioning + lifecycle/replication for state DR).

---

## Security & Public-Repo Guardrails (Mandatory for Both 3A and 3B)

1. **Fork PR isolation:** Never expose `TF_API_TOKEN` or AWS OIDC plan/apply roles to `pull_request` workflows triggered from forks (`if: github.event.pull_request.head.repo.full_name == github.repository`), and never use `pull_request_target` with untrusted PR code checkout. External fork PRs run credential-free static checks only.
2. **No `owners` or personal HCP tokens in CI:** Under Path 3A, verify `tfe_team` scoping with a negative test confirming the app's team token receives `404` when attempting to read or queue runs on `erritum-lz-org` or any other workspace.
3. **Immutable GitHub OIDC claims & Environment pinning:** Pin GitHub Actions trust policies to exact repository + environment (`repo:erritum-poc-ai/<repo>:environment:<env>` or immutable `job_workflow_ref` for the centralized reusable workflow) with branch deployment policy set to `main` for `prod`.
4. **Sanitized public logs & PR comments:** PR comments and public GitHub Actions job summaries must print resource counts, safe addresses, and HCP Run IDs/URLs — never raw secret values, state payloads, account IDs, or private internal identifiers.
5. **Preserve existing governance:** Keep `auto_apply = false` on `prod`, keep manual platform approval on `landing-zone-aws`, and integrate workflow run outcomes with [#36](https://github.com/erritum-poc-ai/landing-zone-aws/issues/36) observability.

---

## Pilot Acceptance Criteria (`stock-compare-dev`)

Before rolling the chosen path out to Wave 2 workloads (`abs-explorer` and future repos), validate on `stock-compare-dev`:

- [ ] **Bidirectional traceback verified:**
  - From GitHub Actions: a single workflow run shows static checks, plan summary, direct link/ID to the exact Terraform plan & apply run, approval actor, and linked artifact deploy.
  - From HCP Terraform (under 3A) or AWS CloudTrail (under 3B): the run message / STS session name records the exact GitHub repository, commit SHA, and GitHub Actions run URL.
- [ ] **Self-service apply verified:** An authorized `stock-compare` maintainer (without platform-admin HCP intervention) can review a PR plan, merge to `main`, approve the `dev` GitHub Environment (if reviewer gate is enabled), and observe both Terraform apply and artifact deploy complete cleanly.
- [ ] **Negative security tests pass:**
  - A simulated fork PR runs static checks only and has no access to HCP tokens or AWS OIDC deploy roles.
  - Under 3A: the `stock-compare-dev` HCP Team token is verified to be denied (`404`) on `erritum-lz-org` and `erritum-lz-bootstrap`.
  - Under 3B: the `dev-plan` GitHub OIDC role is verified read-only, and the `dev-apply` role rejects runs from non-`main` branches.
- [ ] **Operational coverage verified:** Backup (#28), failure alerting (#34), and observability (#36) continue to cover the piloted workspace without silent gaps.
- [ ] **ADR status promoted:** Owner approves either **Path 3A** or **Path 3B**, this ADR moves from `Proposed` to `Accepted`, and [ADR 0002](0002-remote-state-and-hcp-workspaces.md) §6 is updated to point here.
