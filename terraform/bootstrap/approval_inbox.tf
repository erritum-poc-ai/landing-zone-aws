# The private T3 inbox fetches run metadata only. Issue the run-read token outside Terraform.
resource "tfe_team" "approval_inbox" {
  count                         = var.manage_hcp_workspaces ? 1 : 0
  name                          = "approval-inbox-readers"
  organization                  = var.hcp_organization
  visibility                    = "secret"
  allow_member_token_management = false

  organization_access {
    manage_workspaces = false
    read_workspaces   = false
    manage_projects   = false
    read_projects     = false
  }
}

resource "tfe_team_access" "approval_inbox" {
  for_each     = local.backup_read_workspace_ids
  team_id      = tfe_team.approval_inbox[0].id
  workspace_id = each.value

  permissions {
    runs              = "read"
    variables         = "none"
    state_versions    = "none"
    sentinel_mocks    = "none"
    workspace_locking = false
    run_tasks         = false
    policy_overrides  = false
  }
}
