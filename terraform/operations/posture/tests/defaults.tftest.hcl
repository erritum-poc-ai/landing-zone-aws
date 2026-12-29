mock_provider "aws" {
  mock_resource "aws_lambda_code_signing_config" {
    defaults = { arn = "arn:aws:lambda:ap-southeast-2:333333333333:code-signing-config:csc-0123456789abcdef0" }
  }
  override_during = plan

  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:ap-southeast-2:333333333333:key/01234567-0123-0123-0123-012345678901" }
  }
  mock_resource "aws_lambda_function" {
    defaults = { code_sha256 = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", arn = "arn:aws:lambda:ap-southeast-2:333333333333:function:erritum-lz-daily-posture" }
  }
  mock_resource "aws_scheduler_schedule_group" {
    defaults = { arn = "arn:aws:scheduler:ap-southeast-2:333333333333:schedule-group/erritum-lz-daily-posture" }
  }
  mock_resource "aws_sqs_queue" {
    defaults = { arn = "arn:aws:sqs:ap-southeast-2:333333333333:erritum-lz-daily-posture-dead-letters" }
  }
}

variables {
  control_rollout_approved    = true
  runtime_zone_ids            = ["apse2-az1", "apse2-az2"]
  runtime_cidr                = "10.240.0.0/24"
  trusted_profile_version_arn = "arn:aws:signer:ap-southeast-2:333333333333:/signing-profiles/erritum_posture/Abcd123456"
  release                     = { key = "signed/posture/example.zip", version = "test-version", sha256 = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" }
  audit_account_id            = "333333333333"
  reader_roles = {
    management = "arn:aws:iam::111111111111:role/erritum-lz-daily-posture-management-reader"
    archive    = "arn:aws:iam::222222222222:role/erritum-lz-daily-posture-archive-reader"
  }
  hcp_token_secret_arn  = "arn:aws:secretsmanager:ap-southeast-2:333333333333:secret:posture-token-example"
  hcp_token_kms_key_arn = "arn:aws:kms:ap-southeast-2:333333333333:key/00000000-0000-0000-0000-000000000000"
}

run "safe_initial_deployment" {
  command = plan

  assert {
    condition     = one(aws_lambda_function.checker.tracing_config).mode == "Active"
    error_message = "The scheduled function must publish active traces."
  }

  assert {
    condition     = aws_scheduler_schedule.daily.state == "DISABLED" && !aws_cloudwatch_metric_alarm.missing_report.actions_enabled
    error_message = "Initial deployment must not run the schedule or send missing-run alerts."
  }

  assert {
    condition     = aws_lambda_function.checker.reserved_concurrent_executions == -1 || aws_lambda_function.checker.reserved_concurrent_executions == null
    error_message = "The default must use unreserved concurrency to support low-quota accounts."
  }

  assert {
    condition     = aws_kms_key.alerts.tags["workload"] == "erritum-lz-daily-posture"
    error_message = "Use a unique workload tag for narrowly scoped KMS deployment permissions."
  }

  assert {
    condition     = aws_lambda_function.checker.environment[0].variables.HCP_TOKEN_SECRET_ARN == var.hcp_token_secret_arn
    error_message = "Pass only the secret reference to the function."
  }

  assert {
    condition = one([
      for statement in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : statement.Action
      if statement.Sid == "DenyInsecureTransport"
    ]) == "sns:Publish"
    error_message = "SNS topic policies must use the supported Publish action for the TLS deny, not a service wildcard."
  }

  assert {
    condition     = aws_scheduler_schedule.daily.schedule_expression_timezone == "Australia/Sydney"
    error_message = "Daily schedule must follow Sydney local time."
  }

  assert {
    condition = (
      length([for widget in jsondecode(aws_cloudwatch_dashboard.posture.dashboard_body).widgets : widget if widget.type == "alarm"]) == 1 &&
      alltrue([for widget in jsondecode(aws_cloudwatch_dashboard.posture.dashboard_body).widgets :
      contains(["metric", "log"], widget.type) ? widget.properties.region == var.primary_region : true]) &&
      strcontains(aws_cloudwatch_dashboard.posture.dashboard_body, "posture_check_summary") &&
      strcontains(aws_cloudwatch_dashboard.posture.dashboard_body, "Blank data is not a pass") &&
      !strcontains(aws_cloudwatch_dashboard.posture.dashboard_body, "FILL(")
    )
    error_message = "Posture dashboard must show account-local alarms and honest check outcomes without filling missing data."
  }
}

run "aws_and_ci_only_never_grant_secrets_access" {
  command = plan

  variables {
    hcp_token_secret_arn  = null
    hcp_token_kms_key_arn = null
  }

  assert {
    condition     = !contains(keys(aws_lambda_function.checker.environment[0].variables), "HCP_TOKEN_SECRET_ARN")
    error_message = "No HCP secret reference should be set when AWS and CI checks only are enabled."
  }

  assert {
    condition     = !strcontains(aws_iam_role_policy.checker.policy, "secretsmanager:")
    error_message = "AWS and CI mode must not grant Secrets Manager permissions."
  }
}

run "backup_reader_is_opt_in_and_scoped" {
  command = plan

  variables {
    backup_marker_role   = "arn:aws:iam::222222222222:role/erritum-lz-state-backup-marker-reader"
    backup_marker_bucket = "erritum-lz-state-backup-222222222222"
    backup_workspace_ids = { "erritum-lz-bootstrap" = "ws-Example" }
  }

  assert {
    condition     = strcontains(aws_iam_role_policy.checker.policy, "erritum-lz-state-backup-marker-reader")
    error_message = "The posture role must be able to assume only the configured marker reader."
  }
}

run "partial_backup_configuration_is_rejected" {
  command = plan

  variables {
    backup_marker_bucket = "erritum-lz-state-backup-222222222222"
  }

  expect_failures = [aws_lambda_function.checker]
}

run "schedule_can_run_before_missing_run_email_is_enabled" {
  command = plan

  variables {
    schedule_enabled = true
  }

  assert {
    condition     = aws_scheduler_schedule.daily.state == "ENABLED" && !aws_cloudwatch_metric_alarm.missing_report.actions_enabled
    error_message = "Require the first valid heartbeat before enabling missing-run emails."
  }
}

run "require_trusted_release_and_private_subnets" {
  command = plan
  assert {
    condition     = one(aws_lambda_code_signing_config.release.policies).untrusted_artifact_on_deployment == "Enforce" && aws_lambda_function.checker.s3_object_version == "test-version" && length(module.runtime.subnets) == 2 && length(aws_lambda_function.checker.vpc_config) == 1
    error_message = "Require an immutable signed ZIP and private VPC connectivity."
  }
}

run "reject_unsigned_source" {
  command = plan
  variables {
    release = { key = "unsigned/source.zip", version = "null", sha256 = "invalid" }
  }
  expect_failures = [var.release]
}

run "block_unapproved_rollout" {
  command = plan
  variables {
    control_rollout_approved = false
  }
  expect_failures = [var.control_rollout_approved]
}
