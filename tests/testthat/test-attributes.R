human <- "human:ana"
said <- function(industry, client = "Acme") {
  x <- client_study("COMMISSIONED", client, "Tracker", "Acme commissioned Tracker.")
  x$Client[[1]]$industry <- industry
  x
}
# Every episode says the same fact, so only the attribute differs.
say <- function(g, industry, tier, time, client = "Acme") {
  local_llm(list("about" = said(industry, client)), judge = \(n, a) if (n == "resolve-entity") list(same = FALSE) else list(duplicates = list(), contradicts = list()))
  if (tier == "document") {
    ep <- new_episode(g, "chunk", paste("about", industry), paste0(time, ".md"), "document", "compile", as_utc(time), "document")
    res <- ingest_episode(g, ep, said(industry, client))
    if (!is.null(res$error)) stop(res$error)
  } else {
    myc_add_episode(g, paste("about", industry), time = time, source_type = tier, actor = if (tier == "agent") "agent:bot" else human)
  }
}
industry <- function(g, as_of = Sys.time(), name = "Acme") {
  x <- myc_entities(g, "Client", as_of = as_of)
  a <- x$attributes[x$name == name]
  if (is.na(a)) NA_character_ else from_json(a)$industry %||% NA_character_
}
conflicts <- function(g) { q <- myc_review_queue(g); q[q$reason == "attribute_conflict", ] }

test_that("an agent can't replace a more trusted value, but its claim is kept and queued", {
  g <- local_graph()
  say(g, "Pharma", "user", "2026-01-01")
  say(g, "Gambling", "agent", "2026-06-01")
  expect_equal(industry(g), "Pharma")
  expect_setequal(myc_attributes(g)$value, c("Pharma", "Gambling"))
  expect_match(conflicts(g)$summary, "Acme.*industry.*Gambling.*Pharma")
})

test_that("among equals the newest wins, and as_of shows what held then", {
  g <- local_graph()
  say(g, "Pharma", "user", "2025-01-01")
  say(g, "Biotech", "user", "2026-01-01")
  expect_equal(industry(g), "Biotech")
  expect_equal(industry(g, "2025-06-01"), "Pharma")
  expect_true(is.na(industry(g, "2024-06-01")))
  expect_equal(nrow(conflicts(g)), 0)
})

test_that("older news arriving late doesn't win", {
  g <- local_graph()
  say(g, "Biotech", "user", "2026-01-01")
  say(g, "Pharma", "user", "2025-01-01")
  expect_equal(industry(g), "Biotech")
})

test_that("a higher tier wins even when older", {
  g <- local_graph()
  say(g, "Gambling", "agent", "2026-01-01")
  say(g, "Pharma", "document", "2025-01-01")
  expect_equal(industry(g), "Pharma")
  expect_equal(nrow(conflicts(g)), 1)
})

test_that("an outdated lower-tier claim isn't a conflict, nor is agreement", {
  g <- local_graph()
  say(g, "Pharma", "agent", "2025-01-01")
  say(g, "Biotech", "user", "2026-01-01")
  say(g, "Biotech", "agent", "2026-02-01")
  expect_equal(nrow(conflicts(g)), 0)
})

test_that("equal tier and date with different values is a conflict", {
  g <- local_graph()
  say(g, "Pharma", "user", "2026-01-01")
  say(g, "Biotech", "user", "2026-01-01")
  expect_equal(nrow(conflicts(g)), 1)
})

test_that("repeating a value adds no claim, returning to an old value does", {
  g <- local_graph()
  say(g, "Pharma", "user", "2024-01-01")
  say(g, "Pharma", "user", "2024-06-01")
  expect_equal(nrow(myc_attributes(g)), 1)
  say(g, "Biotech", "user", "2025-01-01")
  say(g, "Pharma", "user", "2026-01-01")
  expect_equal(nrow(myc_attributes(g)), 3)
  expect_equal(industry(g), "Pharma")
})

test_that("confirming a claim makes it win, retracting removes it, and both undo", {
  g <- local_graph()
  say(g, "Pharma", "user", "2026-01-01")
  say(g, "Gambling", "agent", "2026-06-01")
  id <- conflicts(g)$id
  before <- DBI::dbReadTable(g@con, "myc_attributes")
  act <- myc_confirm(g, id, actor = human)
  expect_equal(industry(g), "Gambling")
  expect_equal(nrow(conflicts(g)), 0)
  myc_undo(g, act, actor = human)
  expect_equal(DBI::dbReadTable(g@con, "myc_attributes"), before)
  act <- myc_retract(g, id, "wrong", actor = human)
  expect_equal(nrow(conflicts(g)), 0)
  expect_equal(myc_attributes(g)$status[myc_attributes(g)$attribute_id == id], "retracted")
  myc_undo(g, act, actor = human)
  expect_equal(nrow(conflicts(g)), 1)
})

