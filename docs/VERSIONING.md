# Automatisk Versionshantering & Release (SemVer)

ForeverQuestXP uppdaterar versionsnumret automatiskt enligt [Semantic Versioning (`MAJOR.MINOR.PATCH`)](https://semver.org/) vid varje relevant Pull Request som mergas till `main`.

---

## 1. Hur `major`, `minor` och `patch` avgörs per PR

Versionsbumpen beräknas i prioritetsordning från **PR-labels** (explicit override) och därefter **Conventional Commits** i PR-titel, PR-beskrivning och commit-meddelanden:

| Nivå | Resultat (exempel från `0.16.1`) | PR-titel (Conventional Commits) | Override-label |
| :--- | :--- | :--- | :--- |
| **Major** | `1.0.0` | `feat!: ...`, `fix(scope)!: ...` eller `BREAKING CHANGE:` / `BREAKING-CHANGE:` i PR-text eller commit | `bump:major` |
| **Minor** | `0.17.0` | `feat: ...` eller `feat(scope): ...` | `bump:minor` |
| **Patch** | `0.16.2` | `fix:`, `perf:`, `refactor:`, `revert:` | `bump:patch` |
| **Ingen bump** | oförändrad | `docs:`, `ci:`, `chore:`, `test:`, `style:`, `build:` (eller okänt format utan label) | `bump:none` |

> **Tips:** `bump:none` vinner alltid om den sätts, även om PR-titeln innehåller `feat:` eller `!:`. Om flera bump-labels (`bump:patch` + `bump:minor`) råkar sitta samtidigt väljs den högsta nivån (`major > minor > patch`).

---

## 2. Så fungerar flödet från PR till Release

1. **Förhandsvisning på öppen PR ([`version-preview.yml`](../.github/workflows/version-preview.yml)):**
   - Så fort en PR öppnas, döps om eller får nya labels/commits kommenterar botten automatiskt vilken version PR:n kommer att ge vid merge (`v0.16.1 → v0.16.2`) och varför.
2. **Automatisk Release-PR efter merge ([`version-bump.yml`](../.github/workflows/version-bump.yml)):**
   - När PR:n mergas till `main` räknar `scripts/versioning/bump_version.py` ut nästa SemVer och uppdaterar alla synkade filer:
     - `ForeverQuestXP.toc` (`## Version:` — bevarar `@project-version@` om packager-platshållare används)
     - `Core.lua` (`ns.VERSION`)
     - `mcp_server/foreverquestxp_mcp.py` (`SERVER_VERSION`)
     - `README.md` (versionsbadge)
     - `docs/FEATURES.md` (rubrikversion)
     - `CHANGELOG.md`
   - Ändringen pushas till branchen `chore/release-auto-bump` och en Release-PR (`chore(release): vX.Y.Z`) öppnas eller uppdateras. Om flera PR:er mergas tätt inpå varandra samlas de automatiskt i samma Release-PR med högsta bump-nivå och utan merge-konflikter.
3. **Verifiering, Auto-Merge, Git-tagg & GitHub Release:**
   - Workflowet triggar `Multi-Level Verification` (`verify.yml`) direkt på `chore/release-auto-bump` så att `Protect main`-kravet (`Verification Summary`) uppfylls.
   - GitHub Auto-Merge (`--squash --delete-branch`) slår ihop Release-PR:n automatiskt så fort `Verification Summary` blir grön.
   - Direkt efter merge skapas git-taggen `vX.Y.Z`, en GitHub Release med utdrag ur `CHANGELOG.md`, och CI-dashboarden (`gh-pages`) uppdateras med det nya versionsnumret.

---

## 3. Manuell bump (GitHub Actions eller lokalt)

- **Via GitHub UI:** Gå till **Actions → Automatic Version Bump & Release → Run workflow**, välj `patch`, `minor` eller `major` och ange anledning.
- **Lokalt via CLI:**
  ```bash
  python3 scripts/versioning/bump_version.py bump patch --reason "Beskrivning av ändringen"
  ```

---

## 4. Repoinställningar som krävs för helautomatisk Auto-Merge

För att Release-PR:er ska kunna skapas och auto-mergas med standard-`GITHUB_TOKEN` (utan PAT) behöver följande två inställningar vara aktiverade under **Settings**:
1. **Settings → General → Pull Requests:** ✅ *Allow auto-merge*
2. **Settings → Actions → General → Workflow permissions:** ✅ *Allow GitHub Actions to create and approve pull requests*
