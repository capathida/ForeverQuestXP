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
2. **Automatisk version-bump & publicering efter merge ([`version-bump.yml`](../.github/workflows/version-bump.yml)):**
   - När PR:n mergas till `main` räknar `scripts/versioning/bump_version.py` ut nästa SemVer, uppdaterar alla synkade filer (`ForeverQuestXP.toc`, `Core/Init.lua`, `mcp_server/foreverquestxp_mcp.py`, `README.md`, `docs/FEATURES.md` och `CHANGELOG.md`) och validerar med `scripts/verify/check_architecture.py`.
   - **Läge 1 — Direkt commit till `main` (ingen separat Release-PR):** Om secret `RELEASE_BOT_TOKEN` är satt *och* rulesetet `Protect main` har bypass aktiverat (t.ex. *Repository admin* eller en GitHub App) pushas release-commiten `chore(release): vX.Y.Z` direkt till `main`, git-tagg `vX.Y.Z` + GitHub Release skapas omedelbart och `Multi-Level Verification` + `CodeQL` + `gh-pages`-dashboard triggas automatiskt.
   - **Läge 2 — Automatisk Release-PR med Auto-Merge (fallback):** Om `Protect main` inte har bypass aktiverat faller workflowet automatiskt tillbaka till att öppna/uppdatera en Release-PR på `chore/release-auto-bump` med `RELEASE_BOT_TOKEN`, köra `Multi-Level Verification` (`pull_request`), auto-merga via GitHub Auto-Merge och sedan publicera git-tagg `vX.Y.Z` + GitHub Release + `gh-pages`-dashboard.

---

## 3. Manuell bump (GitHub Actions eller lokalt)

- **Via GitHub UI:** Gå till **Actions → Automatic Version Bump & Release → Run workflow**, välj `patch`, `minor` eller `major` och ange anledning.
- **Lokalt via CLI:**
  ```bash
  python3 scripts/versioning/bump_version.py bump patch --reason "Beskrivning av ändringen"
  ```

---

## 4. Repoinställningar & `RELEASE_BOT_TOKEN` för 100% helautomatiskt flöde

GitHubs standard-`GITHUB_TOKEN` har en inbyggd anti-rekursionsspärr (PR:er/merges gjorda av `GITHUB_TOKEN` hamnar i `action_required` och triggar inte efterföljande `push`/`pull_request`-flöden). För helt handfri körning:

1. **Skapa en Fine-Grained PAT** (under GitHub → *Settings → Developer settings → Personal access tokens → Fine-grained tokens*) begränsad till enbart repot `capathida/ForeverQuestXP` med:
   - **Contents:** Read and write
   - **Pull requests:** Read and write
   - **Workflows:** Read and write
2. **Lägg in tokenen som repo-secret:** **Settings → Secrets and variables → Actions → New repository secret** med namnet **`RELEASE_BOT_TOKEN`**.
3. **Valfritt — slippa separata Release-PR:er helt:** Under **Settings → Rules → Rulesets → `Protect main` → Bypass list**, lägg till **Repository admin** (eller din Release GitHub App). Då pushas `chore(release): vX.Y.Z` direkt till `main` utan extra PR:er (med automatisk fallback till Release-PR om bypass stängs av).
4. **För Release-PR-läget (utan bypass):** Kontrollera att **Settings → General → Pull Requests → Allow auto-merge** är aktiverat.
