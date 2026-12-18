# ==============================================================================
# Phase 2 Networking Stub — Hub-and-Spoke Shared Services
# ==============================================================================
# Intentionally provisions zero billable resources in Phase 1 while all
# enable_* flags remain false. Replace REPLACE_ME CIDRs with network-owner
# allocations before enabling Phase 2.

data "terraform_remote_state" "org" {
  backend = "remote"

  config = {
    organization = var.hcp_organization
    workspaces = {
      name = var.org_workspace_name
    }
  }
}

# Safety check: refuse to enable Phase 2 networking while placeholder CIDRs remain.
check "no_placeholder_cidrs_when_enabled" {
  assert {
    condition     = !var.enable_shared_vpc || (!startswith(var.shared_vpc_cidr, "REPLACE_ME") && !startswith(var.spoke_cidr_pool, "REPLACE_ME"))
    error_message = "Replace REPLACE_ME_SHARED_VPC_CIDR and REPLACE_ME_SPOKE_CIDR_POOL with network-owner-allocated CIDRs before setting enable_shared_vpc = true."
  }
}

# Phase 2 resources (aws_vpc, aws_ec2_transit_gateway, aws_ram_resource_share,
# aws_nat_gateway, aws_vpc_endpoint) will be implemented here behind
# var.enable_shared_vpc / var.enable_transit_gateway / var.enable_nat_gateway
# once CIDR allocations and VPN requirements are confirmed.
