# Compile a ragnar store into the graph

Extracts facts from chunks not seen before. Running it again only
processes new or changed text, and retries chunks that failed. Facts
whose source has left the store keep their history but lose that
support.

## Usage

``` r
myc_compile(g, time = NULL, limit = Inf, dry_run = FALSE, max_active = 10)
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md)
  with a `chat`.

- time:

  `NULL`, or a function given a tibble of chunks (`source`, `context`,
  `text`) that returns one date per row. `NA` falls back to the current
  time.

- limit:

  Most chunks to process.

- dry_run:

  Return the number of extraction calls and estimated input tokens
  without calling the model or writing. Resolution calls aren't
  included.

- max_active:

  Simultaneous requests.

## Value

Invisibly, counts of what changed.
