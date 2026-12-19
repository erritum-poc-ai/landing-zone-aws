variable "account_name" {
  description = "Full AWS account name following <prefix>-<purpose> or <prefix>-<repo>-<env>."
  type        = string
}

variable "email" {
  description = "Unique root email address for the AWS account (e.g. aws+<account_name>@<domain>)."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.email))
    error_message = "email must be a valid email address format."
  }
}

variable "parent_ou_id" {
  description = "Target AWS Organizations OU ID (or Root ID) where the account will be placed."
  type        = string
}

variable "bootstrap_role_name" {
  description = "Initial cross-account bootstrap role created by AWS Organizations in the member account."
  type        = string
  default     = "OrganizationAccountAccessRole"
}

variable "close_on_deletion" {
  description = "Whether destroying the Terraform resource closes the AWS account. Keep false to avoid accidental irreversible closure."
  type        = bool
  default     = false
}

variable "selected_region" {
  description = "The explicitly approved selected Region of this AWS project."
  type        = string
  default     = "ap-southeast-2"
  validation {
    condition     = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)+-[0-9]+$", var.selected_region))
    error_message = "selected_region must be an AWS Region code."
  }
}

variable "opt_in_regions" {
  description = "Optional account Region opt-in, separate from deployment authorization. Only the selected Region is permitted."
  type        = set(string)
  default     = []
  nullable    = false
  validation {
    condition     = alltrue([for region in var.opt_in_regions : region == var.selected_region])
    error_message = "An account Region opt-in may only target the approved selected Region."
  }
}

variable "enable_melbourne_region" {
  description = "Deprecated: use opt_in_regions. Kept for compatible migration of existing managed opt-ins."
  type        = bool
  default     = false
  nullable    = false

  validation {
    condition     = !var.enable_melbourne_region || var.selected_region == "ap-southeast-4"
    error_message = "The legacy opt-in can only be used if ap-southeast-4 is already the approved selected Region."
  }
}

variable "repo" {
  description = "Owning GitHub repository name (or 'landing-zone-aws' for core platform accounts)."
  type        = string
}

variable "owner" {
  description = "Owning GitHub team or handle."
  type        = string
}

variable "environment" {
  description = "Environment classification for the account."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod", "sandbox"], var.environment)
    error_message = "environment must be one of: dev, staging, prod, sandbox."
  }
}

variable "cost_centre" {
  description = "Cost-centre tag value."
  type        = string
}

variable "data_classification" {
  description = "Data classification tier."
  type        = string
  default     = "internal"

  validation {
    condition     = contains(["public", "internal", "confidential", "restricted"], var.data_classification)
    error_message = "data_classification must be one of: public, internal, confidential, restricted."
  }
}

variable "extra_tags" {
  description = "Optional additional tags merged with the 7 mandatory organisation tags."
  type        = map(string)
  default     = {}
}
