test_that("an episode failing mid-commit leaves only a failed episode row", {
  g <- local_graph()
  local_llm(list(one = client_study("PAUSED", "Acme", "Tracker", "one")))
  local_mocked_bindings(write_support = function(...) stop("disk on fire"))
  expect_error(myc_add_episode(g, "one"), class = "mycelium_error_episode")
  n <- function(t) nrow(DBI::dbReadTable(g@con, t))
  expect_equal(n("myc_entities") + n("myc_edges") + n("myc_aliases") + n("myc_embeddings"), 0)
  ep <- DBI::dbReadTable(g@con, "myc_episodes")
  expect_equal(ep$status, "failed")
  expect_match(ep$error, "disk on fire")
})

test_that("a failed extraction is recorded as failed", {
  g <- local_graph()
  local_llm(list(one = NULL))
  local_mocked_bindings(llm_extract = function(...) list(NULL))
  expect_error(myc_add_episode(g, "one"), class = "mycelium_error_episode")
  expect_equal(DBI::dbReadTable(g@con, "myc_episodes")$status, "failed")
})

test_that("memory can't claim document provenance or empty content", {
  g <- local_graph()
  expect_error(myc_add_episode(g, "x", source_type = "document"))
  expect_error(myc_add_episode(g, "  "), class = "mycelium_error_episode")
})

test_that("a graph without a chat can't extract", {
  g <- local_graph()
  expect_error(myc_add_episode(g, "x"), class = "mycelium_error_chat")
})

test_that("the summary counts what happened", {
  g <- local_graph()
  local_llm(list(one = client_study("PAUSED", "Acme", "Tracker", "one")))
  s <- myc_add_episode(g, "one")
  expect_equal(s$created, 2)
  expect_equal(s$added, 1)
})

test_that("ungrounded facts are stored but marked", {
  g <- local_graph()
  local_llm(list(one = client_study("PAUSED", "Acme", "Tracker", "Acme paused it", evidence = "never said this")))
  myc_add_episode(g, "one")
  expect_false(myc_edges(g)$grounded)
})

long <- function(n) sprintf("Acme commissioned study number %d for its brand team this year.", n)
ext <- function(n) client_study("COMMISSIONED", "Acme", paste("Study", n), long(n))
no_contra <- function(name, args) if (name == "resolve-entity") list(same = FALSE) else list(duplicates = list(), contradicts = list())

test_that("compile is incremental and skips a bad chunk", {
  store <- local_store()
  for (i in 1:3) add_doc(store, long(i), paste0(i, ".md"))
  g <- local_graph(store)
  calls <- local_llm(list("number 1" = ext(1), "number 2" = "garbage", "number 3" = ext(3)), judge = no_contra)
  s <- suppressWarnings(myc_compile(g))
  expect_equal(c(s$episodes, s$failed), c(2, 1))
  expect_equal(sort(myc_edges(g)$source), c("1.md", "3.md"))
  n <- calls$extract
  local_llm(list("number 2" = ext(2)), judge = no_contra)
  expect_equal(myc_compile(g)$episodes, 1) # only the failed one is retried
  expect_false("failed" %in% DBI::dbReadTable(g@con, "myc_episodes")$status)
  calls <- local_llm()
  expect_equal(myc_compile(g)$episodes, 0)
  expect_equal(calls$extract, 0)
})

test_that("dry_run estimates without calling or writing", {
  store <- local_store()
  add_doc(store, long(1), "1.md")
  g <- local_graph(store)
  calls <- local_llm()
  est <- myc_compile(g, dry_run = TRUE)
  expect_equal(est$calls, 1)
  expect_gt(est$est_input_tokens, 0)
  expect_equal(nrow(DBI::dbReadTable(g@con, "myc_episodes")), 0)
})

test_that("removed documents orphan their facts, and restoring them costs nothing", {
  store <- local_store()
  add_doc(store, long(1), "1.md")
  add_doc(store, long(2), "2.md")
  g <- local_graph(store)
  local_llm(list("number 1" = ext(1), "number 2" = ext(2)), judge = no_contra)
  myc_compile(g)
  ragnar::ragnar_store_sync(store, keep = "1.md", rebuild_index = FALSE)
  calls <- local_llm()
  myc_compile(g)
  e <- myc_edges(g)
  expect_equal(e$support[e$source == "2.md"], 0)
  expect_equal(nrow(e), 2)
  add_doc(store, long(2), "2.md")
  myc_compile(g)
  expect_equal(sort(myc_edges(g)$support), c(1, 1))
  expect_equal(calls$extract, 0)
})

test_that("compile takes document dates from a function", {
  store <- local_store()
  add_doc(store, long(1), "1.md")
  g <- local_graph(store)
  local_llm(list("number 1" = ext(1)))
  myc_compile(g, time = \(chunks) as.Date(rep("2026-04-02", nrow(chunks))))
  expect_equal(myc_edges(g)$valid_from, as_utc("2026-04-02"))
  expect_equal(DBI::dbReadTable(g@con, "myc_episodes")$time_basis, "document")
})

test_that("limit caps the number of chunks", {
  store <- local_store()
  for (i in 1:3) add_doc(store, long(i), paste0(i, ".md"))
  g <- local_graph(store)
  local_llm(list("number" = ext(1)), judge = no_contra)
  expect_equal(myc_compile(g, limit = 2)$episodes, 2)
})

test_that("compile's warning gives the API's reason when a failure has one", {
  store <- local_store()
  for (i in 1:3) add_doc(store, long(i), paste0(i, ".md"))
  g <- local_graph(store)
  local_llm(judge = no_contra)
  local_mocked_bindings(llm_extract = function(chat, prompts, ...) list(NULL, NULL, simpleError("HTTP 529 Overloaded")))
  expect_warning(myc_compile(g), "529 Overloaded")
})
