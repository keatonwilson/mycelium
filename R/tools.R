# Each tool is defined once here; ellmer and MCP both use these definitions. The actor
# is fixed in the closure and is never an argument, so a model can't claim to be a person.

#' Give an agent access to the graph
#'
#' @param g A [myc_graph()].
#' @param write Include a tool to remember new information. It needs a graph with a
#'   `chat`, and blocks for a few seconds while facts are extracted.
#' @param curate Include tools to confirm, retract, correct, merge and annotate. What
#'   they may do without review is set by [myc_set_policy()].
#' @param agent Name recorded in the log for everything this agent does.
#' @param max_tokens Rough size limit for results.
#' @param chat An ellmer chat.
#' @returns `myc_tools()` returns a list of ellmer tools. `myc_register_tools()` returns
#'   `chat` invisibly. `myc_mcp_server()` serves the tools and doesn't return; it must
#'   run in a non-interactive R process, which holds the graph's write lock. MCP clients
#'   wait only a few seconds for a server to start, and by default duckdb downloads its
#'   extensions again in every new R process; create `~/.duckdb`, or set
#'   `DUCKDB_R_HOME`, so they are kept and the server starts in about a second.
#' @export
myc_tools <- function(g, write = FALSE, curate = FALSE, agent = "agent", max_tokens = 1500) {
  actor <- myc_actor(paste0("agent:", agent))
  show <- function(x, keep = "first") {
    if (curate && nrow(x) > 0) x$fact <- paste0("(", x$edge_id, ") ", x$fact)
    myc_context(x, max_tokens, keep)
  }
  id_arg <- ellmer::type_string("A fact id such as edg_0123, from search results")
  why <- ellmer::type_string("Why this change is right")
  act <- function(code) {
    id <- suppressMessages(code)
    state <- get_action(g, id)$state
    if (state == "applied") paste("Done:", id) else paste0("Proposed as ", id, ". A person needs to approve it before it takes effect.")
  }
  read <- ellmer::tool_annotations(read_only_hint = TRUE, open_world_hint = FALSE)

  c(
    list(
      ellmer::tool(
        function(query, as_of = NULL) {
          show(myc_search(g, query, as_of = if (is.null(as_of) || !nzchar(as_of)) Sys.time() else as_of))
        },
        name = "myc_search",
        description = "Search the knowledge graph for facts about people, organizations and things, and how they connect. Each fact lists its status, who asserted it, when it held and its source; mention these when they matter.",
        arguments = list(
          query = ellmer::type_string("What to look for"),
          as_of = ellmer::type_string("Optional YYYY-MM-DD: what was true on that date", required = FALSE)
        ),
        annotations = read
      ),
      ellmer::tool(
        function(entity) show(myc_history(g, entity), keep = "last"),
        name = "myc_history",
        description = "Everything recorded about one entity, oldest first, including facts that ended or were retracted. A long history leaves out the oldest facts and says how many.",
        arguments = list(entity = ellmer::type_string("Name of the entity")),
        annotations = read
      )
    ),
    # Search ranks and cuts off; questions like "every study Sam leads" need all matches.
    if (length(g@schema@relations)) list(ellmer::tool(
      function(relation, entity = NULL, as_of = NULL) {
        x <- edge_rows(g, as_of = if (is.null(as_of) || !nzchar(as_of)) Sys.time() else as_of)
        x <- x[x$relation == relation, ]
        if (!is.null(entity) && nzchar(entity)) {
          id <- find_entity(g, entity)
          x <- x[x$from_id == id | x$to_id == id, ]
        }
        show(new_facts(x))
      },
      name = "myc_list",
      description = "List every fact of one relation that holds on a date, optionally only those involving one entity. Unlike search it leaves nothing out, so use it to list or count things.",
      arguments = list(
        relation = ellmer::type_enum(names(g@schema@relations), "The relation"),
        entity = ellmer::type_string("Optional name of an entity the facts must involve", required = FALSE),
        as_of = ellmer::type_string("Optional YYYY-MM-DD: what was true on that date", required = FALSE)
      ),
      annotations = read
    )),
    if (write) list(ellmer::tool(
      function(content) {
        s <- myc_add_episode(g, content, source = actor, source_type = "agent", actor = actor)
        paste0("Remembered: ", s$added, " new facts, ", s$closed, " superseded, ", s$contested, " contested.")
      },
      name = "myc_remember",
      description = "Remember something learned in this conversation. Write complete sentences that name everyone and everything involved.",
      arguments = list(content = ellmer::type_string("What to remember"))
    )),
    if (curate) list(
      ellmer::tool(function(fact_id) act(myc_confirm(g, fact_id, actor = actor)),
        name = "myc_confirm", description = "Say that a fact looks right.", arguments = list(fact_id = id_arg)),
      ellmer::tool(function(fact_id, reason) act(myc_retract(g, fact_id, reason, actor = actor)),
        name = "myc_retract", description = "Say that a fact was never true. If it stopped being true, remember the change instead.",
        arguments = list(fact_id = id_arg, reason = why)),
      ellmer::tool(function(fact_id, new_fact, reason) act(myc_correct(g, fact_id, new_fact, reason, actor = actor)),
        name = "myc_correct", description = "Replace a wrong fact with a corrected sentence about the same entities.",
        arguments = list(fact_id = id_arg, new_fact = ellmer::type_string("The corrected sentence"), reason = why)),
      ellmer::tool(
        function(keep, duplicate, reason) {
          act(myc_merge(g, c(find_entity(g, keep), find_entity(g, duplicate)), reason, actor = actor))
        },
        name = "myc_merge", description = "Say that two names are the same entity.",
        arguments = list(keep = ellmer::type_string("Name to keep"), duplicate = ellmer::type_string("Duplicate name"), reason = why)),
      ellmer::tool(function(fact_id, note) act(myc_annotate(g, fact_id, note, actor = actor)),
        name = "myc_annotate", description = "Attach a note to a fact.",
        arguments = list(fact_id = id_arg, note = ellmer::type_string("The note")))
    )
  )
}

#' @rdname myc_tools
#' @export
myc_register_tools <- function(chat, g, write = FALSE, curate = FALSE, agent = "agent", max_tokens = 1500) {
  chat$register_tools(myc_tools(g, write, curate, agent, max_tokens))
  invisible(chat)
}

#' @rdname myc_tools
#' @export
myc_mcp_server <- function(g, write = FALSE, curate = FALSE, agent = "mcp") {
  check_installed("mcptools", "to serve the graph over MCP.")
  if (is_interactive()) {
    myc_abort("Run {.fn myc_mcp_server} from a non-interactive script, such as {.code Rscript server.R}.", "mcp")
  }
  mcptools::mcp_server(myc_tools(g, write, curate, agent), session_tools = FALSE)
}
