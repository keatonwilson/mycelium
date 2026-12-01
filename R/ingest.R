#' Add a memory
#'
#' Extracts facts from one piece of text and writes them to the graph now. Makes
#' several model calls, so it takes a few seconds.
#'
#' When an agent's text names something similar to a known entity, a separate entity is
#' created and the merge is proposed in [myc_review_queue()]. Until then its facts aren't
#' compared with the other entity's, and approving the merge doesn't compare them later.
#'
#' @param g A [myc_graph()] with a `chat`.
#' @param content Text to remember.
#' @param time When it was true or said. A date means the start of that day, UTC.
#' @param source Label for where it came from. Two episodes with the same source
#'   don't count as independent support.
#' @param source_type Who asserted it. Documents only enter through [myc_compile()].
#' @param kind What sort of text this is.
#' @param actor Who is adding it, see [myc_actor()].
#' @returns Invisibly, counts of what changed.
#' @export
myc_add_episode <- function(g, content, time = Sys.time(), source = "memory",
                            source_type = c("user", "agent"), kind = c("text", "message", "json"),
                            actor = myc_actor()) {
  source_type <- arg_match(source_type)
  kind <- arg_match(kind)
  actor <- myc_actor(actor)
  if (!is_string(content) || !nzchar(trimws(content))) {
    myc_abort("{.arg content} must be a non-empty string.", "episode")
  }
  ep <- new_episode(g, kind, content, source, source_type, actor, as_utc(time), "supplied")
  raw <- llm_extract(g@chat, extraction_prompt(g, ep), extraction_type(g@schema))[[1]]
  res <- ingest_episode(g, ep, raw)
  if (!is.null(res$error)) {
    if (inherits(res$error, "mycelium_error_chat")) cnd_signal(res$error)
    myc_abort("Adding the episode failed; nothing was written but a failed episode.", "episode", parent = res$error)
  }
  invisible(new_summary(list(res$result)))
}

