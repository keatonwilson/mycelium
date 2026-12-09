# mycelium v0.1: implementation plan

## Context

R has chunk retrieval (ragnar) but nothing that answers "what do we know about X now, how does it connect to Y, and what changed?" `mycelium` adds a temporal knowledge graph on top of ragnar stores, for R developers building ellmer agents. The spec is a private handoff document, which asked for this plan before any code.

**Done means:** a user can compile a ragnar store into a temporal graph, add memory, curate with an audit log, and give an ellmer agent search and remember tools, all on DuckDB.

Package location: `~/Projects/mycelium`, remote `keatonwilson/mycelium` (public). One local commit per milestone, on a branch. Push or open a PR only when Keaton asks.

### Decided with Keaton while planning

1. **Authority:** a fact auto-supersedes only facts of equal or lower tier (`human_verified > document > user > agent`). **Revised 2026-11-30:** a lower-tier claim is recorded, flagged and queued, and never changes the status of a higher-tier one. Same-tier, same-date conflicts flag both. **Revised 2026-12-05:** user and document share a rung for displacement (`authority()`), so the newer of the two wins; a user correction closes an older document fact.
2. **Grounding:** extraction returns a verbatim quote, and code checks that it occurs in the source. Ungrounded facts stay in the graph but aren't exported to commons until a person confirms them.
3. **Storage:** the graph defaults to a separate file, `<store>.mycelium.duckdb`. Co-location is opt-in.

Sources were read 2026-11-30. Nothing was installed or run in R. SQL marked "tested" ran in in-memory DuckDB 2.0.0.

---

## Status, 4 December 2026

M0 to M9 are built on branch `m0-toolchain-spike`. 1,727 test assertions pass; coverage
is 95.6% of lines and 86.2% of branches (covr 4.1); `R CMD check` with vignettes gives
0 errors, 0 warnings and 0 notes. CI workflows are written (R CMD check on macOS,
Windows and Linux; coverage; pkgdown) but have not run on GitHub yet.

**Decided along the way** (details in the sections below):

- A less trusted claim is recorded, flagged and queued, and never changes a more
  trusted fact. This replaced "contest and queue" for facts and covers attributes.
- Entity attributes are claims with provenance; the value in use is the most trusted,
  then the newest.
- Agent name matches wait for review; documents resolve against trusted names first.
- commons may cite a fact's sentence only once a person has confirmed it; otherwise the
  export quotes the source's whole sentence.
- A retracted fact stays retracted when stated again, and the restatement is queued.
  Retracting reopens what the fact had closed, or queues it if a later fact exists.
- A model confirms every embedding match by default. In the eval, wrong pairs scored
  0.96 and true aliases 0.94, so no automatic threshold is safe.
- `myc_relation(one_per = )` for relations that hold one value at a time.

**Reviews:** two fresh-context code reviews (17 and 10 findings), all reproduced and
fixed with tests that failed first.

**Evaluation** (`inst/eval/README.md`): extraction and dates are accurate on the two
synthetic corpora (fact F1 1.00, dates 99.4% on 114 notes). Answer accuracy with ragnar
alone is already 98.75% to 100% there, so mycelium's benefit to answers isn't shown yet.
On 56 real SEC 8-K filings (`vignettes/articles/sec-filings.Rmd`) the current CEO is
right for all six companies. About $27 of API spend so far.

**Verification (section 8):** 1 passes. 2 is covered by the eval runs with a real model
rather than the handoff sketch verbatim. 3 to 5 are covered by unit tests with mocks
and commons' own citation matcher, not by a live commons chat. 6 is shown by the live
resume after a credit failure, which retried only the failed chunks.

