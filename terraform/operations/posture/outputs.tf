output "alert_topic_arn" {
  description = "Subscribe and confirm an approved operator email in SNS outside Terraform."
  value       = aws_sns_topic.alerts.arn
}

output "checker_role_arn" {
  description = "Principal to trust in the management and log-archive reader roles."
  value       = aws_iam_role.checker.arn
}
