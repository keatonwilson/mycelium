# Stance, attribution and conversational names — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Store proposals and speakers on facts, let later statements in one meeting win, relax the name rule for implicit names, and measure it on AMI through a `claude -p` eval backend that runs on the subscription.

**Architecture:** A `stance` column on edges and support rows, and `said_by` on support rows (file format 2, migrated in place from 1). Proposal rules live in `decide_fact()`/`write_fact()`; status `proposed` is computed in `edge_rows()`. The eval backend replaces `llm_extract()`/`llm_judge()` in `inst/eval/run.R` only.

**Tech Stack:** R, DuckDB, ellmer 0.5.2, ragnar 0.4.0, testthat 3, Claude Code CLI 2.1.

**Spec:** `docs/superpowers/specs/2026-12-11-stance-attribution-design.md`

## Global Constraints

- Branch `ami-eval`; one local commit per task; never push.
- Stance values exactly `stated`, `proposed`, `decided`; anything else parses to `stated`.
- Extraction fields stay required (API limit on optional fields): "" means unknown.
- `schema_version` becomes `2L`; a version-1 graph migrates in one transaction; any other version errors as today.
- The 8 December tests in `tests/testthat/test-one-per.R` (Acme/Initech, Castellan `name_in_text`) pass unchanged.
- Facts without a stance behave exactly as today.
- CLI calls always pass `--tools "" --strict-mcp-config --mcp-config <empty json> --disable-slash-commands` (else ~354k tokens per call); never `--bare`.
- Eval: one baseline CLI run (before Task 3), one run after Task 8. If the second misses the bar, stop and report.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. A meeting where a proposal is raised and decided **in the same chunk** — the decided fact must adopt it, not add support to it (Task 5 test `same-episode adoption`).
2. A proposal **repeated** in a later meeting before any decision — adds support with the new `said_by`, stays one proposal (Task 5 test `repeated proposal`).
3. Opening a **version-1 graph read-only** — migration can't write; it must say so, not crash halfway (Task 3 test `read-only v1`).
4. An evidence quote that is **missing or occurs at the same position** as the other — order can't be told, so both stay contested; a quote occurring twice uses its first occurrence (Task 6 test `ambiguous position`).
5. A `claude -p` call that **times out or returns no `structured_output`** — counts as a failed extraction (NULL), retried like today's API failures (Task 1 self-check).

---

### Task 1: `claude -p` eval backend

**Files:**
- Create: `inst/eval/cli.R`
- Modify: `inst/eval/run.R` (source `cli.R` when `MYC_EVAL_BACKEND=cli`; Q&A and grading branch)
- Modify: `inst/eval/README.md` (one paragraph: how to run on the subscription)

**Interfaces:**
- Produces: `cli_json(prompt, schema, model, system = "") -> list | NULL` (parsed `structured_output`, NULL on any failure); `cli_schema(type) -> character` (JSON, via `ellmer:::as_json(chat_anthropic(...)$get_provider(), type)`); `cli_extract(chat, prompts, type, max_active = 10) -> list` and `cli_judge(.chat, .prompt, .type, ...) -> list`, same contracts as `llm_extract`/`llm_judge` in `R/llm.R`, installed with `utils::assignInNamespace`; `cli_answer(question, mcp_config, model, system) -> character`; `cli_grade(question, target, answer, model) -> "C" | "P" | "I"`.
- Env: `MYC_EVAL_BACKEND=cli`, `MYC_EVAL_CLI_JOBS` (default 4), `MYC_EVAL_TIMEOUT` (existing, seconds per call).

