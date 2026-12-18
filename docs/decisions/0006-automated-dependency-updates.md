# ADR 0006: Automated Dependency Updates (Dependabot)

- **Status:** Accepted
- **Date:** 2026-12-18
- **Deciders:** Platform Team (`@erritum-poc-ai/platform`)
- **Tracking Issue:** [#8](https://github.com/erritum-poc-ai/landing-zone-aws/issues/8)

## Context

Unattended version pins in `.github/workflows/*.yml` and Terraform provider constraints (`hashicorp/aws`, `hashicorp/tfe`) drift silently until a runtime deprecation (such as GitHub Actions' Node.js 20 -> Node.js 24 cutoff in #7) or a security patch forces urgent manual catch-up.

## Decision

Enable **GitHub Dependabot** via [`.github/dependabot.yml`](../../.github/dependabot.yml) with **weekly grouped pull requests** (Mondays, 09:00 `Australia/Sydney`):

1. **`github-actions` ecosystem (`/`):** Groups all workflow action updates into a single weekly PR reviewed by `@erritum-poc-ai/platform`.
2. **`terraform` ecosystem (all 8 Terraform directories):** Covers every platform layer, reusable module, and `examples/app-repo-consumer/`, grouped into a single weekly provider-update PR while respecting upper-bounded version constraints (`< 7.0.0` for `hashicorp/aws`, `< 0.85.0` for `hashicorp/tfe`).
3. **Safety guardrails:**
   - Every Dependabot PR must pass all `protect-main` checks (`terraform fmt`, `validate`, `tflint`, `checkov`, OPA, `no-tfstate`, registry check) plus HCP Terraform's read-only speculative plan (`*-plan` role).
   - **Never auto-apply Terraform:** Platform workspaces keep `auto_apply = false` so every infrastructure apply requires explicit human **Confirm & Apply** in HCP Terraform.
   - Because `pre-commit` hooks (`.pre-commit-config.yaml`) and `.tflint.hcl` plugin versions are not yet covered natively by Dependabot, run `pre-commit autoupdate` quarterly during platform hygiene reviews.

## Alternatives Considered

- **Renovate (deferred to multi-repo scale):** Supports `pre-commit` and custom regex managers for `.tflint.hcl` and Terraform CLI pins out of the box, but requires installing and governing an extra third-party GitHub App across the org. Dependabot is native to GitHub, requires zero extra app permissions or tokens, and covers the two highest-churn ecosystems (`github-actions` and `terraform`) immediately. Revisit Renovate if `erritum-poc-ai` grows beyond ~5 active Terraform repositories.

## Consequences

- Runtime deprecations and provider security fixes surface automatically every Monday with speculative plans attached.
- Zero third-party credentials or bots added to the public repository.
