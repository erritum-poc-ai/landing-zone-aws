output "oidc_provider_arn" {
  description = "ARN of the HCP Terraform OIDC provider in the AWS Management Account."
  value       = module.bootstrap_role.oidc_provider_arn
}

output "platform_layer_roles" {
  description = "Plan and apply OIDC role ARNs for each core landing-zone layer."
  value = {
    bootstrap = {
      plan_role_arn  = module.bootstrap_role.plan_role_arn
      apply_role_arn = module.bootstrap_role.deploy_role_arn
    }
    org = {
      plan_role_arn  = module.org_role.plan_role_arn
      apply_role_arn = module.org_role.deploy_role_arn
    }
    identity = {
      plan_role_arn  = module.identity_role.plan_role_arn
      apply_role_arn = module.identity_role.deploy_role_arn
    }
    security = {
      plan_role_arn  = module.security_role.plan_role_arn
      apply_role_arn = module.security_role.deploy_role_arn
    }
  }
}

output "hcp_workspace_ids" {
  description = "Created HCP Terraform workspace IDs (empty if manage_hcp_workspaces is false)."
  value       = { for k, ws in tfe_workspace.layers : k => ws.id }
}

output "hcp_workloads_project_id" {
  description = "Created HCP Terraform workloads project ID (null until workloads project is enabled or populated)."
  value       = length(tfe_project.workloads) > 0 ? tfe_project.workloads[0].id : null
}

output "workload_hcp_workspace_ids" {
  description = "Created application workload HCP Terraform workspace IDs keyed by '<repo>-<env>'."
  value       = { for k, ws in tfe_workspace.workloads : k => ws.id }
}

output "workload_ci_team_ids" {
  description = "Created per-workspace HCP CI Team IDs (ADR 0007 Path 3A) keyed by '<repo>-<env>'."
  value       = { for k, team in tfe_team.workload_ci : k => team.id }
}

output "managed_backup_workspaces" {
  description = "Authoritative map of all HCP workspace names to IDs enrolled in read-only state-backup-readers."
  value       = local.backup_read_workspace_ids
}

output "workload_baseline_hcp_workspace_ids" {
  description = "Created platform workload-baseline HCP Terraform workspace IDs keyed by '<repo>-<env>'."
  value       = { for k, ws in tfe_workspace.workload_baselines : k => ws.id }
}

output "workload_baseline_roles" {
  description = "Management Account plan and apply OIDC role ARNs for each workload-baseline workspace."
  value = {
    for k, mod in module.workload_baseline_role : k => {
      plan_role_arn  = mod.plan_role_arn
      apply_role_arn = mod.deploy_role_arn
    }
  }
}
