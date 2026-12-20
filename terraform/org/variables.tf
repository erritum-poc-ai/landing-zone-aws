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
    error_message = "primary_region must match the reviewed selected Region in policies/region-boundary.json."
  }
}

# Compatibility assertion; this input cannot override the boundary.
# tflint-ignore: terraform_unused_declarations
variable "allowed_regions" {
  description = "Deprecated compatibility input. If set, it must exactly match the single selected Region boundary."
  type        = list(string)
  default     = null

  validation {
    condition     = var.allowed_regions == null ? true : toset(var.allowed_regions) == toset([local.selected_region])
    error_message = "allowed_regions must be unset or contain only the selected Region in policies/region-boundary.json."
  }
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
    opt_in_regions          = optional(set(string), [])
    shared_vpc_id           = optional(string, "none")
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.workload_accounts :
      contains(["dev", "staging", "prod", "sandbox"], v.environment) &&
      alltrue([for region in v.opt_in_regions : region == local.selected_region]) &&
      (!v.enable_melbourne_region || local.selected_region == "ap-southeast-4")
    ])
    error_message = "Workload environments must be valid; any account Region opt-in must equal the project's selected Region."
  }
}

variable "enable_cost_allocation_tags" {
  description = "Activate the 7 mandatory tag keys as AWS Cost Allocation Tags for FinOps Cost Explorer reporting (enable once tagged billable resources appear in billing data, ~24h after first deploy)."
  type        = bool
  default     = false
}

variable "enable_poc_budget" {
  description = "Provision the organisation monthly POC AWS Budget (50 USD, alerts at 50/80/100%). Requires budget_alert_email set via sensitive HCP workspace variable."
  type        = bool
  default     = false
}

variable "poc_monthly_budget_amount" {
  description = "Monthly POC budget limit amount (Gate 0 confirmed: 50)."
  type        = string
  default     = "50"
}

variable "poc_monthly_budget_currency" {
  description = "Monthly POC budget currency (Gate 0 confirmed: USD)."
  type        = string
  default     = "USD"
}

variable "budget_alert_email" {
  description = "Alert email address for 50/80/100% budget notifications (supplied via sensitive HCP Terraform workspace variable — never committed to public Git)."
  type        = string
  default     = ""
  sensitive   = true
}

variable "retiring_workloads" {
  description = "Existing workload keys whose budget and central routing should be removed before separate AWS Organizations closure. Keep their workload_accounts entries; this input never closes or detaches an account."
  type        = set(string)
  default     = []

  validation {
    condition     = length(setsubtract(var.retiring_workloads, keys(var.workload_accounts))) == 0
    error_message = "Every retiring workload must retain its workload_accounts entry until its account ownership is separately reconciled."
  }
}

variable "workload_budgets" {
  description = <<-EOT
    Optional map of per-workload monthly alert-only AWS Budgets keyed by "<repo>-<env>".
    Each key must match an active entry in var.workload_accounts so the budget is scoped by
    LinkedAccount to that vended project without committing 12-digit account IDs to public Git.
    Defaults to empty map so existing org state is unchanged until opted in.
  EOT
  type = map(object({
    limit_amount = string
    limit_unit   = optional(string, "USD")
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.workload_budgets :
      can(regex("^[a-z0-9][a-z0-9-]*$", k)) &&
      can(tonumber(v.limit_amount)) &&
      tonumber(v.limit_amount) > 0 &&
      upper(v.limit_unit) == "USD"
    ])
    error_message = "Each workload budget key must be a lowercase slug with a positive numeric USD limit_amount."
  }
}
