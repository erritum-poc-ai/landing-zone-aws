resource "aws_cloudwatch_log_group" "trail" {
  name              = "/aws/cloudtrail/${local.org_trail_name}"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.trail_logs.arn
}

resource "aws_kms_key" "trail_logs" {
  description         = "CloudTrail monitoring in the management account"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.management_account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Effect    = "Allow"
        Principal = { Service = "logs.${var.primary_region}.amazonaws.com" }
        Action    = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
        Resource  = "*"
        Condition = {
          ArnEquals = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${var.primary_region}:${local.management_account_id}:log-group:/aws/cloudtrail/${local.org_trail_name}"
          }
        }
      },
      {
        Sid       = "EncryptTrailNotifications"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = ["kms:GenerateDataKey*", "kms:Decrypt"]
        Resource  = "*"
        Condition = {
          StringEquals = {
            "kms:EncryptionContext:aws:sns:topicArn" = "arn:aws:sns:${var.primary_region}:${local.management_account_id}:${local.org_trail_name}-delivery"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role" "trail_logs" {
  name = "${local.org_trail_name}-cloudwatch"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cloudtrail.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceArn" = local.org_trail_arn } }
    }]
  })
}

resource "aws_iam_role_policy" "trail_logs" {
  role = aws_iam_role.trail_logs.id
  name = "WriteTrailStreams"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = [
        for prefix in [local.management_account_id, local.org_id] :
        "${aws_cloudwatch_log_group.trail.arn}:log-stream:${prefix}_*"
      ]
    }]
  })
}
