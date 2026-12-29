variable "primary_region" {
  description = "Selected AWS Region."
  type        = string
  default     = "ap-southeast-2"
}

variable "archive_account_id" {
  description = "Expected log-archive account ID; the provider must resolve to this account."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.archive_account_id))
    error_message = "Provide the 12-digit log-archive account ID."
  }
}

variable "management_account_id" {
  description = "Management account owning the explicitly approved recovery principal."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id)) && var.management_account_id != var.archive_account_id
    error_message = "Provide a distinct 12-digit management account ID."
  }
}

variable "recovery_principal_arn" {
  description = "Exact, explicitly approved management-account IAM role allowed to assume the read-only recovery role."
  type        = string
  validation {
    condition = can(regex("^arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_/-]+$", var.recovery_principal_arn)) && startswith(
      var.recovery_principal_arn, "arn:aws:iam::${var.management_account_id}:role/"
    )
    error_message = "Supply a specific management-account IAM role ARN, with no wildcard or account-root principal."
  }
}

variable "audit_account_id" {
  description = "Audit account containing the existing daily posture runtime role."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.audit_account_id)) && var.audit_account_id != var.archive_account_id && var.audit_account_id != var.management_account_id
    error_message = "Provide an audit account ID distinct from the management and log-archive accounts."
  }
}

variable "hcp_workspaces" {
  description = "Explicit workspace name to immutable HCP workspace ID mapping, including this backup workspace."
  type        = map(string)
  validation {
    condition = length(var.hcp_workspaces) > 0 && length(distinct(values(var.hcp_workspaces))) == length(var.hcp_workspaces) && alltrue([
      for name, id in var.hcp_workspaces : can(regex("^[A-Za-z0-9_-]+$", name)) && can(regex("^ws-[A-Za-z0-9]+$", id))
    ])
    error_message = "Supply a nonempty map of workspace names to distinct ws- IDs."
  }
}

variable "hcp_secret_arn" {
  description = "Existing same-account Secrets Manager secret holding a dedicated state-read-only HCP token; never pass token contents."
  type        = string
  validation {
    condition     = can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[A-Za-z0-9+=,.@_/-]+$", var.hcp_secret_arn))
    error_message = "Supply the complete Secrets Manager secret ARN, not its contents."
  }
}

variable "hcp_secret_kms_key_arn" {
  description = "Optional exact KMS key ARN for the HCP secret. Null means an AWS-managed secret key."
  type        = string
  default     = null
  validation {
    condition = var.hcp_secret_kms_key_arn == null ? true : startswith(
      var.hcp_secret_kms_key_arn, "arn:aws:kms:${var.primary_region}:${var.archive_account_id}:key/"
    )
    error_message = "The optional HCP secret key must be in the same Region and log-archive account."
  }
}

variable "schedule_enabled" {
  description = "Enable only after the dedicated credential, recovery access, and a manual synthetic test are verified."
  type        = bool
  default     = false
}

variable "missing_alerts_enabled" {
  description = "Enable only after the first genuine scheduled success heartbeat."
  type        = bool
  default     = false
}

variable "control_rollout_approved" {
  description = "Set only after the owner approves the cost, scope and prerequisite review in docs/aws-nine-controls.md."
  type        = bool
  default     = false
}

variable "backup_replica_key_arn" {
  description = "Melbourne key ARN from the verified destination vault."
  type        = string
}

variable "runtime_cidr" {
  description = "Owner-approved RFC1918 /24 for this isolated runtime."
  type        = string
}

variable "runtime_zone_ids" {
  type        = tuple([string, string])
  description = "Ordered pair of approved Sydney AZ IDs."
}

# Trust is pinned independently of the application release manifest.
variable "trusted_profile_version_arn" {
  type        = string
  description = "Approved AWS Signer Lambda profile version from the release administrator."
  validation {
    condition     = can(regex("^arn:aws:signer:ap-southeast-2:${var.archive_account_id}:/signing-profiles/erritum_state_backup/[a-zA-Z0-9]+$", var.trusted_profile_version_arn))
    error_message = "Pin the approved local signing profile version for this function."
  }
}

variable "release" {
  type        = object({ key = string, version = string, sha256 = string })
  description = "Immutable signed object and base64 SHA-256 of its signed bytes."
  validation {
    condition     = can(regex("^signed/state_backup/[a-zA-Z0-9_.-]+$", var.release.key)) && length(trimspace(var.release.version)) > 0 && var.release.version != "null" && can(regex("^[a-zA-Z0-9+/]{43}=$", var.release.sha256))
    error_message = "A versioned signed release with a valid digest is required."
  }
}
