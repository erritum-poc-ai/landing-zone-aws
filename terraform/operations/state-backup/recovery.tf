# This role can be assumed only by the explicitly approved management-account
# principal. It cannot alter or delete state objects or infrastructure.
resource "aws_iam_role" "recovery" {
  name = "${local.name}-recovery"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.management_account_id}:root" }
      Action    = "sts:AssumeRole"
      Condition = { ArnEquals = { "aws:PrincipalArn" = var.recovery_principal_arn } }
    }]
  })
}

resource "aws_iam_role_policy" "recovery" {
  name = "read-and-decrypt-backup-snapshots"
  role = aws_iam_role.recovery.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = ["s3:ListBucket", "s3:ListBucketVersions"]
        Resource  = aws_s3_bucket.backup.arn
        Condition = { StringLike = { "s3:prefix" = ["states/*"] } }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion"]
        Resource = "${aws_s3_bucket.backup.arn}/states/*"
      },
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = aws_kms_key.backup.arn
        Condition = {
          StringEquals = { "kms:ViaService" = "s3.${var.primary_region}.amazonaws.com" }
          StringLike   = { "kms:EncryptionContext:aws:s3:arn" = "${aws_s3_bucket.backup.arn}/states/*" }
        }
      }
    ]
  })
}
