# ==============================================================================
# Delegated Security Services in erritum-audit:
#   - Amazon GuardDuty
#   - AWS Security Hub (AWS Foundational Security Best Practices)
#   - Amazon Inspector v2 (opt-in; defaults OFF for POC frugality)
# ==============================================================================

# ------------------------------------------------------------------------------
# GuardDuty
# ------------------------------------------------------------------------------
resource "aws_guardduty_organization_admin_account" "audit" {
  count = var.enable_guardduty ? 1 : 0

  admin_account_id = local.audit_account
}

resource "aws_guardduty_detector" "audit" {
  provider = aws.audit
  count    = var.enable_guardduty ? 1 : 0

  enable = true

  depends_on = [aws_guardduty_organization_admin_account.audit]
}

resource "aws_guardduty_organization_configuration" "audit" {
  provider = aws.audit
  count    = var.enable_guardduty ? 1 : 0

  detector_id                      = aws_guardduty_detector.audit[0].id
  auto_enable_organization_members = "ALL"
}

# ------------------------------------------------------------------------------
# Security Hub
# ------------------------------------------------------------------------------
resource "aws_securityhub_organization_admin_account" "audit" {
  count = var.enable_security_hub ? 1 : 0

  admin_account_id = local.audit_account
}

resource "aws_securityhub_account" "audit" {
  provider = aws.audit
  count    = var.enable_security_hub ? 1 : 0

  enable_default_standards  = false
  auto_enable_controls      = true
  control_finding_generator = "SECURITY_CONTROL"

  depends_on = [aws_securityhub_organization_admin_account.audit]
}

resource "aws_securityhub_organization_configuration" "audit" {
  provider = aws.audit
  count    = var.enable_security_hub ? 1 : 0

  auto_enable           = true
  auto_enable_standards = "DEFAULT"

  depends_on = [aws_securityhub_account.audit]
}

resource "aws_securityhub_standards_subscription" "fsbp" {
  provider = aws.audit
  count    = var.enable_security_hub ? 1 : 0

  standards_arn = "arn:aws:securityhub:${var.primary_region}::standards/aws-foundational-security-best-practices/v/1.0.0"

  depends_on = [aws_securityhub_account.audit]
}

# ------------------------------------------------------------------------------
# Inspector v2 (Optional — Defaults OFF for POC Frugality)
# ------------------------------------------------------------------------------
resource "aws_inspector2_delegated_admin_account" "audit" {
  count = var.enable_inspector ? 1 : 0

  account_id = local.audit_account
}

resource "aws_inspector2_organization_configuration" "audit" {
  provider = aws.audit
  count    = var.enable_inspector ? 1 : 0

  auto_enable {
    ec2         = true
    ecr         = true
    lambda      = false
    lambda_code = false
  }

  depends_on = [aws_inspector2_delegated_admin_account.audit]
}
