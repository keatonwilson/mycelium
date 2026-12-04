# mycelium

<!-- badges: start -->
[![R-CMD-check](https://github.com/keatonwilson/mycelium/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/keatonwilson/mycelium/actions/workflows/R-CMD-check.yaml)
[![test-coverage](https://github.com/keatonwilson/mycelium/actions/workflows/test-coverage.yaml/badge.svg)](https://github.com/keatonwilson/mycelium/actions/workflows/test-coverage.yaml)
<!-- badges: end -->

Temporal knowledge graphs as agent context in R, built on [ragnar](https://ragnar.tidyverse.org) stores.

ragnar finds chunks of text that look like your question. mycelium compiles those
chunks into entities and facts, so an agent can ask what is true about something now,
how it connects to other things, and what changed. Every fact keeps its dates, its
source, and how far it can be trusted.

Status: in development. The API may still change.

## Installation

```r
# install.packages("pak")
pak::pak("keatonwilson/mycelium")
```

## Example

```r
library(mycelium)

schema <- myc_schema(
  entities = list(
    Company = ellmer::type_object(name = ellmer::type_string()),
    Person = ellmer::type_object(name = ellmer::type_string())
  ),
  relations = list(
    # A company has one CEO at a time, so a new one closes the last
    CEO_OF = myc_relation("Person", "Company", "The person is the company's chief executive",
      one_per = "to")
  )
)

store <- ragnar::ragnar_store_connect("filings.ragnar.duckdb")
g <- myc_graph(store, schema, chat = ellmer::chat_anthropic())
myc_compile(g)

myc_search(g, "Intel chief executive")
myc_history(g, "Intel")

# Give an agent the graph as tools
chat <- ellmer::chat_anthropic()
myc_register_tools(chat, g)
```

## What it does

- **Time:** facts have a start and an end, and every query can ask what was true at a
  date. A newer fact closes an older one; older news arriving late doesn't.
- **Trust:** each fact records whether a document, a user or an agent said it. A less
  trusted claim never changes a more trusted fact; disagreements go to a review queue.
- **Curation:** confirm, retract, correct, merge and split, with a log and undo. Agents
  propose; people decide.
- **Agents:** search, history and memory tools for ellmer chats, and an MCP server.
- **[commons](https://posit-dev.github.io/commons/r/):** exports context files that hold
  only text safe to cite.

Any ragnar embedding works, including local models through Ollama. The graph is stored
in DuckDB next to the ragnar store.

## Learn more

- `vignette("mycelium")`: getting started
- `vignette("trust")`: trust, review and curation
- `vignette("commons")`: using mycelium with commons
- [`inst/eval`](inst/eval): how extraction and answers are evaluated, with results
