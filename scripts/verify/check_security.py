#!/usr/bin/env python3
"""ForeverQuestXP Level 3: Security & WoW Combat Taint Analyzer.

Verifies:
1. Secret scanning across tracked text files (tokens, private keys, API keys).
2. Python MCP server strict read-only & code-execution safety (AST analysis).
3. WoW Lua security & combat taint guards (no loadstring/RunScript, InCombatLockdown
   guards around SetAttribute / SecureActionButtonTemplate, no ESC-taint parenting,
   issecretvalue Midnight-API helper presence).
"""

from __future__ import annotations

import argparse
import ast
import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toc_utils  # noqa: E402

REPO_ROOT = toc_utils.REPO_ROOT
MCP_FILE = REPO_ROOT / "mcp_server" / "foreverquestxp_mcp.py"

SECRET_PATTERNS: List[Tuple[str, re.Pattern[str]]] = [
    ("GitHub PAT", re.compile(r"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9_]{30,}\b")),
    ("GitHub Fine-Grained PAT", re.compile(r"\bgithub_pat_[A-Za-z0-9_]{20,}\b")),
    ("Private Key Header", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----")),
    ("AWS Access Key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
]

SKIP_DIRS = {".git", "__pycache__", ".pytest_cache", ".ruff_cache", ".venv", "venv", "docs/images"}
TEXT_SUFFIXES = {".lua", ".py", ".ps1", ".toc", ".yml", ".yaml", ".md", ".toml", ".json", ".txt", ".luacheckrc"}


def _iter_repo_text_files() -> List[Path]:
    files: List[Path] = []
    for path in sorted(REPO_ROOT.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(REPO_ROOT).as_posix()
        if any(part in SKIP_DIRS for part in path.parts) or rel.startswith("docs/images/"):
            continue
        if path.suffix.lower() in TEXT_SUFFIXES or path.name in {".luacheckrc", ".gitignore", ".pkgmeta"}:
            files.append(path)
    return files


def check_secrets(errors: List[str]) -> int:
    scanned = 0
    for path in _iter_repo_text_files():
        rel = path.relative_to(REPO_ROOT).as_posix()
        # Skip self (contains pattern definitions)
        if rel == "scripts/verify/check_security.py":
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        scanned += 1
        for label, pattern in SECRET_PATTERNS:
            for match in pattern.finditer(text):
                line_no = text.count("\n", 0, match.start()) + 1
                errors.append(f"[SECRET] Potential {label} found in {rel}:{line_no}")
    return scanned


def check_mcp_readonly_and_ast(errors: List[str]) -> None:
    if not MCP_FILE.exists():
        errors.append(f"[MCP] Missing {MCP_FILE.relative_to(REPO_ROOT)}")
        return

    src = MCP_FILE.read_text(encoding="utf-8")
    tree = ast.parse(src, filename=str(MCP_FILE))

    forbidden_imports = {"subprocess", "shutil", "socket", "urllib", "http", "pickle", "ctypes", "requests"}
    forbidden_calls = {"eval", "exec", "compile", "__import__"}
    forbidden_methods = {"write_text", "write_bytes", "unlink", "rmdir", "mkdir", "chmod", "rename", "replace"}

    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                root_mod = alias.name.split(".")[0]
                if root_mod in forbidden_imports:
                    errors.append(f"[MCP-SECURITY] Forbidden import '{alias.name}' at line {node.lineno}")
        elif isinstance(node, ast.ImportFrom) and node.module:
            root_mod = node.module.split(".")[0]
            if root_mod in forbidden_imports:
                errors.append(f"[MCP-SECURITY] Forbidden import from '{node.module}' at line {node.lineno}")
        elif isinstance(node, ast.Call):
            if isinstance(node.func, ast.Name):
                if node.func.id in forbidden_calls:
                    errors.append(f"[MCP-SECURITY] Forbidden dynamic call '{node.func.id}()' at line {node.lineno}")
                elif node.func.id == "open":
                    # Only allow read-only modes if open() is ever used
                    mode_arg = None
                    if len(node.args) >= 2 and isinstance(node.args[1], ast.Constant):
                        mode_arg = str(node.args[1].value)
                    for kw in node.keywords:
                        if kw.arg == "mode" and isinstance(kw.value, ast.Constant):
                            mode_arg = str(kw.value.value)
                    if mode_arg and any(ch in mode_arg for ch in ("w", "a", "x", "+")):
                        errors.append(f"[MCP-READONLY] Write mode open('{mode_arg}') at line {node.lineno}")
            elif isinstance(node.func, ast.Attribute):
                attr = node.func.attr
                if attr in forbidden_methods:
                    # str.replace is safe; Path.replace is not — check receiver name heuristically
                    if attr == "replace":
                        if isinstance(node.func.value, ast.Name) and node.func.value.id in {"path", "p", "wtf_root"}:
                            errors.append(f"[MCP-READONLY] Filesystem mutation '{node.func.value.id}.replace()' at line {node.lineno}")
                    else:
                        errors.append(f"[MCP-READONLY] Filesystem write method '.{attr}()' at line {node.lineno}")


def _strip_lua_comments(line: str) -> str:
    idx = line.find("--")
    return line[:idx] if idx != -1 else line


def _resolve_addon_lua_files() -> List[Path]:
    toc_rel = toc_utils.get_toc_lua_files()
    if toc_rel:
        return [REPO_ROOT / rel for rel in toc_rel if (REPO_ROOT / rel).exists()]
    return toc_utils.iter_addon_lua_paths(REPO_ROOT)


def check_lua_security_and_taint(errors: List[str], warnings: List[str]) -> int:
    lua_files = _resolve_addon_lua_files()
    banned_lua_calls = [
        ("loadstring", re.compile(r"\bloadstring\s*\(")),
        ("load", re.compile(r"\bload\s*\(")),
        ("RunScript", re.compile(r"\bRunScript\s*\(")),
        ("dofile", re.compile(r"\bdofile\s*\(")),
        ("loadfile", re.compile(r"\bloadfile\s*\(")),
        ("ReloadUI", re.compile(r"\bReloadUI\s*\(")),
    ]
    combat_log_reg_pat = re.compile(r"""RegisterEvent\s*\(\s*["']COMBAT_LOG_EVENT(?:_UNFILTERED)?["']\s*\)""")
    removed_tooltip_hook_pat = re.compile(
        r"""(?:HookScript|SetScript)\s*\(\s*["']OnTooltipSet(?:Unit|Item|Spell|Quest)["']"""
    )
    version_trap_pat = re.compile(r"""GetBuildInfo\s*\(\s*\)[\s\S]{0,60}>=?\s*100000\b""")
    obfuscation_pat = re.compile(r"""string\.char\s*\(\s*(?:\d+\s*,\s*){10,}\d+\s*\)""")
    secret_sensitive_api_pat = re.compile(
        r"""\b(?:UnitHealth|UnitHealthMax|UnitPower|UnitPowerMax|UnitPowerType|UnitClass|UnitRace|UnitName|UnitGUID|UnitGroupRolesAssigned|UnitCreatureType|UnitCastingInfo|UnitChannelInfo|UnitThreatSituation|C_UnitAuras|GetSpellCooldown)\b"""
    )

    combat_sources: List[str] = []

    for path in lua_files:
        rel = path.relative_to(REPO_ROOT).as_posix()
        full_src = path.read_text(encoding="utf-8")
        if rel == "Combat.lua" or rel.startswith("Modules/Combat/"):
            combat_sources.append(full_src)

        lines = full_src.splitlines()
        func_name = "<top-level>"
        func_has_combat_guard = False
        file_touches_secret_api = False

        for lineno, raw_line in enumerate(lines, start=1):
            code = _strip_lua_comments(raw_line)

            # 1. Ban unsafe dynamic execution & protected ReloadUI() (blocked on WoW Forever)
            for label, pat in banned_lua_calls:
                if pat.search(code):
                    errors.append(
                        f"[LUA-SECURITY] Forbidden/protected call '{label}()' in {rel}:{lineno}"
                    )

            # 2. Ban COMBAT_LOG_EVENT(_UNFILTERED) registration (errors on WoW Forever / Midnight 12.0+)
            if combat_log_reg_pat.search(code):
                errors.append(
                    f"[WOW-FOREVER] Forbidden COMBAT_LOG_EVENT registration in {rel}:{lineno} "
                    "(throws Lua error on WoW Forever 16001 / Midnight)"
                )

            # 3. Ban removed Midnight tooltip script hooks without HasScript guard
            if removed_tooltip_hook_pat.search(code) and "HasScript" not in code:
                errors.append(
                    f"[WOW-FOREVER] Removed Midnight tooltip hook in {rel}:{lineno} "
                    "(guard with HasScript or use TooltipDataProcessor)"
                )

            # 4. Flag WoW Forever version-check trap (GetBuildInfo interface is 16001, not >= 100000)
            if version_trap_pat.search(code):
                errors.append(
                    f"[WOW-FOREVER] Version-check trap in {rel}:{lineno}: "
                    "WoW Forever returns interface 16001 (< 100000); use WOW_PROJECT_ID or feature detection"
                )

            # 5. Blizzard UI Add-On Policy: no obfuscated string.char payloads
            if obfuscation_pat.search(code):
                errors.append(
                    f"[BLIZZARD-POLICY] Potential obfuscated string.char() payload in {rel}:{lineno}"
                )

            if secret_sensitive_api_pat.search(code):
                file_touches_secret_api = True

            # 6. Track function scope for InCombatLockdown() taint guards around SetAttribute
            fn_match = re.match(r"^\s*(?:local\s+)?function\s+([A-Za-z0-9_.:]+)", code)
            if fn_match:
                func_name = fn_match.group(1)
                func_has_combat_guard = False

            if "InCombatLockdown" in code:
                func_has_combat_guard = True

            if ":SetAttribute(" in code and not func_has_combat_guard:
                errors.append(
                    f"[WOW-TAINT] SetAttribute() in {rel}:{lineno} ({func_name}) "
                    "without prior InCombatLockdown() guard in the same function"
                )

            # 7. Verify SecureActionButtonTemplate is never parented directly to main UI.frame
            if "SecureActionButtonTemplate" in code and "UI.frame" in code:
                errors.append(
                    f"[WOW-TAINT] SecureActionButtonTemplate parented to UI.frame in {rel}:{lineno} "
                    "(risks ESC-close taint)"
                )

            # 8. Warn if UISpecialFrames is mutated directly (can cause combat taint on ESC)
            if "UISpecialFrames" in code and "tinsert" in code:
                warnings.append(
                    f"[WOW-TAINT-ADVISORY] UISpecialFrames mutation in {rel}:{lineno} "
                    "— verify secure frames are detached"
                )

        # 9. Any addon file touching Secret-Value-capable APIs should guard with issecretvalue/IsSecret
        if (
            file_touches_secret_api
            and "issecretvalue" not in full_src
            and "canaccessvalue" not in full_src
            and "IsSecret" not in full_src
        ):
            warnings.append(
                f"[WOW-FOREVER] {rel} calls secret-capable unit/combat APIs without an issecretvalue() guard"
            )

    # 10. Verify Combat module(s) retain Midnight/Forever issecretvalue() + C_Secrets + InCombatLockdown guards
    if combat_sources:
        combat_src = "\n".join(combat_sources)
        if "issecretvalue" not in combat_src and "IsSecret" not in combat_src:
            errors.append("[WOW-TAINT] Combat module is missing Midnight-API issecretvalue() guard")
        if "C_Secrets" not in combat_src:
            errors.append("[WOW-FOREVER] Combat module is missing C_Secrets restriction predicate checks")
        if "SecureActionButtonTemplate" in combat_src and "InCombatLockdown" not in combat_src:
            errors.append("[WOW-TAINT] Combat module uses SecureActionButtonTemplate without InCombatLockdown()")

    return len(lua_files)


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="ForeverQuestXP Level 3: Security & WoW Taint Analyzer")
    parser.add_argument("--metrics-out", type=Path, default=None, help="Optional path to write JSON metrics")
    parser.add_argument(
        "--bandit-status",
        choices=("pass", "fail", "unknown"),
        default="unknown",
        help="Optional status of preceding Ruff Bandit S-rule check",
    )
    args = parser.parse_args(argv)

    errors: List[str] = []
    warnings: List[str] = []

    print("=== ForeverQuestXP Level 3: Security & WoW Taint Analysis ===")
    scanned = check_secrets(errors)
    print(f"  [INFO] Secret scan checked {scanned} repository text files")

    check_mcp_readonly_and_ast(errors)
    print("  [INFO] MCP server AST read-only & execution safety checked")

    lua_count = check_lua_security_and_taint(errors, warnings)
    print(f"  [INFO] WoW Lua security & combat taint rules checked across {lua_count} addon files")

    for w in warnings:
        print(f"  [WARN] {w}")
    for e in errors:
        print(f"  [FAIL] {e}")

    passed = len(errors) == 0 and args.bandit_status != "fail"
    if args.metrics_out is not None:
        metrics: Dict[str, Any] = {
            "level": "L3",
            "passed": passed,
            "bandit_status": args.bandit_status,
            "files_scanned": scanned,
            "lua_files_checked": lua_count,
            "errors_count": len(errors),
            "warnings_count": len(warnings),
            "errors": errors,
            "warnings": warnings,
        }
        args.metrics_out.parent.mkdir(parents=True, exist_ok=True)
        args.metrics_out.write_text(json.dumps(metrics, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if errors:
        print(f"\nSecurity & Taint analysis FAILED ({len(errors)} error(s), {len(warnings)} warning(s))")
        return 1

    print(f"\nSecurity & Taint analysis PASSED (0 errors, {len(warnings)} warning(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
