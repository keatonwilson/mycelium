myc_backend <- new_class("myc_backend", abstract = TRUE)

myc_backend_duckdb_class <- new_class("myc_backend_duckdb", parent = myc_backend, properties = list(
  path = S7::class_any,
  colocate = S7::class_logical,
  read_only = S7::class_logical
))

#' Store the graph in DuckDB
#'
#' By default the graph lives in its own file beside the ragnar store, so
#' rebuilding the store can't destroy memory or curation.
#'
#' @param path Graph file. `NULL` means `<store>.mycelium.duckdb`, or in memory when
#'   the store is in memory.
#' @param colocate Put the graph's tables in the ragnar store's own file. The store must
#'   be opened with `read_only = FALSE`. **Recreating that store with
#'   `overwrite = TRUE` deletes the graph, including curation and memory.**
#' @param read_only Open an existing graph without taking the write lock.
#' @returns A backend to pass to [myc_graph()].
#' @export
#' @examples
#' myc_backend_duckdb()
myc_backend_duckdb <- function(path = NULL, colocate = FALSE, read_only = FALSE) {
  if (colocate && !is.null(path)) {
    myc_abort("Use either {.arg path} or {.code colocate = TRUE}, not both.", "backend")
  }
  myc_backend_duckdb_class(path = path, colocate = colocate, read_only = read_only)
}

backend_open <- new_generic("backend_open", "backend", function(backend, store, ...) S7_dispatch())
backend_owns <- new_generic("backend_owns", "backend", function(backend, ...) S7_dispatch())

method(backend_owns, myc_backend_duckdb_class) <- function(backend, ...) !backend@colocate

method(backend_open, myc_backend_duckdb_class) <- function(backend, store, ...) {
  if (backend@colocate) return(store_con(store))
  path <- backend@path %||% default_graph_path(store_location(store))
  if (backend@read_only && (path == ":memory:" || !file.exists(path))) {
    myc_abort("There is no graph to open read-only at {.path {path}}.", "read_only")
  }
  tryCatch(
    DBI::dbConnect(duckdb(), dbdir = path, read_only = backend@read_only, array = "matrix"),
    error = function(e) {
      # The wording differs by OS: POSIX says "Could not set lock", Windows "used by another process".
      if (!grepl("Could not set lock|used by another process", conditionMessage(e))) stop(e)
      myc_abort(c("Another process has the graph at {.path {path}} open.",
        i = "Only one process can write to a graph, and an MCP server keeps it open while it runs.",
        i = "Stop that process, or call {.fn myc_close} in it."), "locked", parent = e)
    }
  )
}

default_graph_path <- function(location) {
  if (grepl(":memory:", location, fixed = TRUE)) return(":memory:")
  paste0(sub("\\.duckdb$", "", location), ".mycelium.duckdb")
}

# DuckDB-specific SQL lives below; everything else in the package is portable.

# Numbers only, so safe to inline. DuckDB can't bind a FLOAT[] parameter from R.
sql_vector <- function(x) {
  x <- as.numeric(x)
  if (anyNA(x)) myc_abort("The embedding contains missing values.", "embed")
  paste0("[", paste(format(x, digits = 9, scientific = TRUE, trim = TRUE), collapse = ","), "]::FLOAT[]")
}

# shortcut: linear scan over embeddings, add an HNSW index past ~100k facts
# With `tier`, entities without a name that tier trusts are left out before the limit.
vector_search <- function(g, type, vec, k, tier = NULL) {
  as_tibble(DBI::dbGetQuery(g@con, paste0(
    "SELECT object_id, list_cosine_similarity(embedding, ", sql_vector(vec), ") AS score
     FROM myc_embeddings WHERE object_type = ? ",
    if (!is.null(tier)) paste("AND object_id IN (SELECT a.entity_id FROM myc_aliases a JOIN myc_entities e USING (entity_id) WHERE e.merged_into IS NULL AND", sql_trusted(tier), ")"),
    " ORDER BY score DESC, object_id LIMIT ?"
  ), params = list(type, as.integer(k))))
}

