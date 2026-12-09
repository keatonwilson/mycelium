# Entities and facts as tibbles

Entities and facts as tibbles

## Usage

``` r
myc_entities(g, type = NULL, as_of = Sys.time())

myc_edges(g, as_of = Sys.time())
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- type:

  Keep only this entity type.

- as_of:

  Keep facts true at this time. A date means the end of that day, UTC.
  `NULL` returns every fact ever recorded, including retracted ones.

## Value

A tibble.
