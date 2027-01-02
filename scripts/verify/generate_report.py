#!/usr/bin/env python3
"""ForeverQuestXP Verification Visualization & Dashboard Generator.

Aggregates L1-L5 JSON metrics produced by `.github/workflows/verify.yml` and generates:
1. Rich GitHub Actions Job Summary Markdown (with Mermaid pipeline diagram & details).
2. Sticky Pull Request comment Markdown (with stable HTML marker for in-place updates).
3. Post-merge static GitHub Pages dashboard (`index.html`), persistent `history.json`,
   `latest.json`, and Shields.io endpoint JSON badges (`badges/*.json`).
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_perf_regression as perf_regression_mod  # noqa: E402

PR_COMMENT_MARKER = "<!-- foreverquestxp-verify-report -->"
MAX_HISTORY_ENTRIES = 100

LEVEL_META: List[Tuple[str, str, str]] = [
    ("L1", "Statisk kodanalys", "`luac5.1`, `luacheck`, `ruff`"),
    ("L2", "Enhets-, regression- & Secret Value-tester", "Lua 5.1 + Pytest MCP"),
    ("L3", "Säkerhet, Secret Values & WoW Taint", "`wow-secret-lint`, Bandit, CombatLockdown, Forever-regler"),
    ("L4", "Arkitektur & Repo-integritet", "TOC 16001, Namespace, Deploy, Version, LOC"),
    ("L5", "Prestanda & Minne", "Lua & MCP benchmarks, Event throttling"),
]


def _load_json(path: Path) -> Optional[Dict[str, Any]]:
    if not path.exists():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else None
    except (OSError, json.JSONDecodeError):
        return None


def _normalize_result(value: Optional[str]) -> str:
    if not value:
        return "unknown"
    return value.strip().lower()


def _status_icon(result: str) -> str:
    if result == "success":
        return "✅ Pass"
    if result == "skipped":
        return "⏭️ Skipped"
    if result == "cancelled":
        return "🚫 Cancelled"
    if result == "unknown":
        return "⚪ Unknown"
    return f"❌ {result.capitalize()}"


def _short_sha(sha: str) -> str:
    return sha[:7] if sha else "local"


def _progress_bar(value: float, limit: float, width: int = 12) -> str:
    if limit <= 0:
        return "░" * width
    ratio = max(0.0, min(1.0, value / limit))
    filled = int(round(ratio * width))
    return "█" * filled + "░" * (width - filled)


def _format_level_highlights(level: str, metrics: Optional[Dict[str, Any]]) -> str:
    if not metrics:
        return "—"

    if level == "L1":
        parts: List[str] = []
        lua_files = metrics.get("lua_files_checked")
        if isinstance(lua_files, int):
            parts.append(f"{lua_files} Lua-filer")
        hygiene = metrics.get("luacheck_hygiene_warnings")
        if isinstance(hygiene, int):
            parts.append(f"{hygiene} kodhygien-varn.")
        new_blocking = metrics.get("luacheck_new_blocking")
        if isinstance(new_blocking, int) and new_blocking > 0:
            parts.append(f"**{new_blocking} nya PR-varn.**")
        if metrics.get("ruff_ok") is False:
            parts.append("Ruff: fel")
        return ", ".join(parts) if parts else "—"

    if level == "L2":
        lua_p = int(metrics.get("lua_passed", 0))
        lua_f = int(metrics.get("lua_failed", 0))
        py_p = int(metrics.get("python_passed", 0))
        py_f = int(metrics.get("python_failed", 0))
        total_p = lua_p + py_p
        total_f = lua_f + py_f
        cov = metrics.get("python_coverage_pct")
        cov_part = f", MCP cov {float(cov):.1f}%" if isinstance(cov, (int, float)) else ""
        base = f"**{total_p} pass** (Lua {lua_p}, Pytest {py_p}{cov_part})"
        if total_f > 0:
            base += f", **{total_f} fail**"
        return base

    if level == "L3":
        scanned = metrics.get("files_scanned", 0)
        warns = metrics.get("warnings_count", 0)
        errs = metrics.get("errors_count", 0)
        return f"{scanned} filer skannade, {errs} fel, {warns} varn."

    if level == "L4":
        total_loc = metrics.get("total_loc", 0)
        max_loc = metrics.get("max_loc", 0)
        max_mod = metrics.get("max_loc_module", "")
        warns = metrics.get("warnings_count", 0)
        if max_mod:
            return f"Totalt {total_loc} LOC, störst `{max_mod}` ({max_loc} LOC), {warns} varn."
        return f"{warns} varn."

    if level == "L5":
        mcp_data = metrics.get("mcp") or {}
        parse_ms = mcp_data.get("parse_ms")
        peak_mb = mcp_data.get("peak_mem_mb")
        lua_benches = metrics.get("lua_benchmarks") or []
        parts = []
        if isinstance(parse_ms, (int, float)) and isinstance(peak_mb, (int, float)):
            parts.append(f"MCP parse {parse_ms:.2f} ms / {peak_mb:.2f} MB")
        if lua_benches:
            max_lua_ms = max(float(b.get("ms", 0.0)) for b in lua_benches)
            parts.append(f"Lua max {max_lua_ms:.1f} ms")
        return ", ".join(parts) if parts else "—"

    return "—"


def _fmt_int_delta(delta: int, suffix: str = "") -> str:
    if delta == 0:
        return f"±0{suffix}"
    sign = "+" if delta > 0 else ""
    return f"{sign}{delta}{suffix}"


def _fmt_float_delta(delta: float, decimals: int = 2, suffix: str = "") -> str:
    if abs(delta) < (0.5 * (10 ** (-decimals))):
        return f"±{0.0:.{decimals}f}{suffix}"
    sign = "+" if delta > 0 else ""
    return f"{sign}{delta:.{decimals}f}{suffix}"


def _module_domain(mod_name: str) -> str:
    if "/" in mod_name:
        return mod_name.split("/", 1)[0] + "/"
    return "Root"


def _compute_module_deltas(
    current_modules: List[Dict[str, Any]],
    baseline_modules: List[Dict[str, Any]],
) -> Tuple[Dict[str, Dict[str, Any]], List[Dict[str, Any]]]:
    cur_map = {str(m.get("name", "")): int(m.get("loc", 0)) for m in current_modules if m.get("name")}
    base_map = {str(m.get("name", "")): int(m.get("loc", 0)) for m in baseline_modules if m.get("name")}

    per_module: Dict[str, Dict[str, Any]] = {}
    changed: List[Dict[str, Any]] = []

    for name in sorted(set(cur_map) | set(base_map)):
        cur_loc = cur_map.get(name)
        base_loc = base_map.get(name)
        if cur_loc is not None and base_loc is None:
            info = {
                "name": name,
                "domain": _module_domain(name),
                "base_loc": None,
                "loc": cur_loc,
                "delta": cur_loc,
                "kind": "added",
            }
            per_module[name] = info
            changed.append(info)
        elif cur_loc is None and base_loc is not None:
            info = {
                "name": name,
                "domain": _module_domain(name),
                "base_loc": base_loc,
                "loc": 0,
                "delta": -base_loc,
                "kind": "removed",
            }
            per_module[name] = info
            changed.append(info)
        elif cur_loc is not None and base_loc is not None:
            delta = cur_loc - base_loc
            kind = "changed" if delta != 0 else "unchanged"
            info = {
                "name": name,
                "domain": _module_domain(name),
                "base_loc": base_loc,
                "loc": cur_loc,
                "delta": delta,
                "kind": kind,
            }
            per_module[name] = info
            if delta != 0:
                changed.append(info)

    changed.sort(key=lambda item: (-abs(int(item["delta"])), str(item["name"])))
    return per_module, changed


def _format_level_delta(
    level: str,
    metrics: Optional[Dict[str, Any]],
    baseline: Optional[Dict[str, Any]],
) -> str:
    if not metrics or not baseline:
        return "—"

    base_lvl = baseline.get(level.lower())
    if not isinstance(base_lvl, dict):
        return "—"

    if level == "L1":
        parts: List[str] = []
        cur_files = metrics.get("lua_files_checked")
        base_files = base_lvl.get("lua_files_checked")
        if isinstance(cur_files, int) and isinstance(base_files, int) and cur_files != base_files:
            parts.append(f"{_fmt_int_delta(cur_files - base_files)} Lua-filer")
        cur_hyg = metrics.get("luacheck_hygiene_warnings")
        base_hyg = base_lvl.get("luacheck_hygiene_warnings")
        if isinstance(cur_hyg, int) and isinstance(base_hyg, int):
            d_hyg = cur_hyg - base_hyg
            if d_hyg != 0:
                parts.append(f"{_fmt_int_delta(d_hyg)} varn.")
        return ", ".join(parts) if parts else "Oförändrat"

    if level == "L2":
        cur_lua = int(metrics.get("lua_passed", 0))
        base_lua = int(base_lvl.get("lua_passed", 0))
        cur_py = int(metrics.get("python_passed", 0))
        base_py = int(base_lvl.get("python_passed", 0))
        cur_tot = cur_lua + cur_py
        base_tot = base_lua + base_py
        d_tot = cur_tot - base_tot
        d_lua = cur_lua - base_lua
        d_py = cur_py - base_py
        cur_fail = int(metrics.get("lua_failed", 0)) + int(metrics.get("python_failed", 0))
        base_fail = int(base_lvl.get("lua_failed", 0)) + int(base_lvl.get("python_failed", 0))
        d_fail = cur_fail - base_fail

        parts = []
        if d_tot != 0 or d_lua != 0 or d_py != 0:
            sub: List[str] = []
            if d_lua != 0:
                sub.append(f"Lua {_fmt_int_delta(d_lua)}")
            if d_py != 0:
                sub.append(f"Pytest {_fmt_int_delta(d_py)}")
            detail = f" ({', '.join(sub)})" if sub else ""
            parts.append(f"{_fmt_int_delta(d_tot)} tester{detail}")
        if d_fail != 0:
            parts.append(f"{_fmt_int_delta(d_fail)} fail")
        return ", ".join(parts) if parts else "Oförändrat"

    if level == "L3":
        d_err = int(metrics.get("errors_count", 0)) - int(base_lvl.get("errors_count", 0))
        d_warn = int(metrics.get("warnings_count", 0)) - int(base_lvl.get("warnings_count", 0))
        parts = []
        if d_err != 0:
            parts.append(f"{_fmt_int_delta(d_err)} fel")
        if d_warn != 0:
            parts.append(f"{_fmt_int_delta(d_warn)} varn.")
        return ", ".join(parts) if parts else "Oförändrat"

    if level == "L4":
        cur_loc = int(metrics.get("total_loc", 0))
        base_loc = int(base_lvl.get("total_loc", 0))
        d_loc = cur_loc - base_loc
        _, changed_mods = _compute_module_deltas(metrics.get("modules") or [], base_lvl.get("modules") or [])
        if d_loc == 0 and not changed_mods:
            return "Oförändrat"
        loc_str = f"{_fmt_int_delta(d_loc)} LOC"
        if changed_mods:
            domain_totals: Dict[str, int] = {}
            for item in changed_mods:
                dom = str(item["domain"])
                domain_totals[dom] = domain_totals.get(dom, 0) + int(item["delta"])
            dom_parts = [f"`{dom}` {_fmt_int_delta(val)}" for dom, val in sorted(domain_totals.items()) if val != 0]
            mod_label = "modul" if len(changed_mods) == 1 else "moduler"
            extra = f" ({len(changed_mods)} {mod_label}" + (f": {', '.join(dom_parts)}" if dom_parts else "") + ")"
            return loc_str + extra
        return loc_str

    if level == "L5":
        parts = []
        cur_mcp = metrics.get("mcp") or {}
        base_mcp = base_lvl.get("mcp") or {}
        cur_parse = cur_mcp.get("parse_ms")
        base_parse = base_mcp.get("parse_ms")
        if isinstance(cur_parse, (int, float)) and isinstance(base_parse, (int, float)):
            parts.append(f"MCP {_fmt_float_delta(float(cur_parse) - float(base_parse), 2, ' ms')}")
        cur_lua = metrics.get("lua_benchmarks") or []
        base_lua = base_lvl.get("lua_benchmarks") or []
        if cur_lua and base_lua:
            cur_max = max(float(b.get("ms", 0.0)) for b in cur_lua)
            base_max = max(float(b.get("ms", 0.0)) for b in base_lua)
            parts.append(f"Lua max {_fmt_float_delta(cur_max - base_max, 1, ' ms')}")
        return ", ".join(parts) if parts else "—"

    return "—"


def _build_mermaid_diagram(results: Dict[str, str]) -> str:
    def style_for(res: str) -> str:
        if res == "success":
            return "fill:#1f6f3d,stroke:#3fb950,color:#ffffff"
        if res == "skipped":
            return "fill:#30363d,stroke:#8b949e,color:#c9d1d9"
        return "fill:#8b1e24,stroke:#f85149,color:#ffffff"

    all_ok = all(results.get(lvl) == "success" for lvl, _, _ in LEVEL_META)
    summary_res = "success" if all_ok else "failure"

    lines = [
        "```mermaid",
        "flowchart LR",
        f'    L1["L1: Statisk analys<br/>{_status_icon(results["L1"])}"]',
        f'    L2["L2: Tester<br/>{_status_icon(results["L2"])}"]',
        f'    L3["L3: Säkerhet & Taint<br/>{_status_icon(results["L3"])}"]',
        f'    L4["L4: Arkitektur<br/>{_status_icon(results["L4"])}"]',
        f'    L5["L5: Prestanda<br/>{_status_icon(results["L5"])}"]',
        f'    SUM["Sammanfattning<br/>{_status_icon(summary_res)}"]',
        "    L1 --> L2 --> SUM",
        "    L1 --> L3 --> SUM",
        "    L1 --> L4 --> SUM",
        "    L1 --> L5 --> SUM",
        f"    style L1 {style_for(results['L1'])}",
        f"    style L2 {style_for(results['L2'])}",
        f"    style L3 {style_for(results['L3'])}",
        f"    style L4 {style_for(results['L4'])}",
        f"    style L5 {style_for(results['L5'])}",
        f"    style SUM {style_for(summary_res)}",
        "```",
    ]
    return "\n".join(lines)


def _render_details_sections(
    level_metrics: Dict[str, Optional[Dict[str, Any]]],
    perf_regression: Optional[Dict[str, Any]] = None,
    packaging: Optional[Dict[str, Any]] = None,
    baseline: Optional[Dict[str, Any]] = None,
) -> List[str]:
    sections: List[str] = []

    l4 = level_metrics.get("L4")
    base_l4 = baseline.get("l4") if isinstance(baseline, dict) else None
    has_l4_baseline = isinstance(base_l4, dict) and bool(base_l4.get("modules"))

    if l4 and l4.get("modules"):
        per_mod_delta: Dict[str, Dict[str, Any]] = {}
        changed_mods: List[Dict[str, Any]] = []
        if has_l4_baseline:
            per_mod_delta, changed_mods = _compute_module_deltas(l4["modules"], base_l4.get("modules") or [])

        if changed_mods:
            c_lines = [
                "<details>",
                f"<summary><b>L4: Moduldelta mot <code>main</code> ({len(changed_mods)} ändrade moduler)</b></summary>",
                "",
                "| Lager | Modul | `main` LOC | PR LOC | Delta |",
                "| :--- | :--- | ---: | ---: | ---: |",
            ]
            for item in changed_mods:
                base_str = "—" if item["base_loc"] is None else str(item["base_loc"])
                pr_str = "—" if item["kind"] == "removed" else str(item["loc"])
                if item["kind"] == "added":
                    delta_str = f"🆕 `+{item['loc']}`"
                elif item["kind"] == "removed":
                    delta_str = f"🗑️ `-{item['base_loc']}`"
                else:
                    delta_str = f"`{_fmt_int_delta(int(item['delta']))}`"
                c_lines.append(f"| `{item['domain']}` | `{item['name']}` | {base_str} | {pr_str} | {delta_str} |")
            c_lines.extend(["", "</details>"])
            sections.append("\n".join(c_lines))

        warn_t = int(l4.get("warn_loc_threshold", 1000))
        max_c = int(l4.get("max_loc_ceiling", 1500))
        if has_l4_baseline:
            lines = [
                "<details>",
                f"<summary><b>L4: Modulstorlekar (LOC mot varning {warn_t} / tak {max_c})</b></summary>",
                "",
                "| Modul | LOC | Delta | Funktioner | Andel av tak | Status |",
                "| :--- | ---: | ---: | ---: | :--- | :--- |",
            ]
        else:
            lines = [
                "<details>",
                f"<summary><b>L4: Modulstorlekar (LOC mot varning {warn_t} / tak {max_c})</b></summary>",
                "",
                "| Modul | LOC | Funktioner | Andel av tak | Status |",
                "| :--- | ---: | ---: | :--- | :--- |",
            ]
        for mod in sorted(l4["modules"], key=lambda m: int(m.get("loc", 0)), reverse=True):
            loc = int(mod.get("loc", 0))
            fns = int(mod.get("functions", 0))
            st = str(mod.get("status", "OK"))
            badge = "✅ OK" if st == "OK" else ("⚠️ WARN" if st == "WARN" else "❌ FAIL")
            pct = int(round((loc / max_c) * 100)) if max_c > 0 else 0
            bar = _progress_bar(loc, max_c, width=10)
            if has_l4_baseline:
                d_info = per_mod_delta.get(str(mod["name"]))
                if not d_info:
                    d_col = "—"
                elif d_info["kind"] == "added":
                    d_col = f"🆕 `+{loc}`"
                else:
                    d_col = _fmt_int_delta(int(d_info["delta"]))
                lines.append(f"| `{mod['name']}` | {loc} | {d_col} | {fns} | `{bar}` {pct}% | {badge} |")
            else:
                lines.append(f"| `{mod['name']}` | {loc} | {fns} | `{bar}` {pct}% | {badge} |")
        lines.extend(["", "</details>"])
        sections.append("\n".join(lines))

    l5 = level_metrics.get("L5")
    base_l5 = baseline.get("l5") if isinstance(baseline, dict) else None
    has_l5_baseline = isinstance(base_l5, dict) and bool(base_l5.get("lua_benchmarks") or base_l5.get("mcp"))

    if l5:
        lua_benches = l5.get("lua_benchmarks") or []
        mcp_data = l5.get("mcp") or {}
        base_lua_map = {
            str(b.get("name", "")): b for b in ((base_l5 or {}).get("lua_benchmarks") or []) if isinstance(b, dict)
        }
        base_mcp = (base_l5 or {}).get("mcp") or {}

        if lua_benches or mcp_data:
            if has_l5_baseline:
                lines = [
                    "<details>",
                    "<summary><b>L5: Prestanda- & minnesbenchmarks (Lua 5.1 & Python MCP)</b></summary>",
                    "",
                    "| Benchmark | Tid | Δ Tid | Budget | Minne | Δ Minne | Minnesbudget | Status |",
                    "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |",
                ]
            else:
                lines = [
                    "<details>",
                    "<summary><b>L5: Prestanda- & minnesbenchmarks (Lua 5.1 & Python MCP)</b></summary>",
                    "",
                    "| Benchmark | Tid | Budget | Minne | Minnesbudget | Status |",
                    "| :--- | ---: | ---: | ---: | ---: | :--- |",
                ]
            for b in lua_benches:
                ok_str = "✅ Pass" if b.get("ok") else "❌ Fail"
                if has_l5_baseline:
                    base_b = base_lua_map.get(str(b.get("name", "")))
                    d_ms = (
                        _fmt_float_delta(float(b["ms"]) - float(base_b["ms"]), 2, " ms")
                        if base_b and isinstance(base_b.get("ms"), (int, float))
                        else "—"
                    )
                    d_kb = (
                        _fmt_float_delta(float(b["mem_kb"]) - float(base_b["mem_kb"]), 1, " KB")
                        if base_b and isinstance(base_b.get("mem_kb"), (int, float))
                        else "—"
                    )
                    lines.append(
                        f"| {b['name']} | {float(b['ms']):.2f} ms | {d_ms} | <= {b['budget_ms']} ms "
                        f"| {float(b['mem_kb']):.1f} KB | {d_kb} | <= {b['budget_kb']} KB | {ok_str} |"
                    )
                else:
                    lines.append(
                        f"| {b['name']} | {float(b['ms']):.2f} ms | <= {b['budget_ms']} ms "
                        f"| {float(b['mem_kb']):.1f} KB | <= {b['budget_kb']} KB | {ok_str} |"
                    )
            if mcp_data:
                p_ok = "✅ Pass" if mcp_data.get("parse_ok") else "❌ Fail"
                t_ok = "✅ Pass" if mcp_data.get("tool_ok") else "❌ Fail"
                payload_kb = float(mcp_data.get("payload_kb", 0.0))
                if has_l5_baseline:
                    d_parse = (
                        _fmt_float_delta(float(mcp_data.get("parse_ms", 0.0)) - float(base_mcp["parse_ms"]), 2, " ms")
                        if isinstance(base_mcp.get("parse_ms"), (int, float))
                        else "—"
                    )
                    d_mem = (
                        _fmt_float_delta(float(mcp_data.get("peak_mem_mb", 0.0)) - float(base_mcp["peak_mem_mb"]), 2, " MB")
                        if isinstance(base_mcp.get("peak_mem_mb"), (int, float))
                        else "—"
                    )
                    d_tool = (
                        _fmt_float_delta(float(mcp_data.get("tool_avg_ms", 0.0)) - float(base_mcp["tool_avg_ms"]), 2, " ms")
                        if isinstance(base_mcp.get("tool_avg_ms"), (int, float))
                        else "—"
                    )
                    lines.append(
                        f"| MCP extract+parse (~{payload_kb:.0f} KB SV) | {float(mcp_data.get('parse_ms', 0.0)):.2f} ms "
                        f"| {d_parse} | <= {float(mcp_data.get('parse_budget_ms', 100.0)):.0f} ms "
                        f"| {float(mcp_data.get('peak_mem_mb', 0.0)):.2f} MB | {d_mem} "
                        f"| <= {float(mcp_data.get('mem_budget_mb', 32.0)):.0f} MB | {p_ok} |"
                    )
                    lines.append(
                        f"| MCP 9-tool sweep (snitt/verktyg) | {float(mcp_data.get('tool_avg_ms', 0.0)):.2f} ms "
                        f"| {d_tool} | <= {float(mcp_data.get('tool_budget_ms', 100.0)):.0f} ms "
                        f"| — (totalt {float(mcp_data.get('tool_sweep_ms', 0.0)):.2f} ms) | — | — | {t_ok} |"
                    )
                else:
                    lines.append(
                        f"| MCP extract+parse (~{payload_kb:.0f} KB SV) | {float(mcp_data.get('parse_ms', 0.0)):.2f} ms "
                        f"| <= {float(mcp_data.get('parse_budget_ms', 100.0)):.0f} ms "
                        f"| {float(mcp_data.get('peak_mem_mb', 0.0)):.2f} MB "
                        f"| <= {float(mcp_data.get('mem_budget_mb', 32.0)):.0f} MB | {p_ok} |"
                    )
                    lines.append(
                        f"| MCP 9-tool sweep (snitt/verktyg) | {float(mcp_data.get('tool_avg_ms', 0.0)):.2f} ms "
                        f"| <= {float(mcp_data.get('tool_budget_ms', 100.0)):.0f} ms "
                        f"| — (totalt {float(mcp_data.get('tool_sweep_ms', 0.0)):.2f} ms) | — | {t_ok} |"
                    )
            lines.extend(["", "</details>"])
            sections.append("\n".join(lines))

    if perf_regression and perf_regression.get("available") and perf_regression.get("comparisons"):
        reg_cnt = int(perf_regression.get("regressions_count", len(perf_regression.get("regressions") or [])))
        base_runs = int(perf_regression.get("baseline_runs", 0))
        reg_tag = f"⚠️ {reg_cnt} regression(er)" if reg_cnt > 0 else "✅ Inga regressioner"
        lines = [
            "<details>",
            f"<summary><b>L5: Historisk baslinjejämförelse ({base_runs} körningar på main — {reg_tag})</b></summary>",
            "",
            "| Mätvärde | Nu | Baslinje (median) | Delta | Tröskel | Status |",
            "| :--- | ---: | ---: | ---: | ---: | :--- |",
        ]
        for cmp_row in perf_regression["comparisons"]:
            unit = cmp_row.get("unit", "")
            pct = cmp_row.get("pct_change")
            pct_str = f" ({pct:+.1f}%)" if isinstance(pct, (int, float)) else ""
            st = str(cmp_row.get("status", "ok"))
            st_badge = "⚠️ Regression" if st == "regression" else ("🚀 Förbättrad" if st == "improved" else "✅ OK")
            lines.append(
                f"| {cmp_row['label']} | {float(cmp_row['current']):.2f} {unit} "
                f"| {float(cmp_row['baseline_median']):.2f} {unit} "
                f"| {float(cmp_row['delta']):+.2f} {unit}{pct_str} "
                f"| <= {float(cmp_row['threshold']):.2f} {unit} | {st_badge} |"
            )
        lines.extend(["", "</details>"])
        sections.append("\n".join(lines))

    if packaging:
        pkg_ok = bool(packaging.get("passed"))
        pkg_badge = "✅ Pass" if pkg_ok else "❌ Fail"
        lines = [
            "<details>",
            f"<summary><b>Post-merge: Paketerings-torrkörning (.pkgmeta / .zip — {pkg_badge})</b></summary>",
            "",
            f"- **Paketnamn:** `{packaging.get('package_as') or 'ForeverQuestXP'}`",
            f"- **Lua-filer i `.zip`:** {packaging.get('zip_lua_packaged', 0)}/{packaging.get('toc_lua_expected', 0)} (totalt {packaging.get('zip_total_files', 0)} filer)",
            f"- **Arkivstorlek:** {float(packaging.get('zip_size_kb', 0.0)):.1f} KB (okomprimerat {float(packaging.get('uncompressed_kb', 0.0)):.1f} KB)",
            f"- **Läckta utvecklingsfiler:** {len(packaging.get('leaked_files') or [])}",
            "",
            "</details>",
        ]
        sections.append("\n".join(lines))

    all_errors: List[str] = []
    all_warnings: List[str] = []
    for lvl in ("L3", "L4", "L5"):
        data = level_metrics.get(lvl)
        if not data:
            continue
        for err in data.get("errors") or []:
            all_errors.append(f"**{lvl}**: `{err}`")
        for warn in data.get("warnings") or []:
            all_warnings.append(f"**{lvl}**: `{warn}`")

    if perf_regression:
        for warn in perf_regression.get("warnings") or []:
            all_warnings.append(f"**L5-Baslinje**: `{warn}`")
    if packaging:
        for err in packaging.get("errors") or []:
            all_errors.append(f"**Paketering**: `{err}`")
        for warn in packaging.get("warnings") or []:
            all_warnings.append(f"**Paketering**: `{warn}`")

    if all_errors or all_warnings:
        lines = [
            "<details>",
            f"<summary><b>Varningar & fel ({len(all_errors)} fel, {len(all_warnings)} varningar)</b></summary>",
            "",
        ]
        if all_errors:
            lines.append("**Fel:**")
            for item in all_errors:
                lines.append(f"- ❌ {item}")
            lines.append("")
        if all_warnings:
            lines.append("**Rådgivande varningar:**")
            for item in all_warnings:
                lines.append(f"- ⚠️ {item}")
        lines.extend(["", "</details>"])
        sections.append("\n".join(lines))

    return sections


def _dashboard_url(repo: str) -> str:
    if "/" in repo:
        owner, name = repo.split("/", 1)
        return f"https://{owner}.github.io/{name}/"
    return ""


def render_markdown_report(
    results: Dict[str, str],
    level_metrics: Dict[str, Optional[Dict[str, Any]]],
    meta: Dict[str, Any],
    *,
    include_mermaid: bool,
    include_marker: bool,
    perf_regression: Optional[Dict[str, Any]] = None,
    packaging: Optional[Dict[str, Any]] = None,
    baseline: Optional[Dict[str, Any]] = None,
) -> str:
    passed_count = sum(1 for lvl, _, _ in LEVEL_META if results.get(lvl) == "success")
    total_levels = len(LEVEL_META)
    overall_icon = "✅" if passed_count == total_levels else "❌"

    repo = str(meta.get("repo") or "capathida/ForeverQuestXP")
    sha = str(meta.get("sha") or "")
    short = _short_sha(sha)
    ref_name = str(meta.get("ref_name") or "")
    run_id = str(meta.get("run_id") or "")
    event_name = str(meta.get("event_name") or "")

    commit_link = f"[`{short}`](https://github.com/{repo}/commit/{sha})" if sha else f"`{short}`"
    run_link = (
        f"[Workflow-körning #{meta.get('run_number') or run_id}](https://github.com/{repo}/actions/runs/{run_id})"
        if run_id
        else ""
    )
    dash_url = _dashboard_url(repo)

    lines: List[str] = []
    if include_marker:
        lines.append(PR_COMMENT_MARKER)

    lines.append(f"## {overall_icon} ForeverQuestXP — Flerstegsverifiering ({passed_count}/{total_levels} Pass)")
    lines.append("")

    context_parts = [f"Commit: {commit_link}"]
    if ref_name:
        context_parts.append(f"Branch: `{ref_name}`")
    if event_name:
        if event_name == "pull_request":
            phase = "Pre-merge (PR)"
        elif event_name == "push":
            phase = "Post-merge (`main`)"
        elif event_name == "schedule":
            phase = "Schemalagd (`main`)"
        else:
            phase = event_name
        context_parts.append(f"Läge: **{phase}**")
    if baseline:
        base_sha = str(baseline.get("sha") or "")
        base_short = str(baseline.get("short_sha") or _short_sha(base_sha))
        if base_sha:
            base_link = f"[`{base_short}`](https://github.com/{repo}/commit/{base_sha})"
        else:
            base_link = f"`{base_short}`"
        context_parts.append(f"Baslinje (`main`): {base_link}")
    if run_link:
        context_parts.append(run_link)
    if dash_url:
        context_parts.append(f"[CI-dashboard]({dash_url})")
    lines.append(" · ".join(context_parts))
    lines.append("")

    if include_mermaid:
        lines.append(_build_mermaid_diagram(results))
        lines.append("")

    if baseline:
        lines.extend(
            [
                "| Nivå | Kontroll | Resultat | Mätvärden | Delta mot `main` |",
                "| :--- | :--- | :--- | :--- | :--- |",
            ]
        )
        for lvl, title, subtitle in LEVEL_META:
            res_str = _status_icon(results[lvl])
            highlights = _format_level_highlights(lvl, level_metrics.get(lvl))
            delta_str = _format_level_delta(lvl, level_metrics.get(lvl), baseline)
            lines.append(f"| **{lvl}** | {title} ({subtitle}) | {res_str} | {highlights} | {delta_str} |")
    else:
        lines.extend(
            [
                "| Nivå | Kontroll | Resultat | Mätvärden |",
                "| :--- | :--- | :--- | :--- |",
            ]
        )
        for lvl, title, subtitle in LEVEL_META:
            res_str = _status_icon(results[lvl])
            highlights = _format_level_highlights(lvl, level_metrics.get(lvl))
            lines.append(f"| **{lvl}** | {title} ({subtitle}) | {res_str} | {highlights} |")

    details = _render_details_sections(
        level_metrics,
        perf_regression=perf_regression,
        packaging=packaging,
        baseline=baseline,
    )
    if details:
        lines.append("")
        lines.append("\n\n".join(details))

    lines.append("")
    return "\n".join(lines)


def build_history_entry(
    results: Dict[str, str],
    level_metrics: Dict[str, Optional[Dict[str, Any]]],
    meta: Dict[str, Any],
    *,
    perf_regression: Optional[Dict[str, Any]] = None,
    packaging: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    l1 = level_metrics.get("L1") or {}
    l2 = level_metrics.get("L2") or {}
    l3 = level_metrics.get("L3") or {}
    l4 = level_metrics.get("L4") or {}
    l5 = level_metrics.get("L5") or {}

    passed_levels = sum(1 for lvl, _, _ in LEVEL_META if results.get(lvl) == "success")
    lua_passed = int(l2.get("lua_passed", 0))
    lua_failed = int(l2.get("lua_failed", 0))
    py_passed = int(l2.get("python_passed", 0))
    py_failed = int(l2.get("python_failed", 0))
    py_cov = l2.get("python_coverage_pct")

    perf_reg_summary: Optional[Dict[str, Any]] = None
    if perf_regression and perf_regression.get("available"):
        perf_reg_summary = {
            "baseline_runs": int(perf_regression.get("baseline_runs", 0)),
            "regressions_count": int(perf_regression.get("regressions_count", len(perf_regression.get("regressions") or []))),
            "improvements_count": int(
                perf_regression.get("improvements_count", len(perf_regression.get("improvements") or []))
            ),
            "warnings": perf_regression.get("warnings") or [],
        }

    pkg_summary: Optional[Dict[str, Any]] = None
    if packaging:
        pkg_summary = {
            "passed": bool(packaging.get("passed")),
            "zip_lua_packaged": int(packaging.get("zip_lua_packaged", 0)),
            "toc_lua_expected": int(packaging.get("toc_lua_expected", 0)),
            "zip_total_files": int(packaging.get("zip_total_files", 0)),
            "zip_size_kb": float(packaging.get("zip_size_kb", 0.0)),
            "leaked_count": len(packaging.get("leaked_files") or []),
        }

    entry: Dict[str, Any] = {
        "timestamp": meta["timestamp"],
        "repo": meta["repo"],
        "sha": meta["sha"],
        "short_sha": _short_sha(str(meta["sha"])),
        "ref_name": meta["ref_name"],
        "event_name": meta["event_name"],
        "run_id": meta["run_id"],
        "run_number": meta["run_number"],
        "commit_message": meta["commit_message"],
        "version": l4.get("version") or "",
        "passed_levels": passed_levels,
        "total_levels": len(LEVEL_META),
        "all_passed": passed_levels == len(LEVEL_META),
        "levels": dict(results),
        "l1": {
            "lua_files_checked": int(l1.get("lua_files_checked", 0)),
            "luacheck_hygiene_warnings": l1.get("luacheck_hygiene_warnings"),
            "luacheck_new_blocking": l1.get("luacheck_new_blocking"),
            "luac_ok": l1.get("luac_ok"),
            "luacheck_critical_ok": l1.get("luacheck_critical_ok"),
            "ruff_ok": l1.get("ruff_ok"),
        },
        "l2": {
            "lua_passed": lua_passed,
            "lua_failed": lua_failed,
            "python_passed": py_passed,
            "python_failed": py_failed,
            "python_coverage_pct": round(float(py_cov), 1) if isinstance(py_cov, (int, float)) else None,
            "total_passed": lua_passed + py_passed,
            "total_failed": lua_failed + py_failed,
        },
        "l3": {
            "files_scanned": int(l3.get("files_scanned", 0)),
            "errors_count": int(l3.get("errors_count", 0)),
            "warnings_count": int(l3.get("warnings_count", 0)),
            "warnings": l3.get("warnings") or [],
            "errors": l3.get("errors") or [],
        },
        "l4": {
            "total_loc": int(l4.get("total_loc", 0)),
            "max_loc": int(l4.get("max_loc", 0)),
            "max_loc_module": str(l4.get("max_loc_module", "")),
            "warn_loc_threshold": int(l4.get("warn_loc_threshold", 1000)),
            "max_loc_ceiling": int(l4.get("max_loc_ceiling", 1500)),
            "modules": l4.get("modules") or [],
            "errors_count": int(l4.get("errors_count", 0)),
            "warnings_count": int(l4.get("warnings_count", 0)),
            "warnings": l4.get("warnings") or [],
            "errors": l4.get("errors") or [],
        },
        "l5": {
            "lua_benchmarks": l5.get("lua_benchmarks") or [],
            "mcp": l5.get("mcp") or {},
            "perf_regression": perf_reg_summary,
            "errors_count": int(l5.get("errors_count", 0)),
            "warnings_count": int(l5.get("warnings_count", 0)),
            "warnings": l5.get("warnings") or [],
            "errors": l5.get("errors") or [],
        },
    }
    if pkg_summary is not None:
        entry["packaging"] = pkg_summary
    return entry


def _merge_history(existing: List[Dict[str, Any]], entry: Dict[str, Any]) -> List[Dict[str, Any]]:
    run_id = str(entry.get("run_id") or "")
    filtered: List[Dict[str, Any]] = []
    for item in existing:
        if not isinstance(item, dict):
            continue
        if run_id and str(item.get("run_id") or "") == run_id:
            continue
        filtered.append(item)
    filtered.append(entry)
    return filtered[-MAX_HISTORY_ENTRIES:]


def _write_badges(badges_dir: Path, latest: Dict[str, Any]) -> None:
    badges_dir.mkdir(parents=True, exist_ok=True)

    passed_levels = int(latest.get("passed_levels", 0))
    total_levels = int(latest.get("total_levels", 5))
    status_badge = {
        "schemaVersion": 1,
        "label": "Verify L1-L5",
        "message": f"{passed_levels}/{total_levels} Pass",
        "color": "2ea043" if passed_levels == total_levels else "f85149",
    }

    l2 = latest.get("l2") or {}
    t_pass = int(l2.get("total_passed", 0))
    t_fail = int(l2.get("total_failed", 0))
    tests_badge = {
        "schemaVersion": 1,
        "label": "Tests",
        "message": f"{t_pass} passing" if t_fail == 0 else f"{t_pass} pass / {t_fail} fail",
        "color": "2ea043" if t_fail == 0 and t_pass > 0 else "f85149",
    }

    cov = l2.get("python_coverage_pct")
    if isinstance(cov, (int, float)):
        cov_color = "2ea043" if cov >= 80.0 else ("d29922" if cov >= 60.0 else "db6d28")
        cov_msg = f"{float(cov):.1f}%"
    else:
        cov_color = "8b949e"
        cov_msg = "n/a"
    coverage_badge = {
        "schemaVersion": 1,
        "label": "MCP Coverage",
        "message": cov_msg,
        "color": cov_color,
    }

    l1 = latest.get("l1") or {}
    hygiene = l1.get("luacheck_hygiene_warnings")
    if isinstance(hygiene, int):
        h_color = "2ea043" if hygiene == 0 else ("d29922" if hygiene <= 60 else "db6d28")
        h_msg = f"{hygiene} warnings"
    else:
        h_color = "8b949e"
        h_msg = "n/a"
    hygiene_badge = {
        "schemaVersion": 1,
        "label": "Luacheck Hygiene",
        "message": h_msg,
        "color": h_color,
    }

    mcp_data = (latest.get("l5") or {}).get("mcp") or {}
    parse_ms = mcp_data.get("parse_ms")
    parse_budget = float(mcp_data.get("parse_budget_ms", 100.0))
    if isinstance(parse_ms, (int, float)):
        p_color = "2ea043" if parse_ms <= parse_budget * 0.5 else ("d29922" if parse_ms <= parse_budget else "f85149")
        p_msg = f"{parse_ms:.1f} ms"
    else:
        p_color = "8b949e"
        p_msg = "n/a"
    perf_badge = {
        "schemaVersion": 1,
        "label": "MCP Parse",
        "message": p_msg,
        "color": p_color,
    }

    pkg = latest.get("packaging") or {}
    if pkg:
        pkg_ok = bool(pkg.get("passed"))
        pkg_badge = {
            "schemaVersion": 1,
            "label": "Package Dry-Run",
            "message": f"{pkg.get('zip_lua_packaged', 0)} Lua · {float(pkg.get('zip_size_kb', 0.0)):.0f} KB"
            if pkg_ok
            else "failed",
            "color": "2ea043" if pkg_ok else "f85149",
        }
    else:
        pkg_badge = {
            "schemaVersion": 1,
            "label": "Package Dry-Run",
            "message": "n/a",
            "color": "8b949e",
        }

    for filename, payload in [
        ("status.json", status_badge),
        ("tests.json", tests_badge),
        ("coverage.json", coverage_badge),
        ("hygiene.json", hygiene_badge),
        ("mcp-perf.json", perf_badge),
        ("packaging.json", pkg_badge),
    ]:
        (badges_dir / filename).write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


DASHBOARD_HTML_TEMPLATE = """<!DOCTYPE html>
<html lang="sv">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>ForeverQuestXP — CI &amp; Quality Dashboard</title>
  <style>
    :root {
      --bg: #0d1117;
      --surface: #161b22;
      --surface-2: #1c222b;
      --border: #30363d;
      --text: #e6edf3;
      --muted: #8b949e;
      --green: #3fb950;
      --green-bg: rgba(46, 160, 67, 0.16);
      --yellow: #d29922;
      --yellow-bg: rgba(210, 153, 34, 0.16);
      --red: #f85149;
      --red-bg: rgba(248, 81, 73, 0.16);
      --cyan: #4cc9f0;
      --gold: #f4a261;
      --purple: #9b5de5;
      --teal: #2a9d8f;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.5;
    }
    a { color: var(--cyan); text-decoration: none; }
    a:hover { text-decoration: underline; }
    .container { max-width: 1180px; margin: 0 auto; padding: 28px 20px 60px; }
    header {
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      align-items: center;
      gap: 16px;
      padding-bottom: 20px;
      border-bottom: 1px solid var(--border);
      margin-bottom: 24px;
    }
    .brand h1 { margin: 0; font-size: 1.65rem; letter-spacing: -0.01em; }
    .brand p { margin: 4px 0 0; color: var(--muted); font-size: 0.92rem; }
    .header-meta { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
    .pill {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      padding: 5px 12px;
      border-radius: 999px;
      font-size: 0.82rem;
      font-weight: 600;
      border: 1px solid var(--border);
      background: var(--surface);
    }
    .pill.pass { color: var(--green); background: var(--green-bg); border-color: rgba(63,185,80,0.4); }
    .pill.fail { color: var(--red); background: var(--red-bg); border-color: rgba(248,81,73,0.4); }
    .pill.warn { color: var(--yellow); background: var(--yellow-bg); border-color: rgba(210,153,34,0.4); }
    .pill.info { color: var(--cyan); }
    .grid-kpi {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
      gap: 14px;
      margin-bottom: 24px;
    }
    .card {
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 16px 18px;
    }
    .kpi-label { font-size: 0.78rem; text-transform: uppercase; letter-spacing: 0.05em; color: var(--muted); }
    .kpi-value { font-size: 1.65rem; font-weight: 700; margin: 6px 0 4px; }
    .kpi-sub { font-size: 0.84rem; color: var(--muted); }
    .level-strip { display: flex; gap: 6px; flex-wrap: wrap; margin-top: 8px; }
    .lvl-chip {
      font-size: 0.76rem;
      font-weight: 700;
      padding: 3px 8px;
      border-radius: 6px;
      border: 1px solid var(--border);
    }
    .lvl-chip.success { color: var(--green); background: var(--green-bg); border-color: rgba(63,185,80,0.35); }
    .lvl-chip.failure, .lvl-chip.cancelled { color: var(--red); background: var(--red-bg); border-color: rgba(248,81,73,0.35); }
    .lvl-chip.skipped, .lvl-chip.unknown { color: var(--muted); background: var(--surface-2); }
    .grid-charts {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(460px, 1fr));
      gap: 18px;
      margin-bottom: 24px;
    }
    @media (max-width: 560px) {
      .grid-charts { grid-template-columns: 1fr; }
    }
    .card h2 {
      margin: 0 0 4px;
      font-size: 1.05rem;
      display: flex;
      justify-content: space-between;
      align-items: center;
      gap: 8px;
    }
    .card-desc { margin: 0 0 14px; font-size: 0.84rem; color: var(--muted); }
    .legend { display: flex; flex-wrap: wrap; gap: 14px; margin-bottom: 10px; font-size: 0.8rem; color: var(--muted); }
    .legend-item { display: inline-flex; align-items: center; gap: 6px; }
    .swatch { width: 10px; height: 10px; border-radius: 3px; display: inline-block; }
    .chart-wrap { width: 100%; overflow-x: auto; }
    svg.chart { width: 100%; height: 220px; display: block; }
    .mod-row { margin-bottom: 11px; }
    .mod-head { display: flex; justify-content: space-between; font-size: 0.86rem; margin-bottom: 4px; }
    .mod-bar-bg {
      position: relative;
      height: 12px;
      background: var(--surface-2);
      border-radius: 999px;
      overflow: hidden;
      border: 1px solid var(--border);
    }
    .mod-bar-fill { height: 100%; border-radius: 999px; transition: width 0.3s ease; }
    .mod-marker {
      position: absolute;
      top: 0;
      bottom: 0;
      width: 2px;
      background: rgba(210, 153, 34, 0.8);
    }
    table { width: 100%; border-collapse: collapse; font-size: 0.86rem; }
    th, td { padding: 9px 10px; text-align: left; border-bottom: 1px solid var(--border); }
    th { color: var(--muted); font-weight: 600; font-size: 0.78rem; text-transform: uppercase; letter-spacing: 0.04em; }
    tr:last-child td { border-bottom: none; }
    .num { text-align: right; font-variant-numeric: tabular-nums; }
    .mono { font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace; font-size: 0.82rem; }
    .table-scroll { overflow-x: auto; }
    .stack { display: flex; flex-direction: column; gap: 18px; }
    .footer { margin-top: 28px; text-align: center; color: var(--muted); font-size: 0.82rem; }
    .tooltip {
      position: fixed;
      pointer-events: none;
      background: #0b0f14;
      border: 1px solid var(--border);
      color: var(--text);
      padding: 8px 10px;
      border-radius: 8px;
      font-size: 0.78rem;
      box-shadow: 0 8px 24px rgba(0,0,0,0.5);
      opacity: 0;
      transition: opacity 0.12s ease;
      z-index: 99;
      max-width: 260px;
    }
  </style>
