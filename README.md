# `landing-zone-aws`

Production-shaped (POC-scoped) AWS landing zone as code and multi-repo infrastructure operating model for the **`erritum-poc-ai`** GitHub organisation.

> **Guidance posture:** This repository is **AWS-first, Google-informed where non-conflicting**. AWS official guidance governs all AWS services, IAM/security controls, account/OU structure, naming, and operational practice. Google engineering guidance fills non-conflicting gaps (design-doc structure, documentation style, SRE/SLO and error-budget practice). Every AWS-vs-Google conflict is recorded in [docs/decisions/README.md](docs/decisions/README.md).

## What this repo owns (and does NOT own)

- **Owns (Platform Foundation):** AWS Organizations & OUs, account vending, Service Control Policies (SCPs), tag policies, IAM Identity Center permission sets, security baseline (org CloudTrail, AWS Config aggregator, GuardDuty, Security Hub, optional Inspector), per-repo/per-env HCP Terraform OIDC deploy roles, SSM Parameter Store publication of app-consumable values, OPA/Sentinel policies, reusable platform modules, and the organisation-wide infrastructure registry (`registry/repos.yaml`).
- **Does NOT own (Workloads):** Application infrastructure. Each application repo keeps its own Terraform code (e.g. `infra/`), its own HCP Terraform workspace per environment, and deploys into its own AWS account using its scoped OIDC deploy role. See [ADR 0001](docs/decisions/0001-iac-ownership-model.md).

## High-level Architecture

```mermaid
flowchart TB
  subgraph GH["GitHub Org: erritum-poc-ai"]
    LZ["landing-zone-aws<br/>(Platform Foundation)"]
    APP["<app-repo><br/>(Own infra/ + PR workflow)"]
  end

  subgraph HCP["HCP Terraform (Remote State + OIDC)"]
    WS_LZ["Platform Workspaces<br/>erritum-lz-{bootstrap,org,identity,security,networking}"]
    WS_APP["App Workspaces<br/>&lt;repo&gt;-{dev,staging,prod}"]
    POL["Policy Set (OPA / Sentinel)<br/>Mandatory tags, regions, S3, SG, no static keys"]
  end

  subgraph AWS["AWS Organization (selected Region: ap-southeast-2)"]
    MGMT["Management Account<br/>Orgs, SCPs, Tag Policies, Identity Center, SSM Publication"]
    subgraph SEC_OU["Security OU"]
      LOG["erritum-log-archive<br/>Org CloudTrail S3 + Object Lock (365d)"]
      AUD["erritum-audit<br/>Config Aggregator, GuardDuty, Security Hub, Inspector"]
    end
    subgraph INFRA_OU["Infrastructure OU"]
      SHD["erritum-shared-services<br/>Phase 2 Networking / Shared DNS Stub"]
    end
    subgraph WK_OU["Workloads OU (dev / staging / prod)"]
      ACC_DEV["erritum-&lt;repo&gt;-dev"]
      ACC_STG["erritum-&lt;repo&gt;-staging"]
      ACC_PRD["erritum-&lt;repo&gt;-prod (isolated)"]
    end
    SBX["Sandbox OU"]
  end

  LZ -->|VCS| WS_LZ
  APP -->|VCS| WS_APP
  POL -.->|Checks| WS_LZ
  POL -.->|Checks| WS_APP
  WS_LZ -->|OIDC Dynamic Creds| MGMT
  WS_LZ -->|AssumeRole| LOG
  WS_LZ -->|AssumeRole| AUD
  WS_APP -->|"OIDC Dynamic Creds (1 role = 1 account)"| ACC_DEV
  WS_APP -->|"OIDC Dynamic Creds (1 role = 1 account)"| ACC_PRD
  MGMT -.->|SSM Parameter Store| WS_APP
```

### AWS reference view

![AWS landing zone architecture: GitHub runs static checks, HCP Terraform manages state and approved applies, and AWS separates management, log archive, and audit accounts. Future capabilities are marked as planned.](docs/assets/aws-landing-zone-architecture.svg)

