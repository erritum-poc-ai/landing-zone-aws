module "runtime" {
  zone_ids = var.runtime_zone_ids
  source   = "../../modules/private-lambda"
  name     = local.name
  account  = var.archive_account_id
  role     = aws_iam_role.backup.name
  region   = var.primary_region
  cidr     = var.runtime_cidr
}

locals {
  release_bucket = "lz-releases-${var.archive_account_id}-${var.primary_region}"
}

resource "aws_lambda_code_signing_config" "release" {
  allowed_publishers {
    signing_profile_version_arns = [var.trusted_profile_version_arn]
  }
  policies {
    untrusted_artifact_on_deployment = "Enforce"
  }
}
