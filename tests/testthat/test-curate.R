human <- "human:ana"
agent <- "agent:bot"
snapshot <- function(g) {
  cols <- c(
    myc_entities = "* EXCLUDE (updated_at)", myc_aliases = "*", myc_edges = "*",
    myc_edge_support = "*", myc_embeddings = "object_type, object_id, text_hash", myc_episodes = "episode_id, status", myc_attributes = "*"
  )
  purrr::imap(cols, \(sel, t) DBI::dbGetQuery(g@con, paste("SELECT", sel, "FROM", t, "ORDER BY ALL")))
}
curated <- function(env = parent.frame()) {
  g <- local_graph(env = env)
  local_llm(list(
    "Rivera" = contact("Acme", "J. Rivera", "Acme's contact is J. Rivera."),
    "Chen" = contact("Acme Corporation", "L. Chen", "Acme Corporation's contact is L. Chen."),
    "both" = contact("Acme", "L. Chen", "Acme talks to L. Chen.")
  ), judge = \(n, a) if (n == "resolve-entity") list(same = FALSE) else list(duplicates = list(), contradicts = list()), env = env)
  withr::local_options(mycelium.resolve_high = 1.1, .local_envir = env)
  myc_add_episode(g, "Rivera", time = "2025-01-01", source_type = "agent")
  myc_add_episode(g, "Chen", time = "2025-02-01")
  g
}
fact <- function(g, pattern) { e <- myc_edges(g, as_of = NULL); e$edge_id[grepl(pattern, e$fact)][[1]] }
ent <- function(g, name) { e <- myc_entities(g); e$entity_id[e$name == name] }

test_that("confirming as a human sets the top tier; as an agent it can't", {
  g <- curated()
  id <- fact(g, "Rivera")
  myc_confirm(g, id, actor = agent)
  expect_equal(myc_edges(g)$source_tier[[1]], "agent")
  expect_equal(myc_log(g)$state, "proposed")
  myc_set_policy(g, myc_policy(agent_apply = "confirm"))
  myc_confirm(g, id, actor = agent)
  expect_equal(myc_edges(g)$source_tier[[1]], "agent") # logged only
  myc_confirm(g, id, actor = human)
  expect_equal(myc_edges(g)$source_tier[[1]], "human_verified")
})

test_that("a retracted fact is gone at every as_of but kept in history", {
  g <- curated()
  id <- fact(g, "Rivera")
  myc_retract(g, id, "never true", actor = human)
  expect_false(id %in% myc_edges(g, as_of = "2025-01-15")$edge_id)
  expect_false(id %in% myc_search(g, "Rivera", as_of = "2025-01-15", top_k = 20)$edge_id)
  h <- myc_history(g, "Acme")
  expect_equal(h$status[h$edge_id == id], "retracted")
})

test_that("correct expires the old fact and links a human-verified replacement", {
  g <- curated()
  id <- fact(g, "Rivera")
  myc_correct(g, id, "Acme's contact is L. Chen, not J. Rivera.", to = "L. Chen", actor = human)
  old <- myc_edges(g, as_of = NULL)
  old <- old[old$edge_id == id, ]
  new <- myc_edges(g)
  new <- new[new$edge_id == old$invalidated_by, ]
  expect_equal(new$to, "L. Chen")
  expect_equal(new$source_tier, "human_verified")
  expect_equal(new$support, 1)
})

test_that("merge keeps the first entity and rewrites its facts", {
  g <- curated()
  myc_merge(g, c(ent(g, "Acme"), ent(g, "Acme Corporation")), actor = human)
  expect_equal(myc_entities(g, "Client")$name, "Acme")
  expect_equal(unique(myc_edges(g)$from), "Acme")
  expect_equal(nrow(myc_neighbors(g, "Acme Corporation")), 2) # old name still resolves
})

test_that("merging across types or with a missing entity is refused", {
  g <- curated()
  expect_error(myc_merge(g, c(ent(g, "Acme"), ent(g, "L. Chen")), actor = human), class = "mycelium_error_target")
  expect_error(myc_merge(g, c(ent(g, "Acme"), "ent_nope"), actor = human), class = "mycelium_error_target")
  expect_error(myc_retract(g, "edg_nope", "x", actor = human), class = "mycelium_error_target")
})

test_that("split moves the facts recorded under a mention", {
  g <- curated()
  myc_merge(g, c(ent(g, "Acme"), ent(g, "Acme Corporation")), actor = human)
  myc_split(g, ent(g, "Acme"), "Acme Corporation", "Acme Corporation", actor = human)
  expect_setequal(myc_entities(g, "Client")$name, c("Acme", "Acme Corporation"))
  expect_setequal(myc_edges(g)$from, c("Acme", "Acme Corporation"))
  expect_error(myc_split(g, ent(g, "Acme"), "Nobody", "X", actor = human), class = "mycelium_error_target")
})

test_that("every applied verb undoes exactly", {
  g <- curated()
  id <- fact(g, "Rivera")
  a <- ent(g, "Acme")
  b <- ent(g, "Acme Corporation")
  check <- function(code) {
    before <- snapshot(g)
    action <- code()
    expect_false(identical(snapshot(g), before))
    myc_undo(g, action, actor = human)
    expect_equal(snapshot(g), before)
    log <- myc_log(g)
    expect_equal(log$state[log$action_id == action], "undone")
  }
  check(function() myc_confirm(g, id, actor = human))
  check(function() myc_retract(g, id, "x", actor = human))
  check(function() myc_correct(g, id, "Acme's contact is L. Chen.", to = "L. Chen", actor = human))
  check(function() myc_merge(g, c(a, b), actor = human))
  check(function() myc_split(g, a, "Acme", "Acme Two", actor = human))
})

