terraform {
  required_version = ">= 1.17.0, < 1.18.0"

  cloud {
    organization = "erritum-poc-ai"
    workspaces {
      tags = ["lz-posture-reader"]
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.70.0, < 7.0.0"
    }
  }
}

provider "aws" {
  region              = var.primary_region
  allowed_account_ids = [var.reader_account_id]

  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = "landing-zone-aws"
      owner               = "@erritum-poc-ai/platform"
      environment         = "prod"
      cost-centre         = "platform-poc"
      managed-by          = "terraform"
      data-classification = "internal"
    }
  }
}
