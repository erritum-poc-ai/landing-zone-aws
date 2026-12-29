terraform {
  required_version = ">= 1.17.0, < 1.18.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.70.0, < 7.0.0"
    }
  }
}

resource "aws_iam_role" "writer" {
  name = var.name
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = var.account }
        ArnEquals    = { "aws:SourceArn" = var.source_bucket }
      }
    }]
  })
}
resource "aws_iam_role_policy" "writer" {
  name = "replicate-versions-only"
  role = aws_iam_role.writer.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetReplicationConfiguration"]
        Resource = var.source_bucket
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObjectVersionForReplication", "s3:GetObjectVersionAcl", "s3:GetObjectVersionTagging", "s3:GetObjectRetention", "s3:GetObjectLegalHold"]
        Resource = "${var.source_bucket}/*"
      },
      {
        Effect    = "Allow"
        Action    = ["s3:ReplicateObject", "s3:ReplicateTags"]
        Resource  = "${var.destination_bucket}/*"
        Condition = { StringEquals = { "s3:ResourceAccount" = var.account } }
      },
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = var.source_key
        Condition = {
          StringEquals = { "kms:ViaService" = "s3.ap-southeast-2.amazonaws.com" }
          StringLike   = { "kms:EncryptionContext:aws:s3:arn" = [var.source_bucket, "${var.source_bucket}/*"] }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Encrypt", "kms:GenerateDataKey", "kms:Decrypt"]
        Resource = var.destination_key
        Condition = {
          StringEquals = { "kms:ViaService" = "s3.ap-southeast-4.amazonaws.com" }
          StringLike   = { "kms:EncryptionContext:aws:s3:arn" = [var.destination_bucket, "${var.destination_bucket}/*"] }
        }
      }
    ]
  })
}
