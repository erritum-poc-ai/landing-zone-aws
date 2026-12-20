"""Offline regression guard for the review-only HCP probe API exceptions.

This is not an authorization boundary or a live-state check. It deliberately
requires the current single-route, Lambda-proxy topology; changes to that
shape require a separately reviewed update to these checks and the exceptions.
"""
from pathlib import Path

import hcl2


class GuardError(ValueError):
    pass


EXPECTED = {
    "terraform_data": {"review_only"},
    "archive_file": {"probe"},
    "aws_cloudwatch_log_group": {"api", "probe"},
    "aws_iam_role": {"probe"},
    "aws_iam_role_policy": {"probe"},
    "aws_lambda_function": {"probe"},
    "aws_lambda_permission": {"api"},
    "aws_wafv2_web_acl": {"probe"},
    "aws_wafv2_web_acl_association": {"probe"},
    "aws_cloudwatch_metric_alarm": {"api", "lambda"},
    "aws_api_gateway_rest_api": {"probe"},
    "aws_api_gateway_resource": {"webhook"},
    "aws_api_gateway_request_validator": {"webhook"},
    "aws_api_gateway_method": {"webhook"},
    "aws_api_gateway_integration": {"webhook"},
    "aws_api_gateway_deployment": {"probe"},
    "aws_api_gateway_stage": {"probe"},
    "aws_api_gateway_method_settings": {"probe"},
}


def load_documents(directory):
    directory = Path(directory)
    # Terraform also loads .tf.json; do not silently omit a second syntax.
    if any(directory.glob("*.tf.json")):
        raise GuardError("JSON Terraform configuration requires review")
    paths = sorted(directory.glob("*.tf"))
    if not paths or any(path.is_symlink() for path in paths):
        raise GuardError("missing or symlinked Terraform source")
    if any(path.name == "override.tf" or path.name.endswith("_override.tf") for path in paths):
        raise GuardError("Terraform override files require review")
    documents = []
    for path in paths:
        with path.open(encoding="utf-8") as source:
            documents.append(hcl2.load(source))
    return documents


