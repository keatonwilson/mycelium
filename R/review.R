#' Review queue and audit log
#'
#' @param g A [myc_graph()].
#' @returns `myc_review_queue()` returns what needs a person: proposals, contested
#'   facts, uncertain merges, unconfirmed agent facts, facts whose source was removed,
#'   and facts without a matching quote, and attribute claims that
#'   disagree with the value in use. `myc_log()` returns every curation action.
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
      UNION ALL SELECT 'weak_merge', a.entity_id, concat(a.alias, ' -> ', e.name, ' (', a.method, ')'), e.updated_at
        FROM myc_aliases a JOIN myc_entities e USING (entity_id)
        WHERE a.method IN ('embedding', 'llm') AND e.merged_into IS NULL
      UNION ALL SELECT 'agent_unconfirmed', edge_id, fact, recorded_at FROM live WHERE source_tier = 'agent'
      UNION ALL SELECT 'source_removed', edge_id, fact, recorded_at FROM live WHERE coalesce(n, 0) = 0
      UNION ALL SELECT 'ungrounded', edge_id, fact, recorded_at FROM live
        WHERE NOT coalesce(grounded, FALSE) AND source_tier <> 'human_verified'
    ) ORDER BY created_at, reason, id")))
  out <- rbind(out, attribute_conflicts(g))
  out[order(out$created_at, out$reason, out$id), ]
}

#' @rdname myc_review_queue
#' @export
myc_log <- function(g) {
  as_tibble(DBI::dbGetQuery(g@con, "
    SELECT action_id, action, target_type, target_ids, actor, reason, state, created_at, decided_at, decided_by
    FROM myc_curation_log ORDER BY created_at, action_id"))
}
