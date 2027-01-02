# Automatic Versioning & Release (SemVer)

ForeverQuestXP automatically bumps its version according to [Semantic Versioning (`MAJOR.MINOR.PATCH`)](https://semver.org/) whenever a relevant Pull Request is merged to `main`.

---

## 1. How `major`, `minor`, and `patch` Are Determined per PR

The version bump is computed in priority order from **PR labels** (explicit override) and then **Conventional Commits** in the PR title, PR description, and commit messages:

| Level | Result (example from `0.16.1`) | PR Title (Conventional Commits) | Override Label |
| :--- | :--- | :--- | :--- |
| **Major** | `1.0.0` | `feat!: ...`, `fix(scope)!: ...`, or `BREAKING CHANGE:` / `BREAKING-CHANGE:` in PR body or commit | `bump:major` |
| **Minor** | `0.17.0` | `feat: ...` or `feat(scope): ...` | `bump:minor` |
| **Patch** | `0.16.2` | `fix:`, `perf:`, `refactor:`, `revert:` | `bump:patch` |
| **No bump** | unchanged | `docs:`, `ci:`, `chore:`, `test:`, `style:`, `build:` (or non-conventional without label) | `bump:none` |

> **Tip:** `bump:none` always wins if set, even when the PR title contains `feat:` or `!:`. If multiple bump labels (`bump:patch` + `bump:minor`) are present simultaneously, the highest level wins (`major > minor > patch`).

---

## 2. How the PR-to-Release Flow Works

1. **Preview on open PRs ([`version-preview.yml`](../.github/workflows/version-preview.yml)):**
   - Whenever a PR is opened, renamed, labeled, or updated with new commits, the bot posts/updates a sticky comment showing the planned version bump on merge (`v0.16.1 → v0.16.2`) and why.
2. **Automatic version bump & publishing after merge ([`version-bump.yml`](../.github/workflows/version-bump.yml)):**
   - Once merged to `main`, `scripts/versioning/bump_version.py` calculates the next SemVer, updates all synchronized files (`ForeverQuestXP.toc`, `Core/Init.lua`, `mcp_server/foreverquestxp_mcp.py`, `README.md`, `README.sv.md`, `docs/en/FEATURES.md`, `docs/sv/FEATURES.md`, and `CHANGELOG.md`), and validates them via `scripts/verify/check_architecture.py`.
   - **Mode 1 — Direct commit to `main` (no separate Release PR):** When the `RELEASE_BOT_TOKEN` secret is configured *and* the `Protect main` ruleset grants bypass (e.g. *Repository admin* or a GitHub App), `chore(release): vX.Y.Z` is pushed directly to `main`, git tag `vX.Y.Z` + GitHub Release are created immediately, and `Multi-Level Verification` + `CodeQL` + the `gh-pages` dashboard trigger automatically.
   - **Mode 2 — Automated Release PR with Auto-Merge (fallback):** If `Protect main` does not grant bypass, the workflow automatically falls back to opening/updating a Release PR on `chore/release-auto-bump` with `RELEASE_BOT_TOKEN`, running `Multi-Level Verification` (`pull_request`), auto-merging via GitHub Auto-Merge, and publishing git tag `vX.Y.Z` + GitHub Release + `gh-pages` dashboard.

---

## 3. Manual Bump (GitHub Actions or Local CLI)

- **Via GitHub UI:** Go to **Actions → Automatic Version Bump & Release → Run workflow**, choose `patch`, `minor`, or `major`, and provide a reason.
- **Locally via CLI:**
  ```bash
  python3 scripts/versioning/bump_version.py bump patch --reason "Description of the change"
  ```

---

## 4. Repository Settings & `RELEASE_BOT_TOKEN` for Full Automation

GitHub's default `GITHUB_TOKEN` has a built-in anti-recursion guard (PRs/merges performed by `GITHUB_TOKEN` do not trigger downstream `push`/`pull_request` workflows). For fully hands-free operation:

1. **Create a Fine-Grained PAT** (under GitHub → *Settings → Developer settings → Personal access tokens → Fine-grained tokens*) scoped exclusively to `capathida/ForeverQuestXP` with:
   - **Contents:** Read and write
   - **Pull requests:** Read and write
   - **Workflows:** Read and write
2. **Add the token as a repository secret:** **Settings → Secrets and variables → Actions → New repository secret** named **`RELEASE_BOT_TOKEN`**.
3. **Optional — avoid separate Release PRs completely:** Under **Settings → Rules → Rulesets → `Protect main` → Bypass list**, add **Repository admin** (or your Release GitHub App). Releases (`chore(release): vX.Y.Z`) will then push directly to `main` with automatic fallback to Release PR mode if bypass is ever removed.
4. **For Release PR mode (without bypass):** Ensure **Settings → General → Pull Requests → Allow auto-merge** is enabled.
