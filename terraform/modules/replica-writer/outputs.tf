output "arn" {
  description = "S3 service role ARN with the replication policy attached."
  value       = aws_iam_role.writer.arn
  depends_on  = [aws_iam_role_policy.writer]
}
