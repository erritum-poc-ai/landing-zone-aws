# ==============================================================================
# Platform-Owned Workload Baseline Workspaces & Scoped AssumeRole OIDC Roles
# ==============================================================================
# Provisions isolated HCP Terraform workspaces (working_directory =
# "terraform/workload-baseline") in the platform `landing-zone-aws` HCP project
# alongside Management Account OIDC roles whose ONLY permission is
# `sts:AssumeRole` into the single verified target workload project's baseline
# role. Defaults to zero resources (`var.workload_baseline_workspaces = {}`).

locals {
  managed_workload_baselines = var.manage_hcp_workspaces ? var.workload_baseline_workspaces : {}
}

data "aws_iam_policy_document" "workload_baseline_assume" {
  for_each = var.workload_baseline_workspaces

  statement {
    sid     = "AssumeTargetWorkloadBaselineRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    resources = [
      "arn:aws:iam::${try(var.workload_baseline_account_ids[each.key], "000000000000")}:role/${each.value.assume_role_name}"
    ]
  }
}

module "workload_baseline_role" {
  for_each = var.workload_baseline_workspaces
  source   = "../modules/workspace-iam-role"

  hcp_organization           = var.hcp_organization
  hcp_project                = var.hcp_project_name
  hcp_workspace_name         = "${var.naming_prefix}-lz-baseline-${each.key}"
  role_name                  = "${var.naming_prefix}-lz-bl-${each.key}"
  create_oidc_provider       = false
  existing_oidc_provider_arn = module.bootstrap_role.oidc_provider_arn
  hcp_hostname               = var.hcp_hostname
  enable_plan_apply_split    = true
  # Withhold Management Account ReadOnlyAccess; these roles only assume the target workload role.
  plan_managed_policy_arns = []
  plan_inline_policy_json  = data.aws_iam_policy_document.workload_baseline_assume[each.key].json
  apply_inline_policy_json = data.aws_iam_policy_document.workload_baseline_assume[each.key].json
}

resource "tfe_workspace" "workload_baselines" {
  for_each = local.managed_workload_baselines

  organization        = var.hcp_organization
  project_id          = tfe_project.landing_zone[0].id
  name                = "${var.naming_prefix}-lz-baseline-${each.key}"
  description         = "Platform-managed account baseline for ${var.github_org}/${each.value.repo} (${each.value.environment})."
  working_directory   = "terraform/workload-baseline"
  terraform_version   = "1.17.3"
  auto_apply          = false
  assessments_enabled = var.enable_hcp_drift_detection
  tag_names           = ["lz-workload-baseline"]
  trigger_patterns    = each.value.vcs_enabled ? ["terraform/workload-baseline/**", "terraform/modules/workload-account-baseline/**", "terraform/modules/workspace-iam-role/**", "policies/region-boundary.json"] : null

  dynamic "vcs_repo" {
    for_each = each.value.vcs_enabled ? [1] : []
    content {
      identifier                 = var.github_repo_identifier
      branch                     = each.value.vcs_branch
      github_app_installation_id = var.vcs_github_app_installation_id
      oauth_token_id             = var.vcs_oauth_token_id
    }
  }

  lifecycle {
    precondition {
      condition     = contains(keys(var.workload_baseline_account_ids), each.key)
      error_message = "Every key in workload_baseline_workspaces must have a matching 12-digit account ID in workload_baseline_account_ids."
    }

    precondition {
      condition     = !each.value.vcs_enabled || var.vcs_github_app_installation_id != null || var.vcs_oauth_token_id != null
      error_message = "Configure vcs_github_app_installation_id or vcs_oauth_token_id before enabling VCS on baseline workspace ${each.key}."
    }
  }
}

resource "tfe_workspace_settings" "workload_baselines" {
  for_each = local.managed_workload_baselines

  workspace_id              = tfe_workspace.workload_baselines[each.key].id
  execution_mode            = "remote"
  global_remote_state       = false
  remote_state_consumer_ids = []
}

resource "tfe_variable" "workload_baseline_aws_oidc_auth" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "TFC_AWS_PROVIDER_AUTH"
  value        = "true"
  category     = "env"
  description  = "Enable HCP Terraform OIDC dynamic credentials for AWS."
}

resource "tfe_variable" "workload_baseline_aws_region" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "AWS_REGION"
  value        = local.selected_region
  category     = "env"
  description  = "Approved selected AWS Region for the workload baseline workspace."
}

resource "tfe_variable" "workload_baseline_aws_plan_role" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "TFC_AWS_PLAN_ROLE_ARN"
  value        = module.workload_baseline_role[each.key].plan_role_arn
  category     = "env"
  description  = "Management Account OIDC role assumed during baseline plan to reach only the target workload account."
}

resource "tfe_variable" "workload_baseline_aws_apply_role" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "TFC_AWS_APPLY_ROLE_ARN"
  value        = module.workload_baseline_role[each.key].deploy_role_arn
  category     = "env"
  description  = "Management Account OIDC role assumed during baseline apply to reach only the target workload account."
}

resource "tfe_variable" "workload_baseline_expected_account_id" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "expected_account_id"
  value_wo     = var.workload_baseline_account_ids[each.key]
  category     = "terraform"
  sensitive    = true
  description  = "Verified 12-digit target workload account ID for provider allowed_account_ids and assume_role."
}

resource "tfe_variable" "workload_baseline_repo" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "repo"
  value        = each.value.repo
  category     = "terraform"
  description  = "GitHub repository slug for the workload baseline."
}

resource "tfe_variable" "workload_baseline_environment" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "environment"
  value        = each.value.environment
  category     = "terraform"
  description  = "Target environment for the workload baseline."
}

resource "tfe_variable" "workload_baseline_owner" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "owner"
  value        = each.value.owner
  category     = "terraform"
  description  = "Owning GitHub team for mandatory baseline resource tags."
}

resource "tfe_variable" "workload_baseline_cost_centre" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "cost_centre"
  value        = each.value.cost_centre
  category     = "terraform"
  description  = "FinOps cost-centre tag for mandatory baseline resource tags."
}

resource "tfe_variable" "workload_baseline_data_classification" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "data_classification"
  value        = each.value.data_classification
  category     = "terraform"
  description  = "Data classification tier for mandatory baseline resource tags."
}

resource "tfe_variable" "workload_baseline_assume_role_name" {
  for_each = local.managed_workload_baselines

  workspace_id = tfe_workspace.workload_baselines[each.key].id
  key          = "assume_role_name"
  value        = each.value.assume_role_name
  category     = "terraform"
  description  = "Cross-account IAM role name assumed inside the target workload account."
}
