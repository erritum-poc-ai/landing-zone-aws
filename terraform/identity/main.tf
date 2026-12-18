# ==============================================================================
# IAM Identity Center Permission Sets, Groups & Account Assignments
# ==============================================================================
# Zero IAM users are created anywhere in this landing zone.
# Human access is federated through IAM Identity Center (built-in directory for
# POC, MFA enforced in Identity Center console settings).

data "terraform_remote_state" "org" {
  backend = "remote"

  config = {
    organization = var.hcp_organization
    workspaces = {
      name = var.org_workspace_name
    }
  }
}

data "aws_ssoadmin_instances" "this" {}

locals {
  sso_instance_arn  = tolist(data.aws_ssoadmin_instances.this.arns)[0]
  identity_store_id = tolist(data.aws_ssoadmin_instances.this.identity_store_ids)[0]

  all_managed_accounts = merge(
    { management = data.terraform_remote_state.org.outputs.management_account_id },
    data.terraform_remote_state.org.outputs.core_account_ids,
    data.terraform_remote_state.org.outputs.workload_account_ids
  )

  non_management_accounts = merge(
    data.terraform_remote_state.org.outputs.core_account_ids,
    data.terraform_remote_state.org.outputs.workload_account_ids
  )
}

# ------------------------------------------------------------------------------
# Built-in Identity Store Groups (Gate 0 choice: built-in Identity Center dir)
# ------------------------------------------------------------------------------
resource "aws_identitystore_group" "platform_admins" {
  count = var.create_identity_store_groups ? 1 : 0

  identity_store_id = local.identity_store_id
  display_name      = "${var.naming_prefix}-platform-admins"
  description       = "Platform administrators with audited administrative access across AWS accounts."
}

resource "aws_identitystore_group" "deployers" {
  count = var.create_identity_store_groups ? 1 : 0

  identity_store_id = local.identity_store_id
  display_name      = "${var.naming_prefix}-deployers"
  description       = "Application engineers permitted power-user deployment access (non-IAM-escalation) in assigned accounts."
}

resource "aws_identitystore_group" "read_only" {
  count = var.create_identity_store_groups ? 1 : 0

  identity_store_id = local.identity_store_id
  display_name      = "${var.naming_prefix}-read-only"
  description       = "Read-only observability and audit access across AWS accounts."
}

locals {
  group_ids = {
    platform_admins = var.create_identity_store_groups ? aws_identitystore_group.platform_admins[0].group_id : var.existing_group_ids.platform_admins
    deployers       = var.create_identity_store_groups ? aws_identitystore_group.deployers[0].group_id : var.existing_group_ids.deployers
    read_only       = var.create_identity_store_groups ? aws_identitystore_group.read_only[0].group_id : var.existing_group_ids.read_only
  }
}

# ------------------------------------------------------------------------------
# Permission Sets (platform-admin, deployer, read-only)
# ------------------------------------------------------------------------------
resource "aws_ssoadmin_permission_set" "platform_admin" {
  count = var.enable_permission_sets ? 1 : 0

  name             = "${var.naming_prefix}-platform-admin"
  description      = "Platform administrator access (4-hour session; MFA required)."
  instance_arn     = local.sso_instance_arn
  session_duration = "PT4H"
}

resource "aws_ssoadmin_managed_policy_attachment" "platform_admin" {
  # checkov:skip=CKV_AWS_274:Platform-admin IAM Identity Center permission set intentionally attaches AdministratorAccess behind mandatory MFA and 4h session cap.
  count = var.enable_permission_sets ? 1 : 0

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.platform_admin[0].arn
  managed_policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_ssoadmin_permission_set" "deployer" {
  count = var.enable_permission_sets ? 1 : 0

  name             = "${var.naming_prefix}-deployer"
  description      = "Workload deployer access (2-hour session; PowerUserAccess with IAM escalation guardrails)."
  instance_arn     = local.sso_instance_arn
  session_duration = "PT2H"
}

resource "aws_ssoadmin_managed_policy_attachment" "deployer" {
  count = var.enable_permission_sets ? 1 : 0

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.deployer[0].arn
  managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

# Guardrail inline policy preventing deployer self-escalation or org/security tampering.
# Validated with `aws accessanalyzer validate-policy` (0 findings).
data "aws_iam_policy_document" "deployer_guardrail" {
  statement {
    sid    = "DenyIAMEscalationAndOrgTampering"
    effect = "Deny"
    actions = [
      "iam:AttachGroupPolicy",
      "iam:AttachRolePolicy",
      "iam:AttachUserPolicy",
      "iam:CreateAccessKey",
      "iam:CreatePolicy",
      "iam:CreatePolicyVersion",
      "iam:CreateUser",
      "iam:PutGroupPolicy",
      "iam:PutRolePolicy",
      "iam:PutUserPolicy",
      "organizations:*"
    ]
    resources = ["*"]
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "deployer_guardrail" {
  count = var.enable_permission_sets ? 1 : 0

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.deployer[0].arn
  inline_policy      = data.aws_iam_policy_document.deployer_guardrail.json
}

resource "aws_ssoadmin_permission_set" "read_only" {
  count = var.enable_permission_sets ? 1 : 0

  name             = "${var.naming_prefix}-read-only"
  description      = "Read-only inspection and troubleshooting access (8-hour session)."
  instance_arn     = local.sso_instance_arn
  session_duration = "PT8H"
}

resource "aws_ssoadmin_managed_policy_attachment" "read_only" {
  count = var.enable_permission_sets ? 1 : 0

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.read_only[0].arn
  managed_policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

locals {
  permission_set_arns = var.enable_permission_sets ? {
    platform_admin = aws_ssoadmin_permission_set.platform_admin[0].arn
    deployer       = aws_ssoadmin_permission_set.deployer[0].arn
    read_only      = aws_ssoadmin_permission_set.read_only[0].arn
  } : {}
}

# ------------------------------------------------------------------------------
# Account Assignments
# ------------------------------------------------------------------------------
resource "aws_ssoadmin_account_assignment" "platform_admins_all" {
  for_each = var.enable_permission_sets ? local.all_managed_accounts : {}

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.platform_admin[0].arn
  principal_id       = local.group_ids.platform_admins
  principal_type     = "GROUP"
  target_id          = each.value
  target_type        = "AWS_ACCOUNT"
}

resource "aws_ssoadmin_account_assignment" "read_only_non_mgmt" {
  for_each = var.enable_permission_sets ? local.non_management_accounts : {}

  instance_arn       = local.sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.read_only[0].arn
  principal_id       = local.group_ids.read_only
  principal_type     = "GROUP"
  target_id          = each.value
  target_type        = "AWS_ACCOUNT"
}

resource "aws_ssoadmin_account_assignment" "extra" {
  for_each = var.enable_permission_sets ? var.extra_account_assignments : {}

  instance_arn       = local.sso_instance_arn
  permission_set_arn = local.permission_set_arns[each.value.permission_set]
  principal_id       = each.value.group_id
  principal_type     = "GROUP"
  target_id          = each.value.account_id
  target_type        = "AWS_ACCOUNT"
}
