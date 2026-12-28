
# Separate, pre-provisioned destination in the same account and Region.
data "aws_s3_bucket" "backup_logs" {

  bucket = "lz-access-${var.archive_account_id}-${var.primary_region}"
}

resource "aws_s3_bucket_logging" "backup" {

  bucket        = aws_s3_bucket.backup.id
  target_bucket = data.aws_s3_bucket.backup_logs.bucket
  target_prefix = "backup/"
}
