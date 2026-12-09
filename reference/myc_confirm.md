# Curate facts and entities

Every change is logged and can be undone. Agents are limited by
[`myc_policy()`](https://keatonwilson.github.io/mycelium/reference/myc_policy.md):
anything beyond it becomes a proposal.

## Usage

``` r
myc_confirm(g, fact_id, reason = NULL, actor = myc_actor())

myc_retract(g, fact_id, reason, actor = myc_actor())

myc_correct(
  g,
  fact_id,
  new_fact,
  reason = NULL,
  valid_from = NULL,
  to = NULL,
  actor = myc_actor()
)

myc_merge(g, entity_ids, reason = NULL, actor = myc_actor())

myc_split(g, entity_id, mentions, new_name, reason = NULL, actor = myc_actor())

myc_annotate(g, id, note, actor = myc_actor())

myc_propose(g, action, ..., reason = NULL, actor = myc_actor())
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- fact_id, entity_id, entity_ids, id:

  Ids of the facts or entities to change.

- reason:

  Why, kept in the log.

- actor:

  Who is acting, see
  [`myc_actor()`](https://keatonwilson.github.io/mycelium/reference/myc_actor.md).

- new_fact:

  The corrected sentence.

- valid_from:

  When the corrected fact became true. Defaults to the original's.

- to:

  Name of a different entity the corrected fact points to. Created if
  new.

- mentions:

  Names, as written in the sources, that belong to the new entity.

- new_name:

  Name of the new entity.

- note:

  Text of the note.

- action:

  The verb to propose.

- ...:

  Arguments for that verb.

## Value

The id of the logged action, invisibly.

## Details

- `myc_confirm()` marks a fact or an attribute claim human-verified. An
  agent's confirmation is only logged.

- `myc_retract()` says a fact or an attribute claim was never true. It
  disappears from every `as_of`, but stays in
  [`myc_history()`](https://keatonwilson.github.io/mycelium/reference/myc_neighbors.md).

- `myc_correct()` retracts a fact and records its replacement.

- `myc_merge()` combines entities; the first id survives.

- `myc_split()` moves the facts recorded under some names to a new
  entity.

- `myc_annotate()` attaches a note.

- `myc_propose()` queues any of these for review.
