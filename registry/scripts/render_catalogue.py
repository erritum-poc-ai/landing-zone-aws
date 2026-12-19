#!/usr/bin/env python3
"""Validate registry/repos.yaml and render registry/catalogue.md.

Usage:
  python3 registry/scripts/render_catalogue.py           # regenerate catalogue.md
  python3 registry/scripts/render_catalogue.py --check   # fail if catalogue.md is stale
"""

from __future__ import annotations

import argparse
import json
import pathlib
import sys
from typing import Any

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
REGISTRY_PATH = REPO_ROOT / "registry" / "repos.yaml"
CATALOGUE_PATH = REPO_ROOT / "registry" / "catalogue.md"

ALLOWED_ENVS = {"dev", "staging", "prod", "sandbox"}
ALLOWED_CLOUDS = {"aws", "azure", "gcp"}
ALLOWED_STATUSES = {"active", "EXAMPLE", "archived"}
ONBOARDING_STAGES = {"planned", "registered", "provisioned", "validated", "live", "retired"}
ALLOWED_CLASSIFICATIONS = {"public", "internal", "confidential", "restricted"}


def _unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
        return value[1:-1]
    return value


def _fallback_parse_yaml(text: str) -> dict[str, Any]:
    """Minimal deterministic parser for registry/repos.yaml when PyYAML is absent."""
    data: dict[str, Any] = {"repos": []}
    current_repo: dict[str, Any] | None = None
    current_env: dict[str, Any] | None = None
    in_repos = False
    in_envs = False

    for raw_line in text.splitlines():
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue

        indent = len(raw_line) - len(raw_line.lstrip(" "))

        if indent == 0:
            in_envs = False
            current_repo = None
            current_env = None
            key, _, val = stripped.partition(":")
            if key == "repos":
                in_repos = True
            else:
                in_repos = False
                data[key.strip()] = _unquote(val)
            continue

        if in_repos and indent == 2 and stripped.startswith("- "):
            in_envs = False
            current_env = None
            current_repo = {"environments": []}
            data["repos"].append(current_repo)
            key, _, val = stripped[2:].partition(":")
            current_repo[key.strip()] = _unquote(val)
            continue

        if in_repos and current_repo is not None and indent == 4:
            key, _, val = stripped.partition(":")
            if key.strip() == "environments":
                in_envs = True
            else:
                in_envs = False
                current_repo[key.strip()] = _unquote(val)
            continue

        if in_envs and current_repo is not None and indent == 6 and stripped.startswith("- "):
            current_env = {}
            current_repo["environments"].append(current_env)
            key, _, val = stripped[2:].partition(":")
            current_env[key.strip()] = _unquote(val)
            continue

        if in_envs and current_env is not None and indent == 8:
            key, _, val = stripped.partition(":")
            current_env[key.strip()] = _unquote(val)
            continue

    return data


def load_registry(path: pathlib.Path) -> dict[str, Any]:
    text = path.read_text(encoding="utf-8")
    try:
        import yaml  # type: ignore

        loaded = yaml.safe_load(text)
        if not isinstance(loaded, dict):
            raise ValueError("registry/repos.yaml root must be a YAML mapping")
        return loaded
    except ImportError:
        return _fallback_parse_yaml(text)


