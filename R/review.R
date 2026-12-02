#' Review queue and audit log
#'
#' @param g A [myc_graph()].
#' @returns `myc_review_queue()` returns what needs a person: proposals, contested
#'   facts, uncertain merges, unconfirmed agent facts, facts whose source was removed,
#'   facts without a matching quote, attribute claims that disagree with the value in
#'   use, and retracted facts or values that were stated again. A person's note made
#'   with [myc_annotate()] dismisses a `weak_merge` or `retracted_restated` item until
#'   it happens again. `myc_log()` returns every curation action.
#' @export
myc_review_queue <- function(g) {
  out <- as_tibble(DBI::dbGetQuery(g@con, paste("
    WITH support AS (
      SELECT s.edge_id, count(*) FILTER (p.status = 'extracted') AS n, bool_or(s.grounded) AS grounded
      FROM myc_edge_support s JOIN myc_episodes p USING (episode_id)
      JOIN myc_edges e USING (edge_id) WHERE", sql_vouches("p", "e"), "GROUP BY s.edge_id
    ), live AS (
      SELECT e.*, s.n, s.grounded FROM myc_edges e LEFT JOIN support s USING (edge_id)
      WHERE e.expired_at IS NULL AND e.valid_to IS NULL
    )
    SELECT * FROM (
      SELECT 'proposal' AS reason, action_id AS id, concat_ws(': ', action, reason) AS summary, created_at
        FROM myc_curation_log WHERE state = 'proposed'
      UNION ALL SELECT 'contested', edge_id, fact, recorded_at FROM live WHERE contested
      UNION ALL SELECT 'weak_merge', a.entity_id, concat(a.alias, ' -> ', e.name, ' (', a.method, ')'), p.ingested_at
        FROM myc_aliases a JOIN myc_entities e USING (entity_id) JOIN myc_episodes p USING (episode_id)
        WHERE a.method IN ('embedding', 'llm') AND e.merged_into IS NULL AND NOT", sql_noted("a.entity_id", "p.ingested_at"), "
      UNION ALL SELECT 'retracted_restated', e.edge_id, e.fact, max(p.ingested_at)
        FROM myc_edges e JOIN myc_edge_support s USING (edge_id) JOIN myc_episodes p ON p.episode_id = s.episode_id
        WHERE p.ingested_at > e.expired_at GROUP BY e.edge_id, e.fact
        HAVING NOT", sql_noted("e.edge_id", "max(p.ingested_at)"), "
      UNION ALL SELECT 'agent_unconfirmed', edge_id, fact, recorded_at FROM live WHERE source_tier = 'agent'
      UNION ALL SELECT 'source_removed', edge_id, fact, recorded_at FROM live
        WHERE coalesce(n, 0) = 0 AND source_tier <> 'human_verified'
      UNION ALL SELECT 'ungrounded', edge_id, fact, recorded_at FROM live
        WHERE NOT coalesce(grounded, FALSE) AND source_tier <> 'human_verified'
    ) ORDER BY created_at, reason, id")))
  out <- rbind(out, attribute_conflicts(g), attribute_issues(g))
  out[order(out$created_at, out$reason, out$id), ]
}

# A person's note on an item dismisses it until something newer happens to it.
sql_noted <- function(id, since) {
  paste0("EXISTS (SELECT 1 FROM myc_curation_log n WHERE n.action = 'annotate' AND n.state = 'applied'
    AND n.actor LIKE 'human:%' AND n.target_ids::VARCHAR LIKE concat('%\"', ", id, ", '\"%') AND n.created_at >= ", since, ")")
}

attribute_issues <- function(g) {
  x <- attribute_rows(g)
  gone <- x[x$status == "current" & x$episode_status %in% "orphaned" & x$source_tier != "human_verified", ]
  # Born retracted: a value a person retracted, stated again.
  again <- x[!is.na(x$expired_at) & x$expired_at == x$recorded_at, ]
  noted <- DBI::dbGetQuery(g@con, "SELECT target_ids::VARCHAR AS t FROM myc_curation_log
    WHERE action = 'annotate' AND state = 'applied' AND actor LIKE 'human:%'")$t
  again <- again[!purrr::map_lgl(again$attribute_id, \(id) any(grepl(id, noted, fixed = TRUE))), ]
  tibble(
    reason = c(rep("source_removed", nrow(gone)), rep("retracted_restated", nrow(again))),
    id = c(gone$attribute_id, again$attribute_id),
    summary = paste0(c(gone$entity, again$entity), " ", c(gone$key, again$key), ": ", c(gone$json, again$json), recycle0 = TRUE),
    created_at = c(gone$recorded_at, again$recorded_at)
  )
}

#' @rdname myc_review_queue
#' @export
myc_log <- function(g) {
  as_tibble(DBI::dbGetQuery(g@con, "
    SELECT action_id, action, target_type, target_ids, actor, reason, state, created_at, decided_at, decided_by
    FROM myc_curation_log ORDER BY created_at, action_id"))
}
