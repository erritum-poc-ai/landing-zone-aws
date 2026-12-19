import importlib.util
import json
from pathlib import Path
import tempfile
import unittest


SPEC = importlib.util.spec_from_file_location("region_sync", Path(__file__).with_name("sync_region_boundary.py"))
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class RegionBoundaryTests(unittest.TestCase):
    def test_synthetic_future_region_changes_both_policies(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / "opa").mkdir()
            (root / "sentinel").mkdir()
            (root / "opa" / "allowed_regions.rego").write_text('allowed_regions := {"old"}\n')
            (root / "sentinel" / "allowed-regions.sentinel").write_text('allowed_regions = ["old"]\n')
            (root / "region-boundary.json").write_text(json.dumps({"selected_region": "zz-test-987"}))
            self.assertEqual(len(MODULE.synchronize(root, check=True)), 2)
            MODULE.synchronize(root)
            self.assertEqual(MODULE.synchronize(root, check=True), [])
            self.assertIn('"zz-test-987"', (root / "opa" / "allowed_regions.rego").read_text())
            self.assertIn('"zz-test-987"', (root / "sentinel" / "allowed-regions.sentinel").read_text())

    def test_unapproved_selected_region_fails_closed(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / "region-boundary.json").write_text(json.dumps({"selected_region": "zz-test-987", "other_region": "other-test-1"}))
            with self.assertRaises(ValueError):
                MODULE.synchronize(root, check=True)
