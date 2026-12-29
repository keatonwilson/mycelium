# Every field is required, with "" and FALSE meaning unknown: the API limits a schema to
# 24 optional fields, which a schema with six relations used to exceed.
extraction_type <- function(schema) {
  entities <- purrr::map(schema@entities, \(t) ellmer::type_array(t))
  relations <- purrr::map(schema@relations, function(r) {
    item <- ellmer::type_object(
      .description = NULL,
      from = ellmer::type_string(paste("Name of the", paste(r@from, collapse = " or "))),
      to = ellmer::type_string(paste("Name of the", paste(r@to, collapse = " or "))),
      fact = ellmer::type_string("One standalone sentence stating the fact"),
      evidence = ellmer::type_string("Exact quote from the source text"),
      valid_from = ellmer::type_string("YYYY-MM-DD; YYYY-MM or YYYY when the text gives only a month or year; empty when it doesn't say"),
      valid_to = ellmer::type_string("YYYY-MM-DD; YYYY-MM or YYYY when the text gives only a month or year; empty when it doesn't say"),
      ended = ellmer::type_boolean("TRUE when this was already over by the source date, such as a former role"),
      stance = ellmer::type_enum(stances, "proposed: suggested or floated, not shown agreed; decided: shown settled; stated: otherwise"),
      said_by = ellmer::type_string("Who said it, as the text labels the speaker or author; empty when it doesn't say"),
      !!!(if (!is.null(r@attributes)) list(attributes = r@attributes))
    )
    ellmer::type_array(item, r@description)
  })
  ellmer::type_object(.description = NULL, !!!entities, !!!relations)
}

schema_text <- function(schema) {
  rel <- purrr::imap_chr(schema@relations, function(r, nm) {
    paste0("- ", nm, ": ", paste(r@from, collapse = "/"), " -> ", paste(r@to, collapse = "/"),
      if (!is.null(r@description)) paste0(" (", r@description, ")"),
      if (!is.null(r@one_per)) paste0("; one at a time for each ",
        paste(purrr::map_chr(r@one_per, \(end) paste(S7::prop(r, end), collapse = "/")), collapse = ", and for each ")))
  })
  paste(c(paste("Entity types:", paste(names(schema@entities), collapse = ", ")), rel), collapse = "\n")
}

extraction_prompt <- function(g, ep, vec = NULL) {
  render_prompt("extract",
    text = ep$content, context = ep$context %|% "", source = ep$source,
    time = format(ep$episode_time, "%Y-%m-%d"), schema = schema_text(g@schema),
    known = paste(known_names(g, ep$content, ep$source_type, vec), collapse = "\n")
  )
}

