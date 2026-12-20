# ==============================================================================
# Versioned Least-Privilege Workload IAM Profiles & Permissions Boundary
# ==============================================================================
# Eliminates bespoke per-app `iam-apply-policy.example.json` round-trips by
# offering platform-reviewed, prefix-scoped IAM profiles attached directly to
# the workload's HCP apply role (and matching artifact-deploy permissions on
# the GitHub Actions OIDC role when enabled).
#
# Also supports an opt-in per-app IAM permissions boundary (`create_permissions_boundary`)
# required when multiple non-sensitive dev apps share `erritum-workloads-dev`
# (Option B in docs/reviews/stock-compare-dev-onboarding-retrospective.md).

locals {
  iam_profile_set       = toset(var.iam_profiles)
  account_id            = data.aws_caller_identity.current.account_id
  resource_prefix       = "${var.naming_prefix}-${var.repo}-${var.environment}"
  ssm_prefix_without_ls = trimprefix(local.ssm_prefix, "/")
  effective_boundary_arn = var.create_permissions_boundary ? (
    aws_iam_policy.workload_permissions_boundary[0].arn
  ) : var.permissions_boundary_arn
}

# ------------------------------------------------------------------------------
# Optional Per-App IAM Permissions Boundary (Shared Non-Prod Account Guardrail)
# ------------------------------------------------------------------------------
data "aws_iam_policy_document" "workload_permissions_boundary" {
  count = var.create_permissions_boundary ? 1 : 0

  # checkov:skip=CKV_AWS_356:Read-only describe/list permissions in a permissions boundary require wildcard resource scope; write actions below are strictly prefix-scoped.
  statement {
    sid    = "AllowReadOnlyInspectionInSelectedRegion"
    effect = "Allow"
    actions = [
      "acm:DescribeCertificate",
      "acm:ListTagsForCertificate",
      "apigateway:GET",
      "cloudfront:Get*",
      "cloudfront:List*",
      "cloudwatch:DescribeAlarms",
      "cloudwatch:ListTagsForResource",
      "dynamodb:Describe*",
      "dynamodb:ListTagsOfResource",
      "iam:GetRole",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:ListRolePolicies",
      "lambda:Get*",
      "lambda:List*",
      "logs:DescribeLogGroups",
      "logs:ListTagsForResource",
      "s3:GetAccelerateConfiguration",
      "s3:GetBucket*",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:ListBucket",
      "scheduler:GetSchedule",
      "scheduler:GetScheduleGroup",
      "scheduler:ListTagsForResource",
      "ssm:DescribeParameters",
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:GetParametersByPath",
      "ssm:ListTagsForResource"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "AllowPrefixScopedWorkloadWrites"
    effect = "Allow"
    actions = [
      "acm:AddTagsToCertificate",
      "acm:DeleteCertificate",
      "acm:RemoveTagsFromCertificate",
      "acm:RequestCertificate",
      "apigateway:DELETE",
      "apigateway:PATCH",
      "apigateway:POST",
      "apigateway:PUT",
      "cloudfront:CreateDistribution",
      "cloudfront:CreateInvalidation",
      "cloudfront:CreateOriginAccessControl",
      "cloudfront:DeleteDistribution",
      "cloudfront:DeleteOriginAccessControl",
      "cloudfront:TagResource",
      "cloudfront:UntagResource",
      "cloudfront:UpdateDistribution",
      "cloudfront:UpdateOriginAccessControl",
      "cloudwatch:DeleteAlarms",
      "cloudwatch:PutMetricAlarm",
      "cloudwatch:TagResource",
      "cloudwatch:UntagResource",
      "dynamodb:CreateTable",
      "dynamodb:DeleteTable",
      "dynamodb:TagResource",
      "dynamodb:UntagResource",
      "dynamodb:UpdateContinuousBackups",
      "dynamodb:UpdateTable",
      "dynamodb:UpdateTimeToLive",
      "iam:AttachRolePolicy",
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:DetachRolePolicy",
      "iam:PassRole",
      "iam:TagRole",
      "iam:UntagRole",
      "lambda:AddPermission",
      "lambda:CreateFunction",
      "lambda:DeleteFunction",
      "lambda:DeleteFunctionConcurrency",
      "lambda:PutFunctionConcurrency",
      "lambda:RemovePermission",
      "lambda:TagResource",
      "lambda:UntagResource",
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration",
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:DeleteRetentionPolicy",
      "logs:PutRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource",
      "s3:CreateBucket",
      "s3:DeleteBucket",
      "s3:DeleteBucketPolicy",
      "s3:DeleteObject",
      "s3:PutBucketPolicy",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketTagging",
      "s3:PutBucketVersioning",
      "s3:PutEncryptionConfiguration",
      "s3:PutObject",
      "scheduler:CreateSchedule",
      "scheduler:CreateScheduleGroup",
      "scheduler:DeleteSchedule",
      "scheduler:DeleteScheduleGroup",
      "scheduler:TagResource",
      "scheduler:UntagResource",
      "scheduler:UpdateSchedule",
      "ssm:AddTagsToResource",
      "ssm:DeleteParameter",
      "ssm:PutParameter",
      "ssm:RemoveTagsFromResource"
    ]
    resources = [
      "arn:aws:ssm:${var.selected_region}:${local.account_id}:parameter/${local.ssm_prefix_without_ls}/*",
      "arn:aws:iam::${local.account_id}:role/${var.naming_prefix}/${var.repo}/${local.resource_prefix}-*",
      "arn:aws:lambda:${var.selected_region}:${local.account_id}:function:${local.resource_prefix}-*",
      "arn:aws:logs:${var.selected_region}:${local.account_id}:log-group:/aws/lambda/${local.resource_prefix}-*",
      "arn:aws:logs:${var.selected_region}:${local.account_id}:log-group:/aws/apigateway/${local.resource_prefix}-*",
      "arn:aws:apigateway:${var.selected_region}::/apis*",
      "arn:aws:apigateway:${var.selected_region}::/domainnames*",
      "arn:aws:cloudwatch:${var.selected_region}:${local.account_id}:alarm:${local.resource_prefix}-*",
      "arn:aws:s3:::${local.resource_prefix}-*",
      "arn:aws:s3:::${local.resource_prefix}-*/*",
      "arn:aws:cloudfront::${local.account_id}:distribution/*",
      "arn:aws:cloudfront::${local.account_id}:origin-access-control/*",
      "arn:aws:acm:${var.selected_region}:${local.account_id}:certificate/*",
      "arn:aws:acm:us-east-1:${local.account_id}:certificate/*",
      "arn:aws:dynamodb:${var.selected_region}:${local.account_id}:table/${local.resource_prefix}-*",
      "arn:aws:scheduler:${var.selected_region}:${local.account_id}:schedule/${local.resource_prefix}-*/*",
      "arn:aws:scheduler:${var.selected_region}:${local.account_id}:schedule-group/${local.resource_prefix}-*"
    ]
  }
}

resource "aws_iam_policy" "workload_permissions_boundary" {
  count = var.create_permissions_boundary ? 1 : 0

  name        = "${local.resource_prefix}-boundary"
  path        = "/${var.naming_prefix}/boundaries/"
  description = "Prefix-scoped IAM permissions boundary capping ${var.repo} (${var.environment}) deploy roles."
  policy      = data.aws_iam_policy_document.workload_permissions_boundary[0].json

  tags = local.mandatory_tags

  lifecycle {
    precondition {
      condition     = var.permissions_boundary_arn == null
      error_message = "Set either create_permissions_boundary = true or permissions_boundary_arn, not both."
    }
  }
}

# ------------------------------------------------------------------------------
# Profile: ssm-deploy-targets
# ------------------------------------------------------------------------------
# Lets app Terraform publish runtime deploy outputs under /<prefix>/repos/<repo>/<env>/deploy/*
# and lets GitHub Actions artifact deploys discover them via GetParametersByPath.
data "aws_iam_policy_document" "profile_ssm_deploy_targets_hcp" {
  count = contains(local.iam_profile_set, "ssm-deploy-targets") ? 1 : 0

  # checkov:skip=CKV_AWS_356:ssm:DescribeParameters reads metadata after PutParameter and does not support resource-level ARN scoping; constrained by aws:RequestedRegion (mirrors PR #45).
  statement {
    sid    = "ManageAppDeployTargetSSMParameters"
    effect = "Allow"
    actions = [
      "ssm:AddTagsToResource",
      "ssm:DeleteParameter",
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:ListTagsForResource",
      "ssm:PutParameter",
      "ssm:RemoveTagsFromResource"
    ]
    resources = [
      "arn:aws:ssm:${var.selected_region}:${local.account_id}:parameter/${local.ssm_prefix_without_ls}/deploy/*"
    ]
  }

  statement {
    sid       = "DescribeSSMParametersInSelectedRegion"
    effect    = "Allow"
    actions   = ["ssm:DescribeParameters"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.selected_region]
    }
  }
}

