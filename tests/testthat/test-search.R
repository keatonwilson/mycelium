seeded <- function(env = parent.frame(), store = local_store(env = env)) {
  g <- local_graph(store, env = env)
  local_llm(list(
    "commissioned" = client_study("COMMISSIONED", "Acme Corp", "Brand Tracker", "Acme Corp commissioned the Brand Tracker study."),
    "paused" = client_study("PAUSED", "Acme Corp", "Brand Tracker", "Acme Corp paused the Brand Tracker study."),
    "Globex" = client_study("COMMISSIONED", "Globex", "Brand Tracker", "Globex funds the Brand Tracker study."),
    "Initech" = contact("Initech", "Bill L.", "Initech's contact is Bill L."),
    "Rivera" = contact("Acme Corp", "J. Rivera", "Acme Corp's contact is J. Rivera."),
    "Chen" = contact("Acme Corp", "L. Chen", "Acme Corp's contact is L. Chen.")
  ), judge = function(name, args) {
    if (name == "resolve-entity") return(list(same = FALSE))
    hit <- if (grepl("L. Chen", args$fact)) grep("Rivera", strsplit(args$existing, "\n")[[1]]) else integer()
    list(duplicates = list(), contradicts = as.list(hit))
  }, env = env)
  myc_add_episode(g, "commissioned", time = "2026-04-02", source = "sow")
  myc_add_episode(g, "paused", time = "2026-11-20", source = "standup", source_type = "agent")
  myc_add_episode(g, "Globex", time = "2026-05-01")
  myc_add_episode(g, "Initech", time = "2026-05-01")
  myc_add_episode(g, "Acme Corp's contact is J. Rivera.", time = "2025-01-10")
  myc_add_episode(g, "Acme Corp's contact is L. Chen.", time = "2026-06-30")
  g
}

test_that("keyword search finds the fact and reports provenance", {
  g <- seeded()
  x <- myc_search(g, "paused study", hops = 0, top_k = 3)
  expect_s3_class(x, "myc_facts")
  expect_equal(x$fact[[1]], "Acme Corp paused the Brand Tracker study.")
  expect_equal(x$source[[1]], "standup")
  expect_true(all(diff(x$score) <= 0))
})

test_that("search sees facts written after the last search", {
  g <- seeded()
  myc_search(g, "paused")
  local_llm(list("Hooli" = contact("Hooli", "Gavin B.", "Hooli's zebra liaison is Gavin B.")), judge = \(n, a) list(same = FALSE))
  myc_add_episode(g, "Hooli")
  expect_match(myc_search(g, "zebra", top_k = 1)$fact, "zebra")
})

test_that("as_of hides superseded and future facts, and can show the past", {
  g <- seeded()
  now <- myc_search(g, "Acme contact", top_k = 20)$fact
  expect_false(any(grepl("Rivera", now)))
  then <- myc_search(g, "Acme contact", as_of = "2025-06-01", top_k = 20)$fact
  expect_true(any(grepl("Rivera", then)))
  expect_false(any(grepl("Chen|paused", then)))
  all <- myc_search(g, "Acme contact", top_k = 20, include_superseded = TRUE)
  expect_equal(all$status[grepl("Rivera", all$fact)], "superseded")
})

test_that("search works without embeddings and on an empty graph", {
  g <- seeded(store = quiet_duckdb(ragnar::ragnar_store_create(":memory:", embed = NULL)))
  expect_match(myc_search(g, "paused", hops = 0, top_k = 1)$fact, "paused")
  expect_equal(nrow(myc_search(local_graph(), "anything")), 0)
})

test_that("punctuation and quotes in a query are safe", {
  g <- seeded()
  expect_no_error(myc_search(g, "'; DROP TABLE myc_edges; --"))
  expect_gt(nrow(myc_edges(g)), 0)
  expect_error(myc_search(g, "  "), class = "mycelium_error_query")
})

test_that("reciprocal rank fusion rewards agreement between lists", {
  r <- rrf(list(c("a", "b"), c("b", "c"), character()))
  expect_equal(names(r)[[1]], "b")
  expect_setequal(names(r), c("a", "b", "c"))
})

test_that("context lines carry status and source and respect the budget", {
  g <- seeded()
  x <- myc_search(g, "Acme Corp study", top_k = 10)
  ctx <- myc_context(x)
  expect_match(ctx, "Acme Corp paused the Brand Tracker study. [current; agent; since 2026-11-20; source: standup]", fixed = TRUE)
  expect_lt(nchar(myc_context(x, max_tokens = 60)), 60 * 4 + 1)
  expect_match(myc_context(x[0, ]), "No matching facts")
})

test_that("neighbors respects hops and terminates on cycles", {
  g <- seeded()
  expect_false(any(grepl("Globex", myc_neighbors(g, "Acme Corp", hops = 1)$fact)))
  two <- myc_neighbors(g, "acme corp", hops = 2)
  expect_true(any(grepl("Globex", two$fact)))
  expect_false(any(grepl("Initech", two$fact)))
  expect_no_error(myc_neighbors(g, "Acme Corp", hops = 10))
})

test_that("unknown and ambiguous entities give useful errors", {
  g <- seeded()
  expect_error(myc_neighbors(g, "Nobody"), class = "mycelium_error_entity")
  local_llm(list("Atlas" = client_study("PAUSED", "Atlas", "Atlas", "Atlas paused Atlas.")), judge = \(n, a) list(same = FALSE))
  myc_add_episode(g, "Atlas")
  expect_error(myc_neighbors(g, "Atlas"), "Client.*Study", class = "mycelium_error_entity")
  id <- myc_entities(g, "Client")$entity_id[myc_entities(g, "Client")$name == "Atlas"]
  expect_equal(nrow(myc_neighbors(g, id)), 1)
})

test_that("history keeps everything in order", {
  g <- seeded()
  h <- myc_history(g, "Acme Corp")
  expect_true(any(grepl("Rivera", h$fact)) && any(grepl("Chen", h$fact)))
  expect_false(is.unsorted(h$valid_from))
})

test_that("ragnar chunks link back to facts", {
  store <- local_store()
  add_doc(store, "Acme commissioned the Tracker study for its brand team.", "a.md")
  g <- local_graph(store)
  local_llm(list("commissioned" = client_study("COMMISSIONED", "Acme", "Tracker", "Acme commissioned Tracker.")))
  myc_compile(g)
  chunks <- DBI::dbGetQuery(store@con, "SELECT * FROM chunks")
  expect_equal(myc_from_chunks(g, chunks)$fact, "Acme commissioned Tracker.")
  expect_equal(nrow(myc_from_chunks(g, chunks[0, ])), 0)
})

test_that("printing shows badges", {
  g <- seeded()
  expect_output(print(g), "Client")
  expect_output(print(myc_search(g, "paused", top_k = 1, hops = 0)), "agent")
})