known_names <- function(g, text, tier, vec = NULL, limit = 50) {
  ids <- DBI::dbGetQuery(g@con, paste("
    SELECT DISTINCT e.entity_id FROM myc_entities e JOIN myc_aliases a USING (entity_id)
    WHERE e.merged_into IS NULL AND contains(?, a.alias_norm)
      AND", sql_trusted(tier), "ORDER BY e.entity_id LIMIT ?"), params = list(norm_name(text), limit))$entity_id
  if (!is.null(store_embed(g@store))) {
    vec <- vec %||% embed_text(g, text)[1, ]
    ids <- c(ids, vector_search(g, "entity", vec, 10, tier)$object_id)
  }
  x <- unique(trusted_names(g, tier, ids)[c("name", "type")])
  if (nrow(x) == 0) return("(none)")
  paste0(x$name, " (", x$type, ")")
}

norm_quote <- function(x) {
  x <- gsub("[\u2018\u2019]", "'", x)
  x <- gsub("[\u201c\u201d]", "\"", x)
  x <- gsub("[\u2013\u2014]", "-", x)
  trimws(gsub("\\s+", " ", x))
}

# The end held one value at a time must be named in full; the value it changes to only
# needs one of its words ("regular battery" when the text says "just battery").
endpoints_named <- function(from, from_type, to, to_type, one_per, content) {
  name_in_text(from, content, from_type, loose = !is.null(one_per) && !"from" %in% one_per) &&
    name_in_text(to, content, to_type, loose = !is.null(one_per) && !"to" %in% one_per)
}

# Where a grounded quote starts in the text, to order two statements from one source.
evidence_pos <- function(evidence, content) {
  if (!is_grounded(evidence, content)) return(NA_integer_)
  as.integer(regexpr(norm_quote(evidence), norm_quote(content), fixed = TRUE))
}

is_grounded <- function(evidence, content) {
  if (!is_string(evidence)) return(FALSE)
  quote <- norm_quote(evidence)
  nchar(quote) >= 10 && grepl(quote, norm_quote(content), fixed = TRUE)
}

# Whether a name is in the text, ignoring case, punctuation and words like "Inc.", so a
# known name that adds a suffix still counts. A model sometimes writes a similar known
# name in place of the one the text uses; such a fact mustn't end the facts of the other.
name_in_text <- function(name, text, type = NULL, loose = FALSE) {
  words <- function(x) strsplit(gsub("[^a-z0-9]+", " ", tolower(x)), " ")[[1]]
  # Initials ("J. Rivera") are left out: a text may spell the name out. So is the entity
  # type's own word: a meeting about "the remote" rarely says "Red remote" in full.
  need <- setdiff(words(name)[nchar(words(name)) > 1], c("the", "and", "of", "inc", "incorporated", "ltd", "limited", "llc",
    "co", "corp", "corporation", "company", "plc", if (!is.null(type)) c(tolower(type), paste0(tolower(type), "s"))))
  if (loose) any(need %in% words(text)) || length(need) == 0 else all(need %in% words(text))
}

stances <- c("stated", "proposed", "decided")

empty_facts <- function() {
  tibble(
    relation = character(), from = character(), from_type = character(),
    to = character(), to_type = character(), fact = character(), evidence = character(),
    grounded = logical(), named = logical(), valid_from = now_utc()[0], valid_to = now_utc()[0], attributes = character(),
    stance = character(), said_by = character(), evidence_pos = integer()
  )
}

parse_extraction <- function(raw, schema, content, time) {
  if (inherits(raw, "error")) {
    myc_abort("The model call failed.", "extract", parent = raw)
  }
  if (!is.list(raw)) {
    myc_abort("The model returned no usable extraction.", "extract")
  }
  entities <- purrr::list_rbind(purrr::map(names(schema@entities), function(type) {
    purrr::list_rbind(purrr::map(raw[[type]], function(e) {
      if (!is_string(e$name) || !nzchar(trimws(e$name))) return(NULL)
      attrs <- purrr::compact(e[setdiff(intersect(names(e), names(schema@entities[[type]]@properties)), "name")])
      tibble(type = type, name = trimws(e$name), attributes = if (length(attrs)) to_json(attrs) else NA_character_)
    }))
  }))
  if (nrow(entities) == 0) entities <- tibble(type = character(), name = character(), attributes = character())
  entities <- dplyr::distinct(entities, .data$type, norm = norm_name(.data$name), .keep_all = TRUE)

  facts <- purrr::list_rbind(purrr::imap(schema@relations, function(rel, nm) {
    purrr::list_rbind(purrr::map(raw[[nm]], function(f) {
      if (!all(purrr::map_lgl(list(f$from, f$to, f$fact), \(x) is_string(x) && nzchar(trimws(x))))) return(NULL)
      from_type <- endpoint_type(f$from, rel@from, entities)
      to_type <- endpoint_type(f$to, rel@to, entities)
      if (is.null(from_type) || is.null(to_type)) return(NULL)
      given_from <- parse_date(f$valid_from)
      valid_from <- given_from %||% time
      valid_to <- parse_date(f$valid_to)
      if (!is.null(valid_to) && valid_to <= valid_from) {
        # Ended before the source was written, start unknown: on record, but never current.
        if (is.null(given_from)) valid_from <- valid_to
        # Started and ended the same day: true for that day.
        else if (valid_to == valid_from) valid_to <- valid_to + 86400
      }
      # Said to be over, with no end date: over by the time the source was written.
      if (is.null(valid_to) && isTRUE(f$ended)) {
        valid_to <- time
        if (valid_from > valid_to) valid_from <- valid_to
      }
      if (is.null(valid_to) || valid_to < valid_from) valid_to <- as.POSIXct(NA, tz = "UTC")
      tibble(
        relation = nm, from = trimws(f$from), from_type = from_type, to = trimws(f$to), to_type = to_type,
        fact = trimws(gsub("\\s+", " ", f$fact)), evidence = as.character(f$evidence %||% NA),
        grounded = is_grounded(f$evidence, content), evidence_pos = evidence_pos(f$evidence, content), named = endpoints_named(f$from, from_type, f$to, to_type, rel@one_per, content),
        valid_from = valid_from, valid_to = valid_to,
        attributes = if (length(f$attributes)) to_json(f$attributes) else NA_character_,
        stance = if (is_string(f$stance) && f$stance %in% stances) f$stance else "stated",
        said_by = if (is_string(f$said_by) && nzchar(trimws(f$said_by))) trimws(f$said_by) else NA_character_
      )
    }))
  }))
  if (nrow(facts) == 0) facts <- empty_facts()
  facts <- dplyr::distinct(facts, .data$relation, norm_name(.data$from), norm_name(.data$to), norm_name(.data$fact), .keep_all = TRUE)
  facts <- facts[names(empty_facts())]

  implied <- dplyr::distinct(tibble(type = c(facts$from_type, facts$to_type), name = c(facts$from, facts$to), attributes = NA_character_))
  implied$norm <- norm_name(implied$name)
  entities <- dplyr::bind_rows(entities, dplyr::anti_join(implied, entities, by = c("type", "norm")))
  list(entities = dplyr::distinct(entities, .data$type, .data$norm, .keep_all = TRUE), facts = facts)
}

# An endpoint must be an extracted entity of an allowed type. If the model left it
# out of the entity lists, it is only usable when the type is unambiguous and the
# name wasn't extracted as something else.
endpoint_type <- function(name, allowed, entities) {
  seen <- entities$type[entities$norm == norm_name(name)]
  hit <- intersect(allowed, seen)
  if (length(hit) > 0) return(hit[[1]])
  if (length(seen) == 0 && length(allowed) == 1) return(allowed)
  NULL
}

parse_date <- function(x) {
  if (!is_string(x) || !nzchar(trimws(x))) return(NULL)
  # A month or a year alone ("January 2026") stands for its first day.
  x <- trimws(x)
  if (grepl("^[0-9]{4}-[0-9]{2}$", x)) x <- paste0(x, "-01")
  if (grepl("^[0-9]{4}$", x)) x <- paste0(x, "-01-01")
  tryCatch(as_utc(x), mycelium_error_time = function(e) NULL)
}
