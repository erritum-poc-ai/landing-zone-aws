variable "naming_prefix" {
  description = "Organisation-wide naming prefix."
  type        = string
  default     = "erritum"
}

variable "primary_region" {
  description = "Primary AWS region."
  type        = string
  default     = "ap-southeast-2"
}

variable "hcp_organization" {
  description = "HCP Terraform organisation slug for named remote-state lookup of erritum-lz-org."
  type        = string
  default     = "erritum-poc-ai"
}

variable "org_workspace_name" {
  description = "Workspace name of the org layer."
  type        = string
  default     = "erritum-lz-org"
}

variable "owner" {
  description = "Owning GitHub team for default_tags."
  type        = string
  default     = "@erritum-poc-ai/platform"
}

variable "cost_centre" {
  description = "Platform cost-centre tag value."
  type        = string
  default     = "platform-poc"
}

# ------------------------------------------------------------------------------
# Phase 2 Feature Toggles (ALL DEFAULT OFF FOR POC FRUGALITY)
# ------------------------------------------------------------------------------
variable "enable_shared_vpc" {
  description = "Phase 2 toggle: provision the shared-services hub VPC. Defaults OFF."
  type        = bool
  default     = false
}

variable "enable_transit_gateway" {
  description = "Phase 2 toggle: provision AWS Transit Gateway (hourly cost — directional estimate ~$36-$50/attachment/mo, NOT a quote). Defaults OFF."
  type        = bool
  default     = false
}

variable "enable_nat_gateway" {
  description = "Phase 2 toggle: provision NAT Gateways in hub VPC (hourly cost — directional estimate ~$33-$45/AZ/mo, NOT a quote). Defaults OFF."
  type        = bool
  default     = false
}

variable "shared_vpc_cidr" {
  description = "Network-owner-allocated CIDR for the Phase 2 shared hub VPC. NEVER invent a CIDR — supply real allocation before enabling."
  type        = string
  default     = "REPLACE_ME_SHARED_VPC_CIDR"
}

variable "spoke_cidr_pool" {
  description = "Network-owner-allocated CIDR pool for Phase 2 spoke VPCs (IPAM). NEVER invent a CIDR."
  type        = string
  default     = "REPLACE_ME_SPOKE_CIDR_POOL"
}
