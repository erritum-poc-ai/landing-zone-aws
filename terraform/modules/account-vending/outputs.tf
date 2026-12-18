output "account_id" {
  description = "12-digit AWS account ID of the vended account."
  value       = aws_organizations_account.this.id
}

output "account_arn" {
  description = "ARN of the vended AWS Organizations account."
  value       = aws_organizations_account.this.arn
}

output "account_name" {
  description = "Name of the vended AWS account."
  value       = aws_organizations_account.this.name
}

output "bootstrap_role_arn" {
  description = "Initial AWS Organizations bootstrap role ARN used solely to provision the OIDC deploy role."
  value       = "arn:aws:iam::${aws_organizations_account.this.id}:role/${var.bootstrap_role_name}"
}

output "expected_deploy_role_name" {
  description = "Conventional HCP Terraform OIDC deploy role name to be provisioned in this account."
  value       = "${var.account_name}-hcp-deploy"
}

output "expected_deploy_role_arn" {
  description = "Conventional HCP Terraform OIDC deploy role ARN published to SSM Parameter Store."
  value       = "arn:aws:iam::${aws_organizations_account.this.id}:role/${var.account_name}-hcp-deploy"
}
