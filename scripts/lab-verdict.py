#!/usr/bin/env python3
"""Decides a lab run from its `meridian lab run --output json` result.

    scripts/lab-verdict.py RESULT.json [KNOWN_FAILURES.json]

A cell passes when Meridian says it passed. A failed cell is excused only when
every one of its failure lines matches a known failure listed for that lab and
cell (known-failures.json: a regular expression per line, and the Meridian issue
it waits on), and it provisioned and destroyed. An entry with
`"destroyMayFail": true` is for a Meridian destroy bug on a throwaway runner:
it also excuses that cell's failed destroy and its leaked environment. An excused failure is printed as
a warning with its issue, so it stays visible; a known failure that no longer
happens is printed as a notice, so its entry can be removed. A leaked
environment is never excused. Exits 1 unless every cell passed or was excused.
"""
import json
import re
import sys


def main() -> int:
    try:
        result = json.load(open(sys.argv[1]))
    except (OSError, ValueError) as e:
        # The lab did not run (a bad document, a missing tool): never a pass.
        print(f"::error title=lab result::{sys.argv[1]}: no result from meridian lab run ({e})")
        return 1
    if not result.get("cells"):
        print(f"::error title=lab result::{sys.argv[1]}: the lab ran no cell")
        return 1
    known_path = sys.argv[2] if len(sys.argv) > 2 else "known-failures.json"
    try:
        known = json.load(open(known_path)).get("knownFailures", [])
    except FileNotFoundError:
        known = []
    lab = result.get("lab", "")
    mine = [k for k in known if k["lab"] == lab]
    seen = set()
    bad = 0
    excused_leaks = 0
    for cell in result.get("cells", []):
        if cell.get("status") == "passed":
            continue
        name = cell.get("name", "")
        rules = [(i, k) for i, k in enumerate(mine) if name.startswith(k["cell"])]
        phases = {p["name"]: p["status"] for p in cell.get("phases", [])}
        lines = cell.get("failures", [])
        unexcused = []
        for line in lines:
            hit = next((i for i, k in rules if re.search(k["failure"], line)), None)
            if hit is None:
                unexcused.append(line)
            else:
                seen.add(hit)
        destroy_ok = phases.get("destroy") == "passed" or any(
            k.get("destroyMayFail") for i, k in rules if i in seen
        )
        if lines and not unexcused and phases.get("provision") == "passed" and destroy_ok:
            if phases.get("destroy") != "passed":
                excused_leaks += 1
            for i, k in rules:
                if i in seen:
                    print(f"::warning title=known failure ({lab})::{name}: {k['why']} ({k['issue']})")
            continue
        bad += 1
        for line in unexcused or lines or [cell.get("status", "failed")]:
            print(f"::error title={lab}::{name}: {line}")
    for i, k in enumerate(mine):
        if i not in seen:
            print(f"::notice title=known failure gone ({lab})::{k['cell']} no longer fails as {k['issue']} says; remove it from known-failures.json")
    leaks = (result.get("summary") or {}).get("leaks", 0) - excused_leaks
    if leaks > 0:
        print(f"::error title={lab}::{leaks} environment(s) leaked")
        bad += 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
