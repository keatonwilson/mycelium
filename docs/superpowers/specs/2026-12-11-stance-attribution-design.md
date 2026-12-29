# Stance, attribution and conversational names (piece A)

Date: 2026-12-11. Agreed with Keaton in conversation; see `inst/eval/README.md`, "AMI meetings".

## Why

On 12 AMI meeting transcripts, mycelium made answers worse than ragnar alone (67.2% vs 85.9%,
Haiku). Three of the four causes are about how facts from conversation are stored:

1. Proposals ("what if we push launch to April?") are stored as facts, so they contest or
   close real decisions.
2. The name rule (commit 775e899: a fact naming something its text doesn't mention can't end
   other facts) blocks real changes, because meetings rarely repeat full names: "Do we have
   kinetic as well? No. Okay, just battery." never says "Red remote" or "regular battery".
3. A change within one meeting (Red adds an LCD, then drops it later in the same meeting)
   gives two facts with the same date, which contest each other.

Users also want to know who said or decided something. Mycelium records which source a fact
came from, but not who in that source said it.

## Goals

- A tentative suggestion is recorded as a **proposal**, never as a decision. A proposal never
  closes or contests a fact. A later decision on the same thing takes it over, and history
  shows both: raised on one date (by whom), decided on another.
- Each fact's support records **who said it** (`said_by`), when the source says.
- Within one source, a later statement on a one-at-a-time relation **closes** an earlier one
  instead of contesting it.
- The name rule stops blocking implicit names in conversation, **without reopening** the case it
  was written for (the model writing a known name, "Acme", where the text says "Initech").
- Fix plan item 2 on the way: `write_fact` compares `tier_rank`, not `authority()`.
- An eval backend that runs on Keaton's Claude subscription through `claude -p`, so AMI runs
  don't need API credit.

## Non-goals

- Resolving `said_by` to Person entities (it is text for now).
- Speaker-aware chunking, email headers and quoted replies (piece D).
- Steering, briefs and schema changes (piece B).
- Shipping the CLI backend in the package: it lives in `inst/eval/` only.

## Anti-goals

- Reopening the Acme/Initech failure. The 8 December tests must keep passing unchanged.
- Proposals that silently disappear. A proposal stays visible until a decision takes it over or
  rejects it, and remains in history afterwards.
- Changing any behaviour for document facts that have no stance today (they become `stated`
  and behave exactly as now).

## Approaches considered

1. **A stance column on facts (chosen).** One `stance` field per extracted fact; proposed facts
   live in `myc_edges` and are excluded from supersession. Reuses dating, support, search and
   history. Costs one more field per relation in the extraction schema (grammar-size risk, below).
2. A separate proposals table. Leaves graph queries alone, but duplicates support, dating and
   resolution, and linking a proposal to its decision becomes a cross-table join.
3. Generated proposal relations (`PROPOSED_HAS_FEATURE`). No core change, but doubles the
   relations, and the AMI schema already hits the API's grammar limit at six relations.

Keaton picked 1.

## Design

### Extraction (`R/extract.R`, `inst/prompts/extract.md`)

Each relation item gains two required fields (the API limits optional fields, so "" means
unknown, as today):

- `stance`: one of `stated`, `proposed`, `decided`. Prompt rule: *proposed* when someone
  suggests, asks or floats something that the text doesn't show being agreed; *decided* when
  the text shows a group or person settling it; *stated* otherwise (reports, plain facts).
- `said_by`: the speaker or author who said it, as the text labels them; "" when not shown.

`parse_extraction()` keeps both; an unknown or missing stance becomes `stated`.

### Storage (`R/ddl.R`), file format 2

- `myc_edges.stance TEXT NOT NULL DEFAULT 'stated'`.
- `myc_edge_support.said_by TEXT` and `myc_edge_support.stance TEXT NOT NULL DEFAULT 'stated'`
  (who said it in that source, and how; one fact can be raised by one person and decided in
  another meeting, so display can say "decided by X, raised by Y"). *(Builder's call: cheap
  now, a format 3 later.)*
- `schema_version` goes to 2. Opening a version-1 graph migrates it in place with the two
  `ALTER TABLE ... ADD COLUMN` statements and bumps the version, in one transaction, so the
  SEC graph doesn't need a $10 rebuild. Any other version still errors as today.

### Rules (`R/temporal.R`, `R/ingest.R`)

- **Status.** `myc_edges()` (`R/access.R:53`) shows an open proposal as status `proposed`. A
  proposal closed by a decision shows `superseded` and its `invalidated_by` names the decision.
- **A new proposal** never closes or contests anything. If it matches an existing open proposal
  or a current fact on the same pair, it adds support (with its `said_by`) to that fact and
  nothing else. Otherwise it is inserted as `proposed`.
- **A new stated or decided fact** is judged against current facts as today. Open proposals are
  candidates too, but only to settle them:
  - one that the new fact duplicates (same pair, or `judge_edge` says duplicate) is **adopted**:
    the new fact is inserted, and the proposal is closed at the new fact's `valid_from` with
    `invalidated_by` = the new fact. The two early returns in `decide_fact()` (exact text match,
    `one_per` same pair) must not match an open proposal; they only match stated/decided facts.
  - one it contradicts is **rejected** the same way. For a `one_per` relation this is certain,
    not left to the model: every open proposal with the same anchor and a different value is
    rejected (the `forced` set includes proposals, for rejection only). Otherwise it is
    rejected when `judge_edge` says it contradicts.
  - a proposal is never contested and never makes the new fact contested.
