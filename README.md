
<!-- README.md is generated from README.Rmd. Please edit that file -->

# mycelium <a href="https://keatonwilson.github.io/mycelium/"><img src="man/figures/logo.png" align="right" height="139" alt="mycelium website" /></a>

<!-- badges: start -->

[![Lifecycle:
experimental](https://img.shields.io/badge/lifecycle-experimental-orange.svg)](https://lifecycle.r-lib.org/articles/stages.html#experimental)
[![R-CMD-check](https://github.com/keatonwilson/mycelium/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/keatonwilson/mycelium/actions/workflows/R-CMD-check.yaml)
[![test-coverage](https://github.com/keatonwilson/mycelium/actions/workflows/test-coverage.yaml/badge.svg)](https://github.com/keatonwilson/mycelium/actions/workflows/test-coverage.yaml)
<!-- badges: end -->

ragnar finds chunks of text that look like your question. mycelium
compiles those chunks into **entities and facts**, so an agent can ask
what is true about something *now*, how it connects to other things, and
what changed. Every fact keeps its dates, its source, and how far it can
be trusted.

## The problem

Your notes say “Priya Raman is Northwind’s contact” in January and
“Marcus Bell is Northwind’s contact” in May. Retrieval returns both
chunks, and the model has to guess which one is current. With mycelium,
the newer fact closes the older one:

``` r
myc_search(g, "Northwind contact")
#> # 2 facts
#> • Northwind Traders's contact is Marcus Bell. [current; document; since 2026-05-01; source: 2026-05-04-northwind-contact.md]
#> - Northwind Traders's contact is Priya Raman. [superseded; document; since 2026-01-12 until 2026-05-01; ...]

myc_search(g, "Northwind contact", as_of = "2026-03-01")   # what was true in March?
```

## Installation

mycelium is in development, so install it from GitHub:

``` r
# install.packages("pak")
pak::pak("keatonwilson/mycelium")
```

Extraction needs an LLM through [ellmer](https://ellmer.tidyverse.org),
and the store needs a [ragnar](https://ragnar.tidyverse.org) embedding.
Local models through Ollama work for both.

## Usage

**1. Say what to extract.** A schema names the entities and the
relations between them. `one_per = "to"` says a company has one CEO at a
time, so a new one closes the last.

``` r
library(mycelium)

schema <- myc_schema(
  entities = list(
    Company = ellmer::type_object(name = ellmer::type_string()),
    Person = ellmer::type_object(name = ellmer::type_string())
  ),
  relations = list(
    CEO_OF = myc_relation("Person", "Company", "The person is the company's chief executive",
      one_per = "to")
  )
)
```

**2. Compile a ragnar store.** Running it again only processes chunks
that are new or changed. `dry_run = TRUE` estimates the cost first.

``` r
store <- ragnar::ragnar_store_connect("filings.ragnar.duckdb")
g <- myc_graph(store, schema, chat = ellmer::chat_anthropic())

# Each chunk's date: here, the start of its file name
myc_compile(g, time = function(chunks) as.Date(substr(basename(chunks$source), 1, 10)))
g
#> <myc_graph> 164 entities, 239 facts, 173 episodes
```

**3. Ask.** This is Starbucks, built from its own SEC filings (CEO role
only, shortened):

``` r
myc_history(g, "Starbucks")
#> - Laxman Narasimhan no longer serves as chief executive officer of Starbucks. [superseded; since 2024-08-12 until 2024-08-12]
#> - Rachel Ruggeri was appointed interim chief executive officer of Starbucks. [superseded; since 2024-08-14 until 2024-09-09]
#> • Brian Niccol was appointed chief executive officer of Starbucks. [current; since 2024-09-09; 2 sources]
```

The interim CEO’s term ends the day Niccol starts, because a company has
one CEO at a time.

**4. Give an agent the graph.**

``` r
chat <- ellmer::chat_anthropic()
myc_register_tools(chat, g)
chat$chat("Who has led Intel since the start of 2024, and when did each change?")
#> Intel has had three leadership arrangements since the start of 2024:
#>
#> 1. Patrick Gelsinger, CEO (until December 1, 2024).
#> 2. Interim co-CEOs David Zinsner and Michelle Johnston Holthaus (December 1, 2024 to March 2025).
#> 3. Lip-Bu Tan, CEO (from March 18, 2025). ...
```

The full run, with what it got wrong, is in the [SEC filings
example](https://keatonwilson.github.io/mycelium/articles/sec-filings.html).

## What you get

**Time.** Facts have a start and an end, and every query can ask what
was true at a date. A newer fact closes an older one; older news
arriving late doesn’t.

``` r
myc_edges(g, as_of = "2025-06-01")
```

**Trust.** Each fact records whether a document, a user or an agent said
it. An agent’s claim never changes a fact from a person or a document,
and nothing changes a human-verified fact; disagreements go to a review
queue. Between a user and a document, the newer claim wins.

``` r
myc_review_queue(g)
```

**Curation.** Confirm, retract, correct, merge and split, with a log and
undo. Agents propose; people decide.

``` r
myc_confirm(g, "edg_...")
myc_undo(g, "act_...")
```

**Agents.** Search, list, history and memory tools for ellmer chats, and
an MCP server for everything else (`myc_mcp_server()`). With
`write = TRUE` an agent can remember things, at the lowest trust tier.

**[commons](https://posit-dev.github.io/commons/r/).**
`myc_commons_context()` exports context files that hold only text safe
to cite.

## Where it fits

    documents ─▶ ragnar ─▶ mycelium ─▶ ellmer chats · MCP clients · commons
                 chunks    entities
                 vectors   facts: dates, source, trust

- **ragnar** stores and retrieves text. mycelium reads the same store,
  with the same embedding, and keeps its graph in a DuckDB file next to
  it, so rebuilding the store doesn’t lose curation or memory.
- **ellmer** does the extraction and runs the agent that uses the tools.
- mycelium is a package, not a service or a vector store. Nothing leaves
  your machine except the model calls you choose.

## Does it work?

On a generated corpus of 114 notes about 12 clients (69 entities, 133
facts), with Claude Opus 5.5: all 69 entities found with no wrong
merges, fact F1 of 1.00 and 99.4% of dates right. It also found that
embedding scores alone can’t tell whether two names are the same entity,
so that matching is off by default.

The honest caveat: on short notes that state each change plainly, a
strong model with ragnar retrieval already answers 98.75% of questions,
against 100% with mycelium. The graph should matter more with long
documents, many more notes than a search returns, and contradictions
between sources, which the evaluation doesn’t test yet. Details are in
[`inst/eval`](inst/eval).

## Learn more

- [Getting
  started](https://keatonwilson.github.io/mycelium/articles/mycelium.html),
  `vignette("mycelium")`
- [Trust, review and
  curation](https://keatonwilson.github.io/mycelium/articles/trust.html),
  `vignette("trust")`
- [Using mycelium with
  commons](https://keatonwilson.github.io/mycelium/articles/commons.html),
  `vignette("commons")`
- [Example: executive changes from SEC
  filings](https://keatonwilson.github.io/mycelium/articles/sec-filings.html)

## Getting help

Found a bug or have an idea? [Open an
issue](https://github.com/keatonwilson/mycelium/issues). The API may
still change, so pin a commit if you build on it.
