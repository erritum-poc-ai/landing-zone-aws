# ==============================================================================
# Bootstrap Layer: HCP OIDC Provider, Scoped Platform Deploy Roles & Workspaces
# ==============================================================================
# IMPORTANT: All custom IAM policies below MUST be validated with
# `aws accessanalyzer validate-policy` before live attachment (no AWS account
# existed during offline scaffolding).

locals {
  core_layers = {
    bootstrap = {
      workspace   = "${var.naming_prefix}-lz-bootstrap"
      working_dir = "terraform/bootstrap"
    }
    org = {
      workspace   = "${var.naming_prefix}-lz-org"
      working_dir = "terraform/org"
    }
    identity = {
      workspace   = "${var.naming_prefix}-lz-identity"
      working_dir = "terraform/identity"
    }
    security = {
      workspace   = "${var.naming_prefix}-lz-security"
      working_dir = "terraform/security"
    }
  }

  optional_layers = var.enable_networking_workspace ? {
    networking = {
      workspace   = "${var.naming_prefix}-lz-networking"
      working_dir = "terraform/networking"
    }
  } : {}

  all_layers = merge(local.core_layers, local.optional_layers)
}

# ------------------------------------------------------------------------------
# Scoped IAM policies for each platform layer (least privilege — no wildcard *:*)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "bootstrap_apply" {
  statement {
    sid    = "ManageHCPOIDCAndPlatformRoles"
    effect = "Allow"
    actions = [
      "iam:CreateOpenIDConnectProvider",
      "iam:DeleteOpenIDConnectProvider",
      "iam:GetOpenIDConnectProvider",
      "iam:TagOpenIDConnectProvider",
      "iam:UpdateOpenIDConnectProviderThumbprint",
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole"
    ]
    resources = [
      "arn:aws:iam::${var.aws_management_account_id}:oidc-provider/${var.hcp_hostname}",
      "arn:aws:iam::${var.aws_management_account_id}:role/${var.naming_prefix}/hcp-workspaces/*"
    ]
  }
}