- [ ] **Step 1: Write the self-check `inst/eval/test-cli.R`**, run with a stub: set `options(myc_eval.cli_runner = function(args) <canned stdout>)` so no CLI runs. Assert: a canned `{"structured_output": {"a":"x"}}` gives `list(a = "x")`; canned non-JSON and a runner that errors (timeout) both give NULL; `cli_extract` over 3 prompts returns a length-3 list with NULL in the failed slot; the args always contain `--strict-mcp-config`, `--disable-slash-commands`, `--tools` followed by `""`, and never `--bare`.
- [ ] **Step 2: Run it; expect failure** — `Rscript inst/eval/test-cli.R` → error, `cli_json` not found.
- [ ] **Step 3: Implement `inst/eval/cli.R`.** The runner defaults to `processx::run("claude", args, timeout = MYC_EVAL_TIMEOUT, error_on_status = FALSE)`; jobs run `MYC_EVAL_CLI_JOBS` at a time with `parallel::mclapply`. Answering: write a temp MCP config with two stdio servers (`Rscript -e` running `ragnar::mcp_serve_store(store, top_k = 6)` on the store opened read-only, and `myc_mcp_server(g)` on the graph opened read-only for the mycelium arm), call `claude -p` with `--mcp-config` that file plus `--strict-mcp-config`, `--allowedTools` set to those servers' tools, the same system prompt as `run_qa()`, `--output-format json`, and read `result`. `run.R` closes its writable store and graph before Q&A in CLI mode. Grading: `--json-schema` `{grade: enum C,P,I}` with `vitals::model_graded_qa`'s partial-credit instructions. Results file gets `backend = "cli"`; cost is not recorded.
- [ ] **Step 4: Run the self-check; expect PASS.** Then a live smoke test: `MYC_EVAL_BACKEND=cli MYC_EVAL_MODEL=claude-haiku-5-5 Rscript -e 'source("inst/eval/cli.R"); str(cli_json("Say hi as JSON", "{\"type\":\"object\",\"properties\":{\"hi\":{\"type\":\"string\"}},\"required\":[\"hi\"]}", "claude-haiku-5-5"))'` → a list with `hi`.
- [ ] **Step 5: Probe the grammar limit** with the AMI schema's `extraction_type()` through `cli_json` on a one-line text; record pass/fail in the commit message.
- [ ] **Step 6: Commit** `inst/eval/cli.R inst/eval/test-cli.R inst/eval/run.R inst/eval/README.md` — "Run the eval through claude -p on the subscription".

### Task 2: Baseline run on the subscription

**Files:** Modify `inst/eval/README.md` (AMI section: a "subscription (claude -p)" row).

- [ ] **Step 1: Run** `MYC_EVAL_BACKEND=cli MYC_EVAL_SET=ami MYC_EVAL_CHUNK_SIZE=8000 MYC_EVAL_MODEL=claude-haiku-5-5 Rscript inst/eval/run.R inst/eval/results/ami-cli-base` (Ollama must be running: `ollama serve`). Expected: a results file with `graph`, `qa$ragnar`, `qa$mycelium`.
- [ ] **Step 2: Record** entities, edge recall, dates, Q&A per arm and per kind in the README table, labelled "before stance".
- [ ] **Step 3: Commit** — "Baseline the AMI eval on the subscription backend".

### Task 3: File format 2

**Files:** Modify `R/ddl.R`, `R/graph.R:39-42`; Test `tests/testthat/test-graph.R`.

**Interfaces:** Produces columns `myc_edges.stance TEXT NOT NULL DEFAULT 'stated'`, `myc_edge_support.stance TEXT NOT NULL DEFAULT 'stated'`, `myc_edge_support.said_by TEXT`; `migrate_v1(con)`.

- [ ] **Step 1: Write failing tests** in `test-graph.R`: `"a version-1 graph is migrated to version 2 on open"` — build tables with the v1 DDL (keep a `ddl_v1_frozen` copy in the test helper), set version 1, insert one edge and support row, open with `myc_graph()`; expect `meta_get(con, "schema_version") == 2L`, the edge's `stance == "stated"`, support `said_by` NA. `"read-only v1"` — same file opened `read_only = TRUE` errors with class `mycelium_error_version` and a message containing "read-only". `"version 3 still errors"` — class `mycelium_error_version`.
- [ ] **Step 2: Run** `Rscript -e 'devtools::test(filter = "graph")'` — expect the three to fail.
- [ ] **Step 3: Implement.** Add the three columns to the DDL; `schema_version <- 2L`; in `myc_graph()`, version 1 → `migrate_v1(con)` inside a transaction (two `ALTER TABLE ... ADD COLUMN` on support, one on edges, then `meta_set`), read-only connection → `myc_abort(..., "version")` saying to open it writable once. Update `write_support()` and the edge `INSERT` in `write_fact()` for the new column counts (stance from `f$stance %||% "stated"`, said_by from `f$said_by`).
- [ ] **Step 4: Run all tests** — `Rscript -e 'devtools::test()'` → only `test-live` may fail (no credit).
- [ ] **Step 5: Commit** — "File format 2: stance and said_by columns, migrated in place from 1".

### Task 4: Extract stance and speaker

**Files:** Modify `R/extract.R` (`extraction_type()`, `parse_extraction()`, `empty_facts()`), `inst/prompts/extract.md`; Test `tests/testthat/test-extract.R`.

**Interfaces:** Consumes Task 3 columns. Produces fact columns `stance` (character, one of the three) and `said_by` (character, NA when "").

