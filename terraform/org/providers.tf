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
