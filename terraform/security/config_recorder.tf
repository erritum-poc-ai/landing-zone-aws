# Customer-managed recorder for the audit account only. Resource types are the
# Config-supported subset of the FSBP v1.0.0 and CIS v1.2.0 requirements as of
# 2026-12-19; review the list when enabled controls or AWS support change.
# https://docs.aws.amazon.com/securityhub/latest/userguide/controls-config-resources.html
locals {
  audit_config_resource_types = [
    "AWS::ACM::Certificate",
    "AWS::ApiGateway::DomainName",
    "AWS::ApiGateway::Stage",
    "AWS::ApiGatewayV2::Stage",
    "AWS::AppSync::GraphQLApi",
    "AWS::AutoScaling::AutoScalingGroup",
    "AWS::AutoScaling::LaunchConfiguration",
    "AWS::Backup::RecoveryPoint",
    "AWS::Bedrock::DataSource",
    "AWS::BedrockAgentCore::BrowserCustom",
    "AWS::BedrockAgentCore::CodeInterpreterCustom",
    "AWS::BedrockAgentCore::Gateway",
    "AWS::BedrockAgentCore::Runtime",
    "AWS::CloudFormation::Stack",
    "AWS::CloudFront::Distribution",
    "AWS::CloudTrail::EventDataStore",
    "AWS::CodeBuild::Project",
    "AWS::CodeBuild::ReportGroup",
    "AWS::Cognito::IdentityPool",
    "AWS::Cognito::UserPool",
    "AWS::Connect::Instance",
    "AWS::DMS::Endpoint",
    "AWS::DMS::ReplicationInstance",
    "AWS::DMS::ReplicationTask",
    "AWS::DataSync::Task",
    "AWS::DynamoDB::Table",
    "AWS::EC2::ClientVpnEndpoint",
    "AWS::EC2::Instance",
    "AWS::EC2::LaunchTemplate",
    "AWS::EC2::NetworkAcl",
    "AWS::EC2::NetworkInterface",
    "AWS::EC2::SecurityGroup",
    "AWS::EC2::SnapshotBlockPublicAccess",
    "AWS::EC2::SpotFleet",
    "AWS::EC2::Subnet",
    "AWS::EC2::TransitGateway",
    "AWS::EC2::VPCBlockPublicAccessOptions",
    "AWS::EC2::VPNConnection",
    "AWS::EC2::Volume",
    "AWS::ECR::Repository",
    "AWS::ECS::CapacityProvider",
    "AWS::ECS::Cluster",
    "AWS::ECS::Service",
    "AWS::ECS::TaskDefinition",
    "AWS::ECS::TaskSet",
    "AWS::EFS::AccessPoint",
    "AWS::EFS::FileSystem",
    "AWS::EKS::Cluster",
    "AWS::EKS::Nodegroup",
    "AWS::EMR::SecurityConfiguration",
    "AWS::ElasticBeanstalk::Environment",
    "AWS::ElasticLoadBalancing::LoadBalancer",
    "AWS::ElasticLoadBalancingV2::Listener",
    "AWS::ElasticLoadBalancingV2::LoadBalancer",
    "AWS::Elasticsearch::Domain",
    "AWS::Glue::Job",
    "AWS::Glue::MLTransform",
    "AWS::IAM::Group",
    "AWS::IAM::Policy",
    "AWS::IAM::Role",
    "AWS::IAM::User",
    "AWS::KMS::Key",
    "AWS::KafkaConnect::Connector",
    "AWS::Kinesis::Stream",
    "AWS::Lambda::Function",
    "AWS::MSK::Cluster",
    "AWS::NetworkFirewall::Firewall",
    "AWS::NetworkFirewall::FirewallPolicy",
    "AWS::NetworkFirewall::RuleGroup",
    "AWS::OpenSearch::Domain",
    "AWS::RDS::DBCluster",
    "AWS::RDS::DBClusterSnapshot",
    "AWS::RDS::DBInstance",
    "AWS::RDS::DBProxy",
    "AWS::RDS::DBSnapshot",
    "AWS::RDS::EventSubscription",
    "AWS::RDS::GlobalCluster",
    "AWS::Redshift::Cluster",
    "AWS::Redshift::ClusterSubnetGroup",
    "AWS::Route53::HostedZone",
    "AWS::S3::AccessPoint",
    "AWS::S3::AccountPublicAccessBlock",
    "AWS::S3::Bucket",
    "AWS::S3::MultiRegionAccessPoint",
    "AWS::S3Express::DirectoryBucket",
    "AWS::SNS::Topic",
    "AWS::SQS::Queue",
    "AWS::SSM::AssociationCompliance",
    "AWS::SSM::ManagedInstanceInventory",
    "AWS::SSM::PatchCompliance",
    "AWS::SageMaker::FeatureGroup",
    "AWS::SageMaker::InferenceExperiment",
    "AWS::SageMaker::Model",
    "AWS::SageMaker::ModelExplainabilityJobDefinition",
    "AWS::SageMaker::ModelQualityJobDefinition",
    "AWS::SageMaker::MonitoringSchedule",
    "AWS::SageMaker::NotebookInstance",
    "AWS::SecretsManager::Secret",
    "AWS::StepFunctions::StateMachine",
    "AWS::Transfer::Connector",
    "AWS::WAF::Rule",
    "AWS::WAF::RuleGroup",
    "AWS::WAF::WebACL",
    "AWS::WAFRegional::Rule",
    "AWS::WAFRegional::RuleGroup",
    "AWS::WAFRegional::WebACL",
    "AWS::WAFv2::RuleGroup",
    "AWS::WAFv2::WebACL",
  ]
}

