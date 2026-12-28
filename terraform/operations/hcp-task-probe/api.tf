resource "aws_api_gateway_rest_api" "probe" {
  name = local.name
  endpoint_configuration {
    types = ["REGIONAL"]
  }
  lifecycle {
    create_before_destroy = true
  }
  depends_on = [terraform_data.review_only]
}

resource "aws_api_gateway_resource" "webhook" {
  rest_api_id = aws_api_gateway_rest_api.probe.id
  parent_id   = aws_api_gateway_rest_api.probe.root_resource_id
  path_part   = "webhook"
}

resource "aws_api_gateway_request_validator" "webhook" {
  name                        = "${local.name}-signature-header"
  rest_api_id                 = aws_api_gateway_rest_api.probe.id
  validate_request_body       = false
  validate_request_parameters = true
}

# Default to IAM authorization while creating the stage and WAF association.
# HCP cannot sign IAM requests; public access is a later, separately reviewed
# transition and the handler MUST verify the signed HCP payload. Gateway header
# validation checks presence only; it does not verify the signature.
resource "aws_api_gateway_method" "webhook" {
  rest_api_id          = aws_api_gateway_rest_api.probe.id
  resource_id          = aws_api_gateway_resource.webhook.id
  http_method          = "POST"
  authorization        = var.enable_public_post ? "NONE" : "AWS_IAM"
  request_validator_id = aws_api_gateway_request_validator.webhook.id
  request_parameters = {
    "method.request.header.X-TFC-Task-Signature" = true
  }
}

resource "aws_api_gateway_integration" "webhook" {
  rest_api_id             = aws_api_gateway_rest_api.probe.id
  resource_id             = aws_api_gateway_resource.webhook.id
  http_method             = aws_api_gateway_method.webhook.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.probe.invoke_arn
}

resource "aws_lambda_permission" "api" {
  statement_id  = "AllowOnlyProbePost"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.probe.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.probe.execution_arn}/probe/POST/webhook"
}

resource "aws_api_gateway_deployment" "probe" {
  rest_api_id = aws_api_gateway_rest_api.probe.id
  triggers = {
    redeployment = sha1(jsonencode([aws_api_gateway_resource.webhook, aws_api_gateway_request_validator.webhook, aws_api_gateway_method.webhook, aws_api_gateway_integration.webhook]))
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_cloudwatch_log_group" "api" {
  # checkov:skip=CKV_AWS_158: Proposed reviewed exception: owner selected CloudWatch default at-rest encryption for sanitized temporary probe logs; actual content and access remain unverified.
  # checkov:skip=CKV_AWS_338: Proposed reviewed exception: owner selected seven-day retention for this disposable probe; not a production retention standard.
  name              = "/aws/apigateway/${local.name}"
  retention_in_days = 7
  depends_on        = [terraform_data.review_only]
}

resource "aws_api_gateway_stage" "probe" {
  # checkov:skip=CKV2_AWS_51: Proposed exception for review: backend client certificates authenticate API Gateway to HTTP backends; this stage uses only a Lambda proxy. Reassess if any HTTP backend is added. This is not inbound HCP authentication.
  # checkov:skip=CKV_AWS_120: Proposed stage-wide exception for review: signed webhook requests can carry a temporary bearer in the body, and cached responses could bypass per-request validation; reassess if routes are added.
  rest_api_id           = aws_api_gateway_rest_api.probe.id
  deployment_id         = aws_api_gateway_deployment.probe.id
  stage_name            = "probe"
  cache_cluster_enabled = false
  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api.arn
    format          = jsonencode({ requestId = "$context.requestId", status = "$context.status", method = "$context.httpMethod", responseLength = "$context.responseLength" })
  }
  xray_tracing_enabled = false
}

resource "aws_api_gateway_method_settings" "probe" {
  # checkov:skip=CKV_AWS_225: Proposed wildcard exception for review: webhook request bodies can carry temporary credentials, and cached responses could bypass validation; reassess if routes or overrides are added.
  rest_api_id = aws_api_gateway_rest_api.probe.id
  stage_name  = aws_api_gateway_stage.probe.stage_name
  method_path = "*/*"
  settings {
    metrics_enabled        = true
    logging_level          = "OFF"
    data_trace_enabled     = false
    throttling_rate_limit  = 2
    throttling_burst_limit = 2
    caching_enabled        = false
  }
}

resource "aws_wafv2_web_acl" "probe" {
  name  = local.name
  scope = "REGIONAL"
  default_action {
    allow {}
  }
  rule {
    name     = "per-ip-rate-limit"
    priority = 0
    action {
      block {}
    }
    statement {
      rate_based_statement {
        aggregate_key_type    = "IP"
        limit                 = 100
        evaluation_window_sec = 60
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "per-ip-rate-limit"
      sampled_requests_enabled   = false
    }
  }
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "hcp-task-probe"
    sampled_requests_enabled   = false
  }
  depends_on = [terraform_data.review_only]
}

resource "aws_wafv2_web_acl_association" "probe" {
  resource_arn = aws_api_gateway_stage.probe.arn
  web_acl_arn  = aws_wafv2_web_acl.probe.arn
}

# HTTP failures do not necessarily increment the Lambda Errors metric because
# the handler returns fixed 4xx/5xx responses rather than raising exceptions.
# These alarms intentionally have no notification action until one is approved.
resource "aws_cloudwatch_metric_alarm" "api" {
  for_each            = toset(["4XXError", "5XXError"])
  alarm_name          = "${local.name}-api-${lower(each.key)}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = each.key
  namespace           = "AWS/ApiGateway"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  dimensions = {
    ApiName = aws_api_gateway_rest_api.probe.name
    Stage   = aws_api_gateway_stage.probe.stage_name
  }
}

resource "aws_cloudwatch_metric_alarm" "lambda" {
  for_each            = toset(["Errors", "Throttles"])
  alarm_name          = "${local.name}-${lower(each.key)}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = each.key
  namespace           = "AWS/Lambda"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = aws_lambda_function.probe.function_name }
}
