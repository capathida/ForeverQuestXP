"""ForeverQuestXP Level 2: Unit tests for Issue #30 CI/CD verification scripts.

Covers:
- scripts/verify/check_packaging.py (.pkgmeta / dry-run .zip verification)
- scripts/verify/check_luacheck_hygiene.py (diff-based PR Luacheck hygiene gate)
- scripts/verify/check_perf_regression.py (historical L5 performance & memory comparator)
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any, Dict, List

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "verify"))

import check_luacheck_hygiene as hygiene  # noqa: E402
import check_packaging as pkg  # noqa: E402
import check_perf_regression as perf_reg  # noqa: E402


# ----------------------------------------------------------------------------
# Packaging Dry-Run (.pkgmeta / .zip)
# ----------------------------------------------------------------------------


def test_real_repo_dry_run_packaging_passes(tmp_path: Path) -> None:
    zip_out = tmp_path / "ForeverQuestXP.zip"
    metrics = pkg.verify_packaging(REPO_ROOT, zip_out=zip_out)
    assert metrics["passed"] is True, f"Packaging errors: {metrics['errors']}"
    assert metrics["package_as"] == "ForeverQuestXP"
    assert metrics["toc_lua_expected"] >= 39
    assert metrics["zip_lua_packaged"] == metrics["toc_lua_expected"]
    assert metrics["leaked_files"] == []
    assert metrics["missing_files"] == []
    assert zip_out.exists() and zip_out.stat().st_size > 0


def test_packaging_detects_leaked_dev_file_and_missing_toc_file(tmp_path: Path) -> None:
    # Build minimal synthetic addon repo where docs/ is NOT ignored and a TOC file is missing
    (tmp_path / "ForeverQuestXP.toc").write_text(
        "## Interface: 16001\n## Title: ForeverQuestXP\nCore\\Init.lua\nEvents.lua\n",
        encoding="utf-8",
    )
    (tmp_path / "Core").mkdir()
    (tmp_path / "Core" / "Init.lua").write_text("local _, ns = ...\n", encoding="utf-8")
    # Deliberately omit Events.lua and leak docs/secret.md
    (tmp_path / "docs").mkdir()
    (tmp_path / "docs" / "secret.md").write_text("# Dev doc\n", encoding="utf-8")
    (tmp_path / ".pkgmeta").write_text("package-as: ForeverQuestXP\n\nignore:\n  - tests\n", encoding="utf-8")

    metrics = pkg.verify_packaging(tmp_path)
    assert metrics["passed"] is False
    assert "Events.lua" in metrics["missing_files"]
    assert "docs/secret.md" in metrics["leaked_files"]


# ----------------------------------------------------------------------------
# Diff-Based Luacheck Hygiene Gate
# ----------------------------------------------------------------------------


def test_parse_luacheck_and_unified_diff_blocks_only_changed_lines() -> None:
    sample_output = "\n".join(
        [
            "Core/Init.lua:10:7: (W211) unused variable 'legacyVar'",
            "Core/Init.lua:42:11: (W211) unused variable 'newBug'",
            "Modules/Quests/Routing.lua:15:5: (W311) value assigned to variable 'x' is unused",
            "Commands.lua:58:49: (W581) 'not (x ~= y)' can be replaced by 'x == y'",
            "UI/NewTab.lua:3:7: (W212) unused argument 'self'",
        ]
    )
    warnings = hygiene.parse_luacheck_output(sample_output)
    assert len(warnings) == 5

    diff_text = "\n".join(
        [
            "diff --git a/Core/Init.lua b/Core/Init.lua",
            "--- a/Core/Init.lua",
            "+++ b/Core/Init.lua",
            "@@ -40,0 +41,3 @@",
            "+local a = 1",
            "+local newBug = 2",
            "+local b = 3",
            "diff --git a/UI/NewTab.lua b/UI/NewTab.lua",
            "new file mode 100644",
            "--- /dev/null",
            "+++ b/UI/NewTab.lua",
            "@@ -0,0 +1,5 @@",
            "+local _, ns = ...",
        ]
    )
    changed_lines, new_files = hygiene.parse_unified_diff(diff_text)
    assert changed_lines["Core/Init.lua"] == {41, 42, 43}
    assert "UI/NewTab.lua" in new_files

    blocking = hygiene.filter_diff_blocking_warnings(warnings, changed_lines, new_files)
    # Line 10 in Core/Init.lua is untouched -> NOT blocking.
    # Line 42 in Core/Init.lua is in changed hunk -> BLOCKING.
    # UI/NewTab.lua is newly added -> BLOCKING.
    assert len(blocking) == 2
    assert {(w["file"], w["line"]) for w in blocking} == {("Core/Init.lua", 42), ("UI/NewTab.lua", 3)}


# ----------------------------------------------------------------------------
# Historical Performance & Memory Regression Comparator
# ----------------------------------------------------------------------------


def _make_history_entry(
    run_id: str,
    *,
    xp_ms: float = 50.0,
    hud_mem_kb: float = 65.6,
    parse_ms: float = 12.0,
    peak_mem_mb: float = 0.90,
    tool_avg_ms: float = 12.0,
) -> Dict[str, Any]:
    return {
        "run_id": run_id,
        "levels": {"L5": "success"},
        "l5": {
            "lua_benchmarks": [
                {"name": "Core XP scaling & decay (50k ops)", "ok": True, "ms": xp_ms, "budget_ms": 500, "mem_kb": 0.0, "budget_kb": 128},
                {"name": "HUD XP sync & rolling buckets (5k ops)", "ok": True, "ms": 20.0, "budget_ms": 800, "mem_kb": hud_mem_kb, "budget_kb": 256},
            ],
            "mcp": {
                "parse_ms": parse_ms,
                "peak_mem_mb": peak_mem_mb,
                "tool_avg_ms": tool_avg_ms,
            },
        },
    }


def test_perf_regression_skips_when_history_too_short() -> None:
    history = [_make_history_entry("1"), _make_history_entry("2")]
    current = _make_history_entry("3")["l5"]
    res = perf_reg.evaluate_perf_regression(current, history, min_runs=3)
    assert res["available"] is False
    assert "insufficient_history" in res["reason"]


def test_perf_regression_accepts_normal_variance_and_flags_real_regressions(tmp_path: Path) -> None:
    history: List[Dict[str, Any]] = [
        _make_history_entry("101", xp_ms=42.0, hud_mem_kb=65.6, parse_ms=11.0, peak_mem_mb=0.90, tool_avg_ms=11.5),
        _make_history_entry("102", xp_ms=55.0, hud_mem_kb=65.6, parse_ms=15.0, peak_mem_mb=0.90, tool_avg_ms=15.0),
        _make_history_entry("103", xp_ms=78.0, hud_mem_kb=65.6, parse_ms=20.0, peak_mem_mb=0.90, tool_avg_ms=20.0),
        _make_history_entry("104", xp_ms=48.0, hud_mem_kb=65.6, parse_ms=12.5, peak_mem_mb=0.90, tool_avg_ms=12.5),
        _make_history_entry("105", xp_ms=52.0, hud_mem_kb=65.6, parse_ms=13.0, peak_mem_mb=0.90, tool_avg_ms=13.0),
    ]

    # 1. Normal runner variance (within p90*1.25 and identical memory) -> 0 regressions
    normal_cur = _make_history_entry("106", xp_ms=72.0, hud_mem_kb=65.6, parse_ms=19.0, peak_mem_mb=0.91, tool_avg_ms=19.0)["l5"]
    ok_res = perf_reg.evaluate_perf_regression(normal_cur, history)
    assert ok_res["available"] is True
    assert ok_res["regressions_count"] == 0

    # 2. Genuine Lua GC leak (+40 KB), MCP memory leak (+1.2 MB), and XP slowdown (140 ms) -> 3 regressions
    bad_cur = _make_history_entry("107", xp_ms=140.0, hud_mem_kb=105.6, parse_ms=14.0, peak_mem_mb=2.10, tool_avg_ms=14.0)["l5"]
    bad_res = perf_reg.evaluate_perf_regression(bad_cur, history)
    assert bad_res["regressions_count"] == 3
    reg_keys = {r["key"] for r in bad_res["regressions"]}
    assert "lua:Core XP scaling & decay (50k ops):ms" in reg_keys
    assert "lua:HUD XP sync & rolling buckets (5k ops):mem_kb" in reg_keys
    assert "mcp:peak_mem_mb" in reg_keys

    # 3. CLI --fail-on-regression returns exit code 1 and writes JSON report
    cur_path = tmp_path / "l5.json"
    hist_path = tmp_path / "history.json"
    out_path = tmp_path / "regr.json"
    cur_path.write_text(json.dumps(bad_cur), encoding="utf-8")
    hist_path.write_text(json.dumps(history), encoding="utf-8")

    rc_advisory = perf_reg.main(["--current", str(cur_path), "--history", str(hist_path), "--out", str(out_path)])
    assert rc_advisory == 0
    assert json.loads(out_path.read_text(encoding="utf-8"))["regressions_count"] == 3

    rc_strict = perf_reg.main(["--current", str(cur_path), "--history", str(hist_path), "--fail-on-regression"])
    assert rc_strict == 1