test_that("agents can only propose on attributes and can't correct or merge them", {
  g <- local_graph()
  say(g, "Pharma", "user", "2026-01-01")
  id <- myc_attributes(g)$attribute_id
  suppressMessages(myc_retract(g, id, "x", actor = "agent:bot"))
  expect_equal(industry(g), "Pharma")
  expect_error(myc_correct(g, id, "x", actor = human), class = "mycelium_error_target")
  expect_error(myc_merge(g, c(id, id), actor = human), class = "mycelium_error_target")
})

test_that("claims follow merges and splits, and come back on undo", {
  g <- local_graph()
  withr::local_options(mycelium.resolve_high = 1.1)
  say(g, "Pharma", "user", "2025-01-01")
  say(g, "Biotech", "user", "2026-01-01", client = "Acme Corporation")
  ids <- myc_entities(g, "Client")
  ids <- ids$entity_id[match(c("Acme", "Acme Corporation"), ids$name)]
  before <- DBI::dbReadTable(g@con, "myc_attributes")
  act <- myc_merge(g, ids, actor = human)
  expect_equal(industry(g), "Biotech")
  expect_equal(industry(g, "2025-06-01"), "Pharma")
  myc_undo(g, act, actor = human)
  expect_setequal(DBI::dbReadTable(g@con, "myc_attributes")$entity_id, before$entity_id)
  myc_merge(g, ids, actor = human)
  myc_split(g, ids[[1]], "Acme Corporation", "Acme Corporation", actor = human)
  expect_equal(industry(g), "Pharma")
  expect_equal(industry(g, name = "Acme Corporation"), "Biotech")
})

test_that("keys outside the schema are dropped and other types survive", {
  schema <- myc_schema(list(Client = ellmer::type_object(
    name = ellmer::type_string(), size = ellmer::type_integer(), tags = ellmer::type_array(ellmer::type_string())
  )))
  g <- quiet_duckdb(myc_graph(local_store(), schema = schema))
  withr::defer(myc_close(g))
  local_llm(list("x" = list(Client = list(list(name = "Acme", size = 40L, tags = list("a", "b"), hacked = "yes")))))
  myc_add_episode(g, "x")
  expect_equal(from_json(myc_entities(g)$attributes), list(size = 40L, tags = list("a", "b")))
})

test_that("a failed episode leaves no claims", {
  g <- local_graph()
  local_mocked_bindings(write_support = function(...) stop("boom"))
  expect_error(say(g, "Pharma", "user", "2026-01-01"))
  expect_equal(nrow(myc_attributes(g)), 0)
})

test_that("an agent can't ground a document fact by quoting itself", {
  g <- local_graph()
  fact <- "Acme's contact is J. Rivera."
  raw <- contact("Acme", "J. Rivera", fact)
  raw$CONTACT[[1]]$evidence <- "words that are not in the document"
  ep <- new_episode(g, "chunk", "The document text.", "a.md", "document", "compile", as_utc("2026-01-01"), "document")
  expect_null(ingest_episode(g, ep, raw)$error)
  local_llm(list("Rivera" = contact("Acme", "J. Rivera", fact)))
  myc_add_episode(g, fact, time = "2026-02-01", source_type = "agent", actor = "agent:bot")
  e <- myc_edges(g)
  expect_equal(nrow(e), 1)
  expect_false(e$grounded)
  expect_true("ungrounded" %in% myc_review_queue(g)$reason)
})

test_that("agent support doesn't hide that a document fact lost its document", {
  g <- local_graph()
  fact <- "Acme's contact is J. Rivera."
  ep <- new_episode(g, "chunk", fact, "a.md", "document", "compile", as_utc("2026-01-01"), "document")
  expect_null(ingest_episode(g, ep, contact("Acme", "J. Rivera", fact))$error)
  local_llm(list("Rivera" = contact("Acme", "J. Rivera", fact)))
  myc_add_episode(g, fact, time = "2026-02-01", source_type = "agent", actor = "agent:bot")
  sync_orphans(g, character())
  expect_true("source_removed" %in% myc_review_queue(g)$reason)
})

test_that("between a user and a document the newer claim wins", {
  g <- local_graph()
  say(g, "Pharma", "document", "2026-01-01")
  say(g, "Biotech", "user", "2026-03-01")
  expect_equal(industry(g), "Biotech")
  say(g, "Retail", "user", "2025-06-01")
  expect_equal(industry(g), "Biotech")
  expect_equal(nrow(conflicts(g)), 0)
})
