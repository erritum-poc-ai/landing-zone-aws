variable "naming_prefix" {
  description = "Organisation-wide naming prefix."
  type        = string
  default     = "erritum"
}

variable "primary_region" {
  description = "AWS region where IAM Identity Center is enabled."
  type        = string
  default     = "ap-southeast-2"
}

variable "hcp_organization" {
  description = "HCP Terraform organisation slug for named remote-state lookup of erritum-lz-org."
  type        = string
  default     = "erritum-poc-ai"
}

variable "org_workspace_name" {
  description = "Workspace name of the org layer (named-workspace remote state grant)."
  type        = string
  default     = "erritum-lz-org"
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

variable "create_identity_store_groups" {
  description = "Create baseline groups in the built-in IAM Identity Center directory (set false if synced via SCIM from an external IdP later)."
  type        = bool
  default     = true
}

variable "existing_group_ids" {
  description = "Existing Identity Store group IDs when create_identity_store_groups is false."
  type = object({
    platform_admins = optional(string, "REPLACE_ME_PLATFORM_ADMIN_GROUP_ID")
    deployers       = optional(string, "REPLACE_ME_DEPLOYER_GROUP_ID")
    read_only       = optional(string, "REPLACE_ME_READ_ONLY_GROUP_ID")
  })
  default = {}
}

variable "extra_account_assignments" {
  description = "Optional per-repo team group assignments to specific vended workload accounts."
  type = map(object({
    account_id     = string
    group_id       = string
    permission_set = string # "platform_admin" | "deployer" | "read_only"
  }))
  default = {}

  validation {
    condition = alltrue([
      for _, v in var.extra_account_assignments :
      contains(["platform_admin", "deployer", "read_only"], v.permission_set)
    ])
    error_message = "permission_set must be one of: platform_admin, deployer, read_only."
  }
}
