"""Review-only HCP post-apply callback credential probe.

Registration verification handshake behavior is not established. Unsigned requests,
including any handshake, are rejected; registration interoperability is unverified.
The network code has no guaranteed overall response deadline; its socket timeout
alone is insufficient. HCP callback ordering and registration are unverified.
The hardcoded REVIEW_ONLY guard prevents the handler from processing requests.
This is not a production-readiness claim. No plan or configuration is fetched.
"""

import base64
import hashlib
import hmac
import http.client
import json
import os
import re

HOST = "app.terraform.io"
MAX_BODY = 131072
MAX_RESPONSE = 1048576
TIMEOUT = 5
# Separate fail-closed guard: removing it requires a reviewed implementation.
REVIEW_ONLY = True
ID = r"[A-Za-z0-9]{16}"
CALLBACK = re.compile(r"/api/v2/task-results/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/callback\Z")
ARN = re.compile(r"arn:aws(?:-us-gov|-cn)?:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[A-Za-z0-9/_+=.@-]+\Z")
TOKEN = re.compile(r"[A-Za-z0-9._~+/-]{1,4096}={0,2}\Z")


class Invalid(ValueError):
    pass


def _object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise Invalid()
        result[key] = value
    return result


def _json(raw):
    return json.loads(raw, object_pairs_hook=_object)


def _body_and_signature(event):
    if not isinstance(event, dict):
        raise Invalid()
    headers = event.get("headers")
    if not isinstance(headers, dict) or len(headers) > 64:
        raise Invalid()
    matches = []
    for key, value in headers.items():
        if not isinstance(key, str) or not isinstance(value, str) or len(key) > 128 or len(value) > 8192:
            raise Invalid()
        if key.lower() == "x-tfc-task-signature":
            matches.append(value)
    multi = event.get("multiValueHeaders")
    if multi is not None:
        if not isinstance(multi, dict) or len(multi) > 64:
            raise Invalid()
        multi_signatures = 0
        for key, values in multi.items():
            if not isinstance(key, str) or len(key) > 128 or not isinstance(values, list) or not 1 <= len(values) <= 8:
                raise Invalid()
            if any(not isinstance(v, str) or len(v) > 8192 for v in values):
                raise Invalid()
            if key.lower() == "x-tfc-task-signature":
                multi_signatures += 1
                if multi_signatures != 1 or len(values) != 1 or len(matches) != 1 or values[0] != matches[0]:
                    raise Invalid()
    if len(matches) != 1 or not re.fullmatch(r"[0-9a-f]{128}", matches[0]):
        raise Invalid()
    body = event.get("body")
    encoded = event.get("isBase64Encoded", False)
    if not isinstance(body, str) or type(encoded) is not bool or len(body) > MAX_BODY * 2:
        raise Invalid()
    raw = base64.b64decode(body, validate=True) if encoded else body.encode("utf-8")
    if not raw or len(raw) > MAX_BODY:
        raise Invalid()
    return raw, matches[0]


def _config():
    arn = os.environ.get("HMAC_SECRET_ARN", "")
    org = os.environ.get("EXPECTED_ORGANIZATION", "")
    workspace = os.environ.get("EXPECTED_WORKSPACE", "")
    workspace_id = os.environ.get("EXPECTED_WORKSPACE_ID", "")
    if not ARN.fullmatch(arn) or not re.fullmatch(r"[A-Za-z0-9_-]{1,90}", org) or not re.fullmatch(r"[A-Za-z0-9_-]{1,90}", workspace) or not re.fullmatch("ws-" + ID, workspace_id):
        raise Invalid()
    return arn, org, workspace, workspace_id


def _key(arn):
    import boto3
    from botocore.config import Config

    client = boto3.client("secretsmanager", config=Config(connect_timeout=3, read_timeout=3, retries={"total_max_attempts": 1}))
    secret = client.get_secret_value(SecretId=arn).get("SecretString")
    if not isinstance(secret, str) or not 32 <= len(secret.encode("utf-8")) <= 4096:
        raise Invalid()
    return secret.encode("utf-8")


