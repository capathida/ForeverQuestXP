#!/usr/bin/env python3
"""Run the complete ForeverQuestXP 5-level WoW Forever verification suite locally."""

from __future__ import annotations

import importlib.util
import shutil
import subprocess
import sys
from pathlib import Path
from typing import List, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toc_utils  # noqa: E402

REPO_ROOT = toc_utils.REPO_ROOT


def _run_step(label: str, cmd: List[str]) -> bool:
    print(f"\n==> {label}", flush=True)
    print(f"    $ {' '.join(cmd)}", flush=True)
    proc = subprocess.run(cmd, cwd=REPO_ROOT)
    if proc.returncode != 0:
        print(f"    [FAIL] {label} (exit {proc.returncode})", flush=True)
        return False
    print(f"    [PASS] {label}", flush=True)
    return True


def main() -> int:
    lua_files = toc_utils.get_toc_lua_files()
    pytest_cmd = [sys.executable, "-m", "pytest", "tests/python/"]
    if importlib.util.find_spec("pytest_cov") is not None:
        pytest_cmd.extend(["--cov=mcp_server", "--cov-report=term-missing"])

    steps: List[Tuple[str, List[str], str]] = [
        ("L1: Lua 5.1 syntax check (luac5.1 -p)", ["luac5.1", "-p", *lua_files], "luac5.1"),
        (
            "L1: Luacheck critical gate",
            ["luacheck", *lua_files, "--no-color", "--codes", "--ignore", "2", "3", "581"],
            "luacheck",
        ),
        (
            "L1: Luacheck hygiene audit (diff-aware vs main)",
            [sys.executable, "scripts/verify/check_luacheck_hygiene.py", "--base-ref", "main", "--head-ref", ""],
            "luacheck",
        ),
        ("L1: Python Ruff lint", ["ruff", "check", "mcp_server", "scripts", "tests"], "ruff"),
        ("L2: Lua 5.1 unit, regression & integration tests", ["lua5.1", "tests/lua/run_lua_tests.lua"], "lua5.1"),
        ("L2: Python MCP & verification pytest suite", pytest_cmd, ""),
        (
            "L3: WoW Forever Secret Values lint (wow-secret-lint)",
            ["npx", "--yes", "wow-secret-lint", ".", "--strict", "--conditional=warn"],
            "npx",
        ),
        ("L3: Python security lint (Ruff Bandit S-rules)", ["ruff", "check", "--select", "S", "mcp_server", "scripts"], "ruff"),
        ("L3: Security, WoW Forever Policy & Combat Taint", [sys.executable, "scripts/verify/check_security.py"], ""),
        ("L4: Architecture & Repo Integrity (TOC 16001)", [sys.executable, "scripts/verify/check_architecture.py"], ""),
        ("L5: Performance & Memory Benchmarks", [sys.executable, "scripts/verify/check_performance.py"], ""),
        ("Post-merge: Dry-run packaging (.pkgmeta / .zip)", [sys.executable, "scripts/verify/check_packaging.py"], ""),
    ]

    failures: List[str] = []
    skipped: List[str] = []

    print("=== ForeverQuestXP Local Multi-Level Verification (WoW: Forever 16001) ===")
    for label, cmd, required_bin in steps:
        if required_bin and shutil.which(required_bin) is None:
            print(f"\n==> {label}")
            print(f"    [SKIP] Missing '{required_bin}' in PATH")
            skipped.append(f"{label} (missing {required_bin})")
            continue
        if not _run_step(label, cmd):
            failures.append(label)

    print("\n============================================================")
    if skipped:
        print(f"Skipped ({len(skipped)}):")
        for item in skipped:
            print(f"  - {item}")
    if failures:
        print(f"FAILED ({len(failures)}):")
        for item in failures:
            print(f"  - {item}")
        return 1

    print("ALL VERIFICATION CHECKS PASSED!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
