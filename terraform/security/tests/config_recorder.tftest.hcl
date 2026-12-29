mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
}

mock_provider "aws" {
  alias = "audit"
  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::example-audit-config", id = "example-audit-config", bucket = "example-audit-config" }
  }
}

mock_provider "aws" {
  alias = "log_archive"
}

override_data {
  target = data.terraform_remote_state.org
  values = {
    outputs = {
      organization_id       = "o-example123"
      management_account_id = "111111111111"
      core_account_ids = {
        audit       = "333333333333"
        log_archive = "222222222222"
      }
    }
  }
}

run "audit_config_recorder" {
  assert {
    condition     = aws_cloudwatch_log_group.trail.retention_in_days >= 365
    error_message = "Retain the CloudWatch trail copy for at least one year."
  }
  command = plan

  assert {
    condition     = aws_config_configuration_recorder.audit.recording_mode[0].recording_frequency == "CONTINUOUS"
    error_message = "The audit recorder must use continuous recording."
  }

  assert {
    condition = (
      !aws_config_configuration_recorder.audit.recording_group[0].all_supported &&
      aws_config_configuration_recorder.audit.recording_group[0].recording_strategy[0].use_only == "INCLUSION_BY_RESOURCE_TYPES" &&
      alltrue([for t in ["AWS::IAM::User", "AWS::IAM::Role", "AWS::IAM::Policy", "AWS::IAM::Group", "AWS::EC2::SecurityGroup", "AWS::S3::Bucket"] : contains(aws_config_configuration_recorder.audit.recording_group[0].resource_types, t)]) &&
      !contains(aws_config_configuration_recorder.audit.recording_group[0].resource_types, "AWS::Config::ResourceCompliance")
    )
    error_message = "The recorder must use the scoped CSPM list, including IAM and excluding ResourceCompliance."
  }

  assert {
    condition     = aws_config_configuration_recorder_status.audit.is_enabled
    error_message = "The recorder should start after its delivery channel exists."
  }

  assert {
    condition = (
      aws_s3_bucket_public_access_block.audit_config.block_public_acls &&
      aws_s3_bucket_public_access_block.audit_config.block_public_policy &&
      aws_s3_bucket_public_access_block.audit_config.ignore_public_acls &&
      aws_s3_bucket_public_access_block.audit_config.restrict_public_buckets &&
      aws_s3_bucket_versioning.audit_config.versioning_configuration[0].status == "Enabled" &&
      one(one(aws_s3_bucket_server_side_encryption_configuration.audit_config.rule).apply_server_side_encryption_by_default).sse_algorithm == "aws:kms" &&
      aws_kms_key.audit_config.enable_key_rotation
    )
    error_message = "Config delivery must use a private, versioned and encrypted bucket."
  }
}

run "cloudtrail_key_separation" {
  command = plan

  variables {
    log_archive_execution_role_arn = "arn:aws:iam::222222222222:role/erritum-lz-security-execution"
  }

  assert {
    condition = length([
      for s in data.aws_iam_policy_document.cloudtrail_kms.statement : s.sid
      if s.sid == "AllowLogArchiveAccountAdmin" &&
      contains(s.actions, "kms:PutKeyPolicy") &&
      !contains(s.actions, "kms:*") && !contains(s.actions, "kms:Decrypt") &&
      anytrue([for c in s.condition : c.variable == "aws:PrincipalArn" && c.test == "ArnEquals" && toset(c.values) == toset(["arn:aws:iam::222222222222:root", var.log_archive_execution_role_arn])])
    ]) == 1
    error_message = "Only the archive execution role and recovery root may administer the key without receiving blanket key usage."
  }

  assert {
    condition = length([
      for s in data.aws_iam_policy_document.cloudtrail_kms.statement : s.sid
      if s.sid == "AllowAuditAccountDecryptLogs" &&
      contains(s.actions, "kms:Decrypt") &&
      anytrue([for c in s.condition : c.variable == "kms:ViaService" && c.test == "StringEquals" && toset(c.values) == toset(["s3.${var.primary_region}.amazonaws.com"])])
    ]) == 1
    error_message = "The audit account must decrypt through regional S3."
  }
}