resource "aws_iam_role_policy" "profile_ssm_deploy_targets_hcp" {
  count = contains(local.iam_profile_set, "ssm-deploy-targets") ? 1 : 0

  name   = "${local.resource_prefix}-profile-ssm-deploy-targets"
  role   = module.hcp_workspace_role.deploy_role_name
  policy = data.aws_iam_policy_document.profile_ssm_deploy_targets_hcp[0].json
}

data "aws_iam_policy_document" "profile_ssm_deploy_targets_gha" {
  count = var.enable_github_oidc && contains(local.iam_profile_set, "ssm-deploy-targets") ? 1 : 0

  statement {
    sid    = "ReadAppDeployTargetSSMParameters"
    effect = "Allow"
    actions = [
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:GetParametersByPath"
    ]
    resources = [
      "arn:aws:ssm:${var.selected_region}:${local.account_id}:parameter/${local.ssm_prefix_without_ls}/deploy",
      "arn:aws:ssm:${var.selected_region}:${local.account_id}:parameter/${local.ssm_prefix_without_ls}/deploy/*"
    ]
  }
}

resource "aws_iam_role_policy" "profile_ssm_deploy_targets_gha" {
  count = var.enable_github_oidc && contains(local.iam_profile_set, "ssm-deploy-targets") ? 1 : 0

  name   = "${local.resource_prefix}-gha-ssm-deploy-targets"
  role   = aws_iam_role.github_deploy[0].id
  policy = data.aws_iam_policy_document.profile_ssm_deploy_targets_gha[0].json
}

