# The eval's model calls through `claude -p`, so runs use a Claude subscription instead of
# API credit. Sourced by run.R when MYC_EVAL_BACKEND=cli; replaces llm_extract() and
# llm_judge(), the package's only model calls. Not comparable with API runs (different
# system prompt and effort settings): compare arms within one backend.

cli_jobs <- function() as.integer(Sys.getenv("MYC_EVAL_CLI_JOBS", "4"))
cli_empty_mcp <- local({
  path <- tempfile(fileext = ".json")
  writeLines('{"mcpServers":{}}', path)
  path
})

# Without the MCP and slash-command flags every call loads the user's plugins and MCP
# servers: about 354k tokens instead of 3.8k. --bare would skip the keychain, so no login.
cli_args <- function(prompt, model, system = "", mcp_config = cli_empty_mcp, tools = "") {
  c("-p", prompt, "--model", model, "--output-format", "json",
    "--system-prompt", if (nzchar(system)) system else "Follow the instructions.",
    "--strict-mcp-config", "--mcp-config", mcp_config, "--disable-slash-commands", "--tools", tools,
    # Plugin hooks would add the user's session instructions (style, skills) to every call.
    "--settings", '{"disableAllHooks":true}')
}

# .Renviron sets ANTHROPIC_API_KEY for the API arms; with it, claude -p bills the API key
# instead of the subscription login.
cli_env <- function() {
  env <- Sys.getenv()
  env <- env[!names(env) %in% c("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN")]
  stats::setNames(as.character(env), names(env))
}

cli_wd <- function() {
  dir <- file.path(tempdir(), "claude-cwd")
  dir.create(dir, showWarnings = FALSE)
  dir
}

cli_run <- function(args) {
  runner <- getOption("myc_eval.cli_runner")
  if (!is.null(runner)) return(runner(args))
  res <- processx::run("claude", args, timeout = as.numeric(Sys.getenv("MYC_EVAL_TIMEOUT", "120")),
    error_on_status = FALSE, env = cli_env(), wd = cli_wd())
  res$stdout
}

# NULL on any failure (no JSON, no structured output, timeout), like a failed API call.
cli_call <- function(args) {
  tryCatch(jsonlite::fromJSON(cli_run(args), simplifyVector = FALSE), error = function(e) NULL)
}

cli_json <- function(prompt, schema, model, system = "") {
  out <- cli_call(c(cli_args(prompt, model, system), "--json-schema", schema))
  out$structured_output
}

cli_schema <- function(type) {
  provider <- ellmer::chat_anthropic(model = "claude-haiku-5-5", echo = "none")$get_provider()
  as.character(jsonlite::toJSON(ellmer:::as_json(provider, type), auto_unbox = TRUE))
}

cli_map <- function(x, f) {
  if (cli_jobs() > 1 && .Platform$OS.type == "unix") parallel::mclapply(x, f, mc.cores = cli_jobs())
  else lapply(x, f)
}

cli_extract <- function(chat, prompts, type, max_active = 10) {
  schema <- cli_schema(type)
  cli_map(as.list(prompts), \(p) cli_json(p, schema, cli_model))
}

cli_judge <- function(.chat, .prompt, .type, ...) {
  out <- cli_json(render_prompt(.prompt, ...), cli_schema(.type), cli_model)
  if (is.null(out)) stop("claude -p returned no judgement for ", .prompt)
  out
}

# An answer from claude -p with the MCP servers in `mcp_config` as its only tools.
# Claude Code saves a tool result over roughly 50KB (six 8000-character chunks are 71KB) to
# a file, so the agent may Read those files, and only those: the projects folder also holds
# session transcripts, and calls run outside the repo, away from the answer key.
cli_answer <- function(question, mcp_config, model, system) {
  saved <- paste0("Read(/", path.expand("~/.claude/projects"), "/**/tool-results/**)")
  # Headless claude asks permission for every MCP tool; allow the two servers' tools.
  out <- cli_call(c(cli_args(question, model, system, mcp_config = mcp_config, tools = "Read"),
    "--allowedTools", "mcp__store", "mcp__graph", saved))
  out$result %||% "ERROR: no answer"
}

# vitals::model_graded_qa()'s partial-credit grading, as one structured call.
cli_grade <- function(question, target, answer, model) {
  prompt <- paste0("You are assessing a submitted answer on a given task based on a criterion.\n\n",
    "[Task]: ", question, "\n[Submission]: ", answer, "\n[Criterion]: ", target, "\n\n",
    "Does the submission meet the criterion? Grade C if correct, P if partially correct, I if incorrect.")
  schema <- '{"type":"object","properties":{"grade":{"type":"string","enum":["C","P","I"]}},"required":["grade"],"additionalProperties":false}'
  cli_json(prompt, schema, model)$grade %||% "I"
}

# MCP config for one arm: ragnar's store, plus mycelium's tools for the mycelium arm. Both
# open the files read-only, so run.R must have closed its writable connections.
cli_mcp_config <- function(store_path, graph_path = NULL) {
  r <- function(code) list(command = file.path(R.home("bin"), "Rscript"), args = list("-e", code))
  servers <- list(store = r(sprintf(
    "ragnar::mcp_serve_store(ragnar::ragnar_store_connect('%s', read_only = TRUE), top_k = 6)", normalizePath(store_path))))
  if (!is.null(graph_path)) servers$graph <- r(sprintf(paste0(
    "suppressMessages(pkgload::load_all('%s', quiet = TRUE)); ",
    "s <- ragnar::ragnar_store_connect('%s', read_only = TRUE); ",
    "myc_mcp_server(myc_graph(s, backend = myc_backend_duckdb(path = '%s', read_only = TRUE)))"),
    normalizePath("."), normalizePath(store_path), normalizePath(graph_path)))
  path <- tempfile(fileext = ".json")
  writeLines(jsonlite::toJSON(list(mcpServers = servers), auto_unbox = TRUE), path)
  path
}

cli_model <- Sys.getenv("MYC_EVAL_MODEL", "claude-opus-5-5")
