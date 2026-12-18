output "reader_role_arn" {
  description = "Set this ARN in the corresponding reader_roles entry of the checker workspace."
  value       = aws_iam_role.reader.arn
}
