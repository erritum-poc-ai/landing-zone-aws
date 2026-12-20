# ==============================================================================
# Workload Account Baseline Module
# ==============================================================================
# Applied inside a vended workload member account to establish:
#   1. HCP Terraform OIDC provider + scoped workspace deploy/plan IAM roles.
#   2. Optional GitHub Actions OIDC provider + environment-pinned artifact-deploy role.
#   3. S3 account-level Public Access Block (all 4 flags true).
#   4. Account-local SSM Parameter Store entries under /<prefix>/repos/<repo>/<env>/*
#      so app workspaces consume platform metadata locally without cross-account reads
#      against the AWS Management Account.

data "aws_caller_identity" "current" {}

data "aws_region" "current" {
  lifecycle {
    postcondition {
      condition     = self.region == var.primary_region
      error_message = "The AWS provider Region must match the approved selected_region."
    }
  }
}

locals {
  workspace_name  = coalesce(var.hcp_workspace_name, "${var.repo}-${var.environment}")
  github_env_name = coalesce(var.github_environment, var.environment)
  ssm_prefix      = "/${var.naming_prefix}/repos/${var.repo}/${var.environment}"

  mandatory_tags = merge(
    {
      org                 = "erritum-poc-ai"
      repo                = var.repo
      owner               = var.owner
      environment         = var.environment
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = var.data_classification
    },
    var.extra_tags
  )

  github_oidc_provider_arn = var.enable_github_oidc ? (
    var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : var.existing_github_oidc_provider_arn
  ) : null
}

check "expected_account_matches_caller" {
  assert {
    condition     = var.expected_account_id == null || data.aws_caller_identity.current.account_id == var.expected_account_id
    error_message = "Authenticated AWS account does not match expected_account_id for ${var.repo} (${var.environment})."
  }
}

# ------------------------------------------------------------------------------
# 1. HCP Terraform OIDC Provider & Scoped Workspace IAM Role(s)
# ------------------------------------------------------------------------------
module "hcp_workspace_role" {
  source = "../workspace-iam-role"

  hcp_organization           = var.hcp_organization
  hcp_project                = var.hcp_project
  hcp_workspace_name         = local.workspace_name
  role_name                  = "${var.naming_prefix}-${var.repo}-${var.environment}-hcp-deploy"
  create_oidc_provider       = var.create_hcp_oidc_provider
  existing_oidc_provider_arn = var.existing_hcp_oidc_provider_arn
  hcp_hostname               = var.hcp_hostname
  enable_plan_apply_split    = var.enable_plan_apply_split
  apply_managed_policy_arns  = var.apply_managed_policy_arns
  apply_inline_policy_json   = var.apply_inline_policy_json
  plan_managed_policy_arns   = var.plan_managed_policy_arns
  plan_inline_policy_json    = var.plan_inline_policy_json
  permissions_boundary_arn   = local.effective_boundary_arn
  tags                       = local.mandatory_tags
}

# ------------------------------------------------------------------------------
# 2. Optional GitHub Actions OIDC Provider & Artifact-Deploy Role
# ------------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  count = var.enable_github_oidc && var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  tags = local.mandatory_tags
}

