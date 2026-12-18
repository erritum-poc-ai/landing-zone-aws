# Daily AWS and Terraform posture checks

GitHub's **Terraform CI** now runs on `main` daily at 08:17 Australia/Sydney (including weekends) and supports **Run workflow** for a manual check. This covers static format, validate, lint, Checkov, and OPA checks, not live infrastructure. The old weekday workflow only emitted a reminder and is retired.

## Private reporter

Run `scripts/daily_posture.py` on an existing trusted host with Python 3.10+. In a virtual environment, install dependencies using `python -m pip install -r scripts/daily-posture-requirements.txt`. The reporter combines the latest scheduled CI result (public GitHub API), live AWS control checks, and HCP workspace approval and health-assessment status. It uses GET/read-only APIs; it never starts or applies a Terraform run, exports state, or remediates AWS. Do not configure AWS credentials or an HCP token in GitHub Actions.

1. Confirm the selected Region under AWS Settings → View all projects → Overview → Additional Info → Region and confirm the project plan/spend status before adding services. No new AWS service is needed for the reporter itself on an existing host. Existing query/compute, logging, and alerting costs may apply.
2. Configure short-lived, read-only AWS profiles on the private host for the management, log archive and audit accounts. Use each expected account ID as a guard against querying the wrong account. Scope permissions to `cloudtrail:GetTrail`, `cloudtrail:GetTrailStatus` on the expected trail, `s3:GetAccountPublicAccessBlock` for the archive account, and `guardduty:ListDetectors`, `guardduty:GetDetector`, `securityhub:GetEnabledStandards` for the audit account. The account check uses `sts:GetCallerIdentity`.
3. Supply an HCP Terraform token that can read the relevant workspaces and health assessments, without run or apply privileges. Use the host's secret manager to inject `HCP_READ_TOKEN`, or use a systemd credential named `hcp-read-token`. Do not pass the token on the command line or write it into Git. Add `--workspace NAME` for every workspace in scope if going beyond the default four platform workspaces.
4. Run manually first, substituting approved private profile names and expected IDs:

   ```bash
   python scripts/daily_posture.py --region '<selected-region>' \
     --trail-arn '<organization-trail-arn>' \
     --management-profile lz-management-read --management-account '<account-id>' \
     --archive-profile lz-archive-read --archive-account '<account-id>' \
     --audit-profile lz-audit-read --audit-account '<account-id>'
   ```

5. Schedule that same command once per day on the private host, after the CI run has time to complete (e.g. 10:17 Australia/Sydney). On systemd use a oneshot service and a timer with `OnCalendar=*-*-* 10:17:00 Australia/Sydney` and `Persistent=true`; configure `LoadCredential=hcp-read-token:<protected-file>` if needed. Install and test on the chosen runner before treating the schedule as active. Use a trusted, reviewed checkout rather than automatically running unreviewed branch content with cloud access.
6. Send the private report to the agreed operator channel. Alert on exit **1** (findings), **2** (coverage incomplete), or a missing daily heartbeat. Monitor the heartbeat separately from the scheduled command so it can detect a missed run; the report also flags no GitHub schedule run within 30 hours. Verify one manual and one scheduled run plus one known failure or coverage gap. Do not post live reports to public issues.

## Coverage and next work

- The AWS checks cover the named organization trail, S3 account-level public access block in the log archive account, and detector/standard readiness in the audit account. They do not enumerate workloads or findings across the organisation and are not a full compliance assessment.
- HCP health assessments require a supported plan and enabled checking. Missing, inaccessible or stale assessments are **UNVERIFIED**, not proof of no drift. A read-only plan workflow for workspaces without assessments is future work.
- Independent S3 state backups are **UNVERIFIED** until a backup exists and a metadata-only freshness signal is connected. Plan and test the backup separately; never put Terraform state or download links in these reports.
