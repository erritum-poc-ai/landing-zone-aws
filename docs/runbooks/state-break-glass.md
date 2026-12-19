# Runbook: Terraform State Break-Glass Procedure

Applies to any locked, corrupted, or out-of-sync Terraform state in HCP Terraform (`erritum-lz-*` platform workspaces or onboarded `<repo>-<env>` workspaces).

---

## State Hygiene Rules (Mandatory)

1. **Never edit state by hand** outside this runbook.
2. **Two-reviewer rule:** Any `terraform state mv` or `terraform state rm` requires written approval from a **second reviewer** in `@erritum-poc-ai/platform` (recorded in a GitHub Issue or PR comment) BEFORE execution.
3. **Prefer declarative blocks over CLI state surgery:** Use Terraform `moved {}`, `import {}`, and `removed {}` blocks in Git PRs whenever possible so changes are peer-reviewed and reproducible.
4. **Never commit downloaded state backups to Git** or paste state JSON into chat/tickets (state files are secret-bearing).

---

## Scenario A: Stuck Workspace Lock

1. Open HCP Terraform -> Workspace -> **Runs** and verify **no active `plan` or `apply` run is actually in progress**.
2. Check with the user who triggered the last run (shown on the workspace lock banner) to confirm no local CLI operation is running.
3. If the lock is genuinely orphaned (e.g. cancelled CLI run or runner crash):
   - In HCP Terraform UI: Workspace -> **Settings -> Locking -> Unlock** (enter a reason referencing the incident/ticket).
   - Or via CLI: `terraform force-unlock <LOCK_ID>` (only after confirming no active apply).
4. Queue a **read-only speculative plan** to confirm state consistency before resuming normal runs.

---

## Scenario B: Corrupted State or Bad State Operation

HCP Terraform retains immutable **state version history**.

1. **Lock the workspace immediately** in HCP Terraform UI (`Settings -> Locking -> Lock`) to prevent concurrent runs.
2. Open a GitHub Issue / incident ticket and notify `@erritum-poc-ai/platform` (obtain **second reviewer** sign-off).
3. Identify the last known-good state version under HCP Terraform -> Workspace -> **States**.
4. Pull the last known-good state version to an encrypted local directory **outside the Git repository** (never inside the repo!):
   ```bash
   mkdir -p ~/tmp-state-recovery && chmod 700 ~/tmp-state-recovery
   # Download state JSON from HCP UI or via `terraform state pull > ~/tmp-state-recovery/backup.tfstate`
   ```
5. Restore using one of:
   - **Option 1 (Preferred):** Fix via declarative `import {}` / `moved {}` / `removed {}` blocks in a reviewed PR.
   - **Option 2 (Emergency rollback):** Increment the `serial` field of the known-good state JSON by +1 and push via `terraform state push` (requires Workspace Admin + second reviewer sign-off).
6. Run a `terraform plan` (read-only) and verify zero unexpected destroys.
7. Unlock the workspace, securely delete `~/tmp-state-recovery`, and complete a blameless postmortem ([`incident-and-postmortem.md`](incident-and-postmortem.md)).

---

## Scenario C: Planned `terraform state mv` / `terraform state rm`

1. First evaluate whether a Terraform `moved {}` or `removed {}` block achieves the same result declaratively.
2. If CLI manipulation is unavoidable:
   - Document exact commands and rationale in a GitHub Issue.
   - Obtain explicit **second reviewer** approval from `@erritum-poc-ai/platform`.
   - Lock the workspace, record the pre-change HCP state version ID, execute the command, run `terraform plan` to confirm zero unintended diffs, and unlock.

---

## Scenario D: HCP Terraform Lockout / Off-Platform DR Recovery to S3

If HCP Terraform is inaccessible (account lockout, org suspension, or planned offboarding):

1. **First attempt normal HCP recovery:** Use the HCP Terraform MFA recovery codes stored in your password manager (or have a second Org Owner restore access).
2. **If off-platform recovery is required:**
   - First verify that [the independent backup](state-backup.md) was deployed, a suitable snapshot exists, and its checksum and recovery access were tested. Until then, the off-platform backup is **unverified**; do not assume this bucket or data exists.
   - Obtain the required second-reviewer approval and agree which operator is authorized to use the dedicated read-only recovery role. Retrieve only the selected snapshot to encrypted, access-controlled storage outside the repository; verify its checksum without printing state. Do not test by applying a real snapshot in a disposable workspace.
   - Never run Terraform operations against HCP Terraform and a replacement S3 backend concurrently. Disable the old execution path and backup scheduler, and confirm all in-flight runs are stopped before changing the active backend.
   - A real cutover requires a separate, reviewed plan for the target backend and lock permissions. The backup snapshot prefix is not a live backend; use a distinct approved backend path and a separately authorized write role. The backup recovery role is read-only and cannot push state.
   - Initialize only the approved replacement backend, push the reviewed snapshot if authorized, and run a read-only plan. Resume applies only after a second reviewer accepts any differences. Do not increment a state serial or overwrite a current state without a specific reviewed recovery decision.
