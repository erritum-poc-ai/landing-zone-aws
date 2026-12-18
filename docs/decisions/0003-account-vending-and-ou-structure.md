# ADR 0003: Account Vending & AWS Organizations OU Structure

- **Status:** Accepted
- **Date:** 2026-12-18
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)

## Context

We need an AWS multi-account hierarchy aligned with AWS multi-account best practices (AWS Security Reference Architecture / Organizing Your AWS Environment) while staying lightweight, declarative, and cost-frugal for a POC.

## Decision

### 1. Organisational Unit (OU) Structure
Create four top-level OUs under the AWS Organization Root:
- **`Security`** — houses `erritum-log-archive` and `erritum-audit`.
- **`Infrastructure`** — houses `erritum-shared-services` (Phase 2 networking/DNS hub).
- **`Workloads`** — subdivided into nested OUs: `dev`, `staging`, and `prod`. Every application repo receives dedicated accounts per required environment; **`prod` always receives its own isolated AWS account**.
- **`Sandbox`** — isolated experimentation accounts with strict budget controls and no production connectivity.

### 2. Declarative Terraform Account Vending (`modules/account-vending`)
- Vend accounts via `aws_organizations_account` inside `terraform/org/` rather than deploying AWS Control Tower / Account Factory for Terraform (AFT) in Phase 1.
- Naming convention: `<prefix>-<purpose>` for core accounts (e.g. `erritum-log-archive`, `erritum-audit`, `erritum-shared-services`) and `<prefix>-<repo>-<env>` for workload accounts (e.g. `erritum-payments-api-prod`).
- Member account email convention: `aws+<account-name>@<email-domain>` (RFC 5233 plus-addressing; configurable via `account_email_domain` variable, currently `REPLACE_ME_EMAIL_DOMAIN`).
- Set `close_on_deletion = false` on `aws_organizations_account` in Terraform to prevent accidental irreversible account closure during refactors.

### 3. Operational Guardrails Verified Against AWS Behaviour
- **Account offboarding order:** Per AWS Organizations behaviour, a suspended/closed account cannot be removed from an organisation until permanently closed (~90 days). Always remove/offboard cleanly following AWS docs rather than closing abruptly.
- **Opt-in region (`ap-southeast-4`):** Because `ap-southeast-4` (Melbourne) is an opt-in AWS region alongside primary `ap-southeast-2` (Sydney), cross-account `AssumeRole` into `ap-southeast-4` requires the **target account** to enable `ap-southeast-4`. Our `account-vending` module documents enabling `ap-southeast-4` per account via AWS Account Management (`aws_account_region` / Console) before deploying Melbourne resources.
- **Management Account discipline:** SCPs do **not** apply to the AWS Management Account. Therefore, the Management Account hosts **zero** application workloads and zero human IAM users — only Organizations, Identity Center administration, and billing.

## Alternatives Considered

- **AWS Control Tower + AFT (deferred):** Provides a turnkey console UI and pre-built guardrails, but introduces hidden managed resources, slower iteration, CloudFormation StackSet overhead, and additional baseline Config/Lambda/CodePipeline costs that violate POC frugality. Because our OU names (`Security`, `Infrastructure`, `Workloads`, `Sandbox`) follow AWS's standard SRA layout, adopting Control Tower later (enrolling existing OUs) remains possible without re-architecting.
- **Single AWS account with VPC/IAM separation (rejected):** Fails hard blast-radius, billing, API-quota, and `prod` isolation requirements.

## Consequences

- Account creation is fast, transparent, and reviewable in Git PRs.
- Bootstrap of per-account OIDC providers and deploy roles happens via the reusable `workspace-iam-role` module using the initial `OrganizationAccountAccessRole` (or platform-provisioned automation role).
