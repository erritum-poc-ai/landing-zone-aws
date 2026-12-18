# ==============================================================================
# FinOps: AWS Cost Allocation Tags Activation (Issue #4)
# ==============================================================================
# Activates all 7 mandatory organisation tag keys in AWS Cost Explorer / Budgets.
# Note: AWS only allows activating a user-defined cost allocation tag after at
# least one tagged resource has been observed by AWS Billing (~24h after first
# resource creation). Flip `enable_cost_allocation_tags = true` once seen.

locals {
  finops_cost_allocation_tag_keys = toset([
    "org",
    "repo",
    "owner",
    "environment",
    "cost-centre",
    "managed-by",
    "data-classification"
  ])
}

resource "aws_ce_cost_allocation_tag" "mandatory" {
  for_each = var.enable_cost_allocation_tags ? local.finops_cost_allocation_tag_keys : toset([])

  tag_key = each.key
  status  = "Active"
}
