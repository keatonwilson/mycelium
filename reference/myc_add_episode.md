# Add a memory

Extracts facts from one piece of text and writes them to the graph now.
Makes several model calls, so it takes a few seconds.

## Usage

``` r
myc_add_episode(
  g,
  content,
  time = Sys.time(),
  source = "memory",
  source_type = NULL,
  kind = c("text", "message", "json"),
  actor = myc_actor()
)
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md)
  with a `chat`.

- content:

  Text to remember.

- time:

  When it was true or said. A date means the start of that day, UTC.

- source:

  Label for where it came from. Two episodes with the same source don't
  count as independent support.

- source_type:

  Who asserted it: `"user"` or `"agent"`. Defaults to `"agent"` for an
  agent actor, who can't claim anything higher, and `"user"` otherwise.
  Documents only enter through
  [`myc_compile()`](https://keatonwilson.github.io/mycelium/reference/myc_compile.md).

- kind:

  What sort of text this is.

- actor:

  Who is adding it, see
  [`myc_actor()`](https://keatonwilson.github.io/mycelium/reference/myc_actor.md).

## Value

Invisibly, counts of what changed.

## Details

When an agent's text names something similar to a known entity, a
separate entity is created and the merge is proposed in
[`myc_review_queue()`](https://keatonwilson.github.io/mycelium/reference/myc_review_queue.md).
Until then its facts aren't compared with the other entity's, and
approving the merge doesn't compare them later.
