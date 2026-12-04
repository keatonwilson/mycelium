human <- "human:ana"
bot <- "agent:bot"
judge_same <- function(same) function(n, a) if (n == "resolve-entity") list(same = same) else list(duplicates = list(), contradicts = list())
ingest_doc <- function(g, raw, text, time = "2026-01-01") {
  ep <- new_episode(g, "chunk", text, "a.md", "document", "compile", as_utc(time), "document")
  res <- ingest_episode(g, ep, raw)
  if (!is.null(res$error)) stop(res$error)
}
client <- function(name, text) client_study("PAUSED", name, "Tracker", text)
remember <- function(g, text) myc_add_episode(g, text, source_type = "agent", actor = bot)
merges <- function(g) { l <- myc_log(g); l[l$action == "merge", ] }
clients <- function(g) myc_entities(g, "Client")
doc_one <- "Acme paused the Tracker study."
bot_one <- "Acme Holdings paused Tracker."

# A document names Acme, then an agent names Acme Holdings.
agent_match <- function(same = TRUE, env = parent.frame()) {
  g <- local_graph(env = env)
  withr::local_options(mycelium.resolve_low = 0.1, mycelium.resolve_high = 1.1, .local_envir = env)
  local_llm(list("Acme Holdings" = client("Acme Holdings", bot_one)), judge = judge_same(same), env = env)
  ingest_doc(g, client("Acme", doc_one), doc_one)
  remember(g, bot_one)
  g
}

test_that("an agent's LLM match is proposed, not applied", {
  g <- agent_match()
  expect_setequal(clients(g)$name, c("Acme", "Acme Holdings"))
  expect_equal(merges(g)$state, "proposed")
  acme <- clients(g)$entity_id[clients(g)$name == "Acme"]
  expect_equal(unlist(from_json(merges(g)$target_ids))[[1]], acme)
  expect_equal(clients(g)$aliases[clients(g)$name == "Acme"][[1]], "Acme")
  q <- myc_review_queue(g)
  expect_match(q$summary[q$reason == "proposal"], "Acme Holdings.*Acme")
})

test_that("an agent's embedding match is proposed too", {
  g <- local_graph()
  withr::local_options(mycelium.resolve_low = 0.1, mycelium.resolve_high = 0.2)
  local_llm(list("Northwinds" = client("Northwinds", "Northwinds paused Tracker.")), judge = judge_same(FALSE))
  ingest_doc(g, client("Northwind", "Northwind paused Tracker."), "Northwind paused Tracker.")
  remember(g, "Northwinds paused Tracker.")
  expect_equal(nrow(clients(g)), 2)
  expect_equal(nrow(merges(g)), 1)
})

test_that("repeating the name doesn't propose again", {
  g <- agent_match()
  remember(g, bot_one)
  expect_equal(nrow(merges(g)), 1)
  expect_equal(nrow(clients(g)), 2)
})

test_that("an agent's entity can't capture a later document's name", {
  g <- agent_match()
  text <- "Acme Holdings has paused the Tracker."
  ingest_doc(g, client("Acme Holdings", text), text)
  e <- myc_edges(g)
  expect_equal(e$from[e$fact == text], "Acme")
})

test_that("a document reuses an agent's entity when nothing trusted matches", {
  g <- agent_match(same = FALSE)
  text <- "Acme Holdings has paused the Tracker."
  ingest_doc(g, client("Acme Holdings", text), text)
  expect_equal(nrow(clients(g)), 2)
})

test_that("the judge isn't shown agent facts when resolving a document", {
  g <- agent_match()
  acme <- clients(g)$entity_id[clients(g)$name == "Acme"]
  DBI::dbExecute(g@con, "UPDATE myc_edges SET from_id = ? WHERE source_tier = 'agent'", params = list(acme))
  expect_equal(entity_about(g, acme, "document"), doc_one)
  expect_match(entity_about(g, acme, "agent"), bot_one, fixed = TRUE)
})

