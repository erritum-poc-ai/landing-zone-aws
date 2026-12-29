# `landing-zone-aws` — Architecture Design Document

- **Status:** Phase 1 Approved (POC-scoped, production-shaped)
- **Owner:** Platform Team (`@erritum-poc-ai/platform`)
- **Guidance Posture:** **AWS-first, Google-informed where non-conflicting** (see [AWS-vs-Google Conflict Log](decisions/README.md#aws-vs-google-conflict-log))
- **Selected Region:** `ap-southeast-2` (Sydney). The reviewed Region boundary is in [`policies/region-boundary.json`](../policies/region-boundary.json). The repository proposes narrowing the historical SCP ceiling; verify deployed policy and project-managed restrictions before assuming it is effective.

---

## 1. Context & Problem Statement

The `erritum-poc-ai` GitHub organisation will host multiple application repositories deploying workloads to AWS. Without a shared foundation:

1. Teams create ad-hoc AWS accounts or share a single account, widening blast radius across repos and environments.
2. Static AWS access keys proliferate across GitHub Secrets and developer laptops.
3. Audit logs, tagging, Region residency and security findings are inconsistent or missing.
4. No central inventory answers *"which repos own which AWS accounts, workspaces, and resources?"*

`landing-zone-aws` provides the shared AWS multi-account foundation, guardrails, identity baseline, and central registry — while keeping application infrastructure decentralised inside each application repository.

---

## 2. Goals & Non-Goals

### Goals (Phase 1 — Build Now)
- **Multi-account AWS Organization** with clear OU boundaries (`Security`, `Infrastructure`, `Workloads/{dev,staging,prod}`, `Sandbox`) and dedicated `prod` accounts per workload.
- **Zero long-lived AWS credentials** anywhere in GitHub, HCP Terraform, or human workflows (IAM Identity Center for humans; HCP Terraform OIDC dynamic credentials for Terraform runs).
- **Preventive & detective guardrails** from day one: SCPs (region allow-list, no root in member accounts, no static IAM users/keys, no disabling security controls), AWS Tag Policies, OPA/Sentinel plan checks, org CloudTrail into an immutable `log-archive` bucket (365-day S3 Object Lock Governance), and delegated security admin in `audit` (AWS Config aggregator, GuardDuty, Security Hub, optional Inspector).
- **Hybrid IaC ownership & clean state isolation** via HCP Terraform (one workspace per platform layer or app repo + environment; zero global state sharing; app consumption via SSM Parameter Store).
- **Central visibility without central code** via `registry/repos.yaml` + CI-generated `registry/catalogue.md` + mandatory resource tags + AWS Config aggregator.
- **POC frugality:** Default off for every hourly-cost optional service (Transit Gateway, NAT Gateway, Inspector, Control Tower).
- **Provider-agnostic seams** so naming, tagging, registry schema, and policy concepts carry unchanged to a future `landing-zone-azure` (and later `landing-zone-gcp`).

### Phase 2 Goals (Design Only — Do Not Build in Phase 1)
- Shared hub-and-spoke networking (`terraform/networking/` stub only in Phase 1; no invented CIDRs).
- Per-account AWS Budgets and Cost Anomaly Detection alarms (using user-supplied currency/amount once confirmed).
- Centralised AWS Backup baseline policy via AWS Organizations Backup Policies.

### Explicit Non-Goals
- No application infrastructure in this repository.
- No Azure or GCP Terraform code in this repository (design seam documented in [ADR 0005](decisions/0005-future-multi-cloud-seams.md) only).
- No Kubernetes / EKS cluster provisioning.
- No AWS Control Tower deployment in Phase 1 (evaluated in [ADR 0003](decisions/0003-account-vending-and-ou-structure.md)).

---

## 3. Account & OU Topology

```text
Root (r-xxxx)
├── Security OU
│   ├── erritum-log-archive       # Immutable CloudTrail & Config S3 archive (365d Object Lock)
│   └── erritum-audit             # Delegated admin: Config Aggregator, GuardDuty, Security Hub, Inspector
├── Infrastructure OU
│   └── erritum-shared-services   # Phase 2: Shared networking hub / central Route 53 DNS (stub in Phase 1)
├── Workloads OU
│   ├── dev OU                    # erritum-<repo>-dev accounts
│   ├── staging OU                # erritum-<repo>-staging accounts
│   └── prod OU                   # erritum-<repo>-prod accounts (always dedicated per repo)
└── Sandbox OU                    # Short-lived experimentation accounts (stricter budget/cleanup)
```

### Selected Region and opt-in handling

The region-boundary file describes one approved Region. Account opt-in is a separate operation and does not grant deployment permission. The new AWS experience does not authorize cross-Region deployments or replication. [`region-boundary-migration.md`](runbooks/region-boundary-migration.md) documents the legacy opt-in address, migration safeguards and differences between intended policy and live state.

---

## 4. Layer Architecture & Cross-Workspace Data Flow

| Layer | HCP Workspace | State Sharing | Cross-Layer Reads |
| --- | --- | --- | --- |
| `terraform/bootstrap/` | `erritum-lz-bootstrap` | Explicit named grant -> `org` *(only if needed)* | None (local apply once, then migrated to HCP) |
| `terraform/org/` | `erritum-lz-org` | Explicit named grant -> `identity`, `security`, `networking` | None |
| `terraform/identity/` | `erritum-lz-identity` | Disabled | Named outputs from `erritum-lz-org` (account IDs) |
| `terraform/security/` | `erritum-lz-security` | Disabled | Named outputs from `erritum-lz-org` (`log-archive` & `audit` account IDs, org ID) |
| `terraform/networking/` | `erritum-lz-networking` *(Phase 2)* | Disabled | Named outputs from `erritum-lz-org` (`shared-services` account ID) |
| App repos (`<repo>-<env>`) | `<repo>-<env>` | **Never reads landing-zone state** | Reads SSM Parameter Store `/erritum/repos/<repo>/<env>/*` |

**Global remote state sharing is OFF** across the entire HCP Terraform organisation. App repos are decoupled from landing-zone Terraform state by reading published SSM Parameter Store paths (mirrored in `registry/repos.yaml`).

**CI vs. Execution split ([ADR 0002](decisions/0002-remote-state-and-hcp-workspaces.md#6-execution-boundary-why-plan-and-apply-run-in-hcp-terraform-not-github-actions) & [ADR 0007](decisions/0007-github-actions-terraform-traceback-and-self-service.md)):** For `landing-zone-aws` platform layers, GitHub Actions runs **credential-free PR checks only** (`fmt`, `validate`, `tflint`, `checkov`, OPA syntax, `no-tfstate`, registry check) and **HCP Terraform Standard** (VCS-driven) owns remote state and manually approved applies via keyless AWS OIDC (`run_phase:plan` read-only on PRs; `run_phase:apply` after merge + confirmation). For onboarded **application repositories**, a centralized reusable GitHub Actions workflow orchestrates API-driven remote runs in HCP Terraform Standard via workspace-scoped Team tokens for bidirectional traceback and self-service applies.

---

## 5. Security & Guardrail Model (Defence in Depth)

1. **Preventive (AWS Organizations SCPs — attached to member OUs, never effective on Management Account):**
   - `erritum-baseline-guardrails`: denies `organizations:LeaveOrganization`, disabling/deleting CloudTrail/Config/GuardDuty/Security Hub/Inspector/S3 Public Access Block, root user actions in member accounts, and `iam:CreateUser` / `iam:CreateAccessKey`.
   - `erritum-region-restriction`: the repository proposes denying regional actions outside the selected Region, retaining the existing global-service `NotAction` exemptions. Verify the actual deployed SCP and AWS-managed controls; exemptions are not authorization.
2. **Preventive (AWS Tag Policies + Plan-time OPA/Sentinel):**
   - AWS Tag Policies enforce canonical casing and allowed values (`environment` in `dev|staging|prod|sandbox`, `managed-by=terraform`, `org=erritum-poc-ai`, `data-classification` in `public|internal|confidential|restricted`).
   - OPA (`.rego`, run in CI via `conftest` and/or HCP Terraform) and Sentinel (`.sentinel`, fits within HCP Free tier's 1 policy set / 5 policies cap) enforce **mandatory presence** of all 7 tags plus no public S3, no `0.0.0.0/0` SG ingress, allowed regions only, and no static IAM keys.
3. **Identity (Zero IAM Users, Zero Static Keys):**
   - Humans sign in via IAM Identity Center (built-in directory for POC, MFA required) using three least-privilege permission sets: `erritum-platform-admin` (legacy name, SecurityAudit only, 4h session), `erritum-deployer` (2h session), `erritum-read-only` (8h session).
   - Automation authenticates via HCP Terraform OIDC dynamic provider credentials (`app.terraform.io`, audience `aws.workload.identity`, `sub` pinned to exact `organization:project:workspace:run_phase`).
   - **Pre-apply validation requirement:** Every IAM policy in this repo MUST be validated with `aws accessanalyzer validate-policy` once the AWS management account is provisioned (not yet run during offline scaffolding).
4. **Detective & Audit:**
   - Multi-region Organisation CloudTrail -> `erritum-log-archive` S3 bucket (KMS CMK with rotation, S3 Public Access Block, TLS-only policy, versioning, **365-day S3 Object Lock in Governance mode**, Glacier Instant Retrieval lifecycle at 90 days).
   - AWS Config organisation aggregator + GuardDuty + Security Hub delegated to `erritum-audit`. Inspector v2 is behind `enable_inspector = false` by default to control POC cost.

---

## 6. Platform SRE: Golden Signals, SLOs & Error Budgets

Applying Google SRE Workbook practices (non-conflicting with AWS):

| Platform Capability | Golden Signal | SLI | Target SLO (30-day rolling) | Error Budget | Symptom-Based Alert |
| --- | --- | --- | --- | --- | --- |
| **Account Vending & Repo Onboarding** | Latency | Time from merged onboarding PR to working OIDC deploy role + SSM params | 95% completed within 1 business day | 5% of onboardings | Onboarding run fails or exceeds 4h in `erritum-lz-org` |
| **Platform Guardrail Pipeline (CI & HCP Plans)** | Errors / Availability | % of PR checks & HCP speculative plans completing without platform/policy-engine failure | 99.0% | ~7.2h / 30d | Consecutive CI or HCP run failures on `main` |
| **Security Telemetry Delivery** | Freshness / Errors | % of hours with CloudTrail log delivery to `log-archive` and healthy Config aggregator | 99.5% | ~3.6h / 30d | CloudTrail delivery error or S3 log gap > 60 min |
| **Configuration Drift Hygiene** | Saturation / Correctness | % of platform workspaces with zero unacknowledged drift > 48h | 95% | 5% workspace-days | Drift detected in `org`, `identity`, or `security` |

**Alerting philosophy:** Alert on **symptoms** (failed apply, missed CloudTrail delivery, drift in prod/security, critical Security Hub finding, budget threshold breach) routed to platform email + Slack webhook (configured directly in HCP Terraform / AWS SNS console — never in Git), NOT on noisy low-level causes.

---

## 7. Cost Estimates & POC Frugality

> **Disclaimer:** All figures below are **rough directional estimates** for planning only — **never quotes**. Verify current `ap-southeast-2` pricing via the [AWS Pricing Calculator](https://calculator.aws/) and [HashiCorp HCP Terraform Pricing](https://developer.hashicorp.com/terraform/cloud-docs/overview).

| Component | Phase 1 Default | Directional Monthly Estimate (USD) | Notes |
| --- | --- | --- | --- |
| AWS Organizations + OUs + SCPs + Tag Policies | **ON** | $0 | Included at no extra charge. |
| IAM Identity Center (built-in directory) | **ON** | $0 | Included at no extra charge. |
| Org CloudTrail (1st copy management events) | **ON** | ~$0–$5 (S3 + KMS) | First copy of management events is free; S3 storage + KMS requests minimal at POC volume. |
| AWS Config (rules/recording + aggregator) | **ON** *(aggregator only by default; per-account recorder opt-in)* | ~$5–$25 (estimate) | Depends on configuration item churn; keep per-account recording scoped to critical resource types during POC. |
| GuardDuty (30-day free trial, then metered) | **ON** *(toggleable)* | ~$5–$30 after trial (estimate) | Scales with CloudTrail/VPC Flow/DNS volume; S3/EKS/Malware protection left off by default. |
| Security Hub (CSPM checks) | **ON** *(toggleable)* | ~$5–$20 (estimate) | Scales with number of checks/accounts; enable AWS Foundational Security Best Practices only for POC. |
| Amazon Inspector v2 | **OFF** (`enable_inspector = false`) | Variable (per instance/image/function) | Opt-in once compute workloads exist. |
| Transit Gateway (Phase 2) | **OFF** (`enable_transit_gateway = false`) | ~$36–$50/attachment/mo (estimate) | Hourly charge per VPC attachment + per-GB processing. |
| NAT Gateway (Phase 2) | **OFF** (`enable_nat_gateway = false`) | ~$33–$45/AZ/mo (estimate) | Hourly charge + data processing. |
| HCP Terraform | **Standard** (active) | Per-RUM / Standard plan | Active org uses **HCP Terraform Standard**: unlimited custom Teams/RBAC, continuous Health Assessments (drift detection), unlimited VCS Policy Sets, and 10 concurrent remote runs (see [ADR 0002](decisions/0002-remote-state-and-hcp-workspaces.md) & [ADR 0007](decisions/0007-github-actions-terraform-traceback-and-self-service.md)). |

---

## 8. Phase 2 Design Only (Not Built in Phase 1)

### 8.1 Hub-and-Spoke Networking (`terraform/networking/` stub)
- **Target topology:** Central `erritum-shared-services` account hosts an Inspection/Egress Hub VPC and an AWS Transit Gateway (shared via AWS RAM to workload OUs), with VPC Endpoints (Interface/Gateway) centralised where cost-effective.
- **Address space:** **No CIDRs invented.** All CIDR variables remain `REPLACE_ME_*` until a network owner allocates non-overlapping pools (and confirms any on-prem/VPN overlap).
- **Cost gating:** `enable_shared_vpc`, `enable_transit_gateway`, and `enable_nat_gateway` all default to `false`. For Phase 1 POCs, standalone VPCs (or serverless/VPC-less workloads) avoid ~$100+/mo in idle TGW + multi-AZ NAT Gateway costs.
- **DNS:** Deferred (`none for Phase 1`). In Phase 2, delegate a root/subdomain to Route 53 in `erritum-shared-services` with per-environment subzones delegated to workload accounts.

### 8.2 Per-Account Cost Budgets & Anomaly Detection
- **Confirmed inputs:** Monthly POC budget **`50 USD`**, alert email supplied via HCP/AWS console (kept out of public Git), thresholds **50% (actual)**, **80% (actual + forecasted)**, **100% (actual + forecasted)**.
- **Design:** Deploy `aws_budgets_budget` (org-wide + per-account linked filter by `LinkedAccount`) and `aws_ce_anomaly_monitor` + `aws_ce_anomaly_subscription` from the management account (or billing-delegated account), routing alerts to an SNS topic subscribed by platform email and (optionally) AWS Q Developer in chat applications / Slack webhook.
- **Tag-based cost allocation:** Activate `org`, `repo`, `owner`, `environment`, and `cost-centre` as AWS Cost Allocation Tags in Billing Console so spend breaks down cleanly by repo and cost centre.

### 8.3 Centralised Backup Baseline
- **Design:** Evaluate a baseline backup plan for `Workloads/prod` (daily snapshots, 30-day retention, encrypted with KMS, within the selected Region). Cross-Region copies are not available under this project's current constraints.
- **POC stance:** Disabled in Phase 1 to avoid unnecessary snapshot storage charges on ephemeral POC resources; enable when the first stateful `prod` workload is onboarded.

---

## 9. Alternatives Considered & Trade-offs

| Topic | Chosen Approach | Alternative Considered | Why Chosen / Trade-off Accepted |
| --- | --- | --- | --- |
| IaC ownership | Hybrid (central platform, decentralised app repos) | Monorepo for all app + platform Terraform | Eliminates platform PR bottleneck & isolates blast radius; requires `registry/repos.yaml` + Config aggregator for central visibility ([ADR 0001](decisions/0001-iac-ownership-model.md)). |
| Account vending | Lightweight Terraform `aws_organizations_account` | AWS Control Tower / AFT | Faster, cheaper, and fully declarative for a POC; lacks Control Tower's pre-packaged console dashboard, which we cover with Security Hub + Config ([ADR 0003](decisions/0003-account-vending-and-ou-structure.md)). |
| State backend | HCP Terraform (`cloud {}`) | S3 + DynamoDB per account | Removes per-repo backend bootstrapping and gives native OIDC + VCS runs; introduces HCP tier boundaries for teams/drift ([ADR 0002](decisions/0002-remote-state-and-hcp-workspaces.md)). |
| Log Lock mode | S3 Object Lock **Governance** (365d) | S3 Object Lock **Compliance** (365d–7y) | Governance allows break-glass cleanup during POC tear-down with explicit permission while blocking accidental deletion; prod regulated workloads should upgrade to Compliance mode. |
| Policy enforcement | Dual OPA + Sentinel (5 core policies) | Sentinel only | 5 policies fit HCP Free tier's 1-set/5-policy cap, while OPA (`conftest`) runs free in GitHub Actions PR CI regardless of HCP tier. |

### Proposed CloudTrail delivery notifications

The management account publishes delivery metadata to an SNS topic in the selected Region. Only the organization trail is granted service access to publish. The topic uses the management monitoring key with a separate SNS encryption context. It has no automatic subscriptions. Review message volume, cost, recipients and topic access before rollout. Verify the rendered bootstrap policy in Access Analyzer, validate key access and confirm CloudTrail delivery status before relying on notifications. No log contents should be sent to subscribers.
