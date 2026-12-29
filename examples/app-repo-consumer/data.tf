# Account-local SSM Parameter Store lookups published into this workload account
# by `landing-zone-aws/terraform/modules/workload-account-baseline/`.
# App repos consume platform values locally from SSM at plan time instead of
# reading landing-zone Terraform remote state or querying the Management Account
# cross-account (see ADR 0002).

locals {
  lz_ssm_prefix = "/erritum/repos/${var.repo_name}/${var.environment}"
}

data "aws_caller_identity" "current" {}

data "aws_ssm_parameter" "account_id" {
  with_decryption = true
  name            = "${local.lz_ssm_prefix}/account_id"
}

data "aws_ssm_parameter" "deploy_role_arn" {
  with_decryption = true
  name            = "${local.lz_ssm_prefix}/deploy_role_arn"
}

data "aws_ssm_parameter" "primary_region" {
  with_decryption = true
  name            = "${local.lz_ssm_prefix}/primary_region"

  lifecycle {
    postcondition {
      condition     = self.value == var.aws_region
      error_message = "The workload Region published in SSM does not match the configured AWS Region."
    }
  }
}

# Phase 2 networking stub: returns "none" in Phase 1 until shared hub-spoke is enabled.
data "aws_ssm_parameter" "shared_vpc_id" {
  with_decryption = true
  name            = "${local.lz_ssm_prefix}/shared_vpc_id"
}

# Guard against deploying to the wrong AWS account if workspace variables are misconfigured.
check "account_id_matches_landing_zone" {
  assert {
    condition     = data.aws_caller_identity.current.account_id == data.aws_ssm_parameter.account_id.value
    error_message = "Authenticated AWS account does not match the account registered in landing-zone-aws SSM!"
  }
}
