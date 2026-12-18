# Runbook: One-Time Bootstrap & Local-to-HCP State Migration

> **WARNING — ONE-TIME OPERATION:** `terraform/bootstrap/` is the **only** layer that starts with a local backend. Its sole purpose is solving the bootstrap chicken-and-egg problem so HCP Terraform can manage every layer (including `bootstrap` itself) remotely via OIDC. Never leave local `.tfstate` files on disk or commit them to Git.

---

## Prerequisites (Must All Be Green Before Starting)

1. All Gate 0 blocking & live placeholders in [`docs/inputs-and-prerequisites.md`](../inputs-and-prerequisites.md) are supplied via HCP Terraform Workspace Variables or git-ignored `*.tfvars` (because this repo is public, real AWS Account IDs and personal emails are kept out of committed Git files).
   - **Post-activation note:** Because this Organization was created via **Activate advanced AWS features**:
     1. Before the first apply of `terraform/org/`, import the existing AWS Organization (`terraform import aws_organizations_organization.this <org-id>`) instead of calling `CreateOrganization`.
     2. Review AWS's pre-attached `AdvancedModeRegionRestrictionSecurityControlPolicy` in AWS Organizations if you later need `ap-southeast-4` (Melbourne) alongside `ap-southeast-2`.
     3. Before the first apply of `terraform/identity/`, verify which region your AWS-created IAM Identity Center instance / `Identity Delegated Admin` account uses (`aws sso-admin list-instances` in `us-east-1` and `ap-southeast-2`).
2. AWS Management Account exists with root MFA enabled, billing/tax configured, and alternate contacts set.
3. Operator workstation has Terraform `1.17.x`, AWS CLI v2, and an **encrypted local disk** (BitLocker / FileVault).
4. Authenticate locally using short-lived credentials (IAM Identity Center `aws sso login` or temporary STS session — **never root access keys** and never long-lived IAM user keys).
5. **Mandatory IAM policy validation (AWS best practice):** Validate all generated IAM policy JSON documents with IAM Access Analyzer before applying:
   ```bash
   # Export rendered policy documents from plan or inspect JSON, then run:
   aws accessanalyzer validate-policy \
     --policy-type IDENTITY_POLICY \
     --policy-document file://policy.json \
     --region ap-southeast-2
   ```
   Resolve any `ERROR` or `SECURITY_WARNING` findings before proceeding.
6. Create an HCP Terraform user/team API token in the HCP Terraform Console (`app.terraform.io` -> User Settings -> Tokens) and export it **only in your terminal session** (never in a file):
   ```bash
   export TFE_TOKEN="<enter-directly-in-shell-never-commit>"
   ```

---

## Step 1: Secure the Local Working Directory

Ensure you are on an encrypted drive and verify `.gitignore` blocks all state files:

```bash
cd terraform/bootstrap
git check-ignore -v terraform.tfstate
# Expected: .gitignore:3:*.tfstate   terraform.tfstate
```

---

## Step 2: Run the One-Time Local Bootstrap Apply

1. Create a temporary, **git-ignored** `bootstrap.auto.tfvars` file (matches `*.tfvars` in `.gitignore`) containing your real values:
   ```hcl
   hcp_organization          = "<your-hcp-org>"
   aws_management_account_id = "<your-12-digit-mgmt-account-id>"
   cost_centre               = "<your-platform-cost-centre>"
   ```
2. Initialise, validate, plan, and carefully review every resource to be created (HCP OIDC provider in the management account, scoped platform layer deploy roles, HCP project, and platform workspaces):
   ```bash
   terraform init
   terraform validate
   terraform plan -out=bootstrap.tfplan
   ```
3. Apply:
   ```bash
   terraform apply bootstrap.tfplan
   rm -f bootstrap.tfplan
   ```
4. Immediately tighten permissions on the local state file while migrating:
   - macOS/Linux: `chmod 600 terraform.tfstate`
   - Windows PowerShell: restrict ACL to current user only (`icacls terraform.tfstate /inheritance:r /grant:r "$($env:USERNAME):(R,W)"`).

---

## Step 3: Migrate Local State into `erritum-lz-bootstrap` (IMMEDIATELY)

1. In HCP Terraform Console, verify the `erritum-lz-bootstrap` workspace exists (created by bootstrap or created manually if `manage_hcp_workspaces = false`) and has **Execution Mode** temporarily set to `Local` (or `Remote` once OIDC env vars are populated on `erritum-lz-bootstrap`).
2. Authenticate Terraform CLI to HCP Terraform:
   ```bash
   terraform login
   ```
3. Edit [`terraform/bootstrap/versions.tf`](../../terraform/bootstrap/versions.tf):
   - Remove `backend "local" {}`
   - Uncomment the `cloud {}` block and set `organization = "<your-hcp-org>"` and `workspaces { name = "erritum-lz-bootstrap" }`.
4. Run state migration:
   ```bash
   terraform init -migrate-state
   ```
   Confirm `yes` when Terraform asks to copy the existing local state into HCP Terraform.

---

## Step 4: Verify Remote State & Destroy All Local State Copies

1. Confirm Terraform is reading state from HCP Terraform:
   ```bash
   terraform state list
   ```
   Verify in the HCP Terraform UI (`erritum-lz-bootstrap` -> States) that State Version #1 is present and encrypted.
2. **Destroy all local state and temporary var files:**
   ```bash
   rm -f terraform.tfstate terraform.tfstate.backup bootstrap.auto.tfvars
   ```
3. Verify zero state files remain anywhere in the repo:
   ```bash
   find . -name "*.tfstate*"
   git status
   ```
   Expected: **no `.tfstate` files found** and only the updated `versions.tf` (`cloud {}` block) modified.
4. Configure OIDC environment variables on `erritum-lz-bootstrap` (`TFC_AWS_PROVIDER_AUTH=true`, `TFC_AWS_RUN_ROLE_ARN=<bootstrap-role-arn>`, `AWS_REGION=ap-southeast-2`), switch Execution Mode to **Remote**, and connect the workspace to `erritum-poc-ai/landing-zone-aws` (working directory `terraform/bootstrap`).
5. Commit the `versions.tf` update via PR so all future changes to `bootstrap` run remotely in HCP Terraform.

---

## Step 5: Proceed to Platform Layers (In Order)

Verify each workspace's VCS connection and OIDC variables, then apply via PR in order:
1. `erritum-lz-org` (`terraform/org/`)
2. `erritum-lz-identity` (`terraform/identity/`)
3. `erritum-lz-security` (`terraform/security/`)
