#!/usr/bin/env python3
"""ForeverQuestXP Level 1: Diff-Aware Luacheck Hygiene Audit & PR Gate.

Runs Luacheck hygiene rules (`--only 2 3 581`, covering W2xx unused vars/args,
W3xx unused values/reassignments, and W581 negated comparisons) across all TOC Lua
files and:
1. Reports total advisory hygiene warnings across the codebase.
2. When `--base-ref` (or `--diff-file`) is supplied (e.g. on PRs), parses changed
   Lua files & line numbers from unified diff (`git diff -U0`) and FAILS if any
   *new* blocking hygiene warnings (`W2xx`, `W3xx`, `W581`) appear on modified/added
   lines (or in newly added Lua files).
3. Optionally enforces a total warning ceiling (`--max-total`).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toc_utils  # noqa: E402

REPO_ROOT = toc_utils.REPO_ROOT

# Format from `luacheck --no-color --codes --only 2 3 581 --formatter plain`:
#   Core/Init.lua:42:11: (W211) unused variable 'foo'
LUACHECK_LINE_RE = re.compile(r"^(.+?):(\d+):(\d+):\s*\((W\d+)\)\s*(.*)$")
DIFF_FILE_RE = re.compile(r"^\+\+\+\s+b/(.+)$")
DIFF_NEW_FILE_RE = re.compile(r"^---\s+/dev/null$")
DIFF_HUNK_RE = re.compile(r"^@@\s+-\d+(?:,\d+)?\s+\+(\d+)(?:,(\d+))?\s+@@")

DEFAULT_BLOCK_PREFIXES: Tuple[str, ...] = ("W2", "W3", "W581")


def parse_luacheck_output(output: str) -> List[Dict[str, Any]]:
    """Parse plain-formatted luacheck output into structured warning dicts."""
    warnings: List[Dict[str, Any]] = []
    for raw in output.splitlines():
        line = raw.strip()
        m = LUACHECK_LINE_RE.match(line)
        if not m:
            continue
        file_rel = m.group(1).replace("\\", "/")
        if file_rel.startswith("./"):
            file_rel = file_rel[2:]
        warnings.append(
            {
                "file": file_rel,
                "line": int(m.group(2)),
                "col": int(m.group(3)),
                "code": m.group(4),
                "message": m.group(5).strip(),
            }
        )
    return warnings


def parse_unified_diff(diff_text: str) -> Tuple[Dict[str, Set[int]], Set[str]]:
    """Parse `git diff -U0` into `(changed_lines_by_file, newly_added_files)`."""
    changed_lines: Dict[str, Set[int]] = {}
    new_files: Set[str] = set()
    current_file: Optional[str] = None
    pending_new_file = False

    for raw in diff_text.splitlines():
        if raw.startswith("diff --git "):
            current_file = None
            pending_new_file = False
            continue
        if DIFF_NEW_FILE_RE.match(raw):
            pending_new_file = True
            continue
        m_file = DIFF_FILE_RE.match(raw)
        if m_file:
            current_file = m_file.group(1).replace("\\", "/")
            changed_lines.setdefault(current_file, set())
            if pending_new_file:
                new_files.add(current_file)
                pending_new_file = False
            continue
        m_hunk = DIFF_HUNK_RE.match(raw)
        if m_hunk and current_file is not None:
            start = int(m_hunk.group(1))
            count = int(m_hunk.group(2)) if m_hunk.group(2) is not None else 1
            if count > 0:
                changed_lines[current_file].update(range(start, start + count))

    return changed_lines, new_files


def _is_blocking_code(code: str, block_prefixes: Tuple[str, ...]) -> bool:
    return any(code.startswith(prefix) for prefix in block_prefixes)


def filter_diff_blocking_warnings(
    warnings: List[Dict[str, Any]],
    changed_lines: Dict[str, Set[int]],
    new_files: Set[str],
    block_prefixes: Tuple[str, ...] = DEFAULT_BLOCK_PREFIXES,
) -> List[Dict[str, Any]]:
    """Return hygiene warnings that hit changed lines or newly added files with blocking codes."""
    blocking: List[Dict[str, Any]] = []
    for w in warnings:
        if not _is_blocking_code(str(w["code"]), block_prefixes):
            continue
        rel = str(w["file"])
        if rel in new_files:
            blocking.append(w)
            continue
        lines = changed_lines.get(rel)
        if lines and int(w["line"]) in lines:
            blocking.append(w)
    return blocking


def run_luacheck_hygiene(lua_files: List[str], repo_root: Path = REPO_ROOT) -> Tuple[int, str, str]:
    """Execute luacheck hygiene rules (`--only 2 3 581`) on TOC Lua files."""
    proc = subprocess.run(
        ["luacheck", *lua_files, "--no-color", "--codes", "--only", "2", "3", "581", "--formatter", "plain"],
        cwd=repo_root,
        text=True,
        capture_output=True,
        timeout=60,
    )
    return proc.returncode, proc.stdout, proc.stderr


def get_git_diff_text(base_ref: str, head_ref: str = "HEAD", repo_root: Path = REPO_ROOT) -> Optional[str]:
    """Return unified diff (`-U0`) between `base_ref` and `head_ref` (or working tree if `head_ref` is empty)."""
    specs = [base_ref] if not head_ref else [f"{base_ref}...{head_ref}", f"{base_ref}..{head_ref}"]
    for diff_spec in specs:
        proc = subprocess.run(
            ["git", "diff", "-U0", "--diff-filter=AM", diff_spec, "--", "*.lua"],
            cwd=repo_root,
            text=True,
            capture_output=True,
            timeout=30,
        )
        if proc.returncode == 0:
            return proc.stdout
    return None


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="ForeverQuestXP diff-aware Luacheck hygiene audit & PR gate")
    parser.add_argument("--base-ref", default="", help="Git base ref/SHA for PR diff gating (e.g. origin/main)")
    parser.add_argument("--head-ref", default="HEAD", help="Git head ref/SHA for diff gating (default: HEAD)")
    parser.add_argument("--diff-file", type=Path, default=None, help="Optional unified diff file (for offline/test use)")
    parser.add_argument("--max-total", type=int, default=None, help="Optional hard ceiling on total hygiene warnings")
    parser.add_argument("--metrics-out", type=Path, default=None, help="Optional JSON output path")
    parser.add_argument("--github-output", type=Path, default=None, help="Optional GitHub Actions GITHUB_OUTPUT file")
    args = parser.parse_args(argv)

    lua_files = toc_utils.get_toc_lua_files()
    if not lua_files:
        print("No Lua files found in ForeverQuestXP.toc", file=sys.stderr)
        return 1

    rc, stdout, stderr = run_luacheck_hygiene(lua_files, REPO_ROOT)
    if rc >= 2 and stderr.strip():
        print(stderr.strip(), file=sys.stderr)
        return rc

    warnings = parse_luacheck_output(stdout)
    total_count = len(warnings)

    diff_checked = False
    changed_files_count = 0
    blocking_warnings: List[Dict[str, Any]] = []

    diff_text: Optional[str] = None
    if args.diff_file is not None and args.diff_file.exists():
        diff_text = args.diff_file.read_text(encoding="utf-8")
    elif args.base_ref:
        diff_text = get_git_diff_text(args.base_ref, args.head_ref, REPO_ROOT)
        if diff_text is None:
            print(f"  [WARN] Could not compute git diff against '{args.base_ref}'; skipping diff-based gate")

    if diff_text is not None:
        diff_checked = True
        changed_lines, new_files = parse_unified_diff(diff_text)
        changed_files_count = len(changed_lines)
        blocking_warnings = filter_diff_blocking_warnings(warnings, changed_lines, new_files)

    print(f"Luacheck hygiene audit: {total_count} total warning(s) across {len(lua_files)} TOC Lua files")
    for w in warnings:
        print(f"  {w['file']}:{w['line']}:{w['col']}: ({w['code']}) {w['message']}")

    failed = False
    if diff_checked:
        print(
            f"Diff-based PR hygiene gate: checked {changed_files_count} changed Lua file(s), "
            f"{len(blocking_warnings)} new blocking warning(s)"
        )
        if blocking_warnings:
            failed = True
            is_gh_actions = os.environ.get("GITHUB_ACTIONS") == "true"
            for w in blocking_warnings:
                if is_gh_actions:
                    print(
                        f"::error file={w['file']},line={w['line']},col={w['col']}::"
                        f"Luacheck hygiene ({w['code']}): {w['message']}"
                    )
                else:
                    print(f"  [BLOCK] {w['file']}:{w['line']}:{w['col']}: ({w['code']}) {w['message']}")

    if args.max_total is not None and total_count > args.max_total:
        failed = True
        print(f"  [BLOCK] Total hygiene warnings ({total_count}) exceeded max ceiling ({args.max_total})")

    payload: Dict[str, Any] = {
        "total_warnings": total_count,
        "diff_checked": diff_checked,
        "changed_lua_files": changed_files_count,
        "new_blocking_warnings": len(blocking_warnings),
        "passed": not failed,
        "warnings": warnings,
        "blocking_warnings": blocking_warnings,
    }

    if args.metrics_out is not None:
        args.metrics_out.parent.mkdir(parents=True, exist_ok=True)
        args.metrics_out.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if args.github_output is not None:
        with args.github_output.open("a", encoding="utf-8") as fh:
            fh.write(f"hygiene_warnings={total_count}\n")
            fh.write(f"hygiene_new_blocking={len(blocking_warnings)}\n")
            fh.write(f"hygiene_diff_checked={'true' if diff_checked else 'false'}\n")

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
