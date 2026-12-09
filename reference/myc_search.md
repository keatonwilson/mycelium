# Search the graph

Combines keyword search, embedding search and the graph neighborhood of
the entities found, using reciprocal rank fusion.

## Usage

``` r
myc_search(
  g,
  query,
  as_of = Sys.time(),
  top_k = 10,
  hops = 1,
  include_superseded = FALSE
)

myc_context(x, max_tokens = 1500, keep = c("first", "last"))
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- query:

  What to look for.

- as_of:

  Return what was true at this time. A date means the end of that day,
  UTC.

- top_k:

  Most facts to return.

- hops:

  How far to expand from the entities found.

- include_superseded:

  Also return facts that had ended by `as_of`.

- x:

  Facts from `myc_search()` or
  [`myc_neighbors()`](https://keatonwilson.github.io/mycelium/reference/myc_neighbors.md).

- max_tokens:

  Rough size limit, at four characters per token.

- keep:

  Which facts to keep when they don't all fit: the `"first"` or the
  `"last"`. The text says how many were left out.

## Value

`myc_search()` returns a tibble of facts. `myc_context()` returns a
string for a prompt, with each fact's status and source.
