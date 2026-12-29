#' Entities and facts as tibbles
#'
#' @param g A [myc_graph()].
#' @param type Keep only this entity type.
#' @param as_of Keep facts true at this time. A date means the end of that day, UTC.
#'   `NULL` returns every fact ever recorded, including retracted ones.
#' @returns A tibble.
#' @export
myc_entities <- function(g, type = NULL, as_of = Sys.time()) {
  x <- as_tibble(DBI::dbGetQuery(g@con, "
    SELECT e.entity_id, e.type, e.name, e.summary, e.created_at,
      list_sort(list(DISTINCT a.alias)) AS aliases,
      max(CASE a.method WHEN 'llm' THEN 3 WHEN 'embedding' THEN 2 WHEN 'alias' THEN 1 ELSE 0 END) AS weakest,
      bool_or(a.method = 'human') AS human,
      (SELECT count(*) FROM myc_edges f WHERE f.expired_at IS NULL AND e.entity_id IN (f.from_id, f.to_id)) AS n_facts
    FROM myc_entities e LEFT JOIN myc_aliases a USING (entity_id)
    WHERE e.merged_into IS NULL GROUP BY ALL ORDER BY e.type, e.name, e.entity_id"))
  x$resolution <- ifelse(x$human %in% TRUE, "human", c("exact", "alias", "embedding", "llm")[x$weakest + 1])
  x$weakest <- x$human <- NULL
  won <- attribute_rows(g, as_of %||% Sys.time())
  won <- won[won$status == "current", ]
  json <- purrr::map_chr(split(won, won$entity_id), function(d) {
    paste0("{", paste0(purrr::map_chr(d$key, to_json), ":", d$json, collapse = ","), "}")
  })
  x$attributes <- unname(json[x$entity_id])
  if (!is.null(type)) x <- x[x$type %in% type, ]
  x
}

#' @rdname myc_entities
#' @export
myc_edges <- function(g, as_of = Sys.time()) edge_rows(g, as_of = as_of)

# Whether an episode is trusted enough to stand behind a fact: at least the fact's own
# tier. Agents restating a document fact must not ground it or keep it alive.
sql_vouches <- function(p, e) {
  paste(sql_rank(paste0(p, ".source_type")), ">=", sql_rank(paste0(e, ".source_tier")))
}

sql_rank <- function(col) paste0("(CASE ", col, " WHEN 'agent' THEN 1 WHEN 'user' THEN 2 ELSE 3 END)")

# Status is computed for the requested time rather than stored, so it can't go stale.
edge_rows <- function(g, ids = NULL, as_of = Sys.time(), include_superseded = FALSE) {
  at <- if (is.null(as_of)) now_utc() else as_utc(as_of, end_of_day = TRUE)
  where <- c(
    if (!is.null(ids)) paste("e.edge_id IN", sql_ids(g@con, ids)),
    if (!is.null(as_of)) c("e.expired_at IS NULL", "e.valid_from <= $1"),
    if (!is.null(as_of) && !include_superseded) "(e.valid_to IS NULL OR e.valid_to > $1)"
  )
  as_tibble(DBI::dbGetQuery(g@con, paste("
    SELECT e.edge_id, e.relation, f.name AS \"from\", t.name AS \"to\", e.fact, e.valid_from, e.valid_to,
      CASE WHEN e.expired_at IS NOT NULL THEN 'retracted' WHEN e.valid_from > $1 THEN 'future'
        WHEN e.valid_to <= $1 THEN 'superseded' WHEN e.stance = 'proposed' THEN 'proposed'
        WHEN e.contested THEN 'contested' ELSE 'current' END AS status,
      e.source_tier,
      (SELECT count(DISTINCT p.source) FROM myc_edge_support s JOIN myc_episodes p USING (episode_id)
        WHERE s.edge_id = e.edge_id AND p.status = 'extracted')::INTEGER AS support,
      coalesce((SELECT bool_or(s.grounded) FROM myc_edge_support s JOIN myc_episodes p USING (episode_id)
        WHERE s.edge_id = e.edge_id AND p.status = 'extracted' AND ", sql_vouches("p", "e"), "), FALSE)
        OR e.source_tier = 'human_verified' AS grounded,
      ep.source, ep.source_type, ep.chunk_ref, e.recorded_at, e.invalidated_by, e.attributes, e.from_id, e.to_id,
      e.stance,
      (SELECT any_value(s.said_by) FROM myc_edge_support s WHERE s.edge_id = e.edge_id AND s.episode_id = e.episode_id) AS said_by,
      (SELECT string_agg(DISTINCT s.said_by, ', ') FROM myc_edges p JOIN myc_edge_support s ON s.edge_id = p.edge_id
        WHERE p.invalidated_by = e.edge_id AND p.stance = 'proposed' AND p.from_id = e.from_id AND p.to_id = e.to_id
          AND s.said_by IS NOT NULL) AS raised_by
    FROM myc_edges e
    JOIN myc_entities f ON f.entity_id = e.from_id
    JOIN myc_entities t ON t.entity_id = e.to_id
    LEFT JOIN myc_episodes ep ON ep.episode_id = e.episode_id",
    if (length(where)) paste("WHERE", paste(where, collapse = " AND ")),
    "ORDER BY e.valid_from, e.recorded_at, e.edge_id"), params = list(at)))
}

#' Convert a graph to tidygraph
#'
#' @param x A [myc_graph()].
#' @param as_of See [myc_edges()].
#' @param ... Ignored.
#' @returns A `tbl_graph` with entities as nodes and facts as edges.
#' @exportS3Method tidygraph::as_tbl_graph
#' @name as_tbl_graph.myc_graph
`as_tbl_graph.mycelium::myc_graph` <- function(x, as_of = Sys.time(), ...) {
  nodes <- myc_entities(x)
  edges <- myc_edges(x, as_of)
  edges <- dplyr::mutate(edges, from = match(.data$from_id, nodes$entity_id), to = match(.data$to_id, nodes$entity_id))
  tidygraph::tbl_graph(nodes, edges, directed = TRUE)
}
