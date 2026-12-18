mock_provider "aws" {}

variables {
  reader_account_id = "111111111111"
  audit_account_id  = "333333333333"
}

run "management_scope" {
  command = plan
  variables {
    reader_scope = "management"
  }

  assert {
    condition     = toset(jsondecode(aws_iam_role_policy.reader.policy).Statement[0].Action) == toset(["cloudtrail:GetTrail", "cloudtrail:GetTrailStatus"])
    error_message = "The management reader must only read trail configuration and status."
  }

  assert {
    condition     = jsondecode(aws_iam_role.reader.assume_role_policy).Statement[0].Condition.ArnEquals["aws:PrincipalArn"] == "arn:aws:iam::333333333333:role/erritum-lz-daily-posture-runtime"
    error_message = "The trust must identify the exact audit Lambda execution role."
  }
}

run "archive_scope" {
  command = plan
  variables {
    reader_scope = "archive"
  }

  assert {
    condition     = toset(jsondecode(aws_iam_role_policy.reader.policy).Statement[0].Action) == toset(["s3:GetAccountPublicAccessBlock"])
    error_message = "The archive reader must not have permission to read S3 objects."
  }
}
