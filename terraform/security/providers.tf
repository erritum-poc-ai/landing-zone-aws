# Default provider targets the AWS Management Account via HCP OIDC dynamic credentials.
provider "aws" {
  region = var.primary_region

  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = "landing-zone-aws"
      owner               = var.owner
      environment         = "prod"
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = "confidential"
    }
  }
}

# Cross-account alias into erritum-log-archive (see ADR 0004 for multi-config OIDC alternative).
provider "aws" {
  alias  = "log_archive"
  region = var.primary_region

  assume_role {
    role_arn     = var.log_archive_execution_role_arn
    session_name = "erritum-lz-security-log-archive"
  }

  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = "landing-zone-aws"
      owner               = var.owner
      environment         = "prod"
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = "confidential"
    }
  }
}

# Cross-account alias into erritum-audit (delegated security administrator).
provider "aws" {
  alias  = "audit"
  region = var.primary_region

  assume_role {
    role_arn     = var.audit_execution_role_arn
    session_name = "erritum-lz-security-audit"
  }

  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = "landing-zone-aws"
      owner               = var.owner
      environment         = "prod"
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = "confidential"
    }
  }
}
