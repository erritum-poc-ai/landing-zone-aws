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

### 4. State Hygiene Rules
- Never edit state by hand outside a documented runbook procedure.
- Any `terraform state mv` or `terraform state rm` requires a **second reviewer** from `@erritum-poc-ai/platform`.
- Corrupted or stuck locks follow [`docs/runbooks/state-break-glass.md`](../runbooks/state-break-glass.md).
- Drift detection is enabled on every workspace (subject to HCP tier — see verified plan gates below).

### 5. Verified HCP Terraform Plan Limits (Checked Dec 2026)
Verified against HashiCorp's official [HCP Terraform Subscription Plans](https://developer.hashicorp.com/terraform/cloud-docs/overview):

| Feature | Free | Essentials | Standard | Premium | Impact on `landing-zone-aws` |
| --- | --- | --- | --- | --- | --- |
| Managed resources (RUM) | Up to 500 | Unlimited (PAYG) | Unlimited | Unlimited | POC fits comfortably under 500 RUM. |
| Workspaces / Projects | Unlimited | Unlimited | Unlimited | Unlimited | 1-per-layer + 1-per-repo-env works on all tiers. |
| Concurrent remote runs | 1 | 3 | 10 | 200 | Adequate for POC; upgrade when multiple teams apply concurrently. |
| Teams & Custom RBAC | Not available | Unlimited | Unlimited | Unlimited | **Upgrade to Essentials** before onboarding non-platform app teams who need workspace-scoped RBAC and state isolation. |
| Policy sets (Sentinel / OPA) | 1 set, max 5 policies | — *(verify in org)* | Unlimited VCS sets | Unlimited | Our `policies/` suite is intentionally capped at **5 policies** to fit Free, AND mirrored via `conftest` in GitHub Actions CI for every tier. |
| Health Assessments (scheduled drift detection) | Not available | Not available | Included | Included | Workspace variable `enable_hcp_drift_detection` defaults `false` until on Standard+; `.github/workflows/drift-check.yml` provides scheduled drift visibility on Free/Essentials. |
| Audit Logging | Not available | Not available | Not available | Included | Compensate on lower tiers via AWS CloudTrail (all AWS API calls logged immutably). |

## Alternatives Considered

- **S3 + DynamoDB remote state per repo (rejected for AWS):** Requires bootstrapping a state bucket/lock table in every vended account before the first app run and lacks native VCS speculative-plan PR integration.
- **Single shared workspace per repo with `terraform workspace select` (rejected):** Shares credentials, variables, and blast radius across `dev` and `prod` environments; harder to enforce strict per-env OIDC role isolation.

## Consequences

- Zero backend boilerplate in application repos.
- Clear, documented upgrade path from HCP Free -> Essentials (when adding separate app teams) -> Standard (when enabling native Health Assessments & unlimited VCS policy sets).
