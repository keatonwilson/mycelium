one_graph <- function(one_per = "from", env = parent.frame()) {
  g <- quiet_duckdb(myc_graph(local_store(env = env), schema = one_schema(one_per)))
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

test_that("one_per can hold at both ends, and still rejects anything else", {
  expect_error(myc_relation("A", "B", one_per = c("to", "to")), class = "mycelium_error_schema")
  expect_error(myc_relation("A", "B", one_per = character()), class = "mycelium_error_schema")
  s <- one_schema(c("from", "to"))
  expect_equal(schema_from_json(schema_to_json(s))@relations$CONTACT@one_per, c("from", "to"))
  expect_match(schema_text(s), "one at a time for each Client, and for each Person")
})

test_that("at both ends, a person's new value closes their value elsewhere", {
  g <- one_graph(c("from", "to"))
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", NA, "2026-01-01", "Globex's contact is J. Rivera.", raw = contact("Globex", "J. Rivera", "Globex's contact is J. Rivera."))
  x <- facts(g)
  expect_equal(x$valid_to[x$fact == RIV], as_utc("2026-01-01"))
  expect_equal(x$status[x$fact != RIV], "current")
})

test_that("an ending announced for later stays open until the successor starts", {
  s <- one_schema()
  x <- parse_extraction(contact("Acme", "J. Rivera", RIV), s, "x", as_utc("2026-03-14"))$facts
  expect_true(is.na(x$valid_to))
  # A role already over still ends by the source date, whatever else the text names.
  raw <- contact("Acme", "J. Rivera", RIV, ended = TRUE)
  raw$Person <- list(list(name = "J. Rivera"), list(name = "L. Chen"))
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", "L. Chen", CHEN, valid_from = "2026-04-01")$CONTACT)
  x <- parse_extraction(raw, s, "x", as_utc("2026-03-14"))$facts
  expect_equal(x$valid_to[x$fact == RIV], as_utc("2026-03-14"))
  # Left open, the successor named in a later filing closes it on its own start date.
  g <- one_graph()
  put(g, "document", "J. Rivera", "2024-12-01", RIV)
  raw <- contact("Acme", "L. Chen", CHEN, valid_from = "2025-03-18")
  put(g, "document", NA, "2025-03-14", "x", raw = raw, text = "Chen starts as Acme's contact on 18 March.")
  expect_equal(facts(g)$valid_to[facts(g)$fact == RIV], as_utc("2025-03-18"))
  expect_equal(myc_relation("A", "B", one_per = c("to", "from"))@one_per, c("from", "to"))
})

test_that("an earlier value in the same episode is closed too", {
  g <- one_graph()
  raw <- contact("Acme", "J. Rivera", RIV, valid_from = "2025-01-01")
  raw$Person <- list(list(name = "J. Rivera"), list(name = "L. Chen"))
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", "L. Chen", CHEN, valid_from = "2026-01-01")$CONTACT)
  put(g, "document", NA, "2026-02-01", "x", raw = raw, text = "Acme: Rivera, then Chen.")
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

test_that("a month or year stands for its first day, so an old sheet doesn't replace newer values", {
  s <- one_schema()
  for (d in c("2026-01", "2026")) {
    x <- parse_extraction(contact("Acme", "J. Rivera", RIV, valid_from = d), s, "x", as_utc("2026-09-15"))$facts
    expect_equal(x$valid_from, as_utc("2026-01-01"))
  }
  # A September document repeats January's contact: older news, so Chen stays current.
  g <- one_graph()
  put(g, "document", "L. Chen", "2026-03-01", CHEN)
  put(g, "document", "J. Rivera", "2026-09-15", RIV, valid_from = "2026-01")
  x <- facts(g)
  expect_equal(x$status[x$fact == CHEN], "current")
  expect_equal(x$valid_to[x$fact == RIV], as_utc("2026-03-01"))
})

test_that("names are matched to the text loosely, but a different name doesn't match", {
  text <- "Castellan Foods commissioned the Castellan Foods Brand Tracker. Harbor & Pine renewed."
  expect_true(name_in_text("Castellan Foods Brand Tracker", text))
  expect_true(name_in_text("Harbor & Pine Inc.", text))
  expect_true(name_in_text("J. Castellan", text))
  expect_false(name_in_text("Castellan Foods Ad Effectiveness Study", text))
})

test_that("a fact naming an entity its text doesn't mention can't end another fact", {
  g <- one_graph()
  put(g, "document", "J. Rivera", "2024-12-01", RIV)
  # The model wrote Acme where the text is about Initech.
  put(g, "document", NA, "2025-03-14", "x", raw = contact("Acme", "L. Chen", CHEN), text = "Initech's contact is now Chen.")
  x <- facts(g)
  expect_true(is.na(x$valid_to[x$fact == RIV]))
  expect_equal(x$status[x$fact == CHEN], "contested")
})

test_that("the type's own word isn't required", {
  expect_true(name_in_text("Red remote", "Red Project Manager: just battery", type = "Remote"))
  text <- "Castellan Foods commissioned the Castellan Foods Brand Tracker. Harbor & Pine renewed."
  expect_false(name_in_text("Castellan Foods Ad Effectiveness Study", text, type = "Study"))
})

test_that("the value end of a one_per relation needs one word", {
  s <- myc_schema(
    entities = list(Remote = ellmer::type_object(name = ellmer::type_string()),
      PowerSource = ellmer::type_object(name = ellmer::type_string())),
    relations = list(POWERED_BY = myc_relation("Remote", "PowerSource", one_per = "from")))
  g <- quiet_duckdb(myc_graph(local_store(), schema = s))
  withr::defer(myc_close(g))
  power <- function(source, fact, evidence) list(Remote = list(list(name = "Red remote")),
    PowerSource = list(list(name = source)),
    POWERED_BY = list(list(from = "Red remote", to = source, fact = fact, evidence = evidence)))
  kinetic <- "The Red remote will use a kinetic battery."
  put(g, "document", NA, "2026-01-19", kinetic, raw = power("kinetic battery", kinetic, kinetic))
  said <- "Red Project Manager: Do we have kinetic as well? No. Okay, just battery."
  regular <- "The Red remote will use a regular battery."
  put(g, "document", NA, "2026-01-26", regular, raw = power("regular battery", regular, "Okay, just battery."), text = said)
  x <- myc_edges(g, NULL)
  expect_equal(x$valid_to[x$fact == kinetic], as_utc("2026-01-26"))
  expect_equal(x$status[x$fact == regular], "current")
})
