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

# Optional enablement of the ap-southeast-4 (Melbourne) opt-in region.
# Requires AWS Account Management trusted access enabled in AWS Organizations.
resource "aws_account_region" "melbourne" {
  count = var.enable_melbourne_region ? 1 : 0

  account_id  = aws_organizations_account.this.id
  region_name = "ap-southeast-4"
  enabled     = true
}
