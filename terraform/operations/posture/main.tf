locals {
  name          = "erritum-lz-daily-posture"
  log_group     = "/aws/lambda/${local.name}"
  account       = var.audit_account_id
  region        = var.primary_region
  sns_arn       = "arn:aws:sns:${local.region}:${local.account}:${local.name}"
  schedule_arn  = "arn:aws:scheduler:${local.region}:${local.account}:schedule/${local.name}/daily"
  error_alarm   = "${local.name}-execution-error"
  missing_alarm = "${local.name}-missing-report"
  alarm_arns = [
    for name in [local.error_alarm, local.missing_alarm] : "arn:aws:cloudwatch:${local.region}:${local.account}:alarm:${name}"
  ]
  management_account = split(":", var.reader_roles.management)[4]
  archive_account    = split(":", var.reader_roles.archive)[4]
  trail_arn          = "arn:aws:cloudtrail:${local.region}:${local.management_account}:trail/erritum-org-trail"
}

# Build on the apply worker; HCP plan and apply do not share a local ZIP.
resource "archive_file" "checker" {
  type             = "zip"
  output_file_mode = "0644"
  output_path      = "${path.root}/.terraform/posture-lambda.zip"

  source {
    content  = file("${path.root}/../../../scripts/daily_posture.py")
    filename = "scripts/daily_posture.py"
  }

  source {
    content  = file("${path.root}/../../../scripts/posture_lambda.py")
    filename = "scripts/posture_lambda.py"
  }
}

resource "aws_cloudwatch_log_group" "checker" {
  name              = local.log_group
  retention_in_days = 365
  kms_key_id        = aws_kms_key.alerts.arn
}

resource "aws_lambda_function" "checker" {
  tracing_config {
    mode = "Active"
  }

  # checkov:skip=CKV_AWS_117:No private network dependencies; needs outbound HTTPS to HCP and GitHub without a NAT Gateway.
  # checkov:skip=CKV_AWS_272:Package is built from reviewed Terraform and Python sources and pinned to the archive hash. No AWS Signer pipeline in this POC.
  # checkov:skip=CKV_AWS_115:Reserved concurrency is opt-in; AWS cannot reserve capacity in accounts below its unreserved concurrency minimum. No public trigger.
  function_name                  = local.name
  description                    = "Report daily AWS and HCP Terraform posture without modifying either platform"
  filename                       = archive_file.checker.output_path
  source_code_hash               = archive_file.checker.output_base64sha256
  runtime                        = "python3.13"
  handler                        = "scripts.posture_lambda.handler"
  role                           = aws_iam_role.checker.arn
  timeout                        = 540
  memory_size                    = 256
  reserved_concurrent_executions = var.lambda_reserved_concurrency
  kms_key_arn                    = aws_kms_key.alerts.arn

  dead_letter_config {
    target_arn = aws_sqs_queue.dead_letters.arn
  }

  environment {
    variables = merge({
      POSTURE_TOPIC_ARN    = local.sns_arn
      POSTURE_SCHEDULE_ARN = local.schedule_arn
      POSTURE_CONFIG = jsonencode({
        repo                 = "erritum-poc-ai/landing-zone-aws"
        hcp_org              = "erritum-poc-ai"
        workspace            = var.hcp_workspaces
        audit_account        = local.account
        management_account   = local.management_account
        archive_account      = local.archive_account
        trail_arn            = local.trail_arn
        reader_roles         = var.reader_roles
        backup_marker_role   = var.backup_marker_role
        backup_marker_bucket = var.backup_marker_bucket
        backup_workspace_ids = var.backup_workspace_ids
      })
    }, var.hcp_token_secret_arn == null ? {} : { HCP_TOKEN_SECRET_ARN = var.hcp_token_secret_arn })
  }

  lifecycle {
    precondition {
      condition     = length(toset([local.account, local.management_account, local.archive_account])) == 3
      error_message = "Use distinct management, log archive, and audit accounts."
    }
    precondition {
      condition = var.hcp_token_secret_arn == null ? var.hcp_token_kms_key_arn == null : (
        startswith(var.hcp_token_secret_arn, "arn:aws:secretsmanager:${local.region}:${local.account}:secret:") &&
        (var.hcp_token_kms_key_arn == null ? true : startswith(var.hcp_token_kms_key_arn, "arn:aws:kms:${local.region}:${local.account}:key/"))
      )
      error_message = "If using HCP checks, provide a secret and optional key in the checker account and Region; do not set a key without a secret."
    }
    precondition {
      condition = var.backup_marker_role == null && var.backup_marker_bucket == null && var.backup_workspace_ids == null ? true : (
        var.backup_marker_role != null && var.backup_marker_bucket != null && var.backup_workspace_ids != null ? (
          var.backup_marker_role == "arn:aws:iam::${local.archive_account}:role/erritum-lz-state-backup-marker-reader" &&
          var.backup_marker_bucket == "erritum-lz-state-backup-${local.archive_account}" &&
          length(var.backup_workspace_ids) > 0 && length(distinct(values(var.backup_workspace_ids))) == length(var.backup_workspace_ids) &&
          alltrue([for name, id in var.backup_workspace_ids : can(regex("^[A-Za-z0-9_-]+$", name)) && can(regex("^ws-[A-Za-z0-9]+$", id))])
        ) : false
      )
      error_message = "Provide the approved archive marker role, bucket and a valid workspace-ID inventory together, or leave all unset."
    }
  }

  depends_on = [aws_iam_role_policy.checker, aws_cloudwatch_log_group.checker]
}

resource "aws_lambda_function_event_invoke_config" "checker" {
  function_name                = aws_lambda_function.checker.function_name
  maximum_retry_attempts       = 0
  maximum_event_age_in_seconds = 900
}

resource "aws_scheduler_schedule_group" "checker" {
  name = local.name
}

resource "aws_scheduler_schedule" "daily" {
  # checkov:skip=CKV_AWS_297:Scheduler payload is only the schedule ARN, timestamp and execution ID; default service encryption suffices. No secrets in payload.
  name                         = "daily"
  group_name                   = aws_scheduler_schedule_group.checker.name
  schedule_expression          = "cron(17 3 * * ? *)"
  schedule_expression_timezone = "Australia/Sydney"
  state                        = var.schedule_enabled ? "ENABLED" : "DISABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.checker.arn
    role_arn = aws_iam_role.scheduler.arn
    # Literal JSON: jsonencode() escapes < and > as \u003c and \u003e, and Scheduler only
    # substitutes literal <aws.scheduler.*> keywords. Key order matches what AWS returns.
    input = "{\"execution_id\":\"<aws.scheduler.execution-id>\",\"schedule_arn\":\"<aws.scheduler.schedule-arn>\",\"scheduled_time\":\"<aws.scheduler.scheduled-time>\"}"

    dead_letter_config {
      arn = aws_sqs_queue.dead_letters.arn
    }

    retry_policy {
      maximum_event_age_in_seconds = 900
      maximum_retry_attempts       = 1
    }
  }

  depends_on = [aws_iam_role_policy.scheduler, aws_lambda_function_event_invoke_config.checker]
}

resource "aws_iam_role_policy" "trace_delivery" {
  name = "WriteFunctionTraces"
  role = aws_iam_role.checker.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
      Resource = "*"
    }]
  })
}