data "aws_iam_policy_document" "org_apply" {
  # checkov:skip=CKV_AWS_356:AWS Organizations and Account Management APIs operate at org scope and require Resource "*" per AWS IAM service authorization spec.
  # checkov:skip=CKV_AWS_111:Dedicated org-layer apply role assumed strictly by erritum-lz-org OIDC apply phase; SSM writes remain scoped to /erritum/repos/*.
  statement {
    sid    = "ManageAWSOrganizations"
    effect = "Allow"
    actions = [
      "organizations:CreateOrganization",
      "organizations:DescribeOrganization",
      "organizations:EnableAllFeatures",
      "organizations:EnablePolicyType",
      "organizations:DisablePolicyType",
      "organizations:ListRoots",
      "organizations:CreateOrganizationalUnit",
      "organizations:UpdateOrganizationalUnit",
      "organizations:DeleteOrganizationalUnit",
      "organizations:DescribeOrganizationalUnit",
      "organizations:ListOrganizationalUnitsForParent",
      "organizations:CreateAccount",
      "organizations:DescribeCreateAccountStatus",
      "organizations:DescribeAccount",
      "organizations:ListAccounts",
      "organizations:ListAccountsForParent",
      "organizations:ListChildren",
      "organizations:ListParents",
      "organizations:MoveAccount",
      "organizations:CreatePolicy",
      "organizations:UpdatePolicy",
      "organizations:DeletePolicy",
      "organizations:DescribePolicy",
      "organizations:ListPolicies",
      "organizations:AttachPolicy",
      "organizations:DetachPolicy",
      "organizations:ListPoliciesForTarget",
      "organizations:ListTargetsForPolicy",
      "organizations:TagResource",
      "organizations:UntagResource",
      "organizations:ListTagsForResource",
      "organizations:EnableAWSServiceAccess",
      "organizations:DisableAWSServiceAccess",
      "organizations:ListAWSServiceAccessForOrganization",
      "account:EnableRegion",
      "account:DisableRegion",
      "account:GetRegionOptStatus",
      "ce:ListCostAllocationTags",
      "ce:UpdateCostAllocationTagsStatus",
      "budgets:CreateBudget",
      "budgets:DeleteBudget",
      "budgets:DescribeBudget",
      "budgets:DescribeBudgets",
      "budgets:DescribeNotificationsForBudget",
      "budgets:DescribeSubscribersForNotification",
      "budgets:ModifyBudget",
      "budgets:ViewBudget",
      "budgets:TagResource",
      "budgets:UntagResource",
      "budgets:ListTagsForResource"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "PublishAppRepoSSMParameters"
    effect = "Allow"
    actions = [
      "ssm:PutParameter",
      "ssm:DeleteParameter",
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:AddTagsToResource",
      "ssm:RemoveTagsFromResource",
      "ssm:ListTagsForResource"
    ]
    resources = [
      "arn:aws:ssm:${var.primary_region}:${var.aws_management_account_id}:parameter/${var.naming_prefix}/repos/*"
    ]
  }
}

data "aws_iam_policy_document" "identity_apply" {
  # checkov:skip=CKV_AWS_356:IAM Identity Center and Identity Store org-wide APIs require Resource "*" per AWS service authorization spec.
  # checkov:skip=CKV_AWS_111:Dedicated identity-layer apply role assumed strictly by erritum-lz-identity OIDC apply phase.
  # checkov:skip=CKV_AWS_109:Identity layer intentionally manages IAM Identity Center permission sets and account assignments (zero IAM users).
  statement {
    sid    = "ManageIAMIdentityCenter"
    effect = "Allow"
    actions = [
      "sso:ListInstances",
      "sso:CreatePermissionSet",
      "sso:UpdatePermissionSet",
      "sso:DeletePermissionSet",
      "sso:DescribePermissionSet",
      "sso:ListPermissionSets",
      "sso:AttachManagedPolicyToPermissionSet",
      "sso:DetachManagedPolicyFromPermissionSet",
      "sso:ListManagedPoliciesInPermissionSet",
      "sso:PutInlinePolicyToPermissionSet",
      "sso:GetInlinePolicyForPermissionSet",
      "sso:DeleteInlinePolicyFromPermissionSet",
      "sso:CreateAccountAssignment",
      "sso:DeleteAccountAssignment",
      "sso:DescribeAccountAssignmentCreationStatus",
      "sso:DescribeAccountAssignmentDeletionStatus",
      "sso:ListAccountAssignments",
      "sso:TagResource",
      "sso:UntagResource",
      "sso:ListTagsForResource",
      "identitystore:CreateGroup",
      "identitystore:DeleteGroup",
      "identitystore:DescribeGroup",
      "identitystore:ListGroups",
      "identitystore:UpdateGroup",
      "organizations:ListAccounts",
      "organizations:DescribeOrganization"
    ]
    resources = ["*"]
  }
}

data "aws_iam_policy_document" "security_apply" {
  # checkov:skip=CKV_AWS_356:AWS Organizations security delegation, org CloudTrail, and GuardDuty/Security Hub admin APIs require Resource "*" per AWS spec.
  # checkov:skip=CKV_AWS_111:Dedicated security-layer apply role assumed strictly by erritum-lz-security OIDC apply phase; AssumeRole is scoped to named security roles.
  # checkov:skip=CKV_AWS_109:iam:CreateServiceLinkedRole is constrained by iam:AWSServiceName to the 5 security baseline AWS services only.
  statement {
    sid    = "ManageOrgSecurityDelegationAndTrail"
    effect = "Allow"
    actions = [
      "organizations:RegisterDelegatedAdministrator",
      "organizations:DeregisterDelegatedAdministrator",
      "organizations:ListDelegatedAdministrators",
      "organizations:EnableAWSServiceAccess",
      "organizations:ListAWSServiceAccessForOrganization",
      "organizations:DescribeOrganization",
      "organizations:DescribeAccount",
      "organizations:ListAccounts",
      "organizations:ListRoots",
      "cloudtrail:CreateTrail",
      "cloudtrail:UpdateTrail",
      "cloudtrail:DeleteTrail",
      "cloudtrail:DescribeTrails",
      "cloudtrail:GetTrail",
      "cloudtrail:GetTrailStatus",
      "cloudtrail:StartLogging",
      "cloudtrail:StopLogging",
      "cloudtrail:PutEventSelectors",
      "cloudtrail:GetEventSelectors",
      "cloudtrail:AddTags",
      "cloudtrail:RemoveTags",
      "cloudtrail:ListTags",
      "guardduty:CreateDetector",
      "guardduty:ListDetectors",
      "guardduty:GetDetector",
      "guardduty:EnableOrganizationAdminAccount",
      "guardduty:DisableOrganizationAdminAccount",
      "guardduty:ListOrganizationAdminAccounts",
      "securityhub:EnableOrganizationAdminAccount",
      "securityhub:DisableOrganizationAdminAccount",
      "securityhub:ListOrganizationAdminAccounts",
      "inspector2:EnableDelegatedAdminAccount",
      "inspector2:DisableDelegatedAdminAccount",
      "inspector2:ListDelegatedAdminAccounts",
      "s3:GetAccountPublicAccessBlock",
      "s3:PutAccountPublicAccessBlock",
      "iam:GetRole"
    ]
    resources = ["*"]
  }

  statement {
    sid       = "CreateSecurityServiceLinkedRolesOnly"
    effect    = "Allow"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values = [
        "cloudtrail.amazonaws.com",
        "config.amazonaws.com",
        "guardduty.amazonaws.com",
        "inspector2.amazonaws.com",
        "securityhub.amazonaws.com"
      ]
    }
  }

  statement {
    sid     = "AssumeScopedSecurityRolesInLogArchiveAndAudit"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    resources = [
      "arn:aws:iam::*:role/${var.naming_prefix}-lz-security-execution",
      "arn:aws:iam::*:role/OrganizationAccountAccessRole"
    ]
  }
}

