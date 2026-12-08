# Regressions found by the independent review of the first branch.

test_that("a fact that already ended is stored as ended, not current", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV, valid_to = "2024-06-30")
  x <- facts(g)
  expect_equal(x$valid_to, as_utc("2024-06-30"))
  expect_equal(nrow(myc_edges(g)), 0)
  expect_equal(nrow(myc_edges(g, as_of = as.Date("2024-06-01"))), 0) # start unknown
})

test_that("an end date on its start day lasts that day", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2026-01-01", RIV, valid_from = "2025-03-01", valid_to = "2025-03-01")
  expect_equal(nrow(myc_edges(g, as_of = as.Date("2025-03-01"))), 1)
  expect_equal(nrow(myc_edges(g, as_of = as.Date("2025-03-02"))), 0)
})

test_that("retracting a fact reopens what it closed", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2026-01-01", CHEN, contradicting("Rivera"))
  expect_equal(status_of(g, RIV), "superseded")
  act <- myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  expect_equal(status_of(g, RIV), "current")
  expect_true(is.na(facts(g)$valid_to[facts(g)$fact == RIV]))
  myc_undo(g, act, actor = H)
  expect_equal(status_of(g, RIV), "superseded")
})

test_that("a reopened fact that something else contradicts goes to review instead", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2026-01-01", CHEN, contradicting("Rivera"))
  put(g, "document", "P. Park", "2026-06-01", PARK, contradicting("Chen"))
  myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  expect_equal(status_of(g, RIV), "contested")
  p <- myc_log(g)
  p <- p[p$state == "proposed" & p$action == "supersede", ]
  expect_equal(nrow(p), 1)
  myc_decide(g, p$action_id, TRUE, actor = H)
  x <- facts(g)
  expect_equal(x$valid_to[x$fact == RIV], as_utc("2026-06-01"))
})

test_that("retracting retires the proposals it caused and clears their flags", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2025-01-01", CHEN, contradicting("Rivera"))
  expect_equal(status_of(g, RIV), "contested")
  myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  expect_equal(status_of(g, RIV), "current")
  expect_false("proposal" %in% queue_reasons(g))
  expect_equal(myc_log(g)$state[myc_log(g)$action == "supersede"], "rejected")
})

test_that("a correction keeps closed what the original closed", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2026-01-01", CHEN, contradicting("Rivera"))
  myc_correct(g, fact_id(g, CHEN), "Acme's contact is Lee Chen.", actor = H)
  x <- facts(g)
  expect_equal(x$status[x$fact == RIV], "superseded")
  expect_equal(x$invalidated_by[x$fact == RIV], x$edge_id[x$fact == "Acme's contact is Lee Chen."])
})

test_that("a trusted source agreeing with a contested agent claim settles it as if it came first", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "agent", "L. Chen", "2025-06-01", CHEN, contradicting("Rivera"))
  put(g, "document", "L. Chen", "2026-01-01", CHEN, contradicting("Rivera"))
  x <- facts(g)
  expect_equal(x$status[x$fact == RIV], "superseded")
  expect_equal(x$valid_to[x$fact == RIV], as_utc("2026-01-01"))
  expect_equal(x$status[x$fact == CHEN], "current")
  expect_false("proposal" %in% queue_reasons(g))
})

test_that("a retracted fact stays retracted when stated again, by anyone", {
  for (tier in c("document", "user", "agent")) {
    g <- local_graph()
    put(g, "document", "J. Rivera", "2025-01-01", RIV)
    myc_retract(g, fact_id(g, RIV), "never true", actor = H)
    put(g, tier, "J. Rivera", "2025-02-01", RIV, text = paste(RIV, "Again."))
    put(g, tier, "J. Rivera", "2025-03-01", RIV, text = paste(RIV, "Once more."))
    expect_equal(status_of(g, RIV), "retracted", info = tier)
    expect_equal(sum(queue_reasons(g) == "retracted_restated"), 1, info = tier)
  }
})

test_that("a person's note dismisses a restated retraction", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  id <- fact_id(g, RIV)
  myc_retract(g, id, "never true", actor = H)
  put(g, "document", "J. Rivera", "2025-02-01", RIV, text = paste(RIV, "Again."))
  myc_annotate(g, id, "still wrong", actor = B)
  expect_true("retracted_restated" %in% queue_reasons(g))
  myc_annotate(g, id, "still wrong", actor = H)
  expect_false("retracted_restated" %in% queue_reasons(g))
  put(g, "document", "J. Rivera", "2025-03-01", RIV, text = paste(RIV, "Yet again."))
  expect_true("retracted_restated" %in% queue_reasons(g))
})

