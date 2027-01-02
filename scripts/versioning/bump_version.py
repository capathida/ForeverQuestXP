#!/usr/bin/env python3
"""ForeverQuestXP Automatic Semantic Versioning & Changelog Manager.

Determines semantic version bumps (major / minor / patch / none) from pull
requests using Conventional Commits and optional PR override labels, keeps all
version-bearing repository files synchronized, maintains CHANGELOG.md, renders
PR previews, and extracts GitHub Release notes.

Rules (priority order):
1. Explicit PR label override:
   - bump:none / no-release / skip-version / skip-release -> none
   - bump:major / semver:major / breaking                 -> major
   - bump:minor / semver:minor                            -> minor
   - bump:patch / semver:patch                            -> patch
2. Conventional Commits (PR title + body + PR commit messages):
   - `<type>!:` or `BREAKING CHANGE:` / `BREAKING-CHANGE:` -> major
   - `feat:` / `feat(scope):`                              -> minor
   - `fix:` / `perf:` / `refactor:` / `revert:`            -> patch
   - `docs:` / `ci:` / `chore:` / `test:` / `style:` / `build:` -> none
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
SEMVER_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
CONVENTIONAL_RE = re.compile(
    r"^(?P<type>[a-zA-Z][a-zA-Z0-9_-]*)(?:\((?P<scope>[^)]+)\))?(?P<bang>!)?:\s*(?P<desc>.+)$"
)
BREAKING_FOOTER_RE = re.compile(r"^\s*BREAKING[ -]CHANGE\s*:\s*(.*)$", re.MULTILINE)

PREVIEW_MARKER = "<!-- foreverquestxp-version-preview -->"
RELEASE_STATE_RE = re.compile(r"<!--\s*foreverquestxp-release-state:\s*(\{.*?\})\s*-->", re.DOTALL)

BUMP_ORDER: Dict[str, int] = {"none": 0, "patch": 1, "minor": 2, "major": 3}

SKIP_LABELS = {"bump:none", "no-release", "skip-version", "skip-release"}
MAJOR_LABELS = {"bump:major", "semver:major", "breaking"}
MINOR_LABELS = {"bump:minor", "semver:minor"}
PATCH_LABELS = {"bump:patch", "semver:patch"}

MINOR_TYPES = {"feat"}
PATCH_TYPES = {"fix", "perf", "refactor", "revert"}
NONE_TYPES = {"docs", "ci", "chore", "test", "style", "build"}


@dataclass
class BumpDecision:
    level: str  # "major" | "minor" | "patch" | "none"
    reason: str
    source: str  # "label" | "conventional-title" | "conventional-commits" | "breaking-footer" | "manual" | "fallback"
    conventional_type: str = ""
    scope: str = ""
    summary: str = ""
    breaking_notes: List[str] = field(default_factory=list)


@dataclass
class ChangeEntry:
    pr: int
    title: str
    level: str
    conventional_type: str
    scope: str
    summary: str
    reason: str
    author: str = ""
    breaking_notes: List[str] = field(default_factory=list)


def parse_semver(version: str) -> Tuple[int, int, int]:
    """Parse a strict X.Y.Z semantic version string."""
    match = SEMVER_RE.match(version.strip())
    if not match:
        raise ValueError(f"Invalid semantic version '{version}' (expected X.Y.Z)")
    return int(match.group(1)), int(match.group(2)), int(match.group(3))


def bump_semver(current: str, level: str) -> str:
    """Increment a semantic version according to bump level (major/minor/patch/none)."""
    major, minor, patch = parse_semver(current)
    if level == "major":
        return f"{major + 1}.0.0"
    if level == "minor":
        return f"{major}.{minor + 1}.0"
    if level == "patch":
        return f"{major}.{minor}.{patch + 1}"
    if level == "none":
        return f"{major}.{minor}.{patch}"
    raise ValueError(f"Unsupported bump level: '{level}'")


def highest_bump(levels: Iterable[str]) -> str:
    """Return the highest bump level among the provided values."""
    best = "none"
    for lvl in levels:
        if BUMP_ORDER.get(lvl, -1) > BUMP_ORDER[best]:
            best = lvl
    return best


def is_release_pr(head_ref: str = "", title: str = "", labels: Sequence[str] = ()) -> bool:
    """Return True if a PR is an automated version-bump / release PR (loop guard)."""
    ref_norm = (head_ref or "").strip().lower()
    title_norm = (title or "").strip().lower()
    labels_norm = {lbl.strip().lower() for lbl in labels if lbl.strip()}
    if ref_norm.startswith("chore/release-") or ref_norm.startswith("release/"):
        return True
    if title_norm.startswith("chore(release):"):
        return True
    if "release" in labels_norm:
        return True
    return False


def _extract_breaking_notes(texts: Sequence[str]) -> List[str]:
    notes: List[str] = []
    for text in texts:
        if not text:
            continue
        for match in BREAKING_FOOTER_RE.finditer(text):
            note = match.group(1).strip()
            if note and note not in notes:
                notes.append(note)
            elif not note and "Breaking change marked in PR/commit" not in notes:
                notes.append("Breaking change marked in PR/commit")
    return notes


def _parse_conventional_line(line: str) -> Optional[Tuple[str, str, bool, str]]:
    """Parse a single Conventional Commit header line."""
    cleaned = line.strip()
    match = CONVENTIONAL_RE.match(cleaned)
    if not match:
        return None
    ctype = match.group("type").lower()
    scope = (match.group("scope") or "").strip()
    is_breaking = bool(match.group("bang"))
    desc = match.group("desc").strip()
    return ctype, scope, is_breaking, desc


def _strip_trailing_pr_ref(text: str) -> str:
    """Remove trailing squash-merge PR reference like ' (#27)' for clean changelog text."""
    return re.sub(r"\s*\(#\d+\)\s*$", "", text.strip())


def determine_bump(
    title: str,
    body: str = "",
    labels: Sequence[str] = (),
    commit_messages: Sequence[str] = (),
) -> BumpDecision:
    """Determine the SemVer bump level and human-readable reason for a PR."""
    clean_title = (title or "").strip()
    parsed_title = _parse_conventional_line(clean_title)
    ctype = parsed_title[0] if parsed_title else ""
    scope = parsed_title[1] if parsed_title else ""
    title_bang = parsed_title[2] if parsed_title else False
    summary = _strip_trailing_pr_ref(parsed_title[3] if parsed_title else clean_title)

    breaking_notes = _extract_breaking_notes([body, *commit_messages])
    labels_norm = {lbl.strip().lower(): lbl.strip() for lbl in labels if lbl.strip()}

    # 1. Explicit PR label overrides (highest priority)
    skip_hits = sorted(labels_norm[k] for k in labels_norm if k in SKIP_LABELS)
    if skip_hits:
        return BumpDecision(
            level="none",
            reason=f"Version bump skipped via PR label `{skip_hits[0]}`",
            source="label",
            conventional_type=ctype,
            scope=scope,
            summary=summary,
            breaking_notes=breaking_notes,
        )

    label_levels: List[Tuple[str, str]] = []
    for key, orig in labels_norm.items():
        if key in MAJOR_LABELS:
            label_levels.append(("major", orig))
        elif key in MINOR_LABELS:
            label_levels.append(("minor", orig))
        elif key in PATCH_LABELS:
            label_levels.append(("patch", orig))

    if label_levels:
        label_levels.sort(key=lambda item: BUMP_ORDER[item[0]], reverse=True)
        chosen_level, chosen_label = label_levels[0]
        return BumpDecision(
            level=chosen_level,
            reason=f"Override via PR label `{chosen_label}`",
            source="label",
            conventional_type=ctype,
            scope=scope,
            summary=summary,
            breaking_notes=breaking_notes,
        )

    # 2. Breaking change via `!:` in PR title or `BREAKING CHANGE:` footer
    if title_bang:
        prefix = f"{ctype}({scope})!" if scope else f"{ctype}!"
        return BumpDecision(
            level="major",
            reason=f"Breaking change marked in PR title (`{prefix}:`)",
            source="conventional-title",
            conventional_type=ctype,
            scope=scope,
            summary=summary,
            breaking_notes=breaking_notes,
        )

    if breaking_notes:
        return BumpDecision(
            level="major",
            reason="Breaking change detected via `BREAKING CHANGE:` in PR description or commit",
            source="breaking-footer",
            conventional_type=ctype,
            scope=scope,
            summary=summary,
            breaking_notes=breaking_notes,
        )

    # 3. Conventional Commit type in PR title
    if parsed_title:
        prefix = f"{ctype}({scope})" if scope else ctype
        if ctype in MINOR_TYPES:
            return BumpDecision(
                level="minor",
                reason=f"New feature per Conventional Commit (`{prefix}:`)",
                source="conventional-title",
                conventional_type=ctype,
                scope=scope,
                summary=summary,
            )
        if ctype in PATCH_TYPES:
            return BumpDecision(
                level="patch",
                reason=f"Bug fix / improvement per Conventional Commit (`{prefix}:`)",
                source="conventional-title",
                conventional_type=ctype,
                scope=scope,
                summary=summary,
            )
        if ctype in NONE_TYPES:
            return BumpDecision(
                level="none",
                reason=f"No release bump for `{prefix}:` (add a `bump:*` label to override)",
                source="conventional-title",
                conventional_type=ctype,
                scope=scope,
                summary=summary,
            )

    # 4. Fallback: inspect individual commit subjects if PR title wasn't conventional
    commit_level = "none"
    commit_reason = ""
    commit_type = ""
    commit_scope = ""
    for msg in commit_messages:
        first_line = msg.splitlines()[0].strip() if msg else ""
        parsed = _parse_conventional_line(first_line)
        if not parsed:
            continue
        c_type, c_scope, c_bang, _ = parsed
        if c_bang:
            candidate = "major"
            c_reason = f"Breaking change in commit (`{c_type}!:`)"
        elif c_type in MINOR_TYPES:
            candidate = "minor"
            c_reason = f"Commit adding a new feature (`{c_type}:`)"
        elif c_type in PATCH_TYPES:
            candidate = "patch"
            c_reason = f"Commit with fix/improvement (`{c_type}:`)"
        else:
            candidate = "none"
            c_reason = ""
        if BUMP_ORDER[candidate] > BUMP_ORDER[commit_level]:
            commit_level = candidate
            commit_reason = c_reason
            commit_type = c_type
            commit_scope = c_scope

    if commit_level != "none":
        return BumpDecision(
            level=commit_level,
            reason=commit_reason,
            source="conventional-commits",
            conventional_type=commit_type,
            scope=commit_scope,
            summary=summary,
            breaking_notes=breaking_notes,
        )

    return BumpDecision(
        level="none",
        reason=(
            "PR title does not follow Conventional Commits (`feat:`, `fix:`, `feat!:`) and has no `bump:*` label — "
            "no automatic version bump."
        ),
        source="fallback",
        conventional_type=ctype,
        scope=scope,
        summary=summary,
    )


def _find_core_version_file(repo_root: Path = REPO_ROOT) -> Path:
    """Locate the core Lua file declaring ns.VERSION (Core/Init.lua or legacy Core.lua)."""
    for rel in ("Core/Init.lua", "Core.lua"):
        candidate = repo_root / rel
        if candidate.exists():
            return candidate
    raise FileNotFoundError(f"Missing Core/Init.lua or Core.lua under {repo_root}")


def read_current_version(repo_root: Path = REPO_ROOT) -> str:
    """Read the canonical current version from Core/Init.lua or Core.lua."""
    core_path = _find_core_version_file(repo_root)
    match = re.search(r'ns\.VERSION\s*=\s*"([^"]+)"', core_path.read_text(encoding="utf-8"))
    if not match:
        raise ValueError(f"Could not locate ns.VERSION in {core_path}")
    version = match.group(1).strip()
    parse_semver(version)
    return version


def _replace_once(path: Path, pattern: str, replacement: str, flags: int = 0) -> bool:
    """Replace the first regex match in a UTF-8 file; return True if file changed."""
    original = path.read_text(encoding="utf-8")
    updated, count = re.subn(pattern, replacement, original, count=1, flags=flags)
    if count == 0:
        raise ValueError(f"Expected version pattern not found in {path.name}: {pattern}")
    if updated != original:
        path.write_text(updated, encoding="utf-8")
        return True
    return False


def apply_version_update(repo_root: Path, new_version: str) -> List[str]:
    """Update version strings across all synchronized repository files."""
    parse_semver(new_version)
    changed: List[str] = []

    toc_path = repo_root / "ForeverQuestXP.toc"
    if toc_path.exists():
        toc_text = toc_path.read_text(encoding="utf-8")
        ver_match = re.search(r"^##\s*Version\s*:\s*(.*)$", toc_text, flags=re.MULTILINE)
        if not ver_match:
            raise ValueError("Missing '## Version:' header in ForeverQuestXP.toc")
        # Preserve BigWigsMods packager placeholder if configured (issue #1)
        if ver_match.group(1).strip() != "@project-version@":
            if _replace_once(toc_path, r"^(##\s*Version\s*:\s*).*$", rf"\g<1>{new_version}", flags=re.MULTILINE):
                changed.append("ForeverQuestXP.toc")

    core_path = _find_core_version_file(repo_root)
    if _replace_once(core_path, r'(ns\.VERSION\s*=\s*")[^"]+(")', rf"\g<1>{new_version}\g<2>"):
        changed.append(core_path.relative_to(repo_root).as_posix())

    mcp_path = repo_root / "mcp_server" / "foreverquestxp_mcp.py"
    if _replace_once(mcp_path, r'(SERVER_VERSION\s*=\s*")[^"]+(")', rf"\g<1>{new_version}\g<2>"):
        changed.append("mcp_server/foreverquestxp_mcp.py")

    for readme_rel in ("README.md", "README.sv.md"):
        readme_path = repo_root / readme_rel
        if readme_path.exists():
            if _replace_once(readme_path, r"(Version-v)[0-9]+\.[0-9]+\.[0-9]+", rf"\g<1>{new_version}"):
                changed.append(readme_rel)

    features_pattern = r"((?:Features in|Funktioner i) ForeverQuestXP \(v)[0-9]+\.[0-9]+\.[0-9]+(\))"
    for features_rel in ("docs/en/FEATURES.md", "docs/sv/FEATURES.md", "docs/FEATURES.md"):
        features_path = repo_root / features_rel
        if features_path.exists():
            if _replace_once(features_path, features_pattern, rf"\g<1>{new_version}\g<2>"):
                changed.append(features_rel)

    return changed


def _category_for_entry(entry: ChangeEntry) -> str:
    if entry.level == "major":
        return "Breaking Changes"
    if entry.level == "minor" or entry.conventional_type == "feat":
        return "Added"
    if entry.conventional_type == "fix":
        return "Fixed"
    if entry.conventional_type in {"perf", "refactor"}:
        return "Performance & Refactoring"
    if entry.conventional_type == "revert":
        return "Reverted"
    return "Changed"


def format_changelog_section(
    new_version: str,
    entries: Sequence[ChangeEntry],
    release_date: str,
    repo: str = "capathida/ForeverQuestXP",
) -> str:
    """Format a Keep a Changelog Markdown section for a single version."""
    category_order = [
        "Breaking Changes",
        "Added",
        "Fixed",
        "Performance & Refactoring",
        "Reverted",
        "Changed",
    ]
    grouped: Dict[str, List[str]] = {}
    for entry in entries:
        cat = _category_for_entry(entry)
        scope_prefix = f"**{entry.scope}:** " if entry.scope else ""
        pr_suffix = f" ([#{entry.pr}](https://github.com/{repo}/pull/{entry.pr}))" if entry.pr > 0 else ""
        bullet = f"- {scope_prefix}{entry.summary}{pr_suffix}"
        grouped.setdefault(cat, []).append(bullet)
        for note in entry.breaking_notes:
            grouped.setdefault("Breaking Changes", []).append(f"- ⚠️ {note}{pr_suffix}")

    lines: List[str] = [f"## [{new_version}] - {release_date}", ""]
    for cat in category_order:
        items = grouped.get(cat)
        if not items:
            continue
        # Deduplicate while preserving order
        seen = set()
        unique_items = [x for x in items if not (x in seen or seen.add(x))]
        lines.append(f"### {cat}")
        lines.extend(unique_items)
        lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def update_changelog(
    changelog_path: Path,
    new_version: str,
    previous_version: str,
    entries: Sequence[ChangeEntry],
    release_date: str,
    repo: str = "capathida/ForeverQuestXP",
) -> str:
    """Insert or replace the section for new_version in CHANGELOG.md and return section text."""
    section = format_changelog_section(new_version, entries, release_date, repo=repo)
    repo_url = f"https://github.com/{repo}"

    if not changelog_path.exists():
        content = (
            "# Changelog\n\n"
            "All notable changes to **ForeverQuestXP** are documented in this file.\n\n"
            "The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to "
            "[Semantic Versioning](https://semver.org/spec/v2.0.0.html).\n\n"
            "## [Unreleased]\n\n"
            f"{section}\n"
            f"[Unreleased]: {repo_url}/compare/v{new_version}...HEAD\n"
            f"[{new_version}]: {repo_url}/releases/tag/v{new_version}\n"
        )
        changelog_path.write_text(content, encoding="utf-8")
        return section

    text = changelog_path.read_text(encoding="utf-8")

    # Remove existing section for same version if re-running / updating pending release
    existing_pat = re.compile(
        rf"^## \[{re.escape(new_version)}\][^\n]*\n.*?(?=^## \[|^\[[^\]]+\]:|\Z)",
        flags=re.MULTILINE | re.DOTALL,
    )
    text = existing_pat.sub("", text)

    unreleased_pat = re.compile(r"^## \[Unreleased\]\s*$", flags=re.MULTILINE)
    if unreleased_pat.search(text):
        text = unreleased_pat.sub(f"## [Unreleased]\n\n{section.rstrip()}", text, count=1)
    else:
        first_ver = re.search(r"^## \[", text, flags=re.MULTILINE)
        if first_ver:
            text = text[: first_ver.start()] + section + "\n" + text[first_ver.start() :]
        else:
            text = text.rstrip() + "\n\n" + section

    # Normalize excessive blank lines around sections
    text = re.sub(r"\n{3,}", "\n\n", text)

    # Update or insert comparison links at the bottom
    unreleased_link = f"[Unreleased]: {repo_url}/compare/v{new_version}...HEAD"
    version_link = (
        f"[{new_version}]: {repo_url}/compare/v{previous_version}...v{new_version}"
        if previous_version and previous_version != new_version
        else f"[{new_version}]: {repo_url}/releases/tag/v{new_version}"
    )

    # Drop any old link for new_version to avoid duplicates
    text = re.sub(rf"^\[{re.escape(new_version)}\]:.*$\n?", "", text, flags=re.MULTILINE)

    if re.search(r"^\[Unreleased\]:.*$", text, flags=re.MULTILINE):
        text = re.sub(
            r"^\[Unreleased\]:.*$",
            f"{unreleased_link}\n{version_link}",
            text,
            count=1,
            flags=re.MULTILINE,
        )
    else:
        text = text.rstrip() + f"\n\n{unreleased_link}\n{version_link}\n"

    text = re.sub(r"\n{3,}", "\n\n", text).rstrip() + "\n"
    changelog_path.write_text(text, encoding="utf-8")
    return section


def extract_changelog_section(changelog_path: Path, version: str) -> str:
    """Extract the body of a specific version section from CHANGELOG.md for GitHub Releases."""
    if not changelog_path.exists():
        return f"Release v{version}"
    text = changelog_path.read_text(encoding="utf-8")
    pat = re.compile(
        rf"^## \[{re.escape(version)}\][^\n]*\n(?P<body>.*?)(?=^## \[|^\[[^\]]+\]:|\Z)",
        flags=re.MULTILINE | re.DOTALL,
    )
    match = pat.search(text)
    if not match:
        return f"Release v{version}"
    body = match.group("body").strip()
    return body or f"Release v{version}"


def extract_release_state(pr_body: str) -> Optional[Dict[str, Any]]:
    """Extract persisted pending-release JSON metadata from an open Release PR body."""
    if not pr_body:
        return None
    match = RELEASE_STATE_RE.search(pr_body)
    if not match:
        return None
    try:
        data = json.loads(match.group(1))
    except json.JSONDecodeError:
        return None
    if isinstance(data, dict) and isinstance(data.get("entries"), list):
        return data
    return None


def render_release_pr_body(
    base_version: str,
    new_version: str,
    bump_level: str,
    entries: Sequence[ChangeEntry],
    changelog_section: str,
    repo: str = "capathida/ForeverQuestXP",
    core_file: str = "Core.lua",
) -> str:
    """Render the automated Release PR body including persisted state metadata."""
    state = {
        "base_version": base_version,
        "entries": [asdict(e) for e in entries],
    }
    state_json = json.dumps(state, ensure_ascii=False, separators=(",", ":"))

    rows = []
    for entry in entries:
        pr_cell = f"[#{entry.pr}](https://github.com/{repo}/pull/{entry.pr})" if entry.pr > 0 else "Manual"
        rows.append(f"| {pr_cell} | `{entry.level}` | {entry.reason} |")

    table = "\n".join(rows)
    return (
        f"## Automatic Version Bump: `v{base_version}` → `v{new_version}` (`{bump_level}`)\n\n"
        "This PR was created automatically after merging to `main` and keeps the following files in sync:\n"
        "- `ForeverQuestXP.toc` (`## Version`)\n"
        f"- `{core_file}` (`ns.VERSION`)\n"
        "- `mcp_server/foreverquestxp_mcp.py` (`SERVER_VERSION`)\n"
        "- `README.md` & `README.sv.md` (version badges)\n"
        "- `docs/en/FEATURES.md` & `docs/sv/FEATURES.md` (heading versions)\n"
        "- `CHANGELOG.md`\n\n"
        "### Version Bump Basis\n\n"
        "| PR | Bump | Reason |\n"
        "| :--- | :--- | :--- |\n"
        f"{table}\n\n"
        "### Changelog Excerpt\n\n"
        f"{changelog_section.strip()}\n\n"
        "> Auto-merge is enabled (when permitted by repository settings) and will merge this PR once `Verification Summary` passes. "
        f"Git tag `v{new_version}` and a GitHub Release will then be created automatically.\n\n"
        f"<!-- foreverquestxp-release-state: {state_json} -->\n"
    )


def render_pr_preview_comment(
    current_version: str,
    decision: BumpDecision,
    next_version: str,
) -> str:
    """Render sticky PR preview comment explaining the planned SemVer bump."""
    badge_map = {
        "major": "🔴 **MAJOR** (breaking change)",
        "minor": "🟡 **MINOR** (new feature)",
        "patch": "🟢 **PATCH** (fix / improvement)",
        "none": "⚪ **NO BUMP** (`none`)",
    }
    badge = badge_map[decision.level]
    transition = (
        f"`v{current_version}` → **`v{next_version}`**"
        if decision.level != "none"
        else f"`v{current_version}` *(unchanged)*"
    )

    return (
        f"{PREVIEW_MARKER}\n"
        "### 🏷️ Automatic Version Preview (SemVer)\n\n"
        "| Field | Value |\n"
        "| :--- | :--- |\n"
        f"| **Current version on `main`** | `v{current_version}` |\n"
        f"| **Planned bump on merge** | {badge} |\n"
        f"| **Next version** | {transition} |\n"
        f"| **Reason** | {decision.reason} |\n\n"
        "<details>\n"
        "<summary>How to control major / minor / patch on this PR</summary>\n\n"
        "The version bump is computed automatically from the **PR title** (Conventional Commits) or via **PR labels** (which always take precedence):\n\n"
        "| Change | PR Title (Conventional Commits) | Label Override | Example |\n"
        "| :--- | :--- | :--- | :--- |\n"
        "| **Major** (`X+1.0.0`) | `feat!: ...`, `fix!: ...`, or `BREAKING CHANGE:` in PR body/commit | `bump:major` | `0.16.1` → `1.0.0` |\n"
        "| **Minor** (`X.Y+1.0`) | `feat: ...` or `feat(scope): ...` | `bump:minor` | `0.16.1` → `0.17.0` |\n"
        "| **Patch** (`X.Y.Z+1`) | `fix:`, `perf:`, `refactor:`, `revert:` | `bump:patch` | `0.16.1` → `0.16.2` |\n"
        "| **No bump** | `docs:`, `ci:`, `chore:`, `test:`, `style:`, `build:` | `bump:none` | unchanged |\n\n"
        "*On merge, GitHub Actions automatically updates `CHANGELOG.md` and all synchronized version files (`ForeverQuestXP.toc`, `Core/Init.lua`, `foreverquestxp_mcp.py`, `README*.md`, `docs/*/FEATURES.md`), runs verification, and publishes tag `vX.Y.Z` + GitHub Release.*\n"
        "</details>\n"
    )


def _write_github_output(output_path: Optional[Path], values: Dict[str, str]) -> None:
    if output_path is None:
        return
    with output_path.open("a", encoding="utf-8") as fh:
        for key, value in values.items():
            clean_val = str(value).replace("\r", " ").replace("\n", " ")
            fh.write(f"{key}={clean_val}\n")


def _load_json_list(path: Optional[Path]) -> List[str]:
    if path is None or not path.exists():
        return []
    raw = path.read_text(encoding="utf-8").strip()
    if not raw:
        return []
    data = json.loads(raw)
    if isinstance(data, list):
        return [str(x) for x in data]
    return []


def _cmd_preview(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo_root).resolve()
    current_version = read_current_version(repo_root)
    labels = _load_json_list(args.labels_json) if args.labels_json else [s.strip() for s in args.labels.split(",") if s.strip()]
    commits = _load_json_list(args.commits_json) if args.commits_json else []
    body = args.body_file.read_text(encoding="utf-8") if args.body_file and args.body_file.exists() else (args.body or "")

    decision = determine_bump(title=args.title, body=body, labels=labels, commit_messages=commits)
    next_version = bump_semver(current_version, decision.level)
    comment = render_pr_preview_comment(current_version, decision, next_version)

    if args.comment_out:
        args.comment_out.parent.mkdir(parents=True, exist_ok=True)
        args.comment_out.write_text(comment, encoding="utf-8")

    if args.summary_out:
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        with args.summary_out.open("a", encoding="utf-8") as fh:
            fh.write(comment + "\n")

    _write_github_output(
        args.github_output,
        {
            "current_version": current_version,
            "bump_level": decision.level,
            "next_version": next_version,
            "reason": decision.reason,
        },
    )

    print(f"[VERSION-PREVIEW] v{current_version} -> v{next_version} ({decision.level}): {decision.reason}")
    return 0


def _cmd_plan_and_apply(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo_root).resolve()
    current_version = read_current_version(repo_root)
    today = args.date or datetime.now(timezone.utc).strftime("%Y-%m-%d")
    repo = args.repo

    existing_entries: List[ChangeEntry] = []
    if args.existing_pr_body_file and args.existing_pr_body_file.exists():
        state = extract_release_state(args.existing_pr_body_file.read_text(encoding="utf-8"))
        if state and state.get("base_version") == current_version:
            for item in state["entries"]:
                if isinstance(item, dict):
                    existing_entries.append(
                        ChangeEntry(
                            pr=int(item.get("pr", 0)),
                            title=str(item.get("title", "")),
                            level=str(item.get("level", "patch")),
                            conventional_type=str(item.get("conventional_type", "")),
                            scope=str(item.get("scope", "")),
                            summary=str(item.get("summary", "")),
                            reason=str(item.get("reason", "")),
                            author=str(item.get("author", "")),
                            breaking_notes=list(item.get("breaking_notes", [])),
                        )
                    )

    if args.manual_level:
        reason = (args.reason or "Manual version update").strip()
        decision = BumpDecision(
            level=args.manual_level,
            reason=f"Manual trigger (`workflow_dispatch`: {args.manual_level})",
            source="manual",
            conventional_type="feat" if args.manual_level == "minor" else ("fix" if args.manual_level == "patch" else "breaking"),
            summary=reason,
        )
        new_entry: Optional[ChangeEntry] = ChangeEntry(
            pr=0,
            title=reason,
            level=decision.level,
            conventional_type=decision.conventional_type,
            scope="",
            summary=reason,
            reason=decision.reason,
            author=args.author or "",
        )
    else:
        labels = _load_json_list(args.labels_json) if args.labels_json else [s.strip() for s in args.labels.split(",") if s.strip()]
        commits = _load_json_list(args.commits_json) if args.commits_json else []
        body = args.body_file.read_text(encoding="utf-8") if args.body_file and args.body_file.exists() else (args.body or "")
        decision = determine_bump(title=args.title, body=body, labels=labels, commit_messages=commits)
        new_entry = (
            ChangeEntry(
                pr=args.pr_number,
                title=args.title.strip(),
                level=decision.level,
                conventional_type=decision.conventional_type,
                scope=decision.scope,
                summary=decision.summary,
                reason=decision.reason,
                author=args.author or "",
                breaking_notes=decision.breaking_notes,
            )
            if decision.level != "none"
            else None
        )

    entries: List[ChangeEntry] = list(existing_entries)
    if new_entry is not None:
        # Deduplicate if same PR number is re-processed
        entries = [e for e in entries if not (new_entry.pr > 0 and e.pr == new_entry.pr)]
        entries.append(new_entry)

    effective_level = highest_bump(e.level for e in entries)
    if effective_level == "none" or not entries:
        summary_md = (
            f"### 🏷️ No version bump for PR #{args.pr_number}\n\n"
            f"- **Current version:** `v{current_version}`\n"
            f"- **Reason:** {decision.reason}\n"
        )
        if args.summary_out:
            args.summary_out.parent.mkdir(parents=True, exist_ok=True)
            with args.summary_out.open("a", encoding="utf-8") as fh:
                fh.write(summary_md)
        _write_github_output(
            args.github_output,
            {
                "should_bump": "false",
                "current_version": current_version,
                "new_version": current_version,
                "bump_level": "none",
                "reason": decision.reason,
            },
        )
        print(f"[VERSION-BUMP] Skipping bump (v{current_version}): {decision.reason}")
        return 0

    new_version = bump_semver(current_version, effective_level)
    changed_files = apply_version_update(repo_root, new_version)
    changelog_section = update_changelog(
        changelog_path=repo_root / "CHANGELOG.md",
        new_version=new_version,
        previous_version=current_version,
        entries=entries,
        release_date=today,
        repo=repo,
    )
    changed_files.append("CHANGELOG.md")

    pr_title = f"chore(release): v{new_version}"
    core_rel = _find_core_version_file(repo_root).relative_to(repo_root).as_posix()
    pr_body = render_release_pr_body(
        base_version=current_version,
        new_version=new_version,
        bump_level=effective_level,
        entries=entries,
        changelog_section=changelog_section,
        repo=repo,
        core_file=core_rel,
    )
    release_notes = extract_changelog_section(repo_root / "CHANGELOG.md", new_version)

    if args.pr_body_out:
        args.pr_body_out.parent.mkdir(parents=True, exist_ok=True)
        args.pr_body_out.write_text(pr_body, encoding="utf-8")

    if args.release_notes_out:
        args.release_notes_out.parent.mkdir(parents=True, exist_ok=True)
        args.release_notes_out.write_text(release_notes + "\n", encoding="utf-8")

    if args.summary_out:
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        with args.summary_out.open("a", encoding="utf-8") as fh:
            fh.write(
                f"### 🚀 Version bump planned: `v{current_version}` → `v{new_version}` (`{effective_level}`)\n\n"
                f"- **Updated files:** {', '.join(f'`{f}`' for f in changed_files)}\n"
                f"- **Changes in release:** {len(entries)}\n"
            )

    _write_github_output(
        args.github_output,
        {
            "should_bump": "true",
            "current_version": current_version,
            "new_version": new_version,
            "bump_level": effective_level,
            "pr_title": pr_title,
            "reason": decision.reason,
        },
    )
    print(f"[VERSION-BUMP] Bumped v{current_version} -> v{new_version} ({effective_level}); updated: {', '.join(changed_files)}")
    return 0


def _cmd_extract_notes(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo_root).resolve()
    version = args.version or read_current_version(repo_root)
    notes = extract_changelog_section(repo_root / "CHANGELOG.md", version)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(notes + "\n", encoding="utf-8")
    else:
        print(notes)
    _write_github_output(args.github_output, {"version": version})
    return 0


def _cmd_local_bump(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo_root).resolve()
    current_version = read_current_version(repo_root)
    new_version = bump_semver(current_version, args.level)
    changed = apply_version_update(repo_root, new_version)
    if not args.no_changelog:
        today = args.date or datetime.now(timezone.utc).strftime("%Y-%m-%d")
        entry = ChangeEntry(
            pr=args.pr_number,
            title=args.reason,
            level=args.level,
            conventional_type="feat" if args.level == "minor" else ("fix" if args.level == "patch" else "breaking"),
            scope="",
            summary=args.reason,
            reason=f"Local bump ({args.level})",
        )
        update_changelog(
            changelog_path=repo_root / "CHANGELOG.md",
            new_version=new_version,
            previous_version=current_version,
            entries=[entry],
            release_date=today,
            repo=args.repo,
        )
        changed.append("CHANGELOG.md")
    print(f"Bumped v{current_version} -> v{new_version} ({args.level})")
    print("Updated files:", ", ".join(changed))
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="ForeverQuestXP Automatic SemVer & Changelog Manager")
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT, help="Repository root directory")
    sub = parser.add_subparsers(dest="command", required=True)

    p_prev = sub.add_parser("preview", help="Compute and render PR version bump preview")
    p_prev.add_argument("--title", required=True)
    p_prev.add_argument("--body", default="")
    p_prev.add_argument("--body-file", type=Path, default=None)
    p_prev.add_argument("--labels", default="")
    p_prev.add_argument("--labels-json", type=Path, default=None)
    p_prev.add_argument("--commits-json", type=Path, default=None)
    p_prev.add_argument("--comment-out", type=Path, default=None)
    p_prev.add_argument("--summary-out", type=Path, default=None)
    p_prev.add_argument("--github-output", type=Path, default=None)
    p_prev.set_defaults(func=_cmd_preview)

    p_apply = sub.add_parser("plan-and-apply", help="Plan bump from merged PR or manual input and update files")
    p_apply.add_argument("--pr-number", type=int, default=0)
    p_apply.add_argument("--title", default="")
    p_apply.add_argument("--body", default="")
    p_apply.add_argument("--body-file", type=Path, default=None)
    p_apply.add_argument("--labels", default="")
    p_apply.add_argument("--labels-json", type=Path, default=None)
    p_apply.add_argument("--commits-json", type=Path, default=None)
    p_apply.add_argument("--author", default="")
    p_apply.add_argument("--manual-level", choices=["major", "minor", "patch"], default=None)
    p_apply.add_argument("--reason", default="")
    p_apply.add_argument("--existing-pr-body-file", type=Path, default=None)
    p_apply.add_argument("--pr-body-out", type=Path, default=None)
    p_apply.add_argument("--release-notes-out", type=Path, default=None)
    p_apply.add_argument("--summary-out", type=Path, default=None)
    p_apply.add_argument("--github-output", type=Path, default=None)
    p_apply.add_argument("--date", default=None)
    p_apply.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "capathida/ForeverQuestXP"))
    p_apply.set_defaults(func=_cmd_plan_and_apply)

    p_notes = sub.add_parser("extract-notes", help="Extract release notes for a version from CHANGELOG.md")
    p_notes.add_argument("--version", default=None)
    p_notes.add_argument("--out", type=Path, default=None)
    p_notes.add_argument("--github-output", type=Path, default=None)
    p_notes.set_defaults(func=_cmd_extract_notes)

    p_bump = sub.add_parser("bump", help="Manually bump version locally")
    p_bump.add_argument("level", choices=["major", "minor", "patch"])
    p_bump.add_argument("--reason", default="Version update")
    p_bump.add_argument("--pr-number", type=int, default=0)
    p_bump.add_argument("--no-changelog", action="store_true")
    p_bump.add_argument("--date", default=None)
    p_bump.add_argument("--repo", default="capathida/ForeverQuestXP")
    p_bump.set_defaults(func=_cmd_local_bump)

    return parser


def main(argv: Optional[List[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
