# Give an agent access to the graph

Give an agent access to the graph

## Usage

``` r
myc_tools(g, write = FALSE, curate = FALSE, agent = "agent", max_tokens = 1500)

myc_register_tools(
  chat,
  g,
  write = FALSE,
  curate = FALSE,
  agent = "agent",
  max_tokens = 1500
)

myc_mcp_server(g, write = FALSE, curate = FALSE, agent = "mcp")
```

## Arguments

- g:

  A
  [`myc_graph()`](https://keatonwilson.github.io/mycelium/reference/myc_graph.md).

- write:

  Include a tool to remember new information. It needs a graph with a
  `chat`, and blocks for a few seconds while facts are extracted.

- curate:

  Include tools to confirm, retract, correct, merge and annotate. What
  they may do without review is set by
  [`myc_set_policy()`](https://keatonwilson.github.io/mycelium/reference/myc_policy.md).

- agent:

  Name recorded in the log for everything this agent does.

- max_tokens:

  Rough size limit for results.

- chat:

  An ellmer chat.

## Value

`myc_tools()` returns a list of ellmer tools. `myc_register_tools()`
returns `chat` invisibly. `myc_mcp_server()` serves the tools and
doesn't return; it must run in a non-interactive R process, which holds
the graph's write lock. MCP clients wait only a few seconds for a server
to start, and by default duckdb downloads its extensions again in every
new R process; create `~/.duckdb`, or set `DUCKDB_R_HOME`, so they are
kept and the server starts in about a second.
