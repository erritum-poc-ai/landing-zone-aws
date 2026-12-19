# ==============================================================================
# AWS Organizations, Organisational Units (OUs) & Account Vending
# ==============================================================================

resource "aws_organizations_organization" "this" {
  feature_set = "ALL"

  enabled_policy_types = [
    "RESOURCE_CONTROL_POLICY",
    "SERVICE_CONTROL_POLICY",
    "TAG_POLICY"
  ]

  aws_service_access_principals = [
    "account-access.amazonaws.com",
    "account.amazonaws.com",
    "cloudtrail.amazonaws.com",
    "compute-optimizer.amazonaws.com",
    "config.amazonaws.com",
    "config-multiaccountsetup.amazonaws.com",
    "cost-optimization-hub.bcm.amazonaws.com",
    "guardduty.amazonaws.com",
    "iam.amazonaws.com",
    "inspector2.amazonaws.com",
    "notifications.amazonaws.com",
    "securityhub.amazonaws.com",
    "sso.amazonaws.com",
    "tagpolicies.tag.amazonaws.com"
  ]
}

locals {
  root_id = aws_organizations_organization.this.roots[0].id
}

# ------------------------------------------------------------------------------
# Organisational Units (AWS Security Reference Architecture layout — ADR 0003)
# ------------------------------------------------------------------------------
resource "aws_organizations_organizational_unit" "security" {
  name      = "Security"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "infrastructure" {
  name      = "Infrastructure"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "workloads" {
  name      = "Workloads"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "workloads_env" {
  for_each = toset(["dev", "staging", "prod"])

  name      = each.key
  parent_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_organizational_unit" "sandbox" {
  name      = "Sandbox"
  parent_id = local.root_id
}

locals {
  ou_by_env = {
    dev     = aws_organizations_organizational_unit.workloads_env["dev"].id
    staging = aws_organizations_organizational_unit.workloads_env["staging"].id
    prod    = aws_organizations_organizational_unit.workloads_env["prod"].id
    sandbox = aws_organizations_organizational_unit.sandbox.id
  }
}

# ------------------------------------------------------------------------------
# Core Platform Accounts
# ------------------------------------------------------------------------------
module "account_log_archive" {
  source = "../modules/account-vending"

  account_name        = "${var.naming_prefix}-log-archive"
  email               = "${var.account_email_prefix}+${var.naming_prefix}-log-archive@${var.account_email_domain}"
  parent_ou_id        = aws_organizations_organizational_unit.security.id
  repo                = "landing-zone-aws"
  owner               = var.owner
  environment         = "prod"
  cost_centre         = var.cost_centre
  data_classification = "confidential"
}

module "account_audit" {
  source = "../modules/account-vending"

  account_name        = "${var.naming_prefix}-audit"
  email               = "${var.account_email_prefix}+${var.naming_prefix}-audit@${var.account_email_domain}"
  parent_ou_id        = aws_organizations_organizational_unit.security.id
  repo                = "landing-zone-aws"
  owner               = var.owner
  environment         = "prod"
  cost_centre         = var.cost_centre
  data_classification = "confidential"
}

module "account_shared_services" {
  source = "../modules/account-vending"

  account_name        = "${var.naming_prefix}-shared-services"
  email               = "${var.account_email_prefix}+${var.naming_prefix}-shared-services@${var.account_email_domain}"
  parent_ou_id        = aws_organizations_organizational_unit.infrastructure.id
  repo                = "landing-zone-aws"
  owner               = var.owner
  environment         = "prod"
  cost_centre         = var.cost_centre
  data_classification = "internal"
}

# ------------------------------------------------------------------------------
# Onboarded Application Workload Accounts (1 account per repo + env; prod isolated)
# ------------------------------------------------------------------------------
module "workload_accounts" {
  source   = "../modules/account-vending"
  for_each = var.workload_accounts

  account_name            = "${var.naming_prefix}-${each.value.repo}-${each.value.environment}"
  email                   = "${var.account_email_prefix}+${var.naming_prefix}-${each.value.repo}-${each.value.environment}@${var.account_email_domain}"
  parent_ou_id            = local.ou_by_env[each.value.environment]
  repo                    = each.value.repo
  owner                   = each.value.owner
  environment             = each.value.environment
  cost_centre             = each.value.cost_centre
  data_classification     = each.value.data_classification
  selected_region         = local.selected_region
  enable_melbourne_region = each.value.enable_melbourne_region
  opt_in_regions          = each.value.opt_in_regions
}
