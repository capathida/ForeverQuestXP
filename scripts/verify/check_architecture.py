#!/usr/bin/env python3
"""ForeverQuestXP Level 4: Architecture & Repo Integrity Guardrails.

Verifies:
1. ForeverQuestXP.toc integrity: all listed files exist, all addon .lua files are listed,
   and strict domain layer load order holds (Core/Init.lua first -> Core/ -> Data/ ->
   Modules/ -> UI/ -> Commands.lua -> Events.lua last).
2. Shared addon namespace rule: every addon .lua file opens with `local ..., ns = ...`.
3. deploy.ps1 synchronization: every file in .toc (+ .toc itself) is deployed; warns if
   non-addon files (like README.md, see #20) are still included.
4. Version consistency across ForeverQuestXP.toc, Core/Init.lua, mcp_server/foreverquestxp_mcp.py,
   README.md, README.sv.md, docs/en/FEATURES.md, and docs/sv/FEATURES.md.
5. Module size budgets (aligned with modularization completed in #2: <=1000 warn / 1500 max).
6. Internal markdown link integrity across README*.md, CHANGELOG.md, and docs/**/*.md, plus
   EN/SV file parity between docs/en/ and docs/sv/.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toc_utils  # noqa: E402

REPO_ROOT = toc_utils.REPO_ROOT
TOC_FILE = toc_utils.TOC_FILE
DEPLOY_FILE = REPO_ROOT / "deploy.ps1"
MCP_FILE = REPO_ROOT / "mcp_server" / "foreverquestxp_mcp.py"
README_FILE = REPO_ROOT / "README.md"
README_SV_FILE = REPO_ROOT / "README.sv.md"
FEATURES_EN_FILE = REPO_ROOT / "docs" / "en" / "FEATURES.md"
FEATURES_SV_FILE = REPO_ROOT / "docs" / "sv" / "FEATURES.md"
LEGACY_FEATURES_FILE = REPO_ROOT / "docs" / "FEATURES.md"
CHANGELOG_FILE = REPO_ROOT / "CHANGELOG.md"

WARN_LOC_THRESHOLD = 1000
MAX_LOC_CEILING = 1500


def _parse_toc() -> tuple[Dict[str, str], List[str]]:
    return toc_utils.parse_toc(TOC_FILE)


def validate_load_order(toc_files: List[str], errors: List[str]) -> None:
    """Enforce strict modular load order invariants (Issue #2 Phase 5)."""
    if not toc_files:
        return

    seen = set(toc_files)
    if toc_files[0] != "Core/Init.lua":
        errors.append(f"[TOC-ORDER] First loaded file must be Core/Init.lua (found {toc_files[0]})")
    if toc_files[-1] != "Events.lua":
        errors.append(f"[TOC-ORDER] Last loaded file must be Events.lua (found {toc_files[-1]})")

    core_indices = [idx for idx, rel in enumerate(toc_files) if rel.startswith("Core/")]
    data_indices = [idx for idx, rel in enumerate(toc_files) if rel.startswith("Data/")]
    module_indices = [idx for idx, rel in enumerate(toc_files) if rel.startswith("Modules/")]
    ui_indices = [idx for idx, rel in enumerate(toc_files) if rel.startswith("UI/")]

    if core_indices and data_indices and max(core_indices) > min(data_indices):
        errors.append("[TOC-ORDER] All Core/*.lua files must load before Data/*.lua")
    if core_indices and module_indices and max(core_indices) > min(module_indices):
        errors.append("[TOC-ORDER] All Core/*.lua files must load before Modules/*.lua")
    if data_indices and module_indices and max(data_indices) > min(module_indices):
        errors.append("[TOC-ORDER] All Data/*.lua files must load before Modules/*.lua")
    if data_indices and ui_indices and max(data_indices) > min(ui_indices):
        errors.append("[TOC-ORDER] All Data/*.lua files must load before UI/*.lua")
    if module_indices and ui_indices and max(module_indices) > min(ui_indices):
        errors.append("[TOC-ORDER] All Modules/*.lua files must load before UI/*.lua")
    if "Commands.lua" in seen and ui_indices and toc_files.index("Commands.lua") < max(ui_indices):
        errors.append("[TOC-ORDER] Commands.lua must load after all UI/*.lua files")
    if "UI/Frame.lua" in seen:
        frame_idx = toc_files.index("UI/Frame.lua")
        if "UI/Widgets.lua" in seen and toc_files.index("UI/Widgets.lua") > frame_idx:
            errors.append("[TOC-ORDER] UI/Widgets.lua must load before UI/Frame.lua")
        for idx, rel in enumerate(toc_files):
            if rel.startswith("UI/Tab") and idx < frame_idx:
                errors.append(f"[TOC-ORDER] {rel} must load after UI/Frame.lua")


def check_toc_and_namespaces(
    errors: List[str], warnings: List[str]
) -> tuple[Dict[str, str], List[str], List[Dict[str, Any]]]:
    if not TOC_FILE.exists():
        errors.append("[TOC] ForeverQuestXP.toc not found")
        return {}, [], []

    meta, toc_files = _parse_toc()
    if not toc_files:
        errors.append("[TOC] No Lua files listed in ForeverQuestXP.toc")
        return meta, [], []

    # Verify WoW Forever Interface number & required TOC headers
    raw_iface = meta.get("Interface", "")
    iface_ids = [tok.strip() for tok in raw_iface.split(",") if tok.strip()]
    if not any(re.match(r"^1600\d$", i) for i in iface_ids):
        errors.append(
            f"[TOC-FOREVER] ## Interface must include a WoW Forever build ID (e.g. 16001); found '{raw_iface}'"
        )
    else:
        print(f"  [INFO] WoW Forever ## Interface verified: {', '.join(iface_ids)}")

    for req_header in ("Title", "Notes", "Author", "Version", "SavedVariables"):
        if not meta.get(req_header):
            errors.append(f"[TOC] Missing required metadata header '## {req_header}:'")

    # Check existence and duplicates
    seen = set()
    for rel in toc_files:
        if rel in seen:
            errors.append(f"[TOC] Duplicate entry in ForeverQuestXP.toc: {rel}")
        seen.add(rel)
        target = REPO_ROOT / rel
        if not target.exists():
            errors.append(f"[TOC] Listed file does not exist: {rel}")

    # Strict domain layer load order invariants
    validate_load_order(toc_files, errors)

    # Ensure every addon .lua file (root + Core/, Data/, Modules/, UI/) is included in .toc
    for lua_path in toc_utils.iter_addon_lua_paths(REPO_ROOT):
        rel_posix = lua_path.relative_to(REPO_ROOT).as_posix()
        if rel_posix not in seen:
            errors.append(f"[TOC] Orphan addon Lua file not listed in ForeverQuestXP.toc: {rel_posix}")

    # Namespace & module size checks for each TOC Lua file
    ns_pattern = re.compile(r"^\s*local\s+[A-Za-z0-9_]+\s*,\s*ns\s*=\s*\.\.\.")
    modules: List[Dict[str, Any]] = []
    print("  [INFO] Module size metrics (ref #2):")
    for rel in toc_files:
        path = REPO_ROOT / rel
        if not path.exists() or path.suffix != ".lua":
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        loc = len(lines)
        fn_count = sum(1 for ln in lines if re.match(r"^\s*(?:local\s+)?function\b", ln))
        status_tag = "OK"
        if loc > MAX_LOC_CEILING:
            status_tag = "FAIL"
            errors.append(f"[SIZE] {rel} has {loc} LOC (exceeds hard ceiling of {MAX_LOC_CEILING} LOC; split per #2)")
        elif loc > WARN_LOC_THRESHOLD:
            status_tag = "WARN"
            warnings.append(f"[SIZE] {rel} has {loc} LOC (>{WARN_LOC_THRESHOLD} LOC modularization target, see #2)")
        modules.append({"name": rel, "loc": loc, "functions": fn_count, "status": status_tag})
        print(f"         - {rel:<28} {loc:5d} LOC | {fn_count:3d} functions [{status_tag}]")

        header_lines = [ln for ln in lines[:10] if ln.strip() and not ln.strip().startswith("--")]
        if not header_lines or not ns_pattern.match(header_lines[0]):
            errors.append(f"[NAMESPACE] {rel} must declare shared addon namespace (`local ..., ns = ...`) at top of file")

    return meta, toc_files, modules


def check_deploy_sync(toc_files: List[str], errors: List[str], warnings: List[str]) -> None:
    if not DEPLOY_FILE.exists():
        errors.append("[DEPLOY] deploy.ps1 not found")
        return

    src = DEPLOY_FILE.read_text(encoding="utf-8")
    quoted = set(re.findall(r'"([^"]+)"', src))

    if "README.md" in quoted:
        warnings.append("[DEPLOY] deploy.ps1 still copies README.md to WoW AddOns folder (tracked in #20)")

    # Preferred mode: deploy.ps1 dynamically parses ForeverQuestXP.toc and preserves subdirectories
    is_toc_driven = "ForeverQuestXP.toc" in quoted and "Get-Content" in src
    if is_toc_driven:
        if "Split-Path" not in src or "New-Item" not in src:
            errors.append("[DEPLOY] TOC-driven deploy.ps1 must create target subdirectories (Split-Path + New-Item)")
        else:
            print("  [INFO] deploy.ps1 verified as dynamically TOC-driven with subdirectory support")
        return

    # Legacy fallback: verify explicit static file list covers all TOC files
    required = ["ForeverQuestXP.toc"] + toc_files
    for item in required:
        if item not in quoted and item.replace("/", "\\") not in quoted:
            errors.append(f"[DEPLOY] '{item}' is in ForeverQuestXP.toc but missing from deploy.ps1")


def _extract_version(path: Optional[Path], pattern: str) -> Optional[str]:
    if path is None or not path.exists():
        return None
    m = re.search(pattern, path.read_text(encoding="utf-8"))
    return m.group(1) if m else None


FEATURES_VERSION_RE = r"(?:Features in|Funktioner i) ForeverQuestXP \(v([0-9]+\.[0-9]+\.[0-9]+)\)"


def check_version_consistency(meta: Dict[str, str], errors: List[str], warnings: List[str]) -> Optional[str]:
    toc_ver = meta.get("Version")
    core_file = toc_utils.find_core_version_file(REPO_ROOT)
    core_label = core_file.relative_to(REPO_ROOT).as_posix() if core_file else "Core.lua"
    core_ver = _extract_version(core_file, r'ns\.VERSION\s*=\s*"([^"]+)"')
    mcp_ver = _extract_version(MCP_FILE, r'SERVER_VERSION\s*=\s*"([^"]+)"')
    readme_ver = _extract_version(README_FILE, r"Version-v([0-9]+\.[0-9]+\.[0-9]+)")

    versions: Dict[str, Optional[str]] = {
        core_label: core_ver,
        "mcp_server/foreverquestxp_mcp.py": mcp_ver,
        "README.md": readme_ver,
    }
    if README_SV_FILE.exists():
        versions["README.sv.md"] = _extract_version(README_SV_FILE, r"Version-v([0-9]+\.[0-9]+\.[0-9]+)")

    if FEATURES_EN_FILE.exists() or FEATURES_SV_FILE.exists():
        versions["docs/en/FEATURES.md"] = _extract_version(FEATURES_EN_FILE, FEATURES_VERSION_RE)
        versions["docs/sv/FEATURES.md"] = _extract_version(FEATURES_SV_FILE, FEATURES_VERSION_RE)
    elif LEGACY_FEATURES_FILE.exists():
        versions["docs/FEATURES.md"] = _extract_version(LEGACY_FEATURES_FILE, FEATURES_VERSION_RE)
    else:
        versions["docs/en/FEATURES.md"] = None
        versions["docs/sv/FEATURES.md"] = None

    # Allow BigWigsMods packager placeholder in .toc (see #1)
    if toc_ver and toc_ver != "@project-version@":
        versions["ForeverQuestXP.toc"] = toc_ver

    print("  [INFO] Detected versions: " + ", ".join(f"{k}={v}" for k, v in versions.items()))

    missing = [k for k, v in versions.items() if not v]
    for k in missing:
        warnings.append(f"[VERSION] Could not extract version string from {k}")

    present = {v for v in versions.values() if v}
    if len(present) > 1:
        errors.append(f"[VERSION] Version mismatch across repository files: {versions}")

    return core_ver or toc_ver or mcp_ver or readme_ver or next(iter(present), None)


def check_bilingual_docs_parity(errors: List[str], repo_root: Path = REPO_ROOT) -> int:
    """Verify EN/SV file parity between root READMEs and docs/en/ vs docs/sv/."""
    readme_en = repo_root / "README.md"
    readme_sv = repo_root / "README.sv.md"
    docs_en = repo_root / "docs" / "en"
    docs_sv = repo_root / "docs" / "sv"

    checked_pairs = 0
    if readme_en.exists() and not readme_sv.exists():
        errors.append("[DOCS-PARITY] Missing Swedish companion README: expected README.sv.md")
    elif readme_sv.exists() and not readme_en.exists():
        errors.append("[DOCS-PARITY] Missing English primary README: expected README.md")
    elif readme_en.exists() and readme_sv.exists():
        checked_pairs += 1

    if not docs_en.exists() and not docs_sv.exists():
        return checked_pairs

    en_files = {p.name for p in docs_en.glob("*.md")} if docs_en.exists() else set()
    sv_files = {p.name for p in docs_sv.glob("*.md")} if docs_sv.exists() else set()

    for name in sorted(en_files - sv_files):
        errors.append(f"[DOCS-PARITY] Missing Swedish companion doc for docs/en/{name}: expected docs/sv/{name}")
    for name in sorted(sv_files - en_files):
        errors.append(f"[DOCS-PARITY] Missing English primary doc for docs/sv/{name}: expected docs/en/{name}")

    checked_pairs += len(en_files & sv_files)
    return checked_pairs


def check_markdown_links(errors: List[str], repo_root: Path = REPO_ROOT) -> int:
    root_readmes = sorted(repo_root.glob("README*.md"))
    changelog = repo_root / "CHANGELOG.md"
    docs_dir = repo_root / "docs"
    doc_files = sorted(docs_dir.rglob("*.md")) if docs_dir.exists() else []
    md_files = root_readmes + ([changelog] if changelog.exists() else []) + doc_files
    link_pat = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
    img_pat = re.compile(r'<img\s+[^>]*src="([^"]+)"')
    checked = 0

    for md in md_files:
        if not md.exists():
            continue
        text = md.read_text(encoding="utf-8")
        # Replace HTML comments with same number of newlines so line numbers stay exact
        text_no_comments = re.sub(
            r"<!--.*?-->",
            lambda m: "\n" * m.group(0).count("\n"),
            text,
            flags=re.DOTALL,
        )
        matches = list(link_pat.finditer(text_no_comments)) + list(img_pat.finditer(text_no_comments))
        for match in matches:
            raw_target = match.group(1)
            target = raw_target.strip().split("#")[0]
            if not target or target.startswith(("http://", "https://", "mailto:")):
                continue
            checked += 1
            resolved = (md.parent / target).resolve()
            if not resolved.exists():
                rel_md = md.relative_to(repo_root).as_posix()
                line_no = text_no_comments.count("\n", 0, match.start()) + 1
                errors.append(f"[DOCS-LINK] Broken relative link '{raw_target}' in {rel_md}:{line_no}")
    return checked


_ARCH_TAG_RE = re.compile(r"^\[([A-Z0-9_-]+)\]\s*(.*)$")
_ARCH_IN_FILE_LINE_RE = re.compile(r"\bin\s+([A-Za-z0-9_./-]+\.[A-Za-z0-9_]+):(\d+)\b")
_ARCH_LEADING_LUA_RE = re.compile(r"^([A-Za-z0-9_./-]+\.lua)\b")
_ARCH_TRAILING_FILE_RE = re.compile(r":\s*([A-Za-z0-9_./-]+\.[A-Za-z0-9_]+)\s*$")
_ARCH_FROM_FILE_RE = re.compile(r"\bfrom\s+([A-Za-z0-9_./-]+\.[A-Za-z0-9_]+)\s*$")
_ARCH_FOR_FILE_RE = re.compile(r"\bfor\s+([A-Za-z0-9_./-]+\.[A-Za-z0-9_]+)")


def parse_architecture_finding(raw_message: str, level: str) -> Dict[str, Any]:
    """Extract structured tag/file/line metadata from a check_architecture message."""
    tag = "ARCH"
    body = raw_message
    m_tag = _ARCH_TAG_RE.match(raw_message)
    if m_tag:
        tag = m_tag.group(1)
        body = m_tag.group(2)

    rel_file: Optional[str] = None
    line_no: Optional[int] = 1

    m_fl = _ARCH_IN_FILE_LINE_RE.search(body)
    if m_fl:
        rel_file = m_fl.group(1)
        line_no = int(m_fl.group(2))
    elif tag == "DOCS-PARITY":
        m_for = _ARCH_FOR_FILE_RE.search(body)
        rel_file = m_for.group(1) if m_for else "README.md"
    elif tag in {"SIZE", "NAMESPACE"}:
        m_lua = _ARCH_LEADING_LUA_RE.match(body)
        rel_file = m_lua.group(1) if m_lua else "ForeverQuestXP.toc"
    elif tag == "DEPLOY":
        rel_file = "deploy.ps1"
    elif tag == "VERSION":
        m_from = _ARCH_FROM_FILE_RE.search(body)
        rel_file = m_from.group(1) if m_from else "ForeverQuestXP.toc"
    elif tag in {"TOC", "TOC-ORDER", "TOC-FOREVER"}:
        if "Orphan addon Lua file" in body:
            m_tr = _ARCH_TRAILING_FILE_RE.search(body)
            rel_file = m_tr.group(1) if m_tr else "ForeverQuestXP.toc"
        else:
            rel_file = "ForeverQuestXP.toc"

    return {
        "tag": tag,
        "level": level,
        "file": rel_file,
        "line": line_no,
        "message": raw_message,
    }


def emit_github_annotations(errors: List[str], warnings: List[str]) -> List[str]:
    """Emit GitHub Actions workflow commands for all architecture findings."""
    import gha_annotations

    emitted: List[str] = []
    for level, items in (("warning", warnings), ("error", errors)):
        for raw in items:
            parsed = parse_architecture_finding(raw, level)
            cmd = gha_annotations.emit_annotation(
                level,
                parsed["message"],
                file=parsed["file"],
                line=parsed["line"],
                title=f"L4 {parsed['tag']}",
            )
            emitted.append(cmd)
    return emitted


def main(argv: Optional[List[str]] = None) -> int:
    import gha_annotations

    parser = argparse.ArgumentParser(description="ForeverQuestXP Level 4: Architecture & Repo Integrity")
    parser.add_argument("--metrics-out", type=Path, default=None, help="Optional path to write JSON metrics")
    parser.add_argument(
        "--github-annotations",
        action="store_true",
        default=None,
        help="Emit GitHub Actions ::error/::warning annotations (auto-enabled when GITHUB_ACTIONS=true)",
    )
    parser.add_argument(
        "--no-github-annotations",
        action="store_true",
        help="Disable GitHub Actions annotations even when GITHUB_ACTIONS=true",
    )
    args = parser.parse_args(argv)

    errors: List[str] = []
    warnings: List[str] = []

    print("=== ForeverQuestXP Level 4: Architecture & Repo Integrity ===")
    meta, toc_files, modules = check_toc_and_namespaces(errors, warnings)
    check_deploy_sync(toc_files, errors, warnings)
    detected_version = check_version_consistency(meta, errors, warnings)
    bilingual_pairs = check_bilingual_docs_parity(errors)
    print(f"  [INFO] Verified {bilingual_pairs} bilingual EN/SV doc pair(s)")
    links_checked = check_markdown_links(errors)
    print(f"  [INFO] Verified {links_checked} internal Markdown/image links")

    for w in warnings:
        print(f"  [WARN] {w}")
    for e in errors:
        print(f"  [FAIL] {e}")

    use_annotations = (not args.no_github_annotations) and (
        bool(args.github_annotations) or gha_annotations.is_github_actions()
    )
    if use_annotations:
        emit_github_annotations(errors, warnings)

    if args.metrics_out is not None:
        total_loc = sum(int(m["loc"]) for m in modules)
        largest = max(modules, key=lambda m: int(m["loc"]), default=None)
        metrics: Dict[str, Any] = {
            "level": "L4",
            "passed": len(errors) == 0,
            "version": detected_version,
            "modules": modules,
            "total_loc": total_loc,
            "max_loc": int(largest["loc"]) if largest else 0,
            "max_loc_module": str(largest["name"]) if largest else "",
            "warn_loc_threshold": WARN_LOC_THRESHOLD,
            "max_loc_ceiling": MAX_LOC_CEILING,
            "links_checked": links_checked,
            "errors_count": len(errors),
            "warnings_count": len(warnings),
            "errors": errors,
            "warnings": warnings,
        }
        args.metrics_out.parent.mkdir(parents=True, exist_ok=True)
        args.metrics_out.write_text(json.dumps(metrics, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if errors:
        print(f"\nArchitecture check FAILED ({len(errors)} error(s), {len(warnings)} warning(s))")
        return 1

    print(f"\nArchitecture check PASSED (0 errors, {len(warnings)} warning(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
