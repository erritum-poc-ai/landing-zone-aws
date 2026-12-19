#!/usr/bin/env python3
"""Synchronize workload policy constants from the reviewed Region boundary."""
import argparse
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent
CODE = re.compile(r"^[a-z][a-z0-9]*(-[a-z0-9]+)+-[0-9]+$")


def synchronize(root, check=False):
    boundary = json.loads((root / "region-boundary.json").read_text(encoding="utf-8"))
    if set(boundary) != {"selected_region"}:
        raise ValueError("Unexpected Region boundary fields")
    selected = boundary["selected_region"]
    if not isinstance(selected, str) or not CODE.fullmatch(selected):
        raise ValueError("Invalid Region boundary")
    declarations = {
        root / "opa" / "allowed_regions.rego": f'allowed_regions := {{"{selected}"}}',
        root / "sentinel" / "allowed-regions.sentinel": f'allowed_regions = ["{selected}"]',
    }
    mismatch = []
    for path, value in declarations.items():
        original = path.read_text(encoding="utf-8")
        updated, count = re.subn(r'^allowed_regions (?:=|:=) [^\n]+$', value, original, flags=re.MULTILINE)
        if count != 1:
            raise ValueError(f"Expected one allowlist declaration in {path.name}")
        if original != updated:
            mismatch.append(path.name)
            if not check:
                path.write_text(updated, encoding="utf-8", newline="\n")
    return mismatch


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        mismatch = synchronize(ROOT, args.check)
    except (OSError, ValueError, TypeError, KeyError) as exc:
        print(f"Invalid Region boundary: {exc}", file=sys.stderr)
        return 1
    if mismatch and args.check:
        print("Policy Region constants are out of sync: " + ", ".join(mismatch), file=sys.stderr)
        return 1
    print("Region policy constants match the reviewed boundary.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
