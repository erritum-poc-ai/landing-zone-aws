mock_provider "aws" {
  override_during = plan
  mock_data "aws_region" {
    defaults = { region = "ap-southeast-2" }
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
      json = "{}"
    }
  }
}

run "prod_baseline_with_github_oidc_publishes_local_ssm_and_blocks_public_s3" {
  command = plan

  variables {
    repo                             = "abs-explorer"
    environment                      = "prod"
    owner                            = "@erritum-poc-ai/platform"
    cost_centre                      = "cc-abs-explorer"
    data_classification              = "public"
    expected_account_id              = "222222222222"
    enable_plan_apply_split          = true
    enable_github_oidc               = true
    github_environment               = "production"
    github_deploy_inline_policy_json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
  }

  assert {
    condition     = aws_s3_account_public_access_block.this[0].block_public_acls == true && aws_s3_account_public_access_block.this[0].block_public_policy == true && aws_s3_account_public_access_block.this[0].ignore_public_acls == true && aws_s3_account_public_access_block.this[0].restrict_public_buckets == true
    error_message = "Account-level S3 Public Access Block must set all four flags to true."
  }

  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 1 && length(aws_iam_role.github_deploy) == 1
    error_message = "Opt-in GitHub Actions OIDC must create the OIDC provider and environment-pinned deploy role."
  }

  assert {
    condition = anytrue([
      for cond in data.aws_iam_policy_document.github_deploy_trust[0].statement[0].condition :
      cond.test == "StringEquals" &&
      cond.variable == "token.actions.githubusercontent.com:sub" &&
      contains(cond.values, "repo:erritum-poc-ai/abs-explorer:environment:production")
    ])
    error_message = "GitHub Actions OIDC trust policy must pin the exact repository and GitHub environment."
  }

  assert {
    condition = anytrue([
      for cond in data.aws_iam_policy_document.github_deploy_trust[0].statement[0].condition :
      cond.test == "StringEquals" &&
      cond.variable == "token.actions.githubusercontent.com:aud" &&
      contains(cond.values, "sts.amazonaws.com")
    ])
    error_message = "GitHub Actions OIDC trust policy must pin the sts.amazonaws.com audience."
  }

  assert {
    condition     = length(aws_ssm_parameter.workload_context) > 0 && alltrue([for p in aws_ssm_parameter.workload_context : p.type == "SecureString" && p.tier == "Standard" && p.key_id == "alias/aws/ssm"])
    error_message = "Every published routing parameter must use standard-tier KMS encryption."
  }

  assert {
    condition     = aws_ssm_parameter.workload_context["account_id"].name == "/erritum/repos/abs-explorer/prod/account_id" && aws_ssm_parameter.workload_context["account_id"].value == "222222222222"
    error_message = "Account-local SSM parameter must publish the workload account ID under /erritum/repos/<repo>/<env>/account_id."
  }

  assert {
    condition     = contains(keys(aws_ssm_parameter.workload_context), "plan_role_arn") && contains(keys(aws_ssm_parameter.workload_context), "github_deploy_role_arn")
    error_message = "Baseline must publish plan_role_arn and github_deploy_role_arn when split roles and GitHub OIDC are enabled."
  }

  assert {
    condition     = aws_ssm_parameter.workload_context["primary_region"].tags["org"] == "erritum-poc-ai" && aws_ssm_parameter.workload_context["primary_region"].tags["repo"] == "abs-explorer" && aws_ssm_parameter.workload_context["primary_region"].tags["cost-centre"] == "cc-abs-explorer" && aws_ssm_parameter.workload_context["primary_region"].tags["managed-by"] == "terraform"
    error_message = "Baseline resources must carry mandatory FinOps and governance tags."
  }
}

run "dev_baseline_without_github_oidc_skips_github_resources" {
  command = plan

  variables {
    repo                    = "stock-compare"
    environment             = "dev"
    owner                   = "@erritum-poc-ai/platform"
    cost_centre             = "cc-stock-compare"
    data_classification     = "internal"
    enable_plan_apply_split = false
    enable_github_oidc      = false
  }

  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 0 && length(aws_iam_role.github_deploy) == 0
    error_message = "GitHub Actions OIDC resources must not be created when enable_github_oidc is false."
  }

  assert {
    condition     = !contains(keys(aws_ssm_parameter.workload_context), "plan_role_arn") && !contains(keys(aws_ssm_parameter.workload_context), "github_deploy_role_arn")
    error_message = "Optional SSM parameters must be omitted when split plan role and GitHub OIDC are disabled."
  }
}

run "different_selected_region_can_be_described" {
  command = plan
  override_data {
    target = data.aws_region.current
    values = { region = "zz-test-987" }
  }
  variables {
    repo                = "example"
    environment         = "dev"
    owner               = "platform"
    cost_centre         = "example"
    data_classification = "internal"
    selected_region     = "zz-test-987"
    primary_region      = "zz-test-987"
  }
  assert {
    condition     = aws_ssm_parameter.workload_context["primary_region"].value == "zz-test-987"
    error_message = "The selected Region must propagate into workload-local SSM."
  }
}

