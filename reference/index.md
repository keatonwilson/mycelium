# Package index

## Set up

- [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md)
  [`myc_close()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md)
  : Open or create a context graph
- [`myc_schema()`](https://keatonwilson.github.io/mycelium/reference/myc_schema.md)
  [`myc_relation()`](https://keatonwilson.github.io/mycelium/reference/myc_schema.md)
  : Define what the graph can contain
- [`myc_backend_duckdb()`](https://keatonwilson.github.io/mycelium/reference/myc_backend_duckdb.md)
  : Store the graph in DuckDB

## Add knowledge

- [`myc_compile()`](https://keatonwilson.github.io/mycelium/reference/myc_compile.md)
  : Compile a ragnar store into the graph
- [`myc_add_episode()`](https://keatonwilson.github.io/mycelium/reference/myc_add_episode.md)
  : Add a memory

## Ask

- [`myc_search()`](https://keatonwilson.github.io/mycelium/reference/myc_search.md)
  [`myc_context()`](https://keatonwilson.github.io/mycelium/reference/myc_search.md)
  : Search the graph
- [`myc_neighbors()`](https://keatonwilson.github.io/mycelium/reference/myc_neighbors.md)
  [`myc_history()`](https://keatonwilson.github.io/mycelium/reference/myc_neighbors.md)
  : Explore around an entity
- [`myc_from_chunks()`](https://keatonwilson.github.io/mycelium/reference/myc_from_chunks.md)
  : Facts linked to retrieved chunks
- [`myc_entities()`](https://keatonwilson.github.io/mycelium/reference/myc_entities.md)
  [`myc_edges()`](https://keatonwilson.github.io/mycelium/reference/myc_entities.md)
  : Entities and facts as tibbles
- [`myc_attributes()`](https://keatonwilson.github.io/mycelium/reference/myc_attributes.md)
  : Every claim made about entity attributes
- [`as_tbl_graph(`*`<mycelium::myc_graph>`*`)`](https://keatonwilson.github.io/mycelium/reference/as_tbl_graph.myc_graph.md)
  : Convert a graph to tidygraph

## Curate

- [`myc_confirm()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  [`myc_retract()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  [`myc_correct()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  [`myc_merge()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  [`myc_split()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  [`myc_annotate()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  [`myc_propose()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
  : Curate facts and entities
- [`myc_decide()`](https://keatonwilson.github.io/mycelium/reference/myc_decide.md)
  [`myc_undo()`](https://keatonwilson.github.io/mycelium/reference/myc_decide.md)
  : Decide on proposals and undo changes
- [`myc_review_queue()`](https://keatonwilson.github.io/mycelium/reference/myc_review_queue.md)
  [`myc_log()`](https://keatonwilson.github.io/mycelium/reference/myc_review_queue.md)
  : Review queue and audit log
- [`myc_policy()`](https://keatonwilson.github.io/mycelium/reference/myc_policy.md)
  [`myc_set_policy()`](https://keatonwilson.github.io/mycelium/reference/myc_policy.md)
  : What agents may do without review
- [`myc_actor()`](https://keatonwilson.github.io/mycelium/reference/myc_actor.md)
  : Who is acting

## Agents and commons

- [`myc_tools()`](https://keatonwilson.github.io/mycelium/reference/myc_tools.md)
  [`myc_register_tools()`](https://keatonwilson.github.io/mycelium/reference/myc_tools.md)
  [`myc_mcp_server()`](https://keatonwilson.github.io/mycelium/reference/myc_tools.md)
  : Give an agent access to the graph
- [`myc_commons_context()`](https://keatonwilson.github.io/mycelium/reference/myc_commons_context.md)
  : Export the graph as context for commons
