#!/usr/bin/env python3
"""
ForeverQuestXP Local MCP Server (Stdio JSON-RPC 2.0, zero external dependencies).

Reads WoW Forever SavedVariables (ForeverQuestXP.lua) read-only and exposes live
character, quest, chain, zone, and XP/hour tools to Antigravity via MCP.
"""

from __future__ import annotations

import datetime
import json
import os
import re
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

SERVER_NAME = "foreverquestxp"
SERVER_VERSION = "0.17.1"
DEFAULT_WTF_ROOT = r"C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account"
SNAPSHOT_READ_RETRIES = 3
SNAPSHOT_RETRY_DELAY_SECONDS = 0.15

_SIMPLE_LUA_ESCAPES: Dict[str, bytes] = {
    "n": b"\n",
    "r": b"\r",
    "t": b"\t",
    "a": b"\a",
    "b": b"\b",
    "f": b"\f",
    "v": b"\v",
    '"': b'"',
    "'": b"'",
    "\\": b"\\",
}


# ============================================================================
# SavedVariables Lua String Extractor (100% read-only, handles Unicode & escapes)
# ============================================================================

def _extract_lua_string_field(content: str, key: str) -> Optional[str]:
    """Extract a Lua string literal assigned to `["<key>"] = "..."`."""
    pattern = rf'\["{re.escape(key)}"\]\s*=\s*"'
    m = re.search(pattern, content)
    if not m:
        return None

    i = m.end()
    n = len(content)
    raw = bytearray()
    while i < n:
        ch = content[i]
        if ch == "\\":
            if i + 1 >= n:
                break
            nxt = content[i + 1]
            escaped = _SIMPLE_LUA_ESCAPES.get(nxt)
            if escaped is not None:
                raw.extend(escaped)
                i += 2
            elif "0" <= nxt <= "9":
                digits = nxt
                j = i + 2
                while j < n and len(digits) < 3 and "0" <= content[j] <= "9":
                    digits += content[j]
                    j += 1
                code = int(digits)
                if 0 <= code <= 255:
                    raw.append(code)
                i = j
            else:
                raw.extend(nxt.encode("utf-8"))
                i += 2
        elif ch == '"':
            return raw.decode("utf-8", errors="replace")
        else:
            start = i
            i += 1
            while i < n and content[i] not in ("\\", '"'):
                i += 1
            raw.extend(content[start:i].encode("utf-8"))
    return None


def _discover_char_files(wtf_root: Path) -> List[Path]:
    """Find per-character ForeverQuestXP.lua files sorted by newest mtime first."""
    if not wtf_root.exists():
        return []
    candidates: List[Tuple[float, Path]] = []
    for p in wtf_root.rglob("ForeverQuestXP.lua"):
        # Per-character SavedVariables live inside Account/<ACC>/<...>/<Char>/SavedVariables/ForeverQuestXP.lua
        # Global SavedVariables live directly inside Account/<ACC>/SavedVariables/ForeverQuestXP.lua
        try:
            rel_parts = p.relative_to(wtf_root).parts
            if len(rel_parts) >= 4 and p.parent.name == "SavedVariables":
                candidates.append((p.stat().st_mtime, p))
        except OSError:
            continue
    candidates.sort(key=lambda pair: pair[0], reverse=True)
    return [p for _, p in candidates]


