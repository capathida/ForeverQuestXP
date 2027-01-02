"""ForeverQuestXP Level 2: Unit tests for automatic Semantic Versioning & Changelog."""

from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "versioning"))

import bump_version as bv  # noqa: E402


def _create_fake_repo(root: Path, version: str = "0.16.0", toc_version: str | None = None) -> None:
    (root / "mcp_server").mkdir(parents=True, exist_ok=True)
    (root / "docs" / "en").mkdir(parents=True, exist_ok=True)
    (root / "docs" / "sv").mkdir(parents=True, exist_ok=True)

    toc_ver = toc_version if toc_version is not None else version
    (root / "ForeverQuestXP.toc").write_text(
        f"## Interface: 16001\n## Title: ForeverQuestXP\n## Version: {toc_ver}\nCore.lua\n",
        encoding="utf-8",
    )
    (root / "Core.lua").write_text(
        f'local addonName, ns = ...\nns.VERSION = "{version}"\n',
        encoding="utf-8",
    )
    (root / "mcp_server" / "foreverquestxp_mcp.py").write_text(
        f'SERVER_VERSION = "{version}"\n',
        encoding="utf-8",
    )
    (root / "README.md").write_text(
        f"[![Version](https://img.shields.io/badge/Version-v{version}-4cc9f0?style=for-the-badge)](ForeverQuestXP.toc)\n",
        encoding="utf-8",
    )
    (root / "README.sv.md").write_text(
        f"[![Version](https://img.shields.io/badge/Version-v{version}-4cc9f0?style=for-the-badge)](ForeverQuestXP.toc)\n",
        encoding="utf-8",
    )
    (root / "docs" / "en" / "FEATURES.md").write_text(
        f"# Features in ForeverQuestXP (v{version})\n\nSome text.\n",
        encoding="utf-8",
    )
    (root / "docs" / "sv" / "FEATURES.md").write_text(
        f"# Funktioner i ForeverQuestXP (v{version})\n\nLite text.\n",
        encoding="utf-8",
    )


def test_bump_semver_major_minor_patch_none() -> None:
    assert bv.bump_semver("0.16.0", "patch") == "0.16.1"
    assert bv.bump_semver("0.16.1", "minor") == "0.17.0"
    assert bv.bump_semver("0.16.1", "major") == "1.0.0"
    assert bv.bump_semver("1.4.9", "major") == "2.0.0"
    assert bv.bump_semver("1.4.9", "none") == "1.4.9"

    with pytest.raises(ValueError):
        bv.parse_semver("v0.16.0")
    with pytest.raises(ValueError):
        bv.bump_semver("0.16.0", "invalid")


def test_determine_bump_conventional_commits() -> None:
    d_major_bang = bv.determine_bump("feat(db)!: new SavedVariables schema")
    assert d_major_bang.level == "major"
    assert d_major_bang.conventional_type == "feat"
    assert d_major_bang.scope == "db"

    d_major_footer = bv.determine_bump(
        "refactor(core): change format",
        body="Some context\n\nBREAKING CHANGE: Requires new export in MCP",
    )
    assert d_major_footer.level == "major"
    assert "Requires new export in MCP" in d_major_footer.breaking_notes

    d_minor = bv.determine_bump("feat(hud): add XP graph")
    assert d_minor.level == "minor"

    for title in [
        "fix(gear): verify equip result (#27)",
        "perf(collector): cache quest index",
        "refactor(ui): extract helper function",
        "revert: revert change",
    ]:
        assert bv.determine_bump(title).level == "patch", title

    for title in [
        "docs: update README",
        "ci: add CodeQL",
        "chore: clean up comments",
        "test: add unit tests",
        "style: format code",
        "build: update tooling",
    ]:
        assert bv.determine_bump(title).level == "none", title


