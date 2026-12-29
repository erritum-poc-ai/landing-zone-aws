import io
import unittest
import zipfile
from unittest.mock import MagicMock

from scripts import check_replica_vault as vault
from scripts import sign_lambda as release


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        self.account = "222222222222"
        self.session = MagicMock()
        self.s3, self.signer, sts = MagicMock(), MagicMock(), MagicMock()
        self.session.client.side_effect = {"s3": self.s3, "signer": self.signer, "sts": sts}.__getitem__
        sts.get_caller_identity.return_value = {"Account": self.account}
        self.signer.get_signing_profile.return_value = {
            "status": "Active", "platformId": "AWSLambda-SHA384-ECDSA",
            "profileVersionArn": "trusted", "profileVersion": "one"}
        self.s3.get_bucket_versioning.return_value = {"Status": "Enabled"}
        self.s3.get_bucket_location.return_value = {"LocationConstraint": release.REGION}
        self.s3.put_object.return_value = {"VersionId": "source-version"}
        self.signer.describe_signing_job.return_value = {
            "status": "Succeeded", "profileVersion": "one",
            "signedObject": {"s3": {"bucketName": f"lz-releases-{self.account}-{release.REGION}",
                                    "key": "signed/posture/test.zip"}}}
        self.payload = release.package("posture")
        self.s3.get_object.return_value = {"VersionId": "pinned", "Body": io.BytesIO(self.payload)}

    def publish(self):
        return release.publish("posture", self.payload, self.account, "trusted", self.session)

    def test_package_reproducible_and_scoped(self):
        for name, paths in release.FILES.items():
            data = release.package(name)
            self.assertEqual(data, release.package(name))
            self.assertEqual(zipfile.ZipFile(io.BytesIO(data)).namelist(), ["scripts/" + p for p in paths])

    def test_pins_both_versions(self):
        self.assertEqual(self.publish()["release"]["version"], "pinned")
        source = self.signer.start_signing_job.call_args.kwargs["source"]["s3"]
        self.assertEqual(source["version"], "source-version")

    def test_wrong_profile_never_uploads(self):
        self.signer.get_signing_profile.return_value["profileVersionArn"] = "different"
        with self.assertRaises(ValueError):
            self.publish()
        self.s3.put_object.assert_not_called()

    def test_rejected_signature_never_returns_manifest(self):
        self.signer.describe_signing_job.return_value["status"] = "Failed"
        with self.assertRaises(ValueError):
            self.publish()
        self.s3.get_object.assert_not_called()

    def test_no_unversioned_manifest(self):
        self.s3.get_object.return_value["VersionId"] = "null"
        with self.assertRaises(ValueError):
            self.publish()

    def test_wrong_replica_region(self):
        with self.assertRaisesRegex(ValueError, "region"):
            vault.verify(self.s3, MagicMock(), "trail", self.account, "key", 365, "GOVERNANCE")
