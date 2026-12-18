resource "aws_kms_key" "alerts" {
  description         = "Encrypt daily posture alerts, logs and Lambda environment"
  enable_key_rotation = true
  tags                = { workload = local.name }
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableAccountIAMPolicies"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.account}:root" }
        Action    = "kms:*"
        Resource  = "*" # The key policy applies only to this key.
      },
      {
        Sid       = "EncryptCheckerLogs"
        Effect    = "Allow"
        Principal = { Service = "logs.${local.region}.amazonaws.com" }
        Action    = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${local.region}:${local.account}:log-group:${local.log_group}" } }
      },
      {
        Sid       = "DescribeCheckerLogKey"
        Effect    = "Allow"
        Principal = { Service = "logs.${local.region}.amazonaws.com" }
        Action    = "kms:DescribeKey"
        Resource  = "*"
      },
      {
        Sid       = "AllowPostureAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceAccount" = local.account }
          ArnEquals    = { "aws:SourceArn" = local.alarm_arns }
        }
      }
    ]
  })
}

resource "aws_sns_topic" "alerts" {
  name              = local.name
  kms_master_key_id = aws_kms_key.alerts.arn
}

resource "aws_sns_topic_policy" "alerts" {
  arn = aws_sns_topic.alerts.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "sns:Publish"
        Resource  = local.sns_arn
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "AllowPostureAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = local.sns_arn
        Condition = {
          StringEquals = { "aws:SourceAccount" = local.account }
          ArnEquals    = { "aws:SourceArn" = local.alarm_arns }
        }
      }
    ]
  })
}

resource "aws_cloudwatch_metric_alarm" "execution_error" {
  alarm_name          = local.error_alarm
  alarm_description   = "The AWS-hosted posture checker failed to finish. Inspect its CloudWatch logs."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = aws_lambda_function.checker.function_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  depends_on          = [aws_sns_topic_policy.alerts]
}

resource "aws_cloudwatch_metric_alarm" "missing_report" {
  alarm_name          = local.missing_alarm
  alarm_description   = "No completed scheduled posture report in 27 hourly periods. Manual invocations do not count."
  evaluation_periods  = 27
  datapoints_to_alarm = 27
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  actions_enabled     = var.schedule_enabled && var.missed_run_notifications_enabled
  alarm_actions       = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "completion"
    return_data = false
    metric {
      namespace   = "LandingZone/Posture"
      metric_name = "ScheduledReport"
      period      = 3600
      stat        = "Sum"
      dimensions  = { Checker = local.name }
    }
  }

  metric_query {
    id          = "completed_or_missing"
    expression  = "FILL(completion, 0)"
    return_data = true
  }

  depends_on = [aws_sns_topic_policy.alerts]
}
