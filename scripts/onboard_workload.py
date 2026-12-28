#!/usr/bin/env python3
"""Workload onboarding scaffolder for erritum-poc-ai/landing-zone-aws.

Implements the streamlined Option B + Path 3A onboarding workflow documented in:
  - docs/reviews/stock-compare-dev-onboarding-retrospective.md (#53)
  - docs/decisions/0007-github-actions-terraform-traceback-and-self-service.md (#54)

Generates public-safe scaffolding only (never writes AWS account IDs, email
aliases, or tokens to Git).
"""

from __future__ import annotations

import argparse
import json
import re
# isolated catalogue generation
import subprocess  # nosec B404
import sys
from pathlib import Path

VALID_ENVS = ("dev", "staging", "prod", "sandbox")
VALID_CLASSIFICATIONS = ("public", "internal", "confidential", "restricted")
VALID_PROFILES = (
    "ssm-deploy-targets",
    "spa-cloudfront-s3",
    "http-api-lambda-apigw",
    "scheduled-job",
)
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
REGION_RE = re.compile(r"^[a-z][a-z0-9]*(-[a-z0-9]+)+-[0-9]+$")


def validate_inputs(
    *,
    repo: str,
    environment: str,
    cost_centre: str,
    owner: str,
    data_classification: str,
    primary_region: str,
    iam_profiles: list[str],
    shared_dev_account: bool,
) -> None:
    if not SLUG_RE.match(repo):
        raise ValueError(f"Invalid repo slug '{repo}': expected lowercase alphanumeric/hyphen.")
    if environment not in VALID_ENVS:
        raise ValueError(f"Invalid environment '{environment}': expected one of {VALID_ENVS}.")
    if not SLUG_RE.match(cost_centre) or cost_centre.upper().startswith("REPLACE_ME"):
        raise ValueError(f"Invalid cost_centre '{cost_centre}': must be lowercase slug, not REPLACE_ME*.")
    if not owner.strip():
        raise ValueError("owner must be non-empty.")
    if data_classification not in VALID_CLASSIFICATIONS:
        raise ValueError(
            f"Invalid data_classification '{data_classification}': expected one of {VALID_CLASSIFICATIONS}."
        )
    if not REGION_RE.match(primary_region):
        raise ValueError(f"Invalid AWS region '{primary_region}'.")
    unknown_profiles = [p for p in iam_profiles if p not in VALID_PROFILES]
    if unknown_profiles:
        raise ValueError(f"Unknown iam_profiles {unknown_profiles}: allowed {VALID_PROFILES}.")
    if shared_dev_account and (
        environment != "dev" or data_classification in ("confidential", "restricted")
    ):
        raise ValueError(
            "Shared dev account (Option B) is allowed ONLY for environment='dev' with "
            "data_classification in ('public', 'internal'). Prod and sensitive workloads "
            "must use a dedicated AWS account."
        )


def resolve_account_name(
    naming_prefix: str, repo: str, environment: str, shared_dev_account: bool
) -> str:
    if shared_dev_account:
        return f"{naming_prefix}-workloads-dev"
    return f"{naming_prefix}-{repo}-{environment}"


def render_registry_snippet(
    *,
    repo: str,
    environment: str,
    owner: str,
    cost_centre: str,
    data_classification: str,
    primary_region: str,
    naming_prefix: str = "erritum",
    shared_dev_account: bool = False,
) -> str:
    account_name = resolve_account_name(naming_prefix, repo, environment, shared_dev_account)
    workspace = f"{repo}-{environment}"
    ssm_prefix = f"/{naming_prefix}/repos/{repo}/{environment}"
    return (
        f'  - repo: "{repo}"\n'
        f'    status: "active"\n'
        f'    cloud: "aws"\n'
        f'    owner: "{owner}"\n'
        f'    cost_centre: "{cost_centre}"\n'
        f'    data_classification: "{data_classification}"\n'
        f'    primary_region: "{primary_region}"\n'
        f"    environments:\n"
        f'      - name: "{environment}"\n'
        f'        onboarding_stage: "planned"\n'
        f'        account_name: "{account_name}"\n'
        f'        tenant_id: "REPLACE_ME_ACCOUNT_ID"\n'
        f'        workspace: "{workspace}"\n'
        f'        ssm_prefix: "{ssm_prefix}"\n'
    )


