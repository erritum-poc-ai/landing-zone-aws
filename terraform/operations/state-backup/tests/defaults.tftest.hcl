mock_provider "aws" {
  mock_resource "aws_lambda_code_signing_config" {
    defaults = { arn = "arn:aws:lambda:ap-southeast-2:222222222222:code-signing-config:csc-0123456789abcdef0" }
  }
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
    defaults = { code_sha256 = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", arn = "arn:aws:lambda:ap-southeast-2:222222222222:function:erritum-lz-state-backup" }
  }
  mock_resource "aws_scheduler_schedule_group" {
    defaults = { arn = "arn:aws:scheduler:ap-southeast-2:222222222222:schedule-group/erritum-lz-state-backup" }
  }
}


override_resource {
  target          = aws_iam_role.recovery
  values          = { arn = "arn:aws:iam::222222222222:role/erritum-lz-state-backup-recovery" }
  override_during = plan
}

variables {
  control_rollout_approved    = true
  runtime_zone_ids            = ["apse2-az1", "apse2-az2"]
  backup_replica_key_arn      = "arn:aws:kms:ap-southeast-4:222222222222:key/01234567-0123-0123-0123-012345678901"
  runtime_cidr                = "10.240.0.0/24"
  trusted_profile_version_arn = "arn:aws:signer:ap-southeast-2:222222222222:/signing-profiles/erritum_state_backup/Abcd123456"
  release                     = { key = "signed/state_backup/example.zip", version = "test-version", sha256 = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" }
  archive_account_id          = "222222222222"
  audit_account_id            = "333333333333"
  management_account_id       = "111111111111"
  recovery_principal_arn      = "arn:aws:iam::111111111111:role/approved-recovery-operator"
  hcp_secret_arn              = "arn:aws:secretsmanager:ap-southeast-2:222222222222:secret:backup-test-abcdef"
  hcp_workspaces              = { "erritum-lz-bootstrap" = "ws-Example1", "erritum-lz-state-backup" = "ws-Example2" }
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

run "require_trusted_release_and_private_subnets" {
  command = plan
  assert {
    condition     = one(aws_lambda_code_signing_config.release.policies).untrusted_artifact_on_deployment == "Enforce" && aws_lambda_function.backup.s3_object_version == "test-version" && length(module.runtime.subnets) == 2 && length(aws_lambda_function.backup.vpc_config) == 1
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

run "backup_replication" {
  command = plan
  assert {
    condition = alltrue([for r in aws_s3_bucket_replication_configuration.backup.rule :
      r.status == "Enabled" && one(r.delete_marker_replication).status == "Disabled" &&
      one(one(r.source_selection_criteria).sse_kms_encrypted_objects).status == "Enabled" &&
      one(one(r.destination).encryption_configuration).replica_kms_key_id == var.backup_replica_key_arn
    ]) && length(aws_s3_bucket_replication_configuration.backup.rule) == 1
    error_message = "Encrypted versions must replicate under the designated key without forwarding deletes."
  }
}
run "reject_backup_wrong_region" {
  command = plan
  variables {
    backup_replica_key_arn = "arn:aws:kms:us-east-1:222222222222:key/01234567-0123-0123-0123-012345678901"
  }
  expect_failures = [aws_s3_bucket_replication_configuration.backup]
}

run "block_unapproved_rollout" {
  command = plan
  variables {
    control_rollout_approved = false
  }
  expect_failures = [var.control_rollout_approved]
}