- **A new proposal** never runs `one_per` forcing and is never a candidate for closing anything.
- **A restatement** (the support path, nothing inserted) of a `one_per` fact also rejects open
  proposals with the same anchor and a different value; no model call is made for this.
  *(Revised 29 December 2026: a fact that isn't `decided`, restated or new, only rejects proposals
  from earlier dates. A same-meeting "we have a hybrid kind of thing" had rejected the kinetic plan.)*
  Non-`one_per` proposals are not judged on this path and stay open until a new fact settles
  them. *(Builder's call, to avoid a judge call per restatement.)*
- **Trust:** a fact adopts or rejects a proposal only when `authority()` of its source is at
  least the proposal's. Otherwise the proposal stays open, untouched. *(Builder's call, matching
  "agents never displace user or document facts".)*
- **Agents and users** may also send proposals through `myc_add_episode()`; the same rules
  apply. Authority rules are unchanged for stated/decided facts.
- **`write_fact` support path** uses `authority()` instead of `tier_rank` when deciding whether
  a restated fact with an end date closes the fact (plan item 2).

### Order within one source

Today `edge_outcome()` returns `contest` when two facts start on the same date. New: when the
two facts come from the **same episode** (the `pending:<i>` candidates in `plan_episode()`),
the one whose evidence quote starts later in the episode text wins: it closes the earlier one
at the shared `valid_from`. Position is found with the same normalisation `is_grounded()` uses;
if either quote isn't found, keep `contest`. A fact closed at its own start has zero length: it
is in history but never current. The existing `valid_to == valid_from` special case in
`decide_fact()`'s `live` test and in `parse_extraction()` must not resurrect it as "true for
that day"; that case is for dates the source gave, not for order.

Not covered: two overlapping chunks of the same meeting are different episodes, so a reversal
split across chunks still contests. Noted for piece D.

### The name rule (`R/extract.R`, `R/temporal.R:106`)

`named` is computed per endpoint. Two changes, nothing else:

1. When checking a name, the entity type's own name doesn't count as a required word ("remote"
   for a `Remote`, "study" for a `Study`; case-insensitive, also the type's plural with "s").
   "Red remote" then needs only "red".
2. For a relation with `one_per`, only the anchor end(s) (the end(s) named in `one_per`) must
   pass in full. The other end passes when at least one of its required words is in the text
   ("regular battery" passes on "battery").

A fact whose anchor fails stays contested, as today. Tests to keep unchanged: the Acme/Initech
test and the Castellan `name_in_text` test in `tests/testthat/test-one-per.R`.

### Who sees proposals *(builder's calls)*

- `myc_search()`, `myc_list`, `myc_neighbors()`, `myc_history()` and the agent tools include open
  proposals, labelled, so an agent can answer "was X proposed?". Anything that filters on
  `status == "current"` and should keep proposals gets `status %in% c("current", "proposed")`.
- `myc_commons_context()` never exports proposals: commons gets what is true, not what was floated.
- The review queue's orphan check treats an open proposal like a current fact.
- Proposals don't enter the review queue.

### Display

`myc_context()`, `myc_history()` and the agent tools' text show the stance when it isn't
`stated` and who said it when known, for example:
`[proposed by Green User Interface Designer, 2026-03-16] The Green remote will have voice recognition.`

## Eval backend on the subscription (`inst/eval/`)

`MYC_EVAL_BACKEND=cli` makes `run.R` replace `llm_extract()` and `llm_judge()` (the only model
calls; tests already replace them) with versions that call
`claude -p --model <m> --json-schema <schema> --output-format json --system-prompt <p> --tools "" --strict-mcp-config --mcp-config <empty> --disable-slash-commands`
and read `structured_output`. Without the last three flags every call loads Keaton's plugins and
MCP servers (354k tokens); with them about 3.8k. Requests run a few at a time (`MYC_EVAL_CLI_JOBS`,
default 4). The JSON schema comes from the ellmer type.

Q&A uses the same CLI with MCP tools: the ragnar arm gets `ragnar::mcp_serve_store()`; the
mycelium arm gets that plus `myc_mcp_server()` on the graph opened read-only. Grading is a
structured `claude -p` call that returns C, P or I with the same instructions as
`vitals::model_graded_qa`. Results go in the same results file with `backend = "cli"`.

CLI runs are not directly comparable with API runs (different system prompt and effort
controls), so compare arms within a backend. Usage counts against the subscription's limits.

Q&A closes `run.R`'s writable graph and store before starting the MCP servers that open them
read-only. Check that `mcp_serve_store()` retrieves like `ragnar_register_tool_retrieve(top_k = 6)`
(same top_k), or set it to match.

## Measuring

Order: build the CLI backend first and commit it, then the baseline run on the code before A,
then A, then the A run. Claude runs both (Keaton asked for subscription runs).

- The baseline: a CLI run of the current code on AMI with Haiku. Then one run with A. No further
  reruns without agreeing a reason (eval-iteration discipline). If the A run misses the bar
  below, stop and report what lost; no tuning reruns.
- Success: on the CLI backend, the mycelium arm is at least level with ragnar overall, and
  `change` and `proposal` improve over the baseline. The other sets' dry runs and all unit tests
  still pass.
- Before any run: probe the AMI schema with the two new fields for the grammar limit (one
  `claude -p --json-schema` call costs nothing extra). If it fails, drop `PREFERS` for the eval
  and record that the limit is now five relations minus one.

## Left to the builder

- Exact prompt wording for stance and `said_by`, following `extract.md`'s style.
- Where the type-name and anchor logic sits (`name_in_text()` gains arguments, or a wrapper).
- How the CLI backend parallelises (`processx` or `parallel::mclapply`).
- Test layout: follow `tests/testthat/` helpers (`put()`, `contact()`, `one_graph()`).
