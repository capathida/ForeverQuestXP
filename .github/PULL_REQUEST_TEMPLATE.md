## Summary

<!-- Briefly describe what this PR changes and why. -->

## Related Issue

<!-- Use e.g. "Closes #12" or "Relates to #4" -->
- 

## Type of Change

<!-- The PR title controls automatic SemVer per docs/VERSIONING.md (do not bump version numbers manually). -->
- [ ] `feat:` New feature (`minor`)
- [ ] `fix:` Bug fix (`patch`)
- [ ] `perf:` / `refactor:` Performance or code structure improvement (`patch`)
- [ ] `docs:` / `ci:` / `chore:` / `test:` Documentation, CI, tests, or maintenance (no bump)
- [ ] Breaking change (`!:` or `BREAKING CHANGE:` — `major`)

## Checklist

- [ ] PR title follows Conventional Commits and no version numbers were bumped manually (handled by `version-bump.yml`).
- [ ] Full verification suite passed locally (`python3 scripts/verify/run_all.py`) or in CI without errors.
- [ ] **Lua / WoW Forever (`16001`)** *(if applicable)*:
  - [ ] New/moved `.lua` files are listed in `ForeverQuestXP.toc` in valid layer order (`Core/` → `Data/` → `Modules/` → `UI/` → `Commands.lua` → `Events.lua`).
  - [ ] Modules stay within the size budget (≤ 1,000 LOC) and strictly follow Lua 5.1.
  - [ ] Potentially *Secret Values* are guarded (`issecretvalue` / `canaccessvalue` / `C_Secrets`) and `:SetAttribute` is guarded by `InCombatLockdown()`.
- [ ] **Python / MCP** *(if applicable)*: `mcp_server/foreverquestxp_mcp.py` remains strictly read-only and `pytest tests/python/` passes.
- [ ] **Documentation** *(if applicable)*: Bilingual user docs (`README.md` / `README.sv.md` and `docs/en/*.md` / `docs/sv/*.md`) and/or developer docs (`docs/*.md`) are updated in sync and all relative links are valid.

## Testing

<!-- Briefly describe how the change was verified (local tests, in-game in WoW Forever, MCP client, etc.). -->
