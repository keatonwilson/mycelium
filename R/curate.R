#' Who is acting
#'
#' Every change records an actor. The default is the `mycelium.actor` option, or
#' the system user.
#'
#' @param actor `"human:<name>"` or `"agent:<name>"`.
#' @returns The actor string.
#' @export
#' @examples
#' myc_actor("human:ana")
myc_actor <- function(actor = NULL) {
  actor <- actor %||% getOption("mycelium.actor") %||% paste0("human:", Sys.info()[["user"]])
  if (!is_string(actor) || !grepl("^(human|agent):.+", actor)) {
    myc_abort("{.arg actor} must look like {.val human:name} or {.val agent:name}.", "actor")
  }
  actor
}

curation_verbs <- c("confirm", "retract", "correct", "merge", "split", "annotate")

#' What agents may do without review
#'
#' Agent calls outside the policy become proposals for a person to decide.
#'
#' @param agent_apply Curation verbs agents may apply directly.
#' @param g A [myc_graph()].
#' @param policy A `myc_policy()`.
#' @param actor Must be human.
#' @returns `myc_policy()` returns a policy; `myc_set_policy()` returns `g` invisibly.
#' @export
#' @examples
#' myc_policy(agent_apply = c("annotate", "confirm"))
myc_policy <- function(agent_apply = "annotate") {
  bad <- setdiff(agent_apply, curation_verbs)
  if (length(bad) > 0) myc_abort("Unknown curation verb{?s} {.val {bad}}.", "policy")
  structure(list(agent_apply = as.character(agent_apply)), class = "myc_policy")
}

#' @rdname myc_policy
#' @export
myc_set_policy <- function(g, policy, actor = myc_actor()) {
  require_human(actor)
  if (!inherits(policy, "myc_policy")) myc_abort("{.arg policy} must come from {.fn myc_policy}.", "policy")
  meta_set(g@con, "policy", list(agent_apply = as.list(policy$agent_apply)))
  invisible(g)
}

is_human <- function(actor) startsWith(myc_actor(actor), "human:")

require_human <- function(actor, call = caller_env()) {
  if (!is_human(actor)) myc_abort("Only a human actor can do this.", "policy", call = call)
}

may_apply <- function(g, action, actor) {
  allowed <- unlist(meta_get(g@con, "policy")$agent_apply %||% myc_policy()$agent_apply)
  is_human(actor) || action %in% allowed
}

#' Curate facts and entities
#'
#' Every change is logged and can be undone. Agents are limited by [myc_policy()]:
#' anything beyond it becomes a proposal.
#'
#' * `myc_confirm()` marks a fact or an attribute claim human-verified. An agent's confirmation is only logged.
#' * `myc_retract()` says a fact or an attribute claim was never true. It disappears from every `as_of`, but
#'   stays in [myc_history()].
#' * `myc_correct()` retracts a fact and records its replacement.
#' * `myc_merge()` combines entities; the first id survives.
#' * `myc_split()` moves the facts recorded under some names to a new entity.
#' * `myc_annotate()` attaches a note.
#' * `myc_propose()` queues any of these for review.
#'
#' @param g A [myc_graph()].
#' @param fact_id,entity_id,entity_ids,id Ids of the facts or entities to change.
#' @param reason Why, kept in the log.
#' @param actor Who is acting, see [myc_actor()].
#' @param new_fact The corrected sentence.
#' @param valid_from When the corrected fact became true. Defaults to the original's.
#' @param to Name of a different entity the corrected fact points to. Created if new.
#' @param mentions Names, as written in the sources, that belong to the new entity.
#' @param new_name Name of the new entity.
#' @param note Text of the note.
#' @param action The verb to propose.
#' @param ... Arguments for that verb.
#' @returns The id of the logged action, invisibly.
#' @export
myc_confirm <- function(g, fact_id, reason = NULL, actor = myc_actor()) {
  apply_or_propose(g, "confirm", list(fact_id = fact_id), reason, actor)
}

