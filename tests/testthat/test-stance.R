# Proposals: recorded, never closing or contesting a fact, settled by a later decision.
stance_graph <- function(env = parent.frame()) {
  g <- quiet_duckdb(myc_graph(local_store(env = env), schema = one_schema("from")))
  withr::defer(myc_close(g), envir = env)
  g
}
row_of <- function(g, fact) {
  x <- myc_edges(g, NULL)
  x[x$fact == fact, ]
}
# Two facts in one chunk, in the order given.
two <- function(a, b) {
  raw <- contact("Acme", a$who, a$fact, stance = a$stance)
  raw$Person <- list(list(name = a$who), list(name = b$who))
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", b$who, b$fact, stance = b$stance)$CONTACT)
  raw
}

test_that("a proposal closes nothing", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV)
  put(g, "document", "L. Chen", "2026-02-01", CHEN, stance = "proposed")
  expect_true(is.na(row_of(g, RIV)$valid_to))
  expect_equal(row_of(g, RIV)$status, "current")
  expect_equal(row_of(g, CHEN)$status, "proposed")
  expect_false("contested" %in% myc_edges(g, NULL)$status)
})

test_that("a decision adopts its proposal", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2025-12-01", RIV)
  put(g, "document", "L. Chen", "2026-01-01", CHEN, stance = "proposed")
  put(g, "document", "L. Chen", "2026-02-01", "Acme decided its contact is L. Chen.", stance = "decided")
  x <- myc_edges(g, NULL)
  prop <- x[x$fact == CHEN, ]
  dec <- x[x$fact == "Acme decided its contact is L. Chen.", ]
  expect_equal(nrow(x[x$to == "L. Chen", ]), 2)
  expect_equal(prop$valid_to, as_utc("2026-02-01"))
  expect_equal(prop$invalidated_by, dec$edge_id)
  expect_equal(dec$status, "current")
  expect_equal(row_of(g, RIV)$valid_to, as_utc("2026-02-01"))
})

test_that("same-episode adoption", {
  g <- stance_graph()
  dec <- "Acme agreed its contact is L. Chen."
  raw <- two(list(who = "L. Chen", fact = CHEN, stance = "proposed"), list(who = "L. Chen", fact = dec, stance = "decided"))
  put(g, "document", NA, "2026-02-01", "x", raw = raw, text = paste(CHEN, dec))
  x <- myc_edges(g, NULL)
  expect_equal(nrow(x), 2)
  expect_equal(x$invalidated_by[x$fact == CHEN], x$edge_id[x$fact == dec])
  expect_equal(x$status[x$fact == dec], "current")
})

test_that("a one_per decision rejects other proposals without a model call", {
  g <- stance_graph()
  put(g, "document", "L. Chen", "2026-01-01", CHEN, stance = "proposed")
  put(g, "document", "P. Park", "2026-01-02", PARK, stance = "proposed")
  calls <- local_llm(list("Acme decided" = contact("Acme", "L. Chen", "Acme decided its contact is L. Chen.", stance = "decided")))
  ep <- new_episode(g, "chunk", "Acme decided its contact is L. Chen.", "d.md", "document", "compile", as_utc("2026-02-01"), "document")
  expect_null(ingest_episode(g, ep, contact("Acme", "L. Chen", "Acme decided its contact is L. Chen.", stance = "decided"))$error)
  expect_false("resolve-edge" %in% calls$judge)
  expect_equal(row_of(g, PARK)$valid_to, as_utc("2026-02-01"))
  expect_equal(row_of(g, PARK)$status, "superseded")
})

test_that("a restatement rejects one_per proposals", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV)
  put(g, "document", "L. Chen", "2026-01-15", CHEN, stance = "proposed")
  put(g, "document", "J. Rivera", "2026-02-01", RIV)
  expect_equal(row_of(g, CHEN)$valid_to, as_utc("2026-02-01"))
  expect_equal(row_of(g, RIV)$status, "current")
})

test_that("repeated proposal", {
  g <- stance_graph()
  put(g, "document", "L. Chen", "2026-01-01", CHEN, stance = "proposed", said_by = "Ana")
  put(g, "document", "L. Chen", "2026-01-08", CHEN, stance = "proposed", said_by = "Bo")
  x <- myc_edges(g, NULL)
  expect_equal(nrow(x), 1)
  expect_equal(x$status, "proposed")
  s <- DBI::dbGetQuery(g@con, "SELECT said_by FROM myc_edge_support ORDER BY said_by")$said_by
  expect_equal(s, c("Ana", "Bo"))
})

test_that("an agent can't settle a document's proposal", {
  g <- stance_graph()
  put(g, "document", "L. Chen", "2026-01-01", CHEN, stance = "proposed")
  put(g, "agent", "P. Park", "2026-02-01", PARK, stance = "decided")
  expect_true(is.na(row_of(g, CHEN)$valid_to))
  expect_equal(row_of(g, CHEN)$status, "proposed")
})

