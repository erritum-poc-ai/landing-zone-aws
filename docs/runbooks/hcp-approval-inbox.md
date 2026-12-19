# HCP Terraform approval inbox in T3 Code

The approval inbox is a read-only view. Keep HCP Terraform's **Workspaces → Needs attention** bookmarked and keep existing email alerts as a fallback. Review and approve the actual plan using **Confirm & Apply** in HCP Terraform. This inbox never queues, applies, discards, overrides policy, or reads plans or state. A link means HCP is waiting, not that the plan has been reviewed or should be approved.

## Pilot setup

1. Review and apply the bootstrap plan for the secret `approval-inbox-readers` team and its workspace grants. It should add run-read access for the approved workspace inventory, with no organization-wide rights, variables, state access, workspace locking, planning, applying, or policy overrides. Do not change auto-apply or the existing email settings.
2. Verify the effective access and create an expiring team token **outside Terraform**. Use the secure input/secret storage on the private T3 host. Give the T3 job access to that credential as `HCP_APPROVAL_TOKEN` via its credential provider, or point `HCP_APPROVAL_TOKEN_FILE` at a file readable only by that job's OS identity. Never paste a token into chat, GitHub, a scheduled prompt, a command argument, or Terraform. Do not use an owner, backup, or deployment credential.
3. In the private T3 thread, test an on-demand query against the pilot workspace. Repeat `--workspace` once per approved workspace when expanding. The script does not assume that everything a credential can see is in scope.

   ```text
   python scripts/hcp_approval_inbox.py --org erritum-poc-ai --workspace erritum-lz-posture
   ```

4. Verify the results with a real post-merge and manually queued run in HCP. Confirm that speculative and no-change runs do not appear, policy interventions are separate, and applied/discarded runs disappear. Verify `is-confirmable` is visible with the actual run-read token. A coverage error is not an empty inbox. Restore the expected scope and rerun if a workspace is missing or unreadable.
5. After the pilot, optionally configure a recurring T3 job during working hours (for example every 30 minutes) bound to a private thread. Use the same command with `--digest-cache` pointing to a file in a persistent, access-controlled directory outside the repository. The cache stores only a digest; identical summaries produce no output. Route only nonempty output, and keep coverage errors visible. Use the uncached command to force a fresh display. A stopped T3 host can delay the digest, so do not rely on it as the only channel.

For assistant-prepared runs, the assistant should review the exact plan, then post the direct run link and what to check before approving. Do not ask the operator to watch planning progress. Do not publish inbox output or private workspace links to public GitHub issues. Rollback: stop the T3 job and revoke its team token; the normal HCP approval flow and email remain in place.
