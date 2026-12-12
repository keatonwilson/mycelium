# Evaluation: compiles the corpus into a graph, scores it against the golden graph, then
# asks the questions with ragnar alone and with ragnar + mycelium.
#
#   Rscript inst/eval/run.R [out_dir] [steps]
#
# steps: any of "graph" (compile), "score" and "qa"; default "graph,score,qa". Needs ANTHROPIC_API_KEY and a running
# Ollama with ragnar's default embedding model. Settings come from environment variables:
# MYC_EVAL_MODEL (claude-opus-5-5, for extraction), MYC_EVAL_QA_MODEL and MYC_EVAL_GRADER_MODEL
# (default: the model above), MYC_EVAL_EFFORT (low), MYC_EVAL_TIMEOUT (120 s per request),
# MYC_RESOLVE_LOW, MYC_RESOLVE_HIGH.
# Costs about a few dollars per full run with the defaults; the report records the spend.
# MYC_EVAL_DRY=1 prints the extraction calls and input tokens instead, with no model or
# Ollama: it builds the store without embeddings.

suppressMessages(pkgload::load_all(quiet = TRUE))
`%||%` <- rlang::`%||%`

args <- commandArgs(trailingOnly = TRUE)
out <- args[1] %|% "inst/eval/results"
steps <- strsplit(args[2] %|% "graph,score,qa", ",")[[1]]
dir.create(out, recursive = TRUE, showWarnings = FALSE)
# MYC_EVAL_SET picks a corpus folder under inst/eval, such as "hard".
here <- function(...) file.path("inst/eval", Sys.getenv("MYC_EVAL_SET"), ...)
model <- Sys.getenv("MYC_EVAL_MODEL", "claude-opus-5-5")
# Answering and grading can use cheaper models than extraction; both arms answer with the same one.
qa_model <- Sys.getenv("MYC_EVAL_QA_MODEL", model)
grader_model <- Sys.getenv("MYC_EVAL_GRADER_MODEL", qa_model)
effort <- Sys.getenv("MYC_EVAL_EFFORT", "low")
# On a flaky connection, requests can hang for ellmer's default 5 minutes before a retry.
options(ellmer_timeout_s = as.numeric(Sys.getenv("MYC_EVAL_TIMEOUT", "120")))
if (nzchar(Sys.getenv("MYC_RESOLVE_LOW"))) options(mycelium.resolve_low = as.numeric(Sys.getenv("MYC_RESOLVE_LOW")))
if (nzchar(Sys.getenv("MYC_RESOLVE_HIGH"))) options(mycelium.resolve_high = as.numeric(Sys.getenv("MYC_RESOLVE_HIGH")))

make_chat <- function(system = NULL, model = get("model", envir = globalenv())) {
  ellmer::chat_anthropic(system_prompt = system, model = model,
    params = ellmer::params(reasoning_effort = effort), echo = "none")
}

# A set can bring its own schema (schema.R defining `schema`); otherwise the clients and studies one.
if (file.exists(here("schema.R"))) source(here("schema.R"), local = TRUE) else {
  schema <- myc_schema(
    entities = list(
      Client = ellmer::type_object(name = ellmer::type_string("Company name")),
      Study = ellmer::type_object(name = ellmer::type_string("Study name")),
      Person = ellmer::type_object(name = ellmer::type_string("Full name")),
      Vendor = ellmer::type_object(name = ellmer::type_string("Company name"))
    ),
    relations = list(
      COMMISSIONED = myc_relation("Client", "Study", "The client ordered the study"),
      CONTACT = myc_relation("Client", "Person", "The person is the client's account contact", one_per = "from"),
      LEADS = myc_relation("Person", "Study", "The person leads the study for the research team", one_per = "to"),
      FIELDED_BY = myc_relation("Study", "Vendor", "The vendor runs the study's fieldwork", one_per = "from"),
      PAUSED = myc_relation("Client", "Study", "The client paused the study"),
      RESUMED = myc_relation("Client", "Study", "The client resumed a paused study")
    )
  )
}

store_path <- file.path(out, "store.duckdb")
graph_path <- file.path(out, "graph.duckdb")
norm <- function(x) trimws(gsub("\\s+", " ", tolower(x)))

