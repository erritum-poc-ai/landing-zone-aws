#!/usr/bin/env python3
"""Assert exact resource actions in the mocked legacy opt-in migration plan."""

import json
from pathlib import Path
import shutil
# Terraform test runner
import subprocess  # nosec B404


def main():
    executable = shutil.which("terraform")
    if not executable:
        raise SystemExit("Terraform CLI not found")
    terraform = Path(executable).resolve(strict=True)
    # fixed test arguments, no shell
    result = subprocess.run(  # nosec B603
        [str(terraform), "test", "-json", "-verbose"],
        cwd=Path(__file__).resolve().parents[1],
        check=False,
        timeout=300,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    if result.returncode:
        raise SystemExit(result.stderr + result.stdout)

    events = (json.loads(line) for line in result.stdout.splitlines())
    plans = [
        event["test_plan"]
        for event in events
        if event["type"] == "test_plan"
        and event["@testrun"] == "legacy_migration_preserves_resource_address"
    ]
    if len(plans) != 1:
        raise SystemExit("Expected one legacy opt-in migration plan")

    actions = {
        change["address"]: change["change"]["actions"]
        for change in plans[0]["resource_changes"]
    }
    expected = {
        "aws_account_region.melbourne[0]": ["no-op"],
        "aws_organizations_account.this": ["no-op"],
    }
    if actions != expected:
        raise SystemExit(f"Unexpected migration actions: {actions}")
    print("Account-vending tests passed; migration plans no changes to the account or opt-in.")


if __name__ == "__main__":
    main()
