# Runbook: HCP Terraform run alerts across projects

The `erritum-lz-bootstrap` workspace manages one `platform-run-alerts` email notification per discovered project in the HCP Terraform organisation, including the default project. HCP Terraform delivers alerts for **Pending apply approval**, **Run errored**, and **Completed**. A completed run is not necessarily an infrastructure apply; open the run link and look for **Applied** to confirm that changes were applied. Notifications do not grant apply permissions or change the approval process.

## Enable and verify

1. In `erritum-lz-bootstrap` → **Variables**, set `notification_user_ids` as a **Terraform variable**, enable **HCL**, and enter a list of the approved recipients' HCP Terraform user IDs (for example, `["user-Example123"]`). Do not commit real IDs or tokens. An empty list means no managed project alerts; clearing it after rollout plans to remove the managed alerts.
2. Ensure the bootstrap workspace's existing HCP Terraform provider credential can list all projects in the organisation and manage notifications in each one. Compare the project inventory against the organisation's **Projects** list; a restricted credential can leave projects uncovered. Do not put this credential in GitHub Actions.
3. Review existing project and workspace email notifications for the same recipients and events. If a matching project alert already exists, adopt it instead of creating a duplicate: add an HCP Terraform configuration-driven import to the bootstrap change, mapping its `nc-…` ID to `tfe_project_notification_configuration.run_alerts["prj-…"]`. Inspect the resulting plan before applying. Do not modify unrelated alerts.
4. In HCP Terraform, review a non-speculative `erritum-lz-bootstrap` plan. Before confirming, check that project IDs cover the full inventory and that only intended notification changes are planned. Stop if there are unexpected deletions or unrelated infrastructure changes.
5. After **Applied**, inspect each project's notifications and send a test email. Verify delivery on the next intended run that reaches **Pending apply approval**; check for duplicates, then disable only any redundant workspace email alerts. Keep existing alerts in place until replacement coverage is verified.

## When a project is created

As part of project onboarding, queue a fresh **Plan and apply** run in `erritum-lz-bootstrap` after the project exists, review the added notification, and confirm the apply. A new project does not itself trigger a bootstrap run; the next bootstrap plan discovers it. Once the project notification is in place, workspaces created in or moved into that project inherit it without another bootstrap run.
