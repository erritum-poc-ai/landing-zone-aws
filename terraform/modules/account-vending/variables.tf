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

variable "enable_melbourne_region" {
  description = "Enable the ap-southeast-4 (Melbourne) opt-in region on this member account."
  type        = bool
  default     = false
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