# ------------------------------------------------------------------------------
# Profile: spa-cloudfront-s3
# ------------------------------------------------------------------------------
# Private S3 bucket + CloudFront OAC + ACM certificates (selected_region + us-east-1)
# and GitHub Actions static-asset sync + CloudFront invalidation.
data "aws_iam_policy_document" "profile_spa_cloudfront_s3_hcp" {
  count = contains(local.iam_profile_set, "spa-cloudfront-s3") ? 1 : 0

  statement {
    sid    = "ManageScopedWebS3Buckets"
    effect = "Allow"
    actions = [
      "s3:CreateBucket",
      "s3:DeleteBucket",
      "s3:DeleteBucketPolicy",
      "s3:GetAccelerateConfiguration",
      "s3:GetBucket*",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:ListBucket",
      "s3:PutBucketPolicy",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketTagging",
      "s3:PutBucketVersioning",
      "s3:PutEncryptionConfiguration"
    ]
    resources = [
      "arn:aws:s3:::${local.resource_prefix}-*"
    ]
  }

  statement {
    sid    = "ManageAccountCloudFrontDistributionsAndOAC"
    effect = "Allow"
    actions = [
      "cloudfront:CreateDistribution",
      "cloudfront:CreateOriginAccessControl",
      "cloudfront:DeleteDistribution",
      "cloudfront:DeleteOriginAccessControl",
      "cloudfront:GetDistribution",
      "cloudfront:GetDistributionConfig",
      "cloudfront:GetOriginAccessControl",
      "cloudfront:GetOriginAccessControlConfig",
      "cloudfront:ListTagsForResource",
      "cloudfront:TagResource",
      "cloudfront:UntagResource",
      "cloudfront:UpdateDistribution",
      "cloudfront:UpdateOriginAccessControl"
    ]
    resources = [
      "arn:aws:cloudfront::${local.account_id}:distribution/*",
      "arn:aws:cloudfront::${local.account_id}:origin-access-control/*"
    ]
  }

  statement {
    sid    = "ManageScopedAcmCertificates"
    effect = "Allow"
    actions = [
      "acm:AddTagsToCertificate",
      "acm:DeleteCertificate",
      "acm:DescribeCertificate",
      "acm:ListTagsForCertificate",
      "acm:RemoveTagsFromCertificate",
      "acm:RequestCertificate"
    ]
    resources = [
      "arn:aws:acm:${var.selected_region}:${local.account_id}:certificate/*",
      "arn:aws:acm:us-east-1:${local.account_id}:certificate/*"
    ]
  }
}

resource "aws_iam_role_policy" "profile_spa_cloudfront_s3_hcp" {
  count = contains(local.iam_profile_set, "spa-cloudfront-s3") ? 1 : 0

  name   = "${local.resource_prefix}-profile-spa-cloudfront-s3"
  role   = module.hcp_workspace_role.deploy_role_name
  policy = data.aws_iam_policy_document.profile_spa_cloudfront_s3_hcp[0].json
}

