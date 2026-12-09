# Getting started with mycelium

ragnar finds chunks of text that look like your question. mycelium adds
what chunks can’t easily answer: what is true about something *now*, how
it connects to other things, and what changed. It compiles a ragnar
store into a graph of entities and facts, where every fact keeps its
dates, its source and how far it can be trusted.

The model calls below need an API key, so this vignette doesn’t run
them.

## Describe what to extract

A schema names the kinds of entities and the relations between them.
Each entity type is an ellmer object type with at least a `name`.
`one_per = "from"` says a client has one contact at a time, so a new
contact closes the previous one.

``` r

library(mycelium)

schema <- myc_schema(
  entities = list(
    Client = ellmer::type_object(name = ellmer::type_string("Company name")),
    Study = ellmer::type_object(name = ellmer::type_string("Study name")),
    Person = ellmer::type_object(name = ellmer::type_string("Full name"))
  ),
  relations = list(
    COMMISSIONED = myc_relation("Client", "Study", "The client ordered the study"),
    CONTACT = myc_relation("Client", "Person", "The person is the client's account contact",
      one_per = "from"),
    PAUSED = myc_relation("Client", "Study", "The client paused the study")
  )
)
schema
#> <mycelium::myc_schema>
#>  @ entities : List of 3
#>  .. $ Client: <ellmer::TypeObject>
#>  ..  ..@ description          : NULL
#>  ..  ..@ required             : logi TRUE
#>  ..  ..@ properties           : List of 1
#>  .. .. .. $ name: <ellmer::TypeBasic>
#>  .. .. ..  ..@ description: chr "Company name"
#>  .. .. ..  ..@ required   : logi TRUE
#>  .. .. ..  ..@ type       : chr "string"
#>  ..  ..@ additional_properties: logi FALSE
#>  .. $ Study : <ellmer::TypeObject>
#>  ..  ..@ description          : NULL
#>  ..  ..@ required             : logi TRUE
#>  ..  ..@ properties           : List of 1
#>  .. .. .. $ name: <ellmer::TypeBasic>
#>  .. .. ..  ..@ description: chr "Study name"
#>  .. .. ..  ..@ required   : logi TRUE
#>  .. .. ..  ..@ type       : chr "string"
#>  ..  ..@ additional_properties: logi FALSE
#>  .. $ Person: <ellmer::TypeObject>
#>  ..  ..@ description          : NULL
#>  ..  ..@ required             : logi TRUE
#>  ..  ..@ properties           : List of 1
#>  .. .. .. $ name: <ellmer::TypeBasic>
#>  .. .. ..  ..@ description: chr "Full name"
#>  .. .. ..  ..@ required   : logi TRUE
#>  .. .. ..  ..@ type       : chr "string"
#>  ..  ..@ additional_properties: logi FALSE
#>  @ relations: List of 3
#>  .. $ COMMISSIONED: <mycelium::myc_relation>
#>  ..  ..@ from       : chr "Client"
#>  ..  ..@ to         : chr "Study"
#>  ..  ..@ description: chr "The client ordered the study"
#>  ..  ..@ attributes : NULL
#>  ..  ..@ one_per    : NULL
#>  .. $ CONTACT     : <mycelium::myc_relation>
#>  ..  ..@ from       : chr "Client"
#>  ..  ..@ to         : chr "Person"
#>  ..  ..@ description: chr "The person is the client's account contact"
#>  ..  ..@ attributes : NULL
#>  ..  ..@ one_per    : chr "from"
#>  .. $ PAUSED      : <mycelium::myc_relation>
#>  ..  ..@ from       : chr "Client"
#>  ..  ..@ to         : chr "Study"
#>  ..  ..@ description: chr "The client paused the study"
#>  ..  ..@ attributes : NULL
#>  ..  ..@ one_per    : NULL
```

## Compile a store

mycelium uses the store’s own embedding function, so any ragnar
embedding works: `embed_openai()`, `embed_ollama()` for local models,
and the others. A store built without embeddings works too, with keyword
search and fuzzy name matching.

``` r

store <- ragnar::ragnar_store_connect("notes.ragnar.duckdb")
g <- myc_graph(store, schema, chat = ellmer::chat_anthropic())

# Each chunk's date: here, the start of its file name.
myc_compile(g, time = function(chunks) as.Date(substr(basename(chunks$source), 1, 10)))
```

The graph lives in its own file next to the store,
`notes.ragnar.duckdb.mycelium.duckdb`, so rebuilding the store doesn’t
lose curation or memory. Running
[`myc_compile()`](https://keatonwilson.github.io/mycelium/reference/myc_compile.md)
again only processes chunks that are new or changed. `dry_run = TRUE`
estimates the cost first.

## Ask

``` r

myc_search(g, "Northwind contact")
#> # 2 facts
#> • Northwind Traders's contact is Marcus Bell. [current; document; since 2026-05-01; source: 2026-05-04-northwind-contact.md]
#> - Northwind Traders's contact is Priya Raman. [superseded; document; since 2026-01-12 until 2026-05-01; source: ...]

myc_search(g, "Northwind contact", as_of = "2026-03-01")
myc_history(g, "Northwind Traders")
myc_neighbors(g, "Brand Tracker", hops = 2)
```

Every fact shows its status (current, superseded, contested, retracted),
who asserted it (a document, a user or an agent) and its source.

## Give an agent the graph

``` r

chat <- ellmer::chat_anthropic()
myc_register_tools(chat, g, write = TRUE)
chat$chat("Who is Northwind's contact now, and who was it before?")
```

With `write = TRUE` the agent can also remember things. What an agent
says is stored at the lowest trust tier: it never changes a fact from a
document or a person, and a disagreement goes to the review queue
instead.

## Review and curate

``` r

myc_review_queue(g)
myc_confirm(g, "edg_...")        # a person vouches for a fact
myc_retract(g, "edg_...", "Misread the memo")
myc_merge(g, c("ent_a", "ent_b"))
myc_undo(g, "act_...")
myc_log(g)
```

Every change is logged and can be undone. Agents can only propose
changes beyond what
[`myc_policy()`](https://keatonwilson.github.io/mycelium/reference/myc_policy.md)
allows; a person decides with
[`myc_decide()`](https://keatonwilson.github.io/mycelium/reference/myc_decide.md).
