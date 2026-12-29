# Continuous audit-account coverage for every supported type in Sydney.
resource "aws_iam_service_linked_role" "audit_config" {
  provider         = aws.audit
  aws_service_name = "config.amazonaws.com"
  description      = "AWS-managed role for the audit account Config recorder."
}

resource "aws_s3_bucket" "audit_config" {
  provider = aws.audit
  bucket   = "${var.naming_prefix}-audit-config-${local.audit_account}"
}

resource "aws_s3_bucket_public_access_block" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_kms_key" "audit_config" {
  provider                = aws.audit
  description             = "Audit account AWS Config delivery"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.audit_account}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = ["kms:GenerateDataKey", "kms:Decrypt"]
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceAccount" = local.audit_account }
          ArnLike      = { "aws:SourceArn" = "arn:aws:config:${var.primary_region}:${local.audit_account}:*" }
        }
      }
    ]
  })
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.audit_config.arn
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  rule {
    id     = "expire-config-history"
    status = "Enabled"
    filter {}
    expiration {
      days = var.log_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = var.log_retention_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.audit_config]
}

data "aws_iam_policy_document" "audit_config_bucket" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [aws_s3_bucket.audit_config.arn, "${aws_s3_bucket.audit_config.arn}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid     = "ConfigBucketChecks"
    effect  = "Allow"
    actions = ["s3:GetBucketAcl", "s3:ListBucket"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    resources = [aws_s3_bucket.audit_config.arn]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.audit_account]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:config:${var.primary_region}:${local.audit_account}:*"]
    }
  }

  statement {
    sid     = "ConfigDelivery"
    effect  = "Allow"
    actions = ["s3:PutObject"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    resources = ["${aws_s3_bucket.audit_config.arn}/AWSLogs/${local.audit_account}/Config/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.audit_account]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:config:${var.primary_region}:${local.audit_account}:*"]
    }
  }
}

resource "aws_s3_bucket_policy" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id
  policy   = data.aws_iam_policy_document.audit_config_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.audit_config]
}

resource "aws_config_configuration_recorder" "audit" {
  provider = aws.audit
  name     = "${var.naming_prefix}-audit-cspm"
  role_arn = aws_iam_service_linked_role.audit_config.arn

  recording_group {
    all_supported                 = true
    include_global_resource_types = true
    recording_strategy {
      use_only = "ALL_SUPPORTED_RESOURCE_TYPES"
    }
  }

  lifecycle {
    precondition {
      condition     = var.control_rollout_approved == true
      error_message = "This is a proposal. An approved change record and verified prerequisites are required before rollout."
    }
  }

  recording_mode {
    recording_frequency = "CONTINUOUS"
  }
}

resource "aws_config_delivery_channel" "audit" {
  provider       = aws.audit
  name           = "${var.naming_prefix}-audit-cspm"
  s3_bucket_name = aws_s3_bucket.audit_config.bucket
  s3_kms_key_arn = aws_kms_key.audit_config.arn

  depends_on = [aws_config_configuration_recorder.audit, aws_s3_bucket_policy.audit_config,
  aws_s3_bucket_server_side_encryption_configuration.audit_config]
}

resource "aws_config_configuration_recorder_status" "audit" {
  provider   = aws.audit
  name       = aws_config_configuration_recorder.audit.name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.audit]
}

resource "aws_s3_bucket_notification" "audit_config" {
  provider    = aws.audit
  bucket      = aws_s3_bucket.audit_config.id
  eventbridge = true
}
