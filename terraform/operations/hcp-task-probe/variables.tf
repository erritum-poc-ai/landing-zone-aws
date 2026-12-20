variable "enable_public_post" {
  description = "Keep false during initial deployment. Only consider true in a separately reviewed transition after verifying WAF association and handler safeguards."
  type        = bool
  default     = false
}

variable "owner" {
  description = "Owning team for mandatory resource tags."
  type        = string
  default     = "@erritum-poc-ai/platform"
}

variable "cost_centre" {
  description = "Approved cost centre for the disposable probe."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.cost_centre)) && !startswith(upper(var.cost_centre), "REPLACE_ME")
    error_message = "Provide an approved lowercase cost-centre code."
  }
}

variable "expected_account_id" {
  description = "Privately supplied, independently verified stock-compare dev project account ID."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "Provide the expected 12-digit project account ID."
  }
}

variable "secret_arn" {
  description = "Complete ARN of the separately created webhook HMAC secret; never the secret value."
  type        = string
  validation {
    condition     = can(regex("^arn:aws:secretsmanager:${local.selected_region}:[0-9]{12}:secret:[A-Za-z0-9/_+=.@-]+-[A-Za-z0-9]{6}$", var.secret_arn)) && startswith(var.secret_arn, "arn:aws:secretsmanager:${local.selected_region}:${var.expected_account_id}:secret:")
    error_message = "Provide a complete, exact Secrets Manager ARN in the selected Region and expected account."
  }
}

variable "expected_organization" {
  description = "Exact HCP organization expected in the signed task payload."
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,90}$", var.expected_organization))
    error_message = "Provide the exact HCP organization name."
  }
}

variable "expected_workspace" {
  description = "Exact HCP source workspace expected in the signed task payload; distinct from the probe state workspace."
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,90}$", var.expected_workspace))
    error_message = "Provide the exact HCP source workspace name."
  }
}

variable "expected_workspace_id" {
  description = "Immutable HCP source workspace ID expected in the signed task payload."
  type        = string
  validation {
    condition     = can(regex("^ws-[A-Za-z0-9]{16}$", var.expected_workspace_id))
    error_message = "Provide the exact source workspace ID."
  }
}