test_that("known names offered to a document exclude agent names", {
  g <- agent_match()
  expect_false("Acme Holdings (Client)" %in% known_names(g, bot_one, "document"))
  expect_true("Acme (Client)" %in% known_names(g, bot_one, "document"))
  expect_true("Acme Holdings (Client)" %in% known_names(g, bot_one, "agent"))
})

test_that("an agent-chosen display name isn't offered once a document uses that entity", {
  g <- local_graph()
  local_llm(list("ACME" = client("ACME", "ACME paused Tracker.")), judge = judge_same(FALSE))
  remember(g, "ACME paused Tracker.")
  ingest_doc(g, client("Acme", doc_one), doc_one)
  expect_equal(nrow(clients(g)), 1)
  expect_true("Acme (Client)" %in% known_names(g, doc_one, "document"))
  expect_false("ACME (Client)" %in% known_names(g, doc_one, "document"))
})

test_that("approving makes the name trusted, and undo restores everything", {
  g <- agent_match()
  tabs <- c("myc_entities", "myc_aliases", "myc_edges", "myc_edge_support", "myc_attributes")
  snap <- function() purrr::map(tabs, \(t) { d <- DBI::dbReadTable(g@con, t); d[do.call(order, unname(d)), , drop = FALSE] |> `rownames<-`(NULL) })
  before <- snap()
  act <- merges(g)$action_id
  myc_decide(g, act, TRUE, actor = human)
  expect_equal(nrow(clients(g)), 1)
  expect_equal(resolve_one(g, "Client", "Acme Holdings", NULL, "x", "document")$method, "alias")
  myc_undo(g, act, actor = human)
  expect_equal(snap(), before)
})

test_that("a merge an agent may apply itself doesn't make the name trusted", {
  g <- agent_match(same = FALSE)
  myc_set_policy(g, myc_policy("merge"), actor = human)
  x <- clients(g)
  myc_merge(g, x$entity_id[match(c("Acme", "Acme Holdings"), x$name)], actor = bot)
  expect_equal(nrow(clients(g)), 1)
  expect_equal(resolve_one(g, "Client", "Acme Holdings", NULL, "x", "document")$method, "new")
})

test_that("rejecting keeps two entities", {
  g <- agent_match()
  myc_decide(g, merges(g)$action_id, FALSE, actor = human)
  remember(g, bot_one)
  expect_equal(nrow(clients(g)), 2)
  expect_equal(nrow(merges(g)), 1)
})

test_that("a failed agent episode leaves no proposal", {
  g <- local_graph()
  withr::local_options(mycelium.resolve_low = 0.1, mycelium.resolve_high = 1.1)
  local_llm(list("Acme Holdings" = client("Acme Holdings", bot_one)), judge = judge_same(TRUE))
  ingest_doc(g, client("Acme", doc_one), doc_one)
  local_mocked_bindings(write_support = function(...) stop("boom"))
  expect_error(remember(g, bot_one))
  expect_equal(nrow(merges(g)), 0)
  expect_equal(nrow(clients(g)), 1)
})

test_that("an agent allowed to split or correct doesn't create trusted names", {
  g <- agent_match(same = FALSE)
  myc_set_policy(g, myc_policy(c("split", "correct")), actor = human)
  e <- myc_edges(g)
  mine <- e[e$source_tier == "agent", ]
  myc_correct(g, mine$edge_id, "Acme Holdings paused Atlas.", to = "Atlas", actor = bot)
  myc_split(g, mine$from_id, "Acme Holdings", "Trusty", actor = bot)
  expect_false(any(c("Atlas", "Trusty", "Acme Holdings") %in% trusted_names(g, "document")$name))
})

test_that("a name a person chose in a split is trusted", {
  g <- agent_match(same = FALSE)
  myc_split(g, myc_edges(g)$from_id[myc_edges(g)$source_tier == "agent"], "Acme Holdings", "Holdco", actor = human)
  expect_equal(resolve_one(g, "Client", "Holdco", NULL, "x", "document")$method, "exact")
})
