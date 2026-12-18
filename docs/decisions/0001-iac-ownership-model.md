# ADR 0001: Hybrid IaC Ownership Model

- **Status:** Accepted
- **Date:** 2026-12-18
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)

## Context

In a multi-repository GitHub organisation (`erritum-poc-ai`), infrastructure-as-code can be owned centrally in one repository, completely decentralised with no shared guardrails, or split along platform vs. workload boundaries.

## Decision

Adopt a **Hybrid IaC ownership model: centralise the platform, decentralise workload IaC.**

1. **`landing-zone-aws` owns ONLY platform concerns:**
   - AWS Organizations, OUs, and account vending.
   - Preventive guardrails: SCPs, AWS Tag Policies, OPA/Sentinel policy sets.
   - Human identity: IAM Identity Center permission sets and group assignments.
   - Security baseline: Organisation CloudTrail -> `log-archive`, AWS Config aggregator, GuardDuty, Security Hub, optional Inspector delegated to `audit`.
   - Per-repo / per-environment HCP Terraform OIDC deploy roles.
   - SSM Parameter Store publication of values app repos need.
   - Reusable platform Terraform modules and the central repo registry (`registry/repos.yaml`).
2. **Each application repository owns its own workload Terraform:**
   - Lives in `infra/` (or `terraform/`) inside that application repo alongside the application code.
   - Connects to its own HCP Terraform workspace per environment (`<repo>-dev`, `<repo>-staging`, `<repo>-prod`) and deploys into its own AWS account (`prod` always isolated).
   - Repo owners review, plan, and apply their own application infrastructure; the platform team reviews guardrail/platform changes, not every application PR.
3. **Genuinely shared services** (Phase 2 shared VPC hub, central DNS) are platform-owned in their own layer/workspace (`terraform/networking/` here, or a dedicated platform repo if it outgrows a layer) — never inside an application repo and never mixed into `org/` or `identity/`.
4. **Central tracking without central code** is achieved via three complementary mechanisms:
   - **Declared inventory:** `registry/repos.yaml` in `landing-zone-aws` (with CI-generated `registry/catalogue.md`).
   - **Mandatory tags on every resource:** `org=erritum-poc-ai`, `repo=<github-repo>`, `owner`, `environment` (`dev|staging|prod|sandbox`), `cost-centre`, `managed-by=terraform`, `data-classification` — enforced by AWS Tag Policies + OPA/Sentinel.
   - **Live inventory:** AWS Config organisation aggregator + Security Hub in `erritum-audit`.

## Rationale

- **Blast radius containment:** State and apply failures stay strictly inside one `<repo>-<env>` workspace and one AWS account.
- **Least-privilege OIDC:** Each workspace's IAM deploy role is scoped to its own AWS account — eliminating any cross-account "god role" for application deployments.
- **No review bottleneck:** Application teams move at their own cadence within automated guardrails.
- **Lifecycle cohesion:** Infrastructure code evolves and is archived together with the repository it serves.

## Alternatives Considered

- **Single IaC monorepo (rejected):** Centralises all app + platform Terraform into `landing-zone-aws`. Rejected because it turns the platform team into a merge bottleneck, creates coupled releases between app code and infra code, and encourages overly broad deploy roles.
- **Fully decentralised with no landing zone (rejected):** Every repo creates its own AWS account/backend/guardrails. Rejected because it leads to inconsistent security posture, static credentials, and zero organisation-wide visibility.

## Consequences

- Every new app repo goes through a lightweight onboarding PR to `landing-zone-aws` (adding its `registry/repos.yaml` entry, account vending, OIDC role, and SSM parameters).
- Platform team invests in clear onboarding docs (`docs/onboarding-a-repo.md`), a worked consumer example (`examples/app-repo-consumer/`), and automated policy checks.
