"""Export selected HCP Terraform states to S3 without exposing state in logs or on disk.

This module is deliberately separate from the read-only posture reporter: the
exporter can read secret-bearing HCP state and write S3, but cannot apply runs.
"""

import base64
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
import re
import time
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from uuid import uuid4

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError


CONFIG = Config(connect_timeout=5, read_timeout=30, retries={"mode": "standard", "total_max_attempts": 3})
MAX_STATE_BYTES = 16 * 1024 * 1024
MAX_METADATA_BYTES = 1024 * 1024
API = "https://app.terraform.io/api/v2"


class BackupError(Exception):
    """A deliberately non-sensitive reason a workspace was not backed up."""


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def get_bytes(url, *, token=None, max_bytes):
    """Read a bounded HTTPS response; never forward credentials across redirects."""
    u = urlsplit(url)
    host_ok = (u.scheme == "https" and u.port in (None, 443) and not u.username and not u.password
               and not u.fragment and ((token and u.hostname == "app.terraform.io" and u.path.startswith("/api/v2/"))
                                       or (not token and u.hostname == "archivist.terraform.io"
                                           and u.path.startswith("/v1/object/"))))
    if not host_ok:
        raise BackupError("Unexpected HCP download host or path.")
    headers = {"Accept": "application/json", "User-Agent": "landing-zone-state-backup"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    with build_opener(NoRedirect()).open(Request(url, headers=headers), timeout=30) as response:
        length = response.headers.get("Content-Length")
        if length is not None and int(length) > max_bytes:
            raise BackupError("HCP response exceeded the allowed size.")
        payload = response.read(max_bytes + 1)
    if len(payload) > max_bytes:
        raise BackupError("HCP response exceeded the allowed size.")
    return payload


def download_state(url, token, state_id):
    """Resolve an authenticated HCP link without forwarding its token to blob storage."""
    u = urlsplit(url)
    expected_path = f"/api/state-versions/{state_id}/hosted_state"
    if not (u.scheme == "https" and u.hostname == "app.terraform.io" and u.port in (None, 443)
            and not u.username and not u.password and not u.query and not u.fragment and u.path == expected_path):
        raise BackupError("Unexpected HCP state download endpoint.")
    request = Request(url, headers={"Authorization": f"Bearer {token}", "User-Agent": "landing-zone-state-backup"})
    try:
        with build_opener(NoRedirect()).open(request, timeout=30):
            raise BackupError("HCP state endpoint did not return the expected redirect.")
    except HTTPError as exc:
        if exc.code not in (302, 303, 307, 308):
            raise BackupError("HCP state download was unavailable.") from None
        destination = exc.headers.get("Location", "")
    # get_bytes checks the exact blob host, disables redirects and sends no bearer token.
    return get_bytes(destination, max_bytes=MAX_STATE_BYTES)


def get_json(path, token):
    if not path.startswith("/") or path.startswith("//"):
        raise BackupError("Invalid HCP API path.")
    return json.loads(get_bytes(API + path, token=token, max_bytes=MAX_METADATA_BYTES))


def backup_workspace(name, expected_id, token, bucket, key_arn, s3, now):
    """Write one state snapshot then a non-secret completion marker.

    The marker is only written after checksum-verified S3 storage and a second
    HCP version check. No state bytes, download URL, token or exception is logged.
    """
    if not re.fullmatch(r"[A-Za-z0-9_-]+", name) or not re.fullmatch(r"ws-[A-Za-z0-9]+", expected_id):
        raise BackupError("Invalid expected workspace identity.")
    workspace = get_json("/workspaces/" + quote(expected_id, safe=""), token)["data"]
    if workspace.get("id") != expected_id or workspace["attributes"].get("name") != name:
        raise BackupError("Workspace identity does not match the configured inventory.")
    if workspace["attributes"].get("locked") is not False:
        raise BackupError("Workspace is locked or lock status is unavailable; retry after the run.")
    path = "/workspaces/" + quote(expected_id, safe="") + "/current-state-version"
    state = get_json(path, token)["data"]
    attrs = state["attributes"]
    state_id = state.get("id", "")
    if (not re.fullmatch(r"sv-[A-Za-z0-9]+", state_id) or attrs.get("status") != "finalized"
            or attrs.get("intermediate") not in (None, False) or not isinstance(attrs.get("serial"), int)):
        raise BackupError("Current HCP state version is not finalized or lacks metadata.")
    raw = download_state(attrs["hosted-state-download-url"], token, state_id)
    parsed = json.loads(raw)
    if (not isinstance(parsed, dict) or not isinstance(parsed.get("version"), int)
            or parsed.get("serial") != attrs["serial"] or not isinstance(parsed.get("lineage"), str)):
        raise BackupError("Downloaded state failed structural or serial validation.")
    del parsed
    current = get_json(path, token)["data"]
    if current.get("id") != state_id:
        raise BackupError("HCP state changed during export; retry the workspace.")
    digest = base64.b64encode(hashlib.sha256(raw).digest()).decode("ascii")
    stamp = now.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    object_key = f"states/{expected_id}/{stamp}-{uuid4().hex}.tfstate"
    response = s3.put_object(Bucket=bucket, Key=object_key, Body=raw, ContentType="application/json",
                             ServerSideEncryption="aws:kms", SSEKMSKeyId=key_arn, ChecksumSHA256=digest,
                             Metadata={"state-version-id": state_id, "sha256-base64": digest})
    del raw
    if response.get("ChecksumSHA256") != digest or not response.get("VersionId"):
        raise BackupError("S3 did not confirm the expected checksum and version.")
    # This marker contains operational metadata only; no state contents or URL.
    marker = {"schema": 1, "workspace_id": expected_id, "state_version_id": state_id,
              "snapshot_key": object_key, "snapshot_version_id": response["VersionId"],
              "sha256_base64": digest, "backed_up_at": now.astimezone(timezone.utc).isoformat()}
    s3.put_object(Bucket=bucket, Key=f"markers/{expected_id}.json",
                  Body=json.dumps(marker, separators=(",", ":")).encode("utf-8"),
                  ContentType="application/json", ServerSideEncryption="aws:kms", SSEKMSKeyId=key_arn)


def is_scheduled_event(event, schedule_arn, now):
    if not isinstance(event, dict) or event.get("schedule_arn") != schedule_arn or not event.get("execution_id"):
        return False
    try:
        scheduled = datetime.fromisoformat(event["scheduled_time"].replace("Z", "+00:00"))
        return timedelta(0) <= now - scheduled <= timedelta(hours=1)
    except (KeyError, TypeError, ValueError, AttributeError):
        return False


def failure_category(exc):
    """Map failures to fixed labels without logging exception text or private URLs."""
    if isinstance(exc, BackupError):
        if str(exc) == "Workspace is locked or lock status is unavailable; retry after the run.":
            return "workspace_locked_or_unknown"
        return "validation_or_state"
    if isinstance(exc, HTTPError):
        return "hcp_http"
    if isinstance(exc, URLError):
        return "network"
    if isinstance(exc, (ClientError, BotoCoreError)):
        return "aws_api"
    return "internal"


def log_backup_summary(expected, failed, categories, scheduled, started, context):
    succeeded = expected - failed
    record = {
        "event": "state_backup_summary", "schema_version": 1,
        "outcome": "success" if not failed else "partial" if succeeded else "failed",
        "expected": expected, "succeeded": succeeded, "failed": failed,
        "failure_categories": ",".join(sorted(categories)),
        "trigger": "scheduled" if scheduled else "manual_or_unverified",
        "duration_ms": max(0, int((time.monotonic() - started) * 1000)),
    }
    request_id = getattr(context, "aws_request_id", None)
    if isinstance(request_id, str) and re.fullmatch(r"[A-Za-z0-9-]{1,64}", request_id):
        record["request_id"] = request_id
    print(json.dumps(record, separators=(",", ":")))


def handler(event, context):
    """Backup a configured allowlist; any failed workspace fails the invocation."""
    started = time.monotonic()
    workspaces = json.loads(os.environ["HCP_WORKSPACES"])
    if not isinstance(workspaces, dict) or not workspaces or len(set(workspaces.values())) != len(workspaces):
        raise BackupError("Workspace inventory is missing or contains duplicates.")
    session = boto3.Session(region_name=os.environ["AWS_REGION"])
    secret = session.client("secretsmanager", config=CONFIG).get_secret_value(SecretId=os.environ["HCP_SECRET_ARN"])
    token = secret.get("SecretString", "").strip()
    if not token:
        raise BackupError("HCP backup credential is unavailable.")
    s3 = session.client("s3", config=CONFIG)
    failed, categories = [], set()
    now = datetime.now(timezone.utc)
    scheduled = is_scheduled_event(event, os.environ["SCHEDULE_ARN"], now)
    for name, workspace_id in sorted(workspaces.items()):
        try:
            backup_workspace(name, workspace_id, token, os.environ["BACKUP_BUCKET"], os.environ["BACKUP_KMS_KEY_ARN"], s3, now)
        except Exception as exc:
            # Never log arbitrary SDK/HTTP exceptions, which may contain URLs or secrets.
            failed.append(name if re.fullmatch(r"[A-Za-z0-9_-]+", str(name)) else "invalid-workspace")
            categories.add(failure_category(exc))
    if failed:
        log_backup_summary(len(workspaces), len(failed), categories, scheduled, started, context)
        print("Backup failed for configured workspaces:", ", ".join(failed))
        raise BackupError("One or more workspace backups failed; inspect permissions and service health.")
    if scheduled:
        session.client("cloudwatch", config=CONFIG).put_metric_data(
            Namespace="LandingZone/StateBackup",
            MetricData=[{"MetricName": "ScheduledSuccess", "Timestamp": now, "Value": 1, "Unit": "Count",
                         "Dimensions": [{"Name": "Backup", "Value": os.environ["AWS_LAMBDA_FUNCTION_NAME"]}]}],
        )
    elif isinstance(event, dict) and "schedule_arn" in event:
        print("Scheduler event not recognised; no scheduled heartbeat recorded.")
    log_backup_summary(len(workspaces), 0, set(), scheduled, started, context)
    print("Backed up all configured workspaces:", len(workspaces))
    return {"backed_up": len(workspaces), "scheduled": scheduled}
