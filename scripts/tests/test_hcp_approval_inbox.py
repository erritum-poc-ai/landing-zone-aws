import unittest
from urllib.error import HTTPError

from scripts.hcp_approval_inbox import pending_runs


def run(identifier, status="planned", confirmable=True, plan_only=False, destroy=False):
    return {"id": f"run-{identifier}", "attributes": {
        "status": status, "plan-only": plan_only, "is-destroy": destroy,
        "actions": {"is-confirmable": confirmable},
    }}


class ApprovalInboxTests(unittest.TestCase):
    def test_lists_confirmable_runs_once_and_separates_policy_overrides(self):
        first = run("Ready")
        responses = iter([
            {"data": {"id": "ws-Core", "attributes": {"name": "core"}}},
            {"data": [first, run("Speculative", plan_only=True), run("NoChange", "planned_and_finished"),
                      run("Applying", "applying"), run("Discarded", "discarded"), run("NotReady", confirmable=False)],
             "meta": {"pagination": {"next-page": 2}}},
            {"data": [first, run("Saved", "planned_and_saved", destroy=True), run("Policy", "tf_policy_override")],
             "meta": {"pagination": {"next-page": None}}},
        ])
        approvals, policy, unavailable = pending_runs("org", ["core"], lambda _: next(responses))
        self.assertEqual(approvals, [
            ("core", "https://app.terraform.io/app/org/workspaces/core/runs/run-Ready", False),
            ("core", "https://app.terraform.io/app/org/workspaces/core/runs/run-Saved", True),
        ])
        self.assertEqual(len(policy), 1)
        self.assertTrue(policy[0][1].endswith("/run-Policy"))
        self.assertEqual(unavailable, [])

    def test_unavailable_workspace_not_treated_as_empty(self):
        def read(path):
            if path.endswith("/hidden"):
                raise HTTPError(path, 404, "not visible", {}, None)
            if path.endswith("/known"):
                return {"data": {"id": "ws-Known", "attributes": {"name": "known"}}}
            return {"data": [run("Manual")], "meta": {"pagination": {"next-page": None}}}

        approvals, _, unavailable = pending_runs("org", ["hidden", "known"], read)
        self.assertEqual(unavailable, ["hidden"])
        self.assertEqual(len(approvals), 1)

    def test_repeated_page_fails_closed(self):
        responses = iter([
            {"data": {"id": "ws-Core", "attributes": {"name": "core"}}},
            {"data": [run("Ready")], "meta": {"pagination": {"next-page": 1}}},
        ])
        self.assertEqual(pending_runs("org", ["core"], lambda _: next(responses)), ([], [], ["core"]))
