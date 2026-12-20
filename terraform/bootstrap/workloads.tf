# ==============================================================================
# Application Workload HCP Project & Workspace Vending (Phase 0 Foundation)
# ==============================================================================
# Groups all onboarded application workspaces under a dedicated HCP project
# (`erritum-workloads`) separate from `landing-zone-aws` so cloud-residency
# policies (`allowed-regions`) scope cleanly to AWS workloads without blocking
# `erritum-lz-identity`.
#
# Defaults to zero resources (`var.workload_workspaces = {}` and
# `var.create_workloads_project = false`) until Wave 1 onboarding begins.

locals {
  provision_workloads_project = var.manage_hcp_workspaces && (var.create_workloads_project || length(var.workload_workspaces) > 0)
  managed_workload_workspaces = var.manage_hcp_workspaces ? var.workload_workspaces : {}

  split_role_workloads = {
    for k, v in local.managed_workload_workspaces : k => v
    if v.plan_role_arn != null
  }

  single_role_workloads = {
    for k, v in local.managed_workload_workspaces : k => v
    if v.plan_role_arn == null
  }

  ci_team_workloads = {
    for k, v in local.managed_workload_workspaces : k => v
    if v.create_ci_team
  }
}

resource "tfe_project" "workloads" {
  count = local.provision_workloads_project ? 1 : 0

  organization = var.hcp_organization
  name         = var.hcp_workloads_project_name
}

resource "tfe_workspace" "workloads" {
  for_each = local.managed_workload_workspaces

  organization        = var.hcp_organization
  project_id          = tfe_project.workloads[0].id
  name                = each.key
  description         = "Workload infrastructure workspace for ${var.github_org}/${each.value.repo} (${each.value.environment})."
  working_directory   = each.value.working_directory
  terraform_version   = "1.17.3"
  auto_apply          = each.value.environment == "prod" ? false : each.value.auto_apply
  assessments_enabled = var.enable_hcp_drift_detection

  dynamic "vcs_repo" {
    for_each = each.value.vcs_enabled ? [1] : []
    content {
      identifier                 = "${var.github_org}/${each.value.repo}"
      branch                     = each.value.vcs_branch
      github_app_installation_id = var.vcs_github_app_installation_id
      oauth_token_id             = var.vcs_oauth_token_id
    }
  }

  lifecycle {
    precondition {
      condition     = !each.value.vcs_enabled || var.vcs_github_app_installation_id != null || var.vcs_oauth_token_id != null
      error_message = "Configure vcs_github_app_installation_id or vcs_oauth_token_id before enabling VCS on workload workspace ${each.key}."
    }
  }
}

# ADR 0002: Global remote state sharing is strictly OFF on every workload workspace.
resource "tfe_workspace_settings" "workloads" {
  for_each = local.managed_workload_workspaces

  workspace_id              = tfe_workspace.workloads[each.key].id
  execution_mode            = "remote"
  global_remote_state       = false
  remote_state_consumer_ids = []
}

resource "tfe_variable" "workload_aws_oidc_auth" {
  for_each = local.managed_workload_workspaces

  workspace_id = tfe_workspace.workloads[each.key].id
  key          = "TFC_AWS_PROVIDER_AUTH"
  value        = "true"
  category     = "env"
  description  = "Enable HCP Terraform OIDC dynamic credentials for AWS."
}

resource "tfe_variable" "workload_aws_region" {
  for_each = local.managed_workload_workspaces

  workspace_id = tfe_workspace.workloads[each.key].id
  key          = "AWS_REGION"
  value        = local.selected_region
  category     = "env"
  description  = "Approved selected AWS Region for the workload workspace."
}

resource "tfe_variable" "workload_aws_plan_role" {
  for_each = local.split_role_workloads

  workspace_id = tfe_workspace.workloads[each.key].id
  key          = "TFC_AWS_PLAN_ROLE_ARN"
  value        = each.value.plan_role_arn
  category     = "env"
  description  = "Read-only IAM role assumed during speculative and pre-apply plans."
}

resource "tfe_variable" "workload_aws_apply_role" {
  for_each = local.split_role_workloads

  workspace_id = tfe_workspace.workloads[each.key].id
  key          = "TFC_AWS_APPLY_ROLE_ARN"
  value        = each.value.apply_role_arn
  category     = "env"
  description  = "Least-privilege IAM role assumed during Terraform apply."
}

resource "tfe_variable" "workload_aws_run_role" {
  for_each = local.single_role_workloads

  workspace_id = tfe_workspace.workloads[each.key].id
  key          = "TFC_AWS_RUN_ROLE_ARN"
  value        = each.value.apply_role_arn
  category     = "env"
  description  = "Scoped non-prod IAM role assumed during Terraform plan and apply."
}

# ADR 0007 (Path 3A): Dedicated per-workspace HCP Team for GitHub Actions API-driven runs.
# Grants apply permission strictly to the single target workspace and zero access to
# platform or other teams' workspaces. Team tokens are generated outside Terraform with
# finite expiry (<= 90 days) and stored in the app repo's GitHub Environment.
resource "tfe_team" "workload_ci" {
  for_each = local.ci_team_workloads

  name                          = "team-${each.key}-ci"
  organization                  = var.hcp_organization
  visibility                    = "secret"
  allow_member_token_management = false

  organization_access {
    manage_workspaces          = false
    manage_projects            = false
    manage_teams               = false
    manage_membership          = false
    manage_organization_access = false
    read_workspaces            = false
    read_projects              = false
  }
}

resource "tfe_team_access" "workload_ci" {
  for_each = local.ci_team_workloads

  team_id      = tfe_team.workload_ci[each.key].id
  workspace_id = tfe_workspace.workloads[each.key].id

  permissions {
    runs              = "apply"
    variables         = "none"
    state_versions    = "read-outputs"
    sentinel_mocks    = "none"
    workspace_locking = false
    run_tasks         = false
  }
}