def check(documents):
    resources = {}
    public_access_variables = []
    for document in documents:
        for group in document.get("variable", []):
            if "enable_public_post" in group:
                public_access_variables.append(group["enable_public_post"])
        if any(document.get(key) for key in ("module", "data", "import", "moved", "removed", "check")):
            raise GuardError("modules or indirect Terraform operations require review")
        for group in document.get("resource", []):
            for resource_type, instances in group.items():
                if resource_type not in EXPECTED:
                    raise GuardError("additional resource type requires review")
                for name, attributes in instances.items():
                    key = (resource_type, name)
                    if key in resources:
                        raise GuardError("duplicate Terraform resource")
                    if "provisioner" in attributes:
                        raise GuardError("provisioners require review")
                    resources[key] = attributes

    if len(public_access_variables) != 1:
        raise GuardError("exactly one public access variable is required")
    public_default = public_access_variables[0].get("default")
    if public_default != [False] or type(public_default[0]) is not bool:
        raise GuardError("public access must default to false")

    for resource_type, names in EXPECTED.items():
        actual = {name for kind, name in resources if kind == resource_type}
        if actual != names:
            raise GuardError("unexpected Terraform topology: " + resource_type)
    for (kind, _), attributes in resources.items():
        if kind.startswith("aws_api_gateway_") and any(key in attributes for key in ("count", "for_each", "dynamic")):
            raise GuardError("dynamic API Gateway topology requires review")
    for name in ("api", "probe"):
        log_group = resources[("aws_cloudwatch_log_group", name)]
        retention = log_group.get("retention_in_days")
        if retention != [7] or type(retention[0]) is not int:
            raise GuardError("probe log retention requires review")
        if "kms_key_id" in log_group or "lifecycle" in log_group:
            raise GuardError("probe log encryption or lifecycle requires review")

    api = resources[("aws_api_gateway_rest_api", "probe")]
    stage = resources[("aws_api_gateway_stage", "probe")]
    settings = resources[("aws_api_gateway_method_settings", "probe")]
    route = resources[("aws_api_gateway_resource", "webhook")]
    validator = resources[("aws_api_gateway_request_validator", "webhook")]
    deployment = resources[("aws_api_gateway_deployment", "probe")]
    method = resources[("aws_api_gateway_method", "webhook")]
    integration = resources[("aws_api_gateway_integration", "webhook")]
    if any("lifecycle" in attributes for attributes in (stage, settings, route, validator, method, integration)):
        raise GuardError("API lifecycle overrides require review")
    api_lifecycle = api.get("lifecycle")
    if not isinstance(api_lifecycle, list) or len(api_lifecycle) != 1 or not isinstance(api_lifecycle[0], dict):
        raise GuardError("REST API lifecycle requires review")
    create_first = api_lifecycle[0].get("create_before_destroy")
    if set(api_lifecycle[0]) != {"create_before_destroy"} or create_first != [True] or type(create_first[0]) is not bool:
        raise GuardError("REST API lifecycle requires review")
    if "body" in api or "clone_from" in api:
        raise GuardError("OpenAPI or cloned API routes require review")
    if "canary_settings" in stage:
        raise GuardError("canary deployment settings require review")
    if stage.get("cache_cluster_enabled") != [False] or type(stage["cache_cluster_enabled"][0]) is not bool:
        raise GuardError("stage cache must be explicitly disabled")
    blocks = settings.get("settings")
    if not isinstance(blocks, list) or len(blocks) != 1 or not isinstance(blocks[0], dict):
        raise GuardError("exactly one method settings block is required")
    cache = blocks[0].get("caching_enabled")
    if cache != [False] or type(cache[0]) is not bool or settings.get("method_path") != ["*/*"]:
        raise GuardError("wildcard method cache must be explicitly disabled")
    if method.get("http_method") != ["POST"]:
        raise GuardError("only the dedicated POST method is permitted")
    if method.get("authorization") != ['${var.enable_public_post ? "NONE" : "AWS_IAM"}']:
        raise GuardError("webhook authorization requires review")
    required_header = [{"method.request.header.X-TFC-Task-Signature": True}]
    header = method.get("request_parameters")
    if header != required_header or type(header[0]["method.request.header.X-TFC-Task-Signature"]) is not bool:
        raise GuardError("signature header must remain required")
    if method.get("request_validator_id") != ["${aws_api_gateway_request_validator.webhook.id}"]:
        raise GuardError("webhook request validator requires review")
    enabled = validator.get("validate_request_parameters")
    if enabled != [True] or type(enabled[0]) is not bool:
        raise GuardError("parameter validation must remain enabled")
    if integration.get("type") != ["AWS_PROXY"] or integration.get("uri") != ["${aws_lambda_function.probe.invoke_arn}"]:
        raise GuardError("only the reviewed Lambda proxy integration is permitted")

    api_ref = ["${aws_api_gateway_rest_api.probe.id}"]
    resource_ref = ["${aws_api_gateway_resource.webhook.id}"]
    if any(attributes.get("rest_api_id") != api_ref for attributes in (stage, settings, method, integration, deployment, validator)):
        raise GuardError("API Gateway resources must reference the reviewed REST API")
    expected_trigger = "${sha1(jsonencode(['${aws_api_gateway_resource.webhook}', '${aws_api_gateway_request_validator.webhook}', '${aws_api_gateway_method.webhook}', '${aws_api_gateway_integration.webhook}']))}"
    if deployment.get("triggers") != [{"redeployment": expected_trigger}]:
        raise GuardError("deployment trigger must cover the reviewed API components")
    lifecycle = deployment.get("lifecycle")
    if not isinstance(lifecycle, list) or len(lifecycle) != 1 or not isinstance(lifecycle[0], dict):
        raise GuardError("deployment lifecycle requires review")
    create_first = lifecycle[0].get("create_before_destroy")
    if set(lifecycle[0]) != {"create_before_destroy"} or create_first != [True] or type(create_first[0]) is not bool:
        raise GuardError("deployment lifecycle requires review")
    if route.get("rest_api_id") != api_ref or route.get("parent_id") != ["${aws_api_gateway_rest_api.probe.root_resource_id}"] or route.get("path_part") != ["webhook"]:
        raise GuardError("the webhook route differs from the reviewed topology")
    allowed_deployment_keys = {"rest_api_id", "triggers", "lifecycle", "__start_line__", "__end_line__"}
    if set(deployment) - allowed_deployment_keys:
        raise GuardError("additional deployment attributes require review")
    if stage.get("deployment_id") != ["${aws_api_gateway_deployment.probe.id}"]:
        raise GuardError("stage must reference the reviewed deployment")
    if method.get("resource_id") != resource_ref or integration.get("resource_id") != resource_ref:
        raise GuardError("method and integration must reference the reviewed route")
    if integration.get("http_method") != ["${aws_api_gateway_method.webhook.http_method}"] or integration.get("integration_http_method") != ["POST"]:
        raise GuardError("integration method references differ from the reviewed topology")
    if settings.get("stage_name") != ["${aws_api_gateway_stage.probe.stage_name}"]:
        raise GuardError("method settings must reference the reviewed stage")


def main():
    root = Path(__file__).resolve().parent.parent
    try:
        check(load_documents(root / "terraform" / "operations" / "hcp-task-probe"))
    except (GuardError, OSError, ValueError) as exc:
        print("HCP probe API guard failed:", type(exc).__name__)
        return 1
    print("HCP probe API guard passed; live settings remain unverified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