data "aws_iam_policy_document" "security_plan_assume" {
  statement {
    sid     = "AssumeCrossAccountRolesForPlan"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    resources = [
      "arn:aws:iam::*:role/${var.naming_prefix}-lz-security-execution",
      "arn:aws:iam::*:role/OrganizationAccountAccessRole"
    ]
  }
}

# ------------------------------------------------------------------------------
# OIDC Identity Provider + Per-Layer Plan/Apply IAM Roles (Management Account)
# ------------------------------------------------------------------------------
module "bootstrap_role" {
  source = "../modules/workspace-iam-role"

  hcp_organization         = var.hcp_organization
  hcp_project              = var.hcp_project_name
  hcp_workspace_name       = local.core_layers.bootstrap.workspace
  role_name                = "${var.naming_prefix}-lz-bootstrap"
  create_oidc_provider     = true
  hcp_hostname             = var.hcp_hostname
  enable_plan_apply_split  = true
  apply_inline_policy_json = data.aws_iam_policy_document.bootstrap_apply.json
}

module "org_role" {
  source = "../modules/workspace-iam-role"

  hcp_organization           = var.hcp_organization
  hcp_project                = var.hcp_project_name
  hcp_workspace_name         = local.core_layers.org.workspace
  role_name                  = "${var.naming_prefix}-lz-org"
  create_oidc_provider       = false
  existing_oidc_provider_arn = module.bootstrap_role.oidc_provider_arn
  hcp_hostname               = var.hcp_hostname
  enable_plan_apply_split    = true
  apply_inline_policy_json   = data.aws_iam_policy_document.org_apply.json
}

module "identity_role" {
  source = "../modules/workspace-iam-role"

  hcp_organization           = var.hcp_organization
  hcp_project                = var.hcp_project_name
  hcp_workspace_name         = local.core_layers.identity.workspace
  role_name                  = "${var.naming_prefix}-lz-identity"
  create_oidc_provider       = false
  existing_oidc_provider_arn = module.bootstrap_role.oidc_provider_arn
  hcp_hostname               = var.hcp_hostname
  enable_plan_apply_split    = true
  apply_inline_policy_json   = data.aws_iam_policy_document.identity_apply.json
}

module "security_role" {
  source = "../modules/workspace-iam-role"

  hcp_organization           = var.hcp_organization
  hcp_project                = var.hcp_project_name
  hcp_workspace_name         = local.core_layers.security.workspace
  role_name                  = "${var.naming_prefix}-lz-security"
  create_oidc_provider       = false
  existing_oidc_provider_arn = module.bootstrap_role.oidc_provider_arn
  hcp_hostname               = var.hcp_hostname
  enable_plan_apply_split    = true
  plan_inline_policy_json    = data.aws_iam_policy_document.security_plan_assume.json
  apply_inline_policy_json   = data.aws_iam_policy_document.security_apply.json
}

