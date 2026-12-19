variable "selected_region" {
  description = "The reviewed AWS project's selected Region, supplied by platform configuration."
  type        = string
  default     = "ap-southeast-2"
}

variable "aws_region" {
  description = "Target AWS Region; must match the project's selected Region."
  type        = string
  default     = "ap-southeast-2"

  validation {
    condition     = var.aws_region == var.selected_region && can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)+-[0-9]+$", var.aws_region))
    error_message = "aws_region must match the approved selected_region."
  }
}

variable "repo_name" {
  description = "Exact GitHub repository name in erritum-poc-ai."
  type        = string
  default     = "example-payments-api"
}

variable "owner" {
  description = "Owning GitHub team or handle."
  type        = string
  default     = "@erritum-poc-ai/platform"
}

variable "environment" {
  description = "Deployment environment."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod", "sandbox"], var.environment)
    error_message = "environment must be one of: dev, staging, prod, sandbox."
  }
}

variable "cost_centre" {
  description = "Cost-centre tag matching registry/repos.yaml."
  type        = string
  default     = "REPLACE_ME_CC_PAYMENTS"
}

variable "data_classification" {
  description = "Data classification tier."
  type        = string
  default     = "confidential"

  validation {
    condition     = contains(["public", "internal", "confidential", "restricted"], var.data_classification)
    error_message = "data_classification must be one of: public, internal, confidential, restricted."
  }
}
