# ==============================================================================
# SSM Parameter Store Publication for Application Repos
# ==============================================================================
# Application repos MUST NOT read landing-zone Terraform remote state directly
# (see ADR 0002). Instead, this layer publishes the exact values each app repo
# needs under /<prefix>/repos/<repo>/<env>/* (mirrored in registry/repos.yaml).

locals {
  ssm_params = merge([
    for key, cfg in var.workload_accounts : {
      "${key}/account_id" = {
        name  = "/${var.naming_prefix}/repos/${cfg.repo}/${cfg.environment}/account_id"
        value = module.workload_accounts[key].account_id
        desc  = "AWS account ID for ${cfg.repo} (${cfg.environment})."
      }
      "${key}/deploy_role_arn" = {
        name  = "/${var.naming_prefix}/repos/${cfg.repo}/${cfg.environment}/deploy_role_arn"
        value = module.workload_accounts[key].expected_deploy_role_arn
        desc  = "HCP Terraform OIDC deploy role ARN for ${cfg.repo} (${cfg.environment})."
      }
      "${key}/primary_region" = {
        name  = "/${var.naming_prefix}/repos/${cfg.repo}/${cfg.environment}/primary_region"
        value = var.primary_region
        desc  = "Primary AWS region for ${cfg.repo} (${cfg.environment})."
      }
      "${key}/shared_vpc_id" = {
        name  = "/${var.naming_prefix}/repos/${cfg.repo}/${cfg.environment}/shared_vpc_id"
        value = cfg.shared_vpc_id
        desc  = "Shared VPC ID for ${cfg.repo} (${cfg.environment}) — 'none' in Phase 1."
      }
    }
  ]...)
}

resource "aws_ssm_parameter" "workload_repo_values" {
  # checkov:skip=CKV2_AWS_34:Parameters store non-secret routing metadata (account ID, deploy role ARN, primary region, shared VPC ID) — never credentials.
  for_each = local.ssm_params

  name        = each.value.name
  description = each.value.desc
  type        = "String"
  value       = each.value.value
}