# ------------------------------------------------------------------------------
# HCP Terraform Project & Platform Workspaces (Optional via tfe provider)
# ------------------------------------------------------------------------------
resource "tfe_project" "landing_zone" {
  count = var.manage_hcp_workspaces ? 1 : 0

  organization = var.hcp_organization
  name         = var.hcp_project_name
}

resource "tfe_workspace" "layers" {
  for_each = var.manage_hcp_workspaces ? local.all_layers : {}

  organization        = var.hcp_organization
  project_id          = tfe_project.landing_zone[0].id
  name                = each.value.workspace
  working_directory   = each.value.working_dir
  terraform_version   = "1.17.3"
  auto_apply          = false
  assessments_enabled = var.enable_hcp_drift_detection

  dynamic "vcs_repo" {
    for_each = var.vcs_github_app_installation_id != null || var.vcs_oauth_token_id != null ? [1] : []
    content {
      identifier                 = var.github_repo_identifier
      branch                     = "main"
      github_app_installation_id = var.vcs_github_app_installation_id
      oauth_token_id             = var.vcs_oauth_token_id
    }
  }
}

# Remote state sharing is NEVER enabled globally (see ADR 0002).
# Explicit named-workspace sharing: ONLY org -> identity, security (and optional networking).
resource "tfe_workspace_settings" "remote_state_sharing" {
  for_each = var.manage_hcp_workspaces ? local.all_layers : {}

  workspace_id        = tfe_workspace.layers[each.key].id
  global_remote_state = false
  remote_state_consumer_ids = each.key == "org" ? compact([
    tfe_workspace.layers["identity"].id,
    tfe_workspace.layers["security"].id,
    var.enable_networking_workspace ? tfe_workspace.layers["networking"].id : ""
  ]) : []
}

# Email alerts when a plan needs Confirm & Apply, a run errors, or an apply completes.
# Created only when notification_user_ids is set (see variables.tf). Issue #11.
resource "tfe_notification_configuration" "run_alerts" {
  for_each = var.manage_hcp_workspaces && length(var.notification_user_ids) > 0 ? local.all_layers : {}

  name             = "run-alerts-${each.key}"
  enabled          = true
  destination_type = "email"
  workspace_id     = tfe_workspace.layers[each.key].id
  email_user_ids   = var.notification_user_ids
  triggers         = ["run:needs_attention", "run:errored", "run:completed"]
}

locals {
  layer_role_map = {
    bootstrap = {
      plan_arn  = module.bootstrap_role.plan_role_arn
      apply_arn = module.bootstrap_role.deploy_role_arn
    }
    org = {
      plan_arn  = module.org_role.plan_role_arn
      apply_arn = module.org_role.deploy_role_arn
    }
    identity = {
      plan_arn  = module.identity_role.plan_role_arn
      apply_arn = module.identity_role.deploy_role_arn
    }
    security = {
      plan_arn  = module.security_role.plan_role_arn
      apply_arn = module.security_role.deploy_role_arn
    }
  }
}

resource "tfe_variable" "aws_oidc_auth" {
  for_each = var.manage_hcp_workspaces ? local.layer_role_map : {}

  workspace_id = tfe_workspace.layers[each.key].id
  key          = "TFC_AWS_PROVIDER_AUTH"
  value        = "true"
  category     = "env"
  description  = "Enable HCP Terraform OIDC dynamic credentials for AWS."
}

resource "tfe_variable" "aws_plan_role" {
  for_each = var.manage_hcp_workspaces ? local.layer_role_map : {}

  workspace_id = tfe_workspace.layers[each.key].id
  key          = "TFC_AWS_PLAN_ROLE_ARN"
  value        = each.value.plan_arn
  category     = "env"
  description  = "Read-only IAM role assumed during speculative and pre-apply plans."
}

resource "tfe_variable" "aws_apply_role" {
  for_each = var.manage_hcp_workspaces ? local.layer_role_map : {}

  workspace_id = tfe_workspace.layers[each.key].id
  key          = "TFC_AWS_APPLY_ROLE_ARN"
  value        = each.value.apply_arn
  category     = "env"
  description  = "Least-privilege IAM role assumed during Terraform apply."
}

resource "tfe_variable" "aws_region" {
  for_each = var.manage_hcp_workspaces ? local.all_layers : {}

  workspace_id = tfe_workspace.layers[each.key].id
  key          = "AWS_REGION"
  value        = var.primary_region
  category     = "env"
  description  = "Primary AWS region for platform layer."
}
