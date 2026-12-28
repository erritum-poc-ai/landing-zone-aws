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
  # Only actions without resource-level authorization remain on "*".
  statement {
    sid    = "ManageGlobalOrganizationSettings"
    effect = "Allow"
    actions = [
      "organizations:CreateOrganization",
      "organizations:DescribeOrganization",
      "organizations:EnableAllFeatures",
      "organizations:ListRoots",
      "organizations:CreateAccount",
      "organizations:DescribeCreateAccountStatus",
      "organizations:ListAccounts",
      "organizations:ListPolicies",
      "organizations:EnableAWSServiceAccess",
      "organizations:DisableAWSServiceAccess",
      "organizations:ListAWSServiceAccessForOrganization",
      "ce:ListCostAllocationTags",
      "ce:UpdateCostAllocationTagsStatus"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManageOrganizationResources"
    effect = "Allow"
    actions = [
      "organizations:EnablePolicyType",
      "organizations:DisablePolicyType",
      "organizations:CreateOrganizationalUnit",
      "organizations:ListOrganizationalUnitsForParent",
      "organizations:ListAccountsForParent",
      "organizations:ListChildren",
      "organizations:UpdateOrganizationalUnit",
      "organizations:DeleteOrganizationalUnit",
      "organizations:DescribeOrganizationalUnit",
      "organizations:DescribeAccount",
      "organizations:ListParents",
      "organizations:MoveAccount",
      "organizations:ListPoliciesForTarget",
      "organizations:CreatePolicy",
      "organizations:UpdatePolicy",
      "organizations:DeletePolicy",
      "organizations:DescribePolicy",
      "organizations:ListTargetsForPolicy",
      "organizations:AttachPolicy",
      "organizations:DetachPolicy",
      "organizations:TagResource",
      "organizations:UntagResource",
      "organizations:ListTagsForResource"
    ]
    resources = [
      "arn:aws:organizations::${var.aws_management_account_id}:account/o-*/*",
      "arn:aws:organizations::${var.aws_management_account_id}:ou/o-*/ou-*",
      "arn:aws:organizations::${var.aws_management_account_id}:root/o-*/r-*",
      "arn:aws:organizations::${var.aws_management_account_id}:policy/o-*/*/p-*"
    ]
  }

  statement {
    sid    = "ManageAccountRegions"
    effect = "Allow"
    actions = [
      "account:EnableRegion",
      "account:DisableRegion",
      "account:GetRegionOptStatus"
    ]
    resources = [
      "arn:aws:account::${var.aws_management_account_id}:account",
      "arn:aws:account::${var.aws_management_account_id}:account/o-*/*"
    ]
  }

  # Budgets authorizes create, delete and describe APIs through ModifyBudget and ViewBudget.
  statement {
    sid    = "ManageBudgets"
    effect = "Allow"
    actions = [
      "budgets:ModifyBudget",
      "budgets:ViewBudget",
      "budgets:TagResource",
      "budgets:UntagResource",
      "budgets:ListTagsForResource"
    ]
    resources = [
      "arn:aws:budgets::${var.aws_management_account_id}:budget/*"
    ]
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
      "arn:aws:ssm:${local.selected_region}:${var.aws_management_account_id}:parameter/${var.naming_prefix}/repos/*"
    ]
  }

  # DescribeParameters does not support parameter ARN resource scoping. It returns
  # metadata, not parameter values; limit the call to the selected Region.
  statement {
    sid       = "DescribeSSMParameterMetadata"
    effect    = "Allow"
    actions   = ["ssm:DescribeParameters"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [local.selected_region]
    }
  }
}

