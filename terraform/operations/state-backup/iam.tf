resource "aws_kms_key" "backup" {
  description             = "Encrypt independent HCP state backups and backup operational signals"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableAccountIAMPolicies"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.archive_account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "EncryptBackupLogs"
        Effect    = "Allow"
        Principal = { Service = "logs.${var.primary_region}.amazonaws.com" }
        Action    = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${var.primary_region}:${var.archive_account_id}:log-group:${local.log_group}" } }
      },
      {
        Sid       = "DescribeBackupLogKey"
        Effect    = "Allow"
        Principal = { Service = "logs.${var.primary_region}.amazonaws.com" }
        Action    = "kms:DescribeKey"
        Resource  = "*"
      },
      {
        Sid       = "AllowBackupAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceAccount" = var.archive_account_id }, ArnEquals = { "aws:SourceArn" = local.alarm_arns } }
      }
    ]
  })
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role" "backup" {
  name = "${local.name}-runtime"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "backup" {
  name = "state-backup-write-only"
  role = aws_iam_role.backup.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid      = "WriteLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${var.primary_region}:${var.archive_account_id}:log-group:${local.log_group}:log-stream:*"
      },
      {
        Sid      = "ReadDedicatedHCPToken"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = var.hcp_secret_arn
      },
      {
        Sid      = "WriteSnapshotsAndMarkersOnly"
        Effect   = "Allow"
        Action   = "s3:PutObject"
        Resource = ["${aws_s3_bucket.backup.arn}/states/*", "${aws_s3_bucket.backup.arn}/markers/*"]
      },
      {
        Sid      = "EncryptBackupsThroughS3"
        Effect   = "Allow"
        Action   = "kms:GenerateDataKey"
        Resource = aws_kms_key.backup.arn
        Condition = {
          StringEquals = { "kms:ViaService" = "s3.${var.primary_region}.amazonaws.com" }
          StringLike   = { "kms:EncryptionContext:aws:s3:arn" = "${aws_s3_bucket.backup.arn}/*" }
        }
      },
      {
        Sid       = "PublishScheduledCompletion"
        Effect    = "Allow"
        Action    = "cloudwatch:PutMetricData"
        Resource  = "*"
        Condition = { StringEquals = { "cloudwatch:namespace" = "LandingZone/StateBackup", "aws:RequestedRegion" = var.primary_region } }
      },
      {
        Sid      = "WriteFailedInvocation"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.failures.arn
      }
      ], var.hcp_secret_kms_key_arn == null ? [] : [{
        Sid      = "DecryptOnlyHCPSecret"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = var.hcp_secret_kms_key_arn
        Condition = { StringEquals = {
          "kms:ViaService"                  = "secretsmanager.${var.primary_region}.amazonaws.com"
          "kms:EncryptionContext:SecretARN" = var.hcp_secret_arn
        } }
    }])
  })
}

resource "aws_iam_role" "scheduler" {
  name = "${local.name}-scheduler"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = var.archive_account_id }, ArnEquals = { "aws:SourceArn" = aws_scheduler_schedule_group.backup.arn } }
    }]
  })
}

resource "aws_iam_role_policy" "scheduler" {
  name = "invoke-state-backup"
  role = aws_iam_role.scheduler.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = aws_kms_key.backup.arn
        Condition = { StringEquals = {
          "kms:EncryptionContext:aws:scheduler:schedule:arn" = "arn:aws:scheduler:${var.primary_region}:${var.archive_account_id}:schedule/${local.name}/daily"
        } }
      },
      { Effect = "Allow", Action = "lambda:InvokeFunction", Resource = aws_lambda_function.backup.arn },
      { Effect = "Allow", Action = "sqs:SendMessage", Resource = aws_sqs_queue.failures.arn }
    ]
  })
}
