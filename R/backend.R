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
  DBI::dbConnect(duckdb(), dbdir = path, read_only = backend@read_only, array = "matrix")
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
vector_search <- function(g, type, vec, k) {
  as_tibble(DBI::dbGetQuery(g@con, paste0(
    "SELECT object_id, list_cosine_similarity(embedding, ", sql_vector(vec), ") AS score
     FROM myc_embeddings WHERE object_type = ? ORDER BY score DESC, object_id LIMIT ?"
  ), params = list(type, as.integer(k))))
}

write_embedding <- function(con, type, id, text, vec) {
  DBI::dbExecute(con, paste0(
    "INSERT INTO myc_embeddings VALUES (?, ?, ?, ", sql_vector(vec), ")
     ON CONFLICT (object_type, object_id) DO UPDATE SET text_hash = excluded.text_hash, embedding = excluded.embedding"
  ), params = list(type, id, hash(text)))
}

name_candidates <- function(g, type, name, k) {
  as_tibble(DBI::dbGetQuery(g@con, "
    SELECT e.entity_id AS object_id, max(jaro_winkler_similarity(a.alias_norm, ?)) AS score
    FROM myc_entities e JOIN myc_aliases a USING (entity_id)
    WHERE e.type = ? AND e.merged_into IS NULL GROUP BY ALL ORDER BY score DESC, object_id LIMIT ?",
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
