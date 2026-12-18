# `terraform/bootstrap/` — ONE-TIME LOCAL BOOTSTRAP

> **STOP AND READ [`docs/runbooks/bootstrap.md`](../../docs/runbooks/bootstrap.md) BEFORE RUNNING ANY COMMAND HERE.**
>
> This layer solves the chicken-and-egg problem of creating the initial HCP Terraform OIDC Identity Provider, platform layer IAM roles, and HCP Terraform workspaces.
>
> **Mandatory rules:**
> 1. Run with `backend "local"` **EXACTLY ONCE** on an encrypted workstation.
> 2. **NEVER** commit `terraform.tfstate*` or `*.tfvars` files to Git.
> 3. Immediately migrate state into the `erritum-lz-bootstrap` HCP Terraform workspace (`terraform init -migrate-state`), verify remote state exists, and **destroy all local `.tfstate*` copies**.
> 4. Validate all IAM policy documents with `aws accessanalyzer validate-policy` before applying in a live AWS account.
> 5. After migration, operate this layer exclusively via PRs in HCP Terraform like every other layer.
