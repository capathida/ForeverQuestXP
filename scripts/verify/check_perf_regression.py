#!/usr/bin/env python3
"""ForeverQuestXP Post-Merge Historical Performance & Memory Regression Comparator.

Compares current Level 5 (`metrics/l5.json`) Lua & MCP benchmark metrics against a
rolling baseline computed from recent successful `main` runs in `gh-pages` `history.json`.

Design goals:
- Memory metrics (Lua retained GC KB, MCP peak MB) are deterministic across runners,
  so moderate growth (+25% / +16 KB for Lua GC, +35% / +0.5 MB for MCP) is flagged.
- Wall-clock latency metrics exhibit GitHub-hosted runner SKU variance (~1.5x–2x),
  so regression thresholds combine rolling median and p90 plus an absolute delta floor
  to catch genuine regressions without noisy false alarms.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import statistics
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

DEFAULT_WINDOW = 10
MIN_BASELINE_RUNS = 3

# Timing thresholds: require exceeding BOTH relative median/p90 bounds and an absolute floor
TIME_MEDIAN_FACTOR = 1.75
TIME_P90_FACTOR = 1.25
LUA_TIME_MIN_DELTA_MS = 25.0
MCP_TIME_MIN_DELTA_MS = 10.0

# Memory thresholds (deterministic across runs)
LUA_MEM_FACTOR = 1.25
LUA_MEM_MIN_DELTA_KB = 16.0
MCP_MEM_FACTOR = 1.35
MCP_MEM_MIN_DELTA_MB = 0.50


def _percentile(values: Sequence[float], pct: float) -> float:
    ordered = sorted(values)
    if not ordered:
        return 0.0
    if len(ordered) == 1:
        return float(ordered[0])
    idx = (len(ordered) - 1) * pct
    lo = math.floor(idx)
    hi = math.ceil(idx)
    if lo == hi:
        return float(ordered[lo])
    frac = idx - lo
    return float(ordered[lo] + (ordered[hi] - ordered[lo]) * frac)


def _select_baseline_runs(
    history: List[Dict[str, Any]],
    *,
    window: int = DEFAULT_WINDOW,
    exclude_run_id: str = "",
) -> List[Dict[str, Any]]:
    eligible: List[Dict[str, Any]] = []
    for item in history:
        if not isinstance(item, dict):
            continue
        if exclude_run_id and str(item.get("run_id") or "") == exclude_run_id:
            continue
        levels = item.get("levels") or {}
        if levels and levels.get("L5") != "success":
            continue
        l5 = item.get("l5")
        if not isinstance(l5, dict):
            continue
        if not (l5.get("lua_benchmarks") or l5.get("mcp")):
            continue
        eligible.append(item)
    return eligible[-window:]


def _compare_metric(
    *,
    key: str,
    label: str,
    unit: str,
    current: float,
    baseline_samples: List[float],
    is_memory: bool,
    median_factor: float,
    p90_factor: Optional[float],
    min_delta: float,
) -> Dict[str, Any]:
    med = float(statistics.median(baseline_samples))
    p90 = _percentile(baseline_samples, 0.90)
    delta = current - med
    pct_change: Optional[float] = ((delta / med) * 100.0) if med > 0 else (None if current == 0 else 100.0)

    rel_threshold = med * median_factor
    if p90_factor is not None:
        rel_threshold = max(rel_threshold, p90 * p90_factor)
    effective_threshold = max(rel_threshold, med + min_delta)

    status = "ok"
    if current > effective_threshold and delta >= min_delta:
        status = "regression"
    elif med > 0 and current < med * 0.75 and abs(delta) >= min_delta:
        status = "improved"

    return {
        "key": key,
        "label": label,
        "category": "memory" if is_memory else "latency",
        "unit": unit,
        "current": round(current, 2),
        "baseline_median": round(med, 2),
        "baseline_p90": round(p90, 2),
        "threshold": round(effective_threshold, 2),
        "delta": round(delta, 2),
        "pct_change": round(pct_change, 1) if pct_change is not None else None,
        "samples": len(baseline_samples),
        "status": status,
    }


def evaluate_perf_regression(
    current_l5: Optional[Dict[str, Any]],
    history: List[Dict[str, Any]],
    *,
    window: int = DEFAULT_WINDOW,
    min_runs: int = MIN_BASELINE_RUNS,
    exclude_run_id: str = "",
) -> Dict[str, Any]:
    """Compare `current_l5` against rolling baseline in `history` and return structured report."""
    if not current_l5:
        return {
            "available": False,
            "reason": "no_current_l5_metrics",
            "baseline_runs": 0,
            "min_baseline_runs": min_runs,
            "comparisons": [],
            "regressions": [],
            "improvements": [],
            "warnings": [],
        }

    baseline_runs = _select_baseline_runs(history, window=window, exclude_run_id=exclude_run_id)
    if len(baseline_runs) < min_runs:
        return {
            "available": False,
            "reason": f"insufficient_history ({len(baseline_runs)}/{min_runs} runs)",
            "baseline_runs": len(baseline_runs),
            "min_baseline_runs": min_runs,
            "comparisons": [],
            "regressions": [],
            "improvements": [],
            "warnings": [],
        }

    comparisons: List[Dict[str, Any]] = []

    # 1. Compare each Lua benchmark (time ms & retained GC mem KB) by benchmark name
    for bench in current_l5.get("lua_benchmarks") or []:
        name = str(bench.get("name") or "").strip()
        if not name:
            continue
        hist_ms: List[float] = []
        hist_kb: List[float] = []
        for run in baseline_runs:
            for hb in (run.get("l5") or {}).get("lua_benchmarks") or []:
                if str(hb.get("name") or "").strip() == name:
                    if isinstance(hb.get("ms"), (int, float)):
                        hist_ms.append(float(hb["ms"]))
                    if isinstance(hb.get("mem_kb"), (int, float)):
                        hist_kb.append(float(hb["mem_kb"]))
                    break

        if len(hist_ms) >= min_runs and isinstance(bench.get("ms"), (int, float)):
            comparisons.append(
                _compare_metric(
                    key=f"lua:{name}:ms",
                    label=f"Lua: {name} (tid)",
                    unit="ms",
                    current=float(bench["ms"]),
                    baseline_samples=hist_ms,
                    is_memory=False,
                    median_factor=TIME_MEDIAN_FACTOR,
                    p90_factor=TIME_P90_FACTOR,
                    min_delta=LUA_TIME_MIN_DELTA_MS,
                )
            )
        if len(hist_kb) >= min_runs and isinstance(bench.get("mem_kb"), (int, float)):
            comparisons.append(
                _compare_metric(
                    key=f"lua:{name}:mem_kb",
                    label=f"Lua: {name} (GC-minne)",
                    unit="KB",
                    current=float(bench["mem_kb"]),
                    baseline_samples=hist_kb,
                    is_memory=True,
                    median_factor=LUA_MEM_FACTOR,
                    p90_factor=None,
                    min_delta=LUA_MEM_MIN_DELTA_KB,
                )
            )

    # 2. Compare MCP parser & tool sweep metrics
    cur_mcp = current_l5.get("mcp") or {}
    mcp_specs = [
        ("parse_ms", "MCP extract+parse (tid)", "ms", False, TIME_MEDIAN_FACTOR, TIME_P90_FACTOR, MCP_TIME_MIN_DELTA_MS),
        ("peak_mem_mb", "MCP extract+parse (peak-minne)", "MB", True, MCP_MEM_FACTOR, None, MCP_MEM_MIN_DELTA_MB),
        ("tool_avg_ms", "MCP 9-tool sweep (snitt/verktyg)", "ms", False, TIME_MEDIAN_FACTOR, TIME_P90_FACTOR, MCP_TIME_MIN_DELTA_MS),
    ]
    for field, label, unit, is_mem, m_fac, p90_fac, min_d in mcp_specs:
        if not isinstance(cur_mcp.get(field), (int, float)):
            continue
        samples: List[float] = []
        for run in baseline_runs:
            hm = (run.get("l5") or {}).get("mcp") or {}
            if isinstance(hm.get(field), (int, float)):
                samples.append(float(hm[field]))
        if len(samples) >= min_runs:
            comparisons.append(
                _compare_metric(
                    key=f"mcp:{field}",
                    label=label,
                    unit=unit,
                    current=float(cur_mcp[field]),
                    baseline_samples=samples,
                    is_memory=is_mem,
                    median_factor=m_fac,
                    p90_factor=p90_fac,
                    min_delta=min_d,
                )
            )

    regressions = [c for c in comparisons if c["status"] == "regression"]
    improvements = [c for c in comparisons if c["status"] == "improved"]
    warnings = [
        (
            f"[PERF-REGRESSION] {c['label']}: {c['current']:.2f} {c['unit']} "
            f"vs baslinje-median {c['baseline_median']:.2f} {c['unit']} "
            f"(+{c['delta']:.2f} {c['unit']}, tröskel {c['threshold']:.2f} {c['unit']})"
        )
        for c in regressions
    ]

    return {
        "available": True,
        "reason": "ok",
        "baseline_runs": len(baseline_runs),
        "min_baseline_runs": min_runs,
        "window": window,
        "comparisons": comparisons,
        "regressions": regressions,
        "improvements": improvements,
        "regressions_count": len(regressions),
        "improvements_count": len(improvements),
        "warnings": warnings,
    }


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="ForeverQuestXP historical L5 performance & memory regression check")
    parser.add_argument("--current", type=Path, required=True, help="Path to current L5 metrics JSON (metrics/l5.json)")
    parser.add_argument("--history", type=Path, required=True, help="Path to gh-pages history.json")
    parser.add_argument("--out", type=Path, default=None, help="Optional path to write regression comparison JSON")
    parser.add_argument("--window", type=int, default=DEFAULT_WINDOW, help="Rolling baseline window size")
    parser.add_argument("--exclude-run-id", default="", help="Optional run_id to exclude from baseline")
    parser.add_argument(
        "--fail-on-regression",
        action="store_true",
        help="Exit non-zero if any regression is detected (default: advisory warning)",
    )
    args = parser.parse_args(argv)

    if not args.current.exists():
        print(f"Current L5 metrics not found: {args.current}", file=sys.stderr)
        return 1

    current_l5 = json.loads(args.current.read_text(encoding="utf-8"))
    history: List[Dict[str, Any]] = []
    if args.history.exists():
        try:
            loaded = json.loads(args.history.read_text(encoding="utf-8"))
            if isinstance(loaded, list):
                history = loaded
        except (OSError, json.JSONDecodeError):
            history = []

    report = evaluate_perf_regression(
        current_l5,
        history,
        window=args.window,
        exclude_run_id=args.exclude_run_id,
    )

    print("=== ForeverQuestXP Historical Performance & Memory Regression Check ===")
    if not report["available"]:
        print(f"  [INFO] Baseline comparison skipped: {report['reason']}")
    else:
        print(f"  [INFO] Compared against rolling median of {report['baseline_runs']} recent main run(s):")
        for c in report["comparisons"]:
            tag = "REGR" if c["status"] == "regression" else ("IMPR" if c["status"] == "improved" else "OK  ")
            pct = f"{c['pct_change']:+.1f}%" if c["pct_change"] is not None else "n/a"
            print(
                f"  [{tag}] {c['label']:<48} {c['current']:7.2f} {c['unit']} "
                f"(median {c['baseline_median']:7.2f} {c['unit']}, {pct})"
            )

        is_gh_actions = os.environ.get("GITHUB_ACTIONS") == "true"
        for warn in report["warnings"]:
            if is_gh_actions:
                print(f"::warning::{warn}")
            else:
                print(f"  [WARN] {warn}")

    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if args.fail_on_regression and report.get("regressions"):
        print(f"\nHistorical regression check FAILED ({len(report['regressions'])} regression(s))")
        return 1

    print("\nHistorical regression check complete.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
