# IaC & FinOps Tagging Standard

- **Owner:** Platform Team (`@erritum-poc-ai/platform`)
- **Applies to:** Every repository and cloud resource in the `erritum-poc-ai` organisation (AWS today; reused unchanged in future `landing-zone-azure` and `landing-zone-gcp` per [ADR 0005](decisions/0005-future-multi-cloud-seams.md)).
- **Tracking Issue:** [#4](https://github.com/erritum-poc-ai/landing-zone-aws/issues/4)

---

## 1. Purpose

Consistent tagging serves two operational goals simultaneously:
1. **IaC Governance & Ownership:** Answer *"which GitHub repository, team, environment, and Terraform state owns this resource?"* during incidents, audits, and decommissioning.
2. **FinOps Cost Attribution:** Break down 100% of AWS spend in Cost Explorer, AWS Budgets, and Cost & Usage Reports (CUR) by `cost-centre`, `repo`, `owner`, and `environment` — enabling showback/chargeback and spotting idle `dev`/`sandbox` waste early.

---

## 2. Mandatory Tags (Required on Every Taggable Resource)

All **7 mandatory tags** MUST be applied to every taggable resource via provider-level `default_tags` (see [examples/app-repo-consumer/providers.tf](../examples/app-repo-consumer/providers.tf)):

| Tag Key (exact lowercase) | Required Value / Format | FinOps Cost Allocation Tag? | Purpose |
| --- | --- | --- | --- |
| `org` | `erritum-poc-ai` | Yes | Top-level GitHub / platform organisation identifier. |
| `repo` | Exact GitHub repository slug (e.g. `payments-api`, `landing-zone-aws`) | Yes | Maps every cloud resource back to its source IaC repository and `registry/repos.yaml`. |
| `owner` | GitHub team slug or handle (e.g. `@erritum-poc-ai/platform`) | Yes | Incident & cost-review escalation owner. |
| `environment` | One of: `dev`, `staging`, `prod`, `sandbox` | Yes | Separates production from non-production spend and risk posture. |
| `cost-centre` | Lowercase alphanumeric/hyphen code matching `registry/repos.yaml` (e.g. `platform-poc`, `cc-payments`) — **never `REPLACE_ME*`** | Yes | Primary FinOps accounting / showback rollup key. |
| `managed-by` | `terraform` | Yes | Distinguishes IaC-managed resources from manual console drift. |
| `data-classification` | One of: `public`, `internal`, `confidential`, `restricted` | Yes | Drives encryption, backup, and audit-review priorities. |

---

## 3. Optional FinOps & Operational Tags (Recommended)

Use these optional keys where helpful (all lowercase kebab-case):

| Tag Key | Example Values | When to Use |
| --- | --- | --- |
| `service` | `checkout-api`, `billing-worker` | Multi-service repositories that need per-component cost breakdowns inside one repo. |
| `auto-shutdown` | `weekdays-aest`, `off` | Non-prod (`dev`/`sandbox`) EC2/RDS/ECS workloads eligible for scheduled off-hours stop. |
| `ttl` | `2026-12-31`, `7d` | Ephemeral `sandbox` experiments slated for automatic teardown review. |
| `backup-tier` | `daily-30d`, `none` | Phase 2 AWS Backup Policy selection for stateful `prod` workloads. |

---

## 4. Defence-in-Depth Enforcement Layers

No single AWS mechanism enforces both tag *presence* and *values* across every service, so we enforce this standard across **four complementary layers**:

1. **Author-time (`default_tags`):** Every Terraform root module sets all 7 tags once on `provider "aws" { default_tags { ... } }`, eliminating per-resource boilerplate.
2. **Plan-time (OPA & Sentinel):**
   - [policies/opa/mandatory_tags.rego](../policies/opa/mandatory_tags.rego) and [policies/sentinel/mandatory-tags.sentinel](../policies/sentinel/mandatory-tags.sentinel) block any `create`/`update` missing any of the 7 keys, using disallowed enum values, or leaving `REPLACE_ME*` placeholders.
3. **API-time (AWS Organizations Tag Policy):**
   - `erritum-mandatory-tags` ([terraform/org/tag_policies.tf](../terraform/org/tag_policies.tf)) enforces canonical key casing and allowed values across 13 core AWS services (`ec2`, `s3`, `rds`, `lambda`, `dynamodb`, `ecs`, `kms`, `secretsmanager`, `sqs`, `sns`, `logs`).
4. **FinOps & Detective (Cost Allocation Tags + AWS Budgets + AWS Config):**
   - All 7 tag keys are activated as AWS Cost Allocation Tags ([terraform/org/cost_allocation_tags.tf](../terraform/org/cost_allocation_tags.tf)) so they appear in Cost Explorer within ~24 hours of first usage.
   - Organisation monthly budget (**50 USD**, alerts at **50% / 80% / 100%**) runs in [terraform/org/budgets.tf](../terraform/org/budgets.tf).
   - AWS Config organisation aggregator in `erritum-audit` provides live cross-account tag compliance visibility.

---

## 5. FinOps Operating Cadence & Untagged Resource SLA

- **Weekly (POC) / Monthly (Steady-state):** Review Cost Explorer grouped by `cost-centre` and `repo`, plus the `untagged` bucket.
- **Remediation SLA:** Any untagged resource surfaced in Cost Explorer or AWS Config must be tagged via PR (or terminated if orphaned in `sandbox`/`dev`) within **5 business days**.
- **Exceptions:** Resources that genuinely do not support AWS tagging (e.g. certain IAM policy attachments or account-level settings) are automatically skipped by our OPA/Sentinel `taggable()` check. Any other exception requires a documented PR approval from `@erritum-poc-ai/platform`.
