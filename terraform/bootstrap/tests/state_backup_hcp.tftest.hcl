mock_provider "aws" {
  override_during = plan
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
}

mock_provider "tfe" {
  override_during = plan
  mock_data "tfe_workspace" {
    defaults = { id = "ws-1111111111111111" }
  }
  mock_resource "tfe_workspace" {
    defaults = { id = "ws-2222222222222222" }
  }
  mock_resource "tfe_team" {
    defaults = { id = "team-3333333333333333" }
  }
  mock_resource "tfe_project" {
    defaults = { id = "prj-4444444444444444" }
  }
}

override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-bootstrap"]
  values = { id = "ws-1111111111111111" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-org"]
  values = { id = "ws-1111111111111112" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-identity"]
  values = { id = "ws-1111111111111113" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-security"]
  values = { id = "ws-1111111111111114" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-posture"]
  values = { id = "ws-1111111111111115" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-posture-management-reader"]
  values = { id = "ws-1111111111111116" }
}
override_data {
  target = data.tfe_workspace.backup_source["erritum-lz-posture-archive-reader"]
  values = { id = "ws-1111111111111117" }
}

variables {
  aws_management_account_id = "111111111111"
  manage_hcp_workspaces     = true
}

run "state_backup_control_plane_is_staged_safely" {
  command = plan

  assert {
    condition = (
      tfe_workspace.state_backup[0].auto_apply == false &&
      tfe_workspace.state_backup[0].auto_apply_run_trigger == false &&
      tfe_workspace.state_backup[0].queue_all_runs == false &&
      length(tfe_workspace.state_backup[0].vcs_repo) == 0 &&
      tfe_workspace.state_backup[0].working_directory == "terraform/operations/state-backup" &&
      tfe_workspace_settings.state_backup[0].global_remote_state == false
    )
    error_message = "The backup workspace must start with manual approval, no VCS connection, and no global state sharing."
  }

  assert {
    condition = (
      tfe_team.state_backup_reader[0].visibility == "secret" &&
      tfe_team.state_backup_reader[0].allow_member_token_management == false &&
      tfe_team.state_backup_reader[0].organization_access[0].manage_workspaces == false &&
      tfe_team.state_backup_reader[0].organization_access[0].read_workspaces == false
    )
    error_message = "The backup identity must not have organization-wide access or member-managed tokens."
  }

  assert {
    condition = length(tfe_team_access.state_backup_reader) == 8 && alltrue([
      for access in tfe_team_access.state_backup_reader :
      access.permissions[0].runs == "read" &&
      access.permissions[0].variables == "none" &&
      access.permissions[0].state_versions == "read" &&
      !access.permissions[0].workspace_locking &&
      !access.permissions[0].run_tasks &&
      !access.permissions[0].policy_overrides
    ])
    error_message = "Exactly eight workspace grants must have state-read access without variable writes, plans, applies or locking."
  }
}

run "approval_inbox_has_only_run_read_access" {
  command = plan

  assert {
    condition = tfe_team.approval_inbox[0].visibility == "secret" && !tfe_team.approval_inbox[0].allow_member_token_management && alltrue([
      for access in tfe_team_access.approval_inbox :
      access.permissions[0].runs == "read" && access.permissions[0].state_versions == "none" &&
      access.permissions[0].variables == "none" && !access.permissions[0].workspace_locking &&
      !access.permissions[0].run_tasks && !access.permissions[0].policy_overrides
    ]) && toset(keys(tfe_team_access.approval_inbox)) == toset(keys(tfe_team_access.state_backup_reader))
    error_message = "Approval inbox access must be scoped to run reads in each managed workspace."
  }
}

run "vcs_requires_an_installation" {
  command = plan
  variables {
    state_backup_vcs_enabled = true
  }
  expect_failures = [tfe_workspace.state_backup]
}