def _read_snapshot_file(
    path: Path,
    *,
    retries: Optional[int] = None,
    retry_delay: Optional[float] = None,
) -> Tuple[Optional[Dict[str, Any]], Optional[float], bool, Optional[str]]:
    """Read and parse a character SavedVariables file with short retries for concurrent WoW writes.

    Returns ``(snapshot, mtime, has_char_db, json_error)``:
    - ``snapshot``: parsed JSON dict if successful, else ``None``.
    - ``mtime``: modification timestamp from ``stat()`` on the last attempt, or ``None`` on ``OSError``.
    - ``has_char_db``: whether ``ForeverQuestXPCharDB`` appeared in the last read.
    - ``json_error``: error string if ``mcpSnapshotJSON`` was found but could not be parsed as a JSON object.
    """
    max_retries = SNAPSHOT_READ_RETRIES if retries is None else max(0, retries)
    delay = SNAPSHOT_RETRY_DELAY_SECONDS if retry_delay is None else max(0.0, retry_delay)

    last_mtime: Optional[float] = None
    last_has_char_db = False
    last_json_error: Optional[str] = None

    for attempt in range(max_retries + 1):
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
            mtime = path.stat().st_mtime
        except OSError:
            last_mtime = None
            last_has_char_db = False
            last_json_error = None
        else:
            last_mtime = mtime
            last_has_char_db = "ForeverQuestXPCharDB" in text
            last_json_error = None
            if last_has_char_db:
                raw_json = _extract_lua_string_field(text, "mcpSnapshotJSON")
                if raw_json:
                    try:
                        data = json.loads(raw_json)
                    except json.JSONDecodeError as exc:
                        last_json_error = f"Kunde inte tolka mcpSnapshotJSON i {path}: {exc}"
                    else:
                        if isinstance(data, dict):
                            return data, mtime, True, None
                        last_json_error = f"Kunde inte tolka mcpSnapshotJSON i {path}: förväntade JSON-objekt"

        if attempt < max_retries and delay > 0:
            time.sleep(delay)

    return None, last_mtime, last_has_char_db, last_json_error


def _load_snapshot(character_filter: Optional[str] = None) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
    wtf_root = Path(os.environ.get("WOW_FOREVER_WTF", DEFAULT_WTF_ROOT))
    files = _discover_char_files(wtf_root)
    if not files:
        return None, (
            f"Hittade inga karaktärs-SavedVariables under {wtf_root}. "
            "Kontrollera att ForeverQuestXP är aktivt i WoW Forever och kör /reload i spelet."
        )

    matched_files = files
    if character_filter:
        needle = character_filter.strip().lower()
        filtered = [p for p in files if needle in p.parent.parent.name.lower()]
        if not filtered:
            return None, f"Ingen karaktär matchade '{character_filter}'. Kör wow_list_characters för att se tillgängliga karaktärer."
        matched_files = filtered

    found_legacy_file = None
    for path in matched_files:
        data, mtime, has_char_db, json_err = _read_snapshot_file(path)
        if data is not None and mtime is not None:
            age_secs = max(0, int(datetime.datetime.now().timestamp() - mtime))
            data["_meta"] = {
                "file": str(path),
                "fileModifiedIso": datetime.datetime.fromtimestamp(mtime).strftime("%Y-%m-%d %H:%M:%S"),
                "ageSeconds": age_secs,
            }
            return data, None
        if json_err:
            return None, json_err
        if has_char_db:
            found_legacy_file = path

    if found_legacy_file:
        return None, (
            f"Hittade {found_legacy_file}, men filen saknar v0.7.0 MCP-snapshot ännu. "
            "Kör /reload i WoW Forever en gång så skrivs snapshoten direkt till disk!"
        )
    return None, "Ingen giltig ForeverQuestXPCharDB-fil hittades."


def _list_all_characters() -> List[Dict[str, Any]]:
    wtf_root = Path(os.environ.get("WOW_FOREVER_WTF", DEFAULT_WTF_ROOT))
    out: List[Dict[str, Any]] = []
    for path in _discover_char_files(wtf_root):
        snap, mtime, _, _ = _read_snapshot_file(path)
        if mtime is None:
            continue
        entry: Dict[str, Any] = {
            "folder": path.parent.parent.name,
            "file": str(path),
            "lastModified": datetime.datetime.fromtimestamp(mtime).strftime("%Y-%m-%d %H:%M:%S"),
            "hasSnapshot": snap is not None,
        }
        if snap is not None:
            ch = snap.get("character") or {}
            if isinstance(ch, dict):
                entry.update({
                    "name": ch.get("name"),
                    "realm": ch.get("realm"),
                    "class": ch.get("class"),
                    "level": ch.get("level"),
                    "zone": ch.get("zone"),
                    "addonVersion": snap.get("version"),
                })
        out.append(entry)
    return out


