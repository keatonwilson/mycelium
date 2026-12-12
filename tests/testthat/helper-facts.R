# Shared by the regression tests: one Client and its contacts.
H <- "human:ana"
B <- "agent:b"
RIV <- "Acme's contact is J. Rivera."
CHEN <- "Acme's contact is L. Chen."
PARK <- "Acme's contact is P. Park."
no_conflict <- function(n, a) if (n == "resolve-entity") list(same = FALSE) else list(duplicates = list(), contradicts = list())
# Contradicts only the existing facts whose text matches `pattern`.
contradicting <- function(pattern) function(n, a) {
  if (n == "resolve-entity") return(list(same = FALSE))
  lines <- strsplit(a$existing, "\n")[[1]]
  list(duplicates = list(), contradicts = as.list(grep(pattern, lines)))
}
# One fact, said by a document, a user or an agent. `text` defaults to the fact.
put <- function(g, tier, who, date, fact, judge = no_conflict, ..., text = fact, raw = contact("Acme", who, fact, ...), env = parent.frame()) {
  local_llm(stats::setNames(list(raw), substr(text, 1, 40)), judge = judge, env = env)
  if (tier == "document") {
    ep <- new_episode(g, "chunk", text, paste0(date, "-", substr(text, 1, 12), ".md"), "document", "compile", as_utc(date), "document")
    res <- ingest_episode(g, ep, raw)
    if (!is.null(res$error)) stop(res$error)
  } else {
    myc_add_episode(g, text, time = date, source_type = tier, actor = if (tier == "agent") B else H)
  }
  invisible(g)
}
facts <- function(g) {
  x <- myc_edges(g, NULL)
  x[order(x$fact, x$recorded_at), ]
}
fact_id <- function(g, fact, live = TRUE) {
  x <- myc_edges(g, NULL)
  x$edge_id[x$fact == fact & (!live | x$status != "retracted")][[1]]
}
status_of <- function(g, fact) {
  x <- myc_edges(g, NULL)
  x$status[x$fact == fact]
}
queue_reasons <- function(g) myc_review_queue(g)$reason

# Relations that hold one value at a time, such as a company's CEO.
one_schema <- function(one_per = "from") {
  myc_schema(
    entities = list(Client = ellmer::type_object(name = ellmer::type_string()),
      Person = ellmer::type_object(name = ellmer::type_string())),
    relations = list(CONTACT = myc_relation("Client", "Person", "The client's account contact", one_per = one_per))
  )
}
