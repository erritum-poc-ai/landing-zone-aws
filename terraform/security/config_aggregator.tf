# ==============================================================================
# AWS Config Organisation Aggregator (Delegated to erritum-audit)
# ==============================================================================

resource "aws_organizations_delegated_administrator" "config" {
  account_id        = local.audit_account
  service_principal = "config.amazonaws.com"
}

resource "aws_organizations_delegated_administrator" "config_multiaccount" {
  account_id        = local.audit_account
  service_principal = "config-multiaccountsetup.amazonaws.com"
}

data "aws_iam_policy_document" "config_aggregator_trust" {
  statement {
    sid     = "AllowAWSConfigService"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.audit_account]
    }
  }
}

resource "aws_iam_role" "config_aggregator" {
  provider = aws.audit

  name               = "${var.naming_prefix}-config-org-aggregator"
  description        = "Service role allowing AWS Config in erritum-audit to aggregate live resource inventory across the AWS Organization."
  assume_role_policy = data.aws_iam_policy_document.config_aggregator_trust.json
}

resource "aws_iam_role_policy_attachment" "config_aggregator" {
  provider = aws.audit

  role       = aws_iam_role.config_aggregator.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSConfigRoleForOrganizations"
}

resource "aws_config_configuration_aggregator" "org" {
  provider = aws.audit

  name = "${var.naming_prefix}-org-aggregator"

  organization_aggregation_source {
    all_regions = true
    role_arn    = aws_iam_role.config_aggregator.arn
  }

  depends_on = [
    aws_organizations_delegated_administrator.config,
    aws_organizations_delegated_administrator.config_multiaccount,
    aws_iam_role_policy_attachment.config_aggregator
  ]
}
