tiers <- c("agent", "user", "document", "human_verified")
tier_rank <- function(x) match(x, tiers)
# Who may displace whom. Users and documents share a rung, so between them the newer claim
# wins and a user's correction replaces older document text; agents never displace either.
authority <- function(x) tier_rank(x) - (x == "document")

# What a contradiction between a new and an existing fact means. Pure: the model says
# that two facts conflict, this decides which one gives way.
edge_outcome <- function(new_tier, old_tier, new_from, old_from, new_to = NA, old_to = NA,
                         same_episode = FALSE, new_pos = NA, old_pos = NA) {
  if (!is.na(old_to) && old_to <= new_from) return("none")
  if (!is.na(new_to) && new_to <= old_from) return("none")
  if (authority(new_tier) < authority(old_tier)) return("contest")
  if (new_from > old_from) return("close_old")
  if (new_from < old_from) return("close_new")
  # Same date, same source: the statement made later in the text stands.
  if (same_episode && !is.na(new_pos) && !is.na(old_pos) && new_pos != old_pos) {
    return(if (new_pos > old_pos) "close_old" else "close_new")
  }
  "contest"
}

# Retracted facts are candidates too, so restating one can be recognized.
candidate_edges <- function(g, relation, from_id, to_id, fact, vec) {
  cols <- "SELECT edge_id, relation, from_id, to_id, fact, valid_from, valid_to, source_tier, contested,
    expired_at IS NOT NULL AS expired, stance, NULL::INTEGER AS evidence_pos FROM myc_edges"
  # Exact repeats aren't subject to the limit below, however busy the entity is.
  exact <- DBI::dbGetQuery(g@con, paste(cols, "WHERE relation = ? AND from_id = ? AND to_id = ?
    AND trim(regexp_replace(lower(fact), '\\s+', ' ', 'g')) = ? ORDER BY expired, recorded_at DESC, edge_id"),
    params = list(relation, from_id, to_id, norm_name(fact)))
  near <- if (is.null(vec)) character() else vector_search(g, "edge", vec, 5)$object_id
  rest <- DBI::dbGetQuery(g@con, paste0(cols, "
    WHERE (from_id = ? AND relation = ?) OR (to_id = ? AND relation = ?) OR
      (from_id = ? AND to_id = ?) OR (from_id = ? AND to_id = ?) OR edge_id IN ", sql_ids(g@con, near), "
    ORDER BY expired, (from_id = ? AND to_id = ? AND relation = ?) DESC, recorded_at DESC, edge_id LIMIT 30"),
    params = list(from_id, relation, to_id, relation, from_id, to_id, to_id, from_id, from_id, to_id, relation))
  x <- rbind(exact, rest)
  as_tibble(x[!duplicated(x$edge_id), ])
}

# The episode's own earlier facts, found by the same rules as stored ones.
prior_facts <- function(prior, tier, index = seq_len(nrow(prior))) {
  tibble(
    edge_id = paste0("pending:", index, recycle0 = TRUE), relation = prior$relation,
    from_id = prior$from_id, to_id = prior$to_id, fact = prior$fact, valid_from = prior$valid_from,
    valid_to = prior$valid_to, source_tier = rep(tier, nrow(prior)), contested = rep(FALSE, nrow(prior)),
    expired = rep(FALSE, nrow(prior)), stance = prior$stance %||% rep("stated", nrow(prior)),
    evidence_pos = prior$evidence_pos %||% rep(NA_integer_, nrow(prior))
  )
}

related <- function(cand, f) {
  (cand$from_id == f$from_id & cand$relation == f$relation) | (cand$to_id == f$to_id & cand$relation == f$relation) |
    (cand$from_id == f$from_id & cand$to_id == f$to_id) | (cand$from_id == f$to_id & cand$to_id == f$from_id)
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
decide_fact <- function(g, f, tier, prior = prior_facts(f[0, ], tier)) {
  cand <- candidate_edges(g, f$relation, f$from_id, f$to_id, f$fact, f$vec[[1]])
  cand <- rbind(prior[related(prior, f), ], cand)
  # A fact that ended before this one starts can't be the same statement: it became true
  # again. A retracted one can: it was never true, whenever it is said.
  live <- cand$expired | is.na(cand$valid_to) | cand$valid_to > f$valid_from |
    (cand$valid_to == cand$valid_from & cand$valid_from == f$valid_from)
  same_pair <- cand$from_id == f$from_id & cand$to_id == f$to_id & cand$relation == f$relation
  support <- function(i) {
    i <- i[order(cand$expired[i])][[1]]
    list(support = cand$edge_id[[i]], old_tier = cand$source_tier[[i]], retracted = cand$expired[[i]])
  }
  # A proposal closes and contests nothing: it joins an open fact on the same pair, or stands alone.
  proposal <- cand$stance %in% "proposed"
  if (identical(f$stance, "proposed")) {
    same <- which(live & !cand$expired & same_pair)
    return(if (length(same)) support(same) else list())
  }
  # Open proposals this fact may settle: never a more trusted source's.
  open_prop <- proposal & live & !cand$expired & authority(tier) >= authority(cand$source_tier)
  one <- g@schema@relations[[f$relation]]@one_per
  anchor <- if (is.null(one)) rep(FALSE, nrow(cand)) else
    cand$relation == f$relation & (("to" %in% one & cand$to_id == f$to_id) | ("from" %in% one & cand$from_id == f$from_id))
  # A value held one at a time settles every other open proposal for that end, with no model call.
  rejected <- which(open_prop & anchor & !same_pair)
  # Stating a value the same day, without deciding it, doesn't answer a proposal for another:
  # chunks of one meeting can't be ordered, and mentions of the status quo are common.
  weak <- !identical(f$stance, "decided") & cand$valid_from >= f$valid_from
  settle <- function(d, adopt = integer(), reject = integer()) {
    d$adopt <- cand$edge_id[unique(adopt)]
    out <- setdiff(unique(c(rejected, reject)), adopt)
    d$reject <- cand$edge_id[out[!weak[out]]]
    d
  }
  adopted <- which(open_prop & same_pair)
  exact <- which(live & !proposal & same_pair & norm_name(cand$fact) == norm_name(f$fact))
  if (length(exact) > 0) return(settle(support(exact), adopted))
  # A relation that holds one value at a time: the same pair is the same fact, and any
  # other value for the same end conflicts, whatever the model says.
  forced <- integer()
  if (!is.null(one)) {
    open <- live & !cand$expired & !proposal & cand$relation == f$relation
    same <- which(open & same_pair)
    if (length(same) > 0) return(settle(support(same), adopted))
    forced <- which(open & anchor)
  }
  # Only proposals left, and a one-at-a-time relation has already settled them.
  if (nrow(cand) == 0 || all(proposal) && !is.null(one)) return(settle(list(), adopted))
  verdict <- judge_edge(g, f$fact, cand)
  verdict$contradicts <- union(verdict$contradicts, forced)
  # A duplicate must be about the same two entities; a duplicated proposal is adopted instead.
  dup <- verdict$duplicates[live[verdict$duplicates] & same_pair[verdict$duplicates] & !proposal[verdict$duplicates]]
  adopted <- union(adopted, verdict$duplicates[open_prop[verdict$duplicates]])
  reject <- verdict$contradicts[open_prop[verdict$contradicts]]
  if (length(dup) > 0) return(settle(support(dup), adopted, reject))
  old <- cand[setdiff(verdict$contradicts, which(cand$expired | proposal)), ]
  old$outcome <- purrr::map_chr(seq_len(nrow(old)), function(i) {
    edge_outcome(tier, old$source_tier[[i]], f$valid_from, old$valid_from[[i]], f$valid_to, old$valid_to[[i]],
      same_episode = startsWith(old$edge_id[[i]], "pending:"), new_pos = f$evidence_pos %||% NA, old_pos = old$evidence_pos[[i]])
  })
  # A fact naming something its text doesn't mention may be about the wrong entity: it
  # goes to review rather than ending anything.
  if (isFALSE(f$named)) old$outcome[old$outcome == "close_old"] <- "contest"
  closing <- old$valid_from[old$outcome == "close_new"]
  settle(list(
    close_old = old$edge_id[old$outcome == "close_old"],
    close_new = if (length(closing)) min(closing),
    closed_by = if (length(closing)) old$edge_id[old$outcome == "close_new"][[which.min(closing)]],
    contest = old$edge_id[old$outcome == "contest"]
  ), adopted, reject)
}
