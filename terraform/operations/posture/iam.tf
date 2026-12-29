resource "aws_iam_role" "checker" {
  name = "${local.name}-runtime"
  # Lambda's execution-role trust uses the Lambda service principal; scope who can pass the role separately.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "checker" {
  name = "posture-runtime"
  role = aws_iam_role.checker.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid      = "WriteCheckerLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${local.region}:${local.account}:log-group:${local.log_group}:log-stream:*"
      },
      {
        Sid      = "AssumeOnlyPostureReaderRoles"
        Effect   = "Allow"
        Action   = "sts:AssumeRole"
        Resource = concat(values(var.reader_roles), var.backup_marker_role == null ? [] : [var.backup_marker_role])
      },
      {
        Sid       = "ReadAuditConfiguration"
        Effect    = "Allow"
        Action    = ["guardduty:ListDetectors", "securityhub:GetEnabledStandards"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:RequestedRegion" = local.region } }
      },
      {
        Sid      = "ReadAuditDetector"
        Effect   = "Allow"
        Action   = "guardduty:GetDetector"
        Resource = "arn:aws:guardduty:${local.region}:${local.account}:detector/*"
      },
      {
        Sid      = "RecordFailedInvocation"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.dead_letters.arn
      },
      {
        Sid      = "PublishPrivateAlerts"
        Effect   = "Allow"
        Action   = "sns:Publish"
        Resource = local.sns_arn
      },
      {
        Sid      = "UseAlertKeyThroughSNS"
        Effect   = "Allow"
        Action   = ["kms:GenerateDataKey", "kms:Decrypt"]
        Resource = aws_kms_key.alerts.arn
        Condition = { StringEquals = {
          "kms:ViaService"                         = "sns.${local.region}.amazonaws.com"
          "kms:EncryptionContext:aws:sns:topicArn" = local.sns_arn
        } }
      },
      {
        Sid       = "RecordScheduledCompletion"
        Effect    = "Allow"
        Action    = "cloudwatch:PutMetricData"
        Resource  = "*"
        Condition = { StringEquals = { "cloudwatch:namespace" = "LandingZone/Posture", "aws:RequestedRegion" = local.region } }
      }
      ], var.hcp_token_secret_arn == null ? [] : [{
        Sid      = "GetReadOnlyHCPToken"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = var.hcp_token_secret_arn
        }], var.hcp_token_secret_arn == null || var.hcp_token_kms_key_arn == null ? [] : [{
        Sid      = "DecryptHCPTokenOnlyThroughSecretsManager"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = var.hcp_token_kms_key_arn
        Condition = { StringEquals = {
          "kms:ViaService"                  = "secretsmanager.${local.region}.amazonaws.com"
          "kms:EncryptionContext:SecretARN" = var.hcp_token_secret_arn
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
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account }
        ArnEquals    = { "aws:SourceArn" = aws_scheduler_schedule_group.checker.arn }
      }
    }]
  })
}

resource "aws_iam_role_policy" "scheduler" {
  name = "invoke-posture-checker"
  role = aws_iam_role.scheduler.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = aws_kms_key.alerts.arn
        Condition = { StringEquals = {
          "kms:EncryptionContext:aws:scheduler:schedule:arn" = "arn:aws:scheduler:${local.region}:${local.account}:schedule/${local.name}/daily"
        } }
      },
      {
        Effect   = "Allow"
        Action   = "lambda:InvokeFunction"
        Resource = aws_lambda_function.checker.arn
      },
      {
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.dead_letters.arn
      }
    ]
  })
}
