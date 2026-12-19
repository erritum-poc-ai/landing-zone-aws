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


RUN_ALERT_NAME = "platform-run-alerts"  # Managed by terraform/bootstrap/notifications.tf.


def hcp_alert_checks(org, workspaces, token, bootstrap_workspace):
    """Check each workspace has the bootstrap-managed run alert, using read-only APIs only."""
    base = "https://app.terraform.io/api/v2"
    if not token:
        return [Check(f"HCP {name} run alerts", "UNVERIFIED", "HCP read-only token not configured.")
                for name in workspaces]
    by_name = f"{base}/organizations/{quote(org, safe='')}/workspaces/"
    reconciled = {}

    def last_bootstrap_plan():
        # The bootstrap plan discovers workspaces when it starts, so compare its creation time.
        if "at" not in reconciled:
            wid = quote(get_json(by_name + quote(bootstrap_workspace, safe=""), token)["data"]["id"], safe="")
            runs = get_json(f"{base}/workspaces/{wid}/runs?filter%5Bstatus%5D=applied&page%5Bsize%5D=1", token)["data"]
            if not runs:
                raise Gap("No applied bootstrap run is visible; alert coverage is unknown.")
            reconciled["at"] = datetime.fromisoformat(runs[0]["attributes"]["created-at"].replace("Z", "+00:00"))
        return reconciled["at"]

    def coverage(name):
        workspace = get_json(by_name + quote(name, safe=""), token)["data"]
        attrs = workspace["attributes"]
        mode = attrs.get("execution-mode")
        if mode == "local":
            return "PASS", "Local execution; HCP run alerts are not supported."
        if mode not in ("remote", "agent"):
            raise Gap("Workspace execution mode was not reported.")
        wid = quote(workspace["id"], safe="")
        data = get_json(f"{base}/workspaces/{wid}/notification-configurations?page%5Bsize%5D=100", token)
        if (data.get("links") or {}).get("next"):
            raise Gap("Notification list was paginated unexpectedly.")
        alerts = [item for item in data["data"] if item["attributes"].get("name") == RUN_ALERT_NAME]
        if len(alerts) > 1:
            return "FAIL", "Duplicate managed run alerts; review the workspace notifications."
        if alerts:
            if alerts[0]["attributes"].get("enabled") is not True:
                return "FAIL", "Managed run alert is disabled; reconcile it through the bootstrap workspace."
            return "PASS", "Managed run alert is configured and enabled."
        # Without workspace admin access, HCP returns an empty list rather than an error.
        if (attrs.get("permissions") or {}).get("can-update") is True:
            return "FAIL", "No managed run alert; queue a reviewed bootstrap run."
        created = datetime.fromisoformat(attrs["created-at"].replace("Z", "+00:00"))
        if last_bootstrap_plan() <= created:
            return "FAIL", ("Workspace was created after the last applied bootstrap run; "
                            "queue a reviewed bootstrap run to add its alert.")
        return "PASS", "Alerts are hidden from this read-only token; bootstrap was applied after workspace creation."

    return [check(f"HCP {name} run alerts", lambda name=name: coverage(name)) for name in workspaces]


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


def backup_marker_status(client, bucket, workspace_ids, now):
    """Read non-secret marker metadata only; never read backup state objects."""
    if not bucket or not isinstance(workspace_ids, dict) or not workspace_ids:
        raise Gap("Backup marker inventory is incomplete.")
    if len(set(workspace_ids.values())) != len(workspace_ids):
        raise Gap("Backup marker inventory contains duplicate workspace IDs.")
    missing = []
    for name, workspace_id in sorted(workspace_ids.items()):
        if not re.fullmatch(r"[A-Za-z0-9_-]+", name) or not re.fullmatch(r"ws-[A-Za-z0-9]+", workspace_id):
            raise Gap("Backup marker inventory is invalid.")
        try:
            obj = client.head_object(Bucket=bucket, Key=f"markers/{workspace_id}.json")
        except ClientError as exc:
            if exc.response.get("Error", {}).get("Code") in ("404", "NoSuchKey", "NotFound"):
                missing.append(name)
                continue
            raise
        last_modified = obj.get("LastModified")
        if last_modified is None or not recent(last_modified.isoformat(), now, timedelta(hours=30)):
            missing.append(name)
    if missing:
        return "FAIL", "Backup markers missing or older than 30 hours: " + ", ".join(missing)
    return "PASS", f"Fresh metadata markers for all {len(workspace_ids)} configured workspaces; state was not read."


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

    def backups():
        role = getattr(args, "backup_marker_role", None)
        bucket = getattr(args, "backup_marker_bucket", None)
        workspace_ids = getattr(args, "backup_workspace_ids", None)
        if not all((role, bucket, workspace_ids)):
            raise Gap("Independent backup marker configuration is incomplete.")
        if not role.startswith(f"arn:aws:iam::{args.archive_account}:role/"):
            raise Gap("Backup marker reader is not in the expected log-archive account.")
        credentials = client("audit", "sts").assume_role(
            RoleArn=role, RoleSessionName="posture-backup-markers", DurationSeconds=900,
        )["Credentials"]
        session = boto3.Session(region_name=args.region, aws_access_key_id=credentials["AccessKeyId"],
                                aws_secret_access_key=credentials["SecretAccessKey"], aws_session_token=credentials["SessionToken"])
        if session.client("sts", config=CONFIG).get_caller_identity()["Account"] != args.archive_account:
            raise Gap("The marker reader did not resolve to the expected log-archive account.")
        return backup_marker_status(session.client("s3", config=CONFIG), bucket, workspace_ids, now)

    backup_config = (getattr(args, "backup_marker_role", None), getattr(args, "backup_marker_bucket", None),
                     getattr(args, "backup_workspace_ids", None))
    backup_check = (check("Off-platform Terraform state backup", backups) if any(backup_config) else
                    Check("Off-platform Terraform state backup", "UNVERIFIED", "No independent backup freshness signal configured; state was not accessed."))
    return [
        check("AWS organization CloudTrail", lambda: cloudtrail_status(client("management", "cloudtrail"), args.trail_arn, now)),
        check("AWS S3 public access block (log archive)", lambda: public_access(client("archive", "s3control"), args.archive_account)),
        check("AWS GuardDuty", lambda: guardduty_status(client("audit", "guardduty"))),
        check("AWS Security Hub CSPM", lambda: cspm_status(client("audit", "securityhub"))),
        backup_check,
    ]


def run_checks(args, token, now, session_for_scope=None):
    results = [check("Terraform CI", lambda: static_ci(args.repo, now)),
               *aws_checks(args, now, session_for_scope=session_for_scope)]
    workspaces = args.workspace or [f"erritum-lz-{layer}" for layer in ("bootstrap", "org", "identity", "security")]
    for workspace in workspaces:
        results.extend(hcp_checks(args.hcp_org, workspace, token, now))
    bootstrap = getattr(args, "bootstrap_workspace", None) or "erritum-lz-bootstrap"
    results.extend(hcp_alert_checks(args.hcp_org, workspaces, token, bootstrap))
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
    parser.add_argument("--bootstrap-workspace", default="erritum-lz-bootstrap",
                        help="HCP workspace that manages run alerts")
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
