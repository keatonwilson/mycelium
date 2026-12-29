#' @include graph.R
NULL

day <- function(x) format(x, "%Y-%m-%d")

# "[proposed by Ana, 2026-03-16] " before a fact; nothing for a plain fact with no speaker.
stance_tags <- function(x) {
  n <- nrow(x)
  stance <- x$stance %||% rep("stated", n)
  by <- x$said_by %||% rep(NA_character_, n)
  raised <- x$raised_by %||% rep(NA_character_, n)
  word <- ifelse(stance == "stated", "said", stance)
  tag <- paste0("[", word, ifelse(is.na(by), "", paste0(" by ", by)), ", ", day(x$valid_from),
    ifelse(is.na(raised), "", paste0("; raised by ", raised)), "] ")
  ifelse(stance == "stated" & is.na(by) & is.na(raised), "", tag)
}

fact_lines <- function(x) {
  until <- ifelse(is.na(x$valid_to), "", paste0(" until ", day(x$valid_to)))
  support <- ifelse(x$support > 1, paste0("; ", x$support, " sources"), "")
  paste0(stance_tags(x), x$fact, " [", x$status, "; ", gsub("_", " ", x$source_tier), "; since ", day(x$valid_from), until,
    support, "; source: ", x$source, "]")
}

#' @export
print.myc_facts <- function(x, ...) {
  needed <- c("fact", "status", "source_tier", "valid_from", "valid_to", "support", "source")
  if (!all(needed %in% names(x))) return(NextMethod())
  cat("# ", nrow(x), if (nrow(x) == 1) " fact" else " facts", "\n", sep = "")
  mark <- c(current = cli::col_green(cli::symbol$bullet), contested = cli::col_yellow("!"),
    superseded = cli::col_grey("-"), future = cli::col_blue(">"), retracted = cli::col_red("x"),
    proposed = cli::col_cyan("?"))
  if (nrow(x) > 0) cat(paste0(mark[x$status], " ", fact_lines(x)), sep = "\n")
  invisible(x)
}

#' @export
print.myc_summary <- function(x, ...) {
  cat("<mycelium> ", paste(unlist(x), names(x), collapse = ", "), "\n", sep = "")
  invisible(x)
}

# An S3 method, not `method(print, ...) <-`: that replacement form binds a copy of
# `print` in the namespace, and R then registers the S3 print methods against it.
#' @exportS3Method base::print
`print.mycelium::myc_graph` <- function(x, ...) {
  n <- function(sql) DBI::dbGetQuery(x@con, sql)[[1]]
  cat("<myc_graph> ", n("SELECT count(*) FROM myc_entities WHERE merged_into IS NULL"), " entities, ",
    n("SELECT count(*) FROM myc_edges WHERE expired_at IS NULL"), " facts, ",
    n("SELECT count(*) FROM myc_episodes WHERE status = 'extracted'"), " episodes\n", sep = "")
  cat(schema_text(x@schema), "\n", sep = "")
  invisible(x)
}
