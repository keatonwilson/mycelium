# Self-contained: ragnar resets the environment to baseenv() when it stores this.
trigram_embed <- function(x) {
  one <- function(s) {
    s <- paste0("  ", tolower(s), "  ")
    k <- utf8ToInt(s)
    n <- length(k) - 2L
    v <- tabulate((k[1:n] * 961L + k[2:(n + 1)] * 31L + k[3:(n + 2)]) %% 64L + 1L, 64L)
    v / sqrt(sum(v^2))
  }
  do.call(rbind, lapply(x, one))
}

quiet_duckdb <- function(expr) suppressMessages(expr)

local_store <- function(path = ":memory:", embed = trigram_embed, ..., env = parent.frame()) {
  store <- quiet_duckdb(ragnar::ragnar_store_create(path, embed = embed, embedding_size = 64, ...))
  withr::defer(suppressWarnings(DBI::dbDisconnect(store@con, shutdown = TRUE)), envir = env)
  store
}

add_doc <- function(store, text, origin, target_size = 120) {
  ragnar::ragnar_store_update(
    store,
    ragnar::markdown_chunk(ragnar::MarkdownDocument(text, origin = origin), target_size = target_size)
  )
}

test_schema <- function() {
  myc_schema(
    entities = list(
      Client = ellmer::type_object(
        name = ellmer::type_string(),
        industry = ellmer::type_string(required = FALSE)
      ),
      Study = ellmer::type_object(name = ellmer::type_string()),
      Person = ellmer::type_object(name = ellmer::type_string())
    ),
    relations = list(
      COMMISSIONED = myc_relation("Client", "Study"),
      PAUSED = myc_relation("Client", "Study"),
      CONTACT = myc_relation("Client", "Person")
    )
  )
}

local_graph <- function(store = local_store(env = env), ..., env = parent.frame()) {
  g <- quiet_duckdb(myc_graph(store, schema = test_schema(), ...))
  withr::defer(myc_close(g), envir = env)
  g
}
