output "account_id" {
  description = "12-digit AWS account ID where this baseline is applied."
  value       = data.aws_caller_identity.current.account_id
}

output "hcp_oidc_provider_arn" {
  description = "ARN of the HCP Terraform OIDC identity provider in this workload account."
  value       = module.hcp_workspace_role.oidc_provider_arn
}

output "hcp_deploy_role_arn" {
  description = "ARN of the HCP Terraform OIDC deploy/apply IAM role."
  value       = module.hcp_workspace_role.deploy_role_arn
}

output "hcp_plan_role_arn" {
  description = "ARN of the read-only HCP Terraform OIDC plan IAM role (null when enable_plan_apply_split is false)."
  value       = module.hcp_workspace_role.plan_role_arn
}

output "github_oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC identity provider (null when enable_github_oidc is false)."
  value       = local.github_oidc_provider_arn
}

output "github_deploy_role_arn" {
  description = "ARN of the GitHub Actions OIDC artifact-deploy IAM role (null when enable_github_oidc is false)."
  value       = var.enable_github_oidc ? aws_iam_role.github_deploy[0].arn : null
}

output "ssm_parameter_prefix" {
  description = "Account-local SSM Parameter Store prefix published for the application repo."
  value       = local.ssm_prefix
}

output "ssm_parameter_names" {
  description = "Map of published account-local SSM Parameter Store parameter names."
  value       = { for k, p in aws_ssm_parameter.workload_context : k => p.name }
}

output "permissions_boundary_arn" {
  description = "Effective IAM permissions boundary ARN attached to workload deploy roles (null when none is configured)."
  value       = local.effective_boundary_arn
}

output "attached_iam_profiles" {
  description = "Sorted list of versioned platform IAM permission profiles attached to this workload's deploy roles."
  value       = sort(tolist(local.iam_profile_set))
}
