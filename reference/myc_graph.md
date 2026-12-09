# Open or create a context graph

Open or create a context graph

## Usage

``` r
myc_graph(store, schema = NULL, chat = NULL, backend = myc_backend_duckdb())

myc_close(g)
```

## Arguments

- store:

  A ragnar store. Read-only is fine unless the graph is colocated.

- schema:

  A
  [`myc_schema()`](https://keatonwilson.github.io/mycelium/reference/myc_schema.md).
  Required when creating a graph; afterwards it is read from the file,
  and passing a different one is an error.

- chat:

  An ellmer chat used for extraction. It is cloned for each call and
  never modified. Not needed for reading or curating.

- backend:

  Where the graph lives, see
  [`myc_backend_duckdb()`](https://keatonwilson.github.io/mycelium/reference/myc_backend_duckdb.md).

- g:

  A graph.

## Value

A graph handle. `myc_close()` releases the file lock and never closes
the ragnar store.
