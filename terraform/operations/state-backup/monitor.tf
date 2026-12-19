# The audit posture checker can read marker objects only, never state snapshots.
resource "aws_iam_role" "marker_reader" {
  name = "${local.name}-marker-reader"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.audit_account_id}:root" }
      Action    = "sts:AssumeRole"
      Condition = { ArnEquals = { "aws:PrincipalArn" = "arn:aws:iam::${var.audit_account_id}:role/erritum-lz-daily-posture-runtime" } }
    }]
  })
}

resource "aws_iam_role_policy" "marker_reader" {
  name = "read-backup-markers-only"
  role = aws_iam_role.marker_reader.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "${aws_s3_bucket.backup.arn}/markers/*"
    }]
  })
}
