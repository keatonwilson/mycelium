# Export the graph as context for commons

Writes one Markdown file per entity for
`commons::context_layer(files = )`. commons shows an answer as Cited
when the text it quotes occurs in these files, so they only hold text
that is safe to cite:

## Usage

``` r
myc_commons_context(
  g,
  dir,
  as_of = Sys.time(),
  min_source = c("document", "human_verified")
)
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- dir:

  Directory to write to, created if needed. Files that
  `myc_commons_context()` wrote there before and no longer needs are
  deleted; other files are never touched.

- as_of:

  Export facts true at this time. A date means the end of that day, UTC.

- min_source:

  `"document"` includes quotes from documents; `"human_verified"`
  exports confirmed facts only.

## Value

The paths of the files, for `commons::context_layer(files = )`.

## Details

- A fact's own sentence, once a person has confirmed it with
  [`myc_confirm()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  or written it with
  [`myc_correct()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md).

- Otherwise, the sentence of the source document that the fact was
  extracted from. The wording the model wrote is left out.

Contested facts, facts whose document has left the store, facts without
a matching quote, and anything only a user or an agent said are left out
until a person confirms them.

The files are a snapshot: run this again after compiling or curating.
commons labels every match "documentation", and a real quote can still
be misread.
