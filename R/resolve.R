# Above resolve_low, a model confirms the match. Matching on the embedding alone is off
# by default: in the eval, different names scored higher (0.96) than true aliases (0.94).
# Set the mycelium.resolve_high option to opt back in.
resolve_low <- function() getOption("mycelium.resolve_low", 0.75)
resolve_high <- function() getOption("mycelium.resolve_high", Inf)

# shortcut: names new in the same episode aren't compared with each other, add if evals show duplicates
resolve_entities <- function(g, entities, content, tier) {
  vecs <- embed_text(g, entities$name)
  res <- purrr::list_rbind(purrr::map(seq_len(nrow(entities)), function(i) {
    resolve_one(g, entities$type[[i]], entities$name[[i]], vecs[i, ], content, tier)
  }))
  # An agent's guess that two names are one entity waits for a person.
  guess <- tier == "agent" & res$method %in% c("embedding", "llm")
  entities$proposed <- ifelse(guess, res$entity_id, NA_character_)
  entities$proposed_by <- ifelse(guess, res$method, NA_character_)
  res$entity_id[guess] <- purrr::map_chr(which(guess), \(i) new_id("ent"))
  res$method[guess] <- "new"
  entities$entity_id <- res$entity_id
  entities$method <- res$method
  entities$score <- res$score
  entities$vec <- purrr::map(seq_len(nrow(entities)), \(i) vecs[i, ])
  entities
}

# Whether alias `a` may steer how an episode of this tier is resolved: a person set it,
# or it comes from a source at least as trusted.
sql_trusted <- function(tier, a = "a") {
  rank <- min(tier_rank(tier), 3)
  if (rank == 1) return("TRUE")
  paste0("(", a, ".method = 'human' OR EXISTS (SELECT 1 FROM myc_episodes tp WHERE tp.episode_id = ", a,
    ".episode_id AND ", sql_rank("tp.source_type"), " >= ", rank, "))")
}

# One trusted name per entity, the display name when that is trusted.
trusted_names <- function(g, tier, ids = NULL) {
  as_tibble(DBI::dbGetQuery(g@con, paste("
    SELECT e.entity_id, e.type, a.alias AS name FROM myc_entities e JOIN myc_aliases a USING (entity_id)
    WHERE e.merged_into IS NULL AND", sql_trusted(tier), if (!is.null(ids)) paste("AND e.entity_id IN", sql_ids(g@con, ids)), "
    QUALIFY row_number() OVER (PARTITION BY e.entity_id
      ORDER BY (a.alias = e.name) DESC, (a.alias_norm = e.name_norm) DESC, a.alias) = 1
    ORDER BY e.entity_id")))
}

resolve_one <- function(g, type, name, vec, content, tier) {
  hit <- function(id, method, score = NA_real_) tibble(entity_id = id, method = method, score = score)
  norm <- norm_name(name)

  exact <- DBI::dbGetQuery(g@con, paste0("
    SELECT e.entity_id, EXISTS (SELECT 1 FROM myc_aliases a WHERE a.entity_id = e.entity_id
      AND a.alias_norm = e.name_norm AND ", sql_trusted(tier), ") AS trusted
    FROM myc_entities e WHERE type = ? AND name_norm = ? AND merged_into IS NULL
    ORDER BY trusted DESC, created_at, entity_id LIMIT 1"), params = list(type, norm))
  if (any(exact$trusted)) return(hit(exact$entity_id, "exact"))

  alias <- DBI::dbGetQuery(g@con, paste("
    SELECT DISTINCT entity_id FROM myc_aliases a JOIN myc_entities e USING (entity_id)
    WHERE e.type = ? AND a.alias_norm = ? AND e.merged_into IS NULL
      AND", sql_trusted(tier), "ORDER BY entity_id"), params = list(type, norm))$entity_id
  if (length(alias) == 1) return(hit(alias, "alias"))

  cand <- if (is.null(vec)) name_candidates(g, type, name, 5, tier) else vector_search(g, "entity", vec, 20, tier)
  rows <- trusted_names(g, tier, cand$object_id)
  rows <- rows[rows$type == type, ]
  rows$score <- cand$score[match(rows$entity_id, cand$object_id)]
  rows <- rows[rows$score >= resolve_low(), ]
  rows <- utils::head(rows[order(-rows$score), ], 3)

  # Short single-token names look alike to embeddings, and name similarity alone never decides.
  short <- nchar(norm) < 6 && !grepl(" ", norm)
  if (nrow(rows) > 0 && !is.null(vec) && !short && rows$score[[1]] >= resolve_high()) {
    return(hit(rows$entity_id[[1]], "embedding", rows$score[[1]]))
  }
  same <- purrr::detect_index(seq_len(nrow(rows)), function(i) {
    ans <- llm_judge(g@chat, "resolve-entity",
      ellmer::type_object(same = ellmer::type_boolean("TRUE only if both names are the same entity")),
      type = type, name = name, text = substr(content, 1, 1000),
      candidate = rows$name[[i]], about = entity_about(g, rows$entity_id[[i]], tier)
    )
    isTRUE(ans$same)
  })
  if (same > 0) return(hit(rows$entity_id[[same]], "llm", rows$score[[same]]))
  # Last, so a name an agent used first can't pull a document away from a trusted entity.
  if (nrow(exact)) return(hit(exact$entity_id, "exact"))
  hit(new_id("ent"), "new")
}

entity_about <- function(g, id, tier) {
  facts <- DBI::dbGetQuery(g@con, paste("
    SELECT fact FROM myc_edges WHERE (from_id = ? OR to_id = ?) AND expired_at IS NULL
      AND", sql_rank("source_tier"), ">=", min(tier_rank(tier), 3), "ORDER BY recorded_at DESC LIMIT 3"), params = list(id, id))$fact
  if (length(facts) == 0) "(nothing yet)" else paste(facts, collapse = " ")
}
