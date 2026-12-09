# Every claim made about entity attributes

The value in use is the most trusted claim, then the newest. A less
trusted claim never replaces it: it is kept, marked `"conflict"`, and
listed in
[`myc_review_queue()`](https://keatonwilson.github.io/mycelium/reference/myc_review_queue.md).
Settle it with
[`myc_confirm()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
or
[`myc_retract()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md).

## Usage

``` r
myc_attributes(g, entity = NULL, as_of = Sys.time())
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- entity:

  Optionally, a name, alias or id.

- as_of:

  Decide which value is current at this time.

## Value

A tibble with one row per claim.