#' @rdname myc_confirm
#' @export
myc_retract <- function(g, fact_id, reason, actor = myc_actor()) {
  apply_or_propose(g, "retract", list(fact_id = fact_id), reason, actor)
}

#' @rdname myc_confirm
#' @export
myc_correct <- function(g, fact_id, new_fact, reason = NULL, valid_from = NULL, to = NULL, actor = myc_actor()) {
  if (!is.null(valid_from)) valid_from <- format(as_utc(valid_from), "%Y-%m-%d %H:%M:%S")
  apply_or_propose(g, "correct", list(fact_id = fact_id, new_fact = new_fact, valid_from = valid_from, to = to), reason, actor)
}

#' @rdname myc_confirm
#' @export
myc_merge <- function(g, entity_ids, reason = NULL, actor = myc_actor()) {
  apply_or_propose(g, "merge", list(entity_ids = as.list(unique(unlist(entity_ids)))), reason, actor)
}

#' @rdname myc_confirm
#' @export
myc_split <- function(g, entity_id, mentions, new_name, reason = NULL, actor = myc_actor()) {
  apply_or_propose(g, "split", list(entity_id = entity_id, mentions = as.list(mentions), new_name = new_name), reason, actor)
}

#' @rdname myc_confirm
#' @export
myc_annotate <- function(g, id, note, actor = myc_actor()) {
  apply_or_propose(g, "annotate", list(id = id, note = note), note, actor)
}

#' @rdname myc_confirm
#' @export
myc_propose <- function(g, action, ..., reason = NULL, actor = myc_actor()) {
  action <- arg_match0(action, curation_verbs)
  verb <- switch(action, confirm = myc_confirm, retract = myc_retract, correct = myc_correct,
    merge = myc_merge, split = myc_split, annotate = myc_annotate)
  args <- list(g, ..., actor = actor)
  if (action != "annotate") args["reason"] <- list(reason)
  local_bindings(force_propose = TRUE, .env = the)
  invisible(suppressMessages(inject(verb(!!!args))))
}

targets_of <- function(action, args) {
  ids <- switch(action, merge = args$entity_ids, split = args$entity_id, annotate = args$id,
    supersede = list(args$new, args$old), args$fact_id)
  ids <- as.character(unlist(ids))
  kind <- if (length(ids) == 0) "edge" else substr(ids[[1]], 1, 4)
  list(type = switch(kind, ent_ = "entity", att_ = "attribute", "edge"), ids = ids)
}

check_targets <- function(g, action, args, call = caller_env()) {
  target <- targets_of(action, args)
  if (length(target$ids) == 0) myc_abort("No target given.", "target", call = call)
  # Notes may go on retracted facts and values, which is how a restatement is dismissed.
  open <- if (action == "annotate") "TRUE" else "expired_at IS NULL"
  live <- if (target$type == "attribute") {
    DBI::dbGetQuery(g@con, paste("SELECT attribute_id AS id, key AS type FROM myc_attributes WHERE", open, "AND attribute_id IN", sql_ids(g@con, target$ids)))
  } else if (target$type == "entity") {
    DBI::dbGetQuery(g@con, paste("SELECT entity_id AS id, type FROM myc_entities WHERE merged_into IS NULL AND entity_id IN", sql_ids(g@con, target$ids)))
  } else {
    DBI::dbGetQuery(g@con, paste("SELECT edge_id AS id, relation AS type FROM myc_edges WHERE", open, "AND edge_id IN", sql_ids(g@con, target$ids)))
  }
  missing <- setdiff(target$ids, live$id)
  if (length(missing) > 0) {
    myc_abort("{.val {missing}} doesn't exist, or has since been retracted or merged.", "target", call = call)
  }
  wants <- switch(action, merge = , split = "entity", annotate = target$type, confirm = , retract = c("edge", "attribute"), "edge")
  if (!target$type %in% wants) myc_abort("{.val {action}} needs {wants} ids.", "target", call = call)
  if (action == "merge" && (length(target$ids) < 2 || length(unique(live$type)) > 1)) {
    myc_abort("Merging needs at least two entities of the same type.", "target", call = call)
  }
  if (action == "split" && length(split_edges(g, args)$all) == 0) {
    myc_abort("No facts were recorded under {.val {unlist(args$mentions)}}.", "target", call = call)
  }
  if (action == "correct" && (!is_string(args$new_fact) || !nzchar(trimws(args$new_fact)))) {
    myc_abort("{.arg new_fact} must be a non-empty string.", "target", call = call)
  }
  target
}