test_that("a retracted attribute value stays retracted when stated again", {
  g <- local_graph()
  raw <- function(text) { x <- client_study("COMMISSIONED", "Acme", "Tracker", "Acme commissioned Tracker."); x$Client[[1]]$industry <- "Gambling"; x }
  put(g, "document", NA, "2025-01-01", "x", raw = raw(), text = "Acme gambling one")
  id <- myc_attributes(g)$attribute_id
  myc_retract(g, id, "never true", actor = H)
  put(g, "document", NA, "2025-02-01", "x", raw = raw(), text = "Acme gambling two")
  expect_true(is.na(myc_entities(g, "Client")$attributes))
  expect_true("retracted_restated" %in% queue_reasons(g))
})

test_that("undo refuses to delete an entity that a later change uses", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2025-01-01", CHEN)
  first <- myc_correct(g, fact_id(g, RIV), "Acme's contact is N. New.", to = "N. New", actor = H)
  myc_correct(g, fact_id(g, CHEN), "N. New is also a contact.", to = "N. New", actor = H)
  expect_error(myc_undo(g, first, actor = H), class = "mycelium_error_undo")
  expect_equal(DBI::dbGetQuery(g@con, "SELECT count(*) AS n FROM myc_edges WHERE to_id NOT IN (SELECT entity_id FROM myc_entities)")$n, 0)
  expect_equal(myc_log(g)$state[myc_log(g)$action_id == first], "applied")
})

test_that("approving an old proposal never extends a fact that already ended", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "agent", "L. Chen", "2025-06-01", CHEN, contradicting("Rivera"))
  put(g, "document", "P. Park", "2025-03-01", PARK, contradicting("Rivera"))
  before <- facts(g)[facts(g)$fact == RIV, c("valid_to", "invalidated_by")]
  p <- myc_log(g)
  myc_decide(g, p$action_id[p$state == "proposed"], TRUE, actor = H)
  expect_equal(facts(g)[facts(g)$fact == RIV, c("valid_to", "invalidated_by")], before)
})

test_that("two facts closing the same one keep the earliest end", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "P. Park", "2025-03-01", PARK, contradicting("Rivera"))
  put(g, "document", "L. Chen", "2025-06-01", CHEN, contradicting("Rivera"))
  expect_equal(facts(g)$valid_to[facts(g)$fact == RIV], as_utc("2025-03-01"))
})

test_that("a person confirming a contested fact settles its flag", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2025-01-01", CHEN, contradicting("Rivera"))
  act <- myc_confirm(g, fact_id(g, RIV), actor = H)
  expect_equal(status_of(g, RIV), "current")
  expect_length(myc_commons_context(g, withr::local_tempdir()), 1)
  myc_undo(g, act, actor = H)
  expect_equal(status_of(g, RIV), "contested")
})

test_that("human-verified facts are never 'source removed' and count as grounded", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  myc_correct(g, fact_id(g, RIV), "Acme's contact is Jo Rivera.", actor = H)
  put(g, "user", "Jo Rivera", "2025-01-01", "Jo Rivera.", raw = contact("Acme", "J. Rivera", "Acme's contact is Jo Rivera."), text = "Ana said Jo Rivera.")
  myc_confirm(g, fact_id(g, "Acme's contact is Jo Rivera."), actor = H)
  expect_false("source_removed" %in% queue_reasons(g))
  expect_true(all(myc_edges(g)$grounded))
})

test_that("facts in one chunk are compared with each other", {
  g <- local_graph()
  raw <- contact("Acme", "J. Rivera", RIV, valid_from = "2025-01-01")
  raw$Person <- list(list(name = "J. Rivera"), list(name = "L. Chen"))
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", "L. Chen", CHEN, valid_from = "2026-06-01")$CONTACT)
  put(g, "document", NA, "2026-07-01", "x", contradicting("Rivera"), raw = raw, text = "Acme: Rivera, then Chen.")
  x <- facts(g)
  expect_equal(x$valid_to[x$fact == RIV], as_utc("2026-06-01"))
  expect_equal(x$status[x$fact == CHEN], "current")
})

test_that("two wordings of one fact in a chunk become one fact", {
  g <- local_graph()
  raw <- contact("Acme", "J. Rivera", RIV)
  raw$CONTACT <- c(raw$CONTACT, contact("Acme", "J. Rivera", "J. Rivera is the contact at Acme.")$CONTACT)
  dup <- function(n, a) if (n == "resolve-entity") list(same = FALSE) else list(duplicates = list(1), contradicts = list())
  put(g, "document", NA, "2025-01-01", "x", dup, raw = raw, text = "Rivera twice.")
  expect_equal(nrow(facts(g)), 1)
})

test_that("history keeps the newest facts and says what it left out", {
  g <- local_graph()
  for (i in 1:5) put(g, "user", paste0("P", i), paste0("202", i, "-01-01"), paste0("Acme's contact number ", i, " is here."))
  out <- myc_context(myc_history(g, "Acme"), max_tokens = 50, keep = "last")
  expect_match(out, "number 5")
  expect_no_match(out, "number 1 ")
  expect_match(out, "older facts not shown")
  expect_match(myc_context(myc_history(g, "Acme"), max_tokens = 50), "more facts not shown")
  tool <- purrr::detect(myc_tools(g, max_tokens = 50), \(t) t@name == "myc_history")
  expect_match(tool(entity = "Acme"), "number 5")
})

