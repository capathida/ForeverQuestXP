#!/usr/bin/env python3
"""GitHub Actions workflow-command annotation helpers for ForeverQuestXP CI.

Formats properly escaped `::error` / `::warning` / `::notice` commands for PR
inline diff annotations (*Files changed*), and parses `luacheck --formatter plain`
output into workflow commands.
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from pathlib import Path
from typing import Any, Iterable, List, Optional, Tuple

LUACHECK_PLAIN_RE = re.compile(
    r"^(?P<file>.+?):(?P<line>\d+):(?P<col>\d+):\s*\((?P<code>[EW]\d+)\)\s*(?P<msg>.+)$"
)


def is_github_actions() -> bool:
    """Return True when running inside GitHub Actions."""
    return os.environ.get("GITHUB_ACTIONS", "").strip().lower() == "true"


def _escape_data(value: str) -> str:
    return value.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def _escape_property(value: str) -> str:
    return (
        _escape_data(value)
        .replace(":", "%3A")
        .replace(",", "%2C")
    )


def format_annotation(
    level: str,
    message: str,
    *,
    file: Optional[str] = None,
    line: Optional[int] = None,
    col: Optional[int] = None,
    title: Optional[str] = None,
) -> str:
    """Build a single GitHub Actions workflow command annotation string."""
    norm_level = level.strip().lower()
    if norm_level not in {"error", "warning", "notice"}:
        norm_level = "warning"

    props: List[str] = []
    if file:
        norm_file = file.replace("\\", "/")
        props.append(f"file={_escape_property(norm_file)}")
    if line is not None and line > 0:
        props.append(f"line={int(line)}")
    if col is not None and col > 0:
        props.append(f"col={int(col)}")
    if title:
        props.append(f"title={_escape_property(title)}")

    prop_str = (" " + ",".join(props)) if props else ""
    return f"::{norm_level}{prop_str}::{_escape_data(message)}"


def emit_annotation(
    level: str,
    message: str,
    *,
    file: Optional[str] = None,
    line: Optional[int] = None,
    col: Optional[int] = None,
    title: Optional[str] = None,
    stream: Any = None,
) -> str:
    """Format and write a GitHub Actions workflow command to stdout (or stream)."""
    cmd = format_annotation(level, message, file=file, line=line, col=col, title=title)
    out = stream if stream is not None else sys.stdout
    out.write(cmd + "\n")
    return cmd


def parse_luacheck_plain_lines(lines: Iterable[str]) -> List[Tuple[str, int, int, str, str]]:
    """Parse `luacheck --no-color --codes --formatter plain` lines.

    Returns a list of `(file, line, col, code, message)` tuples.
    """
    findings: List[Tuple[str, int, int, str, str]] = []
    for raw in lines:
        m = LUACHECK_PLAIN_RE.match(raw.strip())
        if not m:
            continue
        findings.append(
            (
                m.group("file").replace("\\", "/"),
                int(m.group("line")),
                int(m.group("col")),
                m.group("code"),
                m.group("msg").strip(),
            )
        )
    return findings


def luacheck_to_annotations(
    lines: Iterable[str],
    *,
    level: str = "warning",
    max_annotations: int = 50,
) -> List[str]:
    """Convert `luacheck --formatter plain --codes` lines to GHA annotation commands."""
    commands: List[str] = []
    for rel_file, line_no, col_no, code, msg in parse_luacheck_plain_lines(lines):
        eff_level = "error" if code.startswith("E") else level
        commands.append(
            format_annotation(
                eff_level,
                f"({code}) {msg}",
                file=rel_file,
                line=line_no,
                col=col_no,
                title=f"Luacheck {code}",
            )
        )
        if max_annotations > 0 and len(commands) >= max_annotations:
            break
    return commands


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Convert tool output into GitHub Actions inline annotations.")
    sub = parser.add_subparsers(dest="tool", required=True)

    lc = sub.add_parser("luacheck", help="Parse `luacheck --formatter plain --codes` from stdin or file")
    lc.add_argument("--input", type=Path, default=None, help="Optional file containing luacheck plain output")
    lc.add_argument("--level", choices=("error", "warning", "notice"), default="warning")
    lc.add_argument("--max-annotations", type=int, default=50, help="Cap emitted annotations (0 = unlimited)")

    args = parser.parse_args(argv)

    if args.tool == "luacheck":
        if args.input is not None:
            raw_text = args.input.read_text(encoding="utf-8") if args.input.exists() else ""
        else:
            raw_text = sys.stdin.read()
        for cmd in luacheck_to_annotations(
            raw_text.splitlines(),
            level=args.level,
            max_annotations=args.max_annotations,
        ):
            print(cmd)
        return 0

    return 0


if __name__ == "__main__":
    sys.exit(main())
