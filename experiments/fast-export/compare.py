#!/usr/bin/env python3
"""Compare a normal run with the test run, from their job logs.

    gh run view 51920742328 -R Layr-Labs/evm.fast --log > normal.log
    gh run view RUN -R Layr-Labs/evm.fast --log > fast.log
    python3 compare.py normal.log fast.log

The final check runs from the last built module to the verdict, so both runs are measured the same way.
"""
from datetime import datetime
import json
from pathlib import Path
import re
import sys

STAMP = re.compile(r"(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)\.\d+Z (.*)")


def read(path: str) -> dict:
    lines = [(datetime.fromisoformat(m[1]), m[2])
             for m in map(STAMP.search, Path(path).read_text(errors="replace").splitlines()) if m]
    def last(text: str) -> datetime:
        times = [time for time, line in lines if text in line]
        if not times:
            raise SystemExit(f"{path}: no line contains {text!r}")
        return times[-1]
    reports = [json.loads(line) for _, line in lines if line.startswith('{"claim"') and '"status"' in line]
    timings = [json.loads(line.split("Verifier timing: ", 1)[1]) for _, line in lines if "Verifier timing: {" in line]
    if len(reports) != 1 or len(timings) != 1:
        raise SystemExit(f"{path}: expected exactly one verifier report")
    start, built, verdict = last("[verifier] running comparator"), last("Built Solution ("), last("Your solution is okay!")
    if not start < built < verdict:
        raise SystemExit(f"{path}: stages are out of order")
    hours = lambda a, b: (b - a).total_seconds() / 3600
    return {"same": {key: reports[0][key] for key in ("status", "claim", "contract_sha256", "permitted_axioms")},
            "machine": timings[0]["verifyRunner"], "build": hours(start, built),
            "final check": hours(built, verdict), "verifier total": timings[0]["verifySeconds"] / 3600}


def main() -> int:
    normal, fast = read(sys.argv[1]), read(sys.argv[2])
    for stage in ("build", "final check", "verifier total"):
        saved = normal[stage] - fast[stage]
        print(f"{stage:15} {normal[stage]:6.2f} h -> {fast[stage]:6.2f} h   saved {saved:+.2f} h ({saved / normal[stage]:+.1%})")
    if normal["machine"] != fast["machine"]:
        print(f"different machines: {normal['machine']} / {fast['machine']}")
    if normal["same"] != fast["same"]:
        print(f"RESULTS DIFFER\n{normal['same']}\n{fast['same']}")
        return 1
    print(f"same verdict, claim, statement and axioms: {normal['same']['status']}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    raise SystemExit(main())
