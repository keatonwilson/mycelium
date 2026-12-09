# Using mycelium with commons

[commons](https://posit-dev.github.io/commons/r/) builds data-analysis
agents that mark each answer Trusted, Cited or Untrusted. An answer is
Cited when the text it quotes appears in the agent’s context files.
[`myc_commons_context()`](https://keatonwilson.github.io/mycelium/reference/myc_commons_context.md)
writes those files from the graph, holding only text that is safe to
cite.

``` r

paths <- myc_commons_context(g, "context/")
agent <- commons::agent(
  ellmer::chat_anthropic(),
  commons::commons(context_layer = commons::context_layer(files = paths))
)
```

## What goes in the files

One Markdown file per entity:

    # Northwind Traders

    ## Confirmed

    Northwind Traders's contact is Marcus Bell.
    Since 2026-05-01. Confirmed by a person.

    ## From the documents

    "Since 1 May 2026, Marcus Bell has been the account contact for Northwind Traders."
    Source: 2026-05-04-northwind-contact.md, dated 2026-05-04.

- A fact’s own sentence is written only once a person has confirmed it.
  The model wrote that sentence, so before confirmation it isn’t
  something to cite.
- Otherwise the export quotes the source document: the whole sentence
  the fact came from, so a clipped quote can’t lose a “not”.
- Contested facts, facts whose document has left the store, facts
  without a matching quote, and anything only a user or an agent said
  are left out.

## Keeping it current

The files are a snapshot. Run
[`myc_commons_context()`](https://keatonwilson.github.io/mycelium/reference/myc_commons_context.md)
again after compiling or curating. Unchanged facts give identical files,
so commons only re-indexes what changed. The function only deletes files
it wrote itself, and refuses to overwrite any other file in the folder.