# MYC_EVAL_CHUNK_SIZE: ragnar's target chunk size in characters. Transcripts need larger
# chunks than notes, since a decision takes several turns to reach.
chunk_size <- as.numeric(Sys.getenv("MYC_EVAL_CHUNK_SIZE", "1600"))
build_store <- function(embed = ragnar::embed_ollama()) {
  store <- ragnar::ragnar_store_create(store_path, embed = embed, overwrite = TRUE)
  for (f in sort(list.files(here("corpus"), full.names = TRUE))) {
    doc <- ragnar::MarkdownDocument(paste(readLines(f), collapse = "\n"), origin = basename(f))
    ragnar::ragnar_store_insert(store, ragnar::markdown_chunk(doc, target_size = chunk_size))
  }
  ragnar::ragnar_store_build_index(store)
  store
}

# Memory (memory.csv, if the set has one) is added after the documents, to both arms:
# to the graph as user or agent memory, and to the ragnar store as notes saying who wrote
# them. The store only gets it after compiling, so it is never extracted as a document.
add_memory <- function(store, g) {
  path <- here("memory.csv")
  if (!file.exists(path)) return(character())
  m <- utils::read.csv(path)
  failed <- character()
  for (k in seq_len(nrow(m))) {
    # A failed memory note is reported with the results rather than ending the run.
    tryCatch(myc_add_episode(g, m$content[k], time = as.Date(m$time[k]), source_type = m$source_type[k], actor = m$actor[k]),
      error = function(e) failed[[m$content[k]]] <<- conditionMessage(e))
    doc <- ragnar::MarkdownDocument(paste0("# Note from ", m$actor[k], " (", m$source_type[k], " memory, ", m$time[k], ")\n\n", m$content[k]),
      origin = sprintf("memory-%02d.md", k))
    ragnar::ragnar_store_insert(store, ragnar::markdown_chunk(doc))
  }
  ragnar::ragnar_store_build_index(store)
  failed
}

# Each note's date is the start of its file name.
doc_time <- function(chunks) as.Date(substr(basename(chunks$source), 1, 10))
# The day the questions are asked: MYC_EVAL_TODAY, or 30 September 2026, which is after every
# date in the synthetic sets.
today <- as.Date(Sys.getenv("MYC_EVAL_TODAY", "2026-09-30"))

score_graph <- function(g) {
  gold_e <- utils::read.csv(here("golden-entities.csv"))
  gold_x <- utils::read.csv(here("golden-edges.csv"), na.strings = "")
  lookup <- unlist(purrr::map2(strsplit(gold_e$names, "|", fixed = TRUE), gold_e$id, \(n, id) rlang::set_names(rep(id, length(n)), norm(n))))
  ents <- myc_entities(g)
  ents$gold <- purrr::map(ents$aliases, \(a) unique(stats::na.omit(unname(lookup[norm(a)]))))
  one <- purrr::map_chr(ents$gold, \(x) if (length(x) == 1) x else NA_character_)
  # Resolution: golden entities spread over several graph entities, and graph entities
  # that mix several golden ones.
  split <- table(unlist(ents$gold))
  resolution <- list(
    golden_found = sum(gold_e$id %in% unlist(ents$gold)), golden_total = nrow(gold_e),
    split = names(split)[split > 1], mixed = ents$name[lengths(ents$gold) > 1],
    unknown = ents$name[lengths(ents$gold) == 0]
  )
  e <- myc_edges(g, as_of = NULL)
  # The answer key holds document facts; memory is scored through the questions.
  e <- e[e$status != "retracted" & e$source_tier %in% c("document", "human_verified"), ]
  pred <- unique(paste(e$relation, one[match(e$from_id, ents$entity_id)], one[match(e$to_id, ents$entity_id)]))
  gold <- paste(gold_x$relation, gold_x$from, gold_x$to)
  edges <- list(precision = mean(pred %in% gold), recall = mean(gold %in% pred),
    extra = setdiff(pred, gold), missing = setdiff(gold, pred))
  edges$f1 <- 2 * edges$precision * edges$recall / (edges$precision + edges$recall)
  # Time: each golden fact should be present a few days after it starts and absent a
  # few days after it ends.
  checks <- purrr::list_rbind(purrr::map(seq_len(nrow(gold_x)), function(i) {
    x <- gold_x[i, ]
    at <- as.Date(c(x$valid_from, x$valid_to)) + 3
    keep <- !is.na(at)
    tibble::tibble(fact = gold[[i]], at = at[keep], want = c(TRUE, FALSE)[keep])
  }))
  checks$got <- purrr::map2_lgl(checks$fact, checks$at, function(f, at) {
    now <- myc_edges(g, as_of = at)
    now <- now[now$source_tier %in% c("document", "human_verified"), ]
    f %in% paste(now$relation, one[match(now$from_id, ents$entity_id)], one[match(now$to_id, ents$entity_id)])
  })
  temporal <- list(accuracy = mean(checks$got == checks$want), wrong = checks[checks$got != checks$want, ])
  list(resolution = resolution, edges = edges, temporal = temporal,
    queue = as.list(table(myc_review_queue(g)$reason)))
}

