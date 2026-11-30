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