- [ ] **Step 1: Failing tests:** `"stance and said_by are extracted"` — the type's relation item has `stance` as `type_enum(c("stated","proposed","decided"))` and `said_by` string; `parse_extraction` of `client_study("PAUSED", "Acme", "Tracker", "Acme paused Tracker.", stance = "proposed", said_by = "Ana")` gives `stance == "proposed"`, `said_by == "Ana"`; `stance = "maybe"` → `"stated"`; `said_by = ""` → `NA`.
- [ ] **Step 2: Run** `devtools::test(filter = "extract")` → fail.
- [ ] **Step 3: Implement**, and add prompt rules to `extract.md` under Rules: *proposed* — someone suggests, asks or floats it and the text doesn't show it agreed; *decided* — the text shows it settled; *stated* — otherwise. `said_by` — the speaker or author as the text labels them, else "".
- [ ] **Step 4: Run all tests** → pass.
- [ ] **Step 5: Commit** — "Extract each fact's stance and who said it".

### Task 5: Proposal rules

**Files:** Modify `R/temporal.R` (`decide_fact`, `candidate_edges` select `stance`, `prior_facts` carries `stance`), `R/ingest.R` (`write_fact`), `R/access.R:53` (status); Test: create `tests/testthat/test-stance.R`.

**Interfaces:** Consumes Task 4's `f$stance`, `f$said_by`. Produces status value `"proposed"` from `edge_rows()`; decision list gains `adopt` and `reject` (edge ids closed at `f$valid_from` with `invalidated_by` = new id).

