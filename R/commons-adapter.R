#' Export the graph as context for commons
#'
#' Writes one Markdown file per entity for `commons::context_layer(files = )`. commons
#' shows an answer as Cited when the text it quotes occurs in these files, so they only
#' hold text that is safe to cite:
#'
#' * A fact's own sentence, once a person has confirmed it with [myc_confirm()] or
#'   written it with [myc_correct()].
#' * Otherwise, the sentence of the source document that the fact was extracted from.
#'   The wording the model wrote is left out.
#'
#' Contested facts, facts whose document has left the store, facts without a matching
#' quote, and anything only a user or an agent said are left out until a person
#' confirms them.
#'
#' The files are a snapshot: run this again after compiling or curating. commons labels
#' every match "documentation", and a real quote can still be misread.
#'
#' @param g A [myc_graph()].
#' @param dir Directory to write to, created if needed. Files that `myc_commons_context()`
#'   wrote there before and no longer needs are deleted; other files are never touched.
#' @param as_of Export facts true at this time. A date means the end of that day, UTC.
#' @param min_source `"document"` includes quotes from documents; `"human_verified"`
#'   exports confirmed facts only.
#' @returns The paths of the files, for `commons::context_layer(files = )`.
#' @export
myc_commons_context <- function(g, dir, as_of = Sys.time(), min_source = c("document", "human_verified")) {
  min_source <- arg_match(min_source)
  facts <- edge_rows(g, as_of = as_of)
  facts <- facts[facts$status == "current" & tier_rank(facts$source_tier) >= tier_rank(min_source), ]
  confirmed <- facts$source_tier == "human_verified"
  entries <- rbind(confirmed_entries(facts[confirmed, ]), quote_entries(g, facts[!confirmed, ]))
  # Two facts can come from one sentence.
  entries <- dplyr::distinct(entries)
  names <- trusted_names(g, "document", unique(entries$entity_id))
  sheets <- purrr::imap_chr(split(entries, entries$entity_id), function(x, id) {
    heading <- flatten(names$name[match(id, names$entity_id)] %|% "Confirmed facts")
    sections <- purrr::map_chr(split(x$text, x$section), \(text) paste(text, collapse = "\n\n"))
    sections <- paste0("## ", names(sections), "\n\n", sections, "\n", collapse = "\n")
    paste0("# ", heading, "\n\n", sections)
  })
  write_sheets(sheets, dir)
}

flatten <- function(x) trimws(gsub("\\s+", " ", x))

commons_entries <- function(entity_id = character(), section = character(), text = character()) {
  tibble(entity_id = entity_id, section = rep(section, length(text)), text = text)
}

confirmed_entries <- function(x) {
  until <- ifelse(is.na(x$valid_to), "", paste0(" until ", day(x$valid_to)))
  commons_entries(x$from_id, "Confirmed",
    paste0(flatten(x$fact), "\nSince ", day(x$valid_from), until, ". Confirmed by a person.", recycle0 = TRUE))
}

# Dates come from the source, since `valid_from` can be the model's inference.
quote_entries <- function(g, x) {
  if (nrow(x) == 0) return(commons_entries())
  rows <- DBI::dbGetQuery(g@con, paste("
    SELECT s.edge_id, s.evidence, p.content, p.source, p.episode_time, p.time_basis
    FROM myc_edge_support s JOIN myc_episodes p USING (episode_id)
    WHERE s.grounded AND p.source_type = 'document' AND p.status = 'extracted' AND s.edge_id IN", sql_ids(g@con, x$edge_id), "
    QUALIFY row_number() OVER (PARTITION BY s.edge_id ORDER BY p.ingested_at, p.episode_id) = 1"))
  rows <- rows[match(intersect(x$edge_id, rows$edge_id), rows$edge_id), ]
  purrr::list_rbind(purrr::map(seq_len(nrow(rows)), function(i) {
    r <- rows[i, ]
    dated <- if (r$time_basis == "document") paste0(", dated ", day(r$episode_time)) else ""
    commons_entries(x$from_id[match(r$edge_id, x$edge_id)], "From the documents",
      paste0("\"", whole_sentences(r$evidence, r$content), "\"\nSource: ", flatten(r$source), dated, "."))
  }), ptype = commons_entries())
}

# Evidence widened to whole sentences, so clipping can't drop a "not". Every place it
# occurs is kept, since nothing says which one the model meant.
# shortcut: regex sentence ends, abbreviations can cut early, use a tokenizer if evals show it
whole_sentences <- function(evidence, content) {
  quote <- norm_quote(evidence)
  # A heading ends its block; a blank line or a list or table marker starts one.
  content <- gsub("\r\n?", "\n", content)
  content <- gsub("(?m)^(#+ .*)$", "\n\n\\1\n\n", content, perl = TRUE)
  content <- gsub("\n[ \t]*(?=([-*+|]|[0-9]+[.)]) )", "\n\n", content, perl = TRUE)
  blocks <- strsplit(content, "\n[ \t]*\n\\s*", perl = TRUE)[[1]]
  blocks <- sub("^(#+|[-*+>]|[0-9]+[.)]) ", "", norm_quote(blocks))
  hit <- grepl(quote, blocks, fixed = TRUE)
  # Evidence that crosses blocks can only be found in the text as a whole.
  if (!any(hit)) blocks <- norm_quote(content) else blocks <- blocks[hit]
  unique(purrr::map_chr(blocks, \(b) widen(quote, b)))
}

widen <- function(quote, text) {
  at <- gregexpr(quote, text, fixed = TRUE)[[1]]
  first <- min(at)
  last <- max(at) + nchar(quote) - 1
  ends <- gregexpr("(?<!\\b[A-Z])(?<!Inc)(?<!Ltd)(?<!Corp)(?<!Co)(?<!Mr)(?<!Ms)(?<!Mrs)(?<!Dr)(?<!No)(?<!vs)(?<!etc)(?<!approx)(?<!e[.]g)(?<!i[.]e)(?<![.][.])[.!?][\"')\\]]*(?= [A-Z0-9\"'(\\[])", text, perl = TRUE)[[1]]
  ends <- if (ends[[1]] == -1) integer() else as.integer(ends) + attr(ends, "match.length") - 1L
  ends <- c(0L, ends, nchar(text))
  flatten(substr(text, max(ends[ends < first]) + 1, min(ends[ends >= last])))
}

# The manifest is updated before anything is written, so a crash can't leave files we
# no longer recognize as ours.
write_sheets <- function(sheets, dir) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  manifest <- file.path(dir, ".mycelium-manifest")
  ours <- if (file.exists(manifest)) readLines(manifest, warn = FALSE) else character()
  ours <- grep("^ent_[A-Za-z0-9]+[.]md$", ours, value = TRUE)
  files <- paste0(names(sheets), ".md", recycle0 = TRUE)
  foreign <- setdiff(files[file.exists(file.path(dir, files))], ours)
  if (length(foreign) > 0) {
    myc_abort("{.file {foreign}} in {.path {dir}} wasn't written by {.fn myc_commons_context}, so it won't be overwritten.", "export")
  }
  put <- function(text, path) writeBin(charToRaw(enc2utf8(text)), path)
  list_lines <- function(x) paste0(sort(x), "\n", collapse = "", recycle0 = TRUE)
  put(list_lines(union(ours, files)), manifest)
  purrr::walk2(unname(sheets), file.path(dir, files), put)
  unlink(file.path(dir, setdiff(ours, files)))
  put(list_lines(files), manifest)
  file.path(dir, files)
}