apply_or_propose <- function(g, action, args, reason, actor, call = caller_env()) {
  actor <- myc_actor(actor)
  target <- check_targets(g, action, args, call = call)
  if (!the$force_propose && may_apply(g, action, actor)) {
    return(invisible(apply_action(g, action, args, actor, reason)))
  }
  id <- write_action(g@con, action, target$type, target$ids, list(args = args), actor, reason, "proposed")
  cli::cli_inform("{.val {action}} proposed as {.val {id}}; a person needs to approve it.")
  invisible(id)
}

# Applies a verb, recording the rows it touched so it can be undone exactly.
apply_action <- function(g, action, args, actor, reason, proposal = NULL) {
  con <- g@con
  now <- now_utc()
  # Embedding may call out, so it happens before the transaction.
  text <- c(fact = args$new_fact, to = args$to, name = args$new_name)
  m <- embed_text(g, unname(text))
  vec <- if (is.null(m)) list() else purrr::map(set_names(seq_along(text), names(text)), \(i) m[i, ])
  scope <- scope_of(g, action, args)
  with_txn(con, {
    before <- capture(con, scope)
    created <- switch(action,
      confirm = apply_confirm(con, args, actor),
      retract = apply_retract(con, args, now, actor = actor),
      correct = apply_correct(g, args, actor, vec, now),
      merge = apply_merge(con, args, actor, now),
      split = apply_split(g, args, actor, vec, now),
      supersede = apply_supersede(con, args, proposal, now),
      annotate = list()
    )
    scope <- purrr::map(set_names(names(scope)), \(k) unique(c(scope[[k]], created[[k]])))
    payload <- list(args = args, scope = purrr::map(scope, as.list), before = before, after = hash(capture(con, scope, hashable = TRUE)))
    target <- targets_of(action, args)
    if (target$type == "edge" && action != "annotate") meta_set(con, "fts_dirty", TRUE)
    if (is.null(proposal)) {
      write_action(con, action, target$type, target$ids, payload, actor, reason, "applied")
    } else {
      DBI::dbExecute(con, "UPDATE myc_curation_log SET payload = ?, state = 'applied', decided_at = ?, decided_by = ?, reason = coalesce(?, reason) WHERE action_id = ?",
        params = list(to_json(payload), now, actor, reason %||% NA_character_, proposal))
      proposal
    }
  })
}

scope_of <- function(g, action, args) {
  none <- list(edges = character(), entities = character(), episodes = character(), attributes = character(), actions = character())
  touching <- function(ids) {
    ids <- sql_ids(g@con, ids)
    DBI::dbGetQuery(g@con, paste("SELECT edge_id FROM myc_edges WHERE from_id IN", ids, "OR to_id IN", ids))$edge_id
  }
  target <- targets_of(action, args)
  ids <- target$ids
  if (target$type == "attribute" && action != "annotate") return(utils::modifyList(none, list(attributes = ids)))
  switch(action,
    merge = utils::modifyList(none, list(edges = touching(ids), entities = ids)),
    split = utils::modifyList(none, list(edges = split_edges(g, args)$all, entities = ids)),
    annotate = none,
    retract = , correct = {
      fx <- retract_plan(g@con, ids)
      utils::modifyList(none, list(edges = unique(c(ids, fx$edges)), actions = fx$actions))
    },
    utils::modifyList(none, list(edges = ids))
  )
}

