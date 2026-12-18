resource "aws_sqs_queue" "dead_letters" {
  name                    = "${local.name}-dead-letters"
  sqs_managed_sse_enabled = true
}
