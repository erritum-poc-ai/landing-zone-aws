locals {
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.hcp[0].arn : var.existing_oidc_provider_arn
  sub_prefix        = "organization:${var.hcp_organization}:project:${var.hcp_project}:workspace:${var.hcp_workspace_name}:run_phase"
}

resource "aws_iam_openid_connect_provider" "hcp" {
  count = var.create_oidc_provider ? 1 : 0

  url             = "https://${var.hcp_hostname}"
  client_id_list  = [var.oidc_audience]
  thumbprint_list = length(var.oidc_thumbprint_list) > 0 ? var.oidc_thumbprint_list : null

  tags = var.tags
}

# ------------------------------------------------------------------------------
# Trust policy for primary (single or apply-phase) role
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "apply_trust" {
  statement {
    sid     = "AllowHCPTerraformOIDC"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.hcp_hostname}:aud"
      values   = [var.oidc_audience]
    }

    condition {
      test     = var.enable_plan_apply_split ? "StringEquals" : "StringLike"
      variable = "${var.hcp_hostname}:sub"
      values   = [var.enable_plan_apply_split ? "${local.sub_prefix}:apply" : "${local.sub_prefix}:*"]
    }
  }
}

resource "aws_iam_role" "apply" {
  name                 = var.enable_plan_apply_split ? "${var.role_name}-apply" : var.role_name
  path                 = var.role_path
  description          = "HCP Terraform OIDC deploy role for workspace ${var.hcp_workspace_name}."
  assume_role_policy   = data.aws_iam_policy_document.apply_trust.json
  max_session_duration = var.max_session_duration
  permissions_boundary = var.permissions_boundary_arn

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "apply_managed" {
  for_each = toset(var.apply_managed_policy_arns)

  role       = aws_iam_role.apply.name
  policy_arn = each.value
}

resource "aws_iam_role_policy" "apply_inline" {
  count = var.apply_inline_policy_json != null ? 1 : 0

  name   = "${aws_iam_role.apply.name}-inline"
  role   = aws_iam_role.apply.id
  policy = var.apply_inline_policy_json
}

# ------------------------------------------------------------------------------
# Optional separate read-only plan role (recommended for prod & platform layers)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "plan_trust" {
  count = var.enable_plan_apply_split ? 1 : 0

  statement {
    sid     = "AllowHCPTerraformOIDCPlan"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.hcp_hostname}:aud"
      values   = [var.oidc_audience]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.hcp_hostname}:sub"
      values   = ["${local.sub_prefix}:plan"]
    }
  }
}

resource "aws_iam_role" "plan" {
  count = var.enable_plan_apply_split ? 1 : 0

  name                 = "${var.role_name}-plan"
  path                 = var.role_path
  description          = "HCP Terraform read-only OIDC plan role for workspace ${var.hcp_workspace_name}."
  assume_role_policy   = data.aws_iam_policy_document.plan_trust[0].json
  max_session_duration = var.max_session_duration
  permissions_boundary = var.permissions_boundary_arn

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "plan_managed" {
  for_each = var.enable_plan_apply_split ? toset(var.plan_managed_policy_arns) : toset([])

  role       = aws_iam_role.plan[0].name
  policy_arn = each.value
}

resource "aws_iam_role_policy" "plan_inline" {
  count = var.enable_plan_apply_split && var.plan_inline_policy_json != null ? 1 : 0

  name   = "${aws_iam_role.plan[0].name}-inline"
  role   = aws_iam_role.plan[0].id
  policy = var.plan_inline_policy_json
}
