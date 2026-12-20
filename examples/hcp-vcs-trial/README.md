# Isolated HCP Terraform VCS trial fixture

This fixture is for evaluating HCP Terraform's native GitHub VCS integration, as described in [the token-free review](../../docs/reviews/hcp-token-free-and-rotation-design.md). It contains only a built-in `terraform_data` resource and no cloud provider, customer data or application infrastructure.

**No workspace is created or changed by this fixture.** Merge of this fixture is not approval to provision a workspace, queue a run or apply a plan. Do not connect an existing workload workspace to this directory. A disposable workspace, scoped VCS authorization and an exact manually approved plan are required for live testing; `auto_apply` must remain false. Record the intended live setup in the private operations journal first. The test must not use an application HCP API token in GitHub Actions.

The eventual VCS trial should distinguish PR speculative plans from a post-merge actionable plan, verify links and commit identity, and test failure and skipped-path status behavior. Cleanup or state removal requires a separately reviewed and approved plan. The existing application workspace and workflow remain unchanged.
