# Regional vaults must be preflighted by the bucket owner before rollout.
variable "config_replica_key_arn" {
  description = "Melbourne key ARN from the verified destination vault."
  type        = string
}

locals {
  config_writer_name = "erritum-lz-config-replication"
  config_destination = "arn:aws:s3:::lz-dr-config-${local.audit_account}-ap-southeast-4"
}

module "config_writer" {
  source             = "../modules/replica-writer"
  providers          = { aws = aws.audit }
  name               = local.config_writer_name
  account            = local.audit_account
  source_bucket      = aws_s3_bucket.audit_config.arn
  source_key         = aws_kms_key.audit_config.arn
  destination_bucket = local.config_destination
  destination_key    = var.config_replica_key_arn
}

resource "aws_s3_bucket_replication_configuration" "audit_config" {
  provider   = aws.audit
  bucket     = aws_s3_bucket.audit_config.id
  role       = module.config_writer.arn
  depends_on = [aws_s3_bucket_versioning.audit_config, aws_s3_bucket_server_side_encryption_configuration.audit_config]
  lifecycle {
    precondition {
      condition     = var.primary_region == "ap-southeast-2" && can(regex("^arn:aws:kms:ap-southeast-4:${local.audit_account}:key/([0-9a-f-]{36}|mrk-[0-9a-f]{32})$", var.config_replica_key_arn))
      error_message = "Require Sydney source and a Melbourne destination key owned by the same account."
    }
  }
  rule {
    id       = "config-to-melbourne"
    priority = 1
    status   = "Enabled"
    filter {}
    delete_marker_replication { status = "Disabled" }
    source_selection_criteria {
      sse_kms_encrypted_objects { status = "Enabled" }
    }
    destination {
      bucket        = local.config_destination
      storage_class = "STANDARD"
      encryption_configuration { replica_kms_key_id = var.config_replica_key_arn }
    }
  }
}
