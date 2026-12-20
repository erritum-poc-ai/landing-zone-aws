# ==============================================================================
# Optional Shared Cloudflare Platform Workspace (erritum-lz-cloudflare)
# ==============================================================================
# Defaults to zero resources (`var.enable_cloudflare_workspace = false`) until
# opted in. Uses sensitive `CLOUDFLARE_API_TOKEN` supplied directly in HCP
# Terraform (no AWS OIDC role needed for Cloudflare-only zone management).

resource "tfe_workspace" "cloudflare" {
  count = var.manage_hcp_workspaces && var.enable_cloudflare_workspace ? 1 : 0

  organization        = var.hcp_organization
  project_id          = tfe_project.landing_zone[0].id
  name                = "${var.naming_prefix}-lz-cloudflare"
  description         = "Shared Cloudflare root zone security settings and platform-owned DNS records."
  working_directory   = "terraform/cloudflare"
  terraform_version   = "1.17.3"
  auto_apply          = false
  assessments_enabled = var.enable_hcp_drift_detection
  trigger_patterns    = ["terraform/cloudflare/**"]

  dynamic "vcs_repo" {
    for_each = var.vcs_github_app_installation_id != null || var.vcs_oauth_token_id != null ? [1] : []
    content {
      identifier                 = var.github_repo_identifier
      branch                     = "main"
      github_app_installation_id = var.vcs_github_app_installation_id
      oauth_token_id             = var.vcs_oauth_token_id
    }
  }
}

resource "tfe_workspace_settings" "cloudflare" {
  count = var.manage_hcp_workspaces && var.enable_cloudflare_workspace ? 1 : 0

  workspace_id              = tfe_workspace.cloudflare[0].id
  execution_mode            = "remote"
  global_remote_state       = false
  remote_state_consumer_ids = []
}
