provider "aws" {
  region              = local.selected_region
  allowed_account_ids = [var.expected_account_id]
  default_tags {
    tags = {
      org                 = "erritum-poc-ai"
      repo                = "landing-zone-aws"
      owner               = var.owner
      environment         = "dev"
      cost-centre         = var.cost_centre
      managed-by          = "terraform"
      data-classification = "confidential"
      workload            = "erritum-lz-hcp-task-probe"
    }
  }
}

locals {
  selected_region = jsondecode(file("${path.root}/../../../policies/region-boundary.json")).selected_region
  name            = "erritum-lz-hcp-task-probe"
  log_group       = "/aws/lambda/${local.name}"
  source_path     = "${path.root}/../../../scripts/hcp_task_probe.py"
}

# Deliberately impossible to pass: removal requires a separately reviewed change.
resource "terraform_data" "review_only" {
  input = var.expected_account_id
  lifecycle {
    precondition {
      condition     = var.expected_account_id == "REVIEW_ONLY_NO_APPLY"
      error_message = "Review-only configuration: apply is blocked; complete all README prerequisites in a separate reviewed change."
    }
  }
}

resource "archive_file" "probe" {
  type             = "zip"
  output_file_mode = "0644"
  output_path      = "${path.root}/.terraform/hcp-task-probe.zip"
  source {
    # Fail closed if the actual handler is absent.
    content  = file(local.source_path)
    filename = "scripts/hcp_task_probe.py"
  }
}

resource "aws_cloudwatch_log_group" "probe" {
  # checkov:skip=CKV_AWS_158: Proposed reviewed exception: owner selected CloudWatch default at-rest encryption for sanitized temporary probe logs; actual content and access remain unverified.
  # checkov:skip=CKV_AWS_338: Proposed reviewed exception: owner selected seven-day retention for this disposable probe; not a production retention standard.
  name              = local.log_group
  retention_in_days = 7
  depends_on        = [terraform_data.review_only]
}

resource "aws_iam_role" "probe" {
  name = local.name
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
  depends_on = [terraform_data.review_only]
}

resource "aws_iam_role_policy" "probe" {
  name = local.name
  role = aws_iam_role.probe.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = var.secret_arn },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.probe.arn}:*" }
    ]
  })
}

resource "aws_lambda_function" "probe" {
  function_name                  = local.name
  description                    = "Temporary HCP webhook verification probe; no deployment permissions"
  filename                       = archive_file.probe.output_path
  source_code_hash               = archive_file.probe.output_base64sha256
  role                           = aws_iam_role.probe.arn
  runtime                        = "python3.13"
  handler                        = "scripts.hcp_task_probe.handler"
  timeout                        = 25
  memory_size                    = 128
  reserved_concurrent_executions = 1
  environment {
    variables = {
      HMAC_SECRET_ARN       = var.secret_arn
      EXPECTED_ORGANIZATION = var.expected_organization
      EXPECTED_WORKSPACE    = var.expected_workspace
      EXPECTED_WORKSPACE_ID = var.expected_workspace_id
    }
  }
  depends_on = [aws_iam_role_policy.probe, aws_cloudwatch_log_group.probe]
}
