variable "naming_prefix" {
  description = "Organisation-wide naming prefix."
  type        = string
  default     = "erritum"

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.naming_prefix))
    error_message = "naming_prefix must contain only lowercase letters, digits, and hyphens."
  }
}

variable "repo" {
  description = "Exact GitHub repository slug in erritum-poc-ai (e.g. abs-explorer)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.repo))
    error_message = "repo must be a lowercase alphanumeric/hyphen GitHub repository slug."
  }
}

variable "environment" {
  description = "Target deployment environment (dev, staging, prod, or sandbox)."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod", "sandbox"], var.environment)
    error_message = "environment must be one of: dev, staging, prod, sandbox."
  }
}

variable "owner" {
  description = "Owning GitHub team or handle for mandatory resource tags."
  type        = string
}

variable "cost_centre" {
  description = "FinOps cost-centre code matching registry/repos.yaml (never REPLACE_ME*)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.cost_centre)) && !startswith(upper(var.cost_centre), "REPLACE_ME")
    error_message = "cost_centre must be a lowercase alphanumeric/hyphen code and must not start with REPLACE_ME."
  }
}

variable "data_classification" {
  description = "Data classification tier (public, internal, confidential, or restricted)."
  type        = string

  validation {
    condition     = contains(["public", "internal", "confidential", "restricted"], var.data_classification)
    error_message = "data_classification must be one of: public, internal, confidential, restricted."
  }
}

variable "selected_region" {
  description = "Approved selected Region for this project; pass the reviewed platform Region boundary."
  type        = string
  default     = "ap-southeast-2"
  validation {
    condition     = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)+-[0-9]+$", var.selected_region))
    error_message = "selected_region must be an AWS Region code."
  }
}

variable "primary_region" {
  description = "Region for workload-local SSM metadata; must match the project's approved selected Region."
  type        = string
  default     = "ap-southeast-2"

  validation {
    condition     = var.primary_region == var.selected_region
    error_message = "primary_region must match selected_region; use only the approved project Region."
  }
}

variable "shared_vpc_id" {
  description = "Phase 2 shared VPC ID published into account-local SSM Parameter Store ('none' in Phase 1)."
  type        = string
  default     = "none"
}

variable "expected_account_id" {
  description = "Optional 12-digit AWS account ID guard to prevent applying this baseline into the wrong account."
  type        = string
  default     = null

  validation {
    condition     = var.expected_account_id == null || can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "expected_account_id must be null or a 12-digit AWS account ID."
  }
}

variable "hcp_organization" {
  description = "HCP Terraform organisation slug."
  type        = string
  default     = "erritum-poc-ai"
}

variable "hcp_project" {
  description = "HCP Terraform project name containing the workload workspace."
  type        = string
  default     = "erritum-workloads"
}

variable "hcp_workspace_name" {
  description = "HCP Terraform workspace name (defaults to '<repo>-<environment>')."
  type        = string
  default     = null
}

variable "hcp_hostname" {
  description = "HCP Terraform hostname without https:// prefix."
  type        = string
  default     = "app.terraform.io"
}

variable "create_hcp_oidc_provider" {
  description = "Create the app.terraform.io OIDC provider in this account. Set false if already created."
  type        = bool
  default     = true
}

variable "existing_hcp_oidc_provider_arn" {
  description = "Existing HCP Terraform OIDC provider ARN when create_hcp_oidc_provider is false."
  type        = string
  default     = null
}

variable "enable_plan_apply_split" {
  description = "Provision separate read-only plan (run_phase:plan) and write apply (run_phase:apply) IAM roles. Always required for prod."
  type        = bool
  default     = true
}

variable "apply_managed_policy_arns" {
  description = "Least-privilege AWS or customer managed policy ARNs attached to the HCP Terraform apply role."
  type        = list(string)
  default     = []
}

variable "apply_inline_policy_json" {
  description = "Least-privilege inline IAM policy JSON attached to the HCP Terraform apply role (validate with IAM Access Analyzer)."
  type        = string
  default     = null
}

