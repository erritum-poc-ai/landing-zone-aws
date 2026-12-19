# Workload migration and onboarding

[Issue #38](https://github.com/erritum-poc-ai/landing-zone-aws/issues/38) tracks the portfolio decision. This guide defines the process; it does not authorize account creation, data migration, or a production cutover.

## Decide how much to move

Use AWS as the default home for infrastructure and runtimes we operate. **Replatform by default:** preserve application behavior, languages and frameworks; replace hosting, scheduling or storage where AWS makes operations easier. **Lift and shift** portable components when preserving their deployment reduces risk. **Refactor** only when provider-specific behavior, security, cost or reliability makes a smaller change unsuitable. Keep external data providers, mobile clients, source control and HCP Terraform where appropriate. Document a reason, owner and review date for retained components. Archived fixtures and retired workloads do not need hosting.

## Existing workloads: migrate in waves

1. **Discover:** Use authenticated repository and deployment inventories. Record owner, current runtime, stores and writers, schedules, auth/DNS, residency, data classification, cost and recovery requirements. Keep private repo names and bindings in the approved private inventory. Select a strategy per component and set measurable acceptance and rollback criteria.
2. **Pilot:** Assess `stock-compare` dev first. Prove project vending, OIDC, HCP workspace and SSM wiring, spend monitoring, scheduled backups and alerts before other migrations. Verify existing hosting and dependencies rather than assuming it is undeployed.
3. **Stage:** Move smaller or stateless workloads next. For `abs-explorer`, map its Cloudflare dependencies and verify AWS staging alongside the source for web/API parity, ingest, data integrity and monitoring. Production gets a dedicated project account, separate state and a separately approved HCP apply.
4. **Cut over and retire:** Approve the traffic/DNS switch and data reconciliation explicitly. Keep one production writer and one production scheduler during a transition. Define who can revert traffic and how to reconcile any writes made after the switch before failing back. Keep the source until smoke tests and the observation period pass; approve its retirement separately.

## New workloads: use the same intake

Open a scoped onboarding issue first. Register the public-safe entry or private mapping, add the membership marker, and follow the [operator runbook](runbooks/onboarding-a-repo.md) and [developer guide](onboarding-a-repo.md). Confirm the project's selected Region (Sydney for this rollout), plan and spend limit in AWS Settings before provisioning. Start in dev, use keyless OIDC and manual HCP approval, and verify alerts, backups and monitoring before marking an environment live. Do not give public CI credentials to private registries, AWS or HCP.

## Where membership and status live

- **Central registry:** [`registry/repos.yaml`](../registry/repos.yaml) and the generated [catalogue](../registry/catalogue.md) are the public-safe view. Store real account bindings and private repo entries only in the approved private inventory; use `REPLACE_ME_ACCOUNT_ID` in public entries. The operator's authoritative mapping must be kept under review; do not create two independently editable status records for the same environment. `status: active` denotes a tracked repo, not a live deployment.
- **Environment stage:** `planned` = candidate, `registered` = owner and membership approved, `provisioned` = baseline and workspace deployed, `validated` = runtime and operational checks verified, `live` = approved deployment serving its intended environment, `retired` = no longer operated. Link verification and cutover evidence from the appropriate issue or private journal before promoting a stage. The registry checker validates the vocabulary, not the live evidence.
- **App repo:** Add an AWS landing zone section to its README linking this guide and its authorized registry view. Copy the [example marker](../examples/app-repo-consumer/landing-zone.example.json) to `.landing-zone.json` at the app root and use the actual repo key and environment keys. JSON lets the marker be checked without a YAML dependency. Do not include deployment status, AWS account IDs, credentials or private links in a public marker.

### Check membership without cloud access

From a reviewed checkout, supply the correct local authoritative registry and the identity of the workload repository:

```sh
python registry/scripts/check_membership.py --marker /path/to/app/.landing-zone.json --registry /path/to/approved/repos.yaml --repository erritum-poc-ai/example-app
```

Use the verified repository identity (such as `github.repository`) rather than trusting the marker to identify itself. Run against private mappings only in an authorized private runner or operator session. The checker detects missing entries and environment mismatches; it never contacts AWS/HCP, and a matching marker is not evidence of provisioning or deployment. This change supplies the checker, not a scheduled cross-repo scan. The platform owner should run reconciliation during onboarding and environment changes.
