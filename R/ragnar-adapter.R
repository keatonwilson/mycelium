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