# ============================================================================
# MCP Tool Definitions & Handlers
# ============================================================================

TOOLS: List[Dict[str, Any]] = [
    {
        "name": "wow_list_characters",
        "description": "Lista alla WoW Forever-karaktärer som har ForeverQuestXP SavedVariables-data på datorn, sorterade efter senast synkade.",
        "inputSchema": {
            "type": "object",
            "properties": {},
        },
    },
    {
        "name": "wow_get_status",
        "description": "Hämta karaktärens live-status från WoW Forever: level, klass, ras, zon, koordinater, XP, stabiliserad XP/timme (Quests vs Monster), antal dödade mobs, Smart Coach-tips och hur gammal synken är.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {
                    "type": "string",
                    "description": "Valfritt karaktärsnamn om du spelar flera karaktärer (lämna tomt för senast spelade).",
                },
            },
        },
    },
    {
        "name": "wow_get_active_quests",
        "description": "Hämta alla aktiva quests i karaktärens quest log med XP, målprogress, målområde/inlämnings-NPC, koordinater, avstånd och överlappande 'Gör ihop'-kluster.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
                "hide_dungeons": {"type": "boolean", "description": "Dölj dungeon/raid-quests (default false)."},
                "solo_only": {"type": "boolean", "description": "Visa endast solo-quests (döljer dungeon, grupp och elit-quests t.ex. 31+)."},
                "ready_only": {"type": "boolean", "description": "Visa endast quests som är klara att lämna in."},
            },
        },
    },
    {
        "name": "wow_get_nearby_quests",
        "description": "Hämta ej tagna quests nära karaktären eller som delar målområde med aktiva quests (perfekt innan man beger sig ut i ett område).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
                "max_distance_yards": {"type": "number", "description": "Max avstånd i yards från karaktären (valfritt)."},
                "current_zone_only": {"type": "boolean", "description": "Endast quests i nuvarande zon."},
                "overlap_only": {"type": "boolean", "description": "Endast ej tagna quests som delar målområde med dina aktiva quests."},
                "hide_dungeons": {"type": "boolean", "description": "Dölj dungeon/raid-quests (default false)."},
                "solo_only": {"type": "boolean", "description": "Visa endast solo-quests (döljer dungeon, grupp och elit-quests t.ex. 31+)."},
                "limit": {"type": "integer", "description": "Max antal resultat (default 25)."},
            },
        },
    },
    {
        "name": "wow_get_best_chains",
        "description": "Hämta de bästa quest-serierna rankade på kvarvarande kedje-XP, inklusive full steg-för-steg-lista och vilket steg karaktären är på.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
                "zone": {"type": "string", "description": "Filtrera på zonnamn (delsträng, skiftlägesokänslig)."},
                "hide_dungeons": {"type": "boolean", "description": "Dölj dungeon/raid-serier (default false)."},
                "solo_only": {"type": "boolean", "description": "Visa endast solo-serier (döljer dungeon, grupp och elit-serier)."},
                "unpicked_only": {"type": "boolean", "description": "Visa endast serier du inte har aktiva i quest loggen."},
                "limit": {"type": "integer", "description": "Max antal serier (default 15)."},
            },
        },
    },
    {
        "name": "wow_get_best_zones",
        "description": "Hämta rankade zoner i WoW Forever utifrån total tillgänglig quest-XP, antal levels zonen motsvarar, antal quests/serier och avstånd.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
                "sort_by": {
                    "type": "string",
                    "enum": ["totalXP", "distance", "available"],
                    "description": "Sortering: totalXP (default), distance eller available.",
                },
                "limit": {"type": "integer", "description": "Max antal zoner (default 15)."},
            },
        },
    },
    {
        "name": "wow_get_gear",
        "description": "Hämta karaktärens nuvarande utrustning (alla slots med iLvl, stats, rustningstyp och status), svagaste slots som bör bytas ut, matchande quest-uppgraderingar (aktiva & tillgängliga) samt konkreta AH-köpråd (kategori, level-intervall, bästa suffix & budget) + nuvarande guld.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
                "weak_only": {"type": "boolean", "description": "Visa endast svaga/tomma slots som behöver uppgraderas (default false)."},
            },
        },
    },
    {
        "name": "wow_get_professions",
        "description": "Hämta Mining & Engineering-skill, alla material i både Bag & Bank (med behåll/smält/sälj-på-AH-bedömning), exakta nästa recept att crafta för snabbast skill + vinst, rekommenderade Mining-zoner samt hela bankinnehållet.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
            },
        },
    },
    {
        "name": "wow_get_dungeons",
        "description": "Hämta samlade dungeon-paket nära karaktärens level: hur många quests man redan har vs saknar (inkl. hämtnings-NPC), total quest-XP och passande gear-uppgraderingar.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
            },
        },
    },
    {
        "name": "wow_check_completed",
        "description": "Kontrollera om specifika quest-ID:n är avklarade, se totalt antal gjorda quests och senast inlämnade quests.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "character": {"type": "string", "description": "Valfritt karaktärsnamn."},
                "quest_ids": {
                    "type": "array",
                    "items": {"type": "integer"},
                    "description": "Lista med quest-ID:n att kontrollera om karaktären gjort.",
                },
            },
        },
    },
]


