#!/usr/bin/env python3
"""ForeverQuestXP Post-Merge Packaging Dry-Run Verifier (.pkgmeta / .zip).

Simulates BigWigsMods/packager `.pkgmeta` packaging into a temporary (or requested)
`.zip` archive and verifies:
1. `.pkgmeta` exists, declares `package-as: ForeverQuestXP`, and lists ignore rules.
2. Built `.zip` archive passes ZIP CRC integrity (`testzip() is None`).
3. Every file listed in `ForeverQuestXP.toc` (all Lua modules in `Core/`, `Data/`,
   `Modules/`, `UI/`, `Commands.lua`, `Events.lua`) plus `ForeverQuestXP.toc` itself
   is present under `<package-as>/`.
4. No development/CI/MCP/documentation paths (`docs/`, `tests/`, `scripts/`,
   `mcp_server/`, `README.md`, `CHANGELOG.md`, `.github/`, `.gitignore`,
   `.luacheckrc`, `deploy.ps1`, `pyproject.toml`, `.pkgmeta`, `.git/`) leak into
   the packaged `.zip`.
5. No unexpected stray files outside `ForeverQuestXP.toc` leak into the `.zip`.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toc_utils  # noqa: E402

REPO_ROOT = toc_utils.REPO_ROOT
PKGMETA_FILE = REPO_ROOT / ".pkgmeta"
EXPECTED_PACKAGE_NAME = "ForeverQuestXP"

# Paths that must never leak into the packaged WoW addon .zip
FORBIDDEN_LEAK_PREFIXES: Tuple[str, ...] = (
    ".git",
    ".github",
    ".gitignore",
    ".luacheckrc",
    ".pkgmeta",
    "CHANGELOG.md",
    "README.md",
    "README.sv.md",
    "deploy.ps1",
    "docs",
    "mcp_server",
    "pyproject.toml",
    "scripts",
    "tests",
)

# Ephemeral local/CI artifacts that are never tracked by git and excluded by packager
IMPLICIT_PACKAGER_EXCLUDES: Set[str] = {
    ".git",
    ".pkgmeta",
    "__pycache__",
    ".pytest_cache",
    ".ruff_cache",
    ".venv",
    "venv",
    "metrics",
    "downloaded-metrics",
    "_prev",
    "_site",
    ".release",
}


def parse_pkgmeta(pkgmeta_path: Path = PKGMETA_FILE) -> Tuple[str, List[str]]:
    """Parse minimal `.pkgmeta` YAML (`package-as` and `ignore` list) without third-party deps."""
    if not pkgmeta_path.exists():
        return "", []

    package_as = ""
    ignores: List[str] = []
    in_ignore = False

    for raw in pkgmeta_path.read_text(encoding="utf-8").splitlines():
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("package-as:"):
            package_as = stripped.split(":", 1)[1].strip().strip('"').strip("'")
            in_ignore = False
            continue
        if stripped == "ignore:":
            in_ignore = True
            continue
        if in_ignore:
            if raw.startswith((" ", "\t")) or stripped.startswith("-"):
                if stripped.startswith("-"):
                    item = stripped[1:].strip().strip('"').strip("'")
                    if item:
                        ignores.append(item.rstrip("/"))
                continue
            in_ignore = False

    return package_as, ignores


def _matches_ignore(rel_posix: str, ignore_patterns: List[str]) -> bool:
    parts = rel_posix.split("/")
    for pattern in ignore_patterns:
        pat = pattern.strip().rstrip("/")
        if not pat:
            continue
        if rel_posix == pat or rel_posix.startswith(pat + "/"):
            return True
        if fnmatch.fnmatch(rel_posix, pat):
            return True
        if any(fnmatch.fnmatch(part, pat) for part in parts):
            return True
    return False


def _iter_candidate_files(repo_root: Path) -> List[Path]:
    """Return candidate repository files (preferring git-tracked files when in a git checkout)."""
    if (repo_root / ".git").exists():
        proc = subprocess.run(
            ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
            cwd=repo_root,
            capture_output=True,
            timeout=15,
        )
        if proc.returncode == 0 and proc.stdout:
            result: List[Path] = []
            for raw in proc.stdout.decode("utf-8", errors="replace").split("\0"):
                if not raw:
                    continue
                candidate = repo_root / raw
                if candidate.is_file():
                    result.append(candidate)
            return sorted(result, key=lambda p: p.relative_to(repo_root).as_posix())

    files: List[Path] = []
    for path in sorted(repo_root.rglob("*")):
        if not path.is_file():
            continue
        rel_parts = path.relative_to(repo_root).parts
        if any(part in IMPLICIT_PACKAGER_EXCLUDES for part in rel_parts):
            continue
        files.append(path)
    return files


def build_dry_run_zip(
    zip_path: Path,
    repo_root: Path = REPO_ROOT,
    pkgmeta_path: Optional[Path] = None,
) -> Tuple[str, List[str], List[str]]:
    """Build a `.pkgmeta`-filtered dry-run addon `.zip` and return `(package_as, ignores, archive_members)`."""
    meta_path = pkgmeta_path or (repo_root / ".pkgmeta")
    package_as, ignores = parse_pkgmeta(meta_path)
    root_folder = package_as or EXPECTED_PACKAGE_NAME

    members: List[str] = []
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for file_path in _iter_candidate_files(repo_root):
            rel_posix = file_path.relative_to(repo_root).as_posix()
            rel_parts = rel_posix.split("/")
            if rel_parts[0] in IMPLICIT_PACKAGER_EXCLUDES or rel_posix == ".pkgmeta":
                continue
            if _matches_ignore(rel_posix, ignores):
                continue
            arcname = f"{root_folder}/{rel_posix}"
            zf.write(file_path, arcname=arcname)
            members.append(arcname)

    return package_as, ignores, sorted(members)


def verify_packaging(
    repo_root: Path = REPO_ROOT,
    zip_out: Optional[Path] = None,
) -> Dict[str, Any]:
    """Run dry-run `.zip` packaging and verify contents against `ForeverQuestXP.toc` & `.pkgmeta`."""
    errors: List[str] = []
    warnings: List[str] = []

    pkgmeta_path = repo_root / ".pkgmeta"
    toc_path = repo_root / "ForeverQuestXP.toc"

    if not pkgmeta_path.exists():
        errors.append("[PKG] .pkgmeta not found in repository root")

    package_as, ignores = parse_pkgmeta(pkgmeta_path)
    if pkgmeta_path.exists():
        if package_as != EXPECTED_PACKAGE_NAME:
            errors.append(
                f"[PKG] .pkgmeta 'package-as' must be '{EXPECTED_PACKAGE_NAME}' (found '{package_as or '<missing>'}')"
            )
        if not ignores:
            errors.append("[PKG] .pkgmeta has no 'ignore' entries")

    _, toc_entries = toc_utils.parse_toc(toc_path)
    toc_lua_files = [f for f in toc_entries if f.lower().endswith(".lua")]
    if not toc_lua_files:
        errors.append("[PKG] No Lua files found in ForeverQuestXP.toc")

    tmp_ctx = tempfile.TemporaryDirectory() if zip_out is None else None
    try:
        target_zip = zip_out if zip_out is not None else (Path(tmp_ctx.name) / f"{EXPECTED_PACKAGE_NAME}-dry-run.zip")
        _, _, members = build_dry_run_zip(target_zip, repo_root=repo_root, pkgmeta_path=pkgmeta_path)

        zip_size_bytes = target_zip.stat().st_size if target_zip.exists() else 0
        uncompressed_bytes = 0

        with zipfile.ZipFile(target_zip, "r") as zf:
            bad_member = zf.testzip()
            if bad_member is not None:
                errors.append(f"[PKG] Corrupted ZIP member detected: {bad_member}")
            infos = zf.infolist()
            uncompressed_bytes = sum(i.file_size for i in infos)
            actual_members = sorted(i.filename for i in infos)

        prefix = f"{package_as or EXPECTED_PACKAGE_NAME}/"
        rel_in_zip: Set[str] = set()
        for member in actual_members:
            if not member.startswith(prefix):
                errors.append(f"[PKG] Archive member outside '{prefix}': {member}")
                continue
            rel = member[len(prefix) :]
            rel_in_zip.add(rel)

        # 1. Verify ForeverQuestXP.toc and all TOC-listed files exist in ZIP
        expected_rel = {"ForeverQuestXP.toc", *toc_entries}
        missing = sorted(expected_rel - rel_in_zip)
        for item in missing:
            errors.append(f"[PKG] Missing required addon file in dry-run ZIP: {item}")

        # 2. Verify no forbidden dev/CI/docs/MCP paths leaked
        leaked_forbidden: List[str] = []
        for rel in sorted(rel_in_zip):
            for forbidden in FORBIDDEN_LEAK_PREFIXES:
                if rel == forbidden or rel.startswith(forbidden + "/"):
                    leaked_forbidden.append(rel)
                    errors.append(f"[PKG-LEAK] Forbidden non-addon file leaked into ZIP: {rel}")
                    break

        # 3. Verify no unexpected stray files outside TOC (allows standard addon assets if ever added)
        allowed_extra_suffixes = {".xml", ".tga", ".blp", ".ogg", ".mp3"}
        unexpected = sorted(
            rel
            for rel in (rel_in_zip - expected_rel)
            if rel not in leaked_forbidden and Path(rel).suffix.lower() not in allowed_extra_suffixes
        )
        for rel in unexpected:
            errors.append(f"[PKG-LEAK] Unexpected non-TOC file leaked into ZIP (add to .pkgmeta ignore): {rel}")

        packaged_lua_files = sorted(rel for rel in rel_in_zip if rel.lower().endswith(".lua"))

        return {
            "level": "packaging",
            "passed": len(errors) == 0,
            "package_as": package_as,
            "ignore_rules_count": len(ignores),
            "toc_lua_expected": len(toc_lua_files),
            "zip_lua_packaged": len(packaged_lua_files),
            "zip_total_files": len(actual_members),
            "zip_size_kb": round(zip_size_bytes / 1024.0, 1),
            "uncompressed_kb": round(uncompressed_bytes / 1024.0, 1),
            "missing_files": missing,
            "leaked_files": sorted(set(leaked_forbidden + unexpected)),
            "errors_count": len(errors),
            "warnings_count": len(warnings),
            "errors": errors,
            "warnings": warnings,
        }
    finally:
        if tmp_ctx is not None:
            tmp_ctx.cleanup()


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="ForeverQuestXP dry-run .pkgmeta / .zip packaging check")
    parser.add_argument("--zip-out", type=Path, default=None, help="Optional path to keep the generated dry-run .zip")
    parser.add_argument("--metrics-out", type=Path, default=None, help="Optional path to write JSON metrics")
    args = parser.parse_args(argv)

    print("=== ForeverQuestXP Dry-Run Packaging Verification (.pkgmeta / .zip) ===")
    metrics = verify_packaging(REPO_ROOT, zip_out=args.zip_out)

    print(
        f"  [INFO] package-as: {metrics['package_as'] or '<missing>'} | "
        f"ignore rules: {metrics['ignore_rules_count']} | "
        f"files in ZIP: {metrics['zip_total_files']} ({metrics['zip_lua_packaged']}/{metrics['toc_lua_expected']} Lua)"
    )
    print(f"  [INFO] ZIP size: {metrics['zip_size_kb']:.1f} KB (uncompressed {metrics['uncompressed_kb']:.1f} KB)")

    for warn in metrics["warnings"]:
        print(f"  [WARN] {warn}")
    for err in metrics["errors"]:
        print(f"  [FAIL] {err}")

    if args.metrics_out is not None:
        args.metrics_out.parent.mkdir(parents=True, exist_ok=True)
        args.metrics_out.write_text(json.dumps(metrics, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if not metrics["passed"]:
        print(f"\nPackaging dry-run FAILED ({metrics['errors_count']} error(s))")
        return 1

    print("\nPackaging dry-run PASSED (all TOC files included, zero dev-file leaks)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
