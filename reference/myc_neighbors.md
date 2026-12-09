# Explore around an entity

Explore around an entity

## Usage

``` r
myc_neighbors(g, entity, hops = 1, as_of = Sys.time())

myc_history(g, entity)
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- entity:

  A name, alias or id.

- hops:

  How many steps away to look.

- as_of:

  See
  [`myc_search()`](https://keatonwilson.github.io/mycelium/reference/myc_search.md).

## Value

A tibble of facts. `myc_history()` returns every fact ever held about
the entity, including superseded and retracted ones, oldest first.
