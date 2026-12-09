# Facts linked to retrieved chunks

Facts linked to retrieved chunks

## Usage

``` r
myc_from_chunks(g, chunks, as_of = Sys.time())
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- chunks:

  The result of
  [`ragnar::ragnar_retrieve()`](https://ragnar.tidyverse.org/reference/ragnar_retrieve.html).

- as_of:

  See
  [`myc_search()`](https://keatonwilson.github.io/mycelium/reference/myc_search.md).

## Value

A tibble of facts.
