# Onboarding a New Application Repo to `landing-zone-aws`

This guide explains how an application team in `erritum-poc-ai` gets AWS accounts, HCP Terraform workspaces, keyless OIDC deploy roles, SSM Parameter Store configuration, and a central registry entry.

> **Ownership reminder ([ADR 0001](decisions/0001-iac-ownership-model.md)):** Your application Terraform code lives in **your own repo** (under `infra/` or `terraform/`), **not** in `landing-zone-aws`.

---

## What You Get After Onboarding

For each requested environment (e.g. `dev`, `staging`, `prod` — where **`prod` always gets its own dedicated AWS account**):

1. **Dedicated AWS Account:** `erritum-<repo>-<env>` placed in the matching `Workloads/<env>` OU under organisation SCPs and Tag Policies.
2. **HCP Terraform Workspace:** `<repo>-<env>` connected to your GitHub repo (`infra/` working directory), with remote state locking, encryption, and speculative PR plans.
3. **Keyless OIDC Deploy Role:** An IAM role inside your AWS account trusting **only** your `<repo>-<env>` HCP Terraform workspace (zero static AWS keys).
4. **SSM Parameter Store Outputs:** Published by the platform under `/erritum/repos/<repo>/<env>/...` so your Terraform reads platform values without touching landing-zone state.
5. **Central Registry Entry:** Tracked in [`registry/repos.yaml`](../registry/repos.yaml) and rendered into [`registry/catalogue.md`](../registry/catalogue.md).

---

## Step-by-Step Onboarding Checklist

### Step 1: Open an Onboarding PR in `landing-zone-aws`
Create a branch in `erritum-poc-ai/landing-zone-aws` and update:

1. **`registry/repos.yaml`** — add your repo entry (copy the structure of an `EXAMPLE` entry, set `status: active`, and fill in `repo`, `owner`, `environments`, `cost_centre`, `data_classification`, `cloud: aws`).
2. **Re-render the catalogue** locally (or let CI check it):
   ```bash
   python3 registry/scripts/render_catalogue.py
   ```
3. **`terraform/org/`** — add your repo + requested environments to the `workload_accounts` input map (platform team assists during PR review).
4. Open a PR for `@erritum-poc-ai/platform` review.

### Step 2: Platform Team Applies Account Vending, OIDC Role & SSM Publication
Once your PR merges:
- `erritum-lz-org` vends your AWS account(s) and publishes SSM parameters under `/erritum/repos/<repo>/<env>/*`:
  - `/erritum/repos/<repo>/<env>/account_id`
  - `/erritum/repos/<repo>/<env>/deploy_role_arn`
  - `/erritum/repos/<repo>/<env>/primary_region`
  - `/erritum/repos/<repo>/<env>/shared_vpc_id` *(Phase 2 — `"none"` in Phase 1)*
- The platform operator configures the HCP OIDC provider + workspace IAM role in each new account and creates your `<repo>-<env>` HCP Terraform workspaces with:
  - `TFC_AWS_PROVIDER_AUTH = "true"`
  - `TFC_AWS_RUN_ROLE_ARN` (or split `TFC_AWS_PLAN_ROLE_ARN` + `TFC_AWS_APPLY_ROLE_ARN` for `prod`)
  - `AWS_REGION = "ap-southeast-2"`
  - Team access scoped to your repo owners (state pull restricted to platform admins + your team).

### Step 3: Add Terraform Scaffold to Your Application Repo
Copy [`examples/app-repo-consumer/`](../examples/app-repo-consumer/) into `infra/` in your application repository and update:

1. **`infra/versions.tf`** — set your HCP Terraform `organization` and `workspaces { name = "<repo>-dev" }` (or workspace tags per environment).
2. **`infra/providers.tf`** — keep `default_tags` populated with all **7 mandatory tags** (see full [IaC & FinOps Tagging Standard](tagging-standard.md)):
   - `org = "erritum-poc-ai"`
   - `repo = "<your-github-repo>"`
   - `owner = "<your-team-or-handle>"`
   - `environment = var.environment` (`dev` | `staging` | `prod` | `sandbox`)
   - `cost-centre = "<your-cost-centre>"`
   - `managed-by = "terraform"`
   - `data-classification = "<public|internal|confidential|restricted>"`
3. **`infra/data.tf`** — read platform values from AWS SSM Parameter Store (never `terraform_remote_state` against landing-zone workspaces!).

### Step 4: Verify Your First PR Workflow
Open a test PR in your application repo:
- GitHub Actions runs `terraform fmt -check`, `terraform validate`, `tflint`, and policy checks.
- HCP Terraform runs a **speculative plan** using OIDC dynamic credentials and posts the result on your PR.
- Policies verify all 7 mandatory tags, Australia-only regions (`ap-southeast-2` / `ap-southeast-4`), no public S3, no `0.0.0.0/0` ingress, and no static IAM keys.
- Peer review -> merge to `main` -> HCP Terraform applies automatically (or with manual apply confirmation on `prod`).

---

## Need Opt-in Region `ap-southeast-4` (Melbourne)?
If your workload deploys resources in `ap-southeast-4`, mention it in your Step 1 onboarding PR so the platform team enables the `ap-southeast-4` opt-in region on your vended AWS account(s) before your first apply.
