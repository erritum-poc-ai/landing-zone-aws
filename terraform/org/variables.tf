variable "naming_prefix" {
  description = "Organisation-wide naming prefix."
  type        = string
  default     = "erritum"
}

variable "primary_region" {
  description = "Primary AWS region."
  type        = string
  default     = "ap-southeast-2"
}

variable "allowed_regions" {
  description = "AWS regions allowed by the region-restriction SCP (confirmed Australia-only at Gate 0)."
  type        = list(string)
  default     = ["ap-southeast-2", "ap-southeast-4"]
}

variable "account_email_domain" {
  description = "Email domain for member accounts using <prefix>+<account-name>@<domain> (supplied via HCP Terraform workspace variable — never committed to a public repo)."
  type        = string
  default     = "replace-me-email-domain.invalid"
}

variable "account_email_prefix" {
  description = "Local-part prefix for plus-addressed account emails (<prefix>+<account-name>@<domain>; supplied via HCP Terraform workspace variable)."
  type        = string
  default     = "aws"
}

variable "owner" {
  description = "Owning GitHub team for core platform resources."
  type        = string
  default     = "@erritum-poc-ai/platform"
}

variable "cost_centre" {
  description = "Platform cost-centre tag value."
  type        = string
  default     = "platform-poc"
}

variable "workload_accounts" {
  description = <<-EOT
    Map of onboarded application workload accounts to vend (mirror of active entries in registry/repos.yaml).
    Key format: "<repo>-<env>" (e.g. "payments-api-prod").
    Defaults to empty map so EXAMPLE registry entries are never accidentally vended.
  EOT
  type = map(object({
    repo                    = string
    environment             = string
    owner                   = string
    cost_centre             = string
    data_classification     = string
    enable_melbourne_region = optional(bool, false)
    shared_vpc_id           = optional(string, "none")
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.workload_accounts :
      contains(["dev", "staging", "prod", "sandbox"], v.environment)
    ])
    error_message = "Every workload account environment must be one of: dev, staging, prod, sandbox."
  }
}