# What retracting a fact touches: the facts it closed, the proposals it is part of and
# their other sides, and facts that may contradict a fact it reopens.
retract_plan <- function(con, ids) {
  ids <- sql_ids(con, ids)
  closed <- DBI::dbGetQuery(con, paste("SELECT * FROM myc_edges WHERE expired_at IS NULL AND valid_to IS NOT NULL
    AND invalidated_by IN", ids))
  rivals <- DBI::dbGetQuery(con, paste("SELECT c.edge_id AS reopened, r.edge_id AS rival FROM myc_edges c JOIN myc_edges r
    ON r.relation = c.relation AND r.from_id = c.from_id AND r.edge_id <> c.edge_id
    WHERE c.edge_id IN", sql_ids(con, closed$edge_id), "AND r.edge_id NOT IN", ids, "AND r.expired_at IS NULL
      AND r.valid_from > c.valid_from AND (c.own_valid_to IS NULL OR r.valid_from < c.own_valid_to)
    QUALIFY row_number() OVER (PARTITION BY c.edge_id ORDER BY r.valid_from, r.edge_id) = 1
    ORDER BY c.edge_id"))
  props <- DBI::dbGetQuery(con, paste("SELECT action_id, json_extract_string(payload, '$.new') AS new,
    json_extract_string(payload, '$.old') AS old FROM myc_curation_log WHERE action = 'supersede' AND state = 'proposed'
    AND (json_extract_string(payload, '$.new') IN", ids, "OR json_extract_string(payload, '$.old') IN", ids, ")"))
  list(closed = closed, rivals = rivals, props = props,
    edges = unique(c(closed$edge_id, rivals$rival, props$new, props$old)), actions = props$action_id)
}

scope_tables <- function(con, scope) {
  edges <- sql_ids(con, scope$edges)
  entities <- sql_ids(con, scope$entities)
  list(
    myc_edges = paste("edge_id IN", edges),
    myc_edge_support = paste("edge_id IN", edges),
    myc_entities = paste("entity_id IN", entities),
    myc_aliases = paste("entity_id IN", entities),
    myc_attributes = paste("entity_id IN", entities, "OR attribute_id IN", sql_ids(con, scope$attributes)),
    myc_episodes = paste("episode_id IN", sql_ids(con, scope$episodes)),
    myc_embeddings = paste("object_id IN", sql_ids(con, c(scope$edges, scope$entities))),
    myc_curation_log = paste("action_id IN", sql_ids(con, scope$actions))
  )
}

capture <- function(con, scope, hashable = FALSE) {
  scope$actions <- scope$actions %||% character()
  where <- scope_tables(con, scope)
  # The log isn't hashed: decisions on proposals are themselves logged and undoable,
  # and their effects show up in the hashed tables.
  if (hashable) where$myc_embeddings <- where$myc_curation_log <- NULL
  purrr::imap(where, \(w, t) as.list(rows_to_json(con, t, w)))
}

apply_confirm <- function(con, args, actor) {
  if (is_human(actor)) {
    purrr::walk(c("myc_edges", "myc_attributes"), function(table) {
      DBI::dbExecute(con, paste("UPDATE", table, "SET source_tier = 'human_verified' WHERE", id_column(table), "= ?"), params = list(args$fact_id))
    })
    # A person has settled it; any open proposals stay for them to decide.
    DBI::dbExecute(con, "UPDATE myc_edges SET contested = FALSE WHERE edge_id = ?", params = list(args$fact_id))
  }
  list()
}

id_column <- function(table) switch(table, myc_edges = "edge_id", myc_attributes = "attribute_id")

# A correction (`by` set) keeps closed what the original closed, now by the replacement.
# A plain retraction reopens it, unless a later fact of the same kind exists, in which
# case the reopened fact is contested and the question goes to review.
apply_retract <- function(con, args, now, by = NA_character_, actor) {
  id <- args$fact_id
  fx <- retract_plan(con, id)
  DBI::dbExecute(con, "UPDATE myc_attributes SET expired_at = ? WHERE attribute_id = ?", params = list(now, id))
  DBI::dbExecute(con, "UPDATE myc_edges SET expired_at = ?, invalidated_by = coalesce(?, invalidated_by) WHERE edge_id = ?",
    params = list(now, by, id))
  purrr::walk(fx$actions, \(a) decide_log(con, a, "rejected", actor, "Its fact was retracted.", now))
  clear_contest(con, setdiff(fx$edges, id), "")
  created <- character()
  if (!is.na(by)) {
    DBI::dbExecute(con, "UPDATE myc_edges SET invalidated_by = ? WHERE invalidated_by = ? AND edge_id <> ?", params = list(by, id, by))
  } else {
    DBI::dbExecute(con, paste("UPDATE myc_edges SET valid_to = own_valid_to, closed_at = NULL, invalidated_by = NULL WHERE edge_id IN",
      sql_ids(con, fx$closed$edge_id)))
    created <- purrr::map_chr(seq_len(nrow(fx$rivals)), function(i) {
      contest(con, fx$rivals$rival[[i]], fx$rivals$reopened[[i]], actor,
        "Reopened after the fact that closed it was retracted; this later fact may replace it.")
    })
  }
  list(actions = created)
}

apply_correct <- function(g, args, actor, vec, now) {
  con <- g@con
  old <- DBI::dbGetQuery(con, "SELECT * FROM myc_edges WHERE edge_id = ?", params = list(args$fact_id))
  names_of <- function(id) DBI::dbGetQuery(con, "SELECT name FROM myc_entities WHERE entity_id = ?", params = list(id))$name
  ep <- new_episode(g, "text", args$new_fact, "curation", if (is_human(actor)) "user" else "agent", actor, now, "supplied")
  write_episode(con, ep)
  created <- list(episodes = ep$episode_id)
  to_id <- old$to_id
  if (!is.null(args$to)) {
    type <- g@schema@relations[[old$relation]]@to
    to_id <- tryCatch(find_entity(g, args$to, type), mycelium_error_entity = function(e) {
      if (!grepl("^No entity", conditionMessage(e))) cnd_signal(e)
      NULL
    })
    if (is.null(to_id)) {
      to_id <- new_id("ent")
      created$entities <- to_id
      write_entity(con, tibble(type = type[[1]], name = args$to, norm = norm_name(args$to), attributes = NA_character_,
        entity_id = to_id, method = "new", score = NA_real_, vec = list(vec$to)), ep, now)
      if (is_human(actor)) DBI::dbExecute(con, "UPDATE myc_aliases SET method = 'human' WHERE entity_id = ?", params = list(to_id))
    }
  }
  id <- new_id("edg")
  created$edges <- id
  tier <- if (is_human(actor)) "human_verified" else "agent"
  from <- if (is.null(args$valid_from)) old$valid_from else as_utc(args$valid_from)
  DBI::dbExecute(con, "INSERT INTO myc_edges VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, NULL, ?, ?, FALSE, ?)",
    params = list(id, old$relation, old$from_id, to_id, args$new_fact, old$attributes, from, old$valid_to, now, ep$episode_id, tier, old$own_valid_to))
  if (!is.null(vec$fact)) write_embedding(con, "edge", id, args$new_fact, vec$fact)
  write_support(con, id, list(evidence = NA_character_, grounded = FALSE, from = names_of(old$from_id), to = names_of(to_id)), ep)
  apply_retract(con, args, now, by = id, actor = actor)
  created
}

apply_merge <- function(con, args, actor, now) {
  ids <- as.character(unlist(args$entity_ids))
  keep <- ids[[1]]
  gone <- sql_ids(con, ids[-1])
  DBI::dbExecute(con, paste("UPDATE myc_edges SET from_id = ? WHERE from_id IN", gone), params = list(keep))
  DBI::dbExecute(con, paste("UPDATE myc_edges SET to_id = ? WHERE to_id IN", gone), params = list(keep))
  DBI::dbExecute(con, paste("INSERT INTO myc_aliases SELECT alias, alias_norm, ?, episode_id, CASE WHEN ? THEN 'human' ELSE method END, score
    FROM myc_aliases WHERE entity_id IN", gone, "ON CONFLICT DO NOTHING"), params = list(keep, is_human(actor)))
  DBI::dbExecute(con, paste("DELETE FROM myc_aliases WHERE entity_id IN", gone))
  DBI::dbExecute(con, paste("UPDATE myc_attributes SET entity_id = ? WHERE entity_id IN", gone), params = list(keep))
  DBI::dbExecute(con, paste("UPDATE myc_entities SET merged_into = ?, updated_at = ? WHERE entity_id IN", gone), params = list(keep, now))
  list()
}

split_edges <- function(g, args) {
  m <- sql_ids(g@con, norm_name(as.character(unlist(args$mentions))))
  q <- function(end) DBI::dbGetQuery(g@con, paste0("SELECT DISTINCT e.edge_id FROM myc_edges e JOIN myc_edge_support s USING (edge_id)
    WHERE e.", end, "_id = ? AND trim(regexp_replace(lower(s.", end, "_mention), '\\s+', ' ', 'g')) IN ", m), params = list(args$entity_id))$edge_id
  from <- q("from")
  to <- q("to")
  list(from = from, to = to, all = unique(c(from, to)))
}

apply_split <- function(g, args, actor, vec, now) {
  con <- g@con
  edges <- split_edges(g, args)
  id <- new_id("ent")
  DBI::dbExecute(con, "INSERT INTO myc_entities SELECT ?, type, ?, ?, NULL, NULL, ?, ? FROM myc_entities WHERE entity_id = ?",
    params = list(id, args$new_name, norm_name(args$new_name), now, now, args$entity_id))
  if (!is.null(vec$name)) write_embedding(con, "entity", id, args$new_name, vec$name)
  DBI::dbExecute(con, paste("UPDATE myc_edges SET from_id = ? WHERE edge_id IN", sql_ids(con, edges$from)), params = list(id))
  DBI::dbExecute(con, paste("UPDATE myc_edges SET to_id = ? WHERE edge_id IN", sql_ids(con, edges$to)), params = list(id))
  DBI::dbExecute(con, paste("UPDATE myc_aliases SET entity_id = ?, method = CASE WHEN ? THEN 'human' ELSE method END WHERE entity_id = ? AND alias_norm IN",
    sql_ids(con, norm_name(as.character(unlist(args$mentions))))), params = list(id, is_human(actor), args$entity_id))
  # The chosen name may not be one of the mentions, and only aliases carry trust.
  DBI::dbExecute(con, "INSERT INTO myc_aliases VALUES (?, ?, ?, 'curation', ?, NULL) ON CONFLICT DO NOTHING",
    params = list(args$new_name, norm_name(args$new_name), id, if (is_human(actor)) "human" else "new"))
  DBI::dbExecute(con, paste("UPDATE myc_attributes SET entity_id = ? WHERE entity_id = ? AND trim(regexp_replace(lower(mention), '\\s+', ' ', 'g')) IN",
    sql_ids(con, norm_name(as.character(unlist(args$mentions))))), params = list(id, args$entity_id))
  list(entities = id)
}

pending_on <- function(con, edge_id, except) {
  DBI::dbGetQuery(con, "SELECT count(*) AS n FROM myc_curation_log WHERE action = 'supersede' AND state = 'proposed'
    AND action_id <> ? AND contains(target_ids::VARCHAR, ?)", params = list(except, edge_id))$n > 0
}

clear_contest <- function(con, ids, proposal) {
  purrr::walk(purrr::discard(ids, \(id) pending_on(con, id, proposal)), function(id) {
    DBI::dbExecute(con, "UPDATE myc_edges SET contested = FALSE WHERE edge_id = ?", params = list(id))
  })
}

apply_supersede <- function(con, args, proposal, now) {
  at <- function(id) DBI::dbGetQuery(con, "SELECT valid_from FROM myc_edges WHERE edge_id = ?", params = list(id))$valid_from
  new_from <- at(args$new)
  old_from <- at(args$old)
  if (new_from >= old_from) {
    close_edge(con, args$old, new_from, args$new, now)
  } else {
    close_edge(con, args$new, old_from, args$old, now)
  }
  clear_contest(con, c(args$new, args$old), proposal)
  list()
}

get_action <- function(g, action_id, call = caller_env()) {
  x <- as.list(DBI::dbGetQuery(g@con, "SELECT * FROM myc_curation_log WHERE action_id = ?", params = list(action_id)))
  if (length(x$action_id) == 0) myc_abort("No action {.val {action_id}}.", "target", call = call)
  x$payload <- from_json(x$payload)
  x
}

#' Decide on proposals and undo changes
#'
#' @param g A [myc_graph()].
#' @param action_id From [myc_review_queue()] or [myc_log()].
#' @param approve `TRUE` to apply the proposal, `FALSE` to reject it.
#' @param reason Why, kept in the log.
#' @param actor Must be human.
#' @returns The action id, invisibly. `myc_decide()` refuses if the target has since
#'   been retracted or merged. `myc_undo()` refuses if anything the action touched has
#'   changed since, by curation or by new episodes.
#' @export
myc_decide <- function(g, action_id, approve, reason = NULL, actor = myc_actor()) {
  require_human(actor)
  if (!is_bool(approve)) myc_abort("{.arg approve} must be TRUE or FALSE.", "target")
  x <- get_action(g, action_id)
  if (x$state != "proposed") myc_abort("{.val {action_id}} is already {x$state}.", "target")
  args <- if (x$action == "supersede") x$payload else x$payload$args
  if (approve) {
    check_targets(g, x$action, args)
    apply_action(g, x$action, args, actor, reason, proposal = action_id)
  } else {
    with_txn(g@con, {
      DBI::dbExecute(g@con, "UPDATE myc_curation_log SET state = 'rejected', decided_at = ?, decided_by = ?, reason = coalesce(?, reason) WHERE action_id = ?",
        params = list(now_utc(), actor, reason %||% NA_character_, action_id))
      # The challenge failed: the older fact stands, the challenger stays flagged.
      if (x$action == "supersede") clear_contest(g@con, args$old, action_id)
    })
  }
  invisible(action_id)
}

#' @rdname myc_decide
#' @export
myc_undo <- function(g, action_id, reason = NULL, actor = myc_actor()) {
  require_human(actor)
  x <- get_action(g, action_id)
  if (x$state != "applied") myc_abort("{.val {action_id}} is {x$state}, so there is nothing to undo.", "undo")
  if (is.null(x$payload$after)) myc_abort("{.val {action_id}} was settled automatically and can't be undone.", "undo")
  scope <- purrr::map(x$payload$scope, \(i) as.character(unlist(i)))
  if (hash(capture(g@con, scope, hashable = TRUE)) != x$payload$after) {
    myc_abort(c("Something {.val {action_id}} touched has changed since.", i = "Undo later actions first."), "undo")
  }
  with_txn(g@con, {
    purrr::iwalk(scope_tables(g@con, scope), function(where, table) {
      DBI::dbExecute(g@con, paste("DELETE FROM", table, "WHERE", where))
      rows_from_json(g@con, table, as.character(unlist(x$payload$before[[table]])))
    })
    dangling <- DBI::dbGetQuery(g@con, "SELECT count(*) AS n FROM myc_edges WHERE
      from_id NOT IN (SELECT entity_id FROM myc_entities) OR to_id NOT IN (SELECT entity_id FROM myc_entities)")$n +
      DBI::dbGetQuery(g@con, "SELECT count(*) AS n FROM myc_attributes WHERE entity_id NOT IN (SELECT entity_id FROM myc_entities)")$n
    if (dangling > 0) {
      myc_abort(c("Undoing {.val {action_id}} would remove something a later change uses.", i = "Undo later actions first."), "undo")
    }
    meta_set(g@con, "fts_dirty", TRUE)
    DBI::dbExecute(g@con, "UPDATE myc_curation_log SET state = 'undone', decided_at = ?, decided_by = ?, reason = coalesce(?, reason) WHERE action_id = ?",
      params = list(now_utc(), actor, reason %||% NA_character_, action_id))
  })
  invisible(action_id)
}
