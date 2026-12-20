# ADR 0007: GitHub Actions Traceback & App-Team Self-Service Terraform Applies (HCP Standard)

- **Status:** Accepted (approved by owner on 2026-12-20 — resolves [#54](https://github.com/erritum-poc-ai/landing-zone-aws/issues/54))
- **Date:** 2026-12-20
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)
- **Amends:** [ADR 0002](0002-remote-state-and-hcp-workspaces.md) §6 (Execution Boundary for application repositories only; platform layers in `landing-zone-aws` remain strictly VCS-driven)

> **Operational review:** The [token-free and rotation design](../reviews/hcp-token-free-and-rotation-design.md) identifies gaps between this ADR's intended controls and the current workflow. In particular, the same-repository PR plan job receives a team token with workspace apply permission before the later environment-gated apply job. Treat environment isolation, policy-set enforcement and backup coverage as unverified until independently checked. The review is proposed; this ADR's decision is not changed by it.

---

## Context

[ADR 0002](0002-remote-state-and-hcp-workspaces.md) §6 established a strict split:

- **GitHub Actions** runs credential-free static checks (`terraform fmt`, `validate`, `tflint`, OPA/Checkov) and later artifact deploys (`deploy-dev.yml`).
- **HCP Terraform (VCS-driven)** runs `plan` and `apply` directly from GitHub webhooks with manual **Confirm & Apply** in the HCP UI.

That boundary remains ideal for `landing-zone-aws` itself (a public platform repository with high-privilege Org/IAM/Security workspaces). However, during the `stock-compare-dev` pilot ([#40](https://github.com/erritum-poc-ai/landing-zone-aws/issues/40), reviewed in [#53](https://github.com/erritum-poc-ai/landing-zone-aws/issues/53)), applying the exact same VCS-only model to onboarded application repositories surfaced two scaling problems:

1. **No end-to-end GitHub Actions ↔ Terraform traceback:** Infrastructure plans/applies happen out-of-band in HCP Terraform via VCS webhooks while CI tests, security scans, and Lambda/SPA artifact deployments run in GitHub Actions. Operators cannot trace from a single GitHub Actions workflow run or GitHub Deployment directly to the exact Terraform `plan` and `apply` run (run ID, plan diff, apply outcome, actor) that changed the underlying infrastructure — nor chain an infra apply cleanly into an artifact deploy.
2. **Platform-team apply bottleneck:** Handing off to `@erritum-poc-ai/platform` to log into HCP Terraform and click **Confirm & Apply** on every onboarded app workspace is cumbersome and does not scale once additional teams onboard repositories ([#38](https://github.com/erritum-poc-ai/landing-zone-aws/issues/38)).

### Verified Platform Entitlement: HCP Terraform Standard

The `erritum-poc-ai` HCP Terraform organization runs on **HCP Terraform Standard** (verified via active native Health Assessments in [#15](https://github.com/erritum-poc-ai/landing-zone-aws/issues/15) and live custom `tfe_team` RBAC — `state-backup-readers` and `posture-readers` — in [#28](https://github.com/erritum-poc-ai/landing-zone-aws/issues/28)). This provides:

- **Unlimited custom Teams & workspace-scoped RBAC** (enabling per-app, single-workspace Team API tokens with zero access to platform workspaces).
- **Native Health Assessments** (continuous drift detection across all workspaces).
- **Unlimited VCS Policy Sets** (server-side Sentinel/OPA enforcement between `plan` and `apply` that cannot be bypassed by editing app CI YAML).
- **10 concurrent remote runs.**

### Hard Security Rule on HCP API Tokens

Per [HashiCorp API Tokens](https://developer.hashicorp.com/terraform/cloud-docs/users-teams-organizations/api-tokens), organization API tokens cannot start runs, and an `owners` team token or personal user token has full admin rights across the entire organization. Therefore, **an `owners` team token or personal user token must NEVER be placed into any application repository's GitHub Actions secrets**. Every API-driven app workflow **must** use a dedicated per-workspace HCP Team (`tfe_team`) restricted strictly to that single workspace.

---

## Options Evaluated

| Criterion | Option 1: GitHub Actions–Driven HCP API Runs Everywhere | Option 2: Keep HCP VCS-Driven Runs + HCP Teams/RBAC + GitHub Correlation | Option 3 / Path 3A (**Selected**): Hybrid — `landing-zone-aws` VCS-Driven; App Repos via Reusable GitHub Actions Workflow → HCP Standard API Runs | Option 3 / Path 3B (Not Selected): App Repos Direct in GitHub Actions (Account-Local S3 + GitHub OIDC) |
| --- | --- | --- | --- | --- |
| **GitHub Actions ↔ Terraform traceback** | **Strong** | **Weak–Moderate** (detached from artifact deploy workflows) | **Strong for app repos:** single pipeline links checks → HCP plan → approval/auto-apply → artifact deploy with bidirectional Run ID/URL traceback | **Strong**, but fragments control planes between HCP (platform) and S3 (apps) |
| **App-team self-service applies** | **Yes** (GitHub Environments) | **Yes, in HCP UI only** (two RBAC planes to manage) | **Yes, inside GitHub:** `dev` auto-applies after reviewed PR merge to `main`; `prod` gated by protected GitHub Environment reviewers | **Yes, inside GitHub** |
| **Public-repo & fork PR safety** | **Risky for `landing-zone-aws`** (puts apply token in public platform CI) | **High** (zero CI secrets) | **High:** `landing-zone-aws` stays **zero-credential** in CI; app repos isolate Team tokens in protected GitHub Environments (never exposed to fork PRs) | **High** if split GitHub Environments enforced |
| **Plan vs. Apply IAM separation** | **Preserved** (`run_phase:plan`/`apply`) | **Preserved** | **Preserved natively in HCP** (`run_phase:plan` vs. `run_phase:apply`); GitHub Actions holds zero AWS credentials for Terraform | Must approximate via split GitHub Environments |
| **HCP Standard features (Drift, Policy Sets, #28 Backup)** | **Preserved** | **Preserved** | **100% preserved** (Health Assessments, unbypassable server-side Policy Sets, unified #28 state backups) | **Lost for app repos** (no Health Assessments, no HCP Policy Sets, separate S3 backup design) |
| **Token / secret management** | Per-workspace HCP Team tokens (90-day rotation) | Zero CI tokens | Per-workspace HCP Team token in app GitHub Environment (90-day expiry, 30d/7d alerts) | Zero HCP tokens (OIDC only) |

---

## Decision

Adopt **Option 3 / Path 3A (Hybrid Model on HCP Terraform Standard)**:

### 1. Platform layers (`erritum-poc-ai/landing-zone-aws`): **Keep HCP Terraform VCS-driven**
- No change to `erritum-lz-bootstrap`, `erritum-lz-org`, `erritum-lz-identity`, `erritum-lz-security`, `erritum-lz-cloudflare`, `erritum-lz-baseline-*`, or `operations/*`.
- `landing-zone-aws` remains **zero-credential in GitHub Actions**.
- Platform layers retain **human PR review** and **manual Confirm & Apply in HCP Terraform** (approval-inbox improvements tracked in [#34](https://github.com/erritum-poc-ai/landing-zone-aws/issues/34)).

### 2. Onboarded application repositories (`stock-compare`, `abs-explorer`, future team repos): **Centralized reusable GitHub Actions workflow driving HCP Standard remote runs**
- Disconnect direct HCP VCS triggers on app workspaces (`vcs_enabled = false` in `terraform/bootstrap/workloads.tf`) so GitHub Actions is the single orchestrator and duplicate runs never occur.
- `erritum-lz-bootstrap` provisions a dedicated per-workspace HCP Team (`team-<repo>-<env>`) with `visibility = "secret"`, `allow_member_token_management = false`, zero organization permissions, and workspace-scoped permissions (`runs = "apply"`, `state_versions = "read-outputs"`, `variables = "none"`, `workspace_locking = false`, `sentinel_mocks = "none"`).
- A short-lived Team API token (90-day expiry) is stored in the app repo's GitHub Environment (`dev` / `staging` / `prod`) as `TF_API_TOKEN`.
- Every app repo calls the centralized, version-pinned reusable workflow (`.github/workflows/reusable-app-terraform.yml` in `erritum-poc-ai/landing-zone-aws`):
  1. **On Pull Request (all PRs including forks):** runs credential-free static checks (`terraform fmt -check`, `terraform validate`, `tflint`, `conftest` using `landing-zone-aws/policies/opa`).
  2. **On Pull Request (same-repo branches only):** runs `hashicorp/tfc-workflows-github` `upload-configuration` (`speculative = true`) → `create-run` (`plan_only = true`, run message includes PR number, commit SHA, and GitHub Actions run URL) → `plan-output`. Upserts a PR comment and writes `$GITHUB_STEP_SUMMARY` with resource counts and the direct **HCP Run ID & URL**.
  3. **On push to `main` (after PR merge) or `workflow_dispatch`:**
     - **Plan job:** `upload-configuration` → `create-run` (run message embeds GitHub Actions Run URL, commit SHA, and actor for reverse traceback from HCP → GitHub). Writes HCP Run ID/URL and plan summary to `$GITHUB_STEP_SUMMARY`.
     - **Apply job (`needs: plan`):**
       - **`dev` environment:** configured to **auto-apply** immediately once the plan succeeds and passes HCP Policy Sets (removing manual Confirm & Apply friction after a reviewed PR merges to `main`).
       - **`staging` / `prod` environments:** gated by protected **GitHub Environment required reviewers** (owning app team / platform owner) restricted to branch `main`, then calls `apply-run` on the **exact `run_id`** planned in the prior job (fail-closed if `IsConfirmable` is false or policy checks failed).
     - **Artifact deploy job (`needs: apply`):** chains directly into the repo's keyless AWS OIDC artifact deploy (e.g., Lambda zip + S3 sync + CloudFront invalidation), reading runtime targets from account-local SSM Parameter Store (`/erritum/repos/<repo>/<env>/deploy/*`).

### 3. Pull Request Review Policy
- **Keep human PR review before merging to `main`**, especially on public repositories (enforced via GitHub branch protection / rulesets and `CODEOWNERS`). Auto-applying `dev` *after* a reviewed PR merges eliminates platform handoff without allowing unreviewed code onto `main`.

---

## Security & Public-Repo Guardrails (Mandatory)

1. **Fork PR isolation:** Never expose `TF_API_TOKEN` or AWS OIDC roles to `pull_request` workflows triggered from forks (`github.event.pull_request.head.repo.full_name == github.repository`), and never use `pull_request_target` with untrusted PR code checkout.
2. **Strict Team token scoping & negative test:** Verify that every app Team token receives `404` when attempting to read or trigger runs on `erritum-lz-org`, `erritum-lz-bootstrap`, or any other app's workspace.
3. **Token lifecycle:** Issue Team tokens with finite expiry (90 days max), monitor HCP's 30-day and 7-day expiry notifications, and revoke immediately on offboarding or suspected exposure.
4. **Sanitized public logs & PR comments:** Print only resource counts, safe Terraform addresses, and HCP Run IDs/URLs — never secret values, raw state payloads, account IDs, or private identifiers.
5. **Preserve existing governance:** Keep `auto_apply = false` on `prod` and all `landing-zone-aws` workspaces; maintain full coverage under #28 state backups, #15 daily posture, and #36 observability.

---

## Alternatives Considered (Not Selected)

- **Path 3B (Direct GitHub Actions Terraform with account-local S3 `use_lockfile = true` + GitHub OIDC):** Strong zero-token alternative if on HCP Free, but discards HCP Standard features we already have active (continuous Health Assessments, unbypassable server-side Policy Sets, native `run_phase:plan`/`apply` OIDC separation, and unified #28 state backups). Revisit only if the organization ever downgrades off HCP Standard.
- **Option 2 (HCP VCS + HCP UI RBAC):** Forces app teams to operate across two approval UIs (GitHub + HCP) and leaves infrastructure applies detached from GitHub Actions artifact deployments.

---

## Pilot Acceptance Criteria (`stock-compare-dev`)

Validate on `stock-compare-dev` before rolling out to Wave 2 (`abs-explorer` and future repos):

- [ ] **Bidirectional traceback verified:** GitHub Actions run displays static checks, plan summary, direct HCP Run ID/URL, apply status, and chained artifact deploy; HCP Run message displays the exact GitHub repo, commit SHA, and GitHub Actions Run URL.
- [ ] **Self-service `dev` auto-apply verified:** Merging a reviewed PR to `main` in `stock-compare` automatically plans, passes HCP Policy Sets, applies in HCP Standard, and chains into `deploy-dev` without platform-team intervention.
- [ ] **Negative security tests pass:** Fork PRs run static checks only with zero access to `TF_API_TOKEN`; the `team-stock-compare-dev` HCP Team token receives `404` on `erritum-lz-org` and `erritum-lz-bootstrap`.
- [ ] **Operational coverage verified:** Health Assessments, #28 independent state backups, and #15 daily posture continue covering `stock-compare-dev` with no silent gaps.