write_embedding <- function(con, type, id, text, vec) {
  DBI::dbExecute(con, paste0(
    "INSERT INTO myc_embeddings VALUES (?, ?, ?, ", sql_vector(vec), ")
     ON CONFLICT (object_type, object_id) DO UPDATE SET text_hash = excluded.text_hash, embedding = excluded.embedding"
  ), params = list(type, id, hash(text)))
}

name_candidates <- function(g, type, name, k, tier) {
  as_tibble(DBI::dbGetQuery(g@con, paste("
    SELECT e.entity_id AS object_id, max(jaro_winkler_similarity(a.alias_norm, ?)) AS score
    FROM myc_entities e JOIN myc_aliases a USING (entity_id)
    WHERE e.type = ? AND e.merged_into IS NULL AND", sql_trusted(tier), "GROUP BY ALL ORDER BY score DESC, object_id LIMIT ?"),
    params = list(norm_name(name), type, as.integer(k))))
}

sql_ids <- function(con, ids) {
  if (length(ids) == 0) return("(NULL)")
  paste0("(", paste(DBI::dbQuoteString(con, unique(ids)), collapse = ", "), ")")
}

embed_text <- function(g, x) {
  embed <- store_embed(g@store)
  if (is.null(embed) || length(x) == 0) return(NULL)
  embed(x)
}

fts_load <- function(con) {
  tryCatch(DBI::dbExecute(con, "LOAD fts"), error = function(e) {
    DBI::dbExecute(con, "INSTALL fts")
    DBI::dbExecute(con, "LOAD fts")
  })
}

# DuckDB's index doesn't follow inserts, so writers mark it dirty and the next search rebuilds.
fts_refresh <- function(g) {
  fts_load(g@con)
  if (!isTRUE(meta_get(g@con, "fts_dirty"))) return(invisible())
  if (is_read_only(g)) {
    cli::cli_inform("Keyword search is missing recent facts: open the graph for writing once to refresh it.",
      .frequency = "once", .frequency_id = "mycelium_stale_fts")
    return(invisible())
  }
  with_txn(g@con, {
    DBI::dbExecute(g@con, "PRAGMA create_fts_index('myc_edges', 'edge_id', 'fact', overwrite = 1)")
    meta_set(g@con, "fts_dirty", FALSE)
  })
  invisible()
}

fts_search <- function(g, query, k) {
  fts_refresh(g)
  schemas <- DBI::dbGetQuery(g@con, "SELECT schema_name FROM information_schema.schemata")$schema_name
  if (!"fts_main_myc_edges" %in% schemas) return(character())
  DBI::dbGetQuery(g@con, "
    SELECT edge_id FROM (SELECT edge_id, fts_main_myc_edges.match_bm25(edge_id, ?) AS score FROM myc_edges)
    WHERE score IS NOT NULL ORDER BY score DESC, edge_id LIMIT ?", params = list(query, as.integer(k)))$edge_id
}

is_read_only <- function(g) {
  isTRUE(DBI::dbGetQuery(g@con, "SELECT current_setting('access_mode') AS m")$m %in% c("read_only", "READ_ONLY"))
}

# Exact row images for undo: rows go out and come back as JSON, typed by the table itself.
rows_to_json <- function(con, table, where) {
  DBI::dbGetQuery(con, paste("SELECT to_json(t)::VARCHAR AS j FROM", table, "t WHERE", where, "ORDER BY 1"))$j
}

rows_from_json <- function(con, table, rows) {
  cols <- DBI::dbGetQuery(con, "SELECT column_name, data_type FROM information_schema.columns
    WHERE table_name = ? ORDER BY ordinal_position", params = list(table))
  shape <- to_json(as.list(set_names(cols$data_type, cols$column_name)))
  purrr::walk(rows, function(row) {
    DBI::dbExecute(con, paste0("INSERT INTO ", table, " SELECT unnest(json_transform(?::JSON, ",
      DBI::dbQuoteString(con, shape), "))"), params = list(row))
  })
}
