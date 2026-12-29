mock_provider "aws" {
  mock_data "aws_ssoadmin_instances" {
    defaults = {
      arns               = ["arn:aws:sso:::instance/ssoins-1234567890abcdef"]
      identity_store_ids = ["d-1234567890"]
    }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
}

override_data {
  target = data.terraform_remote_state.org
  values = {
    outputs = {
      management_account_id = "111111111111"
      core_account_ids      = { audit = "222222222222" }
      workload_account_ids  = { sample = "333333333333" }
    }
  }
}

run "standing_access_is_audit_only" {
  command = plan
  assert {
    condition     = aws_ssoadmin_managed_policy_attachment.platform_admin[0].managed_policy_arn == "arn:aws:iam::aws:policy/SecurityAudit" && length(aws_ssoadmin_account_assignment.platform_admins_all) == 3
    error_message = "Platform reviewers need audit access across the existing accounts without AdministratorAccess."
  }
}

run "disabled_permission_sets" {
  command = plan
  variables {
    enable_permission_sets = false
  }
  assert {
    condition     = length(aws_ssoadmin_managed_policy_attachment.platform_admin) == 0 && length(aws_ssoadmin_account_assignment.platform_admins_all) == 0
    error_message = "Disabled Identity Center provisioning must not create any platform assignments."
  }
}
