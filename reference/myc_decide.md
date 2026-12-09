# Decide on proposals and undo changes

Decide on proposals and undo changes

## Usage

``` r
myc_decide(g, action_id, approve, reason = NULL, actor = myc_actor())

myc_undo(g, action_id, reason = NULL, actor = myc_actor())
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- action_id:

  From
  [`myc_review_queue()`](https://keatonwilson.github.io/mycelium/reference/myc_review_queue.md)
  or
  [`myc_log()`](https://keatonwilson.github.io/mycelium/reference/myc_review_queue.md).

- approve:

  `TRUE` to apply the proposal, `FALSE` to reject it.

- reason:

  Why, kept in the log.

- actor:

  Must be human.

## Value

The action id, invisibly. `myc_decide()` refuses if the target has since
been retracted or merged. `myc_undo()` refuses if anything the action
touched has changed since, by curation or by new episodes.
