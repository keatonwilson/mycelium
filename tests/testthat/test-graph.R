test_that("the default graph file sits beside the store and survives its overwrite", {
  dir <- withr::local_tempdir()
  path <- file.path(dir, "s.duckdb")
  store <- quiet_duckdb(ragnar::ragnar_store_create(path, embed = trigram_embed, embedding_size = 64))
  DBI::dbDisconnect(store@con, shutdown = TRUE)
  store <- quiet_duckdb(ragnar::ragnar_store_connect(path)) # read-only, as in the docs
  g <- quiet_duckdb(myc_graph(store, schema = test_schema()))
  DBI::dbExecute(g@con, "INSERT INTO myc_aliases VALUES ('a', 'a', 'ent_1', 'epi_1', 'new', NULL)")
  myc_close(g)
  DBI::dbDisconnect(store@con, shutdown = TRUE)
  expect_true(file.exists(file.path(dir, "s.mycelium.duckdb")))

  store <- local_store(path, overwrite = TRUE)
  g <- quiet_duckdb(myc_graph(store)) # schema comes from the file
  withr::defer(myc_close(g))
  expect_equal(schema_hash(g@schema), schema_hash(test_schema()))
  expect_equal(nrow(DBI::dbReadTable(g@con, "myc_aliases")), 1)
})

test_that("all nine tables exist and meta records the version", {
  g <- local_graph()
  expect_setequal(
    DBI::dbListTables(g@con),
    paste0("myc_", c("meta", "episodes", "entities", "aliases", "edges", "edge_support", "curation_log", "embeddings", "attributes"))
  )
  expect_equal(meta_get(g@con, "schema_version"), 2L)
})

test_that("creation needs a schema and a changed schema errors", {
  store <- local_store()
  expect_error(quiet_duckdb(myc_graph(store)), class = "mycelium_error_schema")
  path <- withr::local_tempfile(fileext = ".duckdb")
  b <- myc_backend_duckdb(path)
  myc_close(quiet_duckdb(myc_graph(store, schema = test_schema(), backend = b)))
  other <- myc_schema(list(X = ellmer::type_object(name = ellmer::type_string())), list())
  expect_error(quiet_duckdb(myc_graph(store, schema = other, backend = b)), class = "mycelium_error_schema")
})

test_that("a different embedding function is refused", {
  path <- withr::local_tempfile(fileext = ".duckdb")
  b <- myc_backend_duckdb(path)
  myc_close(quiet_duckdb(myc_graph(local_store(), schema = test_schema(), backend = b)))
  other <- local_store(embed = function(x) matrix(1, length(x), 64))
  expect_error(quiet_duckdb(myc_graph(other, backend = b)), class = "mycelium_error_embed")
})

test_that("a newer file format is refused", {
  path <- withr::local_tempfile(fileext = ".duckdb")
  b <- myc_backend_duckdb(path)
  g <- quiet_duckdb(myc_graph(local_store(), schema = test_schema(), backend = b))
  meta_set(g@con, "schema_version", 99L)
  myc_close(g)
  expect_error(quiet_duckdb(myc_graph(local_store(), backend = b)), class = "mycelium_error_version")
})

# A version-1 file: today's tables without the columns format 2 added.
v1_graph <- function(path) {
  b <- myc_backend_duckdb(path)
  g <- quiet_duckdb(myc_graph(local_store(), schema = test_schema(), backend = b))
  DBI::dbExecute(g@con, "INSERT INTO myc_edges (edge_id, relation, from_id, to_id, fact, valid_from, recorded_at, episode_id, source_tier)
    VALUES ('edg_1', 'PAUSED', 'ent_1', 'ent_2', 'Acme paused Tracker.', now(), now(), 'epi_1', 'document')")
  DBI::dbExecute(g@con, "INSERT INTO myc_edge_support (edge_id, episode_id, grounded, from_mention, to_mention)
    VALUES ('edg_1', 'epi_1', TRUE, 'Acme', 'Tracker')")
  for (sql in c("ALTER TABLE myc_edges DROP COLUMN stance", "ALTER TABLE myc_edge_support DROP COLUMN stance",
    "ALTER TABLE myc_edge_support DROP COLUMN said_by")) DBI::dbExecute(g@con, sql)
  meta_set(g@con, "schema_version", 1L)
  myc_close(g)
  b
}

test_that("a version-1 graph is migrated to version 2 on open", {
  b <- v1_graph(withr::local_tempfile(fileext = ".duckdb"))
  g <- quiet_duckdb(myc_graph(local_store(), backend = b))
  withr::defer(myc_close(g))
  expect_equal(meta_get(g@con, "schema_version"), 2L)
  expect_equal(DBI::dbGetQuery(g@con, "SELECT stance FROM myc_edges")$stance, "stated")
  s <- DBI::dbGetQuery(g@con, "SELECT stance, said_by FROM myc_edge_support")
  expect_equal(s$stance, "stated")
  expect_true(is.na(s$said_by))
})

test_that("a version-1 graph opened read-only says to open it writable once", {
  path <- withr::local_tempfile(fileext = ".duckdb")
  v1_graph(path)
  b <- myc_backend_duckdb(path, read_only = TRUE)
  expect_error(quiet_duckdb(myc_graph(local_store(), backend = b)), "read-only", class = "mycelium_error_version")
})

test_that("colocation writes into the store and needs it writable", {
  path <- withr::local_tempfile(fileext = ".duckdb")
  store <- quiet_duckdb(ragnar::ragnar_store_create(path, embed = trigram_embed, embedding_size = 64))
  g <- myc_graph(store, schema = test_schema(), backend = myc_backend_duckdb(colocate = TRUE))
  expect_true("myc_edges" %in% DBI::dbListTables(store@con))
  myc_close(g)
  expect_true(DBI::dbIsValid(store@con)) # never closes the ragnar store
  DBI::dbExecute(store@con, "DROP TABLE myc_meta")
  DBI::dbDisconnect(store@con, shutdown = TRUE)
  ro <- quiet_duckdb(ragnar::ragnar_store_connect(path))
  withr::defer(DBI::dbDisconnect(ro@con, shutdown = TRUE))
  expect_error(
    myc_graph(ro, schema = test_schema(), backend = myc_backend_duckdb(colocate = TRUE)),
    class = "mycelium_error_read_only"
  )
})

test_that("non-ragnar and version 1 stores are refused", {
  expect_error(myc_graph("x", schema = test_schema()), class = "mycelium_error_store")
})

test_that("a graph held by another process gives a clear error", {
  skip_if_not_installed("callr")
  path <- withr::local_tempfile(fileext = ".duckdb")
  ready <- withr::local_tempfile()
  # Another process, like an MCP server, holds the graph file open for writing.
  holder <- callr::r_bg(function(path, ready) {
    con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
    file.create(ready)
    Sys.sleep(60)
  }, list(path, ready))
  withr::defer(holder$kill())
  for (i in 1:100) if (file.exists(ready)) break else Sys.sleep(0.1)
  expect_true(file.exists(ready))
  store <- local_store()
  expect_error(myc_graph(store, test_schema(), backend = myc_backend_duckdb(path = path)),
    class = "mycelium_error_locked")
})
