provider "aws" {
  region = var.primary_region
  default_tags {
    tags = {
      repo                = "landing-zone-aws"
      environment         = "prod"
      managed-by          = "terraform"
      data-classification = "confidential"
      workload            = "erritum-lz-state-backup"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  name         = "erritum-lz-state-backup"
  log_group    = "/aws/lambda/${local.name}"
  bucket_name  = "${local.name}-${var.archive_account_id}"
  topic_arn    = "arn:aws:sns:${var.primary_region}:${var.archive_account_id}:${local.name}"
  schedule_arn = "arn:aws:scheduler:${var.primary_region}:${var.archive_account_id}:schedule/${local.name}/daily"
  alarm_arns   = [for name in ["${local.name}-error", "${local.name}-missing"] : "arn:aws:cloudwatch:${var.primary_region}:${var.archive_account_id}:alarm:${name}"]
  required_workspaces = [
    "erritum-lz-bootstrap", "erritum-lz-org", "erritum-lz-identity", "erritum-lz-security",
    "erritum-lz-posture", "erritum-lz-posture-management-reader", "erritum-lz-posture-archive-reader",
    "erritum-lz-state-backup"
  ]
}

resource "archive_file" "backup" {
  type             = "zip"
  output_file_mode = "0644"
  output_path      = "${path.root}/.terraform/state-backup.zip"
  source {
    content  = file("${path.root}/../../../scripts/state_backup.py")
    filename = "scripts/state_backup.py"
  }
}

resource "aws_s3_bucket" "backup" {
  # checkov:skip=CKV_AWS_144:Cross-region replication is unavailable for this single-region project.
  bucket = local.bucket_name
  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.archive_account_id
      error_message = "The provider must be authenticated to the expected log-archive account."
    }
  }
}

resource "aws_s3_bucket_public_access_block" "backup" {
  bucket                  = aws_s3_bucket.backup.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "backup" {
  bucket = aws_s3_bucket.backup.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.backup.arn
    }
    bucket_key_enabled = false
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    id     = "expire-snapshots-and-markers"
    status = "Enabled"
    filter {}
    expiration {
      days = 90
    }
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
  depends_on = [aws_s3_bucket_versioning.backup]
}

resource "aws_s3_bucket_policy" "backup" {
  bucket = aws_s3_bucket.backup.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.backup.arn, "${aws_s3_bucket.backup.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }, {
      Sid       = "DenySnapshotReadsOutsideRecoveryRole"
      Effect    = "Deny"
      Principal = "*"
      Action    = ["s3:GetObject", "s3:GetObjectVersion"]
      Resource  = "${aws_s3_bucket.backup.arn}/states/*"
      Condition = { ArnNotEquals = { "aws:PrincipalArn" = aws_iam_role.recovery.arn } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.backup]
}

resource "aws_cloudwatch_log_group" "backup" {
  name              = local.log_group
  retention_in_days = 365
  kms_key_id        = aws_kms_key.backup.arn
}

resource "aws_lambda_function" "backup" {
  tracing_config {
    mode = "Active"
  }

  # checkov:skip=CKV_AWS_117:Outbound HTTPS to HCP requires internet access; no private-network dependency or NAT gateway is used.
  # checkov:skip=CKV_AWS_272:The reviewed repository source is packaged by Terraform; a signing pipeline is not available in this POC.
  # Serialize snapshots without paying for provisioned concurrency.
  reserved_concurrent_executions = 1
  function_name                  = local.name
  description                    = "Read HCP state and write encrypted snapshots; never modify HCP state"
  filename                       = archive_file.backup.output_path
  source_code_hash               = archive_file.backup.output_base64sha256
  role                           = aws_iam_role.backup.arn
  runtime                        = "python3.13"
  handler                        = "scripts.state_backup.handler"
  timeout                        = 540
  memory_size                    = 256
  kms_key_arn                    = aws_kms_key.backup.arn

  dead_letter_config {
    target_arn = aws_sqs_queue.failures.arn
  }
  environment {
    variables = {
      HCP_WORKSPACES     = jsonencode(var.hcp_workspaces)
      HCP_SECRET_ARN     = var.hcp_secret_arn
      BACKUP_BUCKET      = local.bucket_name
      BACKUP_KMS_KEY_ARN = aws_kms_key.backup.arn
      SCHEDULE_ARN       = local.schedule_arn
    }
  }
  lifecycle {
    precondition {
      condition = (
        data.aws_caller_identity.current.account_id == var.archive_account_id &&
        startswith(var.hcp_secret_arn, "arn:aws:secretsmanager:${var.primary_region}:${var.archive_account_id}:secret:")
      )
      error_message = "The exporter and secret must be in the selected Region and expected log-archive account."
    }
  }
  depends_on = [aws_iam_role_policy.backup, aws_cloudwatch_log_group.backup, aws_s3_bucket_policy.backup,
  aws_s3_bucket_versioning.backup, aws_s3_bucket_server_side_encryption_configuration.backup]
}

resource "aws_lambda_function_event_invoke_config" "backup" {
  function_name                = aws_lambda_function.backup.function_name
  maximum_retry_attempts       = 0
  maximum_event_age_in_seconds = 900
}

resource "aws_iam_role_policy" "trace_delivery" {
  name = "WriteFunctionTraces"
  role = aws_iam_role.backup.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
      Resource = "*"
    }]
  })
}

resource "aws_s3_bucket_notification" "backup" {
  bucket      = aws_s3_bucket.backup.id
  eventbridge = true
}
