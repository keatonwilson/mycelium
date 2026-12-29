#' Search the graph
#'
#' Combines keyword search, embedding search and the graph neighborhood of the
#' entities found, using reciprocal rank fusion.
#'
#' @param g A [myc_graph()].
#' @param query What to look for.
#' @param as_of Return what was true at this time. A date means the end of that day, UTC.
#' @param top_k Most facts to return.
#' @param hops How far to expand from the entities found.
#' @param include_superseded Also return facts that had ended by `as_of`.
#' @param x Facts from `myc_search()` or `myc_neighbors()`.
#' @param max_tokens Rough size limit, at four characters per token.
#' @param keep Which facts to keep when they don't all fit: the `"first"` or the `"last"`.
#'   The text says how many were left out.
#' @returns `myc_search()` returns a tibble of facts. Open proposals have status
#'   `"proposed"`; `stance`, `said_by` and `raised_by` say how a fact was put and by whom.
#'   `myc_context()` returns a string for a prompt, with each fact's status and source, and
#'   `[proposed by X, date]` or `[decided by X, date; raised by Y]` before it when known.
#' @export
myc_search <- function(g, query, as_of = Sys.time(), top_k = 10, hops = 1, include_superseded = FALSE) {
  if (!is_string(query) || !nzchar(trimws(query))) {
    myc_abort("{.arg query} must be a non-empty string.", "query")
  }
  pool <- max(200L, as.integer(top_k))
  vec <- embed_text(g, query)
  keyword <- fts_search(g, query, pool)
  vector <- if (is.null(vec)) character() else vector_search(g, "edge", vec[1, ], pool)$object_id

  seeds <- c(
    DBI::dbGetQuery(g@con, "
      SELECT DISTINCT entity_id FROM myc_aliases a JOIN myc_entities e USING (entity_id)
      WHERE e.merged_into IS NULL AND length(a.alias_norm) >= 3 AND contains(?, a.alias_norm)",
      params = list(norm_name(query)))$entity_id,
    if (!is.null(vec)) vector_search(g, "entity", vec[1, ], 3, "agent")$object_id
  )
  graph <- if (hops > 0) neighborhood(g, seeds, hops, as_of)$edge_id else character()

  score <- rrf(list(keyword, vector, graph))
  facts <- edge_rows(g, names(score), as_of, include_superseded)
  facts$score <- unname(score[facts$edge_id])
  facts <- facts[order(-facts$score, facts$edge_id), ]
  new_facts(utils::head(facts, top_k))
}

rrf <- function(lists, k = 60) {
  ids <- unlist(lists)
  if (length(ids) == 0) return(set_names(numeric(), character()))
  parts <- unlist(purrr::map(lists, \(x) 1 / (k + seq_along(x))))
  sort(tapply(parts, ids, sum)[unique(ids)], decreasing = TRUE)
}

new_facts <- function(x) {
  if (!"score" %in% names(x)) x$score <- rep(NA_real_, nrow(x))
  cols <- c("edge_id", "fact", "relation", "from", "to", "valid_from", "valid_to", "status", "source_tier",
    "support", "grounded", "source", "chunk_ref", "score", intersect(c("stance", "said_by", "raised_by"), names(x)))
  tibble::new_tibble(x[cols], nrow = nrow(x), class = "myc_facts")
}

#' @rdname myc_search
#' @export
myc_context <- function(x, max_tokens = 1500, keep = c("first", "last")) {
  keep <- arg_match(keep)
  if (nrow(x) == 0) return("No matching facts.")
  lines <- paste0("- ", fact_lines(x))
  size <- nchar(lines) + 1
  fits <- if (keep == "first") cumsum(size) <= max_tokens * 4 else rev(cumsum(rev(size)) <= max_tokens * 4)
  if (!any(fits)) return("Facts were found, but none fit the size limit.")
  out <- paste(lines[fits], collapse = "\n")
  left <- sum(!fits)
  if (left == 0) return(out)
  note <- paste0("(", left, if (keep == "first") " more" else " older", " fact", if (left > 1) "s", " not shown)")
  paste(out, note, sep = "\n")
}

#' Facts linked to retrieved chunks
#'
#' @param g A [myc_graph()].
#' @param chunks The result of [ragnar::ragnar_retrieve()].
#' @param as_of See [myc_search()].
#' @returns A tibble of facts.
#' @export
myc_from_chunks <- function(g, chunks, as_of = Sys.time()) {
  all <- store_chunks(g@store)
  hashes <- all$content_hash[all$chunk_ref %in% as.character(unlist(chunks$chunk_id))]
  ids <- DBI::dbGetQuery(g@con, paste("
    SELECT DISTINCT s.edge_id FROM myc_edge_support s JOIN myc_episodes p USING (episode_id)
    WHERE p.content_hash IN", sql_ids(g@con, hashes)))$edge_id
  new_facts(edge_rows(g, ids, as_of))
}
