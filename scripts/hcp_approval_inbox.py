"""List HCP Terraform runs awaiting manual approval. No writes or state access."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
from urllib.error import URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener


HOST = "https://app.terraform.io"
SLUG = re.compile(r"[A-Za-z0-9_-]+")
RUN = re.compile(r"run-[A-Za-z0-9]+")
WORKSPACE = re.compile(r"ws-[A-Za-z0-9]+")
POLICY_STATUSES = {"policy_override", "tf_policy_override"}


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def get_json(path, token):
    request = Request(HOST + "/api/v2" + path, headers={
        "Accept": "application/vnd.api+json", "Authorization": f"Bearer {token}",
    }, method="GET")
    with build_opener(NoRedirect()).open(request, timeout=15) as response:
        return json.load(response)


def pending_runs(org, workspaces, read):
    approvals, policy, unavailable = [], [], []
    for name in workspaces:
        try:
            workspace = read(f"/organizations/{org}/workspaces/{name}")["data"]
            wid = workspace["id"]
            if not WORKSPACE.fullmatch(wid) or workspace["attributes"]["name"] != name:
                raise ValueError("Unexpected workspace identity")
            page, seen, rows = 1, set(), []
            while page is not None:
                if type(page) is not int or page < 1 or page in seen:
                    raise ValueError("Invalid run pagination")
                seen.add(page)
                query = urlencode({"filter[status_group]": "non_final", "page[size]": 100, "page[number]": page})
                result = read(f"/workspaces/{wid}/runs?{query}")
                rows.extend(result["data"])
                page = result["meta"]["pagination"]["next-page"]
            for run in rows:
                attrs = run["attributes"]
                if attrs["plan-only"] is not False or attrs["status"] in {
                    "planned_and_finished", "pending", "planning", "confirmed", "apply_queued", "applying",
                    "applied", "discarded", "canceled", "force_canceled", "errored",
                }:
                    continue
                if not RUN.fullmatch(run["id"]):
                    raise ValueError("Invalid run identity")
                link = f"{HOST}/app/{org}/workspaces/{name}/runs/{run['id']}"
                item = (name, link, attrs.get("is-destroy") is True)
                if attrs["status"] in POLICY_STATUSES:
                    if item not in policy:
                        policy.append(item)
                elif attrs["actions"]["is-confirmable"] is True and item not in approvals:
                    approvals.append(item)
        except (KeyError, TypeError, ValueError, URLError, OSError):
            # Exceptions and payloads may contain private details. Never print them.
            unavailable.append(name)
            approvals = [item for item in approvals if item[0] != name]
            policy = [item for item in policy if item[0] != name]
    return approvals, policy, unavailable


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--org", required=True)
    parser.add_argument("--workspace", action="append", required=True, help="Expected workspace; repeat for each")
    parser.add_argument("--digest-cache", type=Path, help="Private digest file outside Git; suppress unchanged summaries")
    args = parser.parse_args()
    names = list(dict.fromkeys(args.workspace))
    if not all(SLUG.fullmatch(value) for value in [args.org, *names]):
        parser.error("Invalid organization or workspace name")
    try:
        token = os.environ.get("HCP_APPROVAL_TOKEN", "").strip()
        if not token and os.environ.get("HCP_APPROVAL_TOKEN_FILE"):
            token = Path(os.environ["HCP_APPROVAL_TOKEN_FILE"]).read_text(encoding="utf-8").strip()
    except (OSError, UnicodeError):
        token = None
    if not token:
        print("Approval inbox unavailable: configure the dedicated run-read credential.")
        return 2
    approvals, policy, unavailable = pending_runs(args.org, names, lambda path: get_json(path, token))
    lines = []
    for title, rows in [("Awaiting Confirm & Apply", approvals), ("Policy intervention (not apply approval)", policy)]:
        if rows:
            lines.append(title + ":")
            for name, url, destroy in sorted(rows):
                lines.append(f"- [{name}{' (destroy run)' if destroy else ''}]({url})")
    if unavailable:
        lines.append("Coverage incomplete; could not verify: " + ", ".join(sorted(unavailable)))
    elif not approvals and not policy:
        lines.append("No pending approvals or policy interventions in the configured workspaces.")
    summary = "\n".join(lines)
    if args.digest_cache:
        digest = hashlib.sha256(summary.encode("utf-8")).hexdigest()
        try:
            if args.digest_cache.exists() and args.digest_cache.read_text(encoding="utf-8") == digest:
                return 2 if unavailable else 0
            args.digest_cache.write_text(digest, encoding="utf-8")
        except (OSError, UnicodeError):
            print("Digest cache unavailable; showing current results without deduplication.")
    print(summary)
    return 2 if unavailable else 0


if __name__ == "__main__":
    raise SystemExit(main())
