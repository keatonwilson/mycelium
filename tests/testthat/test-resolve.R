test_that("exact names ignore case and spacing and reuse the entity", {
  g <- local_graph()
  local_llm(list(one = client_study("PAUSED", "Acme Corp", "Tracker", "one"), two = client_study("PAUSED", " acme  CORP", "Tracker", "two")),
    judge = \(name, args) list(duplicates = list(), contradicts = list()))
  myc_add_episode(g, "one")
  myc_add_episode(g, "two")
  expect_equal(nrow(myc_entities(g, "Client")), 1)
})

test_that("a similar name is merged only when the LLM says so, and becomes an alias", {
  g <- local_graph()
  same <- TRUE
  calls <- local_llm(
    list(one = client_study("PAUSED", "Northwind", "Tracker", "one"),
      two = client_study("PAUSED", "Northwind Inc", "Tracker", "two"),
      three = client_study("PAUSED", "Northwind Inc", "Tracker", "three"),
      four = client_study("PAUSED", "Northwind Ltd", "Tracker", "four")),
    judge = function(name, args) {
      if (name == "resolve-entity") list(same = same) else list(duplicates = list(), contradicts = list())
    }
  )
  withr::local_options(mycelium.resolve_low = 0.3, mycelium.resolve_high = 0.99)
  myc_add_episode(g, "one")
  myc_add_episode(g, "two")
  expect_equal(nrow(myc_entities(g, "Client")), 1)
  n <- sum(calls$judge == "resolve-entity")
  myc_add_episode(g, "three") # now an alias: no LLM needed
  expect_equal(sum(calls$judge == "resolve-entity"), n)
  expect_setequal(DBI::dbReadTable(g@con, "myc_aliases")$method, c("new", "llm", "alias", "exact"))
  same <- FALSE
  myc_add_episode(g, "four")
  expect_equal(nrow(myc_entities(g, "Client")), 2)
})

test_that("a high embedding score merges without the LLM, but not for short names", {
  g <- local_graph()
  withr::local_options(mycelium.resolve_low = 0.1, mycelium.resolve_high = 0.2)
  calls <- local_llm(
    list(one = client_study("PAUSED", "Northwind", "Tracker", "one"), two = client_study("PAUSED", "Northwinds", "Tracker", "two"),
      three = client_study("PAUSED", "NWR", "Tracker", "three"), four = client_study("PAUSED", "NWB", "Tracker", "four")),
    judge = function(name, args) if (name == "resolve-entity") list(same = FALSE) else list(duplicates = list(), contradicts = list())
  )
  myc_add_episode(g, "one")
  myc_add_episode(g, "two")
  expect_equal(sum(calls$judge == "resolve-entity"), 0)
  expect_equal(nrow(myc_entities(g, "Client")), 1)
  myc_add_episode(g, "three")
  myc_add_episode(g, "four")
  expect_gt(sum(calls$judge == "resolve-entity"), 0)
  expect_equal(nrow(myc_entities(g, "Client")), 3)
})

test_that("entities of different types never merge", {
  g <- local_graph()
  local_llm(list(one = client_study("PAUSED", "Atlas", "Atlas", "one")))
  myc_add_episode(g, "one")
  expect_equal(nrow(myc_entities(g)), 2)
})

test_that("resolution works without embeddings", {
  g <- local_graph(quiet_duckdb(ragnar::ragnar_store_create(":memory:", embed = NULL)))
  local_llm(
    list(one = client_study("PAUSED", "Northwind", "Tracker", "one"), two = client_study("PAUSED", "Northwind Inc", "Tracker", "two")),
    judge = \(name, args) if (name == "resolve-entity") list(same = TRUE) else list(duplicates = list(), contradicts = list())
  )
  myc_add_episode(g, "one")
  myc_add_episode(g, "two")
  expect_equal(nrow(myc_entities(g, "Client")), 1)
})
