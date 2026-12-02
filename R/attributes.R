# Attribute values are claims: every one is kept with its source, and the value in use
# is computed as the most trusted, then the newest. No model is involved.

# Stores a row only when the value changes within a tier, so restating costs nothing.
write_claim <- function(con, e, key, value, ep, now) {
  previous <- DBI::dbGetQuery(con, "
    SELECT value FROM myc_attributes
    WHERE entity_id = ? AND key = ? AND source_tier = ? AND expired_at IS NULL AND valid_from <= ?
    ORDER BY valid_from DESC, recorded_at DESC LIMIT 1",
    params = list(e$entity_id, key, ep$source_type, ep$episode_time))$value
  if (identical(previous, value)) return(invisible())
  # A value a person retracted stays retracted. It is recorded born expired
  # (expired_at = recorded_at), which is how the review queue finds it.
  retracted <- DBI::dbGetQuery(con, "SELECT count(*) AS n FROM myc_attributes
    WHERE entity_id = ? AND key = ? AND value = ?::JSON AND expired_at IS NOT NULL",
    params = list(e$entity_id, key, value))$n > 0
  DBI::dbExecute(con, "INSERT INTO myc_attributes VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    params = list(new_id("att"), e$entity_id, e$name, key, value, ep$episode_id, ep$source_type, ep$episode_time, now,
      if (retracted) now else as.POSIXct(NA)))
}

attribute_rows <- function(g, as_of = Sys.time()) {
  at <- as_utc(as_of, end_of_day = TRUE)
  x <- as_tibble(DBI::dbGetQuery(g@con, "
    SELECT a.attribute_id, a.entity_id, e.name AS entity, a.key, a.value::VARCHAR AS json, a.source_tier,
      a.valid_from, a.recorded_at, a.expired_at, p.source, p.actor, p.status AS episode_status
    FROM myc_attributes a JOIN myc_entities e USING (entity_id) LEFT JOIN myc_episodes p USING (episode_id)
    WHERE e.merged_into IS NULL ORDER BY a.entity_id, a.key, a.attribute_id"))
  live <- is.na(x$expired_at) & x$valid_from <= at
  best <- order(x$entity_id, x$key, !live, -tier_rank(x$source_tier), -as.numeric(x$valid_from),
    -as.numeric(x$recorded_at), x$attribute_id)
  first <- !duplicated(x[best, c("entity_id", "key")])
  x$winner <- NA_integer_
  x$winner[best] <- best[first][cumsum(first)]
  current <- live & x$winner == seq_len(nrow(x))
  x$status <- dplyr::case_when(
    !is.na(x$expired_at) ~ "retracted", x$valid_from > at ~ "future", current ~ "current",
    live & is_conflict(x) ~ "conflict", .default = "superseded"
  )
  x
}

# A claim challenges the value in use when it disagrees and isn't simply older news.
is_conflict <- function(x) {
  w <- x[x$winner, ]
  lower <- tier_rank(x$source_tier) < tier_rank(w$source_tier) & x$valid_from >= w$valid_from
  tied <- x$source_tier == w$source_tier & x$valid_from == w$valid_from
  x$json != w$json & (lower | tied)
}

attribute_conflicts <- function(g) {
  x <- attribute_rows(g)
  hit <- x[x$status == "conflict", ]
  tibble(
    reason = rep("attribute_conflict", nrow(hit)), id = hit$attribute_id,
    summary = paste0(hit$entity, " ", hit$key, rep(": ", nrow(hit)), hit$json, " (", hit$source_tier, ") vs ",
      x$json[hit$winner], " (", x$source_tier[hit$winner], ")"),
    created_at = hit$recorded_at
  )
}

#' Every claim made about entity attributes
#'
#' The value in use is the most trusted claim, then the newest. A less trusted claim
#' never replaces it: it is kept, marked `"conflict"`, and listed in
#' [myc_review_queue()]. Settle it with [myc_confirm()] or [myc_retract()].
#'
#' @param g A [myc_graph()].
#' @param entity Optionally, a name, alias or id.
#' @param as_of Decide which value is current at this time.
#' @returns A tibble with one row per claim.
#' @export
myc_attributes <- function(g, entity = NULL, as_of = Sys.time()) {
  x <- attribute_rows(g, as_of)
  if (!is.null(entity)) x <- x[x$entity_id == find_entity(g, entity), ]
  x$value <- purrr::map_chr(x$json, \(j) if (startsWith(j, "\"")) from_json(j) else j)
  x[c("attribute_id", "entity", "key", "value", "status", "source_tier", "valid_from", "source", "actor", "recorded_at")]
}
