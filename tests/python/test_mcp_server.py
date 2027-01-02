"""ForeverQuestXP Level 2: Python unit & protocol tests for the MCP server."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
MCP_SCRIPT = REPO_ROOT / "mcp_server" / "foreverquestxp_mcp.py"
sys.path.insert(0, str(REPO_ROOT / "mcp_server"))

import foreverquestxp_mcp as mcp  # noqa: E402


def _lua_escape(text: str) -> str:
    return (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )


def _sample_snapshot(name: str = "Ljusbringare", level: int = 28) -> Dict[str, Any]:
    return {
        "version": mcp.SERVER_VERSION,
        "dbBackend": "QuestieDB",
        "character": {
            "name": name,
            "realm": "Forever",
            "class": "PALADIN",
            "level": level,
            "zone": "Duskwood",
        },
        "hud": {"xpPerHour": 18500, "questXpPerHour": 12000, "mobXpPerHour": 6500},
        "activeSummary": {"count": 2, "ready": 1, "totalXP": 4200},
        "completedCount": 145,
        "completedQuestIDs": [101, 102, 205, 999],
        "recentCompleted": [{"id": 999, "title": "The Legend of Stalvan"}],
        "filteredNotices": [],
        "activeQuests": [
            {"id": 301, "title": "Worgen in the Woods", "isDungeon": False, "isGroup": False, "isElite": False, "complete": True},
            {"id": 302, "title": "The Stockade Riots", "isDungeon": True, "isGroup": True, "isElite": True, "complete": False},
        ],
        "nearbyQuests": [
            {"id": 401, "title": "Raven Hill", "isCurrentZone": True, "overlapsActive": True, "distYards": 120, "isDungeon": False, "isGroup": False, "isElite": False},
            {"id": 402, "title": "Mor'Ladim", "isCurrentZone": True, "overlapsActive": False, "distYards": 950, "isDungeon": False, "isGroup": True, "isElite": True},
            {"id": 403, "title": "Redridge Patrol", "isCurrentZone": False, "overlapsActive": False, "distYards": 2200, "isDungeon": False, "isGroup": False, "isElite": False},
        ],
        "bestChains": [
            {"id": 501, "zone": "Duskwood", "totalXP": 9500, "isActive": False, "isDungeon": False, "isGroup": False, "isElite": False},
            {"id": 502, "zone": "Westfall", "totalXP": 7200, "isActive": True, "isDungeon": True, "isGroup": True, "isElite": True},
        ],
        "bestZones": [
            {"zone": "Duskwood", "totalXP": 28000, "available": 14, "distYards": 200},
            {"zone": "Wetlands", "totalXP": 34000, "available": 19, "distYards": 1800},
        ],
        "gear": {
            "avgIlvl": 27.4,
            "weakCount": 2,
            "urgentCount": 1,
            "bagUpgradeCount": 1,
            "moneyCopper": 54321,
            "primaryArmor": "Mail",
            "bestSuffixes": ["of the Gorilla", "of Strength"],
            "statHint": "Styrka & Stamina",
            "slots": [
                {"slot": "Head", "ilvl": 18, "urgency": 2},
                {"slot": "Chest", "ilvl": 30, "urgency": 0},
            ],
            "ahShoppingList": [{"slot": "Head", "maxCopper": 20000}],
        },
        "professions": {
            "miningRank": 125,
            "miningMax": 150,
            "engRank": 110,
            "engMax": 150,
            "firstAidRank": 140,
            "firstAidMax": 150,
            "bankSyncedAt": 1700000000,
            "miningZones": "Wetlands, Hillsbrad",
            "craftableNow": 4,
            "sellableCount": 2,
            "totalSellCopper": 15000,
            "recommendations": [],
            "materials": [],
            "bankItems": [],
        },
        "dungeonPacks": [{"name": "The Stockade", "totalXP": 12000}],
        "autoRoute": {"nextStop": "Darkshire"},
        "combat": {"role": "RET"},
    }


def _write_char_saved_vars(wtf_root: Path, account: str, realm: str, char: str, snap: Dict[str, Any] | None) -> Path:
    sv_dir = wtf_root / account / realm / char / "SavedVariables"
    sv_dir.mkdir(parents=True, exist_ok=True)
    path = sv_dir / "ForeverQuestXP.lua"
    if snap is None:
        path.write_text('ForeverQuestXPCharDB = {\n\t["legacy"] = true,\n}\n', encoding="utf-8")
    else:
        encoded = _lua_escape(json.dumps(snap, ensure_ascii=False))
        path.write_text(
            f'ForeverQuestXPCharDB = {{\n\t["mcpSnapshotJSON"] = "{encoded}",\n}}\n',
            encoding="utf-8",
        )
    return path


def test_extract_lua_string_field_escapes_and_missing():
    lua_src = (
        'ForeverQuestXPCharDB = {\n'
        '  ["sample"] = "line1\\nline2\\t\\"quoted\\"\\\\slash\\065",\n'
        '}\n'
    )
    assert mcp._extract_lua_string_field(lua_src, "sample") == 'line1\nline2\t"quoted"\\slashA'
    assert mcp._extract_lua_string_field(lua_src, "nonexistent") is None
    assert mcp._extract_lua_string_field('["unterminated"] = "abc', "unterminated") is None


def test_discover_char_files_ignores_global_and_sorts_by_mtime(tmp_path: Path):
    # Global SavedVariables (depth 3) must be ignored
    global_sv = tmp_path / "ACC1" / "SavedVariables" / "ForeverQuestXP.lua"
    global_sv.parent.mkdir(parents=True)
    global_sv.write_text("ForeverQuestXPDB = {}", encoding="utf-8")

    p_old = _write_char_saved_vars(tmp_path, "ACC1", "Forever", "OldChar", _sample_snapshot("OldChar", 12))
    p_new = _write_char_saved_vars(tmp_path, "ACC1", "Forever", "NewChar", _sample_snapshot("NewChar", 40))

    now = time.time()
    os.utime(p_old, (now - 120, now - 120))
    os.utime(p_new, (now, now))

    found = mcp._discover_char_files(tmp_path)
    assert found == [p_new, p_old]


def test_all_mcp_tools_with_valid_snapshot(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    _write_char_saved_vars(tmp_path, "ACC1", "Forever", "Ljusbringare", _sample_snapshot())
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    # 1. wow_list_characters
    res, is_err = mcp._handle_tool_call("wow_list_characters", {})
    assert not is_err
    assert len(res["characters"]) == 1
    assert res["characters"][0]["name"] == "Ljusbringare"

    # 2. wow_get_status
    res, is_err = mcp._handle_tool_call("wow_get_status", {})
    assert not is_err
    assert res["character"]["level"] == 28
    assert res["gearSummary"]["avgIlvl"] == 27.4
    assert res["professionsSummary"]["mining"] == "125/150"

    # 3. wow_get_active_quests (with filters)
    res, is_err = mcp._handle_tool_call("wow_get_active_quests", {"solo_only": True, "ready_only": True})
    assert not is_err
    assert res["count"] == 1
    assert res["activeQuests"][0]["id"] == 301

    # 4. wow_get_nearby_quests
    res, is_err = mcp._handle_tool_call(
        "wow_get_nearby_quests",
        {"current_zone_only": True, "overlap_only": True, "max_distance_yards": 300},
    )
    assert not is_err
    assert res["count"] == 1
    assert res["nearbyQuests"][0]["id"] == 401

    # 5. wow_get_best_chains
    res, is_err = mcp._handle_tool_call("wow_get_best_chains", {"zone": "dusk", "unpicked_only": True})
    assert not is_err
    assert res["count"] == 1
    assert res["bestChains"][0]["id"] == 501

    # 6. wow_get_best_zones
    res, is_err = mcp._handle_tool_call("wow_get_best_zones", {"sort_by": "distance"})
    assert not is_err
    assert res["bestZones"][0]["zone"] == "Duskwood"

    # 7. wow_get_gear
    res, is_err = mcp._handle_tool_call("wow_get_gear", {"weak_only": True})
    assert not is_err
    assert res["money"] == "5g 43s 21c"
    assert len(res["slots"]) == 1
    assert res["slots"][0]["slot"] == "Head"

    # 8. wow_get_professions
    res, is_err = mcp._handle_tool_call("wow_get_professions", {})
    assert not is_err
    assert res["engineering"] == "110/150"

    # 9. wow_get_dungeons
    res, is_err = mcp._handle_tool_call("wow_get_dungeons", {})
    assert not is_err
    assert res["count"] == 1

    # 10. wow_check_completed
    res, is_err = mcp._handle_tool_call("wow_check_completed", {"quest_ids": [101, 555]})
    assert not is_err
    assert res["checked"] == {"101": True, "555": False}

    # Unknown tool
    res, is_err = mcp._handle_tool_call("wow_does_not_exist", {})
    assert is_err
    assert "error" in res


def test_legacy_and_missing_snapshot_errors(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    # Empty dir
    _, is_err = mcp._handle_tool_call("wow_get_status", {})
    assert is_err

    # Legacy file without mcpSnapshotJSON
    _write_char_saved_vars(tmp_path, "ACC1", "Forever", "LegacyChar", None)
    res, is_err = mcp._handle_tool_call("wow_get_status", {})
    assert is_err
    assert "snapshot" in res["error"].lower()


def test_stdio_jsonrpc_protocol(tmp_path: Path):
    _write_char_saved_vars(tmp_path, "ACC1", "Forever", "Ljusbringare", _sample_snapshot())
    env = os.environ.copy()
    env["WOW_FOREVER_WTF"] = str(tmp_path)

    requests = [
        json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}}),
        json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}),  # notification -> no output
        json.dumps({"jsonrpc": "2.0", "id": 2, "method": "ping"}),
        json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/list"}),
        json.dumps({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "wow_get_status", "arguments": {}}}),
        json.dumps({"jsonrpc": "2.0", "id": 5, "method": "unknown/method"}),
        "{bad json",
    ]
    proc = subprocess.run(
        [sys.executable, str(MCP_SCRIPT)],
        input="\n".join(requests) + "\n",
        text=True,
        capture_output=True,
        env=env,
        timeout=10,
        check=True,
    )
    lines = [json.loads(line) for line in proc.stdout.strip().splitlines() if line.strip()]
    assert len(lines) == 6  # 7 inputs minus 1 notification
    assert lines[0]["result"]["serverInfo"]["name"] == mcp.SERVER_NAME
    assert lines[1]["result"] == {}
    assert len(lines[2]["result"]["tools"]) == len(mcp.TOOLS)
    assert lines[3]["result"]["isError"] is False
    assert lines[4]["error"]["code"] == -32601
    assert lines[5]["error"]["code"] == -32700


def test_extract_lua_string_field_multibyte_utf8_numeric_escapes(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    # 2-byte (åäö ÅÄÖ), 3-byte (€ —), 4-byte (🔥), mixed literal UTF-8, and invalid byte (\255)
    lua_src = (
        'ForeverQuestXPCharDB = {\n'
        '  ["swedish"] = "\\195\\165\\195\\164\\195\\182 \\195\\133\\195\\132\\195\\150",\n'
        '  ["symbols"] = "\\226\\130\\172\\226\\128\\148\\240\\159\\148\\165",\n'
        '  ["mixed"] = "Åker till \\195\\150rgrimmar \\065 \\"ok\\"\\n\\240\\159\\148\\165",\n'
        '  ["invalid"] = "ok\\255end",\n'
        '}\n'
    )
    assert mcp._extract_lua_string_field(lua_src, "swedish") == "åäö ÅÄÖ"
    assert mcp._extract_lua_string_field(lua_src, "symbols") == "€—🔥"
    assert mcp._extract_lua_string_field(lua_src, "mixed") == 'Åker till Örgrimmar A "ok"\n🔥'
    assert mcp._extract_lua_string_field(lua_src, "invalid") == "ok\ufffdend"

    # End-to-end snapshot load when WoW writes escaped UTF-8 bytes inside mcpSnapshotJSON
    snap = _sample_snapshot(name="Åke")
    snap["character"]["zone"] = "Södra Skogen"
    raw_json = json.dumps(snap, ensure_ascii=False)
    lua_escaped_bytes = []
    for ch in raw_json:
        if ch in ("\\", '"', "\n", "\r", "\t"):
            lua_escaped_bytes.append(_lua_escape(ch))
        elif ord(ch) > 127:
            for b in ch.encode("utf-8"):
                lua_escaped_bytes.append(f"\\{b:03d}")
        else:
            lua_escaped_bytes.append(ch)
    sv_dir = tmp_path / "ACC1" / "Forever" / "Ake" / "SavedVariables"
    sv_dir.mkdir(parents=True)
    (sv_dir / "ForeverQuestXP.lua").write_text(
        f'ForeverQuestXPCharDB = {{\n\t["mcpSnapshotJSON"] = "{"".join(lua_escaped_bytes)}",\n}}\n',
        encoding="utf-8",
    )
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    loaded, err = mcp._load_snapshot("Ake")
    assert err is None
    assert loaded is not None
    assert loaded["character"]["name"] == "Åke"
    assert loaded["character"]["zone"] == "Södra Skogen"


def test_load_snapshot_retries_on_oserror(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    path = _write_char_saved_vars(tmp_path, "ACC1", "Forever", "Ljusbringare", _sample_snapshot())
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    valid_text = path.read_text(encoding="utf-8")
    calls = {"count": 0}
    sleeps: list[float] = []

    def flaky_read_text(self: Path, *args: Any, **kwargs: Any) -> str:
        if self == path:
            calls["count"] += 1
            if calls["count"] <= 2:
                raise PermissionError("File locked by WoW")
            return valid_text
        return original_read_text(self, *args, **kwargs)

    original_read_text = Path.read_text
    monkeypatch.setattr(Path, "read_text", flaky_read_text)
    monkeypatch.setattr(mcp.time, "sleep", sleeps.append)

    snap, err = mcp._load_snapshot()
    assert err is None
    assert snap is not None
    assert snap["character"]["name"] == "Ljusbringare"
    assert calls["count"] == 3
    assert sleeps == [mcp.SNAPSHOT_RETRY_DELAY_SECONDS, mcp.SNAPSHOT_RETRY_DELAY_SECONDS]


def test_load_snapshot_retries_on_half_written_file_and_json_decode_error(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    path = _write_char_saved_vars(tmp_path, "ACC1", "Forever", "Ljusbringare", _sample_snapshot())
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    valid_text = path.read_text(encoding="utf-8")
    # Sequence: 1) empty file, 2) missing/unterminated mcpSnapshotJSON, 3) truncated JSON, 4) valid complete file
    responses = [
        "",
        'ForeverQuestXPCharDB = {\n\t["mcpSnapshotJSON"] = "{\\"character\\":',
        'ForeverQuestXPCharDB = {\n\t["mcpSnapshotJSON"] = "{\\"character\\": {",',
        valid_text,
    ]
    idx = {"i": 0}
    sleeps: list[float] = []
    original_read_text = Path.read_text

    def staged_read_text(self: Path, *args: Any, **kwargs: Any) -> str:
        if self == path:
            out = responses[min(idx["i"], len(responses) - 1)]
            idx["i"] += 1
            return out
        return original_read_text(self, *args, **kwargs)

    monkeypatch.setattr(Path, "read_text", staged_read_text)
    monkeypatch.setattr(mcp.time, "sleep", sleeps.append)

    snap, err = mcp._load_snapshot()
    assert err is None
    assert snap is not None
    assert snap["character"]["name"] == "Ljusbringare"
    assert idx["i"] == 4
    assert len(sleeps) == 3


def test_load_snapshot_exhausts_retries_on_persistent_json_error(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    sv_dir = tmp_path / "ACC1" / "Forever" / "BrokenChar" / "SavedVariables"
    sv_dir.mkdir(parents=True)
    (sv_dir / "ForeverQuestXP.lua").write_text(
        'ForeverQuestXPCharDB = {\n\t["mcpSnapshotJSON"] = "{not valid json",\n}\n',
        encoding="utf-8",
    )
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    sleeps: list[float] = []
    monkeypatch.setattr(mcp.time, "sleep", sleeps.append)

    snap, err = mcp._load_snapshot()
    assert snap is None
    assert err is not None
    assert "mcpSnapshotJSON" in err
    assert len(sleeps) == mcp.SNAPSHOT_READ_RETRIES


def test_list_all_characters_retries_during_concurrent_write(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    path = _write_char_saved_vars(tmp_path, "ACC1", "Forever", "Ljusbringare", _sample_snapshot("Ljusbringare", 35))
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    valid_text = path.read_text(encoding="utf-8")
    attempts = {"count": 0}
    sleeps: list[float] = []
    original_read_text = Path.read_text

    def flaky_read_text(self: Path, *args: Any, **kwargs: Any) -> str:
        if self == path:
            attempts["count"] += 1
            if attempts["count"] == 1:
                raise OSError("temporarily unavailable")
            if attempts["count"] == 2:
                return 'ForeverQuestXPCharDB = {\n\t["mcpSnapshotJSON"] = "{truncated",\n}\n'
            return valid_text
        return original_read_text(self, *args, **kwargs)

    monkeypatch.setattr(Path, "read_text", flaky_read_text)
    monkeypatch.setattr(mcp.time, "sleep", sleeps.append)

    chars = mcp._list_all_characters()
    assert len(chars) == 1
    assert chars[0]["hasSnapshot"] is True
    assert chars[0]["name"] == "Ljusbringare"
    assert chars[0]["level"] == 35
    assert attempts["count"] == 3
    assert len(sleeps) == 2


def test_stdio_jsonrpc_loop_handles_protocol_and_errors(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
):
    import io

    _write_char_saved_vars(tmp_path, "ACC1", "Forever", "Ljusbringare", _sample_snapshot("Ljusbringare", 40))
    monkeypatch.setenv("WOW_FOREVER_WTF", str(tmp_path))

    requests = [
        "",
        "{invalid json",
        "[]",
        json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}),
        json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}}),
        json.dumps({"jsonrpc": "2.0", "id": 2, "method": "ping"}),
        json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/list"}),
        json.dumps({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "wow_get_status", "arguments": {}}}),
        json.dumps({"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "wow_get_status", "arguments": "bad"}}),
        json.dumps({"jsonrpc": "2.0", "id": 6, "method": "initialize", "params": ["not-a-dict"]}),
        json.dumps({"jsonrpc": "2.0", "id": 7, "method": "unknown/method"}),
    ]
    fake_in = io.StringIO("\n".join(requests) + "\n")
    fake_out = io.StringIO()
    monkeypatch.setattr(mcp.sys, "stdin", fake_in)
    monkeypatch.setattr(mcp.sys, "stdout", fake_out)

    mcp.main()

    responses = [json.loads(line) for line in fake_out.getvalue().splitlines() if line.strip()]
    # 11 lines: 1 blank + 1 notification produce no output -> 9 responses
    assert len(responses) == 9
    assert responses[0]["error"]["code"] == -32700
    assert responses[1]["error"]["code"] == -32600

    by_id = {r["id"]: r for r in responses if r["id"] is not None}
    assert by_id[1]["result"]["serverInfo"]["name"] == mcp.SERVER_NAME
    assert by_id[1]["result"]["serverInfo"]["version"] == mcp.SERVER_VERSION
    assert by_id[2]["result"] == {}
    assert len(by_id[3]["result"]["tools"]) == len(mcp.TOOLS)
    assert by_id[4]["result"]["isError"] is False
    status_payload = json.loads(by_id[4]["result"]["content"][0]["text"])
    assert status_payload["character"]["name"] == "Ljusbringare"
    assert by_id[5]["error"]["code"] == -32602
    assert by_id[6]["error"]["code"] == -32602
    assert by_id[7]["error"]["code"] == -32601