def _handle_tool_call(name: str, args: Dict[str, Any]) -> Tuple[Any, bool]:
    if name == "wow_list_characters":
        return {"characters": _list_all_characters()}, False

    snap, err = _load_snapshot(args.get("character"))
    if err or not snap:
        return {"error": err or "Kunde inte läsa snapshot."}, True

    if name == "wow_get_status":
        gear = snap.get("gear") or {}
        prof = snap.get("professions") or {}
        return {
            "meta": snap.get("_meta"),
            "version": snap.get("version"),
            "dbBackend": snap.get("dbBackend"),
            "character": snap.get("character"),
            "hud": snap.get("hud"),
            "activeSummary": snap.get("activeSummary"),
            "completedCount": snap.get("completedCount"),
            "filteredNotices": snap.get("filteredNotices", []),
            "gearSummary": {
                "avgIlvl": gear.get("avgIlvl"),
                "weakCount": gear.get("weakCount"),
                "urgentCount": gear.get("urgentCount"),
                "bagUpgradeCount": gear.get("bagUpgradeCount", 0),
                "moneyCopper": gear.get("moneyCopper"),
                "primaryArmor": gear.get("primaryArmor"),
            } if gear else None,
            "professionsSummary": {
                "mining": f"{prof.get('miningRank', 0)}/{prof.get('miningMax', 0)}",
                "engineering": f"{prof.get('engRank', 0)}/{prof.get('engMax', 0)}",
                "bankSyncedAt": prof.get("bankSyncedAt", 0),
                "craftableNow": prof.get("craftableNow", 0),
                "sellableCount": prof.get("sellableCount", 0),
            } if prof else None,
            "autoRoute": snap.get("autoRoute"),
            "combat": snap.get("combat"),
        }, False

    if name == "wow_get_active_quests":
        items = list(snap.get("activeQuests", []))
        if args.get("hide_dungeons"):
            items = [q for q in items if not q.get("isDungeon")]
        if args.get("solo_only"):
            items = [q for q in items if not q.get("isDungeon") and not q.get("isGroup") and not q.get("isElite")]
        if args.get("ready_only"):
            items = [q for q in items if q.get("complete")]
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character", {}).get("name"),
            "summary": snap.get("activeSummary"),
            "count": len(items),
            "activeQuests": items,
        }, False

    if name == "wow_get_nearby_quests":
        items = list(snap.get("nearbyQuests", []))
        if args.get("hide_dungeons"):
            items = [q for q in items if not q.get("isDungeon")]
        if args.get("solo_only"):
            items = [q for q in items if not q.get("isDungeon") and not q.get("isGroup") and not q.get("isElite")]
        if args.get("current_zone_only"):
            items = [q for q in items if q.get("isCurrentZone")]
        if args.get("overlap_only"):
            items = [q for q in items if q.get("overlapsActive")]
        max_dist = args.get("max_distance_yards")
        if max_dist is not None:
            items = [q for q in items if q.get("distYards") is not None and q["distYards"] <= float(max_dist)]
        limit = max(0, int(args.get("limit") or 25))
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character"),
            "count": len(items[:limit]),
            "totalMatched": len(items),
            "nearbyQuests": items[:limit],
            "filteredNotices": snap.get("filteredNotices", []),
        }, False

    if name == "wow_get_best_chains":
        items = list(snap.get("bestChains", []))
        zone_q = (args.get("zone") or "").strip().lower()
        if zone_q:
            items = [c for c in items if zone_q in (c.get("zone") or "").lower()]
        if args.get("hide_dungeons"):
            items = [c for c in items if not c.get("isDungeon")]
        if args.get("solo_only"):
            items = [c for c in items if not c.get("isDungeon") and not c.get("isGroup") and not c.get("isElite")]
        if args.get("unpicked_only"):
            items = [c for c in items if not c.get("isActive")]
        limit = max(0, int(args.get("limit") or 15))
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character", {}).get("name"),
            "count": len(items[:limit]),
            "totalMatched": len(items),
            "bestChains": items[:limit],
        }, False

    if name == "wow_get_best_zones":
        items = list(snap.get("bestZones", []))
        sort_by = args.get("sort_by") or "totalXP"
        if sort_by == "distance":
            items.sort(key=lambda z: z.get("distYards") if z.get("distYards") is not None else 9999999)
        elif sort_by == "available":
            items.sort(key=lambda z: z.get("available", 0), reverse=True)
        else:
            items.sort(key=lambda z: z.get("totalXP", 0), reverse=True)
        limit = max(0, int(args.get("limit") or 15))
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character", {}).get("name"),
            "count": len(items[:limit]),
            "bestZones": items[:limit],
        }, False

    if name == "wow_get_gear":
        gear = snap.get("gear")
        if not gear:
            return {
                "meta": snap.get("_meta"),
                "error": "Utrustningsdata saknas i snapshoten ännu. Kör /reload i WoW Forever (v0.8.0+) så sparas din utrustning!",
            }, True
        slots = list(gear.get("slots", []))
        if args.get("weak_only"):
            slots = [s for s in slots if (s.get("urgency") or 0) >= 1]
        copper = int(gear.get("moneyCopper") or 0)
        money_str = f"{copper // 10000}g {(copper % 10000) // 100}s {copper % 100}c"
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character"),
            "money": money_str,
            "moneyCopper": copper,
            "avgIlvl": gear.get("avgIlvl"),
            "weakCount": gear.get("weakCount"),
            "urgentCount": gear.get("urgentCount"),
            "bagUpgradeCount": gear.get("bagUpgradeCount", 0),
            "primaryArmor": gear.get("primaryArmor"),
            "bestSuffixes": gear.get("bestSuffixes"),
            "statHint": gear.get("statHint"),
            "slots": slots,
            "ahShoppingList": gear.get("ahShoppingList", []),
        }, False

    if name == "wow_get_professions":
        prof = snap.get("professions")
        if not prof:
            return {
                "meta": snap.get("_meta"),
                "error": "Yrkesdata saknas i snapshoten ännu. Kör /reload i WoW Forever (v0.11.0+) och öppna gärna din bank en gång så synkas allt!",
            }, True
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character"),
            "mining": f"{prof.get('miningRank', 0)}/{prof.get('miningMax', 0)}",
            "engineering": f"{prof.get('engRank', 0)}/{prof.get('engMax', 0)}",
            "firstAid": f"{prof.get('firstAidRank', 0)}/{prof.get('firstAidMax', 0)}",
            "bankSyncedAt": prof.get("bankSyncedAt", 0),
            "miningZones": prof.get("miningZones", ""),
            "craftableNow": prof.get("craftableNow", 0),
            "sellableCount": prof.get("sellableCount", 0),
            "totalSellCopper": prof.get("totalSellCopper", 0),
            "recommendations": prof.get("recommendations", []),
            "materials": prof.get("materials", []),
            "bankItems": prof.get("bankItems", []),
        }, False

    if name == "wow_get_dungeons":
        packs = snap.get("dungeonPacks")
        if packs is None:
            return {
                "meta": snap.get("_meta"),
                "error": "Dungeon-paket saknas i snapshoten ännu. Kör /reload i WoW Forever (v0.14.0+).",
            }, True
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character"),
            "count": len(packs),
            "dungeonPacks": packs,
        }, False

    if name == "wow_check_completed":
        completed_set = set(snap.get("completedQuestIDs", []))
        checked: Dict[str, bool] = {}
        for qid in args.get("quest_ids") or []:
            checked[str(qid)] = int(qid) in completed_set
        return {
            "meta": snap.get("_meta"),
            "character": snap.get("character", {}).get("name"),
            "completedCount": snap.get("completedCount", len(completed_set)),
            "checked": checked,
            "recentCompleted": snap.get("recentCompleted", []),
        }, False

    return {"error": f"Okänt verktyg: {name}"}, True