**Status, 8 December 2026** (branch `next-steps`, PR #3): 1,762 test assertions pass;
`R CMD check` gives 0 errors and 0 warnings. Since 4 December:

- Fixes: pkgdown deploys to `site/`; `one_per` can hold at both ends; month- or
  year-only dates read as their first day; extraction fields are all required (the API
  allows 24 optional ones); a failed chunk reports the API's reason, and each failed
  chunk is retried on its own; another process holding the graph gives a clear error.
- Trust: between a user and a document the newer claim wins (`authority()`); agents
  still never displace either. A fact naming something its text doesn't mention is
  contested and reviewed instead of ending other facts (Haiku sometimes files a new
  study's facts under a similar known name).
- Agents: `myc_list` returns every fact of a relation, optionally for one entity.
- Eval: a 161-note graph corpus with 63 questions (`inst/eval/make-graph.R`), cheaper
  models for answering and grading, raw extractions kept, a 120 s request timeout, and
  an overlap score for list answers. Results are in `inst/eval/README.md`.

**Next** (to reprioritize):

1. Decide what the eval is for before more runs. On the graph corpus, mycelium beats
   ragnar alone on Sonnet (92.9% vs 87.3%) and roughly ties on Haiku; the remaining
   misses are long lists, where one wrong fact in the graph costs half the credit.
   Haiku runs vary a lot (fact F1 0.95 to 0.99 with no extraction change), so a single
   run can't show a change of a few points: repeat runs, or accept the noise. The last
   run (run 6, with the name rule) scored F1 0.97 and 87% of dates right; its Q&A
   didn't finish. Not yet checked: which of its 8 contested facts the name rule caused.
2. Review list for user notes that end a document's fact: today the change is applied
   with nothing queued, so a mistaken note silently ends a correct fact. Also, a user
   restating a document fact with an end date doesn't close it (`write_fact` still
   compares `tier_rank`, not `authority`).
3. The SEC rerun (`inst/examples/sec-8k.R`, about $10 on Opus) and the article's output.
   Intel is confirmed on an Intel-only run (co-CEOs end 2025-03-18); Niccol is
   confirmed. Check that the new name rule doesn't stop a CEO change when a chunk
   names someone only by surname. "CEO of Intel Products" shows as contested, a side
   effect of `one_per` at both ends.
4. A live commons chat (verification step 5). MCP works with mcptools' client.
5. Add the `CODECOV_TOKEN` secret; turn on GitHub Pages once pkgdown has deployed.
6. A whole-package review of `main`.
7. Smaller: a relation can't mark only some values as one at a time; mcptools'
   server name can't be changed; grading calls `ellmer::parallel_chat` with 10 requests
   at once, which stalled for hours on an unstable connection; one request waited
   16 minutes although `run.R` sets `ellmer_timeout_s` to 120 (not yet explained).

## 1. Corrections to the handoff

### Versions (the doc is behind)

| Package | Doc | Current | Minimum to set |
| --- | --- | --- | --- |
| ragnar | 0.3.x | 0.4.0 | 0.4.0 |
| ellmer | – | 0.5.2 | 0.5.1 |
| commons | 0.1.1 | 0.2.0 (imports ragnar, duckdb >= 1.5.4.2) | 0.2.0 (Suggests) |
| mcptools | – | 1.0.3 | 1.0.3 (Suggests) |
| shinychat | – | 0.5.0 | not needed in v0.1 |
| duckdb | – | 2.0.1 (CRAN, 2026-11-23) | 1.5.4.2 |
| S7 | – | 1.0.0 (2026-11-19) | 0.2.0, test on 1.0.0 |

commons PR #414 is merged: `agent(client, commons(data_sources, semantic_layer, context_layer))`. rrlmgraph is not on CRAN and `davidrsch/rrlmgraph` returned 404, so I could not review it as prior art.

### Design problems and fixes

| # | Problem in the doc | Fix in this plan |
| --- | --- | --- |
| 1 | Edge lookup by "same entities and relation" cannot find "contact is Rivera" when the new fact is "contact is Chen", because the object differs. It also can't see COMMISSIONED vs PAUSED. | Candidates = same subject + relation, same object + relation, same entity pair with any relation, and the top 5 by fact embedding |
| 2 | The LLM classifies "supersedes" | The LLM returns only duplicate and contradicted indices (Graphiti's approach). Code decides the outcome from tier and dates. |
| 3 | Older news arriving late would close newer facts | Graphiti's rule: close the old edge only if `old.valid_from < new.valid_from`. If the new fact is older, it is the one stored already closed. Equal dates become contested. |
| 4 | `as_of = Sys.Date()` is midnight, so facts from later today are invisible (tested) | Default `Sys.time()`. A `Date` means the end of that day, UTC. |
| 5 | Retract sets `valid_to`, so a fact that was never true still shows as true in past `as_of` queries | Retract and correct set `expired_at` ("we no longer believe this"), excluded at every `as_of`. Supersede sets `valid_to` ("stopped being true"). |
| 6 | "Bi-temporal" lacks the second half: nothing records when we learned that a fact ended | Add `closed_at` and `expired_at`. Columns only; no `known_at` argument in v0.1. |
| 7 | `chunk_ref` as the ledger: `ragnar_store_update()` deletes and re-appends every chunk of a changed document, so ids change and everything is re-extracted | Ledger key = hash of origin + context + text. `chunk_id` is kept only as a lookup hint. |
| 8 | `support_count` counts episodes, but ragnar chunks overlap, so one sentence can count twice | Drop the column. Compute `COUNT(DISTINCT source)` over live support. |
| 9 | commons matches quotes against the **whole file** and ignores headings, and `fact` is written by a model, so "Cited" could rest on our own paraphrase | Export a fact's sentence only once a person has confirmed it. Otherwise export the whole source sentence its evidence comes from. Superseded facts are never exported |
| 10 | A snapshot date in the header changes the file on every render, which rebuilds commons' content-addressed index | No render date. Unchanged facts give byte-identical files. |
| 11 | Curation has propose, but no verb to approve, reject or undo | Add `myc_decide()` and `myc_undo()` |
| 12 | Nothing records which mention resolved to which entity, so `myc_split()` can't work | `from_mention` / `to_mention` on edge support; `method` and `score` on aliases (this is also the merge log) |
| 13 | `in_parallel()` for extraction: ellmer chats and DB connections don't belong in mirai workers | `ellmer::parallel_chat_structured(on_error = "continue")`, which is already concurrent |
| 14 | An LLM call inside a transaction would hold it open for seconds | Decide first (LLM, reads only), then commit all writes for the episode in one short transaction |
| 15 | `myc_register_tools` could let the model claim an actor or tier | The actor is fixed in the tool closure and `remember` always writes tier `agent`. Neither is a tool argument. |
| 16 | The ellmer `type_object()` schema is S7; serializing the R object ties the DB file to ellmer's class layout | Walk the types into JSON Schema for `myc_meta`. Reject `TypeIgnore` and `TypeJsonSchema` with a clear error. |

### Open questions, answered

| Question | Answer |
| --- | --- |
| S7 or R6 handle | S7. ragnar's own store is an S7 object holding a connection. All mutable state lives in the DB. |
| Schema-free mode | No. A schema is required in v0.1. |
| Chunk neighborhood in prompt | ragnar's `context` (headings) plus origin. No neighboring chunks. |
| Extraction granularity | One chunk per call, in parallel waves of 20. Entity hints refresh between waves. |
| Hybrid scoring | RRF (k = 60) over three lists: BM25 facts, vector facts, facts by hop distance from seed entities |
| `remember` sync or queued | Synchronous. Document that it takes a few seconds and blocks a Shiny session. |
| Prompts | `inst/prompts/*.md`; override with `options(mycelium.prompt_dir = )` |
| `dry_run` | Yes. Returns calls and estimated input tokens (characters / 4), no dollar figure. |
| Fact sheets | One file per entity. The `fact` text never changes after insert; a correction makes a new edge. The source shown is the first provenance only, so new support doesn't reword a line. |
| Display hooks | ellmer `ContentToolResult(extra = list(display = ))`; shinychat `tool_result_display()` and the `contents_shinychat()` S7 generic. Use in v0.2. |
| mcptools serves ellmer tools? | Yes: `mcp_server(tools, session_tools = FALSE)`. Non-interactive only. `ragnar::mcp_serve_store(extra_tools = )` also exists. |
| Default policy | Agents apply: add episode, annotate, propose. Agents propose: confirm, retract, correct, merge, split. Humans apply everything. |
| `in_parallel()` | Available and no longer experimental in current purrr; not needed (#13) |
| Name | Free on CRAN (crandb, archive 404) and as `keatonwilson/mycelium`. Bioconductor gave only a redirect, so run `available::available()` at M0. Unrelated repos share the name. |

---

## 2. File layout

```
R/
  mycelium-package.R  package doc, imports, .onLoad (S7 methods, delayed S3 registration)
  schema.R            myc_schema(), myc_relation(), type <-> JSON, schema hash
  graph.R             myc_graph(), handle class, print
  backend.R           generics + DuckDB methods: connect, migrate, vector search, FTS, JSON
  ddl.R               DDL strings, schema version, migrations
  ragnar-adapter.R    the ONLY file that touches a ragnar store
  llm.R               the ONLY file that calls ellmer chats; prompt rendering; retries
  extract.R           extraction type + evidence check
  resolve.R           entity resolution tiers
  temporal.R          candidate lookup, contradiction rules (pure function), edge plan
  ingest.R            decide -> commit for one episode; myc_add_episode(), myc_compile()
  search.R            myc_search(), RRF, token packing
  traverse.R          recursive CTE; myc_neighbors(), myc_history()
  access.R            myc_entities(), myc_edges(), as_tbl_graph
  curate.R            verbs, policy, propose/decide/undo
  review.R            myc_review_queue(), myc_log()
  tools.R             single tool definitions; myc_tools(), myc_register_tools(), MCP
  commons-adapter.R   myc_commons_context()
  format.R            badges, fact lines, print methods
  utils.R             ids, time normalization, argument checks
inst/prompts/         extract.md, resolve-entity.md, resolve-edge.md
tests/testthat/       one test file per R file, helper-fixtures.R, helper-mock.R
inst/eval/            corpus (20 docs), golden entities/edges, vitals task
vignettes/            mycelium.Rmd, commons.Rmd
```

Imports: ragnar, ellmer, DBI, duckdb, dplyr, dbplyr, purrr, cli, rlang, tibble, glue, jsonlite, S7.
Suggests: commons, mcptools, tidygraph, igraph, vitals, testthat, withr, knitr, rmarkdown.

**ragnar internals touched:** `store@con`, `@embed`, `@version`, `@location`, and the columns of the `chunks` view (`origin, doc_id, chunk_id, start, end, context, text`). v2 stores only. A shape test fails loudly if any of these change.

---

## 3. DDL (schema version 1)

All times are UTC. Ids are text with a prefix (`ent_`, `edg_`, `epi_`, `act_`). No foreign keys (ragnar documents why they break transactional deletes in DuckDB).

```sql
CREATE TABLE myc_meta (key TEXT PRIMARY KEY, value JSON);
-- keys: schema_version, ontology, ontology_hash, embed_fingerprint, embed_dim, policy, fts_dirty

CREATE TABLE myc_episodes (
  episode_id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,                -- chunk | text | message | json
  content TEXT NOT NULL,
  context TEXT,                      -- ragnar headings
  content_hash TEXT NOT NULL,        -- compile ledger: origin + context + text
  source TEXT NOT NULL,
  source_type TEXT NOT NULL,         -- document | user | agent
  actor TEXT NOT NULL,
  chunk_ref TEXT,                    -- hint only, not stable
  episode_time TIMESTAMP NOT NULL,
  time_basis TEXT NOT NULL,          -- supplied | document | ingestion
  ontology_hash TEXT NOT NULL,       -- makes later re-extraction possible
  ingested_at TIMESTAMP NOT NULL,
  status TEXT NOT NULL,              -- pending | extracted | failed | orphaned
  error TEXT
);
CREATE INDEX myc_episodes_hash ON myc_episodes (content_hash);

CREATE TABLE myc_entities (
  entity_id TEXT PRIMARY KEY, type TEXT NOT NULL, name TEXT NOT NULL,
  name_norm TEXT NOT NULL,           -- lower, whitespace collapsed
  summary TEXT,
  merged_into TEXT,                  -- tombstone, so merges are reversible
  created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL
);

CREATE TABLE myc_attributes (        -- every claim is kept; the value in use is computed
  attribute_id TEXT PRIMARY KEY, entity_id TEXT NOT NULL,
  mention TEXT NOT NULL,             -- needed by myc_split()
  key TEXT NOT NULL, value JSON NOT NULL, episode_id TEXT NOT NULL,
  source_tier TEXT NOT NULL, valid_from TIMESTAMP NOT NULL,
  recorded_at TIMESTAMP NOT NULL, expired_at TIMESTAMP
);

CREATE TABLE myc_aliases (           -- doubles as the resolution log
  alias TEXT NOT NULL, alias_norm TEXT NOT NULL,
  entity_id TEXT NOT NULL, episode_id TEXT NOT NULL,
  method TEXT NOT NULL,              -- new | exact | alias | embedding | llm | human
  score DOUBLE,
  PRIMARY KEY (alias_norm, entity_id, episode_id)
);

CREATE TABLE myc_edges (
  edge_id TEXT PRIMARY KEY,
  relation TEXT NOT NULL, from_id TEXT NOT NULL, to_id TEXT NOT NULL,
  fact TEXT NOT NULL,                -- immutable after insert
  attributes JSON,
  valid_from TIMESTAMP NOT NULL,
  valid_to TIMESTAMP,                -- world time: stopped being true
  recorded_at TIMESTAMP NOT NULL,
  closed_at TIMESTAMP,               -- when we learned valid_to
  expired_at TIMESTAMP,              -- retracted/corrected: no longer believed
  invalidated_by TEXT,
  episode_id TEXT NOT NULL,          -- first provenance
  source_tier TEXT NOT NULL,         -- human_verified | document | user | agent
  contested BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE myc_edge_support (
  edge_id TEXT NOT NULL, episode_id TEXT NOT NULL,
  evidence TEXT, grounded BOOLEAN NOT NULL,
  from_mention TEXT NOT NULL, to_mention TEXT NOT NULL,   -- needed by myc_split()
  PRIMARY KEY (edge_id, episode_id)
);

CREATE TABLE myc_curation_log (
  action_id TEXT PRIMARY KEY,
  action TEXT NOT NULL,              -- confirm|retract|correct|merge|split|annotate|supersede
  target_type TEXT NOT NULL, target_ids JSON NOT NULL,
  payload JSON NOT NULL,             -- before + after, enough to undo
  actor TEXT NOT NULL, reason TEXT,
  state TEXT NOT NULL,               -- proposed | applied | rejected | undone
  created_at TIMESTAMP NOT NULL, decided_at TIMESTAMP, decided_by TEXT
);

CREATE TABLE myc_embeddings (
  object_type TEXT NOT NULL, object_id TEXT NOT NULL,
  text_hash TEXT NOT NULL,           -- re-embed when text changes
  embedding FLOAT[] NOT NULL,
  PRIMARY KEY (object_type, object_id)
);
```

- **`status` is computed, not stored**, so it is right for any `as_of`: retracted if `expired_at` is set; else future if `valid_from > t`; superseded if `valid_to <= t`; contested if flagged; otherwise current. Proposals live in the log.
- **Vector search** is brute-force `list_cosine_similarity` on `FLOAT[]` (tested). `shortcut: linear scan, add HNSW past ~100k facts`. HNSW persistence is still experimental in DuckDB.
- **FTS** indexes don't update on insert. Writes set `fts_dirty`; the next search rebuilds. A read-only handle uses the existing index and says it is stale.
- **Traversal** is a recursive CTE with `UNION`, which terminates on cycles (tested). It skips expired edges and tombstoned entities.
- If `store@embed` is `NULL`, vector steps are skipped. Resolution then goes exact, alias, LLM.
- If the store's embed function changes after the graph is built, `myc_graph()` errors rather than mixing vector spaces.

---

## 4. Pipeline rules

**Decide, then commit, per episode:**

1. **Extract.** The type is built from the schema: one array per entity type, one array per relation with `from`, `to`, `fact`, `evidence`, optional `valid_from` / `valid_to`. Source text is delimited and marked as data, not instructions. Reject relations whose endpoint types break the schema.
2. **Ground.** `grounded = evidence occurs in content` after collapsing whitespace and normalizing quotes and dashes, minimum 10 characters.
3. **Resolve.** Within the same type only: exact name → alias → embedding. At or above `0.75` the LLM decides; below it, new entity. Merging on the embedding alone (option `mycelium.resolve_high`) is off by default after the M9 eval, where wrong pairs scored 0.96 and true aliases 0.94. Names under 6 characters with one token never auto-merge on embedding (Graphiti's guard). Thresholds are starting points, tuned in M9. Episodes resolve against names they trust first: set by a person, or from a source of at least the same tier. An exact match on a less trusted name comes last. An agent's embedding or LLM match creates a separate entity and proposes the merge; its facts aren't compared with the other entity's, before or after approval.
4. **Compare** against candidates (#1). An identical normalized fact with the same endpoints adds support with no LLM call.
5. **Outcome**, a pure function of (LLM verdict, tiers, dates):

| Verdict | Condition | Result |
| --- | --- | --- |
| duplicate | – | add support; raise the tier if the new source is higher, never to `human_verified` |
| contradicts | new tier >= old, new is later | close old: `valid_to = new.valid_from`, `closed_at`, `invalidated_by` |
| contradicts | new tier >= old, new is earlier | insert new already closed at `old.valid_from` |
| contradicts | same date | both contested, queue proposal |
| contradicts | new tier < old | new is contested, old is untouched, queue a `supersede` proposal |
| neither | – | insert |

**Rules added after the first review** (each has a regression test in `tests/testthat/test-fixes.R`; `test-invariants.R` runs random histories):

- A fact restated after a person retracted it stays retracted. The new source is kept as support and the item is queued as `retracted_restated`; a person's note dismisses it until it happens again. Attribute values work the same way.
- Retracting a fact reopens the facts it closed. If a later fact of the same relation and subject exists, the reopened fact is contested and a supersede proposal is queued instead. Proposals involving the retracted fact are rejected. A correction keeps closed what the original closed.
- When a more trusted source restates a contested claim, its pending challenges are decided as if that source had made them. A trusted restatement can also add the end date.
- Closing only ever shortens a fact. A person's confirmation clears its contested flag. Human-verified facts count as grounded and are never "source removed".
- An episode's facts are compared with each other as well as with the graph. Exact repeats are found without the candidate limit.
- A fact that ended before its source was written, with no start given, is recorded as ended and never current. A fact starting and ending on one day lasts that day.
- Undo refuses if it would leave a later fact or attribute pointing at a removed entity.
- An agent actor can only add agent-tier memory.
- M9 (SEC filings): `myc_relation(one_per = "from" | "to")` marks a relation that holds one value at a time. A new value closes the previous one under the trust rules without relying on the model, the same pair restated is the same fact, and two values starting the same day are both contested. Extraction asks for full names and the organization the text names, and an `ended` flag closes past roles by the source date.
- Second review: an episode's facts are compared only with the earlier facts it inserts, so a fact matched to a stored one keeps that fact's trust. Reopening restores a fact's own end date (`own_valid_to`) and queues at most one later fact, and only if it starts within that end. Closing never puts a fact's end before its start. Settling from a trusted source decides only when the source is not older news. Restated retracted attribute values are worked out when read, so undoing the retraction restores them. The undo check doesn't hash the curation log.

6. **Commit** in one transaction: episode, entities, aliases, edges, support, embeddings, proposals. On failure nothing is written except a `failed` episode row with the error.

**Attributes** are claims. The value in use is the highest tier, then the newest, with no LLM calls. A lower-tier claim that disagrees and isn't older, or an equal-tier claim from the same date, is listed in the review queue as `attribute_conflict`; `myc_confirm()` / `myc_retract()` settle it.

**Grounding and support follow the same rule:** only episodes at or above a fact's tier can ground it or keep it from being listed as "source removed".

**Compile** pulls unseen hashes in waves of 20. Hashes gone from the store become `orphaned`. A fact with no live support is never auto-retracted: it loses support, leaves the commons export, and appears in the review queue as "source removed". Failed episodes retry on the next compile.

Episode commits are sequential because each resolution depends on the one before. Per-episode work is wrapped in `purrr::safely()`.

---

## 5. Exported API

`g` is a `myc_graph`. Mutating verbs take `actor = myc_actor()`, which reads `getOption("mycelium.actor")` and defaults to `human:<system user>`. All errors are classed `mycelium_error_*`.

**Setup**

```r
myc_relation(from, to, description = NULL, attributes = NULL)
#' Declare a relation. @param from,to Entity type names (character, may be >1).
#' @param attributes Optional ellmer::type_object(). @return S7 myc_relation.

myc_schema(entities, relations)
#' @param entities Named list of ellmer::type_object(), each with a `name` string.
#' @param relations Named list of myc_relation(). Endpoints must exist in `entities`.
#' @return S7 myc_schema. Errors mycelium_error_schema.

myc_backend_duckdb(path = NULL, colocate = FALSE, read_only = FALSE)
#' @param path Graph file. NULL means "<store location>.mycelium.duckdb",
#'   or in-memory when the store is in-memory.
#' @param colocate Put myc_ tables in the ragnar store's file. Needs a store opened with
#'   read_only = FALSE. Rebuilding that store with overwrite = TRUE destroys the graph.

myc_graph(store, schema = NULL, chat = NULL, backend = myc_backend_duckdb())
#' Open or create a graph. @param schema Required on creation; read from the file after.
#'   A changed schema errors. @param chat ellmer Chat, cloned per call, never mutated.
#'   NULL is fine for reading and curation.

myc_close(g)
#' Close the graph connection and release the file lock. Never closes the ragnar store.

myc_policy(agent_apply = c("annotate"))
myc_set_policy(g, policy)
#' Which curation verbs agents may apply directly. All others become proposals.
```

**Ingest**

```r
myc_compile(g, time = NULL, limit = Inf, dry_run = FALSE, max_active = 10)
#' @param time NULL, or a function(chunks) returning one POSIXct/Date per row (NA = fall back).
#' @param dry_run Return tibble(calls, est_input_tokens); no LLM calls, no writes.
#' @return Invisibly, a summary: episodes, created, merged, added, closed, contested, failed.

myc_add_episode(g, content, time = Sys.time(), source = "memory",
                source_type = c("user", "agent"), kind = c("text", "message", "json"),
                actor = myc_actor())
#' Add one episode now. @return Same summary as myc_compile().
```

`source_type` cannot be `"document"` here, so memory can't pose as a document.

**Retrieve**

```r
myc_search(g, query, as_of = Sys.time(), top_k = 10, hops = 1, include_superseded = FALSE)
#' Hybrid search. @return myc_facts tibble: edge_id, fact, relation, from, to, valid_from,
#'   valid_to, status, source_tier, support, grounded, source, chunk_ref, score.

myc_context(x, max_tokens = 1500)
#' Format a myc_facts tibble as prompt text, every line with status and source.

myc_neighbors(g, entity, hops = 1, as_of = Sys.time())
#' @param entity Name, alias or id. Ambiguous names error and list the candidates.

myc_history(g, entity)
#' All facts ever held about an entity, including superseded and retracted, by valid_from.

myc_from_chunks(g, chunks)
#' ragnar_retrieve() results -> linked facts, joined in R by content hash.
```

**Tidy access**

```r
myc_entities(g, type = NULL)          # tibble: id, type, name, aliases, resolution, n_facts
myc_edges(g, as_of = Sys.time())      # tibble; as_of = NULL returns every edge
as_tbl_graph(x, as_of = Sys.time())   # S3 method for tidygraph, registered on load
```

**Curate**

```r
myc_confirm(g, fact_id, reason = NULL, actor = myc_actor())
#' A human actor raises the tier to human_verified. An agent confirm is logged only.
myc_retract(g, fact_id, reason, actor = myc_actor())
myc_correct(g, fact_id, new_fact, reason = NULL, valid_from = NULL, to = NULL, actor = myc_actor())
#' Expires the old fact and inserts a linked replacement.
myc_merge(g, entity_ids, reason = NULL, actor = myc_actor())
#' First id survives. Payload stores every rewritten endpoint for undo.
myc_split(g, entity_id, mentions, new_name, reason = NULL, actor = myc_actor())
#' Moves facts whose recorded mention is in `mentions` to a new entity.
myc_annotate(g, id, note, actor = myc_actor())
myc_propose(g, action, ..., reason = NULL, actor = myc_actor())
#' @param action "confirm", "retract", "correct", "merge", "split" or "annotate".
myc_decide(g, action_id, approve, reason = NULL, actor = myc_actor())
#' Approve or reject a proposal. Humans only. Re-checks the target hasn't changed since.
myc_undo(g, action_id, reason = NULL, actor = myc_actor())
#' Reverse an applied action; errors if a later action touched the same target.
myc_review_queue(g)
#' tibble(reason, id, summary, created_at). Reasons: proposal, contested, weak_merge, retracted_restated, attribute_conflict,
#'   agent_unconfirmed, source_removed, ungrounded.
myc_log(g)
myc_actor(actor = NULL)
#' Validate or default an actor string.
```

Every verb passes through one `apply_or_propose()`, which checks policy by actor. Agent calls outside the policy become proposals, with a message saying so.

**Agents and export**

```r
myc_tools(g, write = FALSE, curate = FALSE, agent = "agent")
#' List of ellmer ToolDefs: search, history; + remember; + propose/confirm/retract/correct/merge.
myc_register_tools(chat, g, write = FALSE, curate = FALSE, agent = "agent", max_tokens = 1500)
myc_mcp_server(g, write = FALSE, curate = FALSE, agent = "mcp")   # stretch
#' Wraps mcptools::mcp_server(myc_tools(...), session_tools = FALSE). Non-interactive only.
myc_commons_context(g, dir, as_of = Sys.time(), min_source = c("document", "human_verified"))
#' One Markdown file per entity: confirmed sentences, and whole source sentences for other
#'   grounded document facts. Skips contested facts and facts without a live document.
#'   Deletes only files it wrote before (tracked by a manifest in `dir`).
#' @return Paths, ready for commons::context_layer(files = ).
```

Tools return character vectors, since ellmer 0.5.0 deprecates returning data frames. Human-verified facts count as grounded for export.

---

## 6. Milestones

Each ends with `devtools::test()` passing and the stated check.

| # | Build | Done when |
| --- | --- | --- |
| **M0** | Toolchain + spike. Install the R dependencies (the local library has only 29 packages), Air and pandoc. usethis scaffold. Run `available::available()`. Spike on duckdb 2.0.1: ragnar 0.4.0 store, FTS and VSS extensions, embed reuse, S7 1.0.0 types | The spike script runs end to end, or a version pin is chosen and recorded |
| **M1** | Schema, backend, DDL, graph handle, `myc_close()` | Create, close, reopen; schema round-trips through JSON; a read-only store works with the default backend; `overwrite = TRUE` on the store leaves the graph intact |
| **M2** | ragnar adapter, accessors, ledger hash, fixture corpus | Shape test passes; editing one document changes only its changed chunks' hashes |
| **M3** | LLM layer, extraction, grounding, entity resolution | With mocks: "N&WR" / "N&WR Inc." merge via LLM; short names don't auto-merge; a fake quote is ungrounded |
| **M4** | Temporal engine, decide/commit, `myc_add_episode()` | Every row of the outcome table; a forced mid-commit failure leaves only a `failed` episode |
| **M5** | `myc_compile()`, dry run, orphaning | A second compile makes zero LLM calls; one bad chunk doesn't stop the rest |
| **M6** | Search, neighbors, history, context packing, `as_of`, print methods | Same-day fact visible; retracted fact absent at every `as_of`; a 2-hop cycle terminates |
| **M7** | Curation verbs, policy, propose/decide/undo, queue, log | Apply then undo restores the rows exactly, for every verb; an agent retract becomes a proposal |
| **M8** | Tools, commons export, `as_tbl_graph`, MCP stretch | Tool schemas have no actor or tier argument; two renders are byte-identical; every exported sentence passes a copy of commons' quote matching |
| **M9** | Evals, threshold tuning, vignettes, pkgdown, CI | R CMD check with 0 errors and 0 warnings; eval report of ragnar vs ragnar + mycelium |

M3 and M4 carry the risk, so spend the iteration time there. If time gets tight, cut in this order: MCP, `myc_from_chunks()`, commons vignette. Don't cut undo or grounding.

---

## 7. Test strategy

- **LLM mocks:** all chat calls go through two functions in `R/llm.R`, `llm_extract()` and `llm_judge()`. Tests replace them with `testthat::local_mocked_bindings()` returning canned lists keyed by episode text. No fake Chat class, so tests don't depend on ellmer internals. An unmocked call in tests errors.
- **ellmer contract test:** one live structured-output call checking the returned shape, skipped without an API key.
- **Embedding mock:** deterministic character-trigram counts hashed to 64 dimensions, in base R only, because ragnar serializes the embed function with its environment set to `baseenv()`.
- **Pure functions** (outcome table, RRF, grounding, time normalization, status) get table-driven tests with no DB.
- **DB tests** use in-memory stores or `withr::local_tempfile()`. Tests that need the FTS extension skip when it can't be installed (CRAN, offline).
- **Snapshots:** rendered prompts, print output, fact sheets.
- **Golden graph:** hand-written entities and edges for the 20-doc corpus, scored for resolution precision/recall and edge F1. Evals only, never in unit tests.
- **vitals eval:** temporal and relational questions, ragnar alone vs ragnar + mycelium.
- **CI:** R CMD check on Linux, macOS and Windows x64 (ragnar stores don't support Windows ARM64).

---

## 8. Verification, end to end

1. `devtools::check()` gives 0 errors and 0 warnings.
2. Run the handoff's API sketch verbatim, with a default read-only `ragnar_store_connect()`, on the fixture corpus with a real cheap model.
3. Add "Acme paused the Q3 study" as agent memory. Confirm the document fact is contested rather than closed, approve it with `myc_decide()`, then see it closed in `myc_history()`.
4. Rebuild the ragnar store with `overwrite = TRUE`. Confirm memory and curation survive, then `myc_compile()` again.
5. Build `commons::context_layer(files = myc_commons_context(g, dir))` and ask a question: a confirmed sentence or a source quote is Cited; an unconfirmed sentence or an agent-only fact is not.
6. `myc_compile(g)` twice: the second run makes no LLM calls.

## Risks that remain

- **duckdb 2.0.1 is a week old** and ragnar 0.4.0 predates it. M0 tests this before anything is built on it.
- **Cost:** ragnar's overlapping chunks mean some text is extracted more than once: 56 SEC filings became 173 chunks. v0.1 accepts this and `dry_run` shows it.
- **One writer process:** an MCP server holding the graph open blocks an R session from writing. Document it; `myc_close()` releases the lock. Postgres is the real fix.
- **Review volume:** on 56 SEC filings the queue held 11 items (9 model-confirmed name matches, 2 proposals).
- **Grounded is not the same as correct:** a real quote can still be misread. Fact sheets print the evidence quote under each fact so users can check.

## Not in v0.1

Postgres, Shiny review app, shinychat fact cards, live commons provider, CLI, pins, communities, re-extraction, schema-free mode, `known_at` queries, HNSW index, `myc_plot()`.
