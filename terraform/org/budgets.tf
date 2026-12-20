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

# ------------------------------------------------------------------------------
# Optional Per-Workload Monthly Alert-Only Budgets (LinkedAccount-scoped)
# ------------------------------------------------------------------------------
# Alert-only cost budgets (no budget actions / hard caps) matching the baseline
# 50% actual, 80% actual+forecast, and 100% actual+forecast thresholds.
resource "aws_budgets_budget" "workload_monthly" {
  for_each = { for key, budget in var.workload_budgets : key => budget if !contains(var.retiring_workloads, key) }

  name         = "${var.naming_prefix}-${each.key}-monthly"
  budget_type  = "COST"
  limit_amount = each.value.limit_amount
  limit_unit   = upper(each.value.limit_unit)
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "LinkedAccount"
    values = [try(module.workload_accounts[each.key].account_id, "")]
  }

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

  lifecycle {
    precondition {
      condition     = contains(keys(var.workload_accounts), each.key)
      error_message = "Every key in workload_budgets must match an active entry in workload_accounts."
    }

    precondition {
      condition     = var.budget_alert_email != ""
      error_message = "Set budget_alert_email via a sensitive HCP workspace variable before creating workload budgets."
    }
  }
}
