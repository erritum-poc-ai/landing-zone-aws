# Regional vaults must be preflighted by the bucket owner before rollout.
variable "trail_replica_key_arn" {
  description = "Melbourne key ARN from the verified destination vault."
  type        = string
}

locals {
  trail_writer_name = "erritum-lz-trail-replication"
  trail_destination = "arn:aws:s3:::lz-dr-trail-${local.log_archive_account}-ap-southeast-4"
}

module "trail_writer" {
  source             = "../modules/replica-writer"
  providers          = { aws = aws.log_archive }
  name               = local.trail_writer_name
  account            = local.log_archive_account
  source_bucket      = aws_s3_bucket.log_archive.arn
  source_key         = aws_kms_key.cloudtrail.arn
  destination_bucket = local.trail_destination
  destination_key    = var.trail_replica_key_arn
}

resource "aws_s3_bucket_replication_configuration" "log_archive" {
  provider   = aws.log_archive
  bucket     = aws_s3_bucket.log_archive.id
  role       = module.trail_writer.arn
  depends_on = [aws_s3_bucket_versioning.log_archive, aws_s3_bucket_server_side_encryption_configuration.log_archive]
  lifecycle {
    precondition {
      condition     = var.primary_region == "ap-southeast-2" && can(regex("^arn:aws:kms:ap-southeast-4:${local.log_archive_account}:key/([0-9a-f-]{36}|mrk-[0-9a-f]{32})$", var.trail_replica_key_arn))
      error_message = "Require Sydney source and a Melbourne destination key owned by the same account."
    }
  }
  rule {
    id       = "trail-to-melbourne"
    priority = 1
    status   = "Enabled"
    filter {}
    delete_marker_replication { status = "Disabled" }
    source_selection_criteria {
      sse_kms_encrypted_objects { status = "Enabled" }
    }
    destination {
      bucket        = local.trail_destination
      storage_class = "STANDARD"
      encryption_configuration { replica_kms_key_id = var.trail_replica_key_arn }
    }
  }
}
