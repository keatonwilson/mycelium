tool_names <- function(...) purrr::map_chr(myc_tools(...), \(t) t@name)
get_tool <- function(tools, name) purrr::detect(tools, \(t) t@name == name)

tooled <- function(env = parent.frame()) {
  g <- local_graph(env = env)
  local_llm(list("Rivera" = contact("Acme", "J. Rivera", "Acme's contact is J. Rivera.")), env = env)
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2026-01-01", source = "notes")
  g
}

test_that("flags decide which tools exist", {
  g <- local_graph()
  expect_setequal(tool_names(g), c("myc_search", "myc_history", "myc_list"))
  expect_true("myc_remember" %in% tool_names(g, write = TRUE))
  expect_true(all(c("myc_retract", "myc_correct", "myc_merge", "myc_confirm") %in% tool_names(g, curate = TRUE)))
  expect_false(any(c("myc_decide", "myc_undo", "myc_set_policy") %in% tool_names(g, write = TRUE, curate = TRUE)))
})

test_that("no tool lets the model choose its actor, tier or source", {
  g <- local_graph()
  args <- unlist(purrr::map(myc_tools(g, write = TRUE, curate = TRUE), \(t) names(t@arguments@properties)))
  expect_length(intersect(args, c("actor", "source", "source_type", "tier", "source_tier", "agent")), 0)
})

test_that("tools return text with status and source", {
  g <- tooled()
  tools <- myc_tools(g)
  out <- get_tool(tools, "myc_search")(query = "Acme contact")
  expect_type(out, "character")
  expect_length(out, 1)
  expect_match(out, "J. Rivera.*current; user.*source: notes")
  expect_match(get_tool(tools, "myc_history")(entity = "Acme"), "Rivera")
})

test_that("search output carries ids only when the agent can curate", {
  g <- tooled()
  expect_no_match(get_tool(myc_tools(g), "myc_search")(query = "Acme"), "edg_")
  expect_match(get_tool(myc_tools(g, curate = TRUE), "myc_search")(query = "Acme"), "edg_")
})

test_that("remember always writes agent tier under the fixed actor", {
  g <- local_graph()
  local_llm(list("Rivera" = contact("Acme", "J. Rivera", "Acme's contact is J. Rivera.")))
  tool <- get_tool(myc_tools(g, write = TRUE, agent = "bot"), "myc_remember")
  expect_type(tool(content = "Acme's contact is J. Rivera."), "character")
  expect_equal(myc_edges(g)$source_tier, "agent")
  expect_equal(DBI::dbReadTable(g@con, "myc_episodes")$actor, "agent:bot")
})

test_that("an agent's curation goes through policy and says so", {
  g <- tooled()
  tool <- get_tool(myc_tools(g, curate = TRUE, agent = "bot"), "myc_retract")
  id <- myc_edges(g)$edge_id
  # expect_match() evaluates its argument twice, so call the tool first
  out <- tool(fact_id = id, reason = "wrong")
  expect_match(out, "approve")
  expect_equal(nrow(myc_edges(g)), 1)
  expect_equal(myc_log(g)$actor, "agent:bot")
  myc_set_policy(g, myc_policy("retract"))
  out <- tool(fact_id = id, reason = "wrong")
  expect_match(out, "Done")
  expect_equal(nrow(myc_edges(g)), 0)
})

test_that("a process-wide human actor doesn't leak into agent tools", {
  g <- tooled()
  withr::local_options(mycelium.actor = "human:ana")
  get_tool(myc_tools(g, curate = TRUE), "myc_confirm")(fact_id = myc_edges(g)$edge_id)
  expect_equal(myc_log(g)$actor, "agent:agent")
  expect_error(myc_tools(g, agent = ""), class = "mycelium_error_actor")
})

test_that("register adds the tools to a chat", {
  g <- local_graph()
  chat <- ellmer::chat_openai_compatible(base_url = "http://localhost:1", name = "x", model = "m", credentials = function() "k")
  myc_register_tools(chat, g, write = TRUE)
  expect_true(all(c("myc_search", "myc_remember") %in% names(chat$get_tools())))
})

test_that("the MCP server refuses to start interactively", {
  g <- local_graph()
  local_mocked_bindings(is_interactive = function() TRUE)
  expect_error(myc_mcp_server(g), class = "mycelium_error_mcp")
})

test_that("a graph converts to tidygraph", {
  skip_if_not_installed("tidygraph")
  g <- tooled()
  tg <- tidygraph::as_tbl_graph(g)
  expect_s3_class(tg, "tbl_graph")
  expect_equal(igraph::vcount(tg), 2)
  expect_equal(igraph::ecount(tg), 1)
  expect_equal(igraph::E(tg)$relation, "CONTACT")
})

test_that("list returns every matching fact, narrowed by entity and date", {
  g <- tooled()
  local_llm(list("Chen" = contact("Beta", "L. Chen", "Beta's contact is L. Chen.")),
    judge = \(n, a) if (n == "resolve-entity") list(same = FALSE) else list(duplicates = list(), contradicts = list()))
  myc_add_episode(g, "Beta's contact is L. Chen.", time = "2026-03-01", source = "notes")
  list_tool <- get_tool(myc_tools(g), "myc_list")
  all <- list_tool(relation = "CONTACT")
  expect_match(all, "Rivera")
  expect_match(all, "Chen")
  expect_no_match(list_tool(relation = "CONTACT", entity = "Beta"), "Rivera")
  expect_no_match(list_tool(relation = "CONTACT", as_of = "2026-02-01"), "Chen")
  expect_equal(list_tool(relation = "COMMISSIONED"), "No matching facts.")
})
