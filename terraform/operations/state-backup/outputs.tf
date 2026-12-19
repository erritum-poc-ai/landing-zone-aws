output "backup_bucket_name" {
  description = "Dedicated encrypted state backup bucket; use read-only metadata checks for monitoring."
  value       = aws_s3_bucket.backup.id
}

output "alert_topic_arn" {
  description = "Encrypted alert topic; subscribe and confirm an approved recipient outside Terraform."
  value       = aws_sns_topic.alerts.arn
}

output "marker_reader_role_arn" {
  description = "Cross-account role readable only by the posture Lambda, with access only to non-secret marker objects."
  value       = aws_iam_role.marker_reader.arn
}

output "recovery_role_arn" {
  description = "Dedicated, read-only recovery role; only the explicitly approved principal may assume it."
  value       = aws_iam_role.recovery.arn
}
