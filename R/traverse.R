# UNION (not UNION ALL) plus the hop limit is what makes this terminate on cycles.
neighborhood <- function(g, ids, hops, as_of) {
  force(ids) # errors raised inside DBI's S4 dispatch lose their class
  at <- if (is.null(as_of)) now_utc() else as_utc(as_of, end_of_day = TRUE)
  as_tibble(DBI::dbGetQuery(g@con, paste("
    WITH RECURSIVE live AS (
      SELECT edge_id, from_id, to_id FROM myc_edges
      WHERE expired_at IS NULL AND valid_from <= $1 AND (valid_to IS NULL OR valid_to > $1)
    ), walk(id, hop) AS (
      SELECT entity_id, 0 FROM myc_entities WHERE entity_id IN", sql_ids(g@con, ids), "
      UNION
      SELECT CASE WHEN l.from_id = w.id THEN l.to_id ELSE l.from_id END, w.hop + 1
      FROM walk w JOIN live l ON w.id IN (l.from_id, l.to_id) WHERE w.hop < $2
    ), near AS (SELECT id, min(hop) AS hop FROM walk GROUP BY id)
    SELECT l.edge_id, min(n.hop) + 1 AS distance
    FROM live l JOIN near n ON n.id IN (l.from_id, l.to_id)
    WHERE n.hop < $2 GROUP BY l.edge_id ORDER BY distance, l.edge_id"),
    params = list(at, as.integer(hops))))
}

#' Explore around an entity
#'
#' @param g A [myc_graph()].
#' @param entity A name, alias or id.
#' @param hops How many steps away to look.
#' @param as_of See [myc_search()].
#' @returns A tibble of facts. `myc_history()` returns every fact ever held about the
#'   entity, including superseded and retracted ones, oldest first.
#' @export
myc_neighbors <- function(g, entity, hops = 1, as_of = Sys.time()) {
  ids <- neighborhood(g, find_entity(g, entity), hops, as_of)$edge_id
  x <- edge_rows(g, ids, as_of)
  new_facts(x[order(match(x$edge_id, ids)), ])
}

#' @rdname myc_neighbors
#' @export
myc_history <- function(g, entity) {
  id <- find_entity(g, entity)
  x <- edge_rows(g, as_of = NULL)
  new_facts(x[x$from_id == id | x$to_id == id, ])
}

# Names sharing a word with a name that matched nothing ("Team Red" finds "Red remote"),
# so an agent has something to retry with.
similar_names <- function(g, x, type = NULL, n = 8) {
  all <- DBI::dbGetQuery(g@con, "SELECT e.type, e.name, e.name_norm AS norm FROM myc_entities e WHERE e.merged_into IS NULL
    UNION SELECT e.type, e.name, a.alias_norm FROM myc_entities e JOIN myc_aliases a USING (entity_id) WHERE e.merged_into IS NULL
    ORDER BY name")
  if (!is.null(type)) all <- all[all$type %in% type, ]
  words <- strsplit(norm_name(x), " ")[[1]]
  shared <- purrr::map_int(strsplit(all$norm, " "), \(w) sum(words %in% w))
  utils::head(unique(all$name[order(-shared)][seq_len(sum(shared > 0))]), n)
}

find_entity <- function(g, x, type = NULL, call = caller_env()) {
  if (!is_string(x)) myc_abort("{.arg entity} must be a single name or id.", "entity", call = call)
  hit <- DBI::dbGetQuery(g@con, "
    SELECT DISTINCT e.entity_id, e.type, e.name FROM myc_entities e LEFT JOIN myc_aliases a USING (entity_id)
    WHERE e.merged_into IS NULL AND (e.entity_id = $1 OR e.name_norm = $2 OR a.alias_norm = $2)
    ORDER BY e.type, e.name", params = list(x, norm_name(x)))
  if (!is.null(type)) hit <- hit[hit$type %in% type, ]
  if (nrow(hit) == 0) {
    near <- similar_names(g, x, type)
    myc_abort(c("No entity called {.val {x}}.", if (length(near)) c(i = "Did you mean {.or {.val {near}}}?")),
      "entity", call = call)
  }
  if (nrow(hit) > 1) {
    found <- paste0(hit$name, " (", hit$type, ", ", hit$entity_id, ")")
    myc_abort(c("{.val {x}} matches several entities; use an id.", set_names(found, rep("*", nrow(hit)))), "entity", call = call)
  }
  hit$entity_id
}
