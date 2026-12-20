variable "naming_prefix" {
  description = "Organisation-wide naming prefix."
  type        = string
  default     = "erritum"
}

locals {
  selected_region = jsondecode(file("${path.module}/../../policies/region-boundary.json")).selected_region
}

# Compatibility assertion; this input cannot override the boundary.
# tflint-ignore: terraform_unused_declarations
variable "primary_region" {
  description = "Optional assertion of the project's selected AWS Region; defaults to the reviewed boundary when unset."
  type        = string
  default     = null

  validation {
    condition     = var.primary_region == null || var.primary_region == local.selected_region
    error_message = "The bootstrap Region must match the reviewed selected Region in policies/region-boundary.json."
  }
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

variable "enable_cloudflare_workspace" {
  description = "Optional: create the shared erritum-lz-cloudflare HCP workspace (working_directory = terraform/cloudflare, auto_apply = false, global_remote_state = false)."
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

variable "github_org" {
  description = "GitHub organisation slug owning onboarded application repositories."
  type        = string
  default     = "erritum-poc-ai"
}

variable "hcp_workloads_project_name" {
  description = "HCP Terraform project name grouping all application workload workspaces (separate from landing-zone-aws)."
  type        = string
  default     = "erritum-workloads"
}

variable "create_workloads_project" {
  description = "Explicitly create the erritum-workloads HCP project even before the first workload workspace is onboarded."
  type        = bool
  default     = false
}

variable "workload_workspaces" {
  description = <<-EOT
    Map of onboarded application workload HCP Terraform workspaces keyed by "<repo>-<env>".
    Defaults to empty map so zero workload workspaces are provisioned during Phase 0.
    Every workspace is placed in the erritum-workloads project with global_remote_state = false,
    OIDC dynamic AWS credentials, and read-only state-backup-readers access.
  EOT
  type = map(object({
    repo              = string
    environment       = string
    working_directory = optional(string, "infra")
    primary_region    = optional(string)
    apply_role_arn    = string
    plan_role_arn     = optional(string, null)
    auto_apply        = optional(bool, false)
    vcs_enabled       = optional(bool, false)
    vcs_branch        = optional(string, "main")
    create_ci_team    = optional(bool, false)
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.workload_workspaces :
      k == "${v.repo}-${v.environment}" &&
      can(regex("^[a-z0-9][a-z0-9-]*$", v.repo)) &&
      contains(["dev", "staging", "prod", "sandbox"], v.environment) &&
      (v.primary_region == null || v.primary_region == local.selected_region)
    ])
    error_message = "Each workload workspace must have a valid key, repo and environment, and target only the project's selected Region."
  }

  validation {
    condition = alltrue([
      for k, v in var.workload_workspaces :
      v.environment != "prod" || (v.plan_role_arn != null && v.auto_apply == false)
    ])
    error_message = "Production workload workspaces must supply a dedicated read-only plan_role_arn and set auto_apply = false."
  }

  validation {
    condition = alltrue([
      for k, v in var.workload_workspaces :
      !(v.create_ci_team && v.vcs_enabled)
    ])
    error_message = "Workload workspaces with create_ci_team = true (ADR 0007 GitHub Actions API-driven runs) must set vcs_enabled = false to avoid duplicate runs."
  }
}

variable "workload_baseline_workspaces" {
  description = <<-EOT
    Optional map of platform-owned workload-baseline HCP Terraform workspaces keyed by "<repo>-<env>".
    Each entry provisions an isolated workspace in the landing-zone-aws HCP project targeting
    terraform/workload-baseline (auto_apply = false, global_remote_state = false, tag "lz-workload-baseline"),
    read-only state-backup-readers access, and split plan/apply OIDC roles in the Management Account
    whose only permission is sts:AssumeRole into that exact target account's baseline role.
    Defaults to empty map so existing bootstrap state is unchanged until opted in.
  EOT
  type = map(object({
    repo                = string
    environment         = string
    owner               = optional(string, "@erritum-poc-ai/platform")
    cost_centre         = string
    data_classification = string
    assume_role_name    = optional(string, "OrganizationAccountAccessRole")
    vcs_enabled         = optional(bool, false)
    vcs_branch          = optional(string, "main")
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.workload_baseline_workspaces :
      k == "${v.repo}-${v.environment}" &&
      length(k) <= 38 &&
      can(regex("^[a-z0-9][a-z0-9-]*$", v.repo)) &&
      contains(["dev", "staging", "prod", "sandbox"], v.environment) &&
      can(regex("^[a-z0-9][a-z0-9-]*$", v.cost_centre)) &&
      !startswith(upper(v.cost_centre), "REPLACE_ME") &&
      contains(["public", "internal", "confidential", "restricted"], v.data_classification) &&
      can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", v.assume_role_name))
    ])
    error_message = "Each workload baseline entry must use valid repo/env/cost_centre/data_classification values, a key <= 38 chars matching '<repo>-<env>', and a valid IAM assume_role_name."
  }
}

variable "workload_baseline_account_ids" {
  description = "Sensitive map of '<repo>-<env>' keys to verified 12-digit target workload AWS account IDs (supplied via sensitive HCP workspace variable; never committed to public Git)."
  type        = map(string)
  default     = {}
  sensitive   = true

  validation {
    condition = alltrue([
      for _, id in var.workload_baseline_account_ids :
      can(regex("^[0-9]{12}$", id))
    ])
    error_message = "Every value in workload_baseline_account_ids must be a 12-digit AWS account ID."
  }
}
