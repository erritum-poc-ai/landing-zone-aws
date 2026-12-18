resource "aws_iam_role" "reader" {
  name = "erritum-lz-daily-posture-${var.reader_scope}-reader"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::${var.audit_account_id}:root" }
      # The exact role condition avoids trusting other audit-account principals.
      Condition = {
        ArnEquals = { "aws:PrincipalArn" = "arn:aws:iam::${var.audit_account_id}:role/erritum-lz-daily-posture-runtime" }
      }
    }]
  })
}

resource "aws_iam_role_policy" "reader" {
  name = "read-posture-configuration"
  role = aws_iam_role.reader.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = var.reader_scope == "management" ? ["cloudtrail:GetTrail", "cloudtrail:GetTrailStatus"] : ["s3:GetAccountPublicAccessBlock"]
      Resource = var.reader_scope == "management" ? "arn:aws:cloudtrail:${var.primary_region}:${var.reader_account_id}:trail/erritum-org-trail" : "*"
    }]
  })
}