data "aws_iam_policy_document" "identity_apply" {
  # Only actions without resource-level authorization remain on "*".
  statement {
    sid    = "DiscoverIdentityCenter"
    effect = "Allow"
    actions = [
      "sso:ListInstances",
      "organizations:ListAccounts",
      "organizations:DescribeOrganization"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManagePermissionSetsAndAssignments"
    effect = "Allow"
    actions = [
      "sso:CreatePermissionSet",
      "sso:UpdatePermissionSet",
      "sso:DeletePermissionSet",
      "sso:DescribePermissionSet",
      "sso:AttachManagedPolicyToPermissionSet",
      "sso:DetachManagedPolicyFromPermissionSet",
      "sso:ListManagedPoliciesInPermissionSet",
      "sso:PutInlinePolicyToPermissionSet",
      "sso:GetInlinePolicyForPermissionSet",
      "sso:DeleteInlinePolicyFromPermissionSet",
      "sso:ListPermissionSets",
      "sso:DescribeAccountAssignmentCreationStatus",
      "sso:DescribeAccountAssignmentDeletionStatus",
      "sso:CreateAccountAssignment",
      "sso:DeleteAccountAssignment",
      "sso:ListAccountAssignments",
      "sso:TagResource",
      "sso:UntagResource",
      "sso:ListTagsForResource"
    ]
    resources = [
      "arn:aws:sso:::instance/ssoins-*",
      "arn:aws:sso:::instance/ins-*",
      "arn:aws:sso:::permissionSet/ins-*/ps-*",
      "arn:aws:sso:::permissionSet/ssoins-*/ps-*",
      "arn:aws:sso:::account/*"
    ]
  }

  statement {
    sid    = "ManageIdentityStoreGroups"
    effect = "Allow"
    actions = [
      "identitystore:CreateGroup",
      "identitystore:DeleteGroup",
      "identitystore:DescribeGroup",
      "identitystore:UpdateGroup",
      "identitystore:ListGroups"
    ]
    resources = [
      "arn:aws:identitystore::${var.aws_management_account_id}:identitystore/*",
      "arn:aws:identitystore:::group/*"
    ]
  }
}

data "aws_iam_policy_document" "security_apply" {
  # Only actions without resource-level authorization remain on "*".
  statement {
    sid    = "DelegateOrganizationAccounts"
    effect = "Allow"
    actions = [
      "organizations:RegisterDelegatedAdministrator",
      "organizations:DeregisterDelegatedAdministrator",
      "organizations:DescribeAccount"
    ]
    resources = [
      "arn:aws:organizations::${var.aws_management_account_id}:account/o-*/*"
    ]
  }

  statement {
    sid    = "ManageGlobalSecuritySettings"
    effect = "Allow"
    actions = [
      "organizations:ListDelegatedAdministrators",
      "organizations:EnableAWSServiceAccess",
      "organizations:ListAWSServiceAccessForOrganization",
      "organizations:DescribeOrganization",
      "organizations:ListAccounts",
      "organizations:ListRoots",
      "cloudtrail:DescribeTrails",
      "guardduty:CreateDetector",
      "guardduty:ListDetectors",
      "guardduty:EnableOrganizationAdminAccount",
      "guardduty:DisableOrganizationAdminAccount",
      "guardduty:ListOrganizationAdminAccounts",
      "inspector2:EnableDelegatedAdminAccount",
      "inspector2:DisableDelegatedAdminAccount",
      "inspector2:ListDelegatedAdminAccounts",
      "s3:GetAccountPublicAccessBlock",
      "s3:PutAccountPublicAccessBlock"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManageTrailDeliveryTopic"
    effect = "Allow"
    actions = [
      "sns:CreateTopic",
      "sns:DeleteTopic",
      "sns:GetTopicAttributes",
      "sns:SetTopicAttributes",
      "sns:ListTagsForResource",
      "sns:TagResource",
      "sns:UntagResource"
    ]
    resources = [
      "arn:aws:sns:${local.selected_region}:${var.aws_management_account_id}:${var.naming_prefix}-org-trail-delivery"
    ]
  }

  statement {
    sid    = "ManageOrganizationTrail"
    effect = "Allow"
    actions = [
      "cloudtrail:CreateTrail",
      "cloudtrail:UpdateTrail",
      "cloudtrail:DeleteTrail",
      "cloudtrail:GetTrail",
      "cloudtrail:GetTrailStatus",
      "cloudtrail:StartLogging",
      "cloudtrail:StopLogging",
      "cloudtrail:PutEventSelectors",
      "cloudtrail:GetEventSelectors",
      "cloudtrail:AddTags",
      "cloudtrail:RemoveTags",
      "cloudtrail:ListTags"
    ]
    resources = [
      "arn:aws:cloudtrail:${local.selected_region}:${var.aws_management_account_id}:trail/${var.naming_prefix}-org-trail"
    ]
  }

  statement {
    sid    = "ReadGuardDutyDetectors"
    effect = "Allow"
    actions = [
      "guardduty:GetDetector"
    ]
    resources = [
      "arn:aws:guardduty:${local.selected_region}:${var.aws_management_account_id}:detector/*"
    ]
  }

  statement {
    sid    = "ManageSecurityHubDelegation"
    effect = "Allow"
    actions = [
      "securityhub:EnableOrganizationAdminAccount",
      "securityhub:DisableOrganizationAdminAccount",
      "securityhub:ListOrganizationAdminAccounts"
    ]
    resources = [
      "arn:aws:securityhub:${local.selected_region}:${var.aws_management_account_id}:hub/default"
    ]
  }

  statement {
    sid    = "ReadManagementRoles"
    effect = "Allow"
    actions = [
      "iam:GetRole"
    ]
    resources = [
      "arn:aws:iam::${var.aws_management_account_id}:role/*"
    ]
  }

  statement {
    sid       = "CreateSecurityServiceLinkedRolesOnly"
    effect    = "Allow"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${var.aws_management_account_id}:role/aws-service-role/*/AWSServiceRoleFor*"]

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
  value        = local.selected_region
  category     = "env"
  description  = "Primary AWS region for platform layer."
}
