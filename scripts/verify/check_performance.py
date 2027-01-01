#!/usr/bin/env python3
"""ForeverQuestXP Level 5: Performance & Memory Verification Suite.

Runs:
1. Lua 5.1 micro-benchmarks (tests/lua/bench_lua.lua) with wall-time and Lua GC memory budgets.
2. Python MCP SavedVariables parser & tool throughput/latency/memory benchmark (~500 KB snapshot).
3. Static WoW performance audit (checks event throttling & warns on unthrottled OnUpdate handlers).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List, Optional

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "mcp_server"))

import foreverquestxp_mcp as mcp  # noqa: E402

MCP_PARSE_BUDGET_MS = 100.0
MCP_TOOL_BUDGET_MS = 100.0
MCP_MEM_BUDGET_MB = 32.0


def _lua_escape(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def _build_large_snapshot() -> Dict[str, Any]:
    return {
        "version": mcp.SERVER_VERSION,
        "dbBackend": "QuestieDB",
        "character": {"name": "BenchPaladin", "realm": "Forever", "class": "PALADIN", "level": 48, "zone": "Tanaris"},
        "hud": {"xpPerHour": 32400, "questXpPerHour": 21000, "mobXpPerHour": 11400},
        "activeSummary": {"count": 35, "ready": 8, "totalXP": 145000},
        "completedCount": 950,
        "completedQuestIDs": list(range(1, 951)),
        "recentCompleted": [{"id": i, "title": f"Completed Quest {i}"} for i in range(920, 951)],
        "activeQuests": [
            {
                "id": 2000 + i,
                "title": f"Active Quest #{i} — Tanaris Bounty & Ruins Investigation",
                "zone": "Tanaris",
                "xp": 3800 + i * 25,
                "isDungeon": i % 7 == 0,
                "isGroup": i % 5 == 0,
                "isElite": i % 6 == 0,
                "complete": i % 4 == 0,
                "distYards": 150 + i * 40,
            }
            for i in range(40)
        ],
        "nearbyQuests": [
            {
                "id": 3000 + i,
                "title": f"Nearby Quest #{i} in Zone {i % 12}",
                "isCurrentZone": i % 3 == 0,
                "overlapsActive": i % 4 == 0,
                "distYards": 80 + i * 15,
                "isDungeon": i % 10 == 0,
                "isGroup": i % 8 == 0,
                "isElite": i % 9 == 0,
                "xp": 2900 + (i % 20) * 100,
            }
            for i in range(400)
        ],
        "bestChains": [
            {
                "id": 4000 + i,
                "zone": f"Zone {i % 15}",
                "totalXP": 12000 + i * 250,
                "isActive": i % 3 == 0,
                "isDungeon": i % 8 == 0,
                "isGroup": i % 6 == 0,
                "isElite": i % 7 == 0,
                "steps": [{"id": 4000 + i + s, "title": f"Step {s}"} for s in range(5)],
            }
            for i in range(150)
        ],
        "bestZones": [
            {"zone": f"Zone {i}", "totalXP": 15000 + i * 1200, "available": 10 + i, "distYards": 300 + i * 150}
            for i in range(45)
        ],
        "gear": {
            "avgIlvl": 44.2,
            "weakCount": 3,
            "urgentCount": 1,
            "bagUpgradeCount": 2,
            "moneyCopper": 876543,
            "primaryArmor": "Plate",
            "slots": [{"slot": f"Slot{i}", "ilvl": 35 + i, "urgency": i % 3} for i in range(17)],
            "ahShoppingList": [{"slot": f"Slot{i}", "maxCopper": 50000} for i in range(10)],
        },
        "professions": {
            "miningRank": 245,
            "miningMax": 300,
            "engRank": 230,
            "engMax": 300,
            "firstAidRank": 260,
            "firstAidMax": 300,
            "bankSyncedAt": 1700000000,
            "recommendations": [{"recipe": f"Recipe {i}", "profit": i * 100} for i in range(50)],
            "materials": [{"id": 5000 + i, "name": f"Material {i}", "count": i + 1} for i in range(120)],
            "bankItems": [{"id": 6000 + i, "name": f"Bank Item {i}", "count": 20} for i in range(200)],
        },
        "dungeonPacks": [{"name": f"Dungeon {i}", "totalXP": 18000 + i * 2000} for i in range(12)],
    }


LUA_BENCH_RE = re.compile(
    r"^\s*\[(PASS|FAIL)\]\s+(.+?)\s+([0-9]+(?:\.[0-9]+)?)\s+ms\s+\(budget\s*<=\s*([0-9]+)\s+ms\)"
    r"\s*\|\s*retained mem:\s*([0-9]+(?:\.[0-9]+)?)\s+KB\s+\(budget\s*<=\s*([0-9]+)\s+KB\)"
)


def run_lua_benchmarks(errors: List[str]) -> List[Dict[str, Any]]:
    proc = subprocess.run(
        ["lua5.1", "tests/lua/bench_lua.lua"],
        cwd=REPO_ROOT,
        text=True,
        capture_output=True,
        timeout=30,
    )
    results: List[Dict[str, Any]] = []
    if proc.stdout:
        print(proc.stdout.rstrip())
        for line in proc.stdout.splitlines():
            m = LUA_BENCH_RE.match(line)
            if m:
                results.append(
                    {
                        "name": m.group(2).strip(),
                        "ok": m.group(1) == "PASS",
                        "ms": round(float(m.group(3)), 2),
                        "budget_ms": int(m.group(4)),
                        "mem_kb": round(float(m.group(5)), 1),
                        "budget_kb": int(m.group(6)),
                    }
                )
    if proc.stderr:
        print(proc.stderr.rstrip(), file=sys.stderr)
    if proc.returncode != 0:
        errors.append(f"[LUA-BENCH] Lua benchmarks failed with exit code {proc.returncode}")
    return results


def run_mcp_benchmarks(errors: List[str]) -> Dict[str, Any]:
    print("\n=== ForeverQuestXP Python MCP Performance & Memory Benchmarks ===")
    snap = _build_large_snapshot()
    raw_json = json.dumps(snap, ensure_ascii=False)
    sv_content = f'ForeverQuestXPCharDB = {{\n\t["mcpSnapshotJSON"] = "{_lua_escape(raw_json)}",\n}}\n'
    payload_kb = len(sv_content.encode("utf-8")) / 1024.0

    # Benchmark 1: Lua string extraction + JSON decode (wall-time without tracemalloc overhead)
    runs = 10
    t0 = time.perf_counter()
    for _ in range(runs):
        extracted = mcp._extract_lua_string_field(sv_content, "mcpSnapshotJSON")
        assert extracted is not None
        parsed = json.loads(extracted)
        assert parsed["completedCount"] == 950
    parse_ms = ((time.perf_counter() - t0) * 1000.0) / runs

    # Measure peak memory in an isolated single pass so tracemalloc hooks don't skew timing
    tracemalloc.start()
    extracted_mem = mcp._extract_lua_string_field(sv_content, "mcpSnapshotJSON")
    assert extracted_mem is not None
    _ = json.loads(extracted_mem)
    _, peak_bytes = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    peak_mb = peak_bytes / (1024.0 * 1024.0)

    parse_ok = parse_ms <= MCP_PARSE_BUDGET_MS and peak_mb <= MCP_MEM_BUDGET_MB
    print(
        f"  [{'PASS' if parse_ok else 'FAIL'}] MCP extract+parse (~{payload_kb:.0f} KB SV)        "
        f"{parse_ms:7.2f} ms (budget <= {MCP_PARSE_BUDGET_MS:4.0f} ms) | peak mem: {peak_mb:5.2f} MB (budget <= {MCP_MEM_BUDGET_MB:2.0f} MB)"
    )
    if not parse_ok:
        errors.append(f"[MCP-BENCH] Parse exceeded budget ({parse_ms:.2f} ms / {peak_mb:.2f} MB)")

    # Benchmark 2: End-to-end tool call sweep on temp SavedVariables
    with tempfile.TemporaryDirectory() as tmp:
        sv_path = Path(tmp) / "ACC" / "Forever" / "BenchPaladin" / "SavedVariables" / "ForeverQuestXP.lua"
        sv_path.parent.mkdir(parents=True)
        sv_path.write_text(sv_content, encoding="utf-8")
        old_env = os.environ.get("WOW_FOREVER_WTF")
        os.environ["WOW_FOREVER_WTF"] = tmp
        try:
            t1 = time.perf_counter()
            for tool_name, tool_args in [
                ("wow_get_status", {}),
                ("wow_get_active_quests", {"solo_only": True}),
                ("wow_get_nearby_quests", {"current_zone_only": True, "limit": 25}),
                ("wow_get_best_chains", {"zone": "zone 1"}),
                ("wow_get_best_zones", {"sort_by": "totalXP"}),
                ("wow_get_gear", {"weak_only": True}),
                ("wow_get_professions", {}),
                ("wow_get_dungeons", {}),
                ("wow_check_completed", {"quest_ids": [1, 250, 950, 9999]}),
            ]:
                _, is_err = mcp._handle_tool_call(tool_name, tool_args)
                assert not is_err, f"Tool {tool_name} returned error"
            sweep_ms = (time.perf_counter() - t1) * 1000.0
        finally:
            if old_env is None:
                os.environ.pop("WOW_FOREVER_WTF", None)
            else:
                os.environ["WOW_FOREVER_WTF"] = old_env

    avg_tool_ms = sweep_ms / 9.0
    tool_ok = avg_tool_ms <= MCP_TOOL_BUDGET_MS
    print(
        f"  [{'PASS' if tool_ok else 'FAIL'}] MCP 9-tool sweep avg latency              "
        f"{avg_tool_ms:7.2f} ms (budget <= {MCP_TOOL_BUDGET_MS:4.0f} ms) | total: {sweep_ms:6.2f} ms"
    )
    if not tool_ok:
        errors.append(f"[MCP-BENCH] Tool sweep avg latency exceeded budget ({avg_tool_ms:.2f} ms)")

    return {
        "payload_kb": round(payload_kb, 1),
        "parse_ms": round(parse_ms, 2),
        "parse_budget_ms": MCP_PARSE_BUDGET_MS,
        "peak_mem_mb": round(peak_mb, 2),
        "mem_budget_mb": MCP_MEM_BUDGET_MB,
        "parse_ok": parse_ok,
        "tool_avg_ms": round(avg_tool_ms, 2),
        "tool_sweep_ms": round(sweep_ms, 2),
        "tool_budget_ms": MCP_TOOL_BUDGET_MS,
        "tool_ok": tool_ok,
    }


def run_static_wow_perf_audit(errors: List[str], warnings: List[str]) -> None:
    print("\n=== Static WoW Performance Anti-Pattern Audit ===")
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import toc_utils

    event_candidates = [REPO_ROOT / "Events.lua", REPO_ROOT / "UI.lua"]
    event_path = next((p for p in event_candidates if p.exists()), None)
    if event_path is not None:
        event_rel = event_path.relative_to(REPO_ROOT).as_posix()
        event_src = event_path.read_text(encoding="utf-8")
        # Verify hot events use debounce/throttle scheduler
        has_throttle = "C_Timer" in event_src and ("Schedule" in event_src or "After(" in event_src)
        if not has_throttle:
            errors.append(f"[WOW-PERF] {event_rel} lacks C_Timer debounce/throttle helpers for high-frequency events")
        else:
            print(f"  [PASS] {event_rel} uses C_Timer-based event scheduling/debouncing")

    # Check all TOC-listed addon Lua files for OnUpdate handlers and verify they throttle elapsed time
    toc_rel = toc_utils.get_toc_lua_files()
    lua_paths = [REPO_ROOT / rel for rel in toc_rel if (REPO_ROOT / rel).exists()] or toc_utils.iter_addon_lua_paths(
        REPO_ROOT
    )
    for path in lua_paths:
        rel = path.relative_to(REPO_ROOT).as_posix()
        lines = path.read_text(encoding="utf-8").splitlines()
        for idx, line in enumerate(lines, start=1):
            if '"OnUpdate"' in line or "'OnUpdate'" in line:
                # Ignore explicit teardown calls like SetScript("OnUpdate", nil)
                if re.search(r"""SetScript\(\s*["']OnUpdate["']\s*,\s*nil\s*\)""", line):
                    continue
                window = "\n".join(lines[idx - 1 : min(len(lines), idx + 15)])
                if "elapsed" not in window and "GetTime" not in window and "OnDragStop" not in window:
                    warnings.append(f"[WOW-PERF] Potential unthrottled OnUpdate in {rel}:{idx}")
                else:
                    print(f"  [PASS] Scoped/throttled OnUpdate handler verified in {rel}:{idx}")

    # Track known perf optimization issues (#12, #13, #16) as informational advisories
    collector_candidates = [REPO_ROOT / "Modules" / "Quests" / "Collector.lua", REPO_ROOT / "Collector.lua"]
    collector_path = next((p for p in collector_candidates if p.exists()), None)
    if collector_path is not None:
        col_src = collector_path.read_text(encoding="utf-8")
        if re.search(r"function\s+Collector\.RefreshAll\(\)[\s\S]{0,1200}WriteMCPSnapshot", col_src):
            warnings.append("[WOW-PERF-ADVISORY] Collector.RefreshAll() calls WriteMCPSnapshot() synchronously (tracked in #12)")


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="ForeverQuestXP Level 5: Performance & Memory Verification")
    parser.add_argument("--metrics-out", type=Path, default=None, help="Optional path to write JSON metrics")
    args = parser.parse_args(argv)

    errors: List[str] = []
    warnings: List[str] = []

    lua_benchmarks = run_lua_benchmarks(errors)
    mcp_metrics = run_mcp_benchmarks(errors)
    run_static_wow_perf_audit(errors, warnings)

    for w in warnings:
        print(f"  [WARN] {w}")
    for e in errors:
        print(f"  [FAIL] {e}")

    if args.metrics_out is not None:
        metrics: Dict[str, Any] = {
            "level": "L5",
            "passed": len(errors) == 0,
            "lua_benchmarks": lua_benchmarks,
            "mcp": mcp_metrics,
            "errors_count": len(errors),
            "warnings_count": len(warnings),
            "errors": errors,
            "warnings": warnings,
        }
        args.metrics_out.parent.mkdir(parents=True, exist_ok=True)
        args.metrics_out.write_text(json.dumps(metrics, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if errors:
        print(f"\nPerformance verification FAILED ({len(errors)} error(s), {len(warnings)} warning(s))")
        return 1

    print(f"\nPerformance verification PASSED (0 errors, {len(warnings)} warning(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
