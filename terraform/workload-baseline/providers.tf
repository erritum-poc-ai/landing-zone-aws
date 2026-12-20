# Target the verified member account by assuming its cross-account baseline role
# from the management-account HCP OIDC role. `allowed_account_ids` fails closed
# before any resource read or write if the authenticated account does not match
# the privately supplied `expected_account_id`.
provider "aws" {
  region              = local.selected_region
  allowed_account_ids = [var.expected_account_id]

  assume_role {
    role_arn     = "arn:aws:iam::${var.expected_account_id}:role/${var.assume_role_name}"
    session_name = "erritum-lz-baseline-${var.repo}-${var.environment}"
  }

  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = var.repo
      owner               = var.owner
      environment         = var.environment
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = var.data_classification
    }
  }
}
