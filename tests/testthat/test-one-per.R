# Relations that hold one value at a time, such as a company's CEO.
one_schema <- function() {
  myc_schema(
    entities = list(Client = ellmer::type_object(name = ellmer::type_string()),
      Person = ellmer::type_object(name = ellmer::type_string())),
    relations = list(CONTACT = myc_relation("Client", "Person", "The client's account contact", one_per = "from"))
  )
}
one_graph <- function(env = parent.frame()) {
  g <- quiet_duckdb(myc_graph(local_store(env = env), schema = one_schema()))
  withr::defer(myc_close(g), envir = env)
  g
}

test_that("one_per is validated and round-trips, and leaves other schemas' hashes alone", {
  expect_error(myc_relation("A", "B", one_per = "both"), class = "mycelium_error_schema")
  s <- one_schema()
  expect_equal(schema_from_json(schema_to_json(s))@relations$CONTACT@one_per, "from")
  expect_no_match(schema_to_json(test_schema()), "one_per")
  expect_match(schema_text(s), "one at a time for each Client")
})

test_that("a new value closes the old one even when the model sees no conflict", {
  g <- one_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2026-01-01", CHEN)
  x <- facts(g)
  expect_equal(x$valid_to[x$fact == RIV], as_utc("2026-01-01"))
  expect_equal(x$status[x$fact == CHEN], "current")
})

test_that("the trust rule still holds", {
  g <- one_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "agent", "L. Chen", "2026-01-01", CHEN)
  x <- facts(g)
  expect_true(is.na(x$valid_to[x$fact == RIV]))
  expect_true("proposal" %in% queue_reasons(g))
})

test_that("restating the same pair in other words is one fact", {
  g <- one_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "J. Rivera", "2025-02-01", "J. Rivera handles the Acme account.")
  expect_equal(nrow(facts(g)), 1)
  expect_equal(facts(g)$support, 2)
})

test_that("two values starting the same day are both contested", {
  g <- one_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2025-01-01", CHEN)
  expect_setequal(facts(g)$status, "contested")
})

test_that("an earlier value in the same episode is closed too", {
  g <- one_graph()
  raw <- contact("Acme", "J. Rivera", RIV, valid_from = "2025-01-01")
  raw$Person <- list(list(name = "J. Rivera"), list(name = "L. Chen"))
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", "L. Chen", CHEN, valid_from = "2026-01-01")$CONTACT)
  put(g, "document", NA, "2026-02-01", "x", raw = raw, text = "Rivera, then Chen.")
  expect_equal(facts(g)$valid_to[facts(g)$fact == RIV], as_utc("2026-01-01"))
})

test_that("an old value that already ended isn't touched", {
  g <- one_graph()
  put(g, "document", "J. Rivera", "2024-01-01", RIV, valid_to = "2024-06-01")
  put(g, "document", "L. Chen", "2026-01-01", CHEN)
  expect_equal(facts(g)$valid_to[facts(g)$fact == RIV], as_utc("2024-06-01"))
  expect_false("proposal" %in% queue_reasons(g))
})

test_that("a fact the text marks as past ends by the source's date", {
  s <- test_schema()
  raw <- client_study("PAUSED", "Acme", "Tracker", "Acme paused Tracker.", ended = TRUE, valid_from = "2018-01-01")
  x <- parse_extraction(raw, s, "Acme paused Tracker.", as_utc("2026-02-01"))$facts
  expect_equal(x$valid_from, as_utc("2018-01-01"))
  expect_equal(x$valid_to, as_utc("2026-02-01"))
  raw <- client_study("PAUSED", "Acme", "Tracker", "Acme paused Tracker.", ended = TRUE)
  x <- parse_extraction(raw, s, "Acme paused Tracker.", as_utc("2026-02-01"))$facts
  expect_equal(x$valid_to, x$valid_from)
  expect_true("ended" %in% names(extraction_type(s)@properties$PAUSED@items@properties))
})

test_that("the extraction prompt asks for full names and the right organization", {
  g <- local_graph()
  ep <- new_episode(g, "text", "x", "s", "user", "human:a", now_utc(), "supplied")
  p <- extraction_prompt(g, ep)
  expect_match(p, "full name")
  expect_match(p, "business unit")
})
