"""Read-only landing-zone posture report. Run outside public CI."""

import argparse
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import HTTPRedirectHandler, Request, build_opener

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError


@dataclass(frozen=True)
class Check:
    name: str
    status: str
    detail: str


class Gap(Exception):
    """A known reason a check could not establish coverage."""


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None  # Never forward the HCP token to a redirected destination.


def get_json(url, token=None):
    headers = {"Accept": "application/json", "User-Agent": "landing-zone-posture"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    with build_opener(NoRedirect()).open(Request(url, headers=headers), timeout=15) as response:
        return json.load(response)


def check(name, operation):
    try:
        status, detail = operation()
        return Check(name, status, detail)
    except Gap as exc:
        return Check(name, "UNVERIFIED", str(exc))
    except HTTPError as exc:
        return Check(name, "UNVERIFIED", f"HTTP {exc.code}; check access and service availability.")
    except ClientError as exc:
        code = exc.response.get("Error", {}).get("Code", "unknown")
        safe_code = code if re.fullmatch(r"[A-Za-z0-9_.-]+", code) else "unknown"
        return Check(name, "UNVERIFIED", f"AWS API: {safe_code}; check permissions or configuration.")
    except (URLError, OSError, BotoCoreError, KeyError, TypeError, ValueError):
        return Check(name, "UNVERIFIED", "Connection, credentials, or response unavailable.")


def recent(timestamp, now, max_age):
    time = datetime.fromisoformat(timestamp.replace("Z", "+00:00"))
    return timedelta(0) <= now - time <= max_age


def static_ci(repo, now):
    data = get_json(f"https://api.github.com/repos/{repo}/actions/workflows/terraform-ci.yml/runs"
                    "?branch=main&event=schedule&per_page=1")
    runs = data["workflow_runs"]
    if not runs or not recent(runs[0]["created_at"], now, timedelta(hours=30)):
        return "FAIL", "No scheduled Terraform CI run in 30 hours; check the workflow schedule."
    run = runs[0]
    if run["status"] != "completed":
        return "UNVERIFIED", "Latest scheduled CI run is still in progress."
    if run["conclusion"] != "success":
        return "FAIL", f"Scheduled Terraform CI did not pass; inspect Actions run {int(run['id'])}."
    return "PASS", "Scheduled Terraform format, validation, lint and policy workflow passed."


def hcp_checks(org, workspace, token, now):
    base = "https://app.terraform.io/api/v2"
    label = f"HCP {workspace}"
    if not token:
        return [Check(f"{label} {part}", "UNVERIFIED", "HCP read-only token not configured.")
                for part in ("approval", "drift")]
    result = {}

    def approval():
        result.update(get_json(f"{base}/organizations/{quote(org, safe='')}/workspaces/"
                               f"{quote(workspace, safe='')}", token)["data"])
        attrs = result["attributes"]
        settings = [attrs.get("auto-apply"), attrs.get("auto-apply-run-trigger")]
        if any(value is True for value in settings):
            return "FAIL", "An auto-apply setting is on; review the workspace apply settings."
        if not all(value is False for value in settings):
            raise Gap("One or more approval settings were not reported.")
        return "PASS", "Auto-apply is off for standard runs and run triggers."

    def drift():
        if not result:
            raise Gap("Workspace is unavailable; no drift verdict.")
        # Organisation-wide enforcement can produce results with workspace opt-in false.
        relationship = (result.get("relationships") or {}).get("current-assessment-result") or {}
        if not relationship.get("data") and result["attributes"].get("assessments-enabled") is not True:
            raise Gap("No health assessment result is linked; check eligibility and organisation Health settings.")
        wid = quote(result["id"], safe="")
        attrs = get_json(f"{base}/workspaces/{wid}/current-assessment-result", token)["data"]["attributes"]
        if not recent(attrs["created-at"], now, timedelta(days=2)):
            raise Gap("Latest health assessment is stale (over 48 hours old).")
        if attrs.get("succeeded") is not True:
            return "FAIL", "Health assessment failed; inspect the HCP workspace Health tab."
        if attrs.get("drifted") is True:
            return "FAIL", "Drift reported; review the HCP workspace Health tab."
        if attrs.get("drifted") is not False:
            raise Gap("Assessment did not report a drift verdict.")
        return "PASS", "Recent health assessment reported no drift."

    return [check(f"{label} approval", approval), check(f"{label} drift", drift)]


def cloudtrail_status(client, trail, now):
    config = client.get_trail(Name=trail)["Trail"]
    status = client.get_trail_status(Name=trail)
    if not all(config.get(key) is True for key in ("IsOrganizationTrail", "LogFileValidationEnabled")):
        return "FAIL", "Organization trail or log-file validation is not enabled."
    if status.get("IsLogging") is not True or status.get("LatestDeliveryError"):
        return "FAIL", "Trail is not logging or reports an S3 delivery error; check trail status."
    delivered = status.get("LatestDeliveryTime")
    if not delivered or not recent(delivered.isoformat(), now, timedelta(days=1)):
        raise Gap("No successful delivery timestamp in the past 24 hours; check CloudTrail delivery.")
    return "PASS", "Organization trail is logging, validates logs, and reports recent delivery."


def public_access(client, account):
    config = client.get_public_access_block(AccountId=account)["PublicAccessBlockConfiguration"]
    keys = ("BlockPublicAcls", "IgnorePublicAcls", "BlockPublicPolicy", "RestrictPublicBuckets")
    if not all(config.get(key) is True for key in keys):
        return "FAIL", "Not all account-level public-access-block settings are enabled."
    return "PASS", "All four account-level S3 public-access-block settings are enabled."


def guardduty_status(client):
    ids = [item for page in client.get_paginator("list_detectors").paginate()
           for item in page["DetectorIds"]]
    if not ids or not all(client.get_detector(DetectorId=item)["Status"] == "ENABLED" for item in ids):
        return "FAIL", "GuardDuty detector absent or disabled in the audit account and selected Region."
    return "PASS", "Audit-account detector enabled; member accounts and findings were not checked."


def cspm_status(client):
    standards = [s for page in client.get_paginator("get_enabled_standards").paginate()
                 for s in page["StandardsSubscriptions"]]
    fsbp = [s for s in standards if "/aws-foundational-security-best-practices/" in s["StandardsArn"]]
    if not fsbp or not all(s.get("StandardsStatus") == "READY" for s in fsbp):
        return "FAIL", "The AWS Foundational Security Best Practices standard is missing or not ready."
    return "PASS", "Audit-account Foundational Security Best Practices standard is ready; not a findings audit."


CONFIG = Config(connect_timeout=5, read_timeout=10, retries={"mode": "standard", "total_max_attempts": 2})


def aws_checks(args, now, session_for_scope=None):
    verified = {}

    def local_session(scope):
        profile = getattr(args, f"{scope}_profile")
        if not profile:
            raise Gap(f"Configure a read-only {scope} profile.")
        return boto3.Session(profile_name=profile, region_name=args.region)

    def client(scope, service):
        if scope not in verified:
            account = getattr(args, f"{scope}_account")
            if not account:
                raise Gap(f"Configure the expected AWS account ID for {scope}.")
            session = (session_for_scope or local_session)(scope)
            sts = session.client("sts", config=CONFIG)
            if sts.get_caller_identity()["Account"] != account:
                raise Gap(f"The {scope} identity did not resolve to the expected account.")
            verified[scope] = session
        return verified[scope].client(service, config=CONFIG)

    return [
        check("AWS organization CloudTrail", lambda: cloudtrail_status(client("management", "cloudtrail"), args.trail_arn, now)),
        check("AWS S3 public access block (log archive)", lambda: public_access(client("archive", "s3control"), args.archive_account)),
        check("AWS GuardDuty", lambda: guardduty_status(client("audit", "guardduty"))),
        check("AWS Security Hub CSPM", lambda: cspm_status(client("audit", "securityhub"))),
        Check("Off-platform Terraform state backup", "UNVERIFIED", "No independent backup freshness signal configured; state was not accessed."),
    ]


def run_checks(args, token, now, session_for_scope=None):
    results = [check("Terraform CI", lambda: static_ci(args.repo, now)),
               *aws_checks(args, now, session_for_scope=session_for_scope)]
    for workspace in args.workspace or [f"erritum-lz-{layer}" for layer in ("bootstrap", "org", "identity", "security")]:
        results.extend(hcp_checks(args.hcp_org, workspace, token, now))
    return results


def report(results, now, region):
    return "\n".join([
        f"Daily read-only posture report | {now.isoformat()} | AWS Region: {region}",
        *(f"{row.status:10} {row.name}: {row.detail}" for row in results),
    ])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--region", required=True, help="AWS project's confirmed selected Region")
    parser.add_argument("--trail-arn", required=True)
    parser.add_argument("--repo", default="erritum-poc-ai/landing-zone-aws")
    parser.add_argument("--hcp-org", default="erritum-poc-ai")
    parser.add_argument("--workspace", action="append", help="Expected HCP workspace; repeat to override the four core workspaces")
    for scope in ("management", "archive", "audit"):
        parser.add_argument(f"--{scope}-account")
        parser.add_argument(f"--{scope}-profile")
    args = parser.parse_args()
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", args.repo):
        parser.error("--repo must be owner/repo")
    if not args.trail_arn.startswith(f"arn:aws:cloudtrail:{args.region}:"):
        parser.error("--trail-arn must be in the selected Region")
    now = datetime.now(timezone.utc)
    credential_dir = os.environ.get("CREDENTIALS_DIRECTORY")
    token = os.environ.get("HCP_READ_TOKEN")
    if not token and credential_dir:
        try:
            token = (Path(credential_dir) / "hcp-read-token").read_text(encoding="utf-8").strip()
        except OSError:
            pass  # Missing credential is reported per HCP check.
    results = run_checks(args, token, now)
    print(report(results, now, args.region))
    return 1 if any(row.status == "FAIL" for row in results) else 2 if any(row.status != "PASS" for row in results) else 0


if __name__ == "__main__":
    raise SystemExit(main())
