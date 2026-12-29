variable "runtime_cidr" {
  description = "Owner-approved RFC1918 /24 for this isolated runtime."
  type        = string
}

variable "runtime_zone_ids" {
  type        = tuple([string, string])
  description = "Ordered pair of approved Sydney AZ IDs."
}

module "runtime" {
  zone_ids = var.runtime_zone_ids
  source   = "../../modules/private-lambda"
  name     = local.name
  account  = var.archive_account_id
  role     = aws_iam_role.backup.name
  region   = var.primary_region
  cidr     = var.runtime_cidr
}

# Trust is pinned independently of the application release manifest.
variable "trusted_profile_version_arn" {
  type        = string
  description = "Approved AWS Signer Lambda profile version from the release administrator."
  validation {
    condition     = can(regex("^arn:aws:signer:ap-southeast-2:${var.archive_account_id}:/signing-profiles/erritum_state_backup/[a-zA-Z0-9]+$", var.trusted_profile_version_arn))
    error_message = "Pin the approved local signing profile version for this function."
  }
}

locals {
  release_bucket = "lz-releases-${var.archive_account_id}-${var.primary_region}"
}

variable "release" {
  type        = object({ key = string, version = string, sha256 = string })
  description = "Immutable signed object and base64 SHA-256 of its signed bytes."
  validation {
    condition     = can(regex("^signed/state_backup/[a-zA-Z0-9_.-]+$", var.release.key)) && length(trimspace(var.release.version)) > 0 && var.release.version != "null" && can(regex("^[a-zA-Z0-9+/]{43}=$", var.release.sha256))
    error_message = "A versioned signed release with a valid digest is required."
  }
}

resource "aws_lambda_code_signing_config" "release" {
  allowed_publishers {
    signing_profile_version_arns = [var.trusted_profile_version_arn]
  }
  policies {
    untrusted_artifact_on_deployment = "Enforce"
  }
}
