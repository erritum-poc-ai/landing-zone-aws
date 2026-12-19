resource "aws_sqs_queue" "failures" {
  # checkov:skip=CKV2_AWS_73:SSE-SQS protects a failure queue whose payload contains only Scheduler context, not state or credentials.
  name                      = "${local.name}-failures"
  sqs_managed_sse_enabled   = true
  message_retention_seconds = 1209600
}

resource "aws_scheduler_schedule_group" "backup" {
  name = local.name
}

resource "aws_scheduler_schedule" "backup" {
  # checkov:skip=CKV_AWS_297:Scheduler payload contains only the invocation context, never the token or state.
  name                         = "daily"
  group_name                   = aws_scheduler_schedule_group.backup.name
  schedule_expression          = "cron(45 15 * * ? *)"
  schedule_expression_timezone = "Australia/Sydney"
  state                        = var.schedule_enabled ? "ENABLED" : "DISABLED"
  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = aws_lambda_function.backup.arn
    role_arn = aws_iam_role.scheduler.arn
    # Literal JSON is required: jsonencode escapes Scheduler's angle brackets.
    input = "{\"execution_id\":\"<aws.scheduler.execution-id>\",\"schedule_arn\":\"<aws.scheduler.schedule-arn>\",\"scheduled_time\":\"<aws.scheduler.scheduled-time>\"}"
    dead_letter_config {
      arn = aws_sqs_queue.failures.arn
    }
    retry_policy {
      maximum_event_age_in_seconds = 900
      maximum_retry_attempts       = 1
    }
  }
  lifecycle {
    precondition {
      condition     = !var.schedule_enabled || alltrue([for name in local.required_workspaces : contains(keys(var.hcp_workspaces), name)])
      error_message = "The enabled schedule must cover all seven agreed workspaces and this backup workspace."
    }
  }
  depends_on = [aws_iam_role_policy.scheduler]
}

resource "aws_sns_topic" "alerts" {
  name              = local.name
  kms_master_key_id = aws_kms_key.backup.arn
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
        Resource  = local.topic_arn
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "AllowBackupAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = local.topic_arn
        Condition = { StringEquals = { "aws:SourceAccount" = var.archive_account_id }, ArnEquals = { "aws:SourceArn" = local.alarm_arns } }
      }
    ]
  })
}

resource "aws_cloudwatch_metric_alarm" "error" {
  alarm_name          = "${local.name}-error"
  alarm_description   = "State backup failed. Review sanitized logs; never copy state into tickets."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = aws_lambda_function.backup.function_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  depends_on          = [aws_sns_topic_policy.alerts]
}

resource "aws_cloudwatch_metric_alarm" "missing" {
  alarm_name          = "${local.name}-missing"
  alarm_description   = "No successful scheduled backup for all configured workspaces in 27 hourly periods."
  evaluation_periods  = 27
  datapoints_to_alarm = 27
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  actions_enabled     = var.schedule_enabled && var.missing_alerts_enabled
  alarm_actions       = [aws_sns_topic.alerts.arn]
  metric_query {
    id          = "completion"
    return_data = false
    metric {
      namespace   = "LandingZone/StateBackup"
      metric_name = "ScheduledSuccess"
      period      = 3600
      stat        = "Sum"
      dimensions  = { Backup = local.name }
    }
  }
  metric_query {
    id          = "completed_or_missing"
    expression  = "FILL(completion, 0)"
    return_data = true
  }
  depends_on = [aws_sns_topic_policy.alerts]
}
