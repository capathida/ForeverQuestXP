"""ForeverQuestXP Level 2: Unit tests for Issue #32 CI visualizations (annotations, SARIF, JUnit XML)."""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "verify"))

import check_architecture as arch  # noqa: E402
import check_security as sec  # noqa: E402
import gha_annotations as gha  # noqa: E402


def test_gha_format_annotation_escapes_special_characters() -> None:
    cmd = gha.format_annotation(
        "warning",
        "100% done\nline2",
        file="Modules/Combat/HUD.lua",
        line=42,
        col=7,
        title="Rule: A, B",
    )
    assert cmd == (
        "::warning file=Modules/Combat/HUD.lua,line=42,col=7,title=Rule%3A A%2C B::100%25 done%0Aline2"
    )


def test_gha_luacheck_plain_parser_and_cap() -> None:
    sample = [
        "Commands.lua:58:49: (W581) 'not (x ~= y)' can be replaced by 'x == y'",
        "Core/Init.lua:12:5: (E011) expected '=' near 'end'",
        "Total: 2 warnings / 1 error in 2 files",
    ]
    cmds = gha.luacheck_to_annotations(sample, level="warning", max_annotations=10)
    assert len(cmds) == 2
    assert cmds[0].startswith("::warning file=Commands.lua,line=58,col=49,title=Luacheck W581::(W581)")
    assert cmds[1].startswith("::error file=Core/Init.lua,line=12,col=5,title=Luacheck E011::(E011)")

    capped = gha.luacheck_to_annotations(sample, level="warning", max_annotations=1)
    assert len(capped) == 1


