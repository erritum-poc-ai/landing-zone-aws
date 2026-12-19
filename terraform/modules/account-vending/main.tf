locals {
  mandatory_tags = {
    org                 = "erritum-poc-ai"
    repo                = var.repo
    owner               = var.owner
    environment         = var.environment
    cost-centre         = var.cost_centre
    managed-by          = "terraform"
    data-classification = var.data_classification
  }
}

resource "aws_organizations_account" "this" {
  name                       = var.account_name
  email                      = var.email
  parent_id                  = var.parent_ou_id
  role_name                  = var.bootstrap_role_name
  iam_user_access_to_billing = "ALLOW"
  close_on_deletion          = var.close_on_deletion

  tags = merge(local.mandatory_tags, var.extra_tags)

  lifecycle {
    prevent_destroy = false
    ignore_changes  = [role_name, iam_user_access_to_billing]
  }
}

# Retain this exact address when migrating the legacy boolean to the generic
# input. Removing an opt-in is blocked rather than silently disabling a Region.
resource "aws_account_region" "melbourne" {
  count = var.enable_melbourne_region || contains(var.opt_in_regions, "ap-southeast-4") ? 1 : 0

  account_id  = aws_organizations_account.this.id
  region_name = "ap-southeast-4"
  enabled     = true

  lifecycle {
    prevent_destroy = true
  }
}

# An opt-in does not grant deployment permission; managed SCP/RCP controls and
# the platform's approved boundary still apply. Default is no opt-in.
resource "aws_account_region" "selected" {
  for_each = setsubtract(var.opt_in_regions, toset(["ap-southeast-4"]))

  account_id  = aws_organizations_account.this.id
  region_name = each.value
  enabled     = true

  lifecycle {
    prevent_destroy = true
  }
}
