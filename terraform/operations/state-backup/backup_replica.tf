# Regional vaults must be preflighted by the bucket owner before rollout.
variable "backup_replica_key_arn" {
  description = "Melbourne key ARN from the verified destination vault."
  type        = string
}

locals {
  backup_writer_name = "erritum-lz-backup-replication"
  backup_destination = "arn:aws:s3:::lz-dr-backup-${var.archive_account_id}-ap-southeast-4"
}

module "backup_writer" {
  source             = "../../modules/replica-writer"
  providers          = { aws = aws }
  name               = local.backup_writer_name
  account            = var.archive_account_id
  source_bucket      = aws_s3_bucket.backup.arn
  source_key         = aws_kms_key.backup.arn
  destination_bucket = local.backup_destination
  destination_key    = var.backup_replica_key_arn
}

resource "aws_s3_bucket_replication_configuration" "backup" {
  provider   = aws
  bucket     = aws_s3_bucket.backup.id
  role       = module.backup_writer.arn
  depends_on = [aws_s3_bucket_versioning.backup, aws_s3_bucket_server_side_encryption_configuration.backup]
  lifecycle {
    precondition {
      condition     = var.primary_region == "ap-southeast-2" && can(regex("^arn:aws:kms:ap-southeast-4:${var.archive_account_id}:key/([0-9a-f-]{36}|mrk-[0-9a-f]{32})$", var.backup_replica_key_arn))
      error_message = "Require Sydney source and a Melbourne destination key owned by the same account."
    }
  }
  rule {
    id       = "backup-to-melbourne"
    priority = 1
    status   = "Enabled"
    filter {}
    delete_marker_replication { status = "Disabled" }
    source_selection_criteria {
      sse_kms_encrypted_objects { status = "Enabled" }
    }
    destination {
      bucket        = local.backup_destination
      storage_class = "STANDARD"
      encryption_configuration { replica_kms_key_id = var.backup_replica_key_arn }
    }
  }
}