test_that("undo refuses when a later action touched the same thing, or twice", {
  g <- curated()
  id <- fact(g, "Rivera")
  first <- myc_confirm(g, id, actor = human)
  second <- myc_retract(g, id, "x", actor = human)
  expect_error(myc_undo(g, first, actor = human), class = "mycelium_error_undo")
  myc_undo(g, second, actor = human)
  expect_no_error(myc_undo(g, first, actor = human))
  expect_error(myc_undo(g, first, actor = human), class = "mycelium_error_undo")
})

test_that("agents propose, humans decide", {
  g <- curated()
  id <- fact(g, "Rivera")
  expect_message(p <- myc_retract(g, id, "wrong", actor = agent), "proposed")
  expect_true(id %in% myc_edges(g)$edge_id)
  expect_true(p %in% myc_review_queue(g)$id)
  expect_error(myc_decide(g, p, TRUE, actor = agent), class = "mycelium_error_policy")
  myc_decide(g, p, TRUE, actor = human)
  expect_false(id %in% myc_edges(g)$edge_id)
  log <- myc_log(g)
  row <- log[log$action_id == p, ]
  expect_equal(row$state, "applied")
  expect_equal(row$actor, agent)
  expect_equal(row$decided_by, human)
  expect_error(myc_decide(g, p, TRUE, actor = human), class = "mycelium_error_target")
})

test_that("a rejected proposal changes nothing", {
  g <- curated()
  before <- snapshot(g)
  p <- suppressMessages(myc_retract(g, fact(g, "Rivera"), "wrong", actor = agent))
  myc_decide(g, p, FALSE, actor = human)
  expect_equal(snapshot(g), before)
  expect_equal(myc_log(g)$state, "rejected")
})

test_that("a stale proposal can't be approved", {
  g <- curated()
  id <- fact(g, "Rivera")
  p <- suppressMessages(myc_correct(g, id, "New text.", actor = agent))
  myc_retract(g, id, "x", actor = human)
  expect_error(myc_decide(g, p, TRUE, actor = human), class = "mycelium_error_target")
  expect_equal(myc_log(g)$state[myc_log(g)$action_id == p], "proposed")
})

test_that("agents can't undo or change policy", {
  g <- curated()
  act <- myc_confirm(g, fact(g, "Rivera"), actor = human)
  expect_error(myc_undo(g, act, actor = agent), class = "mycelium_error_policy")
  expect_error(myc_set_policy(g, myc_policy("retract"), actor = agent), class = "mycelium_error_policy")
  expect_error(myc_policy("nonsense"), class = "mycelium_error_policy")
})

contested <- function(env = parent.frame()) {
  g <- local_graph(env = env)
  local_llm(list(
    "Rivera" = contact("Acme", "J. Rivera", "Acme's contact is J. Rivera."),
    "Chen" = contact("Acme", "L. Chen", "Acme's contact is L. Chen.")
  ), judge = contradicts_all, env = env)
  myc_add_episode(g, "Rivera", time = "2025-01-01")
  myc_add_episode(g, "Chen", time = "2025-06-01", source_type = "agent")
  g
}

test_that("approving a supersede proposal closes the old fact and clears the contest", {
  g <- contested()
  q <- myc_review_queue(g)
  p <- q$id[q$reason == "proposal"]
  expect_length(p, 1)
  myc_decide(g, p, TRUE, actor = human)
  e <- myc_edges(g, as_of = NULL)
  expect_equal(e$valid_to[e$to == "J. Rivera"], as_utc("2025-06-01"))
  expect_equal(myc_edges(g)$status, "current")
  myc_undo(g, p, actor = human)
  expect_equal(myc_edges(g)$status, c("current", "contested"))
})

test_that("rejecting a supersede proposal retracts nothing but clears the trusted fact", {
  g <- contested()
  q <- myc_review_queue(g)
  myc_decide(g, q$id[q$reason == "proposal"], FALSE, actor = human)
  e <- myc_edges(g)
  expect_equal(e$status[e$to == "J. Rivera"], "current")
  expect_equal(e$status[e$to == "L. Chen"], "contested")
})

test_that("the review queue lists each kind of problem", {
  g <- contested()
  q <- myc_review_queue(g)
  expect_true(all(c("proposal", "contested", "agent_unconfirmed") %in% q$reason))
  expect_named(q, c("reason", "id", "summary", "created_at"))
})

test_that("annotations are logged and agents may add them", {
  g <- curated()
  myc_annotate(g, fact(g, "Rivera"), "check with legal", actor = agent)
  expect_equal(myc_log(g)$state, "applied")
  expect_error(myc_annotate(g, "edg_nope", "x", actor = human), class = "mycelium_error_target")
})

test_that("propose queues even for humans and validates the action", {
  g <- curated()
  myc_propose(g, "retract", fact(g, "Rivera"), reason = "unsure", actor = human)
  expect_equal(myc_log(g)$state, "proposed")
  expect_error(myc_propose(g, "explode", "x", actor = human))
})

test_that("a failed write applies nothing and logs nothing", {
  g <- curated()
  before <- snapshot(g)
  local_mocked_bindings(write_action = function(...) stop("boom"))
  expect_error(myc_merge(g, c(ent(g, "Acme"), ent(g, "Acme Corporation")), actor = human), "boom")
  expect_equal(snapshot(g), before)
  expect_equal(nrow(myc_log(g)), 0)
})
