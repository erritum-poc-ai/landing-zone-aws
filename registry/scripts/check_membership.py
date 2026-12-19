#!/usr/bin/env python3
"""Check a workload marker against a local, authoritative registry. No API calls."""

import argparse
import json
from pathlib import Path
import re
import sys

from render_catalogue import ALLOWED_ENVS, REPO_ROOT, load_registry, validate_registry

PLATFORM = "erritum-poc-ai/landing-zone-aws"


def check(marker, registry, repository):
    if not isinstance(marker, dict) or set(marker) != {"schema_version", "platform", "workload", "environments"}:
        raise ValueError("Unexpected marker fields")
    if marker["schema_version"] != "1.0" or marker["platform"] != PLATFORM:
        raise ValueError("Unknown marker schema or platform")
    slug = marker["workload"]
    if not isinstance(slug, str) or not re.fullmatch(r"[a-z0-9][a-z0-9-]*", slug):
        raise ValueError("Invalid workload key")
    if repository != f"{registry['org']}/{slug}":
        raise ValueError("Marker does not identify this repository")
    envs = marker["environments"]
    if (not isinstance(envs, list) or not envs or any(not isinstance(e, str) or e not in ALLOWED_ENVS for e in envs)
            or len(envs) != len(set(envs))):
        raise ValueError("Invalid or duplicate environment keys")
    matches = [r for r in registry["repos"] if r["repo"] == slug and r["cloud"] == "aws" and r["status"] == "active"]
    if len(matches) != 1:
        raise ValueError("No unique active AWS registry entry")
    if set(envs) != {e["name"] for e in matches[0]["environments"] if e.get("onboarding_stage") != "retired"}:
        raise ValueError("Marker and registry environment keys differ")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--marker", type=Path, required=True)
    parser.add_argument("--registry", type=Path, required=True)
    parser.add_argument("--repository", required=True, help="Verified owner/repo, for example github.repository in CI")
    args = parser.parse_args()
    try:
        registry = load_registry(args.registry)
        boundary = json.loads((REPO_ROOT / "policies" / "region-boundary.json").read_text(encoding="utf-8"))
        if validate_registry(registry, selected_region=boundary["selected_region"]):
            raise ValueError("Registry validation failed")
        marker = json.loads(args.marker.read_text(encoding="utf-8"))
        check(marker, registry, args.repository)
    except (OSError, KeyError, TypeError, ValueError):
        print("Membership check failed; verify the marker, repository identity and authoritative registry.", file=sys.stderr)
        return 1
    print("Membership matches the registry; deployment is not inferred.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
