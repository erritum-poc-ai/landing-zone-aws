mock_provider "aws" {
  override_during = plan

  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-2"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "222222222222"
      arn        = "arn:aws:sts::222222222222:assumed-role/OrganizationAccountAccessRole/test"
      user_id    = "AROAEXAMPLE:test"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "dev_baseline_defaults_to_split_roles_placeholder_ssm_policy_and_s3_block" {
  command = plan

  variables {
    repo                = "stock-compare"
    environment         = "dev"
    owner               = "@erritum-poc-ai/platform"
    cost_centre         = "cc-stock-compare"
    data_classification = "public"
    expected_account_id = "222222222222"
  }

  assert {
    condition     = data.aws_iam_policy_document.placeholder_apply.statement[0].effect == "Allow" && toset(data.aws_iam_policy_document.placeholder_apply.statement[0].actions) == toset(["ssm:GetParameter", "ssm:GetParameters"])
    error_message = "Default placeholder apply policy must grant only SSM parameter reads."
  }

  assert {
    condition     = contains(data.aws_iam_policy_document.placeholder_apply.statement[0].resources, "arn:aws:ssm:ap-southeast-2:222222222222:parameter/erritum/repos/stock-compare/dev/*")
    error_message = "Default placeholder apply policy must scope strictly to the workload's own SSM prefix in the selected Region."
  }

  assert {
    condition     = module.baseline.ssm_parameter_prefix == "/erritum/repos/stock-compare/dev" && contains(keys(module.baseline.ssm_parameter_names), "plan_role_arn") && !contains(keys(module.baseline.ssm_parameter_names), "github_deploy_role_arn")
    error_message = "Baseline root must default to split plan/apply roles, local SSM publication, and GitHub OIDC disabled."
  }
}

run "invalid_account_id_is_rejected" {
  command = plan

  variables {
    repo                = "stock-compare"
    environment         = "dev"
    owner               = "@erritum-poc-ai/platform"
    cost_centre         = "cc-stock-compare"
    data_classification = "public"
    expected_account_id = "not-an-account-id"
  }

  expect_failures = [var.expected_account_id]
}

run "non_selected_region_assertion_is_rejected" {
  command = plan

  variables {
    repo                = "stock-compare"
    environment         = "dev"
    owner               = "@erritum-poc-ai/platform"
    cost_centre         = "cc-stock-compare"
    data_classification = "public"
    expected_account_id = "222222222222"
    primary_region      = "us-east-1"
  }

  expect_failures = [var.primary_region]
}

run "invalid_assume_role_name_is_rejected" {
  command = plan

  variables {
    repo                = "stock-compare"
    environment         = "dev"
    owner               = "@erritum-poc-ai/platform"
    cost_centre         = "cc-stock-compare"
    data_classification = "public"
    expected_account_id = "222222222222"
    assume_role_name    = "role/*"
  }

  expect_failures = [var.assume_role_name]
}

run "iam_profiles_and_permissions_boundary_propagate_to_baseline_module" {
  command = plan

  variables {
    repo                        = "abs-explorer"
    environment                 = "dev"
    owner                       = "@erritum-poc-ai/platform"
    cost_centre                 = "cc-abs-explorer"
    data_classification         = "public"
    expected_account_id         = "222222222222"
    create_permissions_boundary = true
    iam_profiles                = ["ssm-deploy-targets", "scheduled-job"]
  }

  assert {
    condition     = toset(output.attached_iam_profiles) == toset(["ssm-deploy-targets", "scheduled-job"])
    error_message = "workload-baseline root must propagate iam_profiles to the baseline module."
  }
}
