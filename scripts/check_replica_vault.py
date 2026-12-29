"""Read-only preflight for an independently administered Melbourne vault."""
import argparse
import re

REGION = "ap-southeast-4"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(s3, kms, kind, account, key, days, mode):
    require(re.fullmatch(r"[0-9]{12}", account), "Invalid AWS account")
    owner = {"Bucket": f"lz-dr-{kind}-{account}-{REGION}", "ExpectedBucketOwner": account}
    require(s3.get_bucket_location(**owner)["LocationConstraint"] == REGION, "Wrong destination region")
    require(s3.get_bucket_versioning(**owner).get("Status") == "Enabled", "Versioning required")
    block = s3.get_public_access_block(**owner)["PublicAccessBlockConfiguration"]
    require(all(block.get(k) for k in ("BlockPublicAcls", "IgnorePublicAcls",
                                      "BlockPublicPolicy", "RestrictPublicBuckets")), "Public access block incomplete")
    require(s3.get_bucket_policy_status(**owner)["PolicyStatus"]["IsPublic"] is False, "Public bucket policy")
    require(s3.get_bucket_logging(**owner).get("LoggingEnabled"), "Access logging required")
    rules = s3.get_bucket_encryption(**owner)["ServerSideEncryptionConfiguration"]["Rules"]
    default = rules[0]["ApplyServerSideEncryptionByDefault"]
    require(default["SSEAlgorithm"] == "aws:kms" and default["KMSMasterKeyID"] == key,
            "Vault encryption does not match the proposed key")
    require(key.startswith(f"arn:aws:kms:{REGION}:{account}:key/"), "Key owner or region mismatch")
    meta = kms.describe_key(KeyId=key)["KeyMetadata"]
    require(meta["KeyManager"] == "CUSTOMER" and meta["KeyState"] == "Enabled"
            and meta["KeySpec"] == "SYMMETRIC_DEFAULT" and meta["KeyUsage"] == "ENCRYPT_DECRYPT",
            "Require an enabled customer-managed symmetric encryption key")
    require(kms.get_key_rotation_status(KeyId=key)["KeyRotationEnabled"], "Key rotation required")
    if kind == "trail":
        lock = s3.get_object_lock_configuration(**owner)["ObjectLockConfiguration"]
        retention = lock["Rule"]["DefaultRetention"]
        require(lock["ObjectLockEnabled"] == "Enabled" and retention["Mode"] == mode
                and retention.get("Days") == days, "Match the source Object Lock policy")
    return owner["Bucket"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=["trail", "config", "backup"])
    parser.add_argument("--account", required=True)
    parser.add_argument("--key", required=True)
    parser.add_argument("--days", type=int, default=365)
    parser.add_argument("--mode", choices=["GOVERNANCE", "COMPLIANCE"], default="GOVERNANCE")
    args = parser.parse_args()
    import boto3
    session = boto3.Session(region_name=REGION)
    print(verify(session.client("s3"), session.client("kms"), **vars(args)))