run "different_primary_region_is_rejected" {
  command = plan
  variables {
    repo                = "example"
    environment         = "dev"
    owner               = "platform"
    cost_centre         = "example"
    data_classification = "internal"
    selected_region     = "ap-southeast-2"
    primary_region      = "ap-southeast-4"
  }
  expect_failures = [var.primary_region]
}

run "wrong_provider_region_is_rejected" {
  command = plan
  override_data {
    target = data.aws_region.current
    values = { region = "zz-test-987" }
  }
  variables {
    repo                = "example"
    environment         = "dev"
    owner               = "platform"
    cost_centre         = "example"
    data_classification = "internal"
  }
  expect_failures = [data.aws_region.current]
}

run "prod_requires_plan_apply_split" {
  command = plan

  variables {
    repo                    = "abs-explorer"
    environment             = "prod"
    owner                   = "@erritum-poc-ai/platform"
    cost_centre             = "cc-abs-explorer"
    data_classification     = "public"
    enable_plan_apply_split = false
  }

  expect_failures = [aws_ssm_parameter.workload_context]
}

run "immutable_github_oidc_subject_prefix_is_pinned_without_wildcards" {
  command = plan

  variables {
    repo                    = "stock-compare"
    environment             = "dev"
    owner                   = "@erritum-poc-ai/platform"
    cost_centre             = "cc-stock-compare"
    data_classification     = "public"
    enable_github_oidc      = true
    github_environment      = "dev"
    github_sub_claim_prefix = "repo:erritum-poc-ai@368452577/stock-compare@1497209159"
  }

  assert {
    condition = anytrue([
      for cond in data.aws_iam_policy_document.github_deploy_trust[0].statement[0].condition :
      cond.test == "StringEquals" &&
      cond.variable == "token.actions.githubusercontent.com:sub" &&
      contains(cond.values, "repo:erritum-poc-ai@368452577/stock-compare@1497209159:environment:dev")
    ])
    error_message = "Immutable GitHub OIDC subject prefix must be pinned via StringEquals."
  }
}

run "iam_profiles_and_permissions_boundary_attach_least_privilege_policies" {
  command = plan

  variables {
    repo                        = "stock-compare"
    environment                 = "dev"
    owner                       = "@erritum-poc-ai/platform"
    cost_centre                 = "cc-stock-compare"
    data_classification         = "public"
    expected_account_id         = "222222222222"
    enable_github_oidc          = true
    github_environment          = "dev"
    create_permissions_boundary = true
    iam_profiles = [
      "ssm-deploy-targets",
      "spa-cloudfront-s3",
      "http-api-lambda-apigw",
      "scheduled-job"
    ]
  }

  assert {
    condition     = length(aws_iam_policy.workload_permissions_boundary) == 1 && aws_iam_policy.workload_permissions_boundary[0].name == "erritum-stock-compare-dev-boundary"
    error_message = "create_permissions_boundary = true must provision a workload-scoped permissions boundary policy."
  }

  assert {
    condition     = length(aws_iam_role_policy.profile_ssm_deploy_targets_hcp) == 1 && length(aws_iam_role_policy.profile_ssm_deploy_targets_gha) == 1 && length(aws_iam_role_policy.profile_spa_cloudfront_s3_hcp) == 1 && length(aws_iam_role_policy.profile_spa_cloudfront_s3_gha) == 1 && length(aws_iam_role_policy.profile_http_api_lambda_apigw_hcp) == 1 && length(aws_iam_role_policy.profile_http_api_lambda_apigw_gha) == 1 && length(aws_iam_role_policy.profile_scheduled_job_hcp) == 1
    error_message = "Selected iam_profiles must attach matching least-privilege policies to HCP apply and GitHub Actions deploy roles."
  }
}

run "invalid_iam_profile_is_rejected" {
  command = plan

  variables {
    repo                = "stock-compare"
    environment         = "dev"
    owner               = "@erritum-poc-ai/platform"
    cost_centre         = "cc-stock-compare"
    data_classification = "public"
    iam_profiles        = ["admin-wildcard"]
  }

  expect_failures = [var.iam_profiles]
}

run "both_boundary_arn_and_create_boundary_is_rejected" {
  command = plan

  variables {
    repo                        = "stock-compare"
    environment                 = "dev"
    owner                       = "@erritum-poc-ai/platform"
    cost_centre                 = "cc-stock-compare"
    data_classification         = "public"
    create_permissions_boundary = true
    permissions_boundary_arn    = "arn:aws:iam::222222222222:policy/existing-boundary"
  }

  expect_failures = [aws_iam_policy.workload_permissions_boundary]
}