data "aws_iam_policy_document" "profile_spa_cloudfront_s3_gha" {
  count = var.enable_github_oidc && contains(local.iam_profile_set, "spa-cloudfront-s3") ? 1 : 0

  statement {
    sid       = "ListScopedWebS3Buckets"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.resource_prefix}-*"]
  }

  statement {
    sid    = "SyncScopedWebAssets"
    effect = "Allow"
    actions = [
      "s3:DeleteObject",
      "s3:PutObject"
    ]
    resources = ["arn:aws:s3:::${local.resource_prefix}-*/*"]
  }

  statement {
    sid       = "InvalidateAccountCloudFrontDistributions"
    effect    = "Allow"
    actions   = ["cloudfront:CreateInvalidation"]
    resources = ["arn:aws:cloudfront::${local.account_id}:distribution/*"]
  }
}

resource "aws_iam_role_policy" "profile_spa_cloudfront_s3_gha" {
  count = var.enable_github_oidc && contains(local.iam_profile_set, "spa-cloudfront-s3") ? 1 : 0

  name   = "${local.resource_prefix}-gha-spa-cloudfront-s3"
  role   = aws_iam_role.github_deploy[0].id
  policy = data.aws_iam_policy_document.profile_spa_cloudfront_s3_gha[0].json
}

# ------------------------------------------------------------------------------
# Profile: http-api-lambda-apigw
# ------------------------------------------------------------------------------
# Prefix-scoped Lambda + HTTP API Gateway + CloudWatch Log Groups/Alarms +
# constrained Lambda execution role + GitHub Actions Lambda code updates.
data "aws_iam_policy_document" "profile_http_api_lambda_apigw_hcp" {
  count = contains(local.iam_profile_set, "http-api-lambda-apigw") ? 1 : 0

  # checkov:skip=CKV_AWS_356:logs:DescribeLogGroups does not support resource-level ARN scoping; constrained by aws:RequestedRegion.
  statement {
    sid    = "ManageScopedLambdaExecutionRoles"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:ListRolePolicies",
      "iam:TagRole",
      "iam:UntagRole"
    ]
    resources = [
      "arn:aws:iam::${local.account_id}:role/${var.naming_prefix}/${var.repo}/${local.resource_prefix}-*"
    ]
  }

  statement {
    sid    = "AttachOnlyBasicLambdaExecutionPolicy"
    effect = "Allow"
    actions = [
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy"
    ]
    resources = [
      "arn:aws:iam::${local.account_id}:role/${var.naming_prefix}/${var.repo}/${local.resource_prefix}-*"
    ]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = ["arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"]
    }
  }

  statement {
    sid     = "PassOnlyScopedLambdaRolesToLambda"
    effect  = "Allow"
    actions = ["iam:PassRole"]
    resources = [
      "arn:aws:iam::${local.account_id}:role/${var.naming_prefix}/${var.repo}/${local.resource_prefix}-*"
    ]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  statement {
    sid    = "ManageScopedLambdaFunctions"
    effect = "Allow"
    actions = [
      "lambda:AddPermission",
      "lambda:CreateFunction",
      "lambda:DeleteFunction",
      "lambda:DeleteFunctionConcurrency",
      "lambda:GetFunction",
      "lambda:GetFunctionCodeSigningConfig",
      "lambda:GetFunctionConfiguration",
      "lambda:GetPolicy",
      "lambda:ListTags",
      "lambda:ListVersionsByFunction",
      "lambda:PutFunctionConcurrency",
      "lambda:RemovePermission",
      "lambda:TagResource",
      "lambda:UntagResource",
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration"
    ]
    resources = [
      "arn:aws:lambda:${var.selected_region}:${local.account_id}:function:${local.resource_prefix}-*"
    ]
  }

  statement {
    sid    = "ManageScopedApiLogGroups"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:DeleteRetentionPolicy",
      "logs:ListTagsForResource",
      "logs:PutRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource"
    ]
    resources = [
      "arn:aws:logs:${var.selected_region}:${local.account_id}:log-group:/aws/lambda/${local.resource_prefix}-*",
      "arn:aws:logs:${var.selected_region}:${local.account_id}:log-group:/aws/apigateway/${local.resource_prefix}-*"
    ]
  }

  statement {
    sid       = "DescribeLogGroupsInSelectedRegion"
    effect    = "Allow"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.selected_region]
    }
  }

  statement {
    sid    = "ManageHttpApiInSelectedRegion"
    effect = "Allow"
    actions = [
      "apigateway:DELETE",
      "apigateway:GET",
      "apigateway:PATCH",
      "apigateway:POST",
      "apigateway:PUT"
    ]
    resources = [
      "arn:aws:apigateway:${var.selected_region}::/apis*",
      "arn:aws:apigateway:${var.selected_region}::/domainnames*"
    ]
  }

  statement {
    sid    = "ManageScopedCloudWatchAlarms"
    effect = "Allow"
    actions = [
      "cloudwatch:DeleteAlarms",
      "cloudwatch:DescribeAlarms",
      "cloudwatch:ListTagsForResource",
      "cloudwatch:PutMetricAlarm",
      "cloudwatch:TagResource",
      "cloudwatch:UntagResource"
    ]
    resources = [
      "arn:aws:cloudwatch:${var.selected_region}:${local.account_id}:alarm:${local.resource_prefix}-*"
    ]
  }
}

