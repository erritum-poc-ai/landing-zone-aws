# `terraform/networking/` — OPTIONAL Phase 2 Stub (Design Only)

> **Phase 1 Status:** **DO NOT APPLY** hourly-cost networking resources in Phase 1. All toggles (`enable_shared_vpc`, `enable_transit_gateway`, `enable_nat_gateway`) default to **`false`** to preserve POC frugality.

## Phase 2 Target Design (Hub-and-Spoke)

When multiple workload accounts require private inter-account traffic, centralised egress inspection, or on-premises VPN connectivity:

1. **Hub Account:** `erritum-shared-services` (in the `Infrastructure` OU).
2. **Transit Gateway:** Deployed in `ap-southeast-2` and shared via AWS RAM to the `Workloads` OU (`enable_transit_gateway = true`).
   - *Directional estimate (NOT a quote):* ~$36–$50 USD/month per VPC attachment plus per-GB data processing.
3. **Central Egress / NAT Gateways:** Deployed in 2 AZs inside the shared hub VPC (`enable_nat_gateway = true`).
   - *Directional estimate (NOT a quote):* ~$33–$45 USD/month per AZ plus per-GB data processing.
4. **Central DNS (Route 53):** Deferred (`none for Phase 1`). In Phase 2, host root/shared private & public hosted zones in `erritum-shared-services` and delegate per-environment subdomains to workload accounts.
5. **IP Addressing:** **No CIDRs have been invented.** Before enabling Phase 2, a network owner must supply non-overlapping CIDR allocations to replace `REPLACE_ME_SHARED_VPC_CIDR` and `REPLACE_ME_SPOKE_CIDR_POOL` (and confirm any VPN/on-prem overlap).
6. **App Consumption:** Once built, `terraform/org/` updates `/erritum/repos/<repo>/<env>/shared_vpc_id` in SSM Parameter Store so app repos consume shared networking cleanly without reading landing-zone state.
