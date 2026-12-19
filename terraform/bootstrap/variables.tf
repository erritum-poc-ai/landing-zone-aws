variable "naming_prefix" {
  description = "Organisation-wide naming prefix."
  type        = string
  default     = "erritum"
}

variable "primary_region" {
  description = "Primary AWS region for platform resources."
  type        = string
  default     = "ap-southeast-2"
}

variable "aws_management_account_id" {
  description = "12-digit AWS Management Account ID (supplied via HCP Terraform workspace variable or git-ignored *.tfvars — never committed to a public repo)."
  type        = string
  default     = "REPLACE_ME_AWS_MGMT_ACCOUNT_ID"
}

variable "hcp_organization" {
  description = "HCP Terraform organisation slug."
  type        = string
  default     = "erritum-poc-ai"
}

variable "hcp_hostname" {
  description = "HCP Terraform hostname without https://."
  type        = string
  default     = "app.terraform.io"
}

variable "hcp_project_name" {
  description = "HCP Terraform project name grouping all landing-zone workspaces."
  type        = string
  default     = "landing-zone-aws"
}

variable "owner" {
  description = "Owning GitHub team for default_tags."
  type        = string
  default     = "@erritum-poc-ai/platform"
}

variable "cost_centre" {
  description = "Platform cost-centre tag value."
  type        = string
  default     = "platform-poc"
}

variable "manage_hcp_workspaces" {
  description = "Set true to provision the HCP Terraform project, workspaces, and OIDC env vars via hashicorp/tfe."
  type        = bool
  default     = true
}

variable "enable_hcp_drift_detection" {
  description = "Enable native HCP Terraform Health Assessments (requires HCP Terraform Standard or Premium plan — see ADR 0002)."
  type        = bool
  default     = false
}

variable "enable_networking_workspace" {
  description = "Phase 2 optional: create the erritum-lz-networking workspace and OIDC role."
  type        = bool
  default     = false
}

variable "state_backup_vcs_enabled" {
  description = "Connect the backup workspace to Git only after its scoped OIDC roles and variables are ready."
  type        = bool
  default     = false
}

variable "notification_user_ids" {
  description = "HCP Terraform user IDs (user-xxxx) that receive workspace run emails across the HCP organisation. Set in the bootstrap workspace, not in Git. An empty list disables these managed notifications."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for id in var.notification_user_ids : can(regex("^user-[A-Za-z0-9]+$", id))])
    error_message = "Each notification recipient must be an HCP Terraform user ID in the form user-xxxx, not an email address."
  }
}

variable "vcs_oauth_token_id" {
  description = "Optional legacy HCP Terraform VCS OAuth token ID to attach repos during bootstrap (null = use GitHub App or attach via HCP Console)."
  type        = string
  default     = null
}

variable "vcs_github_app_installation_id" {
  description = "Optional HCP Terraform GitHub App installation ID (ghain-...) for VCS-connected workspaces."
  type        = string
  default     = null
}

variable "github_repo_identifier" {
  description = "GitHub repository identifier for VCS workspace links."
  type        = string
  default     = "erritum-poc-ai/landing-zone-aws"
}
