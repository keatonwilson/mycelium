# The only file that touches ragnar store internals:
# @con, @embed, @version, @location and the columns of the `chunks` view.

check_store <- function(store, call = caller_env()) {
  ok <- S7::S7_inherits(store) && all(c("con", "embed", "version", "location") %in% S7::prop_names(store))
  if (!ok) {
    myc_abort("{.arg store} must be a ragnar store.", "store", call = call)
  }
  if (!identical(as.integer(store@version), 2L)) {
    myc_abort("{.arg store} must be a version 2 ragnar store.", "store", call = call)
  }
}

store_con <- function(store) store@con
store_location <- function(store) store@location
store_embed <- function(store) store@embed

embed_fingerprint <- function(embed) {
  if (is.null(embed)) return("none")
  hash(paste(deparse(body(embed)), collapse = "\n"))
}

# ragnar reassigns chunk ids whenever a document changes, so the compile ledger
# is keyed on content; chunk_ref is only a lookup hint.
store_chunks <- function(store) {
  x <- as_tibble(DBI::dbGetQuery(
    store@con,
    'SELECT origin, chunk_id, context, text FROM chunks ORDER BY doc_id, "start"'
  ))
  x$chunk_ref <- as.character(x$chunk_id)
  x$source <- dplyr::coalesce(x$origin, "unknown")
  x$content_hash <- chunk_hash(x$origin, x$context, x$text)
  dplyr::distinct(x[c("chunk_ref", "source", "context", "text", "content_hash")], .data$content_hash, .keep_all = TRUE)
}

chunk_hash <- function(origin, context, text) {
  purrr::pmap_chr(list(origin, context, text), \(o, c, t) hash(c(o %|% "", c %|% "", t)))
}
