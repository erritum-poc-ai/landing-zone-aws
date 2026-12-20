import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import onboard_workload as ow  # noqa: E402


class TestOnboardWorkload(unittest.TestCase):
    def test_shared_dev_account_allowed_for_public_dev(self) -> None:
        ow.validate_inputs(
            repo="abs-explorer",
            environment="dev",
            cost_centre="cc-abs-explorer",
            owner="@erritum-poc-ai/platform",
            data_classification="public",
            primary_region="ap-southeast-2",
            iam_profiles=["ssm-deploy-targets", "scheduled-job"],
            shared_dev_account=True,
        )
        self.assertEqual(
            ow.resolve_account_name("erritum", "abs-explorer", "dev", True),
            "erritum-workloads-dev",
        )

    def test_shared_dev_account_rejected_for_prod_or_confidential(self) -> None:
        with self.assertRaises(ValueError):
            ow.validate_inputs(
                repo="abs-explorer",
                environment="prod",
                cost_centre="cc-abs-explorer",
                owner="@erritum-poc-ai/platform",
                data_classification="public",
                primary_region="ap-southeast-2",
                iam_profiles=["ssm-deploy-targets"],
                shared_dev_account=True,
            )
        with self.assertRaises(ValueError):
            ow.validate_inputs(
                repo="payments-api",
                environment="dev",
                cost_centre="cc-payments",
                owner="@erritum-poc-ai/platform",
                data_classification="confidential",
                primary_region="ap-southeast-2",
                iam_profiles=["ssm-deploy-targets"],
                shared_dev_account=True,
            )

    def test_hcp_snippets_enforce_path_3a_and_boundary_for_shared_dev(self) -> None:
        snippet = ow.render_hcp_snippets(
            repo="abs-explorer",
            environment="dev",
            owner="@erritum-poc-ai/platform",
            cost_centre="cc-abs-explorer",
            data_classification="public",
            iam_profiles=["ssm-deploy-targets", "scheduled-job"],
            shared_dev_account=True,
        )
        self.assertIn("vcs_enabled    = false", snippet)
        self.assertIn("create_ci_team = true", snippet)
        self.assertIn("create_permissions_boundary = true", snippet)
        self.assertIn('"ssm-deploy-targets", "scheduled-job"', snippet)

    def test_app_workflow_sets_auto_apply_only_for_dev(self) -> None:
        dev_wf = ow.render_app_workflow(repo="abs-explorer", environment="dev")
        prod_wf = ow.render_app_workflow(repo="abs-explorer", environment="prod")
        self.assertIn("auto_apply: true", dev_wf)
        self.assertIn("auto_apply: false", prod_wf)
        self.assertIn("reusable-app-terraform.yml@main", dev_wf)

    def test_write_app_scaffold_generates_marker_and_workflow(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            written = ow.write_app_scaffold(
                Path(tmp), repo="abs-explorer", environment="dev"
            )
            self.assertEqual(len(written), 2)
            marker = json.loads((Path(tmp) / ".landing-zone.json").read_text(encoding="utf-8"))
            self.assertEqual(marker["workload"], "abs-explorer")
            self.assertEqual(marker["environments"], ["dev"])
            wf = (Path(tmp) / ".github" / "workflows" / "terraform-dev.yml").read_text(
                encoding="utf-8"
            )
            self.assertIn('workspace: "abs-explorer-dev"', wf)


if __name__ == "__main__":
    unittest.main()