def _payload(raw, org, workspace, workspace_id):
    payload = _json(raw)
    if not isinstance(payload, dict) or type(payload.get("payload_version")) is not int or payload["payload_version"] != 1:
        raise Invalid()
    if payload.get("stage") != "post_apply" or payload.get("is_speculative") is not False or payload.get("organization_name") != org or payload.get("workspace_name") != workspace or payload.get("workspace_id") != workspace_id:
        raise Invalid()
    run_id = payload.get("run_id")
    result_id = payload.get("task_result_id")
    token = payload.get("access_token")
    callback = payload.get("task_result_callback_url")
    if not isinstance(run_id, str) or not re.fullmatch("run-" + ID, run_id):
        raise Invalid()
    if not isinstance(result_id, str) or not re.fullmatch("taskrs-" + ID, result_id):
        raise Invalid()
    if not isinstance(token, str) or not TOKEN.fullmatch(token):
        raise Invalid()
    prefix = "https://" + HOST
    if not isinstance(callback, str) or not callback.startswith(prefix + "/") or not CALLBACK.fullmatch(callback[len(prefix):]):
        raise Invalid()
    return run_id, token, callback[len(prefix):]


def _request(method, path, token, body=None):
    conn = http.client.HTTPSConnection(HOST, timeout=TIMEOUT)
    try:
        headers = {"Authorization": "Bearer " + token, "Accept": "application/vnd.api+json"}
        if body is not None:
            headers["Content-Type"] = "application/vnd.api+json"
        conn.request(method, path, body=body, headers=headers)
        response = conn.getresponse()
        data = response.read(MAX_RESPONSE + 1)
        if len(data) > MAX_RESPONSE:
            raise Invalid()
        return response.status, data
    finally:
        conn.close()


def _probe(run_id, token, workspace_id):
    status, body = _request("GET", "/api/v2/runs/" + run_id, token)
    if status != 200:
        return False
    data = _json(body)
    if not isinstance(data, dict) or not isinstance(data.get("data"), dict):
        return False
    if data["data"].get("type") != "runs" or data["data"].get("id") != run_id:
        return False
    relationships = data["data"].get("relationships")
    if not isinstance(relationships, dict):
        return False
    workspace = relationships.get("workspace")
    workspace = workspace.get("data") if isinstance(workspace, dict) else None
    if not isinstance(workspace, dict) or workspace.get("type") != "workspaces" or workspace.get("id") != workspace_id:
        return False
    attributes = data["data"].get("attributes")
    return (isinstance(attributes, dict) and isinstance(attributes.get("source"), str)
            and bool(attributes["source"]) and type(attributes.get("is-destroy")) is bool)


def _callback(path, token, passed):
    body = json.dumps({"data": {"type": "task-results", "attributes": {"status": "passed" if passed else "failed", "message": "Credential capability probe passed" if passed else "Credential capability probe failed"}}}).encode("utf-8")
    status, _ = _request("PATCH", path, token, body)
    return status == 200


def handler(event, context):
    # Even if the Terraform guard is bypassed, this draft must not process requests.
    if REVIEW_ONLY:
        return {"statusCode": 503, "body": "Unavailable"}
    # Deliberately return fixed responses and never log untrusted data or exceptions.
    try:
        raw, signature = _body_and_signature(event)
        arn, org, workspace, workspace_id = _config()
        expected = hmac.new(_key(arn), raw, hashlib.sha512).hexdigest()
        if not hmac.compare_digest(expected, signature):
            raise Invalid()
        run_id, token, path = _payload(raw, org, workspace, workspace_id)
    except Exception:
        return {"statusCode": 400, "body": "Rejected"}
    try:
        passed = _probe(run_id, token, workspace_id)
    except Exception:
        passed = False
    try:
        if not _callback(path, token, passed):
            return {"statusCode": 502, "body": "Callback failed"}
    except Exception:
        return {"statusCode": 502, "body": "Callback failed"}
    return {"statusCode": 200, "body": "Accepted"}
