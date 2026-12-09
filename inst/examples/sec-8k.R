# Builds a graph of executive and board changes from SEC 8-K filings
# (inst/extdata/sec-8k), and asks it questions.
#
#   Rscript inst/examples/sec-8k.R [out_dir]
#
# Needs ANTHROPIC_API_KEY and a running Ollama with ragnar's default embedding model.
# Compiling the 56 filings costs a few dollars with Claude Opus 5.5 at low effort.

library(mycelium)
out <- commandArgs(trailingOnly = TRUE)[1]
if (is.na(out)) out <- "sec-8k-graph"
dir.create(out, showWarnings = FALSE)
files <- list.files(system.file("extdata", "sec-8k", package = "mycelium"), "\\.md$", full.names = TRUE)

schema <- myc_schema(
  entities = list(
    Company = ellmer::type_object(name = ellmer::type_string("Company name, without Inc., Corp. or Co.")),
    Person = ellmer::type_object(name = ellmer::type_string("Full name, without Mr. or Ms."))
  ),
  relations = list(
    CEO_OF = myc_relation("Person", "Company", "The person is the company's chief executive officer", one_per = c("from", "to")),
    CFO_OF = myc_relation("Person", "Company", "The person is the company's chief financial officer", one_per = "to"),
    CHAIR_OF = myc_relation("Person", "Company", "The person chairs the company's board", one_per = "to"),
    DIRECTOR_OF = myc_relation("Person", "Company", "The person is a member of the company's board"),
    OFFICER_OF = myc_relation("Person", "Company", "The person holds another executive officer role at the company",
      attributes = ellmer::type_object(title = ellmer::type_string("The role, as the filing names it")))
  )
)

store <- ragnar::ragnar_store_create(file.path(out, "store.duckdb"), embed = ragnar::embed_ollama(), overwrite = TRUE)
for (f in files) {
  doc <- ragnar::MarkdownDocument(paste(readLines(f), collapse = "\n"), origin = basename(f))
  ragnar::ragnar_store_insert(store, ragnar::markdown_chunk(doc))
}
ragnar::ragnar_store_build_index(store)

chat <- ellmer::chat_anthropic(model = "claude-opus-5-5", params = ellmer::params(reasoning_effort = "low"), echo = "none")
g <- myc_graph(store, schema, chat = chat, backend = myc_backend_duckdb(path = file.path(out, "graph.duckdb")))
print(myc_compile(g, dry_run = TRUE))
# A filing's date is the start of its file name.
print(myc_compile(g, time = function(chunks) as.Date(substr(basename(chunks$source), 1, 10))))
print(g)
print(ellmer::token_usage())
