import copy
import unittest

from check_membership import check
from render_catalogue import validate_registry


class MembershipTests(unittest.TestCase):
    def setUp(self):
        self.marker = {"schema_version": "1.0", "platform": "erritum-poc-ai/landing-zone-aws",
                       "workload": "sample", "environments": ["dev"]}
        self.registry = {"org": "erritum-poc-ai", "repos": [{
            "repo": "sample", "status": "active", "cloud": "aws", "owner": "team",
            "cost_centre": "test", "primary_region": "ap-southeast-2", "data_classification": "internal",
            "environments": [{"name": "dev", "onboarding_stage": "registered", "account_name": "sample-dev",
                              "tenant_id": "REPLACE_ME_ACCOUNT_ID", "workspace": "sample-dev", "ssm_prefix": "/sample/dev"}],
        }]}

    def test_registered_membership_does_not_require_live(self):
        self.assertEqual(validate_registry(self.registry, public=True), [])
        check(self.marker, self.registry, "erritum-poc-ai/sample")

    def test_mismatch_and_unexpected_marker_fields(self):
        for changes, repo in [({"environments": ["prod"]}, "erritum-poc-ai/sample"),
                              ({}, "erritum-poc-ai/other"), ({"status": "live"}, "erritum-poc-ai/sample")]:
            with self.subTest(changes=changes, repo=repo), self.assertRaises(ValueError):
                check({**self.marker, **changes}, self.registry, repo)

    def test_selected_region_can_be_configured_but_mismatch_fails(self):
        self.assertEqual(validate_registry(self.registry, selected_region="ap-southeast-2"), [])
        self.assertTrue(validate_registry(self.registry, selected_region="zz-test-987"))
        self.registry["repos"][0]["primary_region"] = "zz-test-987"
        self.assertEqual(validate_registry(self.registry, selected_region="zz-test-987"), [])

    def test_public_redaction_and_environment_stage(self):
        env = self.registry["repos"][0]["environments"][0]
        env.update(tenant_id="123456789012", onboarding_stage="incorrect")
        self.registry["repos"][0]["environments"].append(copy.copy(env))
        errors = validate_registry(self.registry, public=True)
        self.assertTrue(any("REPLACE_ME_ACCOUNT_ID" in e for e in errors))
        self.assertTrue(any("onboarding_stage" in e for e in errors))
        self.assertTrue(any("duplicate environment" in e for e in errors))
        self.assertFalse(any("123456789012" in e for e in errors))
