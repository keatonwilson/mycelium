# Self-check for cli.R with a stub runner: no claude process is started.
#   Rscript inst/eval/test-cli.R
suppressMessages(pkgload::load_all(quiet = TRUE))
source("inst/eval/cli.R")
stub <- function(out) function(args) { seen <<- args; out }
seen <- NULL
schema <- '{"type":"object"}'

options(myc_eval.cli_runner = stub('{"structured_output":{"a":"x"},"result":""}'))
stopifnot(identical(cli_json("p", schema, "m"), list(a = "x")))
stopifnot("--strict-mcp-config" %in% seen, "--disable-slash-commands" %in% seen, !"--bare" %in% seen)
stopifnot(identical(seen[[which(seen == "--tools") + 1]], ""))
# Plugin hooks (SessionStart) would add the user's own instructions to every answer.
stopifnot(grepl("disableAllHooks", seen[[which(seen == "--settings") + 1]]))

options(myc_eval.cli_runner = stub("not json"))
stopifnot(is.null(cli_json("p", schema, "m")))
options(myc_eval.cli_runner = function(args) stop("timeout"))
stopifnot(is.null(cli_json("p", schema, "m")))

# A failed prompt is NULL in its slot, like llm_extract().
options(myc_eval.cli_runner = function(args) {
  p <- args[[2]]
  if (p == "bad") "{}" else '{"structured_output":{"ok":true}}'
})
type <- ellmer::type_object(ok = ellmer::type_boolean())
out <- cli_extract(NULL, c("one", "bad", "three"), type)
stopifnot(length(out) == 3, is.null(out[[2]]), isTRUE(out[[3]]$ok))
stopifnot(grepl('"ok"', cli_schema(type)))

options(myc_eval.cli_runner = stub('{"structured_output":{"grade":"P"}}'))
stopifnot(identical(cli_grade("q", "t", "a", "m"), "P"))
options(myc_eval.cli_runner = stub('{"result":"An answer."}'))
stopifnot(identical(cli_answer("q", "cfg.json", "m", "sys"), "An answer."))
stopifnot("cfg.json" %in% seen)
# The subscription, not the API key .Renviron sets, must pay for claude -p.
Sys.setenv(ANTHROPIC_API_KEY = "sk-test")
stopifnot(!"ANTHROPIC_API_KEY" %in% names(cli_env()), "PATH" %in% names(cli_env()))
# Claude Code saves a tool result over roughly 50KB to a file; the answering agent may Read
# those files and nothing else: not session transcripts, not the repo's answer key.
cfg <- jsonlite::fromJSON(cli_mcp_config(tempfile()), simplifyVector = FALSE)
stopifnot(grepl("top_k = 6", cfg$mcpServers$store$args[[2]], fixed = TRUE))
options(myc_eval.cli_runner = stub('{"result":"x"}'))
cli_answer("q", "cfg.json", "m", "sys")
stopifnot(identical(seen[[which(seen == "--tools") + 1]], "Read"))
rule <- grep("^Read\\(", seen, value = TRUE)
stopifnot(length(rule) == 1, grepl("/tool-results/", rule, fixed = TRUE))
stopifnot(!startsWith(normalizePath(cli_wd()), normalizePath(".")))
cat("cli.R self-check passed\n")
