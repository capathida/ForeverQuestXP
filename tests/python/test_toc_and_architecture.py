"""ForeverQuestXP Level 2: Unit tests for TOC parsing, directory discovery & architecture guardrails."""

from __future__ import annotations

import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "verify"))

import check_architecture as arch  # noqa: E402
import toc_utils  # noqa: E402


def test_parse_toc_normalizes_backslashes_and_ignores_comments(tmp_path: Path) -> None:
    toc = tmp_path / "Addon.toc"
    toc.write_text(
        "\n".join(
            [
                "## Interface: 16001",
                "## Title: ForeverQuestXP",
                "## Version: 0.16.0",
                "# Section comment",
                "",
                r"Core\Init.lua",
                r"Data\Quests.lua",
                r"Modules\Gear\AHScanner.lua",
                r"UI\Frame.lua",
                "Events.lua",
            ]
        )
        + "\n",
        encoding="utf-8",
    )

    meta, files = toc_utils.parse_toc(toc)
    assert meta["Interface"] == "16001"
    assert meta["Title"] == "ForeverQuestXP"
    assert meta["Version"] == "0.16.0"
    assert files == [
        "Core/Init.lua",
        "Data/Quests.lua",
        "Modules/Gear/AHScanner.lua",
        "UI/Frame.lua",
        "Events.lua",
    ]
    assert toc_utils.get_toc_lua_files(toc) == files


def test_iter_addon_lua_paths_finds_nested_domain_files_and_skips_tests(tmp_path: Path) -> None:
    for rel in (
        "Commands.lua",
        "Core/Init.lua",
        "Data/Gear.lua",
        "Modules/Quests/Export.lua",
        "UI/TabGear.lua",
        "tests/lua/run_lua_tests.lua",
    ):
        p = tmp_path / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("local _, ns = ...\n", encoding="utf-8")

    found = [p.relative_to(tmp_path).as_posix() for p in toc_utils.iter_addon_lua_paths(tmp_path)]
    assert found == [
        "Commands.lua",
        "Core/Init.lua",
        "Data/Gear.lua",
        "Modules/Quests/Export.lua",
        "UI/TabGear.lua",
    ]


def test_find_core_version_file_prefers_modular_init_and_falls_back_to_root(tmp_path: Path) -> None:
    assert toc_utils.find_core_version_file(tmp_path) is None

    root_core = tmp_path / "Core.lua"
    root_core.write_text('ns.VERSION = "0.16.0"\n', encoding="utf-8")
    assert toc_utils.find_core_version_file(tmp_path) == root_core

    modular_init = tmp_path / "Core" / "Init.lua"
    modular_init.parent.mkdir(parents=True)
    modular_init.write_text('ns.VERSION = "0.17.0"\n', encoding="utf-8")
    assert toc_utils.find_core_version_file(tmp_path) == modular_init


def test_repo_deploy_script_is_toc_driven_and_excludes_readme() -> None:
    errors: list[str] = []
    warnings: list[str] = []
    _, toc_files = toc_utils.parse_toc()
    arch.check_deploy_sync(toc_files, errors, warnings)
    assert errors == []
    assert warnings == []


def test_repo_version_consistency_passes_across_all_versioned_files() -> None:
    errors: list[str] = []
    warnings: list[str] = []
    meta, _ = toc_utils.parse_toc()
    ver = arch.check_version_consistency(meta, errors, warnings)
    assert ver is not None
    assert errors == []
    assert warnings == []


def test_bump_version_supports_modular_core_init(tmp_path: Path) -> None:
    sys.path.insert(0, str(REPO_ROOT / "scripts" / "versioning"))
    import bump_version

    (tmp_path / "ForeverQuestXP.toc").write_text("## Interface: 16001\n## Version: 0.16.2\nCore\\Init.lua\n", encoding="utf-8")
    core_init = tmp_path / "Core" / "Init.lua"
    core_init.parent.mkdir(parents=True)
    core_init.write_text('local _, ns = ...\nns.VERSION = "0.16.2"\n', encoding="utf-8")
    mcp = tmp_path / "mcp_server" / "foreverquestxp_mcp.py"
    mcp.parent.mkdir(parents=True)
    mcp.write_text('SERVER_VERSION = "0.16.2"\n', encoding="utf-8")
    (tmp_path / "README.md").write_text("Version-v0.16.2\n", encoding="utf-8")
    feat = tmp_path / "docs" / "FEATURES.md"
    feat.parent.mkdir(parents=True)
    feat.write_text("# Funktioner i ForeverQuestXP (v0.16.2)\n", encoding="utf-8")

    assert bump_version.read_current_version(tmp_path) == "0.16.2"
    changed = bump_version.apply_version_update(tmp_path, "0.17.0")
    assert "Core/Init.lua" in changed
    assert bump_version.read_current_version(tmp_path) == "0.17.0"


