# ==============================================================================
# Platform Root: Per-Account Workload Baseline
# ==============================================================================
# Reusable platform-owned Terraform root applied once per vended workload
# project via an isolated HCP Terraform workspace tagged `lz-workload-baseline`.
#
# When `var.apply_inline_policy_json` is omitted, the workload's HCP apply role
# receives only read access to its own account-local SSM Parameter Store prefix
# so workspace OIDC wiring can be verified before any application runtime IAM
# policy is reviewed and approved.

data "aws_iam_policy_document" "placeholder_apply" {
  statement {
    sid    = "ReadOwnWorkloadSSMParameters"
    effect = "Allow"
    actions = [
      "ssm:GetParameter",
      "ssm:GetParameters"
    ]
    resources = [
      "arn:aws:ssm:${local.selected_region}:${var.expected_account_id}:parameter/${var.naming_prefix}/repos/${var.repo}/${var.environment}/*"
    ]
  }
}

module "baseline" {
  source = "../modules/workload-account-baseline"

  naming_prefix                         = var.naming_prefix
  repo                                  = var.repo
  environment                           = var.environment
  owner                                 = var.owner
  cost_centre                           = var.cost_centre
  data_classification                   = var.data_classification
  selected_region                       = local.selected_region
  primary_region                        = local.selected_region
  shared_vpc_id                         = var.shared_vpc_id
  expected_account_id                   = var.expected_account_id
  hcp_organization                      = var.hcp_organization
  hcp_project                           = var.hcp_project
  hcp_workspace_name                    = var.hcp_workspace_name
  hcp_hostname                          = var.hcp_hostname
  create_hcp_oidc_provider              = var.create_hcp_oidc_provider
  existing_hcp_oidc_provider_arn        = var.existing_hcp_oidc_provider_arn
  enable_plan_apply_split               = var.enable_plan_apply_split
  apply_managed_policy_arns             = var.apply_managed_policy_arns
  apply_inline_policy_json              = coalesce(var.apply_inline_policy_json, data.aws_iam_policy_document.placeholder_apply.json)
  plan_managed_policy_arns              = var.plan_managed_policy_arns
  plan_inline_policy_json               = var.plan_inline_policy_json
  permissions_boundary_arn              = var.permissions_boundary_arn
  create_permissions_boundary           = var.create_permissions_boundary
  iam_profiles                          = var.iam_profiles
  enable_github_oidc                    = var.enable_github_oidc
  create_github_oidc_provider           = var.create_github_oidc_provider
  existing_github_oidc_provider_arn     = var.existing_github_oidc_provider_arn
  github_org                            = var.github_org
  github_sub_claim_prefix               = var.github_sub_claim_prefix
  github_environment                    = var.github_environment
  github_deploy_managed_policy_arns     = var.github_deploy_managed_policy_arns
  github_deploy_inline_policy_json      = var.github_deploy_inline_policy_json
  enable_s3_account_public_access_block = var.enable_s3_account_public_access_block
  extra_tags                            = var.extra_tags
}