def test_determine_bump_label_overrides() -> None:
    # Label forces major even on docs PR
    d = bv.determine_bump("docs: breaking rename", labels=["bump:major"])
    assert d.level == "major"
    assert d.source == "label"

    # Label forces minor on fix PR
    d = bv.determine_bump("fix(ui): new layout", labels=["bump:minor"])
    assert d.level == "minor"

    # Label forces patch on ci PR
    d = bv.determine_bump("ci: update workflow", labels=["bump:patch"])
    assert d.level == "patch"

    # bump:none overrides even breaking change!
    d = bv.determine_bump("feat!: major rewrite", labels=["bump:major", "bump:none"])
    assert d.level == "none"
    assert d.source == "label"


def test_determine_bump_commit_fallback_and_non_conventional() -> None:
    d = bv.determine_bump(
        "Update gear logic",
        commit_messages=["chore: wip", "feat(gear): support enchant weighting"],
    )
    assert d.level == "minor"
    assert d.source == "conventional-commits"

    d_breaking = bv.determine_bump(
        "Big update",
        commit_messages=["fix: part 1\n\nBREAKING-CHANGE: old schema version removed"],
    )
    assert d_breaking.level == "major"
    assert d_breaking.source == "breaking-footer"

    d_none = bv.determine_bump("Regular title without prefix")
    assert d_none.level == "none"
    assert d_none.source == "fallback"


def test_is_release_pr() -> None:
    assert bv.is_release_pr(head_ref="chore/release-auto-bump")
    assert bv.is_release_pr(title="chore(release): v0.16.2")
    assert bv.is_release_pr(labels=["release"])
    assert not bv.is_release_pr(head_ref="fix/issue-11", title="fix(gear): bug", labels=["bug"])


def test_apply_version_update_syncs_all_files(tmp_path: Path) -> None:
    _create_fake_repo(tmp_path, version="0.16.0")
    changed = bv.apply_version_update(tmp_path, "0.17.0")
    assert set(changed) == {
        "ForeverQuestXP.toc",
        "Core.lua",
        "mcp_server/foreverquestxp_mcp.py",
        "README.md",
        "README.sv.md",
        "docs/en/FEATURES.md",
        "docs/sv/FEATURES.md",
    }
    assert "## Version: 0.17.0" in (tmp_path / "ForeverQuestXP.toc").read_text(encoding="utf-8")
    assert 'ns.VERSION = "0.17.0"' in (tmp_path / "Core.lua").read_text(encoding="utf-8")
    assert 'SERVER_VERSION = "0.17.0"' in (tmp_path / "mcp_server" / "foreverquestxp_mcp.py").read_text(encoding="utf-8")
    assert "Version-v0.17.0-4cc9f0" in (tmp_path / "README.md").read_text(encoding="utf-8")
    assert "Version-v0.17.0-4cc9f0" in (tmp_path / "README.sv.md").read_text(encoding="utf-8")
    assert "(v0.17.0)" in (tmp_path / "docs" / "en" / "FEATURES.md").read_text(encoding="utf-8")
    assert "(v0.17.0)" in (tmp_path / "docs" / "sv" / "FEATURES.md").read_text(encoding="utf-8")


def test_apply_version_update_preserves_packager_placeholder(tmp_path: Path) -> None:
    _create_fake_repo(tmp_path, version="0.16.0", toc_version="@project-version@")
    changed = bv.apply_version_update(tmp_path, "0.16.1")
    assert "ForeverQuestXP.toc" not in changed
    assert "## Version: @project-version@" in (tmp_path / "ForeverQuestXP.toc").read_text(encoding="utf-8")
    assert 'ns.VERSION = "0.16.1"' in (tmp_path / "Core.lua").read_text(encoding="utf-8")


