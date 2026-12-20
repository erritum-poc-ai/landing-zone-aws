import base64
import hashlib
import hmac
import json
import os
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hcp_task_probe as probe


KEY = b"synthetic-signing-key-for-tests-only-0000"
TOKEN = "synthetic.token-value"
RUN = "run-abcdefghijklmnop"
RESULT = "taskrs-abcdefghijklmnop"
WORKSPACE = "ws-abcdefghijklmnop"
PATH = "/api/v2/task-results/5ea8d46c-2ceb-42cd-83f2-82e54697bddd/callback"
CONFIG = {"HMAC_SECRET_ARN": "arn:aws:secretsmanager:ap-southeast-2:123456789012:secret:test-abcdef", "EXPECTED_ORGANIZATION": "example", "EXPECTED_WORKSPACE": "test", "EXPECTED_WORKSPACE_ID": WORKSPACE}


def payload():
    return {"payload_version": 1, "stage": "post_apply", "is_speculative": False, "organization_name": "example", "workspace_name": "test", "workspace_id": WORKSPACE, "run_id": RUN, "task_result_id": RESULT, "access_token": TOKEN, "task_result_callback_url": "https://app.terraform.io" + PATH}


def metadata(attributes, workspace_id=WORKSPACE, run_id=RUN):
    return json.dumps({"data": {"id": run_id, "type": "runs", "attributes": attributes,
                                "relationships": {"workspace": {"data": {"type": "workspaces", "id": workspace_id}}}}}).encode()


def event(value, encoded=False):
    raw = json.dumps(value).encode()
    signature = hmac.new(KEY, raw, hashlib.sha512).hexdigest()
    return {"headers": {"X-TFC-Task-Signature": signature}, "body": base64.b64encode(raw).decode() if encoded else raw.decode(), "isBase64Encoded": encoded}


