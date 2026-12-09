# Store the graph in DuckDB

By default the graph lives in its own file beside the ragnar store, so
rebuilding the store can't destroy memory or curation.

## Usage

``` r
myc_backend_duckdb(path = NULL, colocate = FALSE, read_only = FALSE)
```

## Arguments

- path:

  Graph file. `NULL` means `<store>.mycelium.duckdb`, or in memory when
  the store is in memory.

- colocate:

  Put the graph's tables in the ragnar store's own file. The store must
  be opened with `read_only = FALSE`. **Recreating that store with
  `overwrite = TRUE` deletes the graph, including curation and memory.**

- read_only:

  Open an existing graph without taking the write lock.

## Value

A backend to pass to
[`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

## Examples

``` r
myc_backend_duckdb()
#> <mycelium::myc_backend_duckdb>
#>  @ path     : NULL
#>  @ colocate : logi FALSE
#>  @ read_only: logi FALSE
```
