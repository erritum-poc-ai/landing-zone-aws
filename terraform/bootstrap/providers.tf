provider "aws" {
  region = local.selected_region

  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = "landing-zone-aws"
      owner               = var.owner
      environment         = "prod"
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = "internal"
    }
  }
}

# TFE_TOKEN must be exported directly in the operator's shell (never committed to Git).
provider "tfe" {
  hostname = var.hcp_hostname
}
