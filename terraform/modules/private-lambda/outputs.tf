output "subnets" {
  description = "Private subnet IDs with NAT routes."
  value       = aws_subnet.private[*].id
  depends_on  = [aws_iam_role_policy.interfaces, aws_route_table_association.private, aws_flow_log.runtime]
}
output "security_group" {
  description = "HTTPS-only function security group ID."
  value       = aws_security_group.runtime.id
}
