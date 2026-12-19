import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import MagicMock, patch
from urllib.error import HTTPError

from botocore.exceptions import ClientError

from scripts import daily_posture as posture


NOW = datetime(2026, 12, 18, 12, tzinfo=timezone.utc)


class PostureTests(unittest.TestCase):
    def test_api_denial_is_a_coverage_gap(self):
        denied = ClientError({"Error": {"Code": "AccessDenied", "Message": "do not print"}}, "GetTrail")
        operation = MagicMock(side_effect=denied)
        result = posture.check("check", operation)
        self.assertEqual(result.status, "UNVERIFIED")
        self.assertNotIn("do not print", result.detail)

    def test_hcp_without_assessment_is_not_clean(self):
        workspace = {"data": {"id": "ws-example", "attributes": {"auto-apply": False,
                     "auto-apply-run-trigger": False, "assessments-enabled": False}}}
        with patch.object(posture, "get_json", return_value=workspace) as get:
            rows = posture.hcp_checks("org", "core", "dummy", NOW)
        self.assertEqual([row.status for row in rows], ["PASS", "UNVERIFIED"])
        self.assertEqual(get.call_count, 1)

    def test_hcp_uses_linked_assessment_even_when_workspace_opt_in_is_off(self):
        workspace = {"data": {"id": "ws-example", "attributes": {"auto-apply": False,
                     "auto-apply-run-trigger": False, "assessments-enabled": False},
                     "relationships": {"current-assessment-result": {"data": {"id": "assessment"}}}}}
        assessment = {"data": {"attributes": {"created-at": NOW.isoformat(), "succeeded": True, "drifted": False}}}
        with patch.object(posture, "get_json", side_effect=[workspace, assessment]) as get:
            rows = posture.hcp_checks("org", "core", "dummy", NOW)
        self.assertEqual([row.status for row in rows], ["PASS", "PASS"])
        self.assertTrue(get.call_args.args[0].endswith("/workspaces/ws-example/current-assessment-result"))

    def test_hcp_stale_fresh_and_drifted_assessments(self):
        workspace = {"data": {"id": "ws-example", "attributes": {"auto-apply": False,
                     "auto-apply-run-trigger": True, "assessments-enabled": True}}}
        for hours, drifted, expected in [(60, False, "UNVERIFIED"), (2, False, "PASS"), (2, True, "FAIL")]:
            with self.subTest(hours=hours, drifted=drifted):
                assessment = {"data": {"attributes": {"created-at": (NOW - timedelta(hours=hours)).isoformat(),
                              "succeeded": True, "drifted": drifted}}}
                with patch.object(posture, "get_json", side_effect=[workspace, assessment]):
                    rows = posture.hcp_checks("org", "core", "dummy", NOW)
                self.assertEqual([row.status for row in rows], ["FAIL", expected])

    def test_hcp_http_404_is_not_reported_as_no_drift(self):
        denied = HTTPError("https://app.terraform.io/", 404, "not found", None, None)
        with patch.object(posture, "get_json", side_effect=denied):
            rows = posture.hcp_checks("org", "core", "dummy", NOW)
        self.assertEqual([row.status for row in rows], ["UNVERIFIED", "UNVERIFIED"])

    @staticmethod
    def alert_responses(alerts, can_update=False, created=NOW - timedelta(days=1), applied=NOW,
                        mode="remote"):
        """HCP responses keyed by URL, in the shapes the live API returned."""
        def respond(url, token=None):
            if "/notification-configurations" in url:
                return {"data": [{"attributes": {"name": n, "enabled": e}} for n, e in alerts], "links": {}}
            if "/runs?" in url:
                return {"data": [{"attributes": {"created-at": applied.isoformat()}}] if applied else []}
            if url.endswith("/erritum-lz-bootstrap"):
                return {"data": {"id": "ws-bootstrap", "attributes": {}}}
            return {"data": {"id": "ws-example", "attributes": {
                "execution-mode": mode, "created-at": created.isoformat(),
                "permissions": {"can-update": can_update}}}}
        return respond

    def alert_status(self, **kwargs):
        with patch.object(posture, "get_json", side_effect=self.alert_responses(**kwargs)):
            rows = posture.hcp_alert_checks("org", ["core"], "dummy", "erritum-lz-bootstrap")
        self.assertEqual([row.name for row in rows], ["HCP core run alerts"])
        return rows[0].status

    def test_visible_run_alerts(self):
        managed = posture.RUN_ALERT_NAME
        self.assertEqual(self.alert_status(alerts=[(managed, True)]), "PASS")
        self.assertEqual(self.alert_status(alerts=[(managed, False)]), "FAIL")
        self.assertEqual(self.alert_status(alerts=[(managed, True), (managed, True)]), "FAIL")
        self.assertEqual(self.alert_status(alerts=[("unrelated", True)], can_update=True), "FAIL")

    def test_hidden_alert_list_falls_back_to_bootstrap_reconciliation(self):
        # A read-only token gets an empty list, not an error, even when the alert exists.
        self.assertEqual(self.alert_status(alerts=[]), "PASS")
        self.assertEqual(self.alert_status(alerts=[], applied=NOW - timedelta(days=2)), "FAIL")
        self.assertEqual(self.alert_status(alerts=[], applied=None), "UNVERIFIED")

    def test_run_alerts_not_applicable_or_unknown(self):
        self.assertEqual(self.alert_status(alerts=[], mode="local"), "PASS")
        self.assertEqual(self.alert_status(alerts=[], mode=None), "UNVERIFIED")
        rows = posture.hcp_alert_checks("org", ["core"], None, "erritum-lz-bootstrap")
        self.assertEqual([row.status for row in rows], ["UNVERIFIED"])

    def test_scheduled_run_must_be_recent_and_successful(self):
        for hours, status, conclusion, expected in [
            (1, "completed", "success", "PASS"), (31, "completed", "success", "FAIL"),
            (1, "in_progress", None, "UNVERIFIED"), (1, "completed", "failure", "FAIL"),
        ]:
            with self.subTest(hours=hours, status=status, conclusion=conclusion):
                data = {"workflow_runs": [{"id": 42, "created_at": (NOW - timedelta(hours=hours)).isoformat(),
                                          "status": status, "conclusion": conclusion}]}
                with patch.object(posture, "get_json", return_value=data):
                    self.assertEqual(posture.static_ci("owner/repo", NOW)[0], expected)

    def test_cloudtrail_reports_failed_delivery_and_unknown_freshness(self):
        client = MagicMock()
        client.get_trail.return_value = {"Trail": {"IsOrganizationTrail": True, "LogFileValidationEnabled": True}}
        client.get_trail_status.return_value = {"IsLogging": True, "LatestDeliveryError": "S3 denied"}
        self.assertEqual(posture.cloudtrail_status(client, "trail", NOW)[0], "FAIL")
        client.get_trail_status.return_value = {"IsLogging": True, "LatestDeliveryTime": NOW - timedelta(hours=25)}
        self.assertEqual(posture.check("trail", lambda: posture.cloudtrail_status(client, "trail", NOW)).status, "UNVERIFIED")
        client.get_trail_status.return_value["LatestDeliveryTime"] = NOW - timedelta(hours=1)
        self.assertEqual(posture.cloudtrail_status(client, "trail", NOW)[0], "PASS")

    def test_backup_marker_freshness_never_reads_state(self):
        client = MagicMock()
        ids = {"core": "ws-Example"}
        client.head_object.return_value = {"LastModified": NOW - timedelta(hours=2)}
        self.assertEqual(posture.backup_marker_status(client, "bucket", ids, NOW)[0], "PASS")
        client.head_object.assert_called_once_with(Bucket="bucket", Key="markers/ws-Example.json")
        client.get_object.assert_not_called()
        client.head_object.return_value = {"LastModified": NOW - timedelta(hours=31)}
        self.assertEqual(posture.backup_marker_status(client, "bucket", ids, NOW)[0], "FAIL")
        client.head_object.side_effect = ClientError({"Error": {"Code": "404", "Message": "missing"}}, "HeadObject")
        self.assertEqual(posture.backup_marker_status(client, "bucket", ids, NOW)[0], "FAIL")
        client.head_object.side_effect = ClientError({"Error": {"Code": "AccessDenied", "Message": "private"}}, "HeadObject")
        self.assertEqual(posture.check("backup", lambda: posture.backup_marker_status(client, "bucket", ids, NOW)).status, "UNVERIFIED")
        with self.assertRaises(posture.Gap):
            posture.backup_marker_status(client, "bucket", {"one": "ws-Example", "two": "ws-Example"}, NOW)

    def test_aws_checks_refuse_unexpected_accounts(self):
        args = MagicMock(region="ap-southeast-2", management_account="123456789012")
        with patch.object(posture.boto3, "Session") as session:
            client = session.return_value.client
            client.return_value.get_caller_identity.return_value = {"Account": "210987654321"}
            results = posture.aws_checks(args, NOW)
        self.assertTrue(all(row.status == "UNVERIFIED" for row in results))
        self.assertTrue(all(call.args == ("sts",) for call in client.call_args_list))


if __name__ == "__main__":
    unittest.main()
