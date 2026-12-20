mock_provider "aws" {}
mock_provider "archive" {}

variables {
  cost_centre           = "cc-example"
  expected_account_id   = "111111111111"
  secret_arn            = "arn:aws:secretsmanager:ap-southeast-2:111111111111:secret:probe-AbCd12"
  expected_organization = "example"
  expected_workspace    = "example-dev"
  expected_workspace_id = "ws-abcdefghijklmnop"
}

run "review_only_blocks_plan" {
  command         = plan
  expect_failures = [terraform_data.review_only]

  assert {
    condition     = var.enable_public_post == false
    error_message = "Public POST must remain disabled by default."
  }
}

run "wrong_secret_account_rejected" {
  command = plan
  variables {
    secret_arn = "arn:aws:secretsmanager:ap-southeast-2:222222222222:secret:probe-AbCd12"
  }
  expect_failures = [var.secret_arn, terraform_data.review_only]
}
