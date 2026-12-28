import contextlib
from datetime import datetime, timedelta, timezone
import io
import json
import unittest
from unittest.mock import MagicMock, patch

from scripts import posture_lambda as hosted
from scripts.daily_posture import Check


SCHEDULE_ARN = "arn:aws:scheduler:ap-southeast-2:123456789012:schedule/test/daily"
NOW = datetime(2026, 12, 18, 12, tzinfo=timezone.utc)


class HostedPostureTests(unittest.TestCase):
    def test_only_a_fresh_scheduler_event_counts(self):
        event = {"schedule_arn": SCHEDULE_ARN, "execution_id": "example", "scheduled_time": NOW.isoformat()}
        self.assertTrue(hosted.scheduled_run(event, SCHEDULE_ARN, NOW))
        self.assertFalse(hosted.scheduled_run({}, SCHEDULE_ARN, NOW))
        self.assertFalse(hosted.scheduled_run(event, "wrong-schedule", NOW))
        self.assertFalse(hosted.scheduled_run(event, SCHEDULE_ARN, NOW + timedelta(hours=2)))

    def run_handler(self, rows, event, use_hcp_token=True, backup_config=None):
        clients = {name: MagicMock() for name in ("secretsmanager", "sns", "cloudwatch")}
        clients["secretsmanager"].get_secret_value.return_value = {"SecretString": "not-a-real-token"}
        env = {"POSTURE_CONFIG": json.dumps({"reader_roles": {}, **(backup_config or {})}), "AWS_REGION": "ap-southeast-2",
               "POSTURE_SCHEDULE_ARN": SCHEDULE_ARN,
               "POSTURE_TOPIC_ARN": "test-topic-arn", "AWS_LAMBDA_FUNCTION_NAME": "test-posture"}
        if use_hcp_token:
            env["HCP_TOKEN_SECRET_ARN"] = f"arn:aws:secretsmanager:{env['AWS_REGION']}:111111111111:secret:posture-test"
        with patch.dict(hosted.os.environ, env, clear=True), patch.object(hosted.boto3, "Session") as session, \
                patch.object(hosted, "run_checks", return_value=rows) as checks, contextlib.redirect_stdout(io.StringIO()) as stdout:
            session.return_value.client.side_effect = lambda name, **_: clients[name]
            result = hosted.handler(event, None)
            self.assertEqual(checks.call_args.args[1], "not-a-real-token" if use_hcp_token else None)
            self.assertNotIn("not-a-real-token", stdout.getvalue())
            self.stdout = stdout.getvalue()
        return result, clients

    def test_unsubstituted_scheduler_keywords_warn_without_heartbeat(self):
        # The live failure: jsonencode() escaped the keywords, so Scheduler passed them through verbatim.
        event = {"schedule_arn": "<aws.scheduler.schedule-arn>", "execution_id": "<aws.scheduler.execution-id>",
                 "scheduled_time": "<aws.scheduler.scheduled-time>"}
        result, clients = self.run_handler([], event)
        self.assertFalse(result["scheduled"])
        clients["cloudwatch"].put_metric_data.assert_not_called()
        self.assertIn("Scheduler event not recognised", self.stdout)
        _, _ = self.run_handler([], {})
        self.assertNotIn("Scheduler event not recognised", self.stdout)

    def test_scheduler_input_uses_literal_context_keywords(self):
        path = hosted.os.path.join(hosted.os.path.dirname(__file__), "..", "..", "terraform", "operations", "posture", "main.tf")
        with open(path, encoding="utf-8") as source:
            text = source.read()
        line = next(row for row in text.splitlines() if row.strip().startswith("input ="))
        payload = json.loads(json.loads(line.split("=", 1)[1].strip()))
        self.assertEqual(payload, {"execution_id": "<aws.scheduler.execution-id>",
                                   "schedule_arn": "<aws.scheduler.schedule-arn>",
                                   "scheduled_time": "<aws.scheduler.scheduled-time>"})

    def test_no_hcp_token_is_an_intentional_gap_not_a_daily_email(self):
        rows = [Check("HCP core approval", "UNVERIFIED", "HCP token not configured")]
        result, clients = self.run_handler(rows, {}, use_hcp_token=False)
        self.assertEqual(result["needs_attention"], 0)
        clients["secretsmanager"].get_secret_value.assert_not_called()
        clients["sns"].publish.assert_not_called()

    def test_summary_counts_unverified_and_does_not_log_details(self):
        rows = [Check("one", "PASS", "ok"), Check("two", "UNVERIFIED", "sensitive detail"),
                Check("three", "FAIL", "sensitive token-like detail")]
        self.run_handler(rows, {})
        summaries = [json.loads(line) for line in self.stdout.splitlines() if line.startswith('{')]
        self.assertEqual(len(summaries), 1)
        summary = summaries[0]
        self.assertEqual((summary["event"], summary["outcome"], summary["checked"], summary["passed"],
                          summary["failed"], summary["unverified"]),
                         ("posture_check_summary", "fail", 3, 1, 1, 1))
        self.assertNotIn("sensitive", json.dumps(summary))
        self.assertEqual(summary["trigger"], "manual_or_unverified")

    def test_manual_run_reports_finding_without_heartbeat(self):
        result, clients = self.run_handler([Check("AWS trail", "FAIL", "Delivery failed")], {})
        self.assertEqual(result["needs_attention"], 1)
        self.assertFalse(result["scheduled"])
        clients["sns"].publish.assert_called_once()
        self.assertNotIn("not-a-real-token", str(clients["sns"].publish.call_args))
        clients["cloudwatch"].put_metric_data.assert_not_called()

    def test_scheduled_run_heartbeats_without_repeating_known_backup_gap(self):
        event = {"schedule_arn": SCHEDULE_ARN, "execution_id": "example",
                 "scheduled_time": datetime.now(timezone.utc).isoformat()}
        result, clients = self.run_handler([Check("Off-platform Terraform state backup", "UNVERIFIED", "No backup")], event)
        self.assertTrue(result["scheduled"])
        self.assertEqual(result["needs_attention"], 0)
        clients["sns"].publish.assert_not_called()
        clients["cloudwatch"].put_metric_data.assert_called_once()

    def test_configured_backup_access_gap_is_actionable(self):
        row = Check("Off-platform Terraform state backup", "UNVERIFIED", "Access denied")
        result, clients = self.run_handler([row], {}, backup_config={"backup_marker_role": "test-role"})
        self.assertEqual(result["needs_attention"], 1)
        clients["sns"].publish.assert_called_once()

    def test_unknown_cross_account_scope_does_not_use_audit_credentials(self):
        session = MagicMock()
        resolve = hosted.reader_sessions(session, "ap-southeast-2", {})
        self.assertEqual(resolve("audit"), session)
        with self.assertRaises(hosted.Gap):
            resolve("management")
        session.client.assert_not_called()


if __name__ == "__main__":
    unittest.main()
