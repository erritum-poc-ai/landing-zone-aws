# ADR 0002: Remote State & HCP Terraform Workspace Model

- **Status:** Accepted
- **Date:** 2026-12-18
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)

## Context

Terraform state contains sensitive resource attributes and is a critical concurrency boundary. We need a remote state and execution model that eliminates per-repo backend bootstrapping, prevents cross-workspace corruption, restricts access to secret-bearing state files, and accounts for verified HCP Terraform plan limits.

## Decision

### 1. HCP Terraform as Remote State & Execution Backend
- **All post-bootstrap layers and all app repos use HCP Terraform (`cloud {}` block)** — no S3 + DynamoDB state backends in application repos.
- **Strict 1:1 workspace mapping:**
  - Platform layers in `landing-zone-aws`: `erritum-lz-bootstrap`, `erritum-lz-org`, `erritum-lz-identity`, `erritum-lz-security`, and (Phase 2 optional) `erritum-lz-networking`.
  - Application repos: `<repo>-dev`, `<repo>-staging`, `<repo>-prod` (one workspace = one repo + one environment = one state file).
- **State protections:** Rely on HCP Terraform's automatic state locking, state version history, and encryption at rest. Treat state as secret-bearing:
  - Restrict `terraform state pull` and state-version access to `platform-admins` and the owning workspace's team only.
  - Never commit `.tfstate*` files (enforced via `.gitignore`, `.pre-commit-config.yaml`, and GitHub Actions CI).

### 2. Bootstrap Chicken-and-Egg & Immediate State Migration
- `terraform/bootstrap/` runs **once** with a local backend to create initial OIDC trust and platform workspace prerequisites.
- Immediately after first apply, the operator encrypts/secures the temporary local state, switches `versions.tf` to the `cloud {}` block for `erritum-lz-bootstrap`, runs `terraform init -migrate-state`, verifies remote state in HCP Terraform, and securely deletes all local `.tfstate*` copies (see [`docs/runbooks/bootstrap.md`](../runbooks/bootstrap.md)).
- Thereafter, `bootstrap` is operated exclusively through HCP Terraform PR workflows.

### 3. Cross-Workspace Data Flow (No Global State Sharing)
- **Global remote state sharing is OFF** for every workspace.
- **Within `landing-zone-aws`:** A downstream layer (e.g., `identity`, `security`) may read specific allow-listed outputs from `erritum-lz-org` via **explicit named-workspace sharing** (`remote_state_consumer_ids`).
- **For application repos:** App repos **must NOT** read landing-zone state directly. `terraform/org/` publishes app-consumable values (account ID, deploy role ARN, environment metadata, future Phase 2 shared VPC/subnet IDs) to **AWS SSM Parameter Store** (mirrored in `registry/repos.yaml`), and app repos read them via `data "aws_ssm_parameter"` at plan time.

### 4. State Hygiene & Off-Platform DR Backup
- Never edit state by hand outside a documented runbook procedure.
- Any `terraform state mv` or `terraform state rm` requires a **second reviewer** from `@erritum-poc-ai/platform`.
- Corrupted or stuck locks follow [`docs/runbooks/state-break-glass.md`](../runbooks/state-break-glass.md).
- Drift detection is enabled on every workspace (subject to HCP tier — see verified plan gates below).
- **Off-Platform S3 State Backup (DR — Phase 2 design):** To mitigate HCP Terraform account lockout or future backend migration risk, HCP Terraform remains the **single active source of truth** (never dual-write), while a scheduled read-only AWS job (EventBridge Scheduler → Lambda using a read-only HCP state token stored in AWS Secrets Manager) exports encrypted snapshots of each workspace's current state version to a dedicated, KMS-encrypted, versioned, Public-Access-Blocked S3 bucket in **`ap-southeast-2`** with short lifecycle retention (30–90 days) and platform-admin-only IAM read access. Prevention at the source: store HCP MFA recovery codes in the password manager and add a second Org Owner when a second platform engineer joins.