def validate_registry(data: dict[str, Any], *, public: bool = False, selected_region: str | None = None) -> list[str]:
    errors: list[str] = []
    if data.get("org") != "erritum-poc-ai":
        errors.append(f"Expected org 'erritum-poc-ai', got {data.get('org')!r}")

    repos = data.get("repos")
    if not isinstance(repos, list):
        return ["'repos' must be a list"]

    seen_repos: set[str] = set()
    prod_tenants: dict[str, str] = {}

    for idx, repo in enumerate(repos):
        name = repo.get("repo", f"<index {idx}>")
        if name in seen_repos:
            errors.append(f"Duplicate repo entry: {name}")
        seen_repos.add(name)

        if repo.get("status") not in ALLOWED_STATUSES:
            errors.append(f"{name}: invalid status {repo.get('status')!r}")
        if repo.get("cloud") not in ALLOWED_CLOUDS:
            errors.append(f"{name}: invalid cloud {repo.get('cloud')!r}")
        if repo.get("data_classification") not in ALLOWED_CLASSIFICATIONS:
            errors.append(
                f"{name}: invalid data_classification {repo.get('data_classification')!r}"
            )
        for req in ("owner", "cost_centre", "primary_region"):
            if not repo.get(req):
                errors.append(f"{name}: missing required field '{req}'")
        if selected_region and repo.get("cloud") == "aws" and repo.get("primary_region") != selected_region:
            errors.append(f"{name}: AWS primary_region must match the reviewed selected Region")

        envs = repo.get("environments") or []
        if not envs:
            errors.append(f"{name}: must declare at least one environment")

        seen_envs = set()
        for env in envs:
            env_name = env.get("name")
            if env_name in seen_envs:
                errors.append(f"{name}: duplicate environment {env_name!r}")
            seen_envs.add(env_name)
            stage = env.get("onboarding_stage")
            if (repo.get("status") == "active" or stage is not None) and stage not in ONBOARDING_STAGES:
                errors.append(f"{name}/{env_name}: invalid or missing onboarding_stage")
            if public and env.get("tenant_id") != "REPLACE_ME_ACCOUNT_ID":
                errors.append(f"{name}/{env_name}: use REPLACE_ME_ACCOUNT_ID in the public registry")
            if env_name not in ALLOWED_ENVS:
                errors.append(f"{name}: invalid environment {env_name!r}")
            for req in ("account_name", "tenant_id", "workspace", "ssm_prefix"):
                if not env.get(req):
                    errors.append(f"{name}/{env_name}: missing required field '{req}'")

            # Enforce dedicated AWS account for prod whenever real tenant IDs are set
            tenant_id = str(env.get("tenant_id", ""))
            if env_name == "prod" and not tenant_id.startswith("REPLACE_ME"):
                if tenant_id in prod_tenants:
                    errors.append(
                        f"{name}/prod shares tenant_id {tenant_id} with {prod_tenants[tenant_id]} "
                        "(prod must always have its own dedicated account)"
                    )
                prod_tenants[tenant_id] = f"{name}/prod"

    return errors


def render_markdown(data: dict[str, Any]) -> str:
    repos = data.get("repos", [])
    lines: list[str] = [
        "# Infrastructure Registry Catalogue",
        "",
        "<!-- AUTO-GENERATED from registry/repos.yaml by registry/scripts/render_catalogue.py. Do not edit by hand. -->",
        "",
        f"- **Organisation:** `{data.get('org', 'erritum-poc-ai')}`",
        f"- **Schema Version:** `{data.get('schema_version', '1.0')}`",
        f"- **Registered Repositories:** `{len(repos)}`",
        "",
        "## Repository Summary",
        "",
        "| Repo | Status | Cloud | Owner | Cost Centre | Classification | Region | Environments |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
    ]

    for repo in repos:
        env_list = ", ".join(f"`{e['name']}`" for e in repo.get("environments", []))
        lines.append(
            f"| `{repo['repo']}` | **{repo['status']}** | `{repo['cloud']}` | "
            f"`{repo['owner']}` | `{repo['cost_centre']}` | `{repo['data_classification']}` | "
            f"`{repo['primary_region']}` | {env_list} |"
        )

    lines.extend(
        [
            "",
            "## Environment & Workspace Map",
            "",
            "| Repo | Env | Onboarding stage | Account / Tenant Name | Account / Tenant ID | HCP Workspace | SSM Prefix |",
            "| --- | --- | --- | --- | --- | --- | --- |",
        ]
    )

    for repo in repos:
        for env in repo.get("environments", []):
            lines.append(
                f"| `{repo['repo']}` | `{env['name']}` | {env.get('onboarding_stage', '—')} | `{env['account_name']}` | "
                f"`{env['tenant_id']}` | `{env['workspace']}` | `{env['ssm_prefix']}` |"
            )

    lines.append("")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate repos.yaml and render catalogue.md")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Verify catalogue.md is up-to-date without modifying it",
    )
    args = parser.parse_args()

    data = load_registry(REGISTRY_PATH)
    selected_region = json.loads((REPO_ROOT / "policies" / "region-boundary.json").read_text(encoding="utf-8"))["selected_region"]
    errors = validate_registry(data, public=True, selected_region=selected_region)
    if errors:
        print("ERROR: registry/repos.yaml validation failed:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    rendered = render_markdown(data)

    if args.check:
        if not CATALOGUE_PATH.exists():
            print("ERROR: registry/catalogue.md does not exist. Run render_catalogue.py.", file=sys.stderr)
            return 1
        current = CATALOGUE_PATH.read_text(encoding="utf-8")
        if current != rendered:
            print(
                "ERROR: registry/catalogue.md is out of date with registry/repos.yaml. "
                "Run `python3 registry/scripts/render_catalogue.py`.",
                file=sys.stderr,
            )
            return 1
        print("OK: registry/repos.yaml valid and registry/catalogue.md is up-to-date.")
        return 0

    CATALOGUE_PATH.write_text(rendered, encoding="utf-8", newline="\n")
    print(f"Rendered {CATALOGUE_PATH} ({len(data.get('repos', []))} repos).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
