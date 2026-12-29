mock_provider "aws" {
  override_during = plan
  mock_data "aws_caller_identity" {
    defaults = { account_id = "222222222222" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::erritum-lz-state-backup-222222222222", id = "erritum-lz-state-backup-222222222222" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:ap-southeast-2:222222222222:key/01234567-0123-0123-0123-012345678901" }
  }
  mock_resource "aws_sqs_queue" {
    defaults = { arn = "arn:aws:sqs:ap-southeast-2:222222222222:erritum-lz-state-backup-failures" }
  }
  mock_resource "aws_lambda_function" {
    defaults = { arn = "arn:aws:lambda:ap-southeast-2:222222222222:function:erritum-lz-state-backup" }
  }
  mock_resource "aws_scheduler_schedule_group" {
    defaults = { arn = "arn:aws:scheduler:ap-southeast-2:222222222222:schedule-group/erritum-lz-state-backup" }
  }
}

mock_provider "archive" {
  override_during = plan
}

override_resource {
  target          = aws_iam_role.recovery
  values          = { arn = "arn:aws:iam::222222222222:role/erritum-lz-state-backup-recovery" }
  override_during = plan
}

variables {
  archive_account_id     = "222222222222"
  audit_account_id       = "333333333333"
  management_account_id  = "111111111111"
  recovery_principal_arn = "arn:aws:iam::111111111111:role/approved-recovery-operator"
  hcp_secret_arn         = "arn:aws:secretsmanager:ap-southeast-2:222222222222:secret:backup-test-abcdef"
  hcp_workspaces         = { "erritum-lz-bootstrap" = "ws-Example1", "erritum-lz-state-backup" = "ws-Example2" }
}

run "incomplete_inventory_cannot_schedule" {
  command = plan
  variables {
    schedule_enabled = true
  }
  expect_failures = [aws_scheduler_schedule.backup]
}

run "safe_initial_configuration" {
  command = plan

  assert {
    condition     = aws_lambda_function.backup.reserved_concurrent_executions == 1
    error_message = "Only one backup may execute at a time."
  }

  assert {
    condition     = one(aws_lambda_function.backup.tracing_config).mode == "Active"
    error_message = "The scheduled function must publish active traces."
  }

  assert {
    condition     = aws_scheduler_schedule.backup.state == "DISABLED" && !aws_cloudwatch_metric_alarm.missing.actions_enabled
    error_message = "A new deployment must not schedule backup or send missing-run alerts."
  }

  assert {
    condition = (
      aws_s3_bucket_public_access_block.backup.block_public_acls &&
      aws_s3_bucket_public_access_block.backup.block_public_policy &&
      aws_s3_bucket_public_access_block.backup.ignore_public_acls &&
      aws_s3_bucket_public_access_block.backup.restrict_public_buckets &&
      aws_s3_bucket_versioning.backup.versioning_configuration[0].status == "Enabled" &&
      one(one(aws_s3_bucket_server_side_encryption_configuration.backup.rule).apply_server_side_encryption_by_default).sse_algorithm == "aws:kms"
    )
    error_message = "Backups must be private, versioned and KMS-encrypted."
  }

  assert {
    condition     = !strcontains(aws_iam_role_policy.backup.policy, "s3:GetObject") && !strcontains(aws_iam_role_policy.backup.policy, "s3:DeleteObject")
    error_message = "The exporter must not read or delete snapshots."
  }

  assert {
    condition = one([
      for statement in jsondecode(aws_s3_bucket_policy.backup.policy).Statement : statement.Condition.ArnNotEquals["aws:PrincipalArn"]
      if statement.Sid == "DenySnapshotReadsOutsideRecoveryRole"
    ]) == "arn:aws:iam::222222222222:role/erritum-lz-state-backup-recovery"
    error_message = "Only the dedicated recovery role may read state snapshots."
  }

  assert {
    condition     = !strcontains(aws_iam_role_policy.recovery.policy, "s3:PutObject") && !strcontains(aws_iam_role_policy.recovery.policy, "s3:DeleteObject") && strcontains(aws_iam_role_policy.recovery.policy, "/states/*")
    error_message = "The recovery role must read snapshots without write or delete privileges."
  }

  assert {
    condition     = strcontains(aws_iam_role_policy.marker_reader.policy, "/markers/*") && !strcontains(aws_iam_role_policy.marker_reader.policy, "/states/*")
    error_message = "The posture reader must not have access to secret-bearing snapshots."
  }

  assert {
    condition = (
      length([for widget in jsondecode(aws_cloudwatch_dashboard.backup.dashboard_body).widgets : widget if widget.type == "alarm"]) == 1 &&
      alltrue([for widget in jsondecode(aws_cloudwatch_dashboard.backup.dashboard_body).widgets :
      contains(["metric", "log"], widget.type) ? widget.properties.region == var.primary_region : true]) &&
      strcontains(aws_cloudwatch_dashboard.backup.dashboard_body, "state_backup_summary") &&
      strcontains(aws_cloudwatch_dashboard.backup.dashboard_body, "Partial results") &&
      !strcontains(aws_cloudwatch_dashboard.backup.dashboard_body, "FILL(")
    )
    error_message = "Backup dashboard must show partial results and account-local alarms without filling missing data."
  }

  assert {
    condition     = aws_scheduler_schedule.backup.schedule_expression_timezone == "Australia/Sydney" && strcontains(aws_scheduler_schedule.backup.target[0].input, "<aws.scheduler.scheduled-time>")
    error_message = "The daily schedule must use Sydney time and literal Scheduler context attributes."
  }
}