# How well a list answer matches its target, as F1 over golden entities. The grader gives
# a 14-item list with one wrong item the same half credit as a list with half of them.
# Names are found longest first and blanked out, so a client named inside a study name
# isn't counted as the client. shortcut: an answer that names an item to say it was left
# out still counts it; good enough to compare runs, not to grade one answer.
list_overlap <- function(answer, target) {
  gold <- utils::read.csv(here("golden-entities.csv"))
  names <- utils::stack(rlang::set_names(strsplit(gold$names, "|", fixed = TRUE), gold$id))
  names <- names[order(-nchar(names$values)), ]
  found <- function(text) {
    text <- tolower(text)
    hit <- character()
    for (i in seq_len(nrow(names))) {
      n <- tolower(names$values[[i]])
      if (grepl(n, text, fixed = TRUE)) {
        hit <- c(hit, as.character(names$ind[[i]]))
        text <- gsub(n, " ", text, fixed = TRUE)
      }
    }
    unique(hit)
  }
  want <- found(target)
  type <- unique(gold$type[gold$id %in% want])
  got <- intersect(found(answer), gold$id[gold$type %in% type])
  if (!length(want) || !length(got)) return(0)
  p <- mean(got %in% want)
  r <- mean(want %in% got)
  if (p + r == 0) 0 else 2 * p * r / (p + r)
}

run_qa <- function(store, g) {
  questions <- utils::read.csv(here("questions.csv"))
  system <- paste(sprintf("Today is %s. Answer the question using the tools; don't guess.", format(today, "%d %B %Y")),
    "If the tools don't say, answer that you don't know. Answer in one or two sentences.")
  ragnar_chat <- function() {
    chat <- make_chat(system, qa_model)
    ragnar::ragnar_register_tool_retrieve(chat, store, top_k = 6)
    chat
  }
  mycelium_chat <- function() {
    chat <- ragnar_chat()
    myc_register_tools(chat, g)
    chat
  }
  # A fresh chat per question: ragnar's retrieve tool remembers which chunks it returned,
  # and parallel_chat() copies share one tool, so later questions would get nothing.
  # Each request is retried once if it fails.
  solve_with <- function(make) function(inputs, ...) {
    ask <- function(q) {
      chat <- make()
      tryCatch({ chat$chat(q, echo = "none"); chat }, error = identity)
    }
    res <- purrr::map(inputs, function(q) { r <- ask(q); if (inherits(r, "Chat")) r else ask(q) })
    text <- purrr::map_chr(res, \(r) if (inherits(r, "Chat")) r$last_turn()@text else paste("ERROR:", conditionMessage(r)))
    list(result = text, solver_chat = purrr::map(res, \(r) if (inherits(r, "Chat")) r else make()))
  }
  vitals::vitals_log_dir_set(file.path(out, "vitals"))
  purrr::map(list(ragnar = ragnar_chat, mycelium = mycelium_chat), function(solver) {
    task <- vitals::Task$new(
      dataset = tibble::tibble(input = questions$input, target = questions$target),
      solver = solve_with(solver),
      scorer = vitals::model_graded_qa(scorer_chat = make_chat(model = grader_model), partial_credit = TRUE)
    )
    task$eval(view = FALSE)
    s <- task$get_samples()
    qa_summary(questions, as.character(s$score), s$result)
  })
}

