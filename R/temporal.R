tiers <- c("agent", "user", "document", "human_verified")
tier_rank <- function(x) match(x, tiers)

# What a contradiction between a new and an existing fact means. Pure: the model says
# that two facts conflict, this decides which one gives way.
edge_outcome <- function(new_tier, old_tier, new_from, old_from, new_to = NA, old_to = NA) {
  if (!is.na(old_to) && old_to <= new_from) return("none")
  if (!is.na(new_to) && new_to <= old_from) return("none")
  if (tier_rank(new_tier) < tier_rank(old_tier)) return("contest")
  if (new_from > old_from) return("close_old")
  if (new_from < old_from) return("close_new")
  "contest"
}

candidate_edges <- function(g, relation, from_id, to_id, vec) {
  near <- if (is.null(vec)) character() else vector_search(g, "edge", vec, 5)$object_id
  as_tibble(DBI::dbGetQuery(g@con, paste0("
    SELECT edge_id, relation, from_id, to_id, fact, valid_from, valid_to, source_tier, contested
    FROM myc_edges
    WHERE expired_at IS NULL AND (
      (from_id = ? AND relation = ?) OR (to_id = ? AND relation = ?) OR
      (from_id = ? AND to_id = ?) OR (from_id = ? AND to_id = ?) OR edge_id IN ", sql_ids(g@con, near), ")
    ORDER BY recorded_at DESC, edge_id LIMIT 30"),
    params = list(from_id, relation, to_id, relation, from_id, to_id, to_id, from_id)))
}

judge_edge <- function(g, fact, cand) {
  ans <- llm_judge(g@chat, "resolve-edge",
    ellmer::type_object(
      duplicates = ellmer::type_array(ellmer::type_integer()),
      contradicts = ellmer::type_array(ellmer::type_integer())
    ),
    fact = fact,
    existing = paste0(seq_len(nrow(cand)), ". ", cand$fact, " (from ", format(cand$valid_from, "%Y-%m-%d"), ")", collapse = "\n")
  )
  valid <- function(x) {
    x <- suppressWarnings(as.integer(unlist(x)))
    unique(x[!is.na(x) & x >= 1 & x <= nrow(cand)])
  }
  dup <- valid(ans$duplicates)
  list(duplicates = dup, contradicts = setdiff(valid(ans$contradicts), dup))
}

# Decide what to do with one extracted fact. Reads and LLM calls only, no writes.
decide_fact <- function(g, f, tier) {
  cand <- candidate_edges(g, f$relation, f$from_id, f$to_id, f$vec[[1]])
  # A fact that ended before this one starts can't be the same statement: it became true again.
  live <- is.na(cand$valid_to) | cand$valid_to > f$valid_from
  exact <- which(live & cand$relation == f$relation & cand$from_id == f$from_id &
    cand$to_id == f$to_id & norm_name(cand$fact) == norm_name(f$fact))
  if (length(exact) > 0) {
    return(list(support = cand$edge_id[[exact[[1]]]], old_tier = cand$source_tier[[exact[[1]]]]))
  }
  if (nrow(cand) == 0) return(list())
  verdict <- judge_edge(g, f$fact, cand)
  dup <- verdict$duplicates[live[verdict$duplicates]]
  # A duplicate must be about the same two entities.
  same_pair <- cand$from_id[dup] == f$from_id & cand$to_id[dup] == f$to_id & cand$relation[dup] == f$relation
  dup <- dup[same_pair]
  if (length(dup) > 0) {
    return(list(support = cand$edge_id[[dup[[1]]]], old_tier = cand$source_tier[[dup[[1]]]]))
  }
  old <- cand[verdict$contradicts, ]
  old$outcome <- purrr::map_chr(seq_len(nrow(old)), function(i) {
    edge_outcome(tier, old$source_tier[[i]], f$valid_from, old$valid_from[[i]], f$valid_to, old$valid_to[[i]])
  })
  closing <- old$valid_from[old$outcome == "close_new"]
  list(
    close_old = old$edge_id[old$outcome == "close_old"],
    close_new = if (length(closing)) min(closing),
    closed_by = if (length(closing)) old$edge_id[old$outcome == "close_new"][[which.min(closing)]],
    contest = old$edge_id[old$outcome == "contest"]
  )
}
