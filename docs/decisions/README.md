# Architecture Decision Records (ADRs)

All significant architectural decisions for `landing-zone-aws` are recorded here in lightweight ADR format.

## Index

| ADR | Title | Status |
| --- | --- | --- |
| [0001](0001-iac-ownership-model.md) | Hybrid IaC Ownership Model | Accepted |
| [0002](0002-remote-state-and-hcp-workspaces.md) | Remote State & HCP Terraform Workspace Model | Accepted |
| [0003](0003-account-vending-and-ou-structure.md) | Account Vending & AWS Organizations OU Structure | Accepted |
| [0004](0004-oidc-dynamic-provider-credentials.md) | HCP Terraform OIDC Dynamic Provider Credentials | Accepted |
| [0005](0005-future-multi-cloud-seams.md) | Provider-Agnostic Seams for Future Multi-Cloud (`landing-zone-azure` / GCP) | Accepted |
| [0006](0006-automated-dependency-updates.md) | Automated Dependency Updates (Dependabot) | Accepted |
| [0007](0007-github-actions-terraform-traceback-and-self-service.md) | GitHub Actions Traceback & App-Team Self-Service Terraform Applies (HCP Standard) | Accepted |

---

## AWS-vs-Google Conflict Log

This repository is **AWS-first, Google-informed where non-conflicting**. Every conflict between AWS guidance and Google Cloud / Google Terraform guidance is explicitly logged below (one line per conflict).

1. **Tenant isolation hierarchy:** AWS uses Organizations OUs and isolated AWS Accounts (`aws_organizations_account`) as the hard IAM/billing/quota boundary; **AWS followed** — Google Cloud's Folder + Project hierarchy model (`google_project`) set aside.
2. **Remote state backend & environment layout:** AWS + HCP Terraform uses `cloud {}` workspaces (one workspace per layer or repo+env) without S3/GCS state buckets or `environments/<env>/` copy-paste folders; **AWS/HCP followed** — Google's Terraform style guide default of GCS bucket backends and per-environment directory trees set aside.
3. **CI/CD workload identity:** AWS uses IAM OIDC identity providers (`aws_iam_openid_connect_provider`) with `sts:AssumeRoleWithWebIdentity` short-lived credentials; **AWS followed** — Google Cloud's Workload Identity Pool + Service Account impersonation model set aside.
4. **Org-level guardrails & tagging:** AWS separates Service Control Policies (SCPs, subject to 5-policy / 5,120-character limits) from Tag Policies (casing/value only, requiring OPA/Sentinel for mandatory presence); **AWS followed** — Google Cloud's unified Organization Policy Constraints and Resource Manager Tag Bindings set aside.
5. **Centralised audit & security aggregation:** AWS centralises CloudTrail in a dedicated `log-archive` account (S3 Object Lock) and delegates Config/GuardDuty/Security Hub/Inspector to an `audit` account; **AWS followed** — Google Cloud's organisation-node Log Sinks and org-level Security Command Center architecture set aside.