### 5. Verified HCP Terraform Plan Limits (Checked Dec 2026)
> **Active organization tier (verified Dec 2026):** `erritum-poc-ai` runs on **HCP Terraform Standard** (custom `tfe_team` RBAC, native Health Assessments, unlimited VCS policy sets, and 10 concurrent remote runs are active — see [#15](https://github.com/erritum-poc-ai/landing-zone-aws/issues/15), [#28](https://github.com/erritum-poc-ai/landing-zone-aws/issues/28), and [ADR 0007](0007-github-actions-terraform-traceback-and-self-service.md)).

Verified against HashiCorp's official [HCP Terraform Subscription Plans](https://developer.hashicorp.com/terraform/cloud-docs/overview):

| Feature | Free | Essentials | Standard | Premium | Impact on `landing-zone-aws` |
| --- | --- | --- | --- | --- | --- |
| Managed resources (RUM) | Up to 500 | Unlimited (PAYG) | Unlimited | Unlimited | POC fits comfortably under 500 RUM. |
| Workspaces / Projects | Unlimited | Unlimited | Unlimited | Unlimited | 1-per-layer + 1-per-repo-env works on all tiers. |
| Concurrent remote runs | 1 | 3 | 10 | 200 | Adequate for POC; upgrade when multiple teams apply concurrently. |
| Teams & Custom RBAC | Not available | Unlimited | Unlimited | Unlimited | **Upgrade to Essentials** before onboarding non-platform app teams who need workspace-scoped RBAC and state isolation. |
| Policy sets (Sentinel / OPA) | 1 set, max 5 policies | — *(verify in org)* | Unlimited VCS sets | Unlimited | Our `policies/` suite is intentionally capped at **5 policies** to fit Free, AND mirrored via `conftest` in GitHub Actions CI for every tier. |
| Health Assessments (scheduled drift detection) | Not available | Not available | Included | Included | Workspace variable `enable_hcp_drift_detection` defaults `false` until on Standard+; The [daily posture report](../runbooks/daily-posture.md) reports a coverage gap when no recent assessment is available; static CI does not detect live drift. |
| Audit Logging | Not available | Not available | Not available | Included | Compensate on lower tiers via AWS CloudTrail (all AWS API calls logged immutably). |

### 6. Execution Boundary: Why `plan` and `apply` Run in HCP Terraform (Not GitHub Actions)
- **GitHub Actions owns credential-free code checks only:** `terraform fmt`, `terraform validate`, `tflint`, `checkov`, OPA Rego syntax checks, `forbid-tfstate`, and `registry/catalogue.md` verification. GitHub Actions holds **zero AWS credentials** and **zero HCP API tokens** — critical especially because `landing-zone-aws` is a public repository.
- **HCP Terraform (VCS-driven) owns both remote state AND `plan`/`apply` execution:**
  1. **Native Plan vs. Apply identity separation:** Speculative PR plans receive an OIDC token with `run_phase:plan` (assuming only the read-only `*-plan` IAM role); write roles (`*-apply`, `run_phase:apply`) can only be assumed after merge to `main` and manual **Confirm & Apply** (`auto_apply = false` on platform layers).
  2. **Serialised run queue, automatic locking & policy gates:** Concurrent merges cannot collide; Sentinel/OPA policy sets evaluate deterministically between `plan` and `apply`; run logs and state versions live in one audited control plane.
  3. **Zero apply-pipeline boilerplate in application repos:** Every onboarded app repo inherits the exact same PR speculative plan → merge → apply workflow via its `cloud {}` block instead of maintaining custom GitHub Actions apply workflows.
- **When GitHub Actions triggers runs instead:** For onboarded **application repositories**, [ADR 0007](0007-github-actions-terraform-traceback-and-self-service.md) ([#54](https://github.com/erritum-poc-ai/landing-zone-aws/issues/54)) amends §6: app repos call a centralized reusable GitHub Actions workflow that triggers API-driven remote runs inside **HCP Terraform Standard** using a workspace-scoped per-app Team token (preserving HCP remote state, Policy Sets, Health Assessments, and `run_phase:plan`/`apply` AWS OIDC while providing bidirectional GitHub Actions traceback and app-team self-service applies). `landing-zone-aws` platform workspaces remain strictly VCS-driven with zero-credential GitHub CI and manual platform Confirm & Apply. (For a future `landing-zone-azure` repo that opts out of HCP Terraform, per [ADR 0005](0005-future-multi-cloud-seams.md), GitHub Actions + Azure Storage remote state is an accepted non-HCP pattern.)

## Alternatives Considered

- **Running `terraform plan` / `terraform apply` directly in GitHub Actions (rejected while using HCP Terraform):** Duplicates run queueing, requires managing AWS OIDC trust and plan-artifact handling in every repo's CI YAML, increases credential/workflow attack surface (particularly on public repos), and loses native Sentinel/OPA pre-apply gates and `run_phase:plan` vs `run_phase:apply` OIDC claim separation.
- **S3 + DynamoDB remote state per repo (rejected for AWS):** Requires bootstrapping a state bucket/lock table in every vended account before the first app run and lacks native VCS speculative-plan PR integration.
- **Single shared workspace per repo with `terraform workspace select` (rejected):** Shares credentials, variables, and blast radius across `dev` and `prod` environments; harder to enforce strict per-env OIDC role isolation.

## Consequences

- Zero backend boilerplate in application repos.
- Clear, documented upgrade path from HCP Free -> Essentials (when adding separate app teams) -> Standard (when enabling native Health Assessments & unlimited VCS policy sets).