Service icons from the [AWS Architecture Icons library](https://aws.amazon.com/architecture/icons/).

## Map of Layers & Directories

| Path | HCP Workspace | Purpose | Apply order |
| --- | --- | --- | --- |
| [`terraform/bootstrap/`](terraform/bootstrap/) | `erritum-lz-bootstrap` *(after state migration)* | **One-time** local bootstrap: HCP OIDC provider, platform deploy roles, optional HCP project/workspaces. Migrate state to HCP immediately after first apply. | 1 (once, then HCP) |
| [`terraform/org/`](terraform/org/) | `erritum-lz-org` | AWS Organizations, OUs, core & workload account vending, SCPs, Tag Policies, SSM Parameter Store publication. | 2 |
| [`terraform/identity/`](terraform/identity/) | `erritum-lz-identity` | IAM Identity Center permission sets (`platform-admin`, `deployer`, `read-only`), group mappings, account assignments (zero IAM users). | 3 |
| [`terraform/security/`](terraform/security/) | `erritum-lz-security` | Org CloudTrail -> `log-archive` (S3 Object Lock 365d + KMS), AWS Config aggregator, GuardDuty / Security Hub / Inspector delegated admin in `audit`. | 4 |
| [`terraform/networking/`](terraform/networking/) | `erritum-lz-networking` *(optional)* | **Phase 2 stub only** — documented hub-spoke design; hourly-cost resources (TGW, NAT GW) default OFF; CIDRs marked `REPLACE_ME`. | Phase 2 |
| [`terraform/modules/account-vending/`](terraform/modules/account-vending/) | *(reusable module)* | Creates a member AWS account, places it in an OU, applies mandatory tags, and outputs metadata for role/SSM wiring. | — |
| [`terraform/modules/workspace-iam-role/`](terraform/modules/workspace-iam-role/) | *(reusable module)* | Creates HCP Terraform OIDC trust + least-privilege deploy role(s) scoped to a single workspace and account. | — |
| [`policies/`](policies/) | *(HCP Policy Set & CI)* | 5 guardrails in both OPA (`.rego`) and Sentinel (`.sentinel`): mandatory tags, no public S3, no `0.0.0.0/0` ingress, the [reviewed selected Region](policies/region-boundary.json), no static IAM keys. | Every PR/plan |
| [`registry/`](registry/) | *(CI-rendered)* | `repos.yaml` source of truth + generated `catalogue.md` tracking every app repo's AWS accounts, HCP workspaces, owner, cost-centre, and data classification. | Every PR |
| [`examples/app-repo-consumer/`](examples/app-repo-consumer/) | *(template)* | Worked example of an app repo's `versions.tf`, `providers.tf`, and SSM lookups consuming this landing zone. | Reference |

## Quickstart

1. **Resolve Gate 0 prerequisites & placeholders:** Review [`docs/inputs-and-prerequisites.md`](docs/inputs-and-prerequisites.md) and replace all `REPLACE_ME_*` placeholders before any live apply.
2. **Read the architecture & ADRs:** Start with [`docs/architecture.md`](docs/architecture.md) and [`docs/decisions/README.md`](docs/decisions/README.md).
3. **Install local tooling:** Install Terraform `1.17.x`, `tflint`, `pre-commit` (and optional `checkov`), then run `pre-commit install`.
4. **Run one-time bootstrap & state migration:** Follow [`docs/runbooks/bootstrap.md`](docs/runbooks/bootstrap.md) strictly — including migrating local state into `erritum-lz-bootstrap` and destroying the local state file.
5. **Apply platform layers in order via HCP Terraform PRs:** `org` -> `identity` -> `security`.
6. **Onboard your first app repo:** Follow [`docs/onboarding-a-repo.md`](docs/onboarding-a-repo.md) and [`docs/runbooks/onboarding-a-repo.md`](docs/runbooks/onboarding-a-repo.md).

## Documentation Index

- [Gate 0 Inputs & Prerequisites](docs/inputs-and-prerequisites.md)
- [Landing Zone Architecture Design Doc](docs/architecture.md)
- [IaC & FinOps Tagging Standard](docs/tagging-standard.md)
- [Architecture Decision Records (ADRs) & AWS-vs-Google Conflict Log](docs/decisions/README.md)
- [Workload Migration and Landing Zone Membership](docs/workload-migration.md)
- [App Repo Onboarding Guide (Developer-facing)](docs/onboarding-a-repo.md)
- [Runbooks](docs/runbooks/):
  - [Bootstrap & State Migration](docs/runbooks/bootstrap.md)
  - [HCP Terraform Run Notifications](docs/runbooks/hcp-run-notifications.md)
  - [Workload Region Boundary Migration](docs/runbooks/region-boundary-migration.md)
  - [Daily AWS and Terraform Posture Checks](docs/runbooks/daily-posture.md)
  - [Automation Inventory and Change Visibility](docs/runbooks/automation-observability.md)
  - [State Break-Glass Procedure](docs/runbooks/state-break-glass.md)
  - [Onboarding a Repo (Platform Operator)](docs/runbooks/onboarding-a-repo.md)
  - [Incident Response & Blameless Postmortem Template](docs/runbooks/incident-and-postmortem.md)
- [Infrastructure Registry Catalogue](registry/catalogue.md)
