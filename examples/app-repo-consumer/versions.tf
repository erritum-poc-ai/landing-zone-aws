# Copy into <your-app-repo>/infra/versions.tf
# Update the workspace name/tags for your app repo.

terraform {
  required_version = ">= 1.17.0, < 1.18.0"

  cloud {
    organization = "erritum-poc-ai"

    # Use workspace tags (recommended for multi-env repos) OR a single workspace name.
    # Each environment (<repo>-dev, <repo>-staging, <repo>-prod) has its own state
    # and its own OIDC deploy role scoped strictly to that environment's AWS account.
    workspaces {
      name = "example-payments-api-dev"
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.70.0, < 7.0.0"
    }
  }
}
