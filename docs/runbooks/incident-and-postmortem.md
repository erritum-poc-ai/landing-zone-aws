# Runbook: Platform Incidents, Break-Glass & Blameless Postmortem

## 1. Severity Levels & Response Targets

| Severity | Definition | Initial Response | Comms Channel |
| --- | --- | --- | --- |
| **SEV-1 (Critical)** | Suspected credential/role compromise, CloudTrail/GuardDuty disabled, SCP lockout blocking prod, or unauthorised prod modification | Immediate (< 15 min) | Platform alert Slack + email + Security contact |
| **SEV-2 (High)** | Platform layer apply broken on `main`, Config aggregator failing, or Security Hub Critical finding | < 2 hours | Platform alert Slack + GitHub Issue |
| **SEV-3 (Medium)** | Drift detected > 48h, non-prod onboarding failure, or budget 80% warning | Next business day | GitHub Issue |

---

## 2. Common Platform Incident Playbooks

### Playbook A: Suspected Compromised Workspace or OIDC Role
1. **Contain immediately:**
   - Lock the affected HCP Terraform workspace (`Settings -> Locking -> Lock`) and cancel any queued runs.
   - In the target AWS account, attach an inline Deny-All policy or revoke active STS sessions (`aws iam put-role-policy` with `DateLessThan` `aws:TokenIssueTime` condition) on the compromised deploy role.
2. **Investigate:**
   - Query Organisation CloudTrail logs in `erritum-log-archive` (immutable via S3 Object Lock) and GuardDuty / Security Hub findings in `erritum-audit`.
3. **Remediate:**
   - Rotate/re-scope trust policies, verify GitHub branch protection & commit signatures, and run a speculative plan to detect unauthorised AWS changes.

### Playbook B: CloudTrail Delivery Failure or Security Telemetry Gap
1. Check `erritum-log-archive` bucket policy and KMS key policy for accidental denies or expired conditions.
2. Verify `aws cloudtrail get-trail-status --name erritum-org-trail --region ap-southeast-2` for `LatestDeliveryError`.
3. Never delete or disable the organisation trail during triage; fix via a reviewed PR in `terraform/security/`.

### Playbook C: Break-Glass Access (IAM Identity Center Unavailable)
1. Retrieve break-glass credentials from the **password manager** (requires two-person approval for `prod` / Management Account).
2. Break-glass usage MUST trigger an immediate Security Hub / CloudTrail notification (root or break-glass login alert).
3. Perform only the minimum action required to restore IAM Identity Center / SCP access.
4. Rotate break-glass MFA/credentials if exposed and file a SEV-1/SEV-2 postmortem.

---

## 3. Blameless Postmortem Template

*(Google SRE-informed — focus on systems, guardrails, and process improvements, never blaming individuals.)*

```markdown
# Postmortem: <Short Incident Title>

- **Date:** YYYY-MM-DD
- **Severity:** SEV-1 | SEV-2 | SEV-3
- **Author(s):** @handle
- **Status:** Draft | Reviewed | Action Items Tracked

## Summary
One-paragraph plain-English summary of what happened, impact, and duration.

## Impact & SLO Burn
- Affected accounts / workspaces:
- Duration:
- Error budget consumed (see docs/architecture.md Section 6):

## Timeline (UTC / AEST)
- `HH:MM` — Symptom detected (alert/report)
- `HH:MM` — Triage started
- `HH:MM` — Mitigation applied
- `HH:MM` — Normal operation verified

## Root Cause & Contributing Factors
What systemic, technical, or guardrail gap allowed this to happen?

## What Went Well
- ...

## What Could Have Gone Better
- ...

## Action Items
| Action | Type (Prevent / Detect / Mitigate) | Owner | Issue Link | Due Date |
| --- | --- | --- | --- | --- |
| | | | | |
```
