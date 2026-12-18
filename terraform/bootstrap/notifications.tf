# Discover all visible projects on each bootstrap plan, including the default project.
# See docs/runbooks/hcp-run-notifications.md for reconciliation and adoption.
data "tfe_projects" "notification_targets" {
  count = length(var.notification_user_ids) > 0 ? 1 : 0

  organization = var.hcp_organization
}

resource "tfe_project_notification_configuration" "run_alerts" {
  for_each = toset(flatten([
    for inventory in data.tfe_projects.notification_targets : [
      for project in inventory.projects : project.id
    ]
  ]))

  name             = "platform-run-alerts"
  project_id       = each.key
  destination_type = "email"
  enabled          = true
  email_user_ids   = var.notification_user_ids
  triggers         = ["run:pending_apply_approval", "run:run_errored", "run:completed"]
}
