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

variable "hcp_organization" {
  description = "HCP Terraform organisation slug for named remote-state lookup of erritum-lz-org."
  type        = string
  default     = "erritum-poc-ai"
}

variable "org_workspace_name" {
  description = "Workspace name of the org layer."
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

variable "log_archive_execution_role_arn" {
  description = "IAM role ARN in erritum-log-archive assumed by the security layer."
  type        = string
  default     = "arn:aws:iam::REPLACE_ME_LOG_ARCHIVE_ACCOUNT_ID:role/erritum-lz-security-execution"
}

variable "audit_execution_role_arn" {
  description = "IAM role ARN in erritum-audit assumed by the security layer."
  type        = string
  default     = "arn:aws:iam::REPLACE_ME_AUDIT_ACCOUNT_ID:role/erritum-lz-security-execution"
}

variable "log_archive_bucket_name" {
  description = "Globally unique lowercase S3 bucket name for Organisation CloudTrail logs (replace placeholder before live apply)."
  type        = string
  default     = "replace-me-erritum-log-archive-bucket"
}

variable "log_retention_days" {
  description = "Retention period in days for CloudTrail & Config logs in log-archive (Gate 0 confirmed: 365 days for POC)."
  type        = number
  default     = 365

  validation {
    condition     = var.log_retention_days >= 90
    error_message = "log_retention_days must be at least 90 days."
  }
}

variable "object_lock_mode" {
  description = "S3 Object Lock default retention mode (GOVERNANCE for POC; COMPLIANCE for regulated prod)."
  type        = string
  default     = "GOVERNANCE"

  validation {
    condition     = contains(["GOVERNANCE", "COMPLIANCE"], var.object_lock_mode)
    error_message = "object_lock_mode must be GOVERNANCE or COMPLIANCE."
  }
}

variable "enable_guardduty" {
  description = "Enable Amazon GuardDuty delegated admin in audit account (30-day free trial, then metered — directional estimate ~$5-$30/mo for POC)."
  type        = bool
  default     = true
}

variable "enable_security_hub" {
  description = "Enable AWS Security Hub delegated admin in audit account (directional estimate ~$5-$20/mo for POC)."
  type        = bool
  default     = true
}

variable "enable_inspector" {
  description = "Enable Amazon Inspector v2 delegated admin in audit account. Defaults OFF for POC frugality (billed per scanned instance/image/function)."
  type        = bool
  default     = false
}

variable "control_rollout_approved" {
  description = "Set only after the owner approves the cost, scope and prerequisite review in docs/aws-nine-controls.md."
  type        = bool
  default     = false
}

variable "trail_replica_key_arn" {
  description = "Melbourne key ARN from the verified destination vault."
  type        = string
}

variable "config_replica_key_arn" {
  description = "Melbourne key ARN from the verified destination vault."
  type        = string
}
