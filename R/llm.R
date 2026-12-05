# The only file that calls an ellmer chat. Tests replace llm_extract() and llm_judge().

llm_extract <- function(chat, prompts, type, max_active = 10) {
  check_chat(chat)
  out <- withCallingHandlers(
    ellmer::parallel_chat_structured(
      fresh_chat(chat), as.list(prompts), type,
      convert = FALSE, max_active = max_active, on_error = "continue"
    ),
    # failures come back as NULL and are recorded per episode
    warning = function(w) if (grepl("errored|Failed to extract", conditionMessage(w))) invokeRestart("muffleWarning")
  )
  # ellmer keeps no reason for a failure; asking the first failed prompt again on its own
  # either succeeds or raises the API's error, which the episode then records.
  first <- which(purrr::map_lgl(out, is.null))[1]
  if (!is.na(first)) {
    out[[first]] <- tryCatch(
      fresh_chat(chat)$chat_structured(prompts[[first]], type = type, echo = "none", convert = FALSE),
      error = identity
    )
  }
  out
}

# Dotted arguments because `...` are prompt variables, which may be called anything.
llm_judge <- function(.chat, .prompt, .type, ...) {
  check_chat(.chat)
  fresh_chat(.chat)$chat_structured(render_prompt(.prompt, ...), type = .type, echo = "none", convert = FALSE)
}

fresh_chat <- function(chat) {
  chat <- chat$clone()
  chat$set_turns(list())
  chat$set_tools(list())
  chat
}

check_chat <- function(chat) {
  if (!inherits(chat, "Chat")) {
    myc_abort("This needs a model: pass {.arg chat} to {.fn myc_graph}.", "chat")
  }
}

render_prompt <- function(.prompt, ...) {
  override <- getOption("mycelium.prompt_dir")
  path <- if (!is.null(override)) file.path(override, paste0(.prompt, ".md")) else ""
  if (!file.exists(path)) {
    path <- system.file("prompts", paste0(.prompt, ".md"), package = "mycelium", mustWork = TRUE)
  }
  as.character(ellmer::interpolate_file(path, ...))
}
