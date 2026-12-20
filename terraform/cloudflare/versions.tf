terraform {
  required_version = ">= 1.17.0, < 1.18.0"

  cloud {
    organization = "erritum-poc-ai"

    workspaces {
      name = "erritum-lz-cloudflare"
    }
  }

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}
