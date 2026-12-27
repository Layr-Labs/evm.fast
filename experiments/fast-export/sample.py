#!/usr/bin/env python3
"""Watch a verification from outside and split its time into stages.

The comparator prints its stage messages only when it exits, so a log cannot show how long
export, parsing and proof checking take. This reads CPU and memory use from /proc instead and
changes nothing in the verifier.

  record FILE     append one JSON sample per interval until stopped
  summarize FILE  print hours, average cores and peak memory per stage
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import time

WATCHED = ("lean", "lean-limit", "lake", "lean4export", "comparator")
INTERVAL = 15.0


def parse_stat(text: str) -> tuple[str, float, int]:
    """Return a process's name, CPU ticks used and resident pages."""
    head, tail = text.rsplit(")", 1)
    fields = tail.split()
    return head.split("(", 1)[1], int(fields[11]) + int(fields[12]), int(fields[21])


def sample(previous: dict[str, float]) -> tuple[dict, dict[str, float]]:
    ticks, page = os.sysconf("SC_CLK_TCK"), os.sysconf("SC_PAGE_SIZE")
    current, groups = {}, {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            name, used, pages = parse_stat((entry / "stat").read_text())
        except (OSError, ValueError, IndexError):
            continue  # The process ended.
        name = next((known for known in sorted(WATCHED, key=len, reverse=True) if name.startswith(known)), None)
        if name is None:
            continue
        current[entry.name] = used
        group = groups.setdefault(name, {"count": 0, "cpu": 0.0, "rss": 0})
        group["count"] += 1
        group["cpu"] += max(0.0, used - previous.get(entry.name, 0.0)) / ticks
        group["rss"] += pages * page
    return groups, current


def record(path: Path) -> None:
    previous: dict[str, float] = {}
    last = time.monotonic()
    with path.open("a") as output:
        while True:
            groups, previous = sample(previous)
            now = time.monotonic()
            output.write(json.dumps({"time": time.time(), "seconds": now - last, "groups": groups}) + "\n")
            output.flush()
            last = now
            time.sleep(INTERVAL)


def classify(row: dict) -> str:
    groups = row["groups"]
    if "lean4export" in groups:
        return "export"
    if "lean" in groups or "lean-limit" in groups or "lake" in groups and "comparator" not in groups:
        return "build"
    if "comparator" in groups:
        # Proof checking runs six worker threads; parsing and comparing statements use one.
        cores = groups["comparator"]["cpu"] / max(row["seconds"], 0.001)
        return "check proofs" if cores > 1.5 else "single-threaded comparator work"
    return "other"


def summarize(rows: list[dict]) -> list[dict]:
    totals: dict[str, dict] = {}
    for row in rows[1:]:  # The first row counts CPU used before sampling began.
        total = totals.setdefault(classify(row), {"seconds": 0.0, "cpu": 0.0, "rss": 0})
        total["seconds"] += row["seconds"]
        total["cpu"] += sum(group["cpu"] for group in row["groups"].values())
        total["rss"] = max(total["rss"], sum(group["rss"] for group in row["groups"].values()))
    whole = sum(total["seconds"] for total in totals.values()) or 1
    return [{"stage": stage, "hours": round(total["seconds"] / 3600, 3),
             "percent": round(100 * total["seconds"] / whole, 1),
             "average_cores": round(total["cpu"] / max(total["seconds"], 0.001), 1),
             "peak_rss_gib": round(total["rss"] / 1024**3, 1)} for stage, total in totals.items()]


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in {"record", "summarize"}:
        raise SystemExit(__doc__)
    if sys.argv[1] == "record":
        record(Path(sys.argv[2]))
    else:
        lines = Path(sys.argv[2]).read_text().splitlines()
        print(json.dumps(summarize([json.loads(line) for line in lines]), indent=2))
