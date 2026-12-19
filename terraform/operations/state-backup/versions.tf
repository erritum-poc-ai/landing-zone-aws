terraform {
  required_version = ">= 1.17.0, < 1.18.0"

  cloud {
    organization = "erritum-poc-ai"
    workspaces {
      name = "erritum-lz-state-backup"
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.70.0, < 7.0.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = ">= 2.7.0, < 3.0.0"
    }
  }
}
