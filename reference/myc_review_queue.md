# Review queue and audit log

Review queue and audit log

## Usage

``` r
myc_review_queue(g)

myc_log(g)
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

## Value

`myc_review_queue()` returns what needs a person: proposals, contested
facts, uncertain merges, unconfirmed agent facts, facts whose source was
removed, facts without a matching quote, attribute claims that disagree
with the value in use, and retracted facts or values that were stated
again. A person's note made with
[`myc_annotate()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
dismisses a `weak_merge` or `retracted_restated` item until it happens
again. `myc_log()` returns every curation action.
