
# Separate, pre-provisioned destination in the same account and Region.
data "aws_s3_bucket" "audit_config_logs" {
  provider = aws.audit
  bucket   = "lz-access-${local.audit_account}-${var.primary_region}"
}

resource "aws_s3_bucket_logging" "audit_config" {
  provider      = aws.audit
  bucket        = aws_s3_bucket.audit_config.id
  target_bucket = data.aws_s3_bucket.audit_config_logs.bucket
  target_prefix = "audit_config/"
}

# Separate, pre-provisioned destination in the same account and Region.
data "aws_s3_bucket" "log_archive_logs" {
  provider = aws.log_archive
  bucket   = "lz-access-${local.log_archive_account}-${var.primary_region}"
}

resource "aws_s3_bucket_logging" "log_archive" {
  provider      = aws.log_archive
  bucket        = aws_s3_bucket.log_archive.id
  target_bucket = data.aws_s3_bucket.log_archive_logs.bucket
  target_prefix = "log_archive/"
}
