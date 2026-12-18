# Copy into <your-app-repo>/infra/providers.tf
#
# Authentication is supplied dynamically by HCP Terraform OIDC workload identity:
#   - TFC_AWS_PROVIDER_AUTH = "true"
#   - TFC_AWS_RUN_ROLE_ARN  = "arn:aws:iam::<account-id>:role/erritum-hcp-example-payments-api-dev"
#     (or TFC_AWS_PLAN_ROLE_ARN + TFC_AWS_APPLY_ROLE_ARN for prod)
#   - AWS_REGION            = "ap-southeast-2"
#
# Do NOT configure static access_key/secret_key or profile attributes here.

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = var.repo_name
      owner               = var.owner
      environment         = var.environment
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = var.data_classification
    }
  }
}
