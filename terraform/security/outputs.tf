output "log_archive_bucket_id" {
  description = "S3 bucket ID receiving Organisation CloudTrail logs in erritum-log-archive."
  value       = aws_s3_bucket.log_archive.id
}

output "log_archive_kms_key_arn" {
  description = "KMS key ARN encrypting Organisation CloudTrail logs."
  value       = aws_kms_key.cloudtrail.arn
}

output "org_cloudtrail_arn" {
  description = "ARN of the multi-region Organisation CloudTrail."
  value       = aws_cloudtrail.org.arn
}

output "config_aggregator_arn" {
  description = "ARN of the AWS Config Organisation Aggregator in erritum-audit."
  value       = aws_config_configuration_aggregator.org.arn
}

output "audit_config_delivery_bucket" {
  description = "Audit-account S3 bucket receiving AWS Config history."
  value       = aws_s3_bucket.audit_config.id
}

output "guardduty_detector_id" {
  description = "GuardDuty detector ID in erritum-audit (null if disabled)."
  value       = var.enable_guardduty ? aws_guardduty_detector.audit[0].id : null
}

output "trail_delivery_topic_arn" {
  description = "Encrypted delivery notification topic. Subscribers must be approved separately."
  value       = aws_sns_topic.trail_delivery.arn
}
