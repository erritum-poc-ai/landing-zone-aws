# ==============================================================================
# Organisation CloudTrail -> Immutable Log-Archive S3 Bucket (Object Lock + KMS)
# ==============================================================================
# Validate KMS and S3 resource policies with `aws accessanalyzer validate-policy
# --policy-type RESOURCE_POLICY` before live apply.

data "aws_iam_policy_document" "cloudtrail_kms" {
  # checkov:skip=CKV_AWS_356:AWS KMS key policies are resource-based policies attached directly to the key and require Resource "*" per AWS KMS specification.
  # checkov:skip=CKV_AWS_111:KMS key policy grants admin to log-archive root and scopes CloudTrail encryption with aws:SourceAccount and aws:SourceArn.
  # checkov:skip=CKV_AWS_109:KMS key policy requires log-archive root administration to prevent an unmanageable CMK.
  statement {
    sid    = "AllowLogArchiveAccountAdmin"
    effect = "Allow"
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.log_archive_account}:root"]
    }
    actions   = ["kms:*"]
    resources = ["*"]
  }

  statement {
    sid    = "AllowCloudTrailEncryptLogs"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions = [
      "kms:GenerateDataKey*",
      "kms:DescribeKey"
    ]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.management_account_id]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.org_trail_arn]
    }
  }

  statement {
    sid    = "AllowAuditAccountDecryptLogs"
    effect = "Allow"
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.audit_account}:root"]
    }
    actions = [
      "kms:Decrypt",
      "kms:DescribeKey"
    ]
    resources = ["*"]
  }
}

resource "aws_kms_key" "cloudtrail" {
  provider = aws.log_archive

  description             = "KMS CMK encrypting Organisation CloudTrail logs in erritum-log-archive."
  deletion_window_in_days = 30
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.cloudtrail_kms.json
}

resource "aws_kms_alias" "cloudtrail" {
  provider = aws.log_archive

  name          = "alias/${var.naming_prefix}-org-cloudtrail"
  target_key_id = aws_kms_key.cloudtrail.key_id
}

resource "aws_s3_bucket" "log_archive" {
  # checkov:skip=CKV_AWS_18:Server access logging on the dedicated log-archive bucket is deferred to Phase 2 for POC frugality (management events captured by CloudTrail).
  # checkov:skip=CKV_AWS_144:Cross-region replication is intentionally disabled for POC frugality and single-region Australia residency baseline.
  # checkov:skip=CKV2_AWS_62:S3 event notifications are deferred to Phase 2 alerting; tamper resistance is enforced by 365-day S3 Object Lock.
  provider = aws.log_archive

  bucket              = var.log_archive_bucket_name
  object_lock_enabled = true
}

resource "aws_s3_bucket_public_access_block" "log_archive" {
  provider = aws.log_archive

  bucket                  = aws_s3_bucket.log_archive.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "log_archive" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.log_archive.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_object_lock_configuration" "log_archive" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.log_archive.id

  rule {
    default_retention {
      mode = var.object_lock_mode
      days = var.log_retention_days
    }
  }

  depends_on = [aws_s3_bucket_versioning.log_archive]
}

resource "aws_s3_bucket_server_side_encryption_configuration" "log_archive" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.log_archive.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.cloudtrail.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "log_archive" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.log_archive.id

  rule {
    id     = "archive-and-expire"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }

    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = var.log_retention_days
    }

    noncurrent_version_expiration {
      noncurrent_days = var.log_retention_days
    }
  }
}

data "aws_iam_policy_document" "log_archive_bucket" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [
      aws_s3_bucket.log_archive.arn,
      "${aws_s3_bucket.log_archive.arn}/*"
    ]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid    = "AWSCloudTrailAclCheck"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.log_archive.arn]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.management_account_id]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.org_trail_arn]
    }
  }

  statement {
    sid    = "AWSCloudTrailWriteOrgLogs"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions = ["s3:PutObject"]
    resources = [
      "${aws_s3_bucket.log_archive.arn}/AWSLogs/${local.management_account_id}/*",
      "${aws_s3_bucket.log_archive.arn}/AWSLogs/${local.org_id}/*"
    ]

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.management_account_id]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.org_trail_arn]
    }
  }
}

resource "aws_s3_bucket_policy" "log_archive" {
  provider = aws.log_archive

  bucket = aws_s3_bucket.log_archive.id
  policy = data.aws_iam_policy_document.log_archive_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.log_archive]
}

resource "aws_cloudtrail" "org" {
  # checkov:skip=CKV_AWS_252:CloudTrail SNS delivery notifications are deferred to Phase 2 for POC frugality.
  # checkov:skip=CKV2_AWS_10:CloudTrail-to-CloudWatch Logs delivery incurs metered ingestion charges and is deferred to Phase 2; logs are archived immutably in S3 with Object Lock.
  name                          = local.org_trail_name
  s3_bucket_name                = aws_s3_bucket.log_archive.id
  is_organization_trail         = true
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  kms_key_id                    = aws_kms_key.cloudtrail.arn

  depends_on = [aws_s3_bucket_policy.log_archive]
}
