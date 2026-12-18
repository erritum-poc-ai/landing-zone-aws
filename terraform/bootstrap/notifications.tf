# Project-level notifications are unavailable in this HCP organisation. Discover
# workspaces across all projects so alerts can still be managed in one place.
# See docs/runbooks/hcp-run-notifications.md for reconciliation and adoption.
data "tfe_workspace_ids" "notification_targets" {
  count = length(var.notification_user_ids) > 0 ? 1 : 0

  organization = var.hcp_organization
  names        = ["*"]
}

data "tfe_workspace" "notification_targets" {
  for_each = try(data.tfe_workspace_ids.notification_targets[0].ids, {})

  organization = var.hcp_organization
  name         = each.key
}

resource "tfe_notification_configuration" "run_alerts" {
  # Use immutable IDs so renaming or moving a workspace does not recreate its alert.
  for_each = toset([
    for workspace in data.tfe_workspace.notification_targets : workspace.id
    if contains(["remote", "agent"], workspace.execution_mode)
  ])

  name             = "platform-run-alerts"
  workspace_id     = each.key
  destination_type = "email"
  enabled          = true
  email_user_ids   = var.notification_user_ids
  triggers         = ["run:pending_apply_approval", "run:run_errored", "run:completed"]
}
