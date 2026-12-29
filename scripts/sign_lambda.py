"""Package reviewed files offline. Only an explicit release command contacts AWS."""
import argparse
import base64
import hashlib
import io
import json
import re
import time
import zipfile
from pathlib import Path

REGION = "ap-southeast-2"
FILES = {"posture": ("daily_posture.py", "posture_lambda.py"), "state_backup": ("state_backup.py",)}


def package(kind):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as archive:
        for name in FILES[kind]:
            info = zipfile.ZipInfo("scripts/" + name)
            info.external_attr = 0o100644 << 16
            archive.writestr(info, Path(__file__).with_name(name).read_bytes())
    return out.getvalue()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def publish(kind, payload, account, trusted, session):
    require(re.fullmatch(r"[0-9]{12}", account), "Invalid account")
    require(session.client("sts").get_caller_identity()["Account"] == account, "Wrong AWS account")
    signer = session.client("signer")
    s3 = session.client("s3")
    bucket = f"lz-releases-{account}-{REGION}"
    owner = dict(Bucket=bucket, ExpectedBucketOwner=account)
    profile = "erritum_" + kind
    current = signer.get_signing_profile(profileName=profile)
    require(current["status"] == "Active" and current["platformId"] == "AWSLambda-SHA384-ECDSA"
            and current["profileVersionArn"] == trusted, "Unapproved signing profile")
    require(s3.get_bucket_versioning(**owner).get("Status") == "Enabled", "Versioning required")
    require(s3.get_bucket_location(**owner)["LocationConstraint"] == REGION, "Wrong bucket region")
    digest = hashlib.sha256(payload).hexdigest()
    key = f"source/{kind}/{digest}.zip"
    version = s3.put_object(**owner, Key=key, Body=payload).get("VersionId")
    require(version and version != "null", "Source version required")
    prefix = f"signed/{kind}/"
    job = signer.start_signing_job(
        source={"s3": {"bucketName": bucket, "key": key, "version": version}},
        destination={"s3": {"bucketName": bucket, "prefix": prefix}},
        profileName=profile,
    )
    for _ in range(60):
        result = signer.describe_signing_job(jobId=job["jobId"])
        if result["status"] != "InProgress":
            break
        time.sleep(5)
    require(result["status"] == "Succeeded" and result["profileVersion"] == current["profileVersion"]
            and not result.get("revocationRecord"), "Signing did not finish under the approved profile")
    obj = result["signedObject"]["s3"]
    require(obj["bucketName"] == bucket and obj["key"].startswith(prefix), "Unexpected signed object")
    signed = s3.get_object(**owner, Key=obj["key"])
    require(signed.get("VersionId") not in (None, "", "null"), "Signed version required")
    data = signed["Body"].read()
    with zipfile.ZipFile(io.BytesIO(data)) as z, zipfile.ZipFile(io.BytesIO(payload)) as original:
        for path in original.namelist():
            require(z.read(path) == original.read(path), "Signed code differs from source")
    return {"release": {"key": obj["key"], "version": signed["VersionId"],
                        "sha256": base64.b64encode(hashlib.sha256(data).digest()).decode()}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=FILES)
    parser.add_argument("--publish", action="store_true")
    parser.add_argument("--account")
    parser.add_argument("--profile-version-arn")
    parser.add_argument("--approved-source-sha256")
    args = parser.parse_args()
    payload = package(args.kind)
    digest = hashlib.sha256(payload).hexdigest()
    if not args.publish:
        print(digest)
        return
    require(args.approved_source_sha256 == digest, "Review the offline package digest first")
    require(args.account and args.profile_version_arn, "Specify the owner and trusted profile")
    import boto3
    print(json.dumps(publish(args.kind, payload, args.account, args.profile_version_arn,
                             boto3.Session(region_name=REGION)), indent=2))


if __name__ == "__main__":
    main()
