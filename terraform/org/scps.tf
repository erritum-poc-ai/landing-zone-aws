# ==============================================================================
# Service Control Policies (SCPs)
# ==============================================================================
# AWS Limits: max 5 SCPs per OU/account, max 5,120 characters per SCP document.
# Note: SCPs NEVER apply to the AWS Management Account — keep zero workloads there.
# Validate policy documents with `aws accessanalyzer validate-policy --policy-type
# SERVICE_CONTROL_POLICY` before live apply.

data "aws_iam_policy_document" "baseline_guardrails" {
  statement {
    sid       = "DenyLeavingOrganization"
    effect    = "Deny"
    actions   = ["organizations:LeaveOrganization"]
    resources = ["*"]
  }

  statement {
    sid    = "DenyDisablingSecurityBaseline"
    effect = "Deny"
    actions = [
      "cloudtrail:DeleteTrail",
      "cloudtrail:StopLogging",
      "cloudtrail:UpdateTrail",
      "config:DeleteConfigRule",
      "config:DeleteConfigurationRecorder",
      "config:DeleteDeliveryChannel",
      "config:StopConfigurationRecorder",
      "guardduty:DeleteDetector",
      "guardduty:DisassociateFromAdministratorAccount",
      "guardduty:StopMonitoringMembers",
      "guardduty:UpdateDetector",
      "securityhub:DeleteInvitations",
      "securityhub:DisableSecurityHub",
      "securityhub:DisassociateFromAdministratorAccount",
      "inspector2:Disable",
      "s3:PutAccountPublicAccessBlock"
    ]
    resources = ["*"]

    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values = [
        "arn:aws:iam::*:role/OrganizationAccountAccessRole",
        "arn:aws:iam::*:role/${var.naming_prefix}-lz-security-execution"
      ]
    }
  }

  statement {
    sid       = "DenyRootUserInMemberAccounts"
    effect    = "Deny"
    actions   = ["*"]
    resources = ["*"]

    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::*:root"]
    }
  }

  statement {
    sid    = "DenyStaticIAMUsersAndAccessKeys"
    effect = "Deny"
    actions = [
      "iam:CreateUser",
      "iam:CreateAccessKey",
      "iam:CreateLoginProfile"
    ]
    resources = ["*"]
  }
}

resource "aws_organizations_policy" "baseline_guardrails" {
  name        = "${var.naming_prefix}-baseline-guardrails"
  description = "Prevents leaving org, tampering with security telemetry, member root usage, and static IAM users/keys."
  type        = "SERVICE_CONTROL_POLICY"
  content     = data.aws_iam_policy_document.baseline_guardrails.json
}

# The selected Region comes from the reviewed shared boundary. This narrows the
# legacy two-Region ceiling; review its effect on existing workloads before apply.
# Global control-plane exceptions remain unchanged and require separate review.
data "aws_iam_policy_document" "region_restriction" {
  statement {
    sid    = "DenyDisallowedRegions"
    effect = "Deny"
    not_actions = [
      "account:*",
      "aws-portal:*",
      "billing:*",
      "budgets:*",
      "ce:*",
      "cloudfront:*",
      "cur:*",
      "freetier:*",
      "globalaccelerator:*",
      "health:*",
      "iam:*",
      "identitystore:*",
      "organizations:*",
      "pricing:*",
      "route53:*",
      "route53domains:*",
      "savingsplans:*",
      "shield:*",
      "signin:*",
      "sso:*",
      "sts:*",
      "support:*",
      "trustedadvisor:*",
      "uxc:*",
      "waf:*",
      "waf-regional:*",
      "wafv2:*"
    ]
    resources = ["*"]

    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestedRegion"
      values   = [local.selected_region]
    }
  }
}

resource "aws_organizations_policy" "region_restriction" {
  name        = "${var.naming_prefix}-region-restriction"
  description = "Restricts regional AWS operations to the approved selected Region; global-service exceptions apply."
  type        = "SERVICE_CONTROL_POLICY"
  content     = data.aws_iam_policy_document.region_restriction.json
}

locals {
  scp_target_ous = {
    security       = aws_organizations_organizational_unit.security.id
    infrastructure = aws_organizations_organizational_unit.infrastructure.id
    workloads      = aws_organizations_organizational_unit.workloads.id
    sandbox        = aws_organizations_organizational_unit.sandbox.id
  }
}

resource "aws_organizations_policy_attachment" "baseline_guardrails" {
  for_each = local.scp_target_ous

  policy_id = aws_organizations_policy.baseline_guardrails.id
  target_id = each.value
}

resource "aws_organizations_policy_attachment" "region_restriction" {
  for_each = local.scp_target_ous

  policy_id = aws_organizations_policy.region_restriction.id
  target_id = each.value
}