class ProbeTests(unittest.TestCase):
    def setUp(self):
        self.env = patch.dict(os.environ, CONFIG, clear=True)
        self.env.start()
        self.key = patch.object(probe, "_key", return_value=KEY)
        self.key.start()
        self.review_guard = patch.object(probe, "REVIEW_ONLY", False)
        self.review_guard.start()
        self.addCleanup(self.review_guard.stop)
        self.addCleanup(self.key.stop)
        self.addCleanup(self.env.stop)

    def run_event(self, e, get=None):
        if get is None:
            get = (200, metadata({"source": "api", "is-destroy": False}))
        calls = []
        def request(method, path, token, body=None):
            calls.append((method, path, token, body))
            if method == "GET":
                if isinstance(get, Exception):
                    raise get
                return get
            return 200, b""
        with patch.object(probe, "_request", side_effect=request):
            response = probe.handler(e, None)
        return response, calls

    def test_valid_and_base64_callback(self):
        for encoded in (True, False):
            response, calls = self.run_event(event(payload(), encoded))
            self.assertEqual(response["statusCode"], 200)
            self.assertEqual(calls[0][:3], ("GET", "/api/v2/runs/" + RUN, TOKEN))
            self.assertEqual(calls[1][:3], ("PATCH", PATH, TOKEN))
            self.assertEqual(json.loads(calls[1][3])["data"]["attributes"]["status"], "passed")

    def test_invalid_signatures_and_tamper(self):
        e = event(payload())
        e["body"] += " "
        self.assertEqual(self.run_event(e)[1], [])
        e = event(payload())
        e["headers"]["X-TFC-Task-Signature"] = "0" * 128
        self.assertEqual(self.run_event(e)[1], [])
        e["headers"] = {}
        self.assertEqual(self.run_event(e)[1], [])

    def test_validation_and_ssrf(self):
        changes = {"stage": "pre_apply", "is_speculative": True, "organization_name": "other", "workspace_name": "other", "workspace_id": "ws-incorrect", "run_id": "../../evil", "task_result_id": "wrong", "access_token": "bad\r\ntoken", "payload_version": True}
        for field, value in changes.items():
            p = payload()
            p[field] = value
            response, calls = self.run_event(event(p))
            self.assertEqual(response["statusCode"], 400, field)
            self.assertEqual(calls, [])
        for url in ("http://app.terraform.io" + PATH, "https://app.terraform.io:443" + PATH, "https://app.terraform.io.evil.test" + PATH, "https://user@app.terraform.io" + PATH, "https://app.terraform.io" + PATH + "?x=1", "https://app.terraform.io" + PATH + "#x", "https://app.terraform.io/api/v2/runs/x"):
            p = payload()
            p["task_result_callback_url"] = url
            self.assertEqual(self.run_event(event(p))[1], [])

    def test_field_types_and_http_failures(self):
        cases = [
            (200, metadata({"source": "api", "is-destroy": True}), "passed"),
            (200, metadata({"is-destroy": False}), "failed"),
            (200, metadata({"source": 1, "is-destroy": False}), "failed"),
            (200, metadata({"source": "api", "is-destroy": 0}), "failed"),
            (200, metadata({"source": "api", "is-destroy": False}, run_id="run-incorrectid12345"), "failed"),
            (200, metadata({"source": "api", "is-destroy": False}, workspace_id="ws-1234567890abcdef"), "failed"),
            (403, b"", "failed"),
            (302, b"", "failed"),
        ]
        for status, data, outcome in cases:
            _, calls = self.run_event(event(payload()), (status, data))
            self.assertEqual(json.loads(calls[-1][3])["data"]["attributes"]["status"], outcome)

    def test_missing_and_malformed_workspace_relationships_fail_closed(self):
        relationships = [
            None, [], {}, {"workspace": None}, {"workspace": {"data": None}},
            {"workspace": {"data": {"type": "other", "id": WORKSPACE}}},
            {"workspace": {"data": {"type": "workspaces"}}},
        ]
        for relation in relationships:
            document = {"data": {"id": RUN, "type": "runs", "attributes": {"source": "api", "is-destroy": False}}}
            if relation is not None:
                document["data"]["relationships"] = relation
            _, calls = self.run_event(event(payload()), (200, json.dumps(document).encode()))
            self.assertEqual(json.loads(calls[-1][3])["data"]["attributes"]["status"], "failed")
        document["data"]["relationships"] = None
        _, calls = self.run_event(event(payload()), (200, json.dumps(document).encode()))
        self.assertEqual(json.loads(calls[-1][3])["data"]["attributes"]["status"], "failed")

    def test_timeout_failed_callback_and_no_token_leak(self):
        response, calls = self.run_event(event(payload()), TimeoutError(TOKEN))
        self.assertEqual(json.loads(calls[-1][3])["data"]["attributes"]["status"], "failed")
        self.assertNotIn(TOKEN, str(response))
        with patch.object(probe, "_request", side_effect=TimeoutError(TOKEN)):
            response = probe.handler(event(payload()), None)
        self.assertEqual(response["statusCode"], 502)
        self.assertNotIn(TOKEN, str(response))

    def test_callback_non_200_is_not_reported_as_success(self):
        def request(method, path, token, body=None):
            if method == "GET":
                return 200, metadata({"source": "api", "is-destroy": False})
            return 403, b""

        with patch.object(probe, "_request", side_effect=request):
            response = probe.handler(event(payload()), None)
        self.assertEqual(response["statusCode"], 502)
        self.assertNotIn(TOKEN, str(response))

    def test_duplicate_json_and_missing_speculative_flag_are_rejected(self):
        p = payload()
        del p["is_speculative"]
        self.assertEqual(self.run_event(event(p))[1], [])
        raw = json.dumps(payload())[:-1] + ', "stage": "post_apply"}'
        signature = hmac.new(KEY, raw.encode(), hashlib.sha512).hexdigest()
        e = {"headers": {"X-TFC-Task-Signature": signature}, "body": raw}
        self.assertEqual(self.run_event(e)[1], [])

    def test_headers_and_size(self):
        e = event(payload())
        e["headers"]["x-tfc-task-signature"] = e["headers"]["X-TFC-Task-Signature"]
        self.assertEqual(self.run_event(e)[1], [])
        e = event(payload())
        e["multiValueHeaders"] = {"X-TFC-Task-Signature": [e["headers"]["X-TFC-Task-Signature"], "another"]}
        self.assertEqual(self.run_event(e)[1], [])
        e = event(payload())
        e["body"] = "x" * (probe.MAX_BODY * 2 + 1)
        self.assertEqual(self.run_event(e)[1], [])


class ReviewGuardTests(unittest.TestCase):
    def test_default_handler_never_loads_secret_or_contacts_hcp(self):
        with patch.object(probe, "_key", side_effect=AssertionError("unexpected secret read")), \
             patch.object(probe, "_request", side_effect=AssertionError("unexpected network call")):
            self.assertTrue(probe.REVIEW_ONLY)
            self.assertEqual(probe.handler(event(payload()), None), {"statusCode": 503, "body": "Unavailable"})


class SecretLoaderTests(unittest.TestCase):
    def test_secret_length_is_enforced_without_logging(self):
        config = types.ModuleType("botocore.config")
        config.Config = lambda **kwargs: kwargs
        botocore = types.ModuleType("botocore")
        boto3 = types.ModuleType("boto3")
        secret_client = types.SimpleNamespace(get_secret_value=lambda **kwargs: {"SecretString": "x" * 32})
        boto3.client = lambda *args, **kwargs: secret_client
        with patch.dict(sys.modules, {"boto3": boto3, "botocore": botocore, "botocore.config": config}):
            self.assertEqual(probe._key(CONFIG["HMAC_SECRET_ARN"]), b"x" * 32)
            for bad in ("x" * 31, "x" * 4097, None):
                secret_client.get_secret_value = lambda **kwargs: {"SecretString": bad}
                with self.assertRaises(probe.Invalid):
                    probe._key(CONFIG["HMAC_SECRET_ARN"])


if __name__ == "__main__":
    unittest.main()
