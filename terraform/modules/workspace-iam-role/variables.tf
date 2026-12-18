variable "hcp_organization" {
  description = "HCP Terraform organisation name (e.g. erritum-poc-ai)."
  type        = string
}

variable "hcp_project" {
  description = "HCP Terraform project name containing the workspace (e.g. 'Default Project' or 'landing-zone')."
  type        = string
  default     = "Default Project"
}

variable "hcp_workspace_name" {
  description = "Exact HCP Terraform workspace name allowed to assume this role."
  type        = string
}

variable "role_name" {
  description = "Base IAM role name (for split mode, -plan and -apply suffixes are appended)."
  type        = string
}

variable "role_path" {
  description = "IAM path for grouping platform/workspace roles (enables scoped iam:PassRole boundaries)."
  type        = string
  default     = "/erritum/hcp-workspaces/"
}

variable "create_oidc_provider" {
  description = "Set true once per AWS account to create the app.terraform.io OIDC provider; set false and supply existing_oidc_provider_arn for additional roles in the same account."
  type        = bool
  default     = true
}

variable "existing_oidc_provider_arn" {
  description = "Existing HCP Terraform OIDC provider ARN when create_oidc_provider is false."
  type        = string
  default     = null
}

variable "hcp_hostname" {
  description = "HCP Terraform hostname without https:// prefix."
  type        = string
  default     = "app.terraform.io"
}

variable "oidc_audience" {
  description = "OIDC audience (must match TFC_AWS_WORKLOAD_IDENTITY_AUDIENCE; defaults to aws.workload.identity)."
  type        = string
  default     = "aws.workload.identity"
}

variable "oidc_thumbprint_list" {
  description = "Optional custom CA thumbprints. AWS verifies app.terraform.io via trusted root CAs; leave empty unless required by a custom TFE instance."
  type        = list(string)
  default     = []
}

variable "enable_plan_apply_split" {
  description = "When true, creates separate read-only plan (run_phase:plan) and write apply (run_phase:apply) IAM roles."
  type        = bool
  default     = false
}

variable "apply_managed_policy_arns" {
  description = "Least-privilege AWS or customer managed policy ARNs attached to the deploy/apply role."
  type        = list(string)
  default     = []
}

variable "apply_inline_policy_json" {
  description = "Optional least-privilege inline IAM policy JSON for the deploy/apply role. Must be validated with IAM Access Analyzer validate-policy before live apply."
  type        = string
  default     = null
}

variable "plan_managed_policy_arns" {
  description = "Managed policy ARNs attached to the read-only plan role when enable_plan_apply_split is true."
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
}

variable "plan_inline_policy_json" {
  description = "Optional inline IAM policy JSON for the plan role (e.g. scoped sts:AssumeRole for cross-account read-only plans)."
  type        = string
  default     = null
}

variable "permissions_boundary_arn" {
  description = "Optional IAM permissions boundary ARN capping maximum permissions of the workspace deploy role."
  type        = string
  default     = null
}

variable "max_session_duration" {
  description = "Maximum STS session duration in seconds (3600 = 1 hour, aligning with STS role-chaining limits)."
  type        = number
  default     = 3600

  validation {
    condition     = var.max_session_duration >= 3600 && var.max_session_duration <= 43200
    error_message = "max_session_duration must be between 3600 and 43200 seconds."
  }
}

variable "tags" {
  description = "Tags applied to created IAM resources (provider default_tags also apply)."
  type        = map(string)
  default     = {}
}