Tests (each a `test_that` in `test-stance.R`, using `put()` with `stance =` passed through `contact()`'s `...`, and a `one_graph()`-style CONTACT schema with `one_per = "from"`):

- [ ] **Step 1: Write failing tests:**
  - `"a proposal closes nothing"`: Rivera current; proposal Chen → Rivera still current (`valid_to` NA), Chen status `proposed`, nothing contested.
  - `"a decision adopts its proposal"`: proposal Chen (2026-01-01), decided Chen (2026-02-01) → two edges; proposal `valid_to == 2026-02-01`, `invalidated_by` = decided edge; decided Chen `current`; Rivera closed 2026-02-01.
  - `"same-episode adoption"`: one chunk with proposal Chen then decided Chen → the decided one is a new edge and adopts the proposal.
  - `"a one_per decision rejects other proposals without a model call"`: proposals Chen and Park, decided Chen, judge = `no_conflict` → Park closed at decision date; `calls$judge` has no `resolve-edge` for Park.
  - `"a restatement rejects one_per proposals"`: Rivera current, proposal Chen, document restates Rivera → Chen closed.
  - `"repeated proposal"`: proposal Chen by "Ana", later proposal Chen by "Bo" → one edge, two support rows with `said_by` Ana and Bo, status `proposed`.
  - `"an agent can't settle a document's proposal"`: document proposal Chen; agent decided Park → proposal still open.
  - `"a restated fact with an end date closes it by authority"` (plan item 2): document Rivera; user restates Rivera with `valid_to = 2026-03-01` → Rivera `valid_to == 2026-03-01`.
- [ ] **Step 2: Run** `devtools::test(filter = "stance")` → fail.
- [ ] **Step 3: Implement.** In `decide_fact()`: early exact/same-pair returns ignore candidates with `stance == "proposed"` unless the new fact is also a proposal; a new proposal returns support (if it matches) or `list()` and never computes `forced`/`close_old`/`contest`; for a non-proposal, split candidates — proposals go only to `adopt` (duplicate/same pair) or `reject` (contradicts, or `forced` for `one_per`), gated by `authority(tier) >= authority(proposal tier)`. In `write_fact()`: support path uses `authority()` for the `valid_to` close (line `rank >= tier_rank(old_tier)`) and applies one_per rejection; insert path closes `adopt` and `reject` like `close_old`. `edge_rows()` status: `WHEN e.stance = 'proposed' THEN 'proposed'` after `superseded`, before `contested`.
- [ ] **Step 4: Run all tests** → pass.
- [ ] **Step 5: Commit** — "Proposals never close facts; decisions adopt or reject them".

### Task 6: Later statement in one source wins

**Files:** Modify `R/extract.R` (add `evidence_pos`), `R/temporal.R` (`edge_outcome`, `prior_facts`, `decide_fact`); Test `tests/testthat/test-stance.R`.

**Interfaces:** Produces fact column `evidence_pos` (integer, first match of `norm_quote(evidence)` in `norm_quote(content)`, NA if absent or ungrounded); `edge_outcome(..., same_episode = FALSE, new_pos = NA, old_pos = NA)`.

- [ ] **Step 1: Failing tests:** `"later in the same chunk wins"` — one chunk "Acme's contact is Rivera. Later: Acme's contact is Chen." with both facts same date → Rivera `valid_to == valid_from` (never current; `myc_edges(g, as_of = date)` omits it), Chen current, nothing contested. `"ambiguous position"` — evidence for one fact not in the text → both contested. `"different chunks, same date"` — still contest.
- [ ] **Step 2: Run** → fail.
- [ ] **Step 3: Implement.** In `edge_outcome`, when dates are equal and `same_episode` and both positions known and differ, return `close_old` if new is later, `close_new` if earlier. Pending candidates (`pending:<i>`) are the same episode. Make sure `decide_fact`'s `live` test and `parse_extraction`'s "same day → +1 day" rule don't reopen a zero-length fact closed this way (that rule applies only to dates the source gave).
- [ ] **Step 4: Run all tests** → pass.
- [ ] **Step 5: Commit** — "Within one source, a later statement closes an earlier one".

### Task 7: Name rule for implicit names

**Files:** Modify `R/extract.R` (`name_in_text`, the `named` column), `R/temporal.R:106`; Test `tests/testthat/test-one-per.R`.

**Interfaces:** `name_in_text(name, text, type = NULL, loose = FALSE)`; facts gain `from_named`, `to_named` (logical); `named` is computed in `decide_fact()` from those and the relation's `one_per`.

- [ ] **Step 1: Failing tests:** `"the type's own word isn't required"` — `name_in_text("Red remote", "Red Project Manager: just battery", type = "Remote")` TRUE; `name_in_text("Castellan Foods Ad Effectiveness Study", <Castellan text>, type = "Study")` still FALSE. `"the value end of a one_per relation needs one word"` — POWERED_BY(Remote → PowerSource, `one_per = "from"`): Red remote on kinetic battery (2026-01-19), then chunk "Red Project Manager: Do we have kinetic as well? No. Okay, just battery." with fact Red remote → regular battery (2026-01-26) closes kinetic. The two 8 December tests stay unchanged and pass.
- [ ] **Step 2: Run** → new tests fail.
- [ ] **Step 3: Implement:** drop words equal to `tolower(type)` or `paste0(tolower(type), "s")`; `loose = TRUE` passes when any required word is present. Anchor ends (named in `one_per`) use strict; other end of a `one_per` relation uses loose; relations without `one_per` keep both strict.
- [ ] **Step 4: Run all tests** → pass.
- [ ] **Step 5: Commit** — "Name rule: ignore the type's own word, and let a one_per value match on one word".

### Task 8: Show proposals and speakers

**Files:** Modify `R/format.R` (`fact_lines`, print marks), `R/access.R` (support `said_by` and `stance` in `edge_rows`), `R/commons-adapter.R:30`, `R/review.R:50`, `R/tools.R` (list/search filters if they drop non-current); Test `tests/testthat/test-search.R`, `test-commons.R`, `test-tools.R`.

**Interfaces:** `edge_rows()` gains `said_by` (latest support row's, NA if none) and `stance`.

- [ ] **Step 1: Failing tests:** `myc_context()` of a proposal by Ana contains `"[proposed by Ana, 2026-03-16]"` (spec format: `[proposed by X, date] fact`); a decided fact that adopted Bo's proposal shows `decided by <X>` and `raised by Bo`; `myc_commons_context()` writes no line for a proposal; `myc_review_queue()` doesn't list an open proposal as orphaned when its source is current; `myc_search()` returns open proposals.
- [ ] **Step 2: Run** → fail.
- [ ] **Step 3: Implement.** Print mark for `proposed`: `cli::col_cyan("?")`. Commons keeps `status == "current"` (excludes proposals by construction). Review orphan check: `status %in% c("current", "proposed")`.
- [ ] **Step 4: Run all tests and `devtools::check()`** → 0 errors except `test-live` without credit; 0 warnings.
- [ ] **Step 5: Commit** — "Show proposals and who said them; keep them out of commons".

### Task 9: Measure on AMI

**Files:** Modify `inst/eval/README.md`.

- [ ] **Step 1: Run** the Task 2 command with output `inst/eval/results/ami-cli-stance`.
- [ ] **Step 2: Compare** with the baseline: overall per arm, `change` and `proposal` kinds. Bar: mycelium ≥ ragnar overall, and `change` and `proposal` both above baseline.
- [ ] **Step 3: Write** the row and a short "what changed / what still loses" list in the AMI section. If the bar is missed, stop here and report.
- [ ] **Step 4: Dry-run the base and hard sets** (`MYC_EVAL_DRY=1`) → same call counts as before (20 and 114).
- [ ] **Step 5: Commit** — "AMI with stance: results".
