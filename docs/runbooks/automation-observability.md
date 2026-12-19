# Automation inventory and change visibility

This is a **sanitized configuration inventory**, not a live status page or a complete audit. The source links describe intended behavior; confirm deployed versions, account/Region, enabled state and current alarm actions in HCP Terraform and AWS. T3 tasks and local files are outside Terraform and can differ from this table. Review the inventory whenever a job, workspace, schedule, credential or alert changes.

## What runs and where

| Automation | Trigger / configured time | Execution and permissions | Where to investigate | Important limits |
| --- | --- | --- | --- | --- |
| Terraform CI | PR, push, manual, and daily **02:17 Australia/Sydney** | [GitHub Actions](../../.github/workflows/terraform-ci.yml); credential-free static checks | GitHub Actions; the posture report checks the latest scheduled result | GitHub scheduling can be delayed or missed. A passing PR check does not prove an HCP apply succeeded. |
| Registry/docs CI | PR and push | [GitHub Actions](../../.github/workflows/docs-and-registry.yml); no AWS writes | GitHub Actions | Its Terraform docs job currently does not fail on generated-file drift; inspect workflow settings. |
| Dependency updates | Daily **09:00 Australia/Sydney**, as configured | [Dependabot](../../.github/dependabot.yml) opens PRs | GitHub Dependabot and PR checks | The configured Terraform directory list is explicit; review it for omissions when new roots are added. PRs are not AWS applies. |
| HCP run notifications | HCP run events | [Bootstrap-managed workspace email notifications](hcp-run-notifications.md) | HCP run detail and the approved notification channel | A completed run is not necessarily an apply. Newly created workspaces need a bootstrap reconciliation. |
| Daily posture report | Daily **03:17 Australia/Sydney**; manual invocation available | [Audit Lambda + Scheduler](../../terraform/operations/posture/), scoped AWS/HCP reads and an SNS alert | Audit project's CloudWatch log group and `erritum-lz-posture-health` dashboard | `ScheduledReport` means a report completed, not that every check passed. Some HCP access and AWS scope are intentionally limited; read the [coverage notes](daily-posture.md). |
| Independent state backup | Daily **02:45 Australia/Sydney**; manual invocation available | [Log-archive Lambda + Scheduler](../../terraform/operations/state-backup/); reads secret-bearing HCP state and writes encrypted S3 snapshots | Log-archive project's CloudWatch log group and `erritum-lz-state-backup-health` dashboard | `ScheduledSuccess` is emitted only if every configured workspace succeeds. Fresh markers are not a recovery test and do not cover workspaces omitted from the allowlist. See [backup runbook](state-backup.md). |
| HCP approval inbox | T3 host task observed at a 30-minute interval; verify current task settings | [Read-only inbox](../../scripts/hcp_approval_inbox.py), private host launcher and dedicated HCP team token | The private T3 thread and [approval inbox runbook](hcp-approval-inbox.md) | Local launcher, token rotation and T3 schedule are outside Git. If the host is offline or a workspace is not in the allowlist, notifications can be delayed or incomplete. Email remains a fallback. |
| HCP health assessments | HCP-managed schedule, not an AWS cron | HCP Terraform | HCP workspace Health | Availability, freshness and actual coverage depend on configuration and access. A missing or stale assessment is unverified, not clean. |
| AWS Config recording | Continuous when the approved recorder is enabled | [Security layer](../../terraform/security/config_recorder.tf), audit project only | AWS Config recorder/delivery status and Security Hub CSPM | Recorder status and a ready standard do not prove every control has complete coverage; see [audit Config runbook](audit-config-recorder.md). |

One-off investigations or follow-up tasks may also exist in T3. Check the T3 scheduled-task list rather than assuming a completed or disabled task still runs. The actual T3 task setup, private token material and local launcher are deliberately not published here.

## Read the two dashboards

The account-local dashboards are **declarative definitions** in the posture and state-backup Terraform roots. They are not live until their respective HCP plans have been reviewed, applied and verified. Open CloudWatch in the selected Region and appropriate project, then choose **Dashboards**:

- **Posture:** `erritum-lz-posture-health` in the audit project.
- **Backup:** `erritum-lz-state-backup-health` in the log-archive project.

The top row shows existing alarms. The heartbeat graph shows successful scheduled completions and the last datapoint time, not a substitute for a recovery test. The Lambda graph shows invocations, errors and throttles. The backup view also shows failure queue depth. The table shows recent **aggregate** structured log events; a backup can explicitly be `partial` (for example 7 succeeded of 8 expected), and an unverified posture check is not shown as a pass.

Blank graphs/tables can mean no run, old-format logs, missing telemetry or insufficient permission; they do **not** mean success. Opening an alarm is necessary to see whether its actions are enabled or muted. Initialization failures may occur before an aggregate event is logged; check Lambda Errors and the original log stream. CloudWatch dashboards are account-global resources with widgets scoped to the selected Region. Dashboard access must be restricted to authorized operators.

## Change record and evidence

For material changes outside a reviewed Git change, use the owner's approved **private operations journal** and its issue template. Record the request and expected scope **before** acting; afterwards record actual result, UTC time, actor, evidence, verification, partial failures, rollback and temporary-grant cleanup/expiry. Do not record credentials, state contents, signed URLs, webhook secrets or unnecessary personal/private workload details. The private journal may be readable by organization members, depending on organization settings.

Use the authoritative source for each change: Git/PR for code, HCP run and workspace history for deployments, CloudTrail for recorded AWS management activity, and T3's task details plus the local-host change record for T3/local changes. CloudTrail management history does not automatically include S3 data events. A private issue is manually maintained, can be edited, and does not capture other actors automatically; it is an index, not a tamper-proof audit service. If the journal is unavailable, disclose the gap and stop before making a material live change; document an emergency safety action retrospectively.

## Costs and safe use

The dashboards use existing standard Lambda, SQS and previously configured heartbeat metrics; they do not add custom metric series or new alarms. CloudWatch pricing may apply to dashboards and Logs Insights scans, plus the existing metrics/log ingestion and retention. AWS lists a free allowance subject to eligibility and usage; don't assume the account qualifies or has unused allowance. See [CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/) and [Logs Insights pricing](https://aws.amazon.com/cloudwatch/pricing/). Limit the dashboard time range and refresh frequency as needed. T3's local digest has separate host/model costs when it runs.