resource "aws_iam_service_linked_role" "audit_config" {
  provider         = aws.audit
  aws_service_name = "config.amazonaws.com"
  description      = "AWS-managed role for the audit account Config recorder."
}

resource "aws_s3_bucket" "audit_config" {
  # checkov:skip=CKV_AWS_144:Single-region audit scope; cross-region replication is not permitted.
  provider = aws.audit
  bucket   = "${var.naming_prefix}-audit-config-${local.audit_account}"
}

resource "aws_s3_bucket_public_access_block" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_kms_key" "audit_config" {
  provider                = aws.audit
  description             = "Audit account AWS Config delivery"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.audit_account}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Effect    = "Allow"
        Principal = { Service = "config.amazonaws.com" }
        Action    = ["kms:GenerateDataKey", "kms:Decrypt"]
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceAccount" = local.audit_account }
          ArnLike      = { "aws:SourceArn" = "arn:aws:config:${var.primary_region}:${local.audit_account}:*" }
        }
      }
    ]
  })
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.audit_config.arn
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id

  rule {
    id     = "expire-config-history"
    status = "Enabled"
    filter {}
    expiration {
      days = var.log_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = var.log_retention_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.audit_config]
}

data "aws_iam_policy_document" "audit_config_bucket" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [aws_s3_bucket.audit_config.arn, "${aws_s3_bucket.audit_config.arn}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid     = "ConfigBucketChecks"
    effect  = "Allow"
    actions = ["s3:GetBucketAcl", "s3:ListBucket"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    resources = [aws_s3_bucket.audit_config.arn]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.audit_account]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:config:${var.primary_region}:${local.audit_account}:*"]
    }
  }

  statement {
    sid     = "ConfigDelivery"
    effect  = "Allow"
    actions = ["s3:PutObject"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    resources = ["${aws_s3_bucket.audit_config.arn}/AWSLogs/${local.audit_account}/Config/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.audit_account]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:config:${var.primary_region}:${local.audit_account}:*"]
    }
  }
}

resource "aws_s3_bucket_policy" "audit_config" {
  provider = aws.audit
  bucket   = aws_s3_bucket.audit_config.id
  policy   = data.aws_iam_policy_document.audit_config_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.audit_config]
}

resource "aws_config_configuration_recorder" "audit" {
  # checkov:skip=CKV2_AWS_48:Record the explicitly scoped CSPM standards resource types instead of all current and future resources; review the list when controls change.
  provider = aws.audit
  name     = "${var.naming_prefix}-audit-cspm"
  role_arn = aws_iam_service_linked_role.audit_config.arn

  recording_group {
    all_supported = false
    # The explicit list includes the four global IAM types in this Region.
    include_global_resource_types = false
    resource_types                = local.audit_config_resource_types
    recording_strategy {
      use_only = "INCLUSION_BY_RESOURCE_TYPES"
    }
  }

  recording_mode {
    recording_frequency = "CONTINUOUS"
  }
}

resource "aws_config_delivery_channel" "audit" {
  provider       = aws.audit
  name           = "${var.naming_prefix}-audit-cspm"
  s3_bucket_name = aws_s3_bucket.audit_config.bucket
  s3_kms_key_arn = aws_kms_key.audit_config.arn

  depends_on = [aws_config_configuration_recorder.audit, aws_s3_bucket_policy.audit_config,
  aws_s3_bucket_server_side_encryption_configuration.audit_config]
}

resource "aws_config_configuration_recorder_status" "audit" {
  # checkov:skip=CKV2_AWS_45:The recorder is enabled but intentionally records only the approved CSPM resource types, not all supported resources.
  provider   = aws.audit
  name       = aws_config_configuration_recorder.audit.name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.audit]
}

resource "aws_s3_bucket_notification" "audit_config" {
  provider    = aws.audit
  bucket      = aws_s3_bucket.audit_config.id
  eventbridge = true
}
