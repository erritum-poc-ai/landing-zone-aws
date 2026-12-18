# ==============================================================================
# AWS Organizations Tag Policy
# ==============================================================================
# Enforces canonical tag key casing and allowed tag values across supported AWS
# resource types. Mandatory PRESENCE of all 7 tags on every Terraform resource
# is enforced at plan time by policies/opa/mandatory_tags.rego and
# policies/sentinel/mandatory-tags.sentinel.

locals {
  enforced_resource_types = [
    "dynamodb:table",
    "ec2:instance",
    "ec2:volume",
    "ec2:vpc",
    "ecs:cluster",
    "kms:key",
    "lambda:function",
    "logs:log-group",
    "rds:ALL_SUPPORTED",
    "s3:bucket",
    "secretsmanager:secret",
    "sns:topic",
    "sqs:queue"
  ]

  tag_policy_document = {
    tags = {
      org = {
        tag_key      = { "@@assign" = "org" }
        tag_value    = { "@@assign" = ["erritum-poc-ai"] }
        enforced_for = { "@@assign" = local.enforced_resource_types }
      }
      repo = {
        tag_key      = { "@@assign" = "repo" }
        enforced_for = { "@@assign" = local.enforced_resource_types }
      }
      owner = {
        tag_key      = { "@@assign" = "owner" }
        enforced_for = { "@@assign" = local.enforced_resource_types }
      }
      environment = {
        tag_key      = { "@@assign" = "environment" }
        tag_value    = { "@@assign" = ["dev", "staging", "prod", "sandbox"] }
        enforced_for = { "@@assign" = local.enforced_resource_types }
      }
      cost-centre = {
        tag_key      = { "@@assign" = "cost-centre" }
        enforced_for = { "@@assign" = local.enforced_resource_types }
      }
      managed-by = {
        tag_key      = { "@@assign" = "managed-by" }
        tag_value    = { "@@assign" = ["terraform"] }
        enforced_for = { "@@assign" = local.enforced_resource_types }
      }
      data-classification = {
        tag_key      = { "@@assign" = "data-classification" }
        tag_value    = { "@@assign" = ["public", "internal", "confidential", "restricted"] }
        enforced_for = { "@@assign" = local.enforced_resource_types }
      }
    }
  }
}

resource "aws_organizations_policy" "mandatory_tags" {
  name        = "${var.naming_prefix}-mandatory-tags"
  description = "Enforces canonical casing and allowed values for the 7 mandatory organisation tags."
  type        = "TAG_POLICY"
  content     = jsonencode(local.tag_policy_document)
}

resource "aws_organizations_policy_attachment" "mandatory_tags_root" {
  policy_id = aws_organizations_policy.mandatory_tags.id
  target_id = local.root_id
}
