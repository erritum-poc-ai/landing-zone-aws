output "sso_instance_arn" {
  description = "IAM Identity Center instance ARN."
  value       = local.sso_instance_arn
}

output "identity_store_id" {
  description = "IAM Identity Center Identity Store ID."
  value       = local.identity_store_id
}

output "permission_set_arns" {
  description = "Map of baseline IAM Identity Center permission set ARNs."
  value       = local.permission_set_arns
}

output "group_ids" {
  description = "Map of baseline Identity Store group IDs."
  value       = local.group_ids
}
