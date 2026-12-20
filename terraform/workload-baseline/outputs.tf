output "hcp_oidc_provider_arn" {
  description = "ARN of the HCP Terraform OIDC provider inside the workload account."
  value       = module.baseline.hcp_oidc_provider_arn
}

output "hcp_deploy_role_arn" {
  description = "ARN of the workload HCP Terraform deploy/apply OIDC role."
  value       = module.baseline.hcp_deploy_role_arn
}

output "hcp_plan_role_arn" {
  description = "ARN of the workload HCP Terraform read-only plan OIDC role (null when split mode is disabled)."
  value       = module.baseline.hcp_plan_role_arn
}

output "github_deploy_role_arn" {
  description = "ARN of the opt-in GitHub Actions artifact-deploy role (null when enable_github_oidc is false)."
  value       = module.baseline.github_deploy_role_arn
}

output "ssm_parameter_prefix" {
  description = "Account-local SSM Parameter Store prefix published inside the workload account."
  value       = module.baseline.ssm_parameter_prefix
}

output "ssm_parameter_names" {
  description = "Map of published account-local SSM Parameter Store parameter names."
  value       = module.baseline.ssm_parameter_names
}

output "permissions_boundary_arn" {
  description = "Effective IAM permissions boundary ARN attached to workload deploy roles (null when none is configured)."
  value       = module.baseline.permissions_boundary_arn
}

output "attached_iam_profiles" {
  description = "Sorted list of versioned platform IAM permission profiles attached to this workload's deploy roles."
  value       = module.baseline.attached_iam_profiles
}