# ============================================================================
# Stdio JSON-RPC 2.0 Transport Loop (MCP)
# ============================================================================

def _send(obj: Dict[str, Any]) -> None:
    line = json.dumps(obj, ensure_ascii=False)
    sys.stdout.write(line + "\n")
    sys.stdout.flush()


def main() -> None:
    if hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8")
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")

    for raw_line in sys.stdin:
        raw_line = raw_line.strip()
        if not raw_line:
            continue
        try:
            req = json.loads(raw_line)
        except json.JSONDecodeError as exc:
            _send({
                "jsonrpc": "2.0",
                "id": None,
                "error": {"code": -32700, "message": f"Parse error: {exc}"},
            })
            continue

        if not isinstance(req, dict):
            _send({
                "jsonrpc": "2.0",
                "id": None,
                "error": {"code": -32600, "message": "Invalid Request: expected JSON object"},
            })
            continue

        # Notifications have no "id" member -> no response
        if "id" not in req:
            continue

        req_id = req.get("id")
        method = req.get("method")
        params = req.get("params")
        if params is None:
            params = {}
        elif not isinstance(params, dict):
            _send({
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32602, "message": "Invalid params: expected JSON object"},
            })
            continue

        if method == "initialize":
            client_proto = params.get("protocolVersion") or "2024-11-05"
            _send({
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "protocolVersion": client_proto,
                    "capabilities": {
                        "tools": {},
                    },
                    "serverInfo": {
                        "name": SERVER_NAME,
                        "version": SERVER_VERSION,
                    },
                },
            })
        elif method == "ping":
            _send({"jsonrpc": "2.0", "id": req_id, "result": {}})
        elif method == "tools/list":
            _send({"jsonrpc": "2.0", "id": req_id, "result": {"tools": TOOLS}})
        elif method == "tools/call":
            tool_name = params.get("name", "")
            tool_args = params.get("arguments")
            if tool_args is None:
                tool_args = {}
            if not isinstance(tool_args, dict):
                _send({
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "error": {"code": -32602, "message": "Invalid arguments: expected JSON object"},
                })
                continue
            try:
                payload, is_err = _handle_tool_call(tool_name, tool_args)
            except Exception as exc:
                payload, is_err = {"error": f"Verktygsfel ({tool_name}): {exc}"}, True
            _send({
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "content": [
                        {
                            "type": "text",
                            "text": json.dumps(payload, ensure_ascii=False, indent=2),
                        }
                    ],
                    "isError": is_err,
                },
            })
        else:
            _send({
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {
                    "code": -32601,
                    "message": f"Method not found: {method}",
                },
            })


if __name__ == "__main__":
    main()
