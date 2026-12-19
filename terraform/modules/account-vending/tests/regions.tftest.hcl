mock_provider "aws" {
  mock_resource "aws_organizations_account" {
    defaults = { id = "222222222222" }
  }
}

variables {
  account_name        = "example-dev"
  email               = "example@example.invalid"
  parent_ou_id        = "ou-abcd-12345678"
  repo                = "example"
  owner               = "platform"
  environment         = "dev"
  cost_centre         = "example"
  data_classification = "internal"
}

run "default_does_not_opt_in" {
  command = plan
  assert {
    condition     = length(aws_account_region.melbourne) == 0 && length(aws_account_region.selected) == 0
    error_message = "The default must not enable any Region."
  }
}

run "synthetic_selected_region_only" {
  command = plan
  variables {
    selected_region = "zz-test-987"
    opt_in_regions  = ["zz-test-987"]
  }
  assert {
    condition     = contains(keys(aws_account_region.selected), "zz-test-987") && length(aws_account_region.melbourne) == 0
    error_message = "Only the selected synthetic Region should be opted in."
  }
}

run "deny_cross_region_opt_in" {
  command = plan
  variables {
    selected_region = "ap-southeast-2"
    opt_in_regions  = ["ap-southeast-4"]
  }
  expect_failures = [var.opt_in_regions]
}

# Seed in-memory state using only the mocked provider. The next run uses that
# same state to plan the input-only migration.
run "existing_legacy_opt_in" {
  command = apply
  variables {
    selected_region         = "ap-southeast-4"
    enable_melbourne_region = true
  }
}

run "legacy_migration_preserves_resource_address" {
  command = plan
  variables {
    selected_region = "ap-southeast-4"
    opt_in_regions  = ["ap-southeast-4"]
  }
  assert {
    condition     = length(aws_account_region.melbourne) == 1 && length(aws_account_region.selected) == 0 && aws_account_region.melbourne[0].enabled
    error_message = "The generic input must preserve the enabled legacy Melbourne state address."
  }
  assert {
    condition     = output.account_id == run.existing_legacy_opt_in.account_id
    error_message = "The migration must preserve the AWS Organizations account ID."
  }
}

run "legacy_boolean_cannot_opt_in_other_region" {
  command = plan
  variables {
    selected_region         = "ap-southeast-2"
    enable_melbourne_region = true
  }
  expect_failures = [var.enable_melbourne_region]
}
