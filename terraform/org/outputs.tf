output "organization_id" {
  description = "AWS Organization ID."
  value       = aws_organizations_organization.this.id
}

output "organization_arn" {
  description = "AWS Organization ARN."
  value       = aws_organizations_organization.this.arn
}

output "management_account_id" {
  description = "AWS Management Account ID."
  value       = aws_organizations_organization.this.master_account_id
}

output "root_id" {
  description = "AWS Organization Root ID."
  value       = local.root_id
}

output "ou_ids" {
  description = "Map of Organisational Unit IDs."
  value = {
    security          = aws_organizations_organizational_unit.security.id
    infrastructure    = aws_organizations_organizational_unit.infrastructure.id
    workloads         = aws_organizations_organizational_unit.workloads.id
    workloads_dev     = aws_organizations_organizational_unit.workloads_env["dev"].id
    workloads_staging = aws_organizations_organizational_unit.workloads_env["staging"].id
    workloads_prod    = aws_organizations_organizational_unit.workloads_env["prod"].id
    sandbox           = aws_organizations_organizational_unit.sandbox.id
  }
}

output "core_account_ids" {
  description = "12-digit AWS account IDs for core platform accounts (consumed by identity, security, networking layers)."
  value = {
    log_archive     = module.account_log_archive.account_id
    audit           = module.account_audit.account_id
    shared_services = module.account_shared_services.account_id
  }
}

output "workload_account_ids" {
  description = "Map of onboarded workload account keys (<repo>-<env>) to 12-digit AWS account IDs."
  value       = { for k, mod in module.workload_accounts : k => mod.account_id }
}

output "workload_budget_names" {
  description = "Map of configured per-workload monthly budget names keyed by '<repo>-<env>'."
  value       = { for k, b in aws_budgets_budget.workload_monthly : k => b.name }
}
