"""AWS-hosted entry point for the read-only posture reporter."""

from datetime import datetime, timedelta, timezone
import json
import os
import re
import time
from types import SimpleNamespace

import boto3
from botocore.exceptions import BotoCoreError, ClientError

from scripts.daily_posture import CONFIG, Gap, report, run_checks


def reader_sessions(session, region, role_arns):
    def for_scope(scope):
        if scope == "audit":
            return session
        if scope not in role_arns:
            raise Gap(f"Read-only role not configured for {scope}.")
        credentials = session.client("sts", config=CONFIG).assume_role(
            RoleArn=role_arns[scope], RoleSessionName="daily-posture", DurationSeconds=900,
        )["Credentials"]
        return boto3.Session(
            region_name=region,
            aws_access_key_id=credentials["AccessKeyId"],
            aws_secret_access_key=credentials["SecretAccessKey"],
            aws_session_token=credentials["SessionToken"],
        )
    return for_scope


def scheduled_run(event, expected_arn, now):
    if not isinstance(event, dict) or event.get("schedule_arn") != expected_arn or not event.get("execution_id"):
        return False
    try:
        scheduled = datetime.fromisoformat(event["scheduled_time"].replace("Z", "+00:00"))
        return timedelta(0) <= now - scheduled <= timedelta(hours=1)
    except (KeyError, TypeError, ValueError, AttributeError):
        return False


def log_check_summary(results, actionable, scheduled, started, context):
    """Log aggregate check results, never details, credentials or state."""
    counts = {status: sum(row.status == status for row in results) for status in ("PASS", "FAIL", "UNVERIFIED")}
    unknown = len(results) - sum(counts.values())
    record = {
        "event": "posture_check_summary", "schema_version": 1,
        "outcome": "fail" if counts["FAIL"] else "unverified" if counts["UNVERIFIED"] or unknown else "pass",
        "checked": len(results), "passed": counts["PASS"], "failed": counts["FAIL"],
        "unverified": counts["UNVERIFIED"], "unknown": unknown, "actionable": len(actionable),
        "trigger": "scheduled" if scheduled else "manual_or_unverified",
        "check_duration_ms": max(0, int((time.monotonic() - started) * 1000)),
    }
    request_id = getattr(context, "aws_request_id", None)
    if isinstance(request_id, str) and re.fullmatch(r"[A-Za-z0-9-]{1,64}", request_id):
        record["request_id"] = request_id
    print(json.dumps(record, separators=(",", ":")))


def handler(event, context):
    started = time.monotonic()
    now = datetime.now(timezone.utc)
    args = SimpleNamespace(**json.loads(os.environ["POSTURE_CONFIG"]), region=os.environ["AWS_REGION"])
    session = boto3.Session(region_name=args.region)
    secret_arn = os.environ.get("HCP_TOKEN_SECRET_ARN")
    token = None
    if secret_arn:
        try:
            data = session.client("secretsmanager", config=CONFIG).get_secret_value(SecretId=secret_arn)
            token = data.get("SecretString", "").strip()
        except (ClientError, BotoCoreError):
            pass  # Report HCP as unverified without logging secret payloads or exceptions.

    results = run_checks(args, token, now, reader_sessions(session, args.region, args.reader_roles))
    summary = report(results, now, args.region)
    print(summary)
    # An unconfigured backup remains an intentional gap; once configured, missing access is actionable.
    backup_configured = any(getattr(args, name, None) for name in
                            ("backup_marker_role", "backup_marker_bucket", "backup_workspace_ids"))
    actionable = [r for r in results if r.status == "FAIL" or (r.status == "UNVERIFIED" and
                  (r.name != "Off-platform Terraform state backup" or backup_configured) and
                  (secret_arn or not r.name.startswith("HCP ")))]
    scheduled = scheduled_run(event, os.environ["POSTURE_SCHEDULE_ARN"], now)
    log_check_summary(results, actionable, scheduled, started, context)
    if actionable:
        session.client("sns", config=CONFIG).publish(
            TopicArn=os.environ["POSTURE_TOPIC_ARN"], Subject="Landing zone daily posture needs attention",
            Message=report(actionable, now, args.region),
        )

    if not scheduled and isinstance(event, dict) and "schedule_arn" in event:
        # Scheduler-shaped event that did not qualify: surface it rather than silently skip the heartbeat.
        print("WARNING Scheduler event not recognised; no heartbeat recorded. Check the target input "
              "uses literal <aws.scheduler.*> keywords and the invocation is under an hour old.")
    if scheduled:
        session.client("cloudwatch", config=CONFIG).put_metric_data(
            Namespace="LandingZone/Posture",
            MetricData=[{"MetricName": "ScheduledReport", "Timestamp": now, "Value": 1, "Unit": "Count",
                         "Dimensions": [{"Name": "Checker", "Value": os.environ["AWS_LAMBDA_FUNCTION_NAME"]}]}],
        )
    return {"checked": len(results), "needs_attention": len(actionable), "scheduled": scheduled}