def render_hcp_snippets(
    *,
    repo: str,
    environment: str,
    owner: str,
    cost_centre: str,
    data_classification: str,
    iam_profiles: list[str],
    naming_prefix: str = "erritum",
    shared_dev_account: bool = False,
) -> str:
    workspace = f"{repo}-{environment}"
    profiles_hcl = ", ".join(f'"{p}"' for p in iam_profiles)
    boundary_flag = "true" if shared_dev_account else "false"
    return (
        f"# --- 1. terraform/bootstrap -> var.workload_workspaces (HCP Terraform) ---\n"
        f'"{workspace}" = {{\n'
        f'  repo           = "{repo}"\n'
        f'  environment    = "{environment}"\n'
        f'  apply_role_arn = "arn:aws:iam::<VERIFIED_ACCOUNT_ID>:role/{naming_prefix}/hcp-workspaces/{naming_prefix}-{repo}-{environment}-hcp-deploy-apply"\n'
        f'  plan_role_arn  = "arn:aws:iam::<VERIFIED_ACCOUNT_ID>:role/{naming_prefix}/hcp-workspaces/{naming_prefix}-{repo}-{environment}-hcp-deploy-plan"\n'
        f"  auto_apply     = false\n"
        f"  vcs_enabled    = false\n"
        f"  create_ci_team = true\n"
        f"}}\n\n"
        f"# --- 2. terraform/workload-baseline inputs (HCP Terraform) ---\n"
        f'repo                        = "{repo}"\n'
        f'environment                 = "{environment}"\n'
        f'owner                       = "{owner}"\n'
        f'cost_centre                 = "{cost_centre}"\n'
        f'data_classification         = "{data_classification}"\n'
        f"create_permissions_boundary = {boundary_flag}\n"
        f"iam_profiles                = [{profiles_hcl}]\n"
        f"enable_github_oidc          = true\n"
    )


def render_app_workflow(
    *, repo: str, environment: str, working_directory: str = "infra"
) -> str:
    workspace = f"{repo}-{environment}"
    auto_apply = "true" if environment == "dev" else "false"
    return (
        f"name: Terraform ({environment})\n\n"
        f"on:\n"
        f"  pull_request:\n"
        f"    branches: [main]\n"
        f"    paths:\n"
        f'      - "{working_directory}/**"\n'
        f"  push:\n"
        f"    branches: [main]\n"
        f"    paths:\n"
        f'      - "{working_directory}/**"\n'
        f"  workflow_dispatch:\n\n"
        f"permissions:\n"
        f"  contents: read\n"
        f"  pull-requests: write\n\n"
        f"jobs:\n"
        f"  terraform:\n"
        f"    uses: erritum-poc-ai/landing-zone-aws/.github/workflows/reusable-app-terraform.yml@main\n"
        f"    with:\n"
        f'      workspace: "{workspace}"\n'
        f'      environment: "{environment}"\n'
        f'      working_directory: "{working_directory}"\n'
        f"      auto_apply: {auto_apply}\n"
        f"    secrets:\n"
        f"      TF_API_TOKEN: ${{{{ secrets.TF_API_TOKEN }}}}\n"
    )


def render_landing_zone_marker(*, repo: str, environment: str) -> str:
    payload = {
        "schema_version": "1.0",
        "platform_repo": "erritum-poc-ai/landing-zone-aws",
        "workload": repo,
        "environments": [environment],
    }
    return json.dumps(payload, indent=2) + "\n"


def write_app_scaffold(
    target_dir: Path,
    *,
    repo: str,
    environment: str,
    working_directory: str = "infra",
) -> list[Path]:
    target_dir.mkdir(parents=True, exist_ok=True)
    written: list[Path] = []

    marker_path = target_dir / ".landing-zone.json"
    marker_path.write_text(
        render_landing_zone_marker(repo=repo, environment=environment), encoding="utf-8"
    )
    written.append(marker_path)

    workflow_dir = target_dir / ".github" / "workflows"
    workflow_dir.mkdir(parents=True, exist_ok=True)
    workflow_path = workflow_dir / f"terraform-{environment}.yml"
    workflow_path.write_text(
        render_app_workflow(
            repo=repo, environment=environment, working_directory=working_directory
        ),
        encoding="utf-8",
    )
    written.append(workflow_path)

    return written