#' Compile a ragnar store into the graph
#'
#' Extracts facts from chunks not seen before. Running it again only processes new
#' or changed text, and retries chunks that failed. Facts whose source has left the
#' store keep their history but lose that support.
#'
#' @param g A [myc_graph()] with a `chat`.
#' @param time `NULL`, or a function given a tibble of chunks (`source`, `context`,
#'   `text`) that returns one date per row. `NA` falls back to the current time.
#' @param limit Most chunks to process.
#' @param dry_run Return the number of extraction calls and estimated input tokens
#'   without calling the model or writing. Resolution calls aren't included.
#' @param max_active Simultaneous requests.
#' @returns Invisibly, counts of what changed.
#' @export
myc_compile <- function(g, time = NULL, limit = Inf, dry_run = FALSE, max_active = 10) {
  chunks <- store_chunks(g@store)
  seen <- DBI::dbGetQuery(g@con, "
    SELECT content_hash FROM myc_episodes WHERE kind = 'chunk' AND status <> 'failed'")$content_hash
  todo <- utils::head(chunks[!chunks$content_hash %in% seen, ], limit)
  if (dry_run) {
    overhead <- nchar(render_prompt("extract", text = "", context = "", source = "", time = "",
      schema = schema_text(g@schema), known = ""))
    return(tibble(calls = nrow(todo), est_input_tokens = ceiling(sum(nchar(todo$text) + overhead) / 4)))
  }
  sync_orphans(g, chunks$content_hash)
  if (nrow(todo) == 0) return(invisible(new_summary(list())))

  now <- now_utc()
  when <- rep(now, nrow(todo))
  basis <- rep("ingestion", nrow(todo))
  if (!is.null(time)) {
    given <- time(todo[c("source", "context", "text")])
    if (length(given) != nrow(todo)) {
      myc_abort("{.arg time} must return one value per chunk.", "time")
    }
    ok <- !is.na(given)
    if (any(ok)) when[ok] <- as_utc(given[ok])
    basis[ok] <- "document"
  }
  eps <- purrr::map(seq_len(nrow(todo)), function(i) {
    new_episode(g, "chunk", todo$text[[i]], todo$source[[i]], "document", "compile", when[[i]], basis[[i]],
      context = todo$context[[i]], chunk_ref = todo$chunk_ref[[i]], content_hash = todo$content_hash[[i]])
  })
  # Waves, so that names found in one wave are offered to the next.
  waves <- split(eps, (seq_along(eps) - 1) %/% 20)
  type <- extraction_type(g@schema)
  results <- purrr::list_flatten(unname(purrr::map(waves, function(wave) {
    raw <- llm_extract(g@chat, purrr::map_chr(wave, \(ep) extraction_prompt(g, ep)), type, max_active = max_active)
    purrr::map2(wave, raw, \(ep, r) ingest_episode(g, ep, r))
  }, .progress = length(waves) > 1)))
  errors <- purrr::compact(purrr::map(results, "error"))
  if (length(errors) > 0) {
    cli::cli_warn(c(
      "{length(errors)} of {length(results)} chunk{?s} failed and will be retried next time.",
      x = "First error: {conditionMessage(errors[[1]])}"
    ))
  }
  invisible(new_summary(purrr::map(results, "result"), length(errors)))
}

sync_orphans <- function(g, hashes) {
  live <- sql_ids(g@con, hashes)
  DBI::dbWithTransaction(g@con, {
    DBI::dbExecute(g@con, paste("UPDATE myc_episodes SET status = 'extracted' WHERE kind = 'chunk' AND status = 'orphaned' AND content_hash IN", live))
    gone <- if (length(hashes)) paste("AND content_hash NOT IN", live) else ""
    DBI::dbExecute(g@con, paste("UPDATE myc_episodes SET status = 'orphaned' WHERE kind = 'chunk' AND status = 'extracted'", gone))
  })
}

new_episode <- function(g, kind, content, source, source_type, actor, time, basis,
                        context = NA_character_, chunk_ref = NA_character_, content_hash = NULL) {
  tibble(
    episode_id = new_id("epi"), kind = kind, content = content, context = context,
    content_hash = content_hash %||% chunk_hash(source, context, content),
    source = source, source_type = source_type, actor = actor, chunk_ref = chunk_ref,
    episode_time = time, time_basis = basis, ontology_hash = schema_hash(g@schema),
    ingested_at = now_utc(), status = "extracted", error = NA_character_
  )
}

# Everything slow or fallible happens in plan_episode(); the transaction only writes.
ingest_episode <- function(g, ep, raw) {
  res <- purrr::safely(function() commit_episode(g, ep, plan_episode(g, ep, raw)))()
  if (!is.null(res$error) && !inherits(res$error, "mycelium_error_chat")) {
    ep$status <- "failed"
    ep$error <- paste(c(conditionMessage(res$error), conditionMessage(res$error$parent %||% simpleCondition(""))), collapse = " ")
    write_episode(g@con, ep)
  }
  res
}

plan_episode <- function(g, ep, raw) {
  x <- parse_extraction(raw, g@schema, ep$content, ep$episode_time)
  if (nrow(x$entities) == 0) return(list(entities = x$entities, facts = x$facts, decisions = list()))
  entities <- resolve_entities(g, x$entities, ep$content, ep$source_type)
  facts <- x$facts
  id_of <- function(type, name) entities$entity_id[match(paste(type, norm_name(name)), paste(entities$type, entities$norm))]
  facts$from_id <- id_of(facts$from_type, facts$from)
  facts$to_id <- id_of(facts$to_type, facts$to)
  vecs <- embed_text(g, facts$fact)
  facts$vec <- purrr::map(seq_len(nrow(facts)), \(i) vecs[i, ])
  decisions <- purrr::map(seq_len(nrow(facts)), \(i) decide_fact(g, facts[i, ], ep$source_type))
  list(entities = entities, facts = facts, decisions = decisions)
}

# DBI::dbWithTransaction() hides the original error, so manage it here.
with_txn <- function(con, code) {
  DBI::dbBegin(con)
  done <- FALSE
  on.exit(if (!done) DBI::dbRollback(con))
  out <- force(code)
  DBI::dbCommit(con)
  done <- TRUE
  out
}

commit_episode <- function(g, ep, plan) {
  con <- g@con
  now <- now_utc()
  with_txn(con, {
    write_episode(con, ep)
    purrr::walk(seq_len(nrow(plan$entities)), \(i) write_entity(con, plan$entities[i, ], ep, now))
    counts <- purrr::map(seq_along(plan$decisions), \(i) write_fact(con, plan$facts[i, ], plan$decisions[[i]], ep, now))
    if (length(counts)) meta_set(con, "fts_dirty", TRUE)
    total <- function(nm) sum(purrr::map_int(counts, \(x) x[[nm]]))
    list(
      episodes = 1L, created = sum(plan$entities$method == "new"),
      merged = sum(plan$entities$method %in% c("embedding", "llm")),
      added = total("added"), closed = total("closed"), contested = total("contested")
    )
  })
}

write_episode <- function(con, ep) {
  DBI::dbExecute(con, "DELETE FROM myc_episodes WHERE content_hash = ? AND status = 'failed'", params = list(ep$content_hash))
  DBI::dbAppendTable(con, "myc_episodes", as.data.frame(ep))
}

write_entity <- function(con, e, ep, now) {
  if (e$method == "new") {
    DBI::dbExecute(con, "INSERT INTO myc_entities VALUES (?, ?, ?, ?, NULL, NULL, ?, ?)",
      params = list(e$entity_id, e$type, e$name, e$norm, now, now))
    if (!is.null(e$vec[[1]])) write_embedding(con, "entity", e$entity_id, e$name, e$vec[[1]])
  }
  if (!is.na(e$attributes)) {
    purrr::iwalk(from_json(e$attributes), \(value, key) write_claim(con, e, key, to_json(value), ep, now))
  }
  DBI::dbExecute(con, "INSERT INTO myc_aliases VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
    params = list(e$name, e$norm, e$entity_id, ep$episode_id, e$method, e$score))
  if ("proposed" %in% names(e) && !is.na(e$proposed)) {
    into <- DBI::dbGetQuery(con, "SELECT name FROM myc_entities WHERE entity_id = ?", params = list(e$proposed))$name
    ids <- c(e$proposed, e$entity_id)
    write_action(con, "merge", "entity", ids, list(args = list(entity_ids = as.list(ids))), ep$actor,
      paste0(e$name, " -> ", into, " (", e$proposed_by, ")"), "proposed")
  }
}

write_fact <- function(con, f, decision, ep, now) {
  if (!is.null(decision$support)) {
    write_support(con, decision$support, f, ep)
    if (tier_rank(ep$source_type) > tier_rank(decision$old_tier)) {
      DBI::dbExecute(con, "UPDATE myc_edges SET source_tier = ? WHERE edge_id = ?", params = list(ep$source_type, decision$support))
    }
    return(list(added = 0L, closed = 0L, contested = 0L))
  }
  id <- new_id("edg")
  valid_to <- f$valid_to
  if (!is.null(decision$close_new) && (is.na(valid_to) || decision$close_new < valid_to)) valid_to <- decision$close_new
  contested <- length(decision$contest) > 0
  DBI::dbExecute(con, "INSERT INTO myc_edges VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?)",
    params = list(id, f$relation, f$from_id, f$to_id, f$fact, f$attributes, f$valid_from, valid_to, now,
      if (is.na(valid_to)) as.POSIXct(NA) else now, decision$closed_by %||% NA_character_,
      ep$episode_id, ep$source_type, contested))
  if (!is.null(f$vec[[1]])) write_embedding(con, "edge", id, f$fact, f$vec[[1]])
  write_support(con, id, f, ep)
  purrr::walk(decision$close_old, \(old) close_edge(con, old, f$valid_from, id, now))
  purrr::walk(decision$contest, function(old) {
    # A less trusted claim is flagged and queued, and never changes a more trusted one.
    old_tier <- DBI::dbGetQuery(con, "SELECT source_tier FROM myc_edges WHERE edge_id = ?", params = list(old))$source_tier
    if (tier_rank(old_tier) <= tier_rank(ep$source_type)) {
      DBI::dbExecute(con, "UPDATE myc_edges SET contested = TRUE WHERE edge_id = ?", params = list(old))
    }
    write_action(con, "supersede", "edge", c(id, old), list(new = id, old = old), ep$actor,
      "Contradicts a fact it isn't trusted enough, or recent enough, to replace.", "proposed")
  })
  list(added = 1L, closed = length(decision$close_old), contested = length(decision$contest))
}

write_support <- function(con, edge_id, f, ep) {
  DBI::dbExecute(con, "INSERT INTO myc_edge_support VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
    params = list(edge_id, ep$episode_id, f$evidence, f$grounded, f$from, f$to))
}

close_edge <- function(con, id, at, by, now) {
  DBI::dbExecute(con, "UPDATE myc_edges SET valid_to = ?, closed_at = ?, invalidated_by = ? WHERE edge_id = ?",
    params = list(at, now, by, id))
}

write_action <- function(con, action, target_type, ids, payload, actor, reason, state) {
  id <- new_id("act")
  now <- now_utc()
  applied <- state == "applied"
  DBI::dbExecute(con, "INSERT INTO myc_curation_log VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    params = list(id, action, target_type, to_json(as.list(ids)), to_json(payload), actor, reason %||% NA_character_,
      state, now, if (applied) now else as.POSIXct(NA), if (applied) actor else NA_character_))
  id
}

new_summary <- function(results, failed = 0L) {
  results <- purrr::compact(results)
  keys <- c("episodes", "created", "merged", "added", "closed", "contested")
  out <- purrr::map(set_names(keys), \(k) sum(purrr::map_int(results, k)))
  structure(c(out, failed = failed), class = "myc_summary")
}
