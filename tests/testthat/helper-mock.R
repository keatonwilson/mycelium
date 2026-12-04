# The only two LLM entry points. `extract` maps episode text to an extraction;
# an unmapped text or an unexpected judgement is a test error, never a live call.
local_llm <- function(extract = list(), judge = NULL, env = parent.frame()) {
  calls <- new.env()
  calls$extract <- 0
  calls$judge <- character()
  testthat::local_mocked_bindings(
    llm_extract = function(chat, prompts, type, ...) {
      purrr::map(as.character(prompts), function(p) {
        calls$extract <- calls$extract + 1
        p <- sub("(?s).*<source_text>\\s*(.*?)\\s*</source_text>.*", "\\1", p, perl = TRUE)
        hit <- purrr::keep(names(extract), \(k) grepl(k, p, fixed = TRUE))
        if (length(hit) == 0) stop("no mock extraction for: ", p)
        extract[[hit[[1]]]]
      })
    },
    llm_judge = function(.chat, .prompt, .type, ...) {
      calls$judge <- c(calls$judge, .prompt)
      if (is.null(judge)) stop("unexpected LLM judgement: ", .prompt)
      judge(.prompt, list(...))
    },
    .env = env
  )
  calls
}

client_study <- function(relation, client, study, fact, evidence = fact, ...) {
  out <- list(Client = list(list(name = client)), Study = list(list(name = study)))
  out[[relation]] <- list(list(from = client, to = study, fact = fact, evidence = evidence, ...))
  out
}

contact <- function(client, person, fact, ...) {
  list(
    Client = list(list(name = client)), Person = list(list(name = person)),
    CONTACT = list(list(from = client, to = person, fact = fact, evidence = fact, ...))
  )
}

contradicts_all <- function(name, args) {
  if (name != "resolve-edge") return(list(same = FALSE))
  list(duplicates = list(), contradicts = as.list(seq_along(strsplit(args$existing, "\n")[[1]])))
}
