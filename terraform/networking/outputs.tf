output "shared_services_account_id" {
  description = "AWS account ID of erritum-shared-services (target account for Phase 2 networking)."
  value       = data.terraform_remote_state.org.outputs.core_account_ids.shared_services
}

output "shared_vpc_id" {
  description = "Shared hub VPC ID ('none' while Phase 2 networking is disabled)."
  value       = "none"
}

output "transit_gateway_id" {
  description = "Transit Gateway ID (null while enable_transit_gateway is false)."
  value       = null
}

output "phase2_feature_flags" {
  description = "Current Phase 2 networking feature-flag state (all false during Phase 1 POC)."
  value = {
    naming_prefix          = var.naming_prefix
    enable_shared_vpc      = var.enable_shared_vpc
    enable_transit_gateway = var.enable_transit_gateway
    enable_nat_gateway     = var.enable_nat_gateway
  }
}
