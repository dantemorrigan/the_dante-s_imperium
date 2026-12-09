#!/usr/bin/env python3
"""Summarize real-time Present cadence for already isolated 1x combat windows."""
import argparse
import json
import math
import re
from pathlib import Path

TRACE = re.compile(
    r"\[ImperiumFrame\]\s+n=(\d+)\s+frame_ms\s+"
    r"p50=[\d.]+\s+p95=([\d.]+)\s+p99=([\d.]+)\s+max=([\d.]+)"
    r".*?presentFail=(\d+)\s+elapsed_ms=([\d.]+)\s+over60=(\d+)\s+over45=(\d+)(?:\s+over100=(\d+))?\s*$"
)


def summarize(lines, discard=0):
    rows = []
    for line in lines:
        if "[ImperiumFrame]" not in line:
            continue
        match = TRACE.search(line)
        if not match:
            raise ValueError("incompatible frame trace; use the build with elapsed_ms/over60/over45")
        g = match.groups()
        count = int(g[0])
        p95 = float(g[1])
        p99 = float(g[2])
        maximum = float(g[3])
        failures = int(g[4])
        elapsed = float(g[5])
        over60 = int(g[6])
        over45 = int(g[7])
        over100 = int(g[8]) if g[8] is not None else 0
        if not (count > 0 and math.isfinite(elapsed) and elapsed > 0
                and 0 <= p95 <= p99 <= maximum and math.isfinite(maximum)
                and 0 <= over100 <= over45 <= over60 <= count):
            raise ValueError("invalid present interval data")
        rows.append((count, p95, p99, maximum, failures, elapsed, over60, over45, over100))
    rows = rows[discard:]
    if not rows:
        raise ValueError("no complete combat blocks after discarding warm-up")
    frames = sum(row[0] for row in rows)
    failures = sum(row[4] for row in rows)
    over45_total = sum(row[7] for row in rows)
    return {
        "blocks": len(rows),
        "intervals": frames,
        "present_fps_wall": frames * 1000 / sum(row[5] for row in rows),
        "worst_block_p95_ms": max(row[1] for row in rows),
        "worst_block_p99_ms": max(row[2] for row in rows),
        "longest_interval_ms": max(row[3] for row in rows),
        "failed_presents": failures,
        "intervals_over_60_fps_budget": sum(row[6] for row in rows),
        "intervals_over_45_fps_budget": over45_total,
        "share_over_45_fps_budget_pct": round(over45_total * 100.0 / frames, 3),
        "stalls_100ms": sum(row[8] for row in rows),
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("log", type=Path, help="combat-only log captured with IMPERIUM_FRAME_TRACE=1")
    ap.add_argument("--discard-blocks", type=int, default=0)
    args = ap.parse_args()
    if args.discard_blocks < 0:
        ap.error("--discard-blocks cannot be negative")
    try:
        with args.log.open(encoding="utf-8", errors="replace") as log:
            print(json.dumps(summarize(log, args.discard_blocks), indent=2))
    except (OSError, ValueError) as error:
        ap.error(str(error))


if __name__ == "__main__":
    main()
