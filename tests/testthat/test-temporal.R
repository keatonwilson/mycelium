d <- function(x) as_utc(x)
out <- function(new_tier, old_tier, new_from, old_from, new_to = NA, old_to = NA) {
  edge_outcome(new_tier, old_tier, d(new_from), d(old_from),
    if (is.na(new_to)) as.POSIXct(NA) else d(new_to), if (is.na(old_to)) as.POSIXct(NA) else d(old_to))
}

test_that("a contradiction's outcome follows tier and dates", {
  expect_equal(out("document", "document", "2026-02-01", "2026-01-01"), "close_old")
  expect_equal(out("document", "agent", "2026-02-01", "2026-01-01"), "close_old")
  expect_equal(out("document", "document", "2026-01-01", "2026-02-01"), "close_new")
  expect_equal(out("document", "document", "2026-01-01", "2026-01-01"), "contest")
  expect_equal(out("agent", "document", "2026-02-01", "2026-01-01"), "contest")
  expect_equal(out("agent", "user", "2026-02-01", "2026-01-01"), "contest")
  # Users and documents: the newer one wins, and the same date is contested.
  expect_equal(out("user", "document", "2026-02-01", "2026-01-01"), "close_old")
  expect_equal(out("user", "document", "2026-01-01", "2026-02-01"), "close_new")
  expect_equal(out("user", "document", "2026-01-01", "2026-01-01"), "contest")
  expect_equal(out("user", "human_verified", "2026-02-01", "2026-01-01"), "contest")
  expect_equal(out("document", "human_verified", "2026-02-01", "2026-01-01"), "contest")
})

test_that("facts whose windows don't overlap can't contradict", {
  expect_equal(out("agent", "document", "2026-02-01", "2026-01-01", old_to = "2026-01-15"), "none")
  expect_equal(out("document", "document", "2026-01-01", "2026-03-01", new_to = "2026-02-01"), "none")
})

judge_contra <- contradicts_all
rivera <- contact("Acme", "J. Rivera", "Acme's contact is J. Rivera.")
chen <- contact("Acme", "L. Chen", "Acme's contact is L. Chen.")

test_that("a new object supersedes the old one for the same subject and relation", {
  g <- local_graph()
  local_llm(list("is J. Rivera" = rivera, "is L. Chen" = chen), judge = judge_contra)
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2025-01-10", source_type = "user")
  myc_add_episode(g, "Acme's contact is L. Chen.", time = "2026-06-30", source_type = "user")
  e <- myc_edges(g, as_of = NULL)
  old <- e[e$to == "J. Rivera", ]
  new <- e[e$to == "L. Chen", ]
  expect_equal(old$valid_to, d("2026-06-30"))
  expect_equal(old$invalidated_by, new$edge_id)
  expect_equal(old$status, "superseded")
  expect_equal(myc_edges(g)$to, "L. Chen")
  expect_equal(myc_edges(g, as_of = "2025-06-01")$to, "J. Rivera")
})

test_that("older news arriving late is stored already closed", {
  g <- local_graph()
  local_llm(list("is J. Rivera" = rivera, "is L. Chen" = chen), judge = judge_contra)
  myc_add_episode(g, "Acme's contact is L. Chen.", time = "2026-06-30")
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2025-01-10")
  expect_equal(myc_edges(g)$to, "L. Chen")
  expect_equal(myc_edges(g, as_of = NULL)$valid_to[myc_edges(g, as_of = NULL)$to == "J. Rivera"], d("2026-06-30"))
})

test_that("a lower tier is flagged and queued, and leaves the trusted fact alone", {
  g <- local_graph()
  local_llm(list("is J. Rivera" = rivera, "is L. Chen" = chen), judge = judge_contra)
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2025-01-10", source_type = "user")
  myc_add_episode(g, "Acme's contact is L. Chen.", time = "2026-06-30", source_type = "agent")
  expect_equal(set_names(myc_edges(g)$status, myc_edges(g)$to), c("J. Rivera" = "current", "L. Chen" = "contested"))
  log <- DBI::dbReadTable(g@con, "myc_curation_log")
  expect_equal(log$action, "supersede")
  expect_equal(log$state, "proposed")
})

test_that("a restated fact adds support without an LLM call and can raise the tier", {
  g <- local_graph()
  calls <- local_llm(list("is J. Rivera" = rivera))
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2025-01-10", source = "a", source_type = "agent")
  myc_add_episode(g, "Again: Acme's contact is J. Rivera.", time = "2025-02-10", source = "b", source_type = "user")
  e <- myc_edges(g)
  expect_equal(nrow(e), 1)
  expect_equal(e$support, 2)
  expect_equal(e$source_tier, "user")
  expect_length(calls$judge, 0)
  myc_add_episode(g, "Third: Acme's contact is J. Rivera.", time = "2025-03-10", source = "b")
  expect_equal(myc_edges(g)$support, 2) # same source isn't independent
})

test_that("a fact that becomes true again after ending is a new edge", {
  g <- local_graph()
  local_llm(list("is J. Rivera" = rivera, "is L. Chen" = chen), judge = judge_contra)
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2024-01-01")
  myc_add_episode(g, "Acme's contact is L. Chen.", time = "2025-01-01")
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2026-01-01")
  expect_equal(myc_edges(g)$to, "J. Rivera")
  expect_equal(nrow(myc_edges(g, as_of = NULL)), 3)
})

test_that("out-of-range indices from the model are ignored", {
  g <- local_graph()
  local_llm(list("is J. Rivera" = rivera, "is L. Chen" = chen),
    judge = \(name, args) list(duplicates = list(9), contradicts = list(0, 42, -1)))
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2025-01-10")
  myc_add_episode(g, "Acme's contact is L. Chen.", time = "2026-06-30")
  expect_equal(myc_edges(g)$status, c("current", "current"))
})

test_that("a fact learned today is visible with a Date as_of", {
  g <- local_graph()
  local_llm(list("is J. Rivera" = rivera))
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = as.POSIXct("2026-11-30 15:00", tz = "UTC"))
  expect_equal(nrow(myc_edges(g, as_of = as.Date("2026-11-30"))), 1)
  expect_equal(nrow(myc_edges(g, as_of = as.Date("2026-11-29"))), 0)
})

test_that("a lower tier can't touch a trusted fact whatever its date", {
  for (when in c("2024-01-01", "2025-01-10", "2026-06-30")) {
    g <- local_graph()
    local_llm(list("is J. Rivera" = rivera, "is L. Chen" = chen), judge = judge_contra)
    myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2025-01-10", source_type = "user")
    before <- DBI::dbReadTable(g@con, "myc_edges")
    myc_add_episode(g, "Acme's contact is L. Chen.", time = when, source_type = "agent")
    after <- DBI::dbReadTable(g@con, "myc_edges")
    expect_equal(after[after$edge_id == before$edge_id, ], before, ignore_attr = TRUE)
  }
})

test_that("same-tier facts from the same date flag each other", {
  g <- local_graph()
  local_llm(list("is J. Rivera" = rivera, "is L. Chen" = chen), judge = judge_contra)
  myc_add_episode(g, "Acme's contact is J. Rivera.", time = "2025-01-10")
  myc_add_episode(g, "Acme's contact is L. Chen.", time = "2025-01-10")
  expect_equal(myc_edges(g)$status, c("contested", "contested"))
})
