import copy
import re
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import hcp_probe_iac_guard as guard


def find_resource(documents, resource_type, name):
    for document in documents:
        for group in document.get("resource", []):
            if name in group.get(resource_type, {}):
                return group[resource_type][name]
    raise AssertionError("test resource missing")


class ProbeGuardTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = guard.load_documents(ROOT / "terraform" / "operations" / "hcp-task-probe")

    def setUp(self):
        self.documents = copy.deepcopy(self.original)

    def test_reviewed_shape_passes(self):
        guard.check(self.documents)

    def test_additional_terraform_json_requires_review(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            (directory / "main.tf").write_text('terraform {}\n', encoding="utf-8")
            (directory / "extra.tf.json").write_text('{}', encoding="utf-8")
            with self.assertRaisesRegex(guard.GuardError, "JSON Terraform"):
                guard.load_documents(directory)

    def test_log_retention_or_encryption_change_requires_review(self):
        log_group = find_resource(self.documents, "aws_cloudwatch_log_group", "probe")
        log_group["retention_in_days"] = [1]
        with self.assertRaisesRegex(guard.GuardError, "log retention"):
            guard.check(self.documents)
        log_group["retention_in_days"] = [7]
        log_group["kms_key_id"] = ["example-key"]
        with self.assertRaisesRegex(guard.GuardError, "log encryption or lifecycle"):
            guard.check(self.documents)

    def test_stage_cache_enabled_or_missing_fails(self):
        stage = find_resource(self.documents, "aws_api_gateway_stage", "probe")
        stage["cache_cluster_enabled"] = [True]
        with self.assertRaisesRegex(guard.GuardError, "stage cache"):
            guard.check(self.documents)
        stage["cache_cluster_enabled"] = [0]
        with self.assertRaisesRegex(guard.GuardError, "stage cache"):
            guard.check(self.documents)
        del stage["cache_cluster_enabled"]
        with self.assertRaisesRegex(guard.GuardError, "stage cache"):
            guard.check(self.documents)

    def test_method_cache_or_specific_override_fails(self):
        settings = find_resource(self.documents, "aws_api_gateway_method_settings", "probe")
        settings["settings"][0]["caching_enabled"] = [True]
        with self.assertRaisesRegex(guard.GuardError, "method cache"):
            guard.check(self.documents)
        settings["settings"][0]["caching_enabled"] = [False]
        settings["method_path"] = ["webhook/POST"]
        with self.assertRaisesRegex(guard.GuardError, "method cache"):
            guard.check(self.documents)

    def test_extra_override_or_stage_fails(self):
        self.documents.append({"resource": [{"aws_api_gateway_method_settings": {"extra": {
            "method_path": ["webhook/POST"], "settings": [{"caching_enabled": [False]}],
        }}}]})
        with self.assertRaisesRegex(guard.GuardError, "topology"):
            guard.check(self.documents)

    def test_signature_header_and_validator_must_remain_configured(self):
        method = find_resource(self.documents, "aws_api_gateway_method", "webhook")
        method["request_parameters"] = [{"method.request.header.X-TFC-Task-Signature": False}]
        with self.assertRaisesRegex(guard.GuardError, "signature header"):
            guard.check(self.documents)
        method["request_parameters"] = [{"method.request.header.X-TFC-Task-Signature": True}]
        validator = find_resource(self.documents, "aws_api_gateway_request_validator", "webhook")
        validator["validate_request_parameters"] = [False]
        with self.assertRaisesRegex(guard.GuardError, "parameter validation"):
            guard.check(self.documents)

    def test_unconditional_public_auth_requires_review(self):
        method = find_resource(self.documents, "aws_api_gateway_method", "webhook")
        method["authorization"] = ["NONE"]
        with self.assertRaisesRegex(guard.GuardError, "authorization"):
            guard.check(self.documents)

    def test_http_backend_or_unexpected_uri_fails(self):
        integration = find_resource(self.documents, "aws_api_gateway_integration", "webhook")
        integration["type"] = ["HTTP_PROXY"]
        with self.assertRaisesRegex(guard.GuardError, "Lambda proxy"):
            guard.check(self.documents)
        integration["type"] = ["AWS_PROXY"]
        integration["uri"] = ["https://example.invalid"]
        with self.assertRaisesRegex(guard.GuardError, "Lambda proxy"):
            guard.check(self.documents)

    def test_openapi_or_extra_method_fails(self):
        api = find_resource(self.documents, "aws_api_gateway_rest_api", "probe")
        api["body"] = ["{}"]
        with self.assertRaisesRegex(guard.GuardError, "OpenAPI"):
            guard.check(self.documents)
        del api["body"]
        self.documents.append({"resource": [{"aws_api_gateway_method": {"extra": {"http_method": ["GET"]}}}]})
        with self.assertRaisesRegex(guard.GuardError, "topology"):
            guard.check(self.documents)

    def test_parsed_api_clone_and_stage_canary_are_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        for marker, addition, expected in (
            ('resource "aws_api_gateway_rest_api" "probe" {', '\n  clone_from = "existing-api"', 'cloned API'),
            ('resource "aws_api_gateway_stage" "probe" {', '\n  canary_settings { percent_traffic = 10 }', 'canary'),
        ):
            with self.subTest(expected=expected), tempfile.TemporaryDirectory() as tmp:
                destination = Path(tmp)
                for path in source.glob("*.tf"):
                    shutil.copyfile(path, destination / path.name)
                api = destination / "api.tf"
                text = api.read_text(encoding="utf-8")
                self.assertEqual(text.count(marker), 1)
                api.write_text(text.replace(marker, marker + addition, 1), encoding="utf-8")
                with self.assertRaisesRegex(guard.GuardError, expected):
                    guard.check(guard.load_documents(destination))

    def test_parsed_rest_api_ignore_changes_is_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        with tempfile.TemporaryDirectory() as tmp:
            destination = Path(tmp)
            for path in source.glob("*.tf"):
                shutil.copyfile(path, destination / path.name)
            api = destination / "api.tf"
            marker = 'resource "aws_api_gateway_rest_api" "probe" {'
            before, after = api.read_text(encoding="utf-8").split(marker, 1)
            old = '    create_before_destroy = true'
            self.assertIn(old, after)
            changed = after.replace(old, old + '\n    ignore_changes = all', 1)
            api.write_text(before + marker + changed, encoding="utf-8")
            with self.assertRaisesRegex(guard.GuardError, "REST API lifecycle"):
                guard.check(guard.load_documents(destination))

    def test_parsed_public_access_default_true_is_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        with tempfile.TemporaryDirectory() as tmp:
            destination = Path(tmp)
            for path in source.glob("*.tf"):
                shutil.copyfile(path, destination / path.name)
            variables = destination / "variables.tf"
            marker = 'variable "enable_public_post" {'
            before, after = variables.read_text(encoding="utf-8").split(marker, 1)
            changed, count = re.subn(r"default\s*=\s*false", "default = true", after, count=1)
            self.assertEqual(count, 1)
            variables.write_text(before + marker + changed, encoding="utf-8")
            with self.assertRaisesRegex(guard.GuardError, "public access must default to false"):
                guard.check(guard.load_documents(destination))

    def test_additional_http_api_requires_review(self):
        self.documents.append({"resource": [{"aws_apigatewayv2_api": {"extra": {}}}]})
        with self.assertRaisesRegex(guard.GuardError, "additional resource type"):
            guard.check(self.documents)

    def test_dynamic_and_lifecycle_overrides_fail(self):
        stage = find_resource(self.documents, "aws_api_gateway_stage", "probe")
        stage["count"] = [1]
        with self.assertRaisesRegex(guard.GuardError, "dynamic"):
            guard.check(self.documents)
        del stage["count"]
        stage["lifecycle"] = [{"ignore_changes": ["all"]}]
        with self.assertRaisesRegex(guard.GuardError, "lifecycle"):
            guard.check(self.documents)

    def test_deployment_reference_or_trigger_change_fails(self):
        deployment = find_resource(self.documents, "aws_api_gateway_deployment", "probe")
        deployment["rest_api_id"] = ["${aws_api_gateway_rest_api.other.id}"]
        with self.assertRaisesRegex(guard.GuardError, "reviewed REST API"):
            guard.check(self.documents)
        deployment["rest_api_id"] = ["${aws_api_gateway_rest_api.probe.id}"]
        del deployment["triggers"]
        with self.assertRaisesRegex(guard.GuardError, "deployment trigger"):
            guard.check(self.documents)

    def test_indirect_provisioning_and_provisioners_fail(self):
        self.documents.append({"resource": [{"aws_cloudformation_stack": {"extra": {}}}]})
        with self.assertRaisesRegex(guard.GuardError, "additional resource type"):
            guard.check(self.documents)
        self.documents.pop()
        role = find_resource(self.documents, "aws_iam_role", "probe")
        role["provisioner"] = [{"local-exec": {"command": ["ignored"]}}]
        with self.assertRaisesRegex(guard.GuardError, "provisioners"):
            guard.check(self.documents)

    def test_parsed_extra_cloudformation_resource_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            destination = Path(tmp)
            source = ROOT / "terraform" / "operations" / "hcp-task-probe"
            for path in source.glob("*.tf"):
                shutil.copyfile(path, destination / path.name)
            (destination / "extra.tf").write_text(
                'resource "aws_cloudformation_stack" "extra" { template_body = "{}" }\n',
                encoding="utf-8",
            )
            with self.assertRaisesRegex(guard.GuardError, "additional resource type"):
                guard.check(guard.load_documents(destination))

    def test_parsed_cache_and_http_backend_mutations_are_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        for pattern, replacement, expected in (
            (r"cache_cluster_enabled\s*=\s*false", "cache_cluster_enabled = true", "stage cache"),
            (r"uri\s*=\s*aws_lambda_function\.probe\.invoke_arn", 'uri = "https://example.invalid"', "Lambda proxy"),
        ):
            with self.subTest(expected=expected), tempfile.TemporaryDirectory() as tmp:
                destination = Path(tmp)
                for path in source.glob("*.tf"):
                    shutil.copyfile(path, destination / path.name)
                api = destination / "api.tf"
                changed, count = re.subn(pattern, replacement, api.read_text(encoding="utf-8"))
                self.assertEqual(count, 1)
                api.write_text(changed, encoding="utf-8")
                with self.assertRaisesRegex(guard.GuardError, expected):
                    guard.check(guard.load_documents(destination))

    def test_parsed_for_each_and_method_override_are_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        with tempfile.TemporaryDirectory() as tmp:
            destination = Path(tmp)
            for path in source.glob("*.tf"):
                shutil.copyfile(path, destination / path.name)
            (destination / "extra.tf").write_text(
                'resource "aws_api_gateway_method_settings" "extra" {\n'
                '  for_each = { example = "example" }\n'
                '  method_path = "webhook/POST"\n'
                '  settings { caching_enabled = true }\n'
                '}\n', encoding="utf-8",
            )
            with self.assertRaisesRegex(guard.GuardError, "topology"):
                guard.check(guard.load_documents(destination))

    def test_parsed_method_cache_and_override_are_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        for pattern, replacement in (
            (r"(?<!_)caching_enabled\s*=\s*false", "caching_enabled = true"),
            (r'method_path\s*=\s*"\*/\*"', 'method_path = "webhook/POST"'),
        ):
            with self.subTest(pattern=pattern), tempfile.TemporaryDirectory() as tmp:
                destination = Path(tmp)
                for path in source.glob("*.tf"):
                    shutil.copyfile(path, destination / path.name)
                api = destination / "api.tf"
                changed, count = re.subn(pattern, replacement, api.read_text(encoding="utf-8"))
                self.assertEqual(count, 1)
                api.write_text(changed, encoding="utf-8")
                with self.assertRaisesRegex(guard.GuardError, "method cache"):
                    guard.check(guard.load_documents(destination))

    def test_parsed_deployment_linkage_and_lifecycle_are_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        marker = 'resource "aws_api_gateway_deployment" "probe" {'
        for old, new, expected in (
            ('rest_api_id = aws_api_gateway_rest_api.probe.id', 'rest_api_id = aws_api_gateway_rest_api.other.id', 'reviewed REST API'),
            ('rest_api_id = aws_api_gateway_rest_api.probe.id', 'rest_api_id = aws_api_gateway_rest_api.probe.id\n  stage_name = "extra"', 'additional deployment attributes'),
            ('    create_before_destroy = true', '    create_before_destroy = true\n    ignore_changes = [triggers]', 'deployment lifecycle'),
            ('    create_before_destroy = true', '    create_before_destroy = true\n    ignore_changes = all', 'deployment lifecycle'),
        ):
            with self.subTest(expected=expected, new=new), tempfile.TemporaryDirectory() as tmp:
                destination = Path(tmp)
                for path in source.glob("*.tf"):
                    shutil.copyfile(path, destination / path.name)
                api = destination / "api.tf"
                before, after = api.read_text(encoding="utf-8").split(marker, 1)
                self.assertIn(old, after)
                api.write_text(before + marker + after.replace(old, new, 1), encoding="utf-8")
                with self.assertRaisesRegex(guard.GuardError, expected):
                    guard.check(guard.load_documents(destination))

    def test_parsed_stage_for_each_and_additional_route_are_rejected(self):
        source = ROOT / "terraform" / "operations" / "hcp-task-probe"
        for extra, expected in (
            ('resource "aws_api_gateway_resource" "extra" { path_part = "extra" }\n', 'topology'),
            ('resource "aws_apigatewayv2_api" "extra" { name = "extra" }\n', 'additional resource type'),
        ):
            with self.subTest(expected=expected), tempfile.TemporaryDirectory() as tmp:
                destination = Path(tmp)
                for path in source.glob("*.tf"):
                    shutil.copyfile(path, destination / path.name)
                (destination / "extra.tf").write_text(extra, encoding="utf-8")
                with self.assertRaisesRegex(guard.GuardError, expected):
                    guard.check(guard.load_documents(destination))
        with tempfile.TemporaryDirectory() as tmp:
            destination = Path(tmp)
            for path in source.glob("*.tf"):
                shutil.copyfile(path, destination / path.name)
            api = destination / "api.tf"
            marker = 'resource "aws_api_gateway_stage" "probe" {'
            text = api.read_text(encoding="utf-8")
            self.assertEqual(text.count(marker), 1)
            api.write_text(text.replace(marker, marker + '\n  for_each = { example = "example" }'), encoding="utf-8")
            with self.assertRaisesRegex(guard.GuardError, "dynamic"):
                guard.check(guard.load_documents(destination))

    def test_override_file_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            (directory / "main.tf").write_text('terraform {}\n', encoding="utf-8")
            (directory / "extra_override.tf").write_text('terraform {}\n', encoding="utf-8")
            with self.assertRaisesRegex(guard.GuardError, "override files"):
                guard.load_documents(directory)

    def test_module_or_wrong_route_link_fails(self):
        self.documents.append({"module": [{"extra": {"source": ["./extra"]}}]})
        with self.assertRaisesRegex(guard.GuardError, "modules"):
            guard.check(self.documents)
        self.documents.pop()
        integration = find_resource(self.documents, "aws_api_gateway_integration", "webhook")
        integration["resource_id"] = ["${aws_api_gateway_resource.other.id}"]
        with self.assertRaisesRegex(guard.GuardError, "reviewed route"):
            guard.check(self.documents)


if __name__ == "__main__":
    unittest.main()
