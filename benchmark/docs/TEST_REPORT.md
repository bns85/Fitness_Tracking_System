# PulseFlow — Independent Test Report

<!-- AUDIT PROGRESS: phases done: 1 next: 2 (Event-Driven) -->

Auditor: independent tester (no memory of earlier work).
Method: only commands that were actually run are written below. Anything not run says NOT RUN and why.
Nothing in the application was modified. Created files only under `benchmark/docs/TEST_REPORT.md`,
`benchmark/audit/` and `benchmark/results/audit/`.

---

## Phase 1 — Repository and git

### 1.1 Git state (command: `git status -sb`, `git branch -a`, `git log --oneline -25`, `git stash list`, `git log origin/main..HEAD --oneline`)

| Item | Real output |
|---|---|
| Branch at start | `main`, tracking `origin/main`, **ahead 1** |
| Branch now | `audit/test-report` (created by the auditor for this report) |
| Unpushed commits | `bedba21 docs: add FINAL_REPORT.md with real benchmark data, 3 comparisons, ADR-006, 3 design patterns` (1 commit) |
| Stash list | empty (no output) |
| Local branches | `main`, `poorna/micro`, `siddharth/benchmark`, `sourabha/foundation`, `suhas/modular` |
| Remote branches | `origin/main`, `origin/poorna/micro`, `origin/suhas/modular` (`origin/HEAD -> origin/main`) |
| Merged into main | all 4 local branches are merged (`git branch --merged main` prints all of them) |
| Unmerged branches | none (`git branch --no-merged main` prints nothing) |
| Remote branches not merged | none (both remote branches are merged) |
| Tags | `day0-ready`, `hub-v1`, `modular-ready` — all three EXPECTED tags EXIST |

Note: `siddharth/benchmark` and `sourabha/foundation` exist only locally, but their content is already inside main
(all are listed by `git branch --merged main`).

### 1.2 Uncommitted files (command: `git status --porcelain`, `git diff --numstat`, `git diff --ignore-cr-at-eol`)

157 files show as ` M` (modified). **No untracked files, no staged files.**

Verification that these are NOT content changes:

```
$ git diff --ignore-cr-at-eol --stat | tail -5
(empty output)
$ git -c core.autocrlf=true diff --numstat | awk '$1!=$2' | wc -l
0
$ file Event_Driven/Event_Backend/src/server.js
... with CRLF line terminators
$ git show HEAD:Event_Driven/Event_Backend/src/server.js | file -
... UTF-8 text (LF)
```

Conclusion: all 157 "modifications" are **CRLF vs LF line endings only** (Windows checkout/editor saved the files
with Windows line endings; git stores LF). Insertions equal deletions in every file (19348 / 19348).
**No body of code was changed by these files.** They cannot be attributed to a person with certainty —
it is a Windows working-copy artefact. They were NOT committed by the auditor.

Groups affected (paths from `git status --porcelain`):
Event_Driven/Event_Backend/src (4 files), Frontend_Shared/compare.html, Microservices (60 files),
Modular_Monolith (28 files), benchmark (23 files), root `docker-compose.yml`, `docs/adr/ADR-002..005` (4 files).

### 1.3 Expected artefacts on this branch (command: `git ls-files`, `ls`)

| Artefact | Status |
|---|---|
| `Event_Driven/Event_Backend` | EXISTS |
| `Modular_Monolith/Modular_Backend` | EXISTS |
| `Microservices/` | EXISTS |
| `Frontend_Shared/` | EXISTS |
| `benchmark/contract/` | EXISTS (`contract.js`, `contract.test.js`, `API_CONTRACT.md`) |
| `benchmark/loadgen.js` + `benchmark/loadgen.selftest.js` | EXISTS (matches `benchmark/loadgen*`) |
| `benchmark/generate_dashboard.py` | EXISTS |
| Prometheus config | EXISTS (`benchmark/prometheus/prometheus.yml`) |
| Grafana config | EXISTS (`benchmark/grafana/provisioning/...`, `benchmark/grafana/dashboards/event-vs-polling.json`) |
| compose files | EXISTS: `docker-compose.yml`, `Microservices/docker-compose.micro.yml`, `Modular_Monolith/docker-compose.modular.yml`, `Modular_Monolith/docker-compose.modular-scale.yml`. **No per-style compose file for Event-Driven** (it only has a `Dockerfile`; it is defined in the root compose) |
| `docs/HYPOTHESES.md` | MISSING at `docs/` — the file lives at **`benchmark/docs/HYPOTHESES.md`** (EXISTS there) |
| `benchmark/analysis/check_panels.js` | EXISTS |

Nothing had to be looked up on another branch: every expected file is present on `main` / `audit/test-report`.

### 1.4 Safety checks (command: `git ls-files | grep -E "\.env$|node_modules|Dataset/"`)

| Check | Result |
|---|---|
| `.env` tracked | **none** (only `benchmark/results/ENVIRONMENT.md` matches the word "env") |
| `node_modules` tracked | **none** |
| `Dataset/` tracked | **YES — 29 CSV files are committed** (`Dataset/Dataset/mturkfitbit_export_*/...`). On disk `Dataset/` is **589 MB**; `.git` is **118 MB**. There is no root `.gitignore`. This is a repo-hygiene problem (Sourabha, root owner), not a secret leak |
| Secrets | `Event_Driven/Event_Backend/src/utils/seed.js:25` and `Polling/Polling_Backend/src/utils/seed.js:25` contain `password: "password123"` — a local dev seed credential only, no real secret found |
| Polling intact | **EXISTS and untouched**: 41 tracked files, folders `Polling/Polling_Backend` and `Polling/Polling_Frontend` present on disk, `git status --porcelain Polling/` empty (no modifications, no deletions) |
| Legacy results | `benchmark/results/legacy_polling/` EXISTS with `e1-run1..run5-levels.csv`, `logs/`, `screenshots/`, plus `_invalid_before_fix/`, `_invalid_demo/`, `_smoke/` subfolders |

### 1.5 Owners (from the team plan; used in the problem list later)

| Person | Scope |
|---|---|
| Sourabha | repo root, `Frontend_Shared`, Event-Driven, contract tests, integration |
| Suhas | Modular Monolith |
| Poorna | Microservices |
| Siddharth | benchmark (loadgen, Prometheus, Grafana, results) |

### Phase 1 verdict: PASS (with one hygiene warning)

- Current branch at start: `main` (ahead 1); unpushed commit `bedba21`.
- Uncommitted: 157 files, all CRLF-only, no content change.
- All expected folders/files EXIST on the branch.
- All three expected tags EXIST; all local branches merged.
- Warning: 29 Dataset CSV files (589 MB) are committed to git.

---
