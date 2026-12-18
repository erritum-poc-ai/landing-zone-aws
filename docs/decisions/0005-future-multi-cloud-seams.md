# ADR 0005: Provider-Agnostic Seams for Future Multi-Cloud

- **Status:** Accepted
- **Date:** 2026-12-18
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)

## Context

`erritum-poc-ai` is building its AWS foundation first (`landing-zone-aws`), with **`landing-zone-azure`** as the likely next cloud (preferred over GCP), and `landing-zone-gcp` potentially following later. We must avoid building Azure/GCP code prematurely while ensuring our operating model, naming, tagging, registry, and policy semantics do not need to be rewritten when Azure arrives.

## Decision

Keep all **AWS-specific Terraform implementation** isolated inside `landing-zone-aws` (`terraform/` and AWS-specific modules), while standardising five **cloud-agnostic operating-model seams** that carry over unchanged to `landing-zone-azure` and `landing-zone-gcp`:

| Seam | Standard Shared Across Clouds | AWS Implementation (`landing-zone-aws`) | Expected Future Azure Implementation (`landing-zone-azure`) |
| --- | --- | --- | --- |
| **1. Naming convention** | `<prefix>-<scope>-<env>` (prefix `erritum`; envs `dev\|staging\|prod\|sandbox`; `prod` always isolated) | AWS Accounts (`erritum-<repo>-<env>`) + OUs | Azure Subscriptions (`erritum-<repo>-<env>`) + Management Groups |
| **2. Mandatory tags (7 keys)** | `org`, `repo`, `owner`, `environment`, `cost-centre`, `managed-by`, `data-classification` | AWS Tag Policies + OPA/Sentinel + provider `default_tags` | Azure Policy (`Require a tag on resources`) + OPA + provider tags |
| **3. Registry schema** | `registry/repos.yaml` schema includes `cloud: aws\|azure\|gcp`, `environments[].tenant_id` (account/subscription/project), `workspace`, `cost_centre`, `data_classification` | Populated in `landing-zone-aws/registry/repos.yaml` (can later federate into an org-level catalogue) | Same YAML schema and renderer (`render_catalogue.py`) reused unchanged |
| **4. Policy semantics** | 5 core policy intents: mandatory tags, no public object storage, no unrestricted ingress, allowed residency regions (Australia), no static credentials | OPA (`.rego`) + Sentinel (`.sentinel`) + AWS SCPs | Same OPA policy intents targeting `azurerm_*` resources + Azure Policy |
| **5. Remote state principles** | Per-repo/per-env isolated state, locking, versioning, encryption at rest, no shared state, no committed `.tfstate`, short-lived federated auth | HCP Terraform (`cloud {}`) + AWS OIDC | **Backend may differ** (e.g., Azure Storage Account with Entra ID auth + blob lease locking, or HCP Terraform) — the **isolation & hygiene principles remain identical** |

### Specific Azure Constraint Noted Early
- Unlike AWS, we cannot provision Azure subscriptions solely via GitHub Actions/OIDC out of the box without Enterprise Agreement / MCA / Billing Account permissions configured in Entra ID. Therefore, `landing-zone-azure` will likely have a distinct subscription-vending bootstrap path and potentially a non-HCP state backend. Keeping the state *principles* decoupled from the HCP *implementation* prevents lock-in.

## Non-Goals

- Do NOT write Azure or GCP Terraform modules, providers, or workspaces inside `landing-zone-aws`.

## Consequences

- Teams onboarding to Azure later experience the exact same tag keys, repo registry format, environment isolation, PR workflow, and policy expectations.
- `landing-zone-aws` stays focused, clean, and strictly AWS-native.