def test_check_security_sarif_and_annotations(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    sample_errors = [
        "[WOW-TAINT] SetAttribute() in Modules/Combat/HUD.lua:123 (Sync) without prior InCombatLockdown() guard",
        "[MCP-READONLY] Filesystem write method '.write_text()' at line 88",
        "[WOW-FOREVER] Forbidden COMBAT_LOG_EVENT registration in Events.lua:15 (throws Lua error)",
    ]
    sample_warnings = [
        "[WOW-TAINT-ADVISORY] UISpecialFrames mutation in UI/Widgets.lua:99 — verify secure frames are detached",
        "[WOW-FOREVER] Core/WoWAPI.lua calls secret-capable unit/combat APIs without an issecretvalue() guard",
    ]

    sarif = sec.build_sarif_report(sample_errors, sample_warnings)
    assert sarif["version"] == "2.1.0"
    assert sarif["$schema"] == sec.SARIF_SCHEMA_URI
    run = sarif["runs"][0]
    rule_ids = {r["id"] for r in run["tool"]["driver"]["rules"]}
    assert len(run["results"]) == 5

    for res in run["results"]:
        assert res["ruleId"] in rule_ids
        loc = res["locations"][0]["physicalLocation"]
        assert loc["artifactLocation"]["uri"]
        assert loc["region"]["startLine"] >= 1

    # Verify exact file/line mappings
    assert run["results"][0]["locations"][0]["physicalLocation"]["artifactLocation"]["uri"] == "Modules/Combat/HUD.lua"
    assert run["results"][0]["locations"][0]["physicalLocation"]["region"]["startLine"] == 123
    assert run["results"][1]["locations"][0]["physicalLocation"]["artifactLocation"]["uri"] == "mcp_server/foreverquestxp_mcp.py"
    assert run["results"][1]["locations"][0]["physicalLocation"]["region"]["startLine"] == 88
    assert run["results"][4]["locations"][0]["physicalLocation"]["artifactLocation"]["uri"] == "Core/WoWAPI.lua"

    # Emit annotations
    emitted = sec.emit_github_annotations(sample_errors, sample_warnings)
    out = capsys.readouterr().out
    assert len(emitted) == 5
    assert "::error file=Modules/Combat/HUD.lua,line=123," in out
    assert "::warning file=UI/Widgets.lua,line=99," in out

    # End-to-end CLI SARIF generation on live repo produces valid empty-results SARIF
    sarif_file = tmp_path / "live.sarif"
    rc = sec.main(["--sarif-out", str(sarif_file), "--no-github-annotations"])
    assert rc == 0
    live_sarif = json.loads(sarif_file.read_text(encoding="utf-8"))
    assert live_sarif["version"] == "2.1.0"
    assert live_sarif["runs"][0]["results"] == []


def test_check_architecture_finding_parser_and_annotations(capsys: pytest.CaptureFixture[str]) -> None:
    errors = [
        "[TOC-ORDER] Core/Init.lua must load first",
        "[TOC] Orphan addon Lua file not listed in ForeverQuestXP.toc: Modules/Orphan.lua",
        "[SIZE] Modules/Huge.lua has 1600 LOC (exceeds hard ceiling of 1500 LOC; split per #2)",
        "[DOCS-LINK] Broken relative link 'missing.md' in docs/FEATURES.md:47",
    ]
    warnings = [
        "[DEPLOY] deploy.ps1 still copies README.md to WoW AddOns folder",
        "[VERSION] Could not extract version string from docs/FEATURES.md",
    ]

    emitted = arch.emit_github_annotations(errors, warnings)
    out = capsys.readouterr().out
    assert len(emitted) == 6
    assert "::error file=ForeverQuestXP.toc,line=1,title=L4 TOC-ORDER::" in out
    assert "::error file=Modules/Orphan.lua,line=1,title=L4 TOC::" in out
    assert "::error file=Modules/Huge.lua,line=1,title=L4 SIZE::" in out
    assert "::error file=docs/FEATURES.md,line=47,title=L4 DOCS-LINK::" in out
    assert "::warning file=deploy.ps1,line=1,title=L4 DEPLOY::" in out
    assert "::warning file=docs/FEATURES.md,line=1,title=L4 VERSION::" in out


@pytest.mark.skipif(shutil.which("lua5.1") is None, reason="lua5.1 not installed")
def test_lua_test_runner_exports_valid_junit_xml(tmp_path: Path) -> None:
    junit_path = tmp_path / "lua-junit.xml"
    proc = subprocess.run(
        ["lua5.1", "tests/lua/run_lua_tests.lua", "--junit-xml", str(junit_path)],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert junit_path.exists()

    root = ET.parse(junit_path).getroot()  # noqa: S314
    assert root.tag == "testsuites"
    suite = root.find("testsuite")
    assert suite is not None
    total = int(suite.attrib["tests"])
    failures = int(suite.attrib["failures"])
    assert total >= 30
    assert failures == 0

    cases = suite.findall("testcase")
    assert len(cases) == total
    assert all(c.attrib.get("classname", "").startswith("Lua.") for c in cases)
    assert all(float(c.attrib.get("time", "-1")) >= 0.0 for c in cases)


def test_ci_workflows_wire_issue32_visualizations() -> None:
    verify_yml = (REPO_ROOT / ".github" / "workflows" / "verify.yml").read_text(encoding="utf-8")
    codeql_yml = (REPO_ROOT / ".github" / "workflows" / "codeql.yml").read_text(encoding="utf-8")

    assert "ruff check --output-format=github" in verify_yml
    assert "gha_annotations.py luacheck" in verify_yml
    assert "--junit-xml test-results/lua-junit.xml" in verify_yml
    assert "dorny/test-reporter@v3" in verify_yml
    assert "--sarif-out metrics/wow-security-taint.sarif" in verify_yml
    assert "--baseline-in _baseline/latest.json" in verify_yml
    assert "check_architecture.py --metrics-out metrics/l4.json --github-annotations" in verify_yml

    assert "wow-security-sarif:" in codeql_yml
    assert "--sarif-out wow-security-taint.sarif" in codeql_yml
    assert 'category: "wow-security-taint"' in codeql_yml
