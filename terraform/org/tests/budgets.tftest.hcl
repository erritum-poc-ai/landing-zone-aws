mock_provider "aws" {
  override_during = plan

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{}"
    }
  }

  mock_resource "aws_organizations_organization" {
    defaults = {
      id                = "o-example1234"
      arn               = "arn:aws:organizations::111111111111:organization/o-example1234"
      master_account_id = "111111111111"
      roots = [{
        id = "r-abcd"
      }]
    }
  }

  mock_resource "aws_organizations_organizational_unit" {
    defaults = {
      id = "ou-abcd-11111111"
    }
  }

  mock_resource "aws_organizations_policy" {
    defaults = {
      id = "p-example1"
    }
  }

  mock_resource "aws_organizations_account" {
    defaults = {
      id = "222222222222"
    }
  }
}

run "empty_workload_budgets_creates_no_workload_budget" {
  command = plan

  variables {
    enable_poc_budget  = true
    budget_alert_email = "alerts@example.invalid"
  }

  assert {
    condition     = length(aws_budgets_budget.org_poc_monthly) == 1
    error_message = "Existing organization POC budget must remain unaffected."
  }

  assert {
    condition     = length(aws_budgets_budget.workload_monthly) == 0
    error_message = "Default empty workload_budgets must not create any workload budget."
  }
}

run "dev_workload_budget_scopes_by_linked_account_and_keeps_org_budget" {
  command = plan

  override_resource {
    override_during = plan
    target          = module.workload_accounts["stock-compare-dev"].aws_organizations_account.this
    values = {
      id = "333333333333"
    }
  }

  variables {
    enable_poc_budget  = true
    budget_alert_email = "alerts@example.invalid"
    workload_accounts = {
      "stock-compare-dev" = {
        repo                = "stock-compare"
        environment         = "dev"
        owner               = "@erritum-poc-ai/platform"
        cost_centre         = "cc-stock-compare"
        data_classification = "public"
        shared_vpc_id       = "none"
      }
    }
    workload_budgets = {
      "stock-compare-dev" = {
        limit_amount = "20"
      }
    }
  }

  assert {
    condition     = length(aws_budgets_budget.org_poc_monthly) == 1 && aws_budgets_budget.org_poc_monthly[0].limit_amount == "50"
    error_message = "Organization POC budget must remain unchanged at 50 USD."
  }

  assert {
    condition     = aws_budgets_budget.workload_monthly["stock-compare-dev"].name == "erritum-stock-compare-dev-monthly" && aws_budgets_budget.workload_monthly["stock-compare-dev"].limit_amount == "20" && aws_budgets_budget.workload_monthly["stock-compare-dev"].limit_unit == "USD" && aws_budgets_budget.workload_monthly["stock-compare-dev"].time_unit == "MONTHLY"
    error_message = "Workload budget must be monthly 20 USD alert-only with expected name."
  }

  assert {
    condition = anytrue([
      for cf in aws_budgets_budget.workload_monthly["stock-compare-dev"].cost_filter :
      cf.name == "LinkedAccount" && contains(cf.values, "333333333333")
    ])
    error_message = "Workload budget must scope by LinkedAccount to the vended workload account ID."
  }

  assert {
    condition     = length(aws_budgets_budget.workload_monthly["stock-compare-dev"].notification) == 5
    error_message = "Workload budget must include all 5 baseline notification thresholds."
  }
}

run "retirement_retains_account_and_removes_only_its_publications" {
  command = plan

  variables {
    budget_alert_email = "alerts@example.invalid"
    retiring_workloads = ["stock-compare-dev"]
    workload_accounts = {
      for repo in ["stock-compare", "other-app"] : "${repo}-dev" => {
        repo                = repo
        environment         = "dev"
        owner               = "@erritum-poc-ai/platform"
        cost_centre         = "cc-apps"
        data_classification = "public"
        shared_vpc_id       = "none"
      }
    }
    workload_budgets = {
      "stock-compare-dev" = { limit_amount = "20" }
      "other-app-dev"     = { limit_amount = "20" }
    }
  }

  assert {
    condition     = toset(keys(module.workload_accounts)) == toset(["stock-compare-dev", "other-app-dev"])
    error_message = "Retirement must not remove either workload account from Terraform management."
  }

  assert {
    condition     = length(aws_ssm_parameter.workload_repo_values) > 0 && alltrue([for p in aws_ssm_parameter.workload_repo_values : p.type == "SecureString" && p.tier == "Standard" && p.key_id == "alias/aws/ssm"])
    error_message = "Every published routing parameter must use standard-tier KMS encryption."
  }

  assert {
    condition     = toset(keys(aws_budgets_budget.workload_monthly)) == toset(["other-app-dev"]) && length(aws_ssm_parameter.workload_repo_values) == 4 && alltrue([for key in keys(aws_ssm_parameter.workload_repo_values) : startswith(key, "other-app-dev/")])
    error_message = "Retirement must suppress only the retiring workload's budget and routing parameters."
  }
}

run "workload_budget_requires_matching_workload_account" {
  command = plan

  variables {
    budget_alert_email = "alerts@example.invalid"
    workload_budgets = {
      "missing-dev" = {
        limit_amount = "20"
      }
    }
  }

  expect_failures = [aws_budgets_budget.workload_monthly]
}

run "workload_budget_requires_alert_email" {
  command = plan

  variables {
    budget_alert_email = ""
    workload_accounts = {
      "stock-compare-dev" = {
        repo                = "stock-compare"
        environment         = "dev"
        owner               = "@erritum-poc-ai/platform"
        cost_centre         = "cc-stock-compare"
        data_classification = "public"
        shared_vpc_id       = "none"
      }
    }
    workload_budgets = {
      "stock-compare-dev" = {
        limit_amount = "20"
      }
    }
  }

  expect_failures = [aws_budgets_budget.workload_monthly]
}

run "workload_budget_rejects_non_positive_amount" {
  command = plan

  variables {
    budget_alert_email = "alerts@example.invalid"
    workload_budgets = {
      "stock-compare-dev" = {
        limit_amount = "0"
      }
    }
  }

  expect_failures = [var.workload_budgets]
}
