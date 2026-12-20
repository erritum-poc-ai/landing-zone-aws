# Infrastructure Registry Catalogue

<!-- AUTO-GENERATED from registry/repos.yaml by registry/scripts/render_catalogue.py. Do not edit by hand. -->

- **Organisation:** `erritum-poc-ai`
- **Schema Version:** `1.0`
- **Registered Repositories:** `3`

## Repository Summary

| Repo | Status | Cloud | Owner | Cost Centre | Classification | Region | Environments |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `stock-compare` | **active** | `aws` | `@erritum-poc-ai/platform` | `cc-stock-compare` | `public` | `ap-southeast-2` | `dev` |
| `example-payments-api` | **EXAMPLE** | `aws` | `@erritum-poc-ai/platform` | `REPLACE_ME_CC_PAYMENTS` | `confidential` | `ap-southeast-2` | `dev`, `staging`, `prod` |
| `example-internal-portal` | **EXAMPLE** | `aws` | `@erritum-poc-ai/platform` | `REPLACE_ME_CC_PORTAL` | `internal` | `ap-southeast-2` | `dev`, `prod` |

## Environment & Workspace Map

| Repo | Env | Onboarding stage | Account / Tenant Name | Account / Tenant ID | HCP Workspace | SSM Prefix |
| --- | --- | --- | --- | --- | --- | --- |
| `stock-compare` | `dev` | provisioned | `erritum-stock-compare-dev` | `REPLACE_ME_ACCOUNT_ID` | `stock-compare-dev` | `/erritum/repos/stock-compare/dev` |
| `example-payments-api` | `dev` | — | `erritum-example-payments-api-dev` | `REPLACE_ME_ACCOUNT_ID` | `example-payments-api-dev` | `/erritum/repos/example-payments-api/dev` |
| `example-payments-api` | `staging` | — | `erritum-example-payments-api-staging` | `REPLACE_ME_ACCOUNT_ID` | `example-payments-api-staging` | `/erritum/repos/example-payments-api/staging` |
| `example-payments-api` | `prod` | — | `erritum-example-payments-api-prod` | `REPLACE_ME_ACCOUNT_ID` | `example-payments-api-prod` | `/erritum/repos/example-payments-api/prod` |
| `example-internal-portal` | `dev` | — | `erritum-example-internal-portal-dev` | `REPLACE_ME_ACCOUNT_ID` | `example-internal-portal-dev` | `/erritum/repos/example-internal-portal/dev` |
| `example-internal-portal` | `prod` | — | `erritum-example-internal-portal-prod` | `REPLACE_ME_ACCOUNT_ID` | `example-internal-portal-prod` | `/erritum/repos/example-internal-portal/prod` |
