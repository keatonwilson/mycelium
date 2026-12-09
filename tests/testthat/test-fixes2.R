# Regressions found by the second review.

test_that("a fact resolved to a trusted fact earlier in the episode keeps its trust", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  raw <- contact("Acme", "J. Rivera", RIV)
  raw$Person <- list(list(name = "J. Rivera"), list(name = "L. Chen"))
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", "L. Chen", CHEN, valid_from = "2026-01-01")$CONTACT)
  put(g, "agent", NA, "2026-02-01", "x", contradicting("Rivera"), raw = raw, text = "Bot: Rivera, then Chen.")
  x <- facts(g)
  expect_true(is.na(x$valid_to[x$fact == RIV]))
  expect_equal(x$source_tier[x$fact == RIV], "document")
  expect_equal(x$status[x$fact == CHEN], "contested")
})

test_that("a second wording of a retracted fact in one episode doesn't touch it", {
  g <- local_graph()
  put(g, "user", "J. Rivera", "2025-01-01", RIV)
  myc_retract(g, fact_id(g, RIV), "never", actor = H)
  raw <- contact("Acme", "J. Rivera", RIV)
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", "J. Rivera", "J. Rivera is Acme's contact.", valid_to = "2025-06-01")$CONTACT)
  dup <- function(n, a) if (n == "resolve-entity") list(same = FALSE) else list(duplicates = list(1), contradicts = list())
  put(g, "document", NA, "2025-02-01", "x", dup, raw = raw, text = "Rivera twice.")
  x <- facts(g)
  expect_equal(nrow(x), 1)
  expect_equal(x$status, "retracted")
  expect_equal(x$source_tier, "user")
  expect_true(is.na(x$valid_to))
})

test_that("reopening restores a fact's own end date", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV, valid_to = "2025-12-01")
  put(g, "document", "L. Chen", "2025-06-01", CHEN, contradicting("Rivera"))
  expect_equal(facts(g)$valid_to[facts(g)$fact == RIV], as_utc("2025-06-01"))
  myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  expect_equal(facts(g)$valid_to[facts(g)$fact == RIV], as_utc("2025-12-01"))
})

test_that("deciding and undoing a retraction's proposal doesn't block undoing the retraction", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2026-01-01", CHEN, contradicting("Rivera"))
  put(g, "document", "P. Park", "2026-06-01", PARK, contradicting("Chen"))
  before <- facts(g)
  act <- myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  p <- myc_log(g)
  p <- p$action_id[p$state == "proposed"]
  myc_decide(g, p, TRUE, actor = H)
  myc_undo(g, p, actor = H)
  expect_no_error(myc_undo(g, act, actor = H))
  expect_equal(facts(g)[c("fact", "status", "valid_to")], before[c("fact", "status", "valid_to")])
})

test_that("a restated attribute value can be dismissed, and undoing the retraction restores it", {
  g <- local_graph()
  raw <- function() { x <- client_study("COMMISSIONED", "Acme", "Tracker", "Acme commissioned Tracker."); x$Client[[1]]$industry <- "Gambling"; x }
  put(g, "document", NA, "2025-01-01", "x", raw = raw(), text = "Acme gambling one")
  act <- myc_retract(g, myc_attributes(g)$attribute_id, "never true", actor = H)
  put(g, "document", NA, "2025-02-01", "x", raw = raw(), text = "Acme gambling two")
  q <- myc_review_queue(g)
  id <- q$id[q$reason == "retracted_restated"]
  myc_annotate(g, id, "checked", actor = H)
  expect_false("retracted_restated" %in% queue_reasons(g))
  myc_undo(g, act, actor = H)
  x <- myc_attributes(g)
  expect_setequal(x$status, c("current", "superseded"))
  expect_equal(from_json(myc_entities(g, "Client")$attributes)$industry, "Gambling")
})

test_that("an ended fact with an unknown start is the same fact when stated again", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV, valid_to = "2023-03-01")
  put(g, "document", "J. Rivera", "2026-02-01", RIV, valid_to = "2023-03-01", text = paste(RIV, "Again."))
  expect_equal(nrow(facts(g)), 1)
  expect_equal(facts(g)$support, 2)
})

