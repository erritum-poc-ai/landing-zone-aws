output "resolved_landing_zone_context" {
  description = "Landing-zone metadata resolved from SSM Parameter Store at plan time."
  sensitive   = true
  value = {
    account_id      = data.aws_ssm_parameter.account_id.value
    deploy_role_arn = data.aws_ssm_parameter.deploy_role_arn.value
    primary_region  = data.aws_ssm_parameter.primary_region.value
    shared_vpc_id   = data.aws_ssm_parameter.shared_vpc_id.value
  }
}
