#!/usr/bin/env python3
"""Shared TOC parsing and addon Lua file discovery utilities for ForeverQuestXP verification."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
TOC_FILE = REPO_ROOT / "ForeverQuestXP.toc"
ADDON_SUBDIRS = ("Core", "Data", "Modules", "UI")


def parse_toc(toc_path: Path = TOC_FILE) -> Tuple[Dict[str, str], List[str]]:
    """Parse ForeverQuestXP.toc into (metadata_headers, ordered_relative_files).

    Normalizes Windows backslashes to POSIX forward slashes so paths work uniformly
    across Linux CI, macOS, and Windows.
    """
    meta: Dict[str, str] = {}
    files: List[str] = []
    if not toc_path.exists():
        return meta, files

    for raw in toc_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("##"):
            m = re.match(r"^##\s*([^:]+?)\s*:\s*(.*)$", line)
            if m:
                meta[m.group(1).strip()] = m.group(2).strip()
        elif not line.startswith("#"):
            files.append(line.replace("\\", "/"))
    return meta, files


def get_toc_lua_files(toc_path: Path = TOC_FILE) -> List[str]:
    """Return ordered relative .lua paths listed in ForeverQuestXP.toc."""
    _, files = parse_toc(toc_path)
    return [f for f in files if f.lower().endswith(".lua")]


def iter_addon_lua_paths(repo_root: Path = REPO_ROOT) -> List[Path]:
    """Return all addon .lua files in repo root and addon subdirectories (excluding tests/)."""
    found: List[Path] = []
    found.extend(sorted(repo_root.glob("*.lua")))
    for subdir in ADDON_SUBDIRS:
        base = repo_root / subdir
        if base.is_dir():
            found.extend(sorted(p for p in base.rglob("*.lua") if p.is_file()))
    return sorted(set(found), key=lambda p: p.relative_to(repo_root).as_posix())


def find_core_version_file(repo_root: Path = REPO_ROOT) -> Optional[Path]:
    """Locate the core Lua file declaring ns.VERSION (Core/Init.lua or legacy Core.lua)."""
    for rel in ("Core/Init.lua", "Core.lua"):
        candidate = repo_root / rel
        if candidate.exists():
            return candidate
    return None


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="ForeverQuestXP TOC utility")
    parser.add_argument(
        "--list-lua",
        action="store_true",
        help="Print ordered addon .lua relative paths from ForeverQuestXP.toc (one per line)",
    )
    args = parser.parse_args(argv)

    if args.list_lua:
        lua_files = get_toc_lua_files()
        if not lua_files:
            print("No .lua files found in ForeverQuestXP.toc", file=sys.stderr)
            return 1
        for rel in lua_files:
            print(rel)
        return 0

    parser.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main())