def test_plan_and_apply_accumulates_pending_release_prs(tmp_path: Path) -> None:
    _create_fake_repo(tmp_path, version="0.16.1")
    pr_body_1 = tmp_path / "pr1.md"
    notes_1 = tmp_path / "notes1.md"
    gh_out_1 = tmp_path / "out1.txt"

    rc = bv.main(
        [
            "--repo-root",
            str(tmp_path),
            "plan-and-apply",
            "--pr-number",
            "37",
            "--title",
            "fix(combat): guard secret UnitIsUnit",
            "--pr-body-out",
            str(pr_body_1),
            "--release-notes-out",
            str(notes_1),
            "--github-output",
            str(gh_out_1),
            "--date",
            "2027-01-01",
        ]
    )
    assert rc == 0
    assert "new_version=0.16.2" in gh_out_1.read_text(encoding="utf-8")
    assert "bump_level=patch" in gh_out_1.read_text(encoding="utf-8")
    assert "guard secret UnitIsUnit" in notes_1.read_text(encoding="utf-8")

    # Simulate a second PR (feat!) merging before Release PR 1 finishes merging:
    # Reset repo files back to base main (0.16.1) while keeping pr_body_1 state!
    _create_fake_repo(tmp_path, version="0.16.1")
    (tmp_path / "CHANGELOG.md").unlink()
    pr_body_2 = tmp_path / "pr2.md"
    notes_2 = tmp_path / "notes2.md"
    gh_out_2 = tmp_path / "out2.txt"

    rc2 = bv.main(
        [
            "--repo-root",
            str(tmp_path),
            "plan-and-apply",
            "--pr-number",
            "38",
            "--title",
            "feat(hud): add new HUD component",
            "--existing-pr-body-file",
            str(pr_body_1),
            "--pr-body-out",
            str(pr_body_2),
            "--release-notes-out",
            str(notes_2),
            "--github-output",
            str(gh_out_2),
            "--date",
            "2027-01-01",
        ]
    )
    assert rc2 == 0
    out2 = gh_out_2.read_text(encoding="utf-8")
    assert "new_version=0.17.0" in out2
    assert "bump_level=minor" in out2
    notes2_text = notes_2.read_text(encoding="utf-8")
    assert "#37" in notes2_text
    assert "#38" in notes2_text
    assert "### Added" in notes2_text
    assert "### Fixed" in notes2_text


def test_preview_command_outputs_markdown_and_github_outputs(tmp_path: Path) -> None:
    _create_fake_repo(tmp_path, version="0.16.1")
    labels_file = tmp_path / "labels.json"
    labels_file.write_text(json.dumps(["bump:major"]), encoding="utf-8")
    comment_out = tmp_path / "comment.md"
    gh_out = tmp_path / "gh_out.txt"

    rc = bv.main(
        [
            "--repo-root",
            str(tmp_path),
            "preview",
            "--title",
            "chore: ändra något",
            "--labels-json",
            str(labels_file),
            "--comment-out",
            str(comment_out),
            "--github-output",
            str(gh_out),
        ]
    )
    assert rc == 0
    comment = comment_out.read_text(encoding="utf-8")
    assert bv.PREVIEW_MARKER in comment
    assert "`v0.16.1` → **`v1.0.0`**" in comment
    assert "bump:major" in comment
    out = gh_out.read_text(encoding="utf-8")
    assert "bump_level=major" in out
    assert "next_version=1.0.0" in out


def test_skip_bump_for_docs_pr(tmp_path: Path) -> None:
    _create_fake_repo(tmp_path, version="0.16.1")
    gh_out = tmp_path / "gh_out.txt"
    rc = bv.main(
        [
            "--repo-root",
            str(tmp_path),
            "plan-and-apply",
            "--pr-number",
            "40",
            "--title",
            "docs: uppdatera guide",
            "--github-output",
            str(gh_out),
        ]
    )
    assert rc == 0
    out = gh_out.read_text(encoding="utf-8")
    assert "should_bump=false" in out
    assert 'ns.VERSION = "0.16.1"' in (tmp_path / "Core.lua").read_text(encoding="utf-8")


def test_apply_version_update_supports_core_init_lua(tmp_path: Path) -> None:
    _create_fake_repo(tmp_path, version="0.16.3")
    (tmp_path / "Core.lua").unlink()
    (tmp_path / "Core").mkdir(parents=True, exist_ok=True)
    (tmp_path / "Core" / "Init.lua").write_text(
        'local addonName, ns = ...\nns.VERSION = "0.16.3"\n',
        encoding="utf-8",
    )
    changed = bv.apply_version_update(tmp_path, "0.16.4")
    assert "Core/Init.lua" in changed
    assert bv.read_current_version(tmp_path) == "0.16.4"

