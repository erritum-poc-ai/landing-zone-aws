output "oidc_provider_arn" {
  description = "ARN of the HCP Terraform OIDC identity provider in this AWS account."
  value       = local.oidc_provider_arn
}

output "deploy_role_arn" {
  description = "ARN of the primary deploy/apply IAM role (set as TFC_AWS_RUN_ROLE_ARN or TFC_AWS_APPLY_ROLE_ARN)."
  value       = aws_iam_role.apply.arn
}

output "deploy_role_name" {
  description = "Name of the primary deploy/apply IAM role."
  value       = aws_iam_role.apply.name
}

output "plan_role_arn" {
  description = "ARN of the read-only plan IAM role when enable_plan_apply_split is true (set as TFC_AWS_PLAN_ROLE_ARN)."
  value       = var.enable_plan_apply_split ? aws_iam_role.plan[0].arn : null
}
