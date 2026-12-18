# ==============================================================================
# Security Layer Shared Data & Account-Level S3 Public Access Blocks
# ==============================================================================

data "terraform_remote_state" "org" {
  backend = "remote"

  config = {
    organization = var.hcp_organization
    workspaces = {
      name = var.org_workspace_name
    }
  }
}

locals {
  org_id                = data.terraform_remote_state.org.outputs.organization_id
  management_account_id = data.terraform_remote_state.org.outputs.management_account_id
  log_archive_account   = data.terraform_remote_state.org.outputs.core_account_ids.log_archive
  audit_account         = data.terraform_remote_state.org.outputs.core_account_ids.audit
  org_trail_name        = "${var.naming_prefix}-org-trail"
  org_trail_arn         = "arn:aws:cloudtrail:${var.primary_region}:${local.management_account_id}:trail/${local.org_trail_name}"
}

resource "aws_s3_account_public_access_block" "management" {
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_account_public_access_block" "log_archive" {
  provider = aws.log_archive

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_account_public_access_block" "audit" {
  provider = aws.audit

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