test_that("a restated fact with an end date closes it by authority", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV)
  put(g, "user", "J. Rivera", "2026-02-01", RIV, valid_to = "2026-03-01")
  expect_equal(row_of(g, RIV)$valid_to, as_utc("2026-03-01"))
})

test_that("later in the same chunk wins", {
  g <- stance_graph()
  raw <- two(list(who = "J. Rivera", fact = RIV, stance = "decided"), list(who = "L. Chen", fact = CHEN, stance = "decided"))
  put(g, "document", NA, "2026-02-01", "x", raw = raw, text = paste(RIV, "Later:", CHEN))
  expect_equal(row_of(g, RIV)$valid_to, as_utc("2026-02-01"))
  expect_equal(row_of(g, CHEN)$status, "current")
  expect_false(RIV %in% myc_edges(g, as_of = "2026-02-01")$fact)
  expect_false("contested" %in% myc_edges(g, NULL)$status)
})

test_that("ambiguous position", {
  g <- stance_graph()
  raw <- two(list(who = "J. Rivera", fact = RIV, stance = "decided"), list(who = "L. Chen", fact = CHEN, stance = "decided"))
  raw$CONTACT[[1]]$evidence <- "words that are not in the text at all"
  put(g, "document", NA, "2026-02-01", "x", raw = raw, text = paste("Acme: J. Rivera.", CHEN))
  expect_equal(sort(myc_edges(g, NULL)$status), c("contested", "contested"))
})

test_that("different chunks, same date", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-02-01", RIV)
  put(g, "document", "L. Chen", "2026-02-01", CHEN)
  expect_equal(sort(myc_edges(g, NULL)$status), c("contested", "contested"))
})

test_that("context shows a proposal and who raised it", {
  g <- stance_graph()
  put(g, "document", "L. Chen", "2026-03-16", CHEN, stance = "proposed", said_by = "Ana")
  expect_match(myc_context(myc_edges(g, NULL)), "[proposed by Ana, 2026-03-16]", fixed = TRUE)
})

test_that("a decision shows who decided and who raised it", {
  g <- stance_graph()
  dec <- "Acme decided its contact is L. Chen."
  put(g, "document", "L. Chen", "2026-01-01", CHEN, stance = "proposed", said_by = "Bo")
  put(g, "document", "L. Chen", "2026-02-01", dec, stance = "decided", said_by = "Cy")
  line <- myc_context(myc_edges(g, NULL)[myc_edges(g, NULL)$fact == dec, ])
  expect_match(line, "decided by Cy", fixed = TRUE)
  expect_match(line, "raised by Bo", fixed = TRUE)
})

test_that("search returns open proposals", {
  g <- stance_graph()
  put(g, "document", "L. Chen", "2026-01-01", CHEN, stance = "proposed")
  expect_equal(myc_search(g, "Chen")$status, "proposed")
})

test_that("a proposal joining a contested fact doesn't raise its tier and close others", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV)
  put(g, "agent", "L. Chen", "2026-02-01", CHEN)
  put(g, "user", "L. Chen", "2026-02-05", CHEN, stance = "proposed")
  expect_true(is.na(row_of(g, RIV)$valid_to))
  expect_equal(row_of(g, CHEN)$source_tier, "agent")
})

test_that("a proposal with an end date doesn't close the fact it joins", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV)
  put(g, "document", "J. Rivera", "2026-02-01", RIV, stance = "proposed", valid_to = "2026-03-01")
  expect_true(is.na(row_of(g, RIV)$valid_to))
  expect_equal(row_of(g, RIV)$status, "current")
})

test_that("a same-day restatement rejects one_per proposals only if it's a decision", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV)
  put(g, "document", "L. Chen", "2026-02-01", CHEN, stance = "proposed")
  put(g, "document", "J. Rivera", "2026-02-01", RIV)
  expect_equal(row_of(g, CHEN)$status, "proposed")
  put(g, "document", "J. Rivera", "2026-02-01", RIV, stance = "decided")
  expect_equal(row_of(g, CHEN)$valid_to, as_utc("2026-02-01"))
})

test_that("a same-day statement of another value leaves a proposal open", {
  g <- stance_graph()
  put(g, "document", "L. Chen", "2026-02-01", CHEN, stance = "proposed")
  put(g, "document", "P. Park", "2026-02-01", PARK)
  expect_equal(row_of(g, CHEN)$status, "proposed")
})

test_that("an unknown entity name suggests names that share a word", {
  g <- stance_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV)
  expect_error(myc_history(g, "Team Acme"), "Did you mean.*Acme")
  expect_error(myc_history(g, "Zorp"), "No entity called")
})