qa_summary <- function(questions, score, answer) {
  points <- (score == "C") + 0.5 * (score == "P")
  lists <- questions$kind %in% c("list", "hop")
  overlap <- purrr::map2_dbl(answer[lists], questions$target[lists], list_overlap)
  list(accuracy = mean(points),
    by_kind = if (!is.null(questions$kind)) tapply(points, questions$kind, mean),
    list_overlap = if (any(lists)) tapply(overlap, questions$kind[lists], mean),
    wrong = tibble::tibble(id = questions$id, score = score, answer = answer)[score != "C", ])
}

# The same questions through claude -p, with the store and graph as MCP servers. They open
# the files read-only, so this session's connections must be closed first.
run_qa_cli <- function() {
  questions <- utils::read.csv(here("questions.csv"))
  system <- paste(sprintf("Today is %s. Answer the question using the tools; don't guess.", format(today, "%d %B %Y")),
    "If the tools don't say, answer that you don't know. Answer in one or two sentences.")
  arms <- list(ragnar = cli_mcp_config(store_path), mycelium = cli_mcp_config(store_path, graph_path))
  purrr::map(arms, function(cfg) {
    answers <- unlist(cli_map(questions$input, \(q) cli_answer(q, cfg, qa_model, system)))
    score <- unlist(cli_map(seq_len(nrow(questions)), \(i) cli_grade(questions$input[[i]], questions$target[[i]], answers[[i]], grader_model)))
    qa_summary(questions, score, answers)
  })
}

# MYC_EVAL_BACKEND=cli: every model call goes through claude -p on a Claude subscription.
backend <- Sys.getenv("MYC_EVAL_BACKEND", "api")
if (backend == "cli") {
  source("inst/eval/cli.R")
  utils::assignInNamespace("llm_extract", cli_extract, "mycelium")
  utils::assignInNamespace("llm_judge", cli_judge, "mycelium")
}

results <- list(backend = backend, model = model, qa_model = qa_model, grader_model = grader_model, effort = effort,
  resolve = c(low = getOption("mycelium.resolve_low", 0.75), high = getOption("mycelium.resolve_high", 0.92)))
if (nzchar(Sys.getenv("MYC_EVAL_DRY"))) {
  store <- build_store(embed = NULL)
  g <- myc_graph(store, schema, backend = myc_backend_duckdb(path = graph_path))
  dry <- myc_compile(g, dry_run = TRUE)
  n_q <- nrow(utils::read.csv(here("questions.csv")))
  n_m <- if (file.exists(here("memory.csv"))) nrow(utils::read.csv(here("memory.csv"))) else 0
  cat(sprintf("Compile: %d extraction calls, about %s input tokens, plus resolution and comparison calls.\n",
    dry$calls, format(dry$est_input_tokens, big.mark = ",")))
  cat(sprintf("Memory: %d episodes. Q&A: %d questions, each asked twice and graded twice.\n", n_m, n_q))
  myc_close(g)
  unlink(c(store_path, graph_path))
  quit(save = "no")
}
if ("graph" %in% steps) {
  store <- build_store()
  unlink(graph_path)
  g <- myc_graph(store, schema, chat = make_chat(), backend = myc_backend_duckdb(path = graph_path))
  # Keep every raw extraction, so chunks that lose facts can be checked afterwards.
  raw_log <- list()
  ingest <- ingest_episode
  utils::assignInNamespace("ingest_episode", function(g, ep, raw) {
    raw_log[[length(raw_log) + 1]] <<- list(source = ep$source, content = ep$content, raw = raw)
    ingest(g, ep, raw)
  }, "mycelium")
  results$compile <- unclass(myc_compile(g, time = doc_time))
  saveRDS(raw_log, file.path(out, "raw-extractions.rds"))
  results$memory_failed <- add_memory(store, g)
} else {
  store <- ragnar::ragnar_store_connect(store_path)
  g <- myc_graph(store, chat = make_chat(), backend = myc_backend_duckdb(path = graph_path))
}
if ("score" %in% steps) results$graph <- score_graph(g)
if ("qa" %in% steps) {
  if (backend == "cli") {
    myc_close(g)
    DBI::dbDisconnect(store@con, shutdown = TRUE)
    results$qa <- run_qa_cli()
  } else {
    results$qa <- run_qa(store, g)
  }
}
if (backend == "api") results$cost <- as.data.frame(ellmer::token_usage())
saveRDS(results, file.path(out, paste0("results-", format(Sys.time(), "%Y%m%d-%H%M%S"), ".rds")))
str(results, max.level = 3, give.attr = FALSE)
