# Random sequences of operations; after each, the graph must hold together and no
# agent action may have changed a more trusted fact.
people <- c("J. Rivera", "L. Chen", "P. Park")
dates <- c("2025-01-01", "2025-06-01", "2026-01-01")

check_integrity <- function(g, info) {
  q <- function(sql) DBI::dbGetQuery(g@con, sql)$n
  expect_equal(q("SELECT count(*) AS n FROM myc_edges WHERE from_id NOT IN (SELECT entity_id FROM myc_entities) OR to_id NOT IN (SELECT entity_id FROM myc_entities)"), 0, info = info)
  expect_equal(q("SELECT count(*) AS n FROM myc_edge_support WHERE edge_id NOT IN (SELECT edge_id FROM myc_edges)"), 0, info = info)
  expect_equal(q("SELECT count(*) AS n FROM myc_aliases WHERE entity_id NOT IN (SELECT entity_id FROM myc_entities)"), 0, info = info)
  expect_equal(q("SELECT count(*) AS n FROM myc_attributes WHERE entity_id NOT IN (SELECT entity_id FROM myc_entities)"), 0, info = info)
  expect_equal(q("SELECT count(*) AS n FROM myc_edges WHERE valid_to IS NOT NULL AND valid_to < valid_from"), 0, info = info)
  expect_no_error(myc_review_queue(g))
}

trusted_state <- function(g) {
  x <- DBI::dbGetQuery(g@con, "SELECT edge_id, valid_to, expired_at, contested, source_tier FROM myc_edges WHERE source_tier <> 'agent' ORDER BY edge_id")
  x
}

test_that("random histories keep the graph consistent and the trust rule intact", {
  for (seed in 1:12) {
    set.seed(seed)
    g <- local_graph()
    retracted <- character()
    for (step in 1:14) {
      op <- sample(c("document", "user", "agent", "agent", "retract", "confirm", "correct", "undo", "decide"), 1)
      info <- paste("seed", seed, "step", step, op)
      live <- myc_edges(g, NULL)
      live <- live[live$status != "retracted", ]
      if (op %in% c("document", "user", "agent")) {
        who <- sample(people, 1)
        fact <- paste0("Acme's contact is ", who, ".")
        judge <- function(n, a) {
          if (n == "resolve-entity") return(list(same = FALSE))
          k <- length(strsplit(a$existing, "\n")[[1]])
          pick <- as.list(which(stats::runif(k) < 0.5))
          if (stats::runif(1) < 0.2) list(duplicates = pick, contradicts = list()) else list(duplicates = list(), contradicts = pick)
        }
        before <- trusted_state(g)
        put(g, op, who, sample(dates, 1), fact, judge, text = paste(fact, step))
        if (op == "agent") {
          after <- trusted_state(g)
          after <- after[after$edge_id %in% before$edge_id, ]
          expect_equal(after, before, info = info, ignore_attr = TRUE)
        }
      } else if (op == "retract" && nrow(live)) {
        id <- sample(live$edge_id, 1)
        myc_retract(g, id, "x", actor = H)
        retracted <- c(retracted, id)
      } else if (op == "confirm" && nrow(live)) {
        myc_confirm(g, sample(live$edge_id, 1), actor = H)
      } else if (op == "correct" && nrow(live)) {
        myc_correct(g, sample(live$edge_id, 1), paste("Acme's contact is", sample(people, 1), "per a person", step), to = sample(people, 1), actor = H)
      } else if (op == "undo") {
        l <- myc_log(g)
        l <- l[l$state == "applied" & l$action != "annotate", ]
        if (nrow(l)) tryCatch(myc_undo(g, l$action_id[nrow(l)], actor = H), mycelium_error_undo = function(e) NULL)
        retracted <- intersect(retracted, myc_edges(g, NULL)$edge_id[myc_edges(g, NULL)$status == "retracted"])
      } else if (op == "decide") {
        l <- myc_log(g)
        l <- l[l$state == "proposed", ]
        if (nrow(l)) tryCatch(myc_decide(g, sample(l$action_id, 1), sample(c(TRUE, FALSE), 1), actor = H), mycelium_error_target = function(e) NULL)
      }
      check_integrity(g, info)
      e <- myc_edges(g, NULL)
      expect_true(all(e$status[e$edge_id %in% retracted] == "retracted"), info = info)
    }
  }
})