def update_registry(
    repo_root: Path,
    *,
    repo: str,
    environment: str,
    owner: str,
    cost_centre: str,
    data_classification: str,
    primary_region: str,
    naming_prefix: str = "erritum",
    shared_dev_account: bool = False,
) -> Path:
    if repo_root.resolve() != Path(__file__).resolve().parents[1]:
        raise ValueError("Only the local repository catalogue can be regenerated")
    registry_path = repo_root / "registry" / "repos.yaml"
    renderer = repo_root / "registry" / "scripts" / "render_catalogue.py"
    for path in (registry_path, renderer):
        if path.resolve(strict=True) != path.absolute() or not path.is_file():
            raise ValueError("Registry and renderer must be regular repository files")
    content = registry_path.read_text(encoding="utf-8")
    if f'repo: "{repo}"' in content:
        raise ValueError(
            f"Repo '{repo}' already exists in {registry_path}; edit its environments block directly."
        )
    snippet = render_registry_snippet(
        repo=repo,
        environment=environment,
        owner=owner,
        cost_centre=cost_centre,
        data_classification=data_classification,
        primary_region=primary_region,
        naming_prefix=naming_prefix,
        shared_dev_account=shared_dev_account,
    )
    updated = content.rstrip("\n") + "\n\n" + snippet
    registry_path.write_text(updated, encoding="utf-8")
    # isolated interpreter, fixed repository script, no shell
    subprocess.run(  # nosec B603
        [sys.executable, "-I", str(renderer)],
        timeout=60,
        check=True,
    )
    return registry_path


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Scaffold a new workload onboarding entry (Option B + ADR 0007 Path 3A)."
    )
    parser.add_argument("--repo", required=True, help="GitHub repository slug (e.g. abs-explorer)")
    parser.add_argument("--environment", required=True, choices=VALID_ENVS)
    parser.add_argument("--cost-centre", required=True, help="FinOps cost-centre code (e.g. cc-abs-explorer)")
    parser.add_argument("--owner", default="@erritum-poc-ai/platform")
    parser.add_argument("--data-classification", default="public", choices=VALID_CLASSIFICATIONS)
    parser.add_argument("--primary-region", default="ap-southeast-2")
    parser.add_argument(
        "--iam-profile",
        action="append",
        dest="iam_profiles",
        default=[],
        choices=VALID_PROFILES,
        help="Repeatable IAM permission profile to attach via workload-account-baseline",
    )
    parser.add_argument(
        "--shared-dev-account",
        action="store_true",
        help="Target shared erritum-workloads-dev account (Option B; dev + public/internal only)",
    )
    parser.add_argument(
        "--update-registry",
        action="store_true",
        help="Append entry to registry/repos.yaml and re-render registry/catalogue.md",
    )
    parser.add_argument(
        "--app-scaffold-dir",
        type=Path,
        default=None,
        help="Optional output directory for app-repo .landing-zone.json and Terraform GitHub workflow",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    profiles = args.iam_profiles or ["ssm-deploy-targets"]
    validate_inputs(
        repo=args.repo,
        environment=args.environment,
        cost_centre=args.cost_centre,
        owner=args.owner,
        data_classification=args.data_classification,
        primary_region=args.primary_region,
        iam_profiles=profiles,
        shared_dev_account=args.shared_dev_account,
    )

    repo_root = Path(__file__).resolve().parent.parent
    if args.update_registry:
        update_registry(
            repo_root,
            repo=args.repo,
            environment=args.environment,
            owner=args.owner,
            cost_centre=args.cost_centre,
            data_classification=args.data_classification,
            primary_region=args.primary_region,
            shared_dev_account=args.shared_dev_account,
        )

    if args.app_scaffold_dir is not None:
        write_app_scaffold(
            args.app_scaffold_dir,
            repo=args.repo,
            environment=args.environment,
        )

    print(
        render_hcp_snippets(
            repo=args.repo,
            environment=args.environment,
            owner=args.owner,
            cost_centre=args.cost_centre,
            data_classification=args.data_classification,
            iam_profiles=profiles,
            shared_dev_account=args.shared_dev_account,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
