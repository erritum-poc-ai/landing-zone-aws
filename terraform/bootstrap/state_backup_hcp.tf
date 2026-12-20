# Stage only the HCP control-plane objects. This never creates a team token,
# stores state contents or deploys an AWS resource. See issue #28.
locals {
  backup_existing_workspaces = toset([
    "erritum-lz-bootstrap",
    "erritum-lz-org",
    "erritum-lz-identity",
    "erritum-lz-security",
    "erritum-lz-posture",
    "erritum-lz-posture-management-reader",
    "erritum-lz-posture-archive-reader",
  ])
}

data "tfe_workspace" "backup_source" {
  for_each     = var.manage_hcp_workspaces ? local.backup_existing_workspaces : toset([])
  organization = var.hcp_organization
  name         = each.key
}

resource "tfe_workspace" "state_backup" {
  count                  = var.manage_hcp_workspaces ? 1 : 0
  organization           = var.hcp_organization
  project_id             = tfe_project.landing_zone[0].id
  name                   = "erritum-lz-state-backup"
  description            = "Independent encrypted HCP state snapshots; deployment is separately reviewed."
  working_directory      = "terraform/operations/state-backup"
  terraform_version      = "1.17.3"
  auto_apply             = false
  auto_apply_run_trigger = false
  queue_all_runs         = false
  trigger_patterns       = var.state_backup_vcs_enabled ? ["terraform/operations/state-backup/**", "scripts/state_backup.py"] : null

  dynamic "vcs_repo" {
    for_each = var.state_backup_vcs_enabled ? [1] : []
    content {
      identifier                 = var.github_repo_identifier
      branch                     = "main"
      github_app_installation_id = var.vcs_github_app_installation_id
      oauth_token_id             = var.vcs_oauth_token_id
    }
  }

  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = !var.state_backup_vcs_enabled || var.vcs_github_app_installation_id != null || var.vcs_oauth_token_id != null
      error_message = "Configure a GitHub App installation or OAuth connection before connecting the backup workspace."
    }
  }
}

resource "tfe_workspace_settings" "state_backup" {
  count                     = var.manage_hcp_workspaces ? 1 : 0
  workspace_id              = tfe_workspace.state_backup[0].id
  execution_mode            = "remote"
  global_remote_state       = false
  remote_state_consumer_ids = []
}

resource "tfe_team" "state_backup_reader" {
  count                         = var.manage_hcp_workspaces ? 1 : 0
  name                          = "state-backup-readers"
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

  lifecycle {
    prevent_destroy = true
  }
}

locals {
  backup_read_workspace_ids = var.manage_hcp_workspaces ? merge(
    { for name, workspace in data.tfe_workspace.backup_source : name => workspace.id },
    { "erritum-lz-state-backup" = tfe_workspace.state_backup[0].id },
    var.enable_cloudflare_workspace ? { "${var.naming_prefix}-lz-cloudflare" = tfe_workspace.cloudflare[0].id } : {},
    { for name, workspace in tfe_workspace.workloads : name => workspace.id },
    { for name, workspace in tfe_workspace.workload_baselines : "${var.naming_prefix}-lz-baseline-${name}" => workspace.id }
  ) : {}
}

resource "tfe_team_access" "state_backup_reader" {
  for_each     = local.backup_read_workspace_ids
  team_id      = tfe_team.state_backup_reader[0].id
  workspace_id = each.value

  # HCP custom access requires runs=read; plan, apply, variable and state-write
  # privileges are explicitly withheld. Team membership and tokens are external.
  permissions {
    runs              = "read"
    variables         = "none"
    state_versions    = "read"
    sentinel_mocks    = "none"
    workspace_locking = false
    run_tasks         = false
    policy_overrides  = false
  }

  lifecycle {
    precondition {
      condition     = length(distinct(values(local.backup_read_workspace_ids))) == length(local.backup_read_workspace_ids)
      error_message = "Each backup workspace name must resolve to a distinct workspace ID."
    }
  }
}