</head>
<body>
  <div class="container">
    <header>
      <div class="brand">
        <h1>ForeverQuestXP — CI &amp; Quality Dashboard</h1>
        <p>Post-merge verifieringshistorik (L1–L5) på <code>main</code></p>
      </div>
      <div class="header-meta" id="header-meta"></div>
    </header>

    <section class="grid-kpi" id="kpi-grid"></section>

    <section class="grid-charts">
      <div class="card">
        <h2>L5: Prestanda över tid (ms)</h2>
        <p class="card-desc">MCP-parsning, MCP-verktygssnitt och Lua 5.1-benchmarks per merge till <code>main</code>.</p>
        <div class="legend" id="perf-legend"></div>
        <div class="chart-wrap"><svg class="chart" id="perf-chart" viewBox="0 0 540 220"></svg></div>
      </div>

      <div class="card">
        <h2>L2 Tester &amp; L1 Kodhygien</h2>
        <p class="card-desc">Antal passerade tester (Lua + Python) samt rådgivande Luacheck-varningar.</p>
        <div class="legend" id="quality-legend"></div>
        <div class="chart-wrap"><svg class="chart" id="quality-chart" viewBox="0 0 540 220"></svg></div>
      </div>
    </section>

    <div class="stack">
      <section class="grid-charts">
        <div class="card">
          <h2>L4: Modulstorlekar (LOC)</h2>
          <p class="card-desc" id="module-bars-desc">Gula linjen markerar modulariseringsmålet (1 000 LOC); full bredd = hårt tak (1 500 LOC).</p>
          <div id="module-bars"></div>
        </div>

        <div class="card">
          <h2>L5: Senaste benchmarks &amp; budget</h2>
          <p class="card-desc">Uppmätt latens och minnesanvändning från senaste körningen på <code>main</code>.</p>
          <div class="table-scroll">
            <table>
              <thead>
                <tr><th>Benchmark</th><th class="num">Tid</th><th class="num">Minne</th><th>Status</th></tr>
              </thead>
              <tbody id="bench-tbody"></tbody>
            </table>
          </div>
        </div>
      </section>

      <section class="card" id="coverage-pkg-card" style="display:none">
        <h2>Kodtäckning &amp; Paketering (Post-merge)</h2>
        <p class="card-desc">Historik för Python-testtäckning (%) och paketerad `.zip`-storlek (KB) från post-merge-kontroller.</p>
        <div class="legend" id="coverage-pkg-legend"></div>
        <div class="chart-wrap"><svg class="chart" id="coverage-pkg-chart" viewBox="0 0 540 220"></svg></div>
      </section>

      <section class="card">
        <h2>Senaste körningar på <code>main</code></h2>
        <p class="card-desc">Klicka på commit-hashen eller körningsnumret för fullständiga GitHub Actions-loggar.</p>
        <div class="table-scroll">
          <table>
            <thead>
              <tr>
                <th>Datum (UTC)</th>
                <th>Commit</th>
                <th>L1–L5</th>
                <th class="num">Tester</th>
                <th class="num">Hygiene</th>
                <th class="num">MCP parse</th>
                <th class="num">Max LOC</th>
              </tr>
            </thead>
            <tbody id="history-tbody"></tbody>
          </table>
        </div>
      </section>
    </div>

    <div class="footer" id="footer"></div>
  </div>
  <div class="tooltip" id="tooltip"></div>

  <script>
    const EMBEDDED_HISTORY = __EMBEDDED_HISTORY__;

    function esc(str) {
      return String(str ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");
    }

    function fmtDate(iso) {
      if (!iso) return "—";
      return String(iso).replace("T", " ").replace("Z", "").slice(0, 16);
    }

    function levelIcon(res) {
      if (res === "success") return "✅";
      if (res === "skipped") return "⏭️";
      return "❌";
    }

    const tooltip = document.getElementById("tooltip");
    function showTip(evt, html) {
      tooltip.innerHTML = html;
      tooltip.style.opacity = "1";
      tooltip.style.left = Math.min(window.innerWidth - 270, evt.clientX + 14) + "px";
      tooltip.style.top = Math.max(12, evt.clientY - 12) + "px";
    }
    function hideTip() {
      tooltip.style.opacity = "0";
    }

    function renderLineChart(svgId, legendId, history, seriesList, unit) {
      const svg = document.getElementById(svgId);
      const legend = document.getElementById(legendId);
      legend.innerHTML = seriesList
        .map(s => `<span class="legend-item"><span class="swatch" style="background:${s.color}"></span>${esc(s.label)}</span>`)
        .join("");

      const W = 540, H = 220;
      const pad = { top: 16, right: 18, bottom: 28, left: 46 };
      const plotW = W - pad.left - pad.right;
      const plotH = H - pad.top - pad.bottom;

      const vals = [];
      for (const s of seriesList) {
        for (const row of history) {
          const v = s.get(row);
          if (typeof v === "number" && !Number.isNaN(v)) vals.push(v);
        }
      }
      if (!vals.length) {
        svg.innerHTML = `<text x="${W/2}" y="${H/2}" fill="#8b949e" text-anchor="middle" font-size="13">Ingen mätdata ännu</text>`;
        return;
      }

      const maxVal = Math.max(1, ...vals) * 1.15;
      const xFor = (i) => history.length === 1 ? pad.left + plotW / 2 : pad.left + (i / (history.length - 1)) * plotW;
      const yFor = (v) => pad.top + plotH - (v / maxVal) * plotH;

      let out = "";
      for (let t = 0; t <= 4; t++) {
        const y = pad.top + (t / 4) * plotH;
        const labelVal = maxVal * (1 - t / 4);
        const label = labelVal >= 10 ? Math.round(labelVal) : labelVal.toFixed(1);
        out += `<line x1="${pad.left}" y1="${y}" x2="${W - pad.right}" y2="${y}" stroke="#262c36" stroke-width="1" />`;
        out += `<text x="${pad.left - 8}" y="${y + 4}" fill="#8b949e" font-size="10" text-anchor="end">${label}${unit}</text>`;
      }

      const labelIndices = history.length <= 4
        ? history.map((_, i) => i)
        : [0, Math.floor((history.length - 1) / 2), history.length - 1];
      for (const idx of new Set(labelIndices)) {
        const x = xFor(idx);
        out += `<text x="${x}" y="${H - 8}" fill="#8b949e" font-size="10" text-anchor="middle">${esc(history[idx].short_sha)}</text>`;
      }

      seriesList.forEach((s, sIdx) => {
        const pts = [];
        history.forEach((row, i) => {
          const v = s.get(row);
          if (typeof v === "number" && !Number.isNaN(v)) {
            pts.push({ x: xFor(i), y: yFor(v), v, row });
          }
        });
        if (pts.length > 1) {
          const d = pts.map((p, idx) => `${idx === 0 ? "M" : "L"}${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(" ");
          out += `<path d="${d}" fill="none" stroke="${s.color}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round" />`;
        }
        pts.forEach((p, pIdx) => {
          out += `<circle cx="${p.x.toFixed(1)}" cy="${p.y.toFixed(1)}" r="4" fill="${s.color}" stroke="#0d1117" stroke-width="1.5" data-s="${sIdx}" data-p="${pIdx}" style="cursor:pointer" />`;
        });
      });

      svg.innerHTML = out;
      svg.querySelectorAll("circle").forEach((circle) => {
        const s = seriesList[Number(circle.dataset.s)];
        const pts = history
          .map((row) => ({ v: s.get(row), row }))
          .filter((item) => typeof item.v === "number" && !Number.isNaN(item.v));
        const item = pts[Number(circle.dataset.p)];
        if (!item) return;
        circle.addEventListener("mousemove", (evt) => {
          showTip(
            evt,
            `<strong>${esc(s.label)}</strong>: ${item.v}${esc(s.unit ?? unit)}<br/>` +
            `<span class="mono">${esc(item.row.short_sha)}</span> · ${esc(fmtDate(item.row.timestamp))}`
          );
        });
        circle.addEventListener("mouseleave", hideTip);
      });
    }

    function renderDashboard(history) {
      if (!Array.isArray(history) || !history.length) return;
      const latest = history[history.length - 1];
      const prev = history.length > 1 ? history[history.length - 2] : null;
      const repo = latest.repo || "capathida/ForeverQuestXP";
      const commitUrl = latest.sha ? `https://github.com/${repo}/commit/${latest.sha}` : "#";

      const pkg = latest.packaging || null;
      const perfReg = (latest.l5 && latest.l5.perf_regression) || null;
      const regCount = perfReg ? Number(perfReg.regressions_count || 0) : 0;

      document.getElementById("header-meta").innerHTML = `
        <span class="pill ${latest.all_passed ? "pass" : "fail"}">${latest.all_passed ? "✅" : "❌"} ${latest.passed_levels}/${latest.total_levels} Pass</span>
        ${pkg ? `<span class="pill ${pkg.passed ? "pass" : "fail"}">${pkg.passed ? "📦" : "❌"} ZIP ${esc(pkg.zip_lua_packaged)} Lua</span>` : ""}
        ${regCount > 0 ? `<span class="pill warn">⚠️ ${regCount} L5 regr.</span>` : ""}
        ${latest.version ? `<span class="pill info">v${esc(latest.version)}</span>` : ""}
        <a class="pill mono" href="${esc(commitUrl)}" target="_blank" rel="noopener">${esc(latest.short_sha)}</a>
        <a class="pill" href="https://github.com/${esc(repo)}/actions/workflows/verify.yml" target="_blank" rel="noopener">GitHub Actions ↗</a>
      `;

      const l1 = latest.l1 || {};
      const l2 = latest.l2 || {};
      const l4 = latest.l4 || {};
      const mcp = (latest.l5 && latest.l5.mcp) || {};
      const covStr = typeof l2.python_coverage_pct === "number" ? ` · MCP cov ${l2.python_coverage_pct.toFixed(1)}%` : "";
      const hygiene = l1.luacheck_hygiene_warnings;
      const prevHygiene = prev && prev.l1 ? prev.l1.luacheck_hygiene_warnings : null;
      const hygieneDelta = (typeof hygiene === "number" && typeof prevHygiene === "number")
        ? (hygiene - prevHygiene === 0 ? "oförändrat" : `${hygiene - prevHygiene > 0 ? "+" : ""}${hygiene - prevHygiene} mot föreg.`)
        : `${history.length} körningar loggade`;

      const levelChips = ["L1", "L2", "L3", "L4", "L5"].map((lvl) => {
        const res = (latest.levels && latest.levels[lvl]) || "unknown";
        return `<span class="lvl-chip ${esc(res)}">${lvl} ${levelIcon(res)}</span>`;
      }).join("");

      document.getElementById("kpi-grid").innerHTML = `
        <div class="card">
          <div class="kpi-label">Verifieringsnivåer</div>
          <div class="kpi-value">${latest.passed_levels}/${latest.total_levels}</div>
          <div class="level-strip">${levelChips}</div>
        </div>
        <div class="card">
          <div class="kpi-label">L2 Tester</div>
          <div class="kpi-value">${esc(l2.total_passed ?? 0)} pass</div>
          <div class="kpi-sub">Lua: ${esc(l2.lua_passed ?? 0)} · Pytest: ${esc(l2.python_passed ?? 0)}${esc(covStr)}${l2.total_failed ? ` · ${l2.total_failed} fail` : ""}</div>
        </div>
        <div class="card">
          <div class="kpi-label">L1 Kodhygien</div>
          <div class="kpi-value">${hygiene ?? "—"}</div>
          <div class="kpi-sub">Luacheck-varningar (${esc(hygieneDelta)})</div>
        </div>
        <div class="card">
          <div class="kpi-label">L5 MCP Parse</div>
          <div class="kpi-value">${typeof mcp.parse_ms === "number" ? mcp.parse_ms.toFixed(2) + " ms" : "—"}</div>
          <div class="kpi-sub">Minne: ${typeof mcp.peak_mem_mb === "number" ? mcp.peak_mem_mb.toFixed(2) + " MB" : "—"} (budget ${mcp.parse_budget_ms ?? 100} ms)</div>
        </div>
        <div class="card">
          <div class="kpi-label">L4 Största modul</div>
          <div class="kpi-value">${esc(l4.max_loc ?? 0)} LOC</div>
          <div class="kpi-sub">${esc(l4.max_loc_module || "—")} · Totalt ${esc(l4.total_loc ?? 0)} LOC</div>
        </div>
      `;

      renderLineChart(
        "perf-chart",
        "perf-legend",
        history,
        [
          { label: "MCP parse", color: "#4cc9f0", unit: " ms", get: (r) => r.l5?.mcp?.parse_ms },
          { label: "MCP tool avg", color: "#9b5de5", unit: " ms", get: (r) => r.l5?.mcp?.tool_avg_ms },
          { label: "Lua XP 50k", color: "#f4a261", unit: " ms", get: (r) => r.l5?.lua_benchmarks?.[0]?.ms },
          { label: "Lua HUD 5k", color: "#3fb950", unit: " ms", get: (r) => r.l5?.lua_benchmarks?.[2]?.ms },
        ],
        "ms"
      );

      renderLineChart(
        "quality-chart",
        "quality-legend",
        history,
        [
          { label: "Passerade tester (L2)", color: "#3fb950", unit: " st", get: (r) => r.l2?.total_passed },
          { label: "Luacheck-varningar (L1)", color: "#d29922", unit: " st", get: (r) => r.l1?.luacheck_hygiene_warnings },
        ],
        ""
      );

      const modules = [...(l4.modules || [])].sort((a, b) => (b.loc || 0) - (a.loc || 0));
      const warnT = l4.warn_loc_threshold || 1000;
      const maxC = l4.max_loc_ceiling || 1500;
      const warnPct = Math.min(100, (warnT / maxC) * 100);
      const modDescEl = document.getElementById("module-bars-desc");
      if (modDescEl) {
        modDescEl.textContent =
          `Gula linjen markerar modulariseringsmålet (${warnT.toLocaleString("sv-SE")} LOC); ` +
          `full bredd = hårt tak (${maxC.toLocaleString("sv-SE")} LOC).`;
      }
      document.getElementById("module-bars").innerHTML = modules.length
        ? modules.map((m) => {
            const pct = Math.min(100, ((m.loc || 0) / maxC) * 100);
            const color = m.status === "FAIL" ? "var(--red)" : (m.status === "WARN" ? "var(--gold)" : "var(--teal)");
            return `
              <div class="mod-row">
                <div class="mod-head">
                  <span class="mono">${esc(m.name)}</span>
                  <span><strong>${esc(m.loc)}</strong> LOC · ${esc(m.functions)} fn</span>
                </div>
                <div class="mod-bar-bg">
                  <div class="mod-bar-fill" style="width:${pct.toFixed(1)}%;background:${color}"></div>
                  <div class="mod-marker" style="left:${warnPct.toFixed(1)}%" title="Varningsgräns ${warnT} LOC"></div>
                </div>
              </div>
            `;
          }).join("")
        : `<p class="card-desc">Inga moduler rapporterade.</p>`;

      const hasCov = history.some((r) => typeof r.l2?.python_coverage_pct === "number");
      const hasPkg = history.some((r) => typeof r.packaging?.zip_size_kb === "number");
      const covPkgCard = document.getElementById("coverage-pkg-card");
      if (covPkgCard && (hasCov || hasPkg)) {
        covPkgCard.style.display = "block";
        const extraSeries = [];
        if (hasCov) {
          extraSeries.push({ label: "Python-täckning (%)", color: "#3fb950", unit: "%", get: (r) => r.l2?.python_coverage_pct });
        }
        if (hasPkg) {
          extraSeries.push({ label: "Addon .zip-storlek (KB)", color: "#4cc9f0", unit: " KB", get: (r) => r.packaging?.zip_size_kb });
        }
        renderLineChart("coverage-pkg-chart", "coverage-pkg-legend", history, extraSeries, hasCov && !hasPkg ? "%" : "");
      }

      const benchRows = [];
      for (const b of (latest.l5?.lua_benchmarks || [])) {
        benchRows.push(`
          <tr>
            <td>${esc(b.name)}</td>
            <td class="num mono">${Number(b.ms).toFixed(2)} ms</td>
            <td class="num mono">${Number(b.mem_kb).toFixed(1)} KB</td>
            <td><span class="pill ${b.ok ? "pass" : "fail"}">${b.ok ? "Pass" : "Fail"}</span></td>
          </tr>
        `);
      }
      if (typeof mcp.parse_ms === "number") {
        benchRows.push(`
          <tr>
            <td>MCP extract+parse (~${Math.round(mcp.payload_kb || 0)} KB SV)</td>
            <td class="num mono">${mcp.parse_ms.toFixed(2)} ms</td>
            <td class="num mono">${Number(mcp.peak_mem_mb || 0).toFixed(2)} MB</td>
            <td><span class="pill ${mcp.parse_ok ? "pass" : "fail"}">${mcp.parse_ok ? "Pass" : "Fail"}</span></td>
          </tr>
          <tr>
            <td>MCP 9-tool sweep (snitt)</td>
            <td class="num mono">${Number(mcp.tool_avg_ms || 0).toFixed(2)} ms</td>
            <td class="num mono">tot ${Number(mcp.tool_sweep_ms || 0).toFixed(2)} ms</td>
            <td><span class="pill ${mcp.tool_ok ? "pass" : "fail"}">${mcp.tool_ok ? "Pass" : "Fail"}</span></td>
          </tr>
        `);
      }
      document.getElementById("bench-tbody").innerHTML = benchRows.join("") || `<tr><td colspan="4">Ingen benchmark-data.</td></tr>`;

      const recent = [...history].reverse().slice(0, 25);
      document.getElementById("history-tbody").innerHTML = recent.map((row) => {
        const rRepo = row.repo || repo;
        const cHref = row.sha ? `https://github.com/${rRepo}/commit/${row.sha}` : "#";
        const rHref = row.run_id ? `https://github.com/${rRepo}/actions/runs/${row.run_id}` : "";
        const icons = ["L1", "L2", "L3", "L4", "L5"].map((l) => levelIcon(row.levels?.[l])).join(" ");
        const parseStr = typeof row.l5?.mcp?.parse_ms === "number" ? row.l5.mcp.parse_ms.toFixed(2) + " ms" : "—";
        return `
          <tr>
            <td class="mono">${esc(fmtDate(row.timestamp))}</td>
            <td>
              <a class="mono" href="${esc(cHref)}" target="_blank" rel="noopener">${esc(row.short_sha)}</a>
              ${rHref ? `· <a href="${esc(rHref)}" target="_blank" rel="noopener">#${esc(row.run_number || row.run_id)}</a>` : ""}
              ${row.commit_message ? `<div class="kpi-sub">${esc(row.commit_message.slice(0, 68))}</div>` : ""}
            </td>
            <td>${icons}</td>
            <td class="num mono">${esc(row.l2?.total_passed ?? "—")}</td>
            <td class="num mono">${esc(row.l1?.luacheck_hygiene_warnings ?? "—")}</td>
            <td class="num mono">${esc(parseStr)}</td>
            <td class="num mono">${esc(row.l4?.max_loc ?? "—")}</td>
          </tr>
        `;
      }).join("");

      document.getElementById("footer").innerHTML =
        `Senast uppdaterad ${esc(fmtDate(latest.timestamp))} UTC · Spårar ${history.length} körningar på <code>main</code> · ` +
        `<a href="./history.json">history.json</a> · <a href="./latest.json">latest.json</a>`;
    }

    renderDashboard(EMBEDDED_HISTORY);
    fetch("./history.json", { cache: "no-store" })
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => { if (Array.isArray(data) && data.length) renderDashboard(data); })
      .catch(() => {});
  </script>
</body>
</html>
"""


def write_dashboard_site(site_dir: Path, history: List[Dict[str, Any]], latest: Dict[str, Any]) -> None:
    site_dir.mkdir(parents=True, exist_ok=True)
    (site_dir / ".nojekyll").write_text("", encoding="utf-8")
    (site_dir / "history.json").write_text(json.dumps(history, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    (site_dir / "latest.json").write_text(json.dumps(latest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    _write_badges(site_dir / "badges", latest)

    embedded_json = json.dumps(history, ensure_ascii=False).replace("</", "<\\/")
    html_output = DASHBOARD_HTML_TEMPLATE.replace("__EMBEDDED_HISTORY__", embedded_json)
    (site_dir / "index.html").write_text(html_output, encoding="utf-8")


def _load_optional_artifact(metrics_dir: Path, filename: str, *nested_dirs: str) -> Optional[Dict[str, Any]]:
    candidate = metrics_dir / filename
    if candidate.exists():
        return _load_json(candidate)
    for nested_dir in nested_dirs:
        nested = metrics_dir / nested_dir / filename
        if nested.exists():
            return _load_json(nested)
    return None


def _load_history_list(history_path: Optional[Path]) -> List[Dict[str, Any]]:
    if history_path is None or not history_path.exists():
        return []
    try:
        loaded = json.loads(history_path.read_text(encoding="utf-8"))
        return loaded if isinstance(loaded, list) else []
    except (OSError, json.JSONDecodeError):
        return []


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="ForeverQuestXP Verification Report & Dashboard Generator")
    parser.add_argument("--metrics-dir", type=Path, required=True, help="Directory containing l1.json .. l5.json")
    parser.add_argument("--l1-result", default="unknown")
    parser.add_argument("--l2-result", default="unknown")
    parser.add_argument("--l3-result", default="unknown")
    parser.add_argument("--l4-result", default="unknown")
    parser.add_argument("--l5-result", default="unknown")
    parser.add_argument("--repo", default="capathida/ForeverQuestXP")
    parser.add_argument("--sha", default="")
    parser.add_argument("--ref-name", default="")
    parser.add_argument("--event-name", default="")
    parser.add_argument("--run-id", default="")
    parser.add_argument("--run-number", default="")
    parser.add_argument("--commit-message", default="")
    parser.add_argument("--timestamp", default="")
    parser.add_argument("--summary-out", type=Path, default=None, help="Output Markdown path for GitHub Job Summary")
    parser.add_argument("--pr-comment-out", type=Path, default=None, help="Output Markdown path for sticky PR comment")
    parser.add_argument("--site-out", type=Path, default=None, help="Output directory for GitHub Pages dashboard & badges")
    parser.add_argument("--history-in", type=Path, default=None, help="Optional existing history.json to append to")
    parser.add_argument(
        "--baseline-in",
        type=Path,
        default=None,
        help="Optional baseline latest.json from gh-pages for PR-vs-main delta comparison",
    )
    args = parser.parse_args(argv)

    results = {
        "L1": _normalize_result(args.l1_result),
        "L2": _normalize_result(args.l2_result),
        "L3": _normalize_result(args.l3_result),
        "L4": _normalize_result(args.l4_result),
        "L5": _normalize_result(args.l5_result),
    }

    level_metrics: Dict[str, Optional[Dict[str, Any]]] = {}
    for lvl in ("L1", "L2", "L3", "L4", "L5"):
        filename = f"{lvl.lower()}.json"
        level_metrics[lvl] = _load_optional_artifact(args.metrics_dir, filename, f"metrics-{lvl.lower()}")

    packaging_metrics = _load_optional_artifact(args.metrics_dir, "packaging.json", "metrics-packaging")
    perf_regression = _load_optional_artifact(
        args.metrics_dir,
        "l5-regression.json",
        "metrics-l5",
        "metrics-l5-regression",
    )

    history_path = args.history_in or ((args.site_out / "history.json") if args.site_out is not None else None)
    existing_history = _load_history_list(history_path)

    if perf_regression is None and existing_history and level_metrics.get("L5"):
        perf_regression = perf_regression_mod.evaluate_perf_regression(
            level_metrics.get("L5"),
            existing_history,
            exclude_run_id=str(args.run_id or ""),
        )

    baseline = _load_json(args.baseline_in) if args.baseline_in is not None else None
    if baseline and args.sha and str(baseline.get("sha") or "") == args.sha:
        # Don't show a 0-delta diff against the exact same commit on main
        baseline = None

    ts = args.timestamp or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    meta = {
        "repo": args.repo,
        "sha": args.sha,
        "ref_name": args.ref_name,
        "event_name": args.event_name,
        "run_id": args.run_id,
        "run_number": args.run_number,
        "commit_message": (args.commit_message or "").splitlines()[0].strip() if args.commit_message else "",
        "timestamp": ts,
    }

    if args.summary_out is not None:
        summary_md = render_markdown_report(
            results,
            level_metrics,
            meta,
            include_mermaid=True,
            include_marker=False,
            perf_regression=perf_regression,
            packaging=packaging_metrics,
            baseline=baseline,
        )
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        args.summary_out.write_text(summary_md, encoding="utf-8")

    if args.pr_comment_out is not None:
        pr_md = render_markdown_report(
            results,
            level_metrics,
            meta,
            include_mermaid=False,
            include_marker=True,
            perf_regression=perf_regression,
            packaging=packaging_metrics,
            baseline=baseline,
        )
        args.pr_comment_out.parent.mkdir(parents=True, exist_ok=True)
        args.pr_comment_out.write_text(pr_md, encoding="utf-8")

    if args.site_out is not None:
        entry = build_history_entry(
            results,
            level_metrics,
            meta,
            perf_regression=perf_regression,
            packaging=packaging_metrics,
        )
        history = _merge_history(existing_history, entry)
        write_dashboard_site(args.site_out, history, entry)

    return 0


if __name__ == "__main__":
    sys.exit(main())
