# Convert a graph to tidygraph

Convert a graph to tidygraph

## Usage

``` r
# S3 method for class '`mycelium::myc_graph`'
as_tbl_graph(x, as_of = Sys.time(), ...)
```

## Arguments

- x:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- as_of:

  See
  [`myc_edges()`](https://keatonwilson.github.io/mycelium/reference/myc_entities.md).

- ...:

  Ignored.

## Value

A `tbl_graph` with entities as nodes and facts as edges.