variable "plan_managed_policy_arns" {
  description = "Read-only managed policy ARNs attached to the HCP Terraform plan role when enable_plan_apply_split is true."
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
}

variable "plan_inline_policy_json" {
  description = "Optional inline IAM policy JSON attached to the HCP Terraform plan role."
  type        = string
  default     = null
}

variable "permissions_boundary_arn" {
  description = "Optional IAM permissions boundary ARN capping workload deploy roles."
  type        = string
  default     = null
}

variable "create_permissions_boundary" {
  description = "Opt-in: create and attach a prefix-scoped IAM permissions boundary capping this workload's deploy roles (recommended for shared non-prod accounts such as erritum-workloads-dev)."
  type        = bool
  default     = false
}

variable "iam_profiles" {
  description = "Optional list of platform-reviewed least-privilege IAM permission profiles attached to the HCP apply role (and matching artifact-deploy permissions on the GitHub Actions role when enabled). Allowed values: ssm-deploy-targets, spa-cloudfront-s3, http-api-lambda-apigw, scheduled-job."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for p in var.iam_profiles :
      contains(["ssm-deploy-targets", "spa-cloudfront-s3", "http-api-lambda-apigw", "scheduled-job"], p)
    ])
    error_message = "Each iam_profiles entry must be one of: ssm-deploy-targets, spa-cloudfront-s3, http-api-lambda-apigw, scheduled-job."
  }
}

variable "enable_github_oidc" {
  description = "Opt-in: provision a GitHub Actions OIDC provider and environment-pinned IAM role for application artifact deploys (S3 sync, CloudFront invalidation, Lambda code updates — never IAM/org mutations)."
  type        = bool
  default     = false
}

variable "create_github_oidc_provider" {
  description = "Create the token.actions.githubusercontent.com OIDC provider when enable_github_oidc is true."
  type        = bool
  default     = true
}

variable "existing_github_oidc_provider_arn" {
  description = "Existing GitHub Actions OIDC provider ARN when create_github_oidc_provider is false."
  type        = string
  default     = null
}

variable "github_org" {
  description = "GitHub organisation slug pinned in the GitHub Actions OIDC subject claim."
  type        = string
  default     = "erritum-poc-ai"
}

variable "github_sub_claim_prefix" {
  description = "Optional explicit GitHub Actions OIDC subject prefix (e.g. 'repo:org@<id>/repo@<id>' for GitHub immutable OIDC subjects). Defaults to 'repo:<github_org>/<repo>'."
  type        = string
  default     = null

  validation {
    condition     = var.github_sub_claim_prefix == null || can(regex("^repo:[A-Za-z0-9._@-]+/[A-Za-z0-9._@-]+$", var.github_sub_claim_prefix))
    error_message = "github_sub_claim_prefix must be null or match 'repo:<org>/<repo>' (optionally with immutable '@<id>' suffixes) and contain no wildcards."
  }
}

variable "github_environment" {
  description = "Exact GitHub Actions environment name pinned in the OIDC sub claim (defaults to var.environment; e.g. set 'production' when AWS env is 'prod')."
  type        = string
  default     = null

  validation {
    condition     = var.github_environment == null || can(regex("^[A-Za-z0-9._-]+$", var.github_environment))
    error_message = "github_environment must contain only letters, digits, dots, underscores, or hyphens."
  }
}

variable "github_deploy_managed_policy_arns" {
  description = "Least-privilege managed policy ARNs attached to the GitHub Actions artifact-deploy role."
  type        = list(string)
  default     = []
}

variable "github_deploy_inline_policy_json" {
  description = "Least-privilege inline IAM policy JSON attached to the GitHub Actions artifact-deploy role (validate with IAM Access Analyzer)."
  type        = string
  default     = null
}

variable "enable_s3_account_public_access_block" {
  description = "Enforce S3 account-level Public Access Block (all 4 flags true) in the workload account."
  type        = bool
  default     = true
}

variable "extra_tags" {
  description = "Optional extra tags merged onto baseline resources alongside the 7 mandatory tags."
  type        = map(string)
  default     = {}
}
