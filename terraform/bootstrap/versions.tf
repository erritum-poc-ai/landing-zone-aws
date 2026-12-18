# ==============================================================================
# WARNING: ONE-TIME LOCAL BOOTSTRAP LAYER
# ==============================================================================
# 1. Confirm `erritum-poc-ai` below matches your HCP Terraform org before migrating.
# 2. Immediately follow docs/runbooks/bootstrap.md:
#      - Remove `backend "local" {}`
#      - Uncomment `cloud {}`
#      - Run `terraform init -migrate-state`
#      - Destroy local terraform.tfstate* files and commit the updated versions.tf
# ==============================================================================

terraform {
  required_version = ">= 1.17.0, < 1.18.0"

  # ONE-TIME LOCAL BACKEND — migrate to HCP Terraform immediately after first apply.
  backend "local" {}

  # Post-bootstrap remote state configuration (uncomment for `terraform init -migrate-state`):
  # cloud {
  #   organization = "erritum-poc-ai"
  #   workspaces {
  #     name = "erritum-lz-bootstrap"
  #   }
  # }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.70.0, < 7.0.0"
    }
    tfe = {
      source  = "hashicorp/tfe"
      version = ">= 0.84.0, < 0.85.0"
    }
  }
}
