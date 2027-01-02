"""ForeverQuestXP Level 2: Unit tests for verification report & dashboard generator."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any, Dict

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "verify"))

import generate_report as gr  # noqa: E402


def _write_sample_metrics(metrics_dir: Path, nested: bool = False) -> None:
    payloads: Dict[str, Dict[str, Any]] = {
        "l1": {
            "level": "L1",
            "lua_files_checked": 7,
            "luac_ok": True,
            "luacheck_critical_ok": True,
            "luacheck_hygiene_warnings": 14,
            "ruff_ok": True,
        },
        "l2": {
            "level": "L2",
            "lua_passed": 12,
            "lua_failed": 0,
            "python_passed": 18,
            "python_failed": 0,
        },
        "l3": {
            "level": "L3",
            "passed": True,
            "bandit_status": "pass",
            "files_scanned": 24,
            "lua_files_checked": 7,
            "errors_count": 0,
            "warnings_count": 1,
            "errors": [],
            "warnings": ["[WOW-TAINT-ADVISORY] Example warning"],
        },
        "l4": {
            "level": "L4",
            "passed": True,
            "version": "0.16.0",
            "modules": [
                {"name": "UI.lua", "loc": 3500, "functions": 90, "status": "WARN"},
                {"name": "Core.lua", "loc": 1200, "functions": 35, "status": "OK"},
            ],
            "total_loc": 4700,
            "max_loc": 3500,
            "max_loc_module": "UI.lua",
            "warn_loc_threshold": 1500,
            "max_loc_ceiling": 4000,
            "links_checked": 10,
            "errors_count": 0,
            "warnings_count": 1,
            "errors": [],
            "warnings": ["[SIZE] UI.lua has 3500 LOC"],
        },
        "l5": {
            "level": "L5",
            "passed": True,
            "lua_benchmarks": [
                {"name": "Core XP scaling & decay (50k ops)", "ok": True, "ms": 42.5, "budget_ms": 500, "mem_kb": 12.0, "budget_kb": 128},
                {"name": "Core distance & travel formatting (50k ops)", "ok": True, "ms": 65.1, "budget_ms": 800, "mem_kb": 8.5, "budget_kb": 128},
                {"name": "HUD XP sync & rolling buckets (5k ops)", "ok": True, "ms": 31.2, "budget_ms": 800, "mem_kb": 24.0, "budget_kb": 256},
            ],
            "mcp": {
                "payload_kb": 240.5,
                "parse_ms": 6.42,
                "parse_budget_ms": 100.0,
                "peak_mem_mb": 2.15,
                "mem_budget_mb": 32.0,
                "parse_ok": True,
                "tool_avg_ms": 3.18,
                "tool_sweep_ms": 28.62,
                "tool_budget_ms": 100.0,
                "tool_ok": True,
            },
            "errors_count": 0,
            "warnings_count": 0,
            "errors": [],
            "warnings": [],
        },
    }
    for key, data in payloads.items():
        target = (metrics_dir / f"metrics-{key}" / f"{key}.json") if nested else (metrics_dir / f"{key}.json")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(json.dumps(data), encoding="utf-8")


def test_generate_summary_pr_comment_and_dashboard(tmp_path: Path) -> None:
    metrics_dir = tmp_path / "metrics"
    _write_sample_metrics(metrics_dir, nested=True)

    summary_path = tmp_path / "summary.md"
    pr_path = tmp_path / "pr_comment.md"
    site_dir = tmp_path / "site"

    rc = gr.main(
        [
            "--metrics-dir",
            str(metrics_dir),
            "--l1-result",
            "success",
            "--l2-result",
            "success",
            "--l3-result",
            "success",
            "--l4-result",
            "success",
            "--l5-result",
            "success",
            "--repo",
            "capathida/ForeverQuestXP",
            "--sha",
            "abcdef1234567890",
            "--ref-name",
            "main",
            "--event-name",
            "push",
            "--run-id",
            "1001",
            "--run-number",
            "42",
            "--commit-message",
            "ci: visualize pipeline </script> safely",
            "--timestamp",
            "2026-12-31T15:00:00Z",
            "--summary-out",
            str(summary_path),
            "--pr-comment-out",
            str(pr_path),
            "--site-out",
            str(site_dir),
        ]
    )
    assert rc == 0

    summary_text = summary_path.read_text(encoding="utf-8")
    assert "```mermaid" in summary_text
    assert "5/5 Pass" in summary_text
    assert "**30 pass**" in summary_text
    assert "UI.lua" in summary_text
    assert "MCP parse 6.42 ms / 2.15 MB" in summary_text

    pr_text = pr_path.read_text(encoding="utf-8")
    assert pr_text.startswith(gr.PR_COMMENT_MARKER)
    assert "```mermaid" not in pr_text
    assert "5/5 Pass" in pr_text

    # Site outputs & Shields.io endpoint badges
    assert (site_dir / ".nojekyll").exists()
    html = (site_dir / "index.html").read_text(encoding="utf-8")
    assert "</script> safely" not in html
    assert "<\\/script> safely" in html

    history = json.loads((site_dir / "history.json").read_text(encoding="utf-8"))
    assert len(history) == 1
    assert history[0]["l2"]["total_passed"] == 30
    assert history[0]["l4"]["max_loc_module"] == "UI.lua"

    for badge_name in ("status.json", "tests.json", "hygiene.json", "mcp-perf.json"):
        badge = json.loads((site_dir / "badges" / badge_name).read_text(encoding="utf-8"))
        assert badge["schemaVersion"] == 1
        assert badge["label"]
        assert badge["message"]
        assert badge["color"]

    tests_badge = json.loads((site_dir / "badges" / "tests.json").read_text(encoding="utf-8"))
    assert tests_badge["message"] == "30 passing"
    assert tests_badge["color"] == "2ea043"


def test_history_deduplicates_run_id_and_handles_missing_metrics(tmp_path: Path) -> None:
    empty_metrics = tmp_path / "empty"
    empty_metrics.mkdir()
    site_dir = tmp_path / "site"
    site_dir.mkdir()
    (site_dir / "history.json").write_text(
        json.dumps([{"run_id": "2001", "short_sha": "1111111"}, {"run_id": "2002", "short_sha": "2222222"}]),
        encoding="utf-8",
    )

    rc = gr.main(
        [
            "--metrics-dir",
            str(empty_metrics),
            "--l1-result",
            "failure",
            "--l2-result",
            "skipped",
            "--l3-result",
            "skipped",
            "--l4-result",
            "skipped",
            "--l5-result",
            "skipped",
            "--sha",
            "3333333444444",
            "--run-id",
            "2002",
            "--site-out",
            str(site_dir),
        ]
    )
    assert rc == 0

    history = json.loads((site_dir / "history.json").read_text(encoding="utf-8"))
    assert len(history) == 2
    assert history[-1]["short_sha"] == "3333333"
    assert history[-1]["passed_levels"] == 0

    status_badge = json.loads((site_dir / "badges" / "status.json").read_text(encoding="utf-8"))
    assert status_badge["message"] == "0/5 Pass"
    assert status_badge["color"] == "f85149"


def test_report_includes_coverage_packaging_and_perf_regression(tmp_path: Path) -> None:
    metrics_dir = tmp_path / "metrics"
    _write_sample_metrics(metrics_dir, nested=True)

    # Enrich L2 with MCP coverage and add packaging dry-run metrics
    l2_path = metrics_dir / "metrics-l2" / "l2.json"
    l2_data = json.loads(l2_path.read_text(encoding="utf-8"))
    l2_data["python_coverage_pct"] = 90.4
    l2_path.write_text(json.dumps(l2_data), encoding="utf-8")

    pkg_path = metrics_dir / "metrics-packaging" / "packaging.json"
    pkg_path.parent.mkdir(parents=True, exist_ok=True)
    pkg_path.write_text(
        json.dumps(
            {
                "level": "packaging",
                "passed": True,
                "package_as": "ForeverQuestXP",
                "toc_lua_expected": 39,
                "zip_lua_packaged": 39,
                "zip_total_files": 40,
                "zip_size_kb": 176.5,
                "uncompressed_kb": 692.8,
                "leaked_files": [],
                "errors": [],
                "warnings": [],
            }
        ),
        encoding="utf-8",
    )

    # Provide 3 baseline history runs so historical L5 comparison activates
    l5_sample = json.loads((metrics_dir / "metrics-l5" / "l5.json").read_text(encoding="utf-8"))
    history_in = tmp_path / "prev_history.json"
    history_in.write_text(
        json.dumps(
            [
                {"run_id": f"90{i}", "short_sha": f"aaa000{i}", "levels": {"L5": "success"}, "l5": l5_sample}
                for i in range(1, 4)
            ]
        ),
        encoding="utf-8",
    )

    summary_path = tmp_path / "summary.md"
    site_dir = tmp_path / "site"
    rc = gr.main(
        [
            "--metrics-dir",
            str(metrics_dir),
            "--l1-result",
            "success",
            "--l2-result",
            "success",
            "--l3-result",
            "success",
            "--l4-result",
            "success",
            "--l5-result",
            "success",
            "--sha",
            "deadbeef123456",
            "--ref-name",
            "main",
            "--event-name",
            "schedule",
            "--run-id",
            "999",
            "--history-in",
            str(history_in),
            "--summary-out",
            str(summary_path),
            "--site-out",
            str(site_dir),
        ]
    )
    assert rc == 0

    summary = summary_path.read_text(encoding="utf-8")
    assert "Schemalagd (`main`)" in summary
    assert "MCP cov 90.4%" in summary
    assert "Historisk baslinjejämförelse (3 körningar på main" in summary
    assert "Paketerings-torrkörning (.pkgmeta / .zip" in summary

    cov_badge = json.loads((site_dir / "badges" / "coverage.json").read_text(encoding="utf-8"))
    assert cov_badge["message"] == "90.4%"
    assert cov_badge["color"] == "2ea043"

    pkg_badge = json.loads((site_dir / "badges" / "packaging.json").read_text(encoding="utf-8"))
    assert pkg_badge["message"] == "39 Lua · 176 KB"
    assert pkg_badge["color"] == "2ea043"

    latest = json.loads((site_dir / "latest.json").read_text(encoding="utf-8"))
    assert latest["l2"]["python_coverage_pct"] == 90.4
    assert latest["packaging"]["zip_size_kb"] == 176.5
    html = (site_dir / "index.html").read_text(encoding="utf-8")
    assert "coverage-pkg-card" in html
    assert "module-bars-desc" in html


def test_pr_vs_main_delta_report(tmp_path: Path) -> None:
    metrics_dir = tmp_path / "metrics"
    _write_sample_metrics(metrics_dir, nested=False)

    # Update L4 to use modular paths and simulate PR changes relative to main baseline
    l4_path = metrics_dir / "l4.json"
    l4_data = json.loads(l4_path.read_text(encoding="utf-8"))
    l4_data["modules"] = [
        {"name": "Core/Init.lua", "loc": 310, "functions": 12, "status": "OK"},
        {"name": "Modules/Combat/HUD.lua", "loc": 540, "functions": 18, "status": "OK"},
        {"name": "UI/TabNew.lua", "loc": 120, "functions": 4, "status": "OK"},
    ]
    l4_data["total_loc"] = 970
    l4_data["max_loc"] = 540
    l4_data["max_loc_module"] = "Modules/Combat/HUD.lua"
    l4_data["warn_loc_threshold"] = 1000
    l4_data["max_loc_ceiling"] = 1500
    l4_path.write_text(json.dumps(l4_data), encoding="utf-8")

    baseline_path = tmp_path / "latest.json"
    baseline_payload = {
        "sha": "111111122222223333333",
        "short_sha": "1111111",
        "l1": {"lua_files_checked": 6, "luacheck_hygiene_warnings": 16},
        "l2": {"lua_passed": 10, "lua_failed": 0, "python_passed": 15, "python_failed": 0, "total_passed": 25, "total_failed": 0},
        "l3": {"errors_count": 0, "warnings_count": 2},
        "l4": {
            "total_loc": 900,
            "modules": [
                {"name": "Core/Init.lua", "loc": 300, "functions": 12, "status": "OK"},
                {"name": "Modules/Combat/HUD.lua", "loc": 550, "functions": 18, "status": "OK"},
                {"name": "Data/Legacy.lua", "loc": 50, "functions": 0, "status": "OK"},
            ],
        },
        "l5": {
            "lua_benchmarks": [
                {"name": "Core XP scaling & decay (50k ops)", "ms": 40.0, "mem_kb": 10.0},
                {"name": "Core distance & travel formatting (50k ops)", "ms": 70.0, "mem_kb": 9.5},
                {"name": "HUD XP sync & rolling buckets (5k ops)", "ms": 31.2, "mem_kb": 24.0},
            ],
            "mcp": {"parse_ms": 7.00, "peak_mem_mb": 2.00, "tool_avg_ms": 3.50},
        },
    }
    baseline_path.write_text(json.dumps(baseline_payload), encoding="utf-8")

    pr_path = tmp_path / "pr_comment.md"
    summary_path = tmp_path / "summary.md"
    rc = gr.main(
        [
            "--metrics-dir",
            str(metrics_dir),
            "--l1-result",
            "success",
            "--l2-result",
            "success",
            "--l3-result",
            "success",
            "--l4-result",
            "success",
            "--l5-result",
            "success",
            "--sha",
            "9999999abcdef",
            "--ref-name",
            "feat/test-delta",
            "--event-name",
            "pull_request",
            "--baseline-in",
            str(baseline_path),
            "--summary-out",
            str(summary_path),
            "--pr-comment-out",
            str(pr_path),
        ]
    )
    assert rc == 0

    pr_text = pr_path.read_text(encoding="utf-8")
    assert "Baslinje (`main`): [`1111111`]" in pr_text
    assert "| Nivå | Kontroll | Resultat | Mätvärden | Delta mot `main` |" in pr_text
    assert "+1 Lua-filer, -2 varn." in pr_text
    assert "+5 tester (Lua +2, Pytest +3)" in pr_text
    assert "-1 varn." in pr_text
    assert "+70 LOC (4 moduler:" in pr_text
    assert "MCP -0.58 ms" in pr_text
    assert "L4: Moduldelta mot <code>main</code> (4 ändrade moduler)" in pr_text
    assert "| `UI/` | `UI/TabNew.lua` | — | 120 | 🆕 `+120` |" in pr_text
    assert "| `Data/` | `Data/Legacy.lua` | 50 | — | 🗑️ `-50` |" in pr_text
    assert "| Benchmark | Tid | Δ Tid | Budget | Minne | Δ Minne | Minnesbudget | Status |" in pr_text
    assert "-0.58 ms" in pr_text
    assert "+0.15 MB" in pr_text


def test_same_sha_baseline_is_suppressed(tmp_path: Path) -> None:
    metrics_dir = tmp_path / "metrics"
    _write_sample_metrics(metrics_dir, nested=False)

    baseline_path = tmp_path / "latest.json"
    baseline_path.write_text(json.dumps({"sha": "samecommit1234", "short_sha": "samecom"}), encoding="utf-8")

    pr_path = tmp_path / "pr.md"
    rc = gr.main(
        [
            "--metrics-dir",
            str(metrics_dir),
            "--l1-result",
            "success",
            "--l2-result",
            "success",
            "--l3-result",
            "success",
            "--l4-result",
            "success",
            "--l5-result",
            "success",
            "--sha",
            "samecommit1234",
            "--baseline-in",
            str(baseline_path),
            "--pr-comment-out",
            str(pr_path),
        ]
    )
    assert rc == 0
    assert "Delta mot `main`" not in pr_path.read_text(encoding="utf-8")