test_that("a trusted source can't settle a challenge into an impossible interval", {
  g <- local_graph()
  put(g, "user", "J. Rivera", "2025-03-01", RIV)
  put(g, "agent", "L. Chen", "2025-05-01", CHEN, contradicting("Rivera"))
  put(g, "document", "L. Chen", "2025-01-01", CHEN)
  x <- facts(g)
  expect_true(all(is.na(x$valid_to) | x$valid_to >= x$valid_from))
  expect_true("proposal" %in% queue_reasons(g))
})

test_that("a restatement's end date before the fact's start is ignored", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-03-01", RIV)
  put(g, "document", "J. Rivera", "2025-04-01", RIV, valid_from = "2025-01-01", valid_to = "2025-02-01", text = paste(RIV, "Early."))
  expect_true(is.na(facts(g)$valid_to[[1]]))
})

test_that("reopening only queues the first later fact within the reopened fact's own time", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2024-01-01", RIV, valid_to = "2026-01-01")
  put(g, "document", "L. Chen", "2025-01-01", CHEN, contradicting("Rivera"))
  put(g, "document", "P. Park", "2026-06-01", PARK)
  myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  expect_equal(facts(g)$valid_to[facts(g)$fact == RIV], as_utc("2026-01-01"))
  expect_false("proposal" %in% queue_reasons(g))

  g <- local_graph()
  put(g, "document", "J. Rivera", "2024-01-01", RIV)
  put(g, "document", "L. Chen", "2025-01-01", CHEN, contradicting("Rivera"))
  put(g, "document", "P. Park", "2025-03-01", PARK)
  put(g, "document", "Q. Quinn", "2025-06-01", "Acme's contact is Q. Quinn.")
  myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  expect_equal(sum(queue_reasons(g) == "proposal"), 1)
})

test_that("a restated retracted value doesn't hide the value in use", {
  g <- local_graph()
  raw <- function(v) { x <- client_study("COMMISSIONED", "Acme", "Tracker", "Acme commissioned Tracker."); x$Client[[1]]$industry <- v; x }
  put(g, "user", NA, "2025-01-01", "x", raw = raw("Pharma"), text = "Acme pharma")
  put(g, "document", NA, "2025-02-01", "x", raw = raw("Gambling"), text = "Acme gambling one")
  myc_retract(g, myc_attributes(g)$attribute_id[myc_attributes(g)$value == "Gambling"], "never", actor = H)
  put(g, "document", NA, "2025-03-01", "x", raw = raw("Gambling"), text = "Acme gambling two")
  expect_equal(from_json(myc_entities(g, "Client")$attributes)$industry, "Pharma")
})

test_that("print methods are found by base print", {
  g <- local_graph()
  expect_output(print(g), "^<myc_graph>")
  expect_output(print(structure(list(episodes = 1L), class = "myc_summary")), "^<mycelium> 1 episodes")
  facts <- new_facts(edge_rows(g, as_of = NULL))
  expect_output(print(facts), "^# 0 facts")
  expect_false(exists("print", asNamespace("mycelium"), inherits = FALSE))
})

test_that("a facts table with some columns removed prints as a plain tibble", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  x <- myc_history(g, "Acme")[c("fact", "status")]
  expect_no_warning(out <- capture.output(print(x)))
  expect_true(any(grepl("A tibble", out)))
})

test_that("by default a model confirms every embedding match", {
  g <- local_graph()
  # These two score 0.94 with the test embedding, above the old automatic threshold.
  calls <- local_llm(list(one = client_study("PAUSED", "Harbor and Pine Incorporated", "Tracker", "one"),
    two = client_study("PAUSED", "Harbor and Pine Incorporate", "Tracker", "two")),
    judge = \(n, a) if (n == "resolve-entity") list(same = TRUE) else list(duplicates = list(), contradicts = list()))
  myc_add_episode(g, "one")
  myc_add_episode(g, "two")
  expect_true("resolve-entity" %in% calls$judge)
  expect_equal(nrow(myc_entities(g, "Client")), 1)
})