resource "aws_iam_role_policy" "profile_http_api_lambda_apigw_hcp" {
  count = contains(local.iam_profile_set, "http-api-lambda-apigw") ? 1 : 0

  name   = "${local.resource_prefix}-profile-http-api-lambda-apigw"
  role   = module.hcp_workspace_role.deploy_role_name
  policy = data.aws_iam_policy_document.profile_http_api_lambda_apigw_hcp[0].json
}

data "aws_iam_policy_document" "profile_http_api_lambda_apigw_gha" {
  count = var.enable_github_oidc && contains(local.iam_profile_set, "http-api-lambda-apigw") ? 1 : 0

  statement {
    sid    = "UpdateScopedLambdaCode"
    effect = "Allow"
    actions = [
      "lambda:GetFunctionConfiguration",
      "lambda:UpdateFunctionCode"
    ]
    resources = [
      "arn:aws:lambda:${var.selected_region}:${local.account_id}:function:${local.resource_prefix}-*"
    ]
  }
}

resource "aws_iam_role_policy" "profile_http_api_lambda_apigw_gha" {
  count = var.enable_github_oidc && contains(local.iam_profile_set, "http-api-lambda-apigw") ? 1 : 0

  name   = "${local.resource_prefix}-gha-http-api-lambda-apigw"
  role   = aws_iam_role.github_deploy[0].id
  policy = data.aws_iam_policy_document.profile_http_api_lambda_apigw_gha[0].json
}

# ------------------------------------------------------------------------------
# Profile: scheduled-job
# ------------------------------------------------------------------------------
# Prefix-scoped EventBridge Scheduler + DynamoDB + PassRole to Scheduler
# (for scheduled ingest/worker workloads such as abs-explorer).
data "aws_iam_policy_document" "profile_scheduled_job_hcp" {
  count = contains(local.iam_profile_set, "scheduled-job") ? 1 : 0

  statement {
    sid    = "ManageScopedSchedulerGroupsAndSchedules"
    effect = "Allow"
    actions = [
      "scheduler:CreateSchedule",
      "scheduler:CreateScheduleGroup",
      "scheduler:DeleteSchedule",
      "scheduler:DeleteScheduleGroup",
      "scheduler:GetSchedule",
      "scheduler:GetScheduleGroup",
      "scheduler:ListTagsForResource",
      "scheduler:TagResource",
      "scheduler:UntagResource",
      "scheduler:UpdateSchedule"
    ]
    resources = [
      "arn:aws:scheduler:${var.selected_region}:${local.account_id}:schedule/${local.resource_prefix}-*/*",
      "arn:aws:scheduler:${var.selected_region}:${local.account_id}:schedule-group/${local.resource_prefix}-*"
    ]
  }

  statement {
    sid     = "PassOnlyScopedRolesToScheduler"
    effect  = "Allow"
    actions = ["iam:PassRole"]
    resources = [
      "arn:aws:iam::${local.account_id}:role/${var.naming_prefix}/${var.repo}/${local.resource_prefix}-*"
    ]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["scheduler.amazonaws.com"]
    }
  }

  statement {
    sid    = "ManageScopedDynamoDBTables"
    effect = "Allow"
    actions = [
      "dynamodb:CreateTable",
      "dynamodb:DeleteTable",
      "dynamodb:DescribeContinuousBackups",
      "dynamodb:DescribeTable",
      "dynamodb:DescribeTimeToLive",
      "dynamodb:ListTagsOfResource",
      "dynamodb:TagResource",
      "dynamodb:UntagResource",
      "dynamodb:UpdateContinuousBackups",
      "dynamodb:UpdateTable",
      "dynamodb:UpdateTimeToLive"
    ]
    resources = [
      "arn:aws:dynamodb:${var.selected_region}:${local.account_id}:table/${local.resource_prefix}-*"
    ]
  }
}

resource "aws_iam_role_policy" "profile_scheduled_job_hcp" {
  count = contains(local.iam_profile_set, "scheduled-job") ? 1 : 0

  name   = "${local.resource_prefix}-profile-scheduled-job"
  role   = module.hcp_workspace_role.deploy_role_name
  policy = data.aws_iam_policy_document.profile_scheduled_job_hcp[0].json
}