data "aws_iam_policy_document" "github_deploy_trust" {
  count = var.enable_github_oidc ? 1 : 0

  statement {
    sid     = "AllowGitHubActionsOIDCForSingleRepoEnvironment"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${coalesce(var.github_sub_claim_prefix, "repo:${var.github_org}/${var.repo}")}:environment:${local.github_env_name}"]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  count = var.enable_github_oidc ? 1 : 0

  name                 = "${var.naming_prefix}-${var.repo}-${var.environment}-gha-deploy"
  path                 = "/${var.naming_prefix}/github-actions/"
  description          = "GitHub Actions OIDC artifact-deploy role pinned to ${var.github_org}/${var.repo} environment ${local.github_env_name}."
  assume_role_policy   = data.aws_iam_policy_document.github_deploy_trust[0].json
  max_session_duration = 3600
  permissions_boundary = local.effective_boundary_arn

  tags = local.mandatory_tags

  lifecycle {
    precondition {
      condition     = var.create_github_oidc_provider || var.existing_github_oidc_provider_arn != null
      error_message = "Set existing_github_oidc_provider_arn when enable_github_oidc is true and create_github_oidc_provider is false."
    }
  }
}

resource "aws_iam_role_policy_attachment" "github_deploy_managed" {
  for_each = var.enable_github_oidc ? toset(var.github_deploy_managed_policy_arns) : toset([])

  role       = aws_iam_role.github_deploy[0].name
  policy_arn = each.value
}

resource "aws_iam_role_policy" "github_deploy_inline" {
  count = var.enable_github_oidc && var.github_deploy_inline_policy_json != null ? 1 : 0

  name   = "${aws_iam_role.github_deploy[0].name}-inline"
  role   = aws_iam_role.github_deploy[0].id
  policy = var.github_deploy_inline_policy_json
}

# ------------------------------------------------------------------------------
# 3. Account-Level S3 Public Access Block
# ------------------------------------------------------------------------------
resource "aws_s3_account_public_access_block" "this" {
  count = var.enable_s3_account_public_access_block ? 1 : 0

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ------------------------------------------------------------------------------
# 4. Account-Local SSM Parameter Store Publication
# ------------------------------------------------------------------------------
locals {
  base_ssm_params = {
    account_id = {
      name  = "${local.ssm_prefix}/account_id"
      value = data.aws_caller_identity.current.account_id
      desc  = "AWS account ID for ${var.repo} (${var.environment})."
    }
    deploy_role_arn = {
      name  = "${local.ssm_prefix}/deploy_role_arn"
      value = module.hcp_workspace_role.deploy_role_arn
      desc  = "HCP Terraform OIDC deploy/apply role ARN for ${var.repo} (${var.environment})."
    }
    primary_region = {
      name  = "${local.ssm_prefix}/primary_region"
      value = data.aws_region.current.region
      desc  = "Primary AWS region for ${var.repo} (${var.environment})."
    }
    shared_vpc_id = {
      name  = "${local.ssm_prefix}/shared_vpc_id"
      value = var.shared_vpc_id
      desc  = "Shared VPC ID for ${var.repo} (${var.environment}) — 'none' in Phase 1."
    }
  }

  plan_role_ssm_param = var.enable_plan_apply_split ? {
    plan_role_arn = {
      name  = "${local.ssm_prefix}/plan_role_arn"
      value = module.hcp_workspace_role.plan_role_arn
      desc  = "HCP Terraform read-only OIDC plan role ARN for ${var.repo} (${var.environment})."
    }
  } : {}

  github_role_ssm_param = var.enable_github_oidc ? {
    github_deploy_role_arn = {
      name  = "${local.ssm_prefix}/github_deploy_role_arn"
      value = aws_iam_role.github_deploy[0].arn
      desc  = "GitHub Actions OIDC artifact-deploy role ARN for ${var.repo} (${var.environment})."
    }
  } : {}

  ssm_params = merge(local.base_ssm_params, local.plan_role_ssm_param, local.github_role_ssm_param)
}

resource "aws_ssm_parameter" "workload_context" {
  # checkov:skip=CKV2_AWS_34:Parameters store non-secret routing metadata (account ID, role ARNs, primary region, shared VPC ID) — never credentials.
  for_each = local.ssm_params

  name        = each.value.name
  description = each.value.desc
  type        = "String"
  value       = each.value.value

  tags = local.mandatory_tags

  lifecycle {
    precondition {
      condition     = var.environment != "prod" || var.enable_plan_apply_split
      error_message = "Production workload accounts must enable split plan/apply OIDC roles (enable_plan_apply_split = true)."
    }
  }
}
