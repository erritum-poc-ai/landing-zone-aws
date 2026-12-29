variable "primary_region" {
  description = "Selected AWS Region for the landing-zone posture checker."
  type        = string
  default     = "ap-southeast-2"
}

variable "audit_account_id" {
  description = "AWS audit account that hosts the checker."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.audit_account_id))
    error_message = "Provide a 12-digit audit account ID."
  }
}

variable "reader_roles" {
  description = "Exact ARNs of the management and log archive read-only roles that trust the checker."
  type = object({
    management = string
    archive    = string
  })

  validation {
    condition     = alltrue([for arn in values(var.reader_roles) : can(regex("^arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_/-]+$", arn))])
    error_message = "Provide explicit AWS IAM role ARNs, with no wildcard or account-root principals."
  }
}

variable "hcp_token_secret_arn" {
  description = "Optional full ARN of a same-account Secrets Manager secret with a dedicated read-only HCP Terraform token. Leave null if scoped access is unavailable. Set the SecretString outside Terraform."
  type        = string
  default     = null

  validation {
    condition     = var.hcp_token_secret_arn == null || can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[A-Za-z0-9+=,.@_/-]+$", var.hcp_token_secret_arn))
    error_message = "Provide the complete Secrets Manager secret ARN, not the token value or an ARN pattern."
  }
}

variable "hcp_token_kms_key_arn" {
  description = "Optional exact KMS key ARN if the HCP token secret uses a customer-managed key."
  type        = string
  default     = null

  validation {
    condition     = var.hcp_token_kms_key_arn == null || can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[A-Za-z0-9-]+$", var.hcp_token_kms_key_arn))
    error_message = "Provide a KMS key ARN, not an alias or ARN pattern."
  }
}

variable "backup_marker_role" {
  description = "Optional log-archive cross-account role that reads only backup marker objects."
  type        = string
  default     = null
}

variable "backup_marker_bucket" {
  description = "Optional log-archive bucket containing non-secret state-backup markers."
  type        = string
  default     = null
}

variable "backup_workspace_ids" {
  description = "Optional expected workspace name to immutable ID mapping, matching the exporter."
  type        = map(string)
  default     = null
}

variable "lambda_reserved_concurrency" {
  description = "Optional reserved concurrency for accounts with quota headroom. Null uses the account's unreserved pool."
  type        = number
  default     = null

  validation {
    condition     = var.lambda_reserved_concurrency == null ? true : (var.lambda_reserved_concurrency >= 1 && floor(var.lambda_reserved_concurrency) == var.lambda_reserved_concurrency)
    error_message = "Set a positive whole number or leave null to use unreserved concurrency."
  }
}

variable "schedule_enabled" {
  description = "Enable daily invocation after a successful manual test and SNS subscription confirmation."
  type        = bool
  default     = false
}

variable "missed_run_notifications_enabled" {
  description = "Enable missing-run email actions only after the first scheduled heartbeat has been observed."
  type        = bool
  default     = false
}

variable "hcp_workspaces" {
  description = "Expected platform workspaces scoped for read-only approval and drift coverage."
  type        = list(string)
  default     = ["erritum-lz-bootstrap", "erritum-lz-org", "erritum-lz-identity", "erritum-lz-security", "erritum-lz-posture"]
}

variable "control_rollout_approved" {
  description = "Set only after the owner approves the cost, scope and prerequisite review in docs/aws-nine-controls.md."
  type        = bool
  default     = false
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
    condition     = can(regex("^arn:aws:signer:ap-southeast-2:${var.audit_account_id}:/signing-profiles/erritum_posture/[a-zA-Z0-9]+$", var.trusted_profile_version_arn))
    error_message = "Pin the approved local signing profile version for this function."
  }
}

variable "release" {
  type        = object({ key = string, version = string, sha256 = string })
  description = "Immutable signed object and base64 SHA-256 of its signed bytes."
  validation {
    condition     = can(regex("^signed/posture/[a-zA-Z0-9_.-]+$", var.release.key)) && length(trimspace(var.release.version)) > 0 && var.release.version != "null" && can(regex("^[a-zA-Z0-9+/]{43}=$", var.release.sha256))
    error_message = "A versioned signed release with a valid digest is required."
  }
}