def test_l4_size_budget_and_repo_modules_stay_within_target() -> None:
    assert arch.WARN_LOC_THRESHOLD == 1000
    assert arch.MAX_LOC_CEILING == 1500

    errors: list[str] = []
    warnings: list[str] = []
    _, toc_files, modules = arch.check_toc_and_namespaces(errors, warnings)
    assert toc_files[0] == "Core/Init.lua"
    assert toc_files[-1] == "Events.lua"
    assert errors == []
    assert warnings == []
    assert len(modules) == len(toc_files)
    assert all(m["loc"] <= arch.WARN_LOC_THRESHOLD for m in modules)


def test_validate_load_order_rejects_layer_violations() -> None:
    valid = [
        "Core/Init.lua",
        "Core/WoWAPI.lua",
        "Data/Quests.lua",
        "Modules/Quests/Collector.lua",
        "UI/Widgets.lua",
        "UI/Frame.lua",
        "UI/TabDone.lua",
        "Commands.lua",
        "Events.lua",
    ]
    errors: list[str] = []
    arch.validate_load_order(valid, errors)
    assert errors == []

    # Legacy first/last files are rejected after Phase 5
    bad_edges: list[str] = []
    arch.validate_load_order(["Core.lua", "UI.lua"], bad_edges)
    assert any("First loaded file must be Core/Init.lua" in e for e in bad_edges)
    assert any("Last loaded file must be Events.lua" in e for e in bad_edges)

    # Layer inversions are rejected
    bad_layers: list[str] = []
    arch.validate_load_order(
        [
            "Core/Init.lua",
            "Data/Quests.lua",
            "Core/Map.lua",
            "UI/TabDone.lua",
            "UI/Frame.lua",
            "Modules/Quests/Collector.lua",
            "Commands.lua",
            "UI/Widgets.lua",
            "Events.lua",
        ],
        bad_layers,
    )
    assert any("Core/*.lua files must load before Data/*.lua" in e for e in bad_layers)
    assert any("Modules/*.lua files must load before UI/*.lua" in e for e in bad_layers)
    assert any("Commands.lua must load after all UI/*.lua" in e for e in bad_layers)
    assert any("UI/Widgets.lua must load before UI/Frame.lua" in e for e in bad_layers)
    assert any("UI/TabDone.lua must load after UI/Frame.lua" in e for e in bad_layers)


def test_bilingual_docs_parity_and_recursive_links(tmp_path: Path) -> None:
    (tmp_path / "README.md").write_text("[SV](README.sv.md) [Feat](docs/en/FEATURES.md)\n", encoding="utf-8")
    (tmp_path / "README.sv.md").write_text("[EN](README.md) [Feat](docs/sv/FEATURES.md)\n", encoding="utf-8")
    (tmp_path / "docs" / "en").mkdir(parents=True)
    (tmp_path / "docs" / "sv").mkdir(parents=True)
    (tmp_path / "docs" / "images").mkdir(parents=True)
    (tmp_path / "docs" / "images" / "hero.jpg").write_bytes(b"img")
    (tmp_path / "docs" / "en" / "FEATURES.md").write_text(
        "# Features in ForeverQuestXP (v0.17.1)\n![Hero](../images/hero.jpg)\n",
        encoding="utf-8",
    )
    (tmp_path / "docs" / "sv" / "FEATURES.md").write_text(
        "# Funktioner i ForeverQuestXP (v0.17.1)\n![Hero](../images/hero.jpg)\n",
        encoding="utf-8",
    )

    parity_errors: list[str] = []
    assert arch.check_bilingual_docs_parity(parity_errors, repo_root=tmp_path) == 2
    assert parity_errors == []

    link_errors: list[str] = []
    checked = arch.check_markdown_links(link_errors, repo_root=tmp_path)
    assert checked == 6
    assert link_errors == []

    # Missing Swedish counterpart triggers [DOCS-PARITY]
    (tmp_path / "docs" / "en" / "COMMANDS.md").write_text("# Commands\n", encoding="utf-8")
    parity_errors_missing: list[str] = []
    arch.check_bilingual_docs_parity(parity_errors_missing, repo_root=tmp_path)
    assert any("[DOCS-PARITY]" in e and "docs/sv/COMMANDS.md" in e for e in parity_errors_missing)


