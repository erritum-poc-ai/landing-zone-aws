# Runbook: HCP Terraform run alerts across projects

Project-level notifications are not available to the HCP Terraform organisation owner in `erritum-poc-ai`. As a fallback, `erritum-lz-bootstrap` centrally manages one `platform-run-alerts` email notification per discovered remote or agent workspace across all projects, including the default project. HCP Terraform does not support these alerts for local-execution workspaces or speculative plans.

The alerts cover **Pending apply approval**, **Run errored**, and **Completed**. A completed run is not necessarily an infrastructure apply; open the run link and look for **Applied** to confirm changes were applied. Notifications do not grant apply permissions or change the approval process.

For a private, read-only alternative to checking approval emails, see the [T3 approval inbox](hcp-approval-inbox.md). Approvals still happen in HCP Terraform.

## Enable and verify

1. In `erritum-lz-bootstrap` → **Variables**, set `notification_user_ids` as an **HCL Terraform variable**. Enter a list of approved HCP Terraform user IDs (for example, `["user-Example123"]`). Do not commit real IDs or tokens. Clearing this list after rollout plans to remove the managed alerts.
2. Ensure the bootstrap workspace's HCP Terraform provider credential can list all workspaces in the organisation, read their settings, and manage notifications in each eligible workspace. Compare the plan against the full organisation workspace list; a restricted credential can leave workspaces uncovered. Do not put this credential in GitHub Actions.
3. Review existing email notifications for the same recipients and events. If a matching workspace alert already exists, adopt it instead of creating a duplicate: use a configuration-driven import mapping its `nc-…` ID to `tfe_notification_configuration.run_alerts["ws-…"]`. Do not modify unrelated alerts. Do not enable overlapping project alerts if project-level notifications later become available.
4. Review a non-speculative `erritum-lz-bootstrap` plan. Confirm that it targets each eligible workspace and contains only intended notification changes. Stop if there are unexpected deletions or unrelated changes.
5. After **Applied**, inspect each workspace's notifications and verify receipt on the next intended run that reaches **Pending apply approval**. Check for duplicate emails and leave unrelated alerts alone.

## When a workspace is created

As part of workspace onboarding, queue a fresh **Plan and apply** run in `erritum-lz-bootstrap` after the workspace exists, review the new alert, and confirm the apply. New projects with no workspaces need no notification. Creating a workspace does not automatically queue a bootstrap run. Moving or renaming an existing workspace preserves its alert because it is keyed by workspace ID, not project or name.
