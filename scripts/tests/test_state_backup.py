import base64
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
# local Terraform recovery test only
import subprocess  # nosec B404
import secrets
import tempfile
import unittest
from unittest.mock import MagicMock, patch
from urllib.error import HTTPError, URLError

from scripts import state_backup as backup


NOW = datetime(2026, 12, 19, 0, 0, tzinfo=timezone.utc)
WORKSPACE = {"data": {"id": "ws-Example", "attributes": {"name": "core", "locked": False}}}
STATE = {"data": {"id": "sv-Example", "attributes": {"status": "finalized", "intermediate": False,
         "serial": 7, "hosted-state-download-url": "https://app.terraform.io/api/state-versions/sv-Example/hosted_state"}}}
CANARY = secrets.token_hex(16)
FAKE_ARN = "arn:aws:secretsmanager:ap-southeast-2:111111111111:secret:backup-test"
RAW = json.dumps({"version": 4, "serial": 7, "lineage": "synthetic", "secret": CANARY}).encode()
DIGEST = base64.b64encode(hashlib.sha256(RAW).digest()).decode()


class BackupTests(unittest.TestCase):
    def setUp(self):
        self.s3 = MagicMock()
        self.s3.put_object.side_effect = [{"ChecksumSHA256": DIGEST, "VersionId": "version-test"}, {}]

    def run_backup(self, responses=None, raw=RAW):
        responses = responses or [WORKSPACE, STATE, STATE]
        with patch.object(backup, "get_json", side_effect=responses), patch.object(backup, "download_state", return_value=raw):
            backup.backup_workspace("core", "ws-Example", "fake-token", "test-bucket", "kms-key", self.s3, NOW)

    def test_backup_writes_state_then_nonsecret_marker(self):
        self.run_backup()
        state, marker = [c.kwargs for c in self.s3.put_object.call_args_list]
        self.assertEqual(state["Body"], RAW)
        self.assertEqual(state["ChecksumSHA256"], DIGEST)
        self.assertEqual(state["ServerSideEncryption"], "aws:kms")
        self.assertEqual(state["Metadata"]["sha256-base64"], DIGEST)
        data = json.loads(marker["Body"])
        self.assertEqual(data["state_version_id"], "sv-Example")
        self.assertEqual(data["sha256_base64"], DIGEST)
        self.assertNotIn(CANARY.encode(), marker["Body"])
        self.assertNotIn(b"fake-token", marker["Body"])
        self.assertTrue(marker["Key"].startswith("markers/"))

    def test_checksum_or_version_failure_never_emits_marker(self):
        for response in ({"ChecksumSHA256": "wrong", "VersionId": "v"}, {"ChecksumSHA256": DIGEST}):
            with self.subTest(response=response):
                self.s3.reset_mock(side_effect=True)
                self.s3.put_object.return_value = response
                with self.assertRaises(backup.BackupError):
                    self.run_backup()
                self.assertEqual(self.s3.put_object.call_count, 1)

    def test_changed_state_never_writes_marker_or_backup(self):
        changed = {"data": {"id": "sv-Other", "attributes": STATE["data"]["attributes"]}}
        with self.assertRaises(backup.BackupError):
            self.run_backup([WORKSPACE, STATE, changed])
        self.s3.put_object.assert_not_called()

    def test_unfinalized_locked_invalid_state_or_identity_fails_closed(self):
        locked = {"data": {"id": "ws-Example", "attributes": {"name": "core", "locked": True}}}
        incomplete = {"data": {"id": "sv-Example", "attributes": {**STATE["data"]["attributes"], "status": "pending"}}}
        mismatch = {"data": {"id": "ws-Example", "attributes": {"name": "different", "locked": False}}}
        for responses, raw in [([locked], RAW), ([mismatch], RAW), ([WORKSPACE, incomplete], RAW),
                               ([WORKSPACE, STATE], b'{"version":4,"serial":999,"lineage":"synthetic"}')]:
            with self.subTest(responses=responses):
                with self.assertRaises(backup.BackupError):
                    self.run_backup(responses, raw)
        self.s3.put_object.assert_not_called()

    def test_never_send_token_or_download_secret_to_an_untrusted_host(self):
        for url, token in [("https://evil.example/api/v2/foo", "token"),
                           ("https://archivist.terraform.io.evil.example/v1/object/x", None),
                           ("https://archivist.terraform.io/v1/object/x", "token"),
                           ("http://archivist.terraform.io/v1/object/x", None)]:
            with self.subTest(url=url), self.assertRaises(backup.BackupError):
                backup.get_bytes(url, token=token, max_bytes=10)

    def test_hcp_redirect_strips_authorization_from_blob_request(self):
        url = STATE["data"]["attributes"]["hosted-state-download-url"]
        blob = "https://archivist.terraform.io/v1/object/example"
        redirect = HTTPError(url, 302, "redirect", {"Location": blob}, None)
        with patch.object(backup, "build_opener") as opener, patch.object(backup, "get_bytes", return_value=RAW) as get:
            opener.return_value.open.side_effect = redirect
            self.assertEqual(backup.download_state(url, "fake-token", "sv-Example"), RAW)
            self.assertEqual(opener.return_value.open.call_args.args[0].get_header("Authorization"), "Bearer fake-token")
            get.assert_called_once_with(blob, max_bytes=backup.MAX_STATE_BYTES)
        with self.assertRaises(backup.BackupError):
            backup.download_state(url.replace("sv-Example", "sv-Other"), "fake-token", "sv-Example")

    def test_missing_intermediate_flag_is_accepted_for_current_state(self):
        current = {"data": {**STATE["data"], "attributes": {k: v for k, v in STATE["data"]["attributes"].items()
                                                              if k != "intermediate"}}}
        self.run_backup([WORKSPACE, current, current])
        self.assertEqual(self.s3.put_object.call_count, 2)

    def test_scheduled_event_requires_valid_recent_scheduler_context(self):
        event = {"schedule_arn": "arn:example", "execution_id": "test", "scheduled_time": NOW.isoformat()}
        self.assertTrue(backup.is_scheduled_event(event, "arn:example", NOW))
        self.assertFalse(backup.is_scheduled_event({}, "arn:example", NOW))
        self.assertFalse(backup.is_scheduled_event(event, "wrong", NOW))
        self.assertFalse(backup.is_scheduled_event({**event, "scheduled_time": "<aws.scheduler.scheduled-time>"}, "arn:example", NOW))

    def test_partial_run_reports_counts_without_secret_exception(self):
        inventory = {f"workspace{i}": f"ws-Example{i}" for i in range(8)}
        env = {"HCP_WORKSPACES": json.dumps(inventory), "AWS_REGION": "ap-southeast-2",
               "HCP_SECRET_ARN": FAKE_ARN, "BACKUP_BUCKET": "bucket", "BACKUP_KMS_KEY_ARN": "key",
               "SCHEDULE_ARN": "arn:example"}
        def one_failure(name, *_args):
            if name == "workspace0":
                raise URLError("https://secret-token-must-not-appear")
        with patch.dict(os.environ, env, clear=True), patch.object(backup.boto3, "Session") as session, \
             patch.object(backup, "backup_workspace", side_effect=one_failure), patch("builtins.print") as printed:
            session.return_value.client.return_value.get_secret_value.return_value = {"SecretString": "fake-token"}
            with self.assertRaises(backup.BackupError):
                backup.handler({}, None)
        records = [json.loads(c.args[0]) for c in printed.call_args_list if c.args and str(c.args[0]).startswith('{')]
        self.assertEqual(len(records), 1)
        self.assertEqual((records[0]["outcome"], records[0]["succeeded"], records[0]["expected"], records[0]["failed"]),
                         ("partial", 7, 8, 1))
        self.assertEqual(records[0]["failure_categories"], "network")
        self.assertNotIn("secret-token", str(printed.call_args_list))
        self.assertNotIn("fake-token", str(printed.call_args_list))
        session.return_value.client.assert_any_call("s3", config=backup.CONFIG)
        self.assertNotIn("cloudwatch", [c.args[0] for c in session.return_value.client.call_args_list])

    def test_handler_publishes_only_for_genuine_complete_scheduled_run(self):
        env = {"HCP_WORKSPACES": json.dumps({"core": "ws-Example"}), "AWS_REGION": "ap-southeast-2",
               "HCP_SECRET_ARN": FAKE_ARN, "BACKUP_BUCKET": "bucket", "BACKUP_KMS_KEY_ARN": "key",
               "SCHEDULE_ARN": "arn:example", "AWS_LAMBDA_FUNCTION_NAME": "backup-test"}
        clients = {name: MagicMock() for name in ("secretsmanager", "s3", "cloudwatch")}
        clients["secretsmanager"].get_secret_value.return_value = {"SecretString": "fake-token"}
        event = {"schedule_arn": "arn:example", "execution_id": "test", "scheduled_time": datetime.now(timezone.utc).isoformat()}
        with patch.dict(os.environ, env, clear=True), patch.object(backup.boto3, "Session") as session, \
             patch.object(backup, "backup_workspace"), patch("builtins.print"):
            session.return_value.client.side_effect = lambda name, **_: clients[name]
            self.assertTrue(backup.handler(event, None)["scheduled"])
            clients["cloudwatch"].put_metric_data.assert_called_once()
            clients["cloudwatch"].reset_mock()
            self.assertFalse(backup.handler({}, None)["scheduled"])
            clients["cloudwatch"].put_metric_data.assert_not_called()

    @unittest.skipUnless(shutil.which("terraform"), "Terraform CLI is unavailable")
    def test_synthetic_state_can_be_restored_to_an_isolated_local_backend(self):
        # No HCP workspace, AWS provider, or real state is used in this recovery test.
        terraform = str(Path(shutil.which("terraform")).resolve(strict=True))
        approved_temp = Path(os.environ.get("LOCALAPPDATA", "")) / "Temp" / "opencode"
        directory = str(approved_temp) if approved_temp.is_dir() else None
        with tempfile.TemporaryDirectory(prefix="state-backup-recovery-", dir=directory) as temp:
            root = Path(temp)
            (root / "main.tf").write_text('terraform { required_version = ">= 1.0.0" }\n', encoding="utf-8")
            fake_state = {"version": 4, "terraform_version": "1.17.3", "serial": 1,
                          "lineage": "synthetic-lineage", "outputs": {}, "resources": []}
            source = root / "synthetic.tfstate"
            source.write_text(json.dumps(fake_state), encoding="utf-8")

            def local_state(*args):
                # Only fixed Terraform arguments and files from this temporary directory.
                return subprocess.run(  # nosec B603
                    [terraform, *args], cwd=root, check=True, capture_output=True, text=True, timeout=60,
                    env={k: v for k, v in os.environ.items() if not k.startswith("TF_")},
                )

            local_state("init", "-backend=false", "-input=false", "-no-color")
            local_state("state", "push", str(source))
            result = local_state("state", "pull")
            recovered = json.loads(result.stdout)
            self.assertEqual(recovered["lineage"], "synthetic-lineage")
            self.assertEqual(recovered["serial"], 1)
            self.assertEqual(recovered["resources"], [])

    def test_handler_sanitizes_exceptions_and_reports_failure(self):
        env = {"HCP_WORKSPACES": json.dumps({"core": "ws-Example"}), "AWS_REGION": "ap-southeast-2",
               "HCP_SECRET_ARN": FAKE_ARN, "BACKUP_BUCKET": "bucket", "BACKUP_KMS_KEY_ARN": "key",
               "SCHEDULE_ARN": "arn:example"}
        with patch.dict(os.environ, env, clear=True), patch.object(backup.boto3, "Session") as session, \
             patch.object(backup, "backup_workspace", side_effect=URLError("https://secret-url")), \
             patch("builtins.print") as printed:
            session.return_value.client.return_value.get_secret_value.return_value = {"SecretString": "fake-token"}
            with self.assertRaises(backup.BackupError):
                backup.handler({}, None)
            self.assertNotIn("secret-url", str(printed.call_args_list))
            self.assertNotIn("fake-token", str(printed.call_args_list))


if __name__ == "__main__":
    unittest.main()