test_that("attributes whose document was removed are queued", {
  g <- local_graph()
  raw <- client_study("COMMISSIONED", "Acme", "Tracker", "Acme commissioned Tracker.")
  raw$Client[[1]]$industry <- "Pharma"
  put(g, "document", NA, "2025-01-01", "x", raw = raw, text = "Acme pharma")
  sync_orphans(g, character())
  q <- myc_review_queue(g)
  expect_true(myc_attributes(g)$attribute_id %in% q$id[q$reason == "source_removed"])
})

test_that("an exact repeat is found however busy the entity is", {
  g <- local_graph()
  for (i in 1:35) put(g, "document", sprintf("P%02d", i), "2025-01-01", sprintf("Acme's contact is P%02d.", i))
  put(g, "document", "P01", "2025-02-01", "Acme's contact is P01.", text = "Acme's contact is P01. Again.")
  expect_equal(sum(facts(g)$fact == "Acme's contact is P01."), 1)
})

test_that("an agent actor can't add user-tier memory", {
  g <- local_graph()
  local_llm(list(x = contact("Acme", "J. Rivera", RIV)), judge = no_conflict)
  myc_add_episode(g, "x", actor = B)
  expect_equal(facts(g)$source_tier, "agent")
  expect_error(myc_add_episode(g, "x", source_type = "user", actor = B), class = "mycelium_error_episode")
})

test_that("myc_entities(as_of = NULL) works", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  expect_equal(nrow(myc_entities(g, as_of = NULL)), 2)
})

test_that("a trusted restatement can add the end date", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "agent", "J. Rivera", "2025-02-01", RIV, valid_to = "2025-05-01", text = paste(RIV, "Agent."))
  expect_true(is.na(facts(g)$valid_to))
  put(g, "document", "J. Rivera", "2025-02-01", RIV, valid_to = "2025-06-30", text = paste(RIV, "Ends."))
  expect_equal(facts(g)$valid_to, as_utc("2025-06-30"))
})

test_that("a person's note dismisses a weak merge", {
  g <- local_graph()
  withr::local_options(mycelium.resolve_low = 0.1, mycelium.resolve_high = 1.1)
  same <- function(n, a) if (n == "resolve-entity") list(same = TRUE) else list(duplicates = list(), contradicts = list())
  put(g, "user", "J. Rivera", "2025-01-01", RIV)
  put(g, "user", "J. Rivera", "2025-02-01", "Acme Holdings' contact is J. Rivera.", same, raw = contact("Acme Holdings", "J. Rivera", "Acme Holdings' contact is J. Rivera."))
  q <- myc_review_queue(g)
  id <- q$id[q$reason == "weak_merge"]
  expect_length(id, 1)
  myc_annotate(g, id, "checked", actor = H)
  expect_false("weak_merge" %in% queue_reasons(g))
})

test_that("a compile wave embeds its chunks in one call", {
  store <- local_store()
  n <- 0
  add_doc(store, "Acme's contact is J. Rivera. The study is paused.\n\nAnother paragraph about Beta and Gamma here.", "a.md", target_size = 40)
  g <- local_graph(store)
  local_mocked_bindings(embed_text = function(g, x) { if (length(x) > 1 || grepl("paragraph|contact", x)) n <<- n + 1; trigram_embed(x) })
  local_llm(list("Rivera" = list(), "Beta" = list(), "paused" = list(), "paragraph" = list()))
  myc_compile(g)
  expect_equal(n, 1)
})

test_that("undoing a retraction brings back the proposals it retired", {
  g <- local_graph()
  put(g, "document", "J. Rivera", "2025-01-01", RIV)
  put(g, "document", "L. Chen", "2025-01-01", CHEN, contradicting("Rivera"))
  act <- myc_retract(g, fact_id(g, CHEN), "misread", actor = H)
  myc_undo(g, act, actor = H)
  expect_equal(myc_log(g)$state[myc_log(g)$action == "supersede"], "proposed")
  expect_equal(status_of(g, RIV), "contested")
})

test_that("restating a retracted fact doesn't change it", {
  g <- local_graph()
  put(g, "agent", "J. Rivera", "2025-01-01", RIV)
  myc_retract(g, fact_id(g, RIV), "never true", actor = H)
  before <- facts(g)
  put(g, "document", "J. Rivera", "2025-02-01", RIV, valid_to = "2025-06-01", text = paste(RIV, "Again."))
  expect_equal(facts(g)[c("source_tier", "valid_to")], before[c("source_tier", "valid_to")])
})
