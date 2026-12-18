# ==============================================================================
# FinOps: Organisation Monthly POC AWS Budget (Issue #4)
# ==============================================================================
# Gate 0 confirmed: 50 USD / month with alerts at 50% (actual), 80% (actual +
# forecasted), and 100% (actual + forecasted). Alert email is supplied via a
# sensitive HCP Terraform workspace variable (never committed to public Git).

resource "aws_budgets_budget" "org_poc_monthly" {
  count = var.enable_poc_budget && var.budget_alert_email != "" ? 1 : 0

  name         = "${var.naming_prefix}-org-poc-monthly"
  budget_type  = "COST"
  limit_amount = var.poc_monthly_budget_amount
  limit_unit   = var.poc_monthly_budget_currency
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_alert_email]
  }
}
