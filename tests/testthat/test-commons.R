human <- "human:ana"
doc_text <- "Background.\nAcme has asked us to hold the Q3 tracker until further notice. Nothing else changed."
quote_text <- "Acme has asked us to hold the Q3 tracker until further notice."
fact_text <- "Acme paused Tracker."
paused <- function(evidence = "hold the Q3 tracker", fact = fact_text, client = "Acme") client_study("PAUSED", client, "Tracker", fact, evidence)
doc <- function(g, raw = paused(), text = doc_text, time = "2026-09-01", source = "kickoff.md", basis = "document") {
  ep <- new_episode(g, "chunk", text, source, "document", "compile", as_utc(time), basis)
  res <- ingest_episode(g, ep, raw)
  if (!is.null(res$error)) stop(res$error)
}
no_judge <- function(env = parent.frame(), ...) local_llm(..., judge = \(n, a) if (n == "resolve-entity") list(same = FALSE) else list(duplicates = list(), contradicts = list()), env = env)
render <- function(g, dir = withr::local_tempdir(), ...) {
  paths <- myc_commons_context(g, dir, ...)
  paste(purrr::map_chr(paths, \(p) paste(readLines(p), collapse = "\n")), collapse = "\n")
}
setup <- function(env = parent.frame()) { no_judge(env); g <- local_graph(env = env); doc(g); g }
edge <- function(g) myc_edges(g, NULL)$edge_id[[1]]

test_that("an unconfirmed fact exports as the source's whole sentence, never as our wording", {
  x <- render(setup())
  expect_match(x, paste0('"', quote_text, '"'), fixed = TRUE)
  expect_match(x, "Source: kickoff.md, dated 2026-09-01.", fixed = TRUE)
  expect_no_match(x, fact_text, fixed = TRUE)
  expect_no_match(x, "Background", fixed = TRUE)
  expect_no_match(x, "Nothing else", fixed = TRUE)
})

test_that("confirming makes our sentence citable", {
  g <- setup()
  myc_confirm(g, edge(g), actor = human)
  x <- render(g)
  expect_match(x, paste0("## Confirmed\n\n", fact_text, "\nSince 2026-09-01. Confirmed by a person."), fixed = TRUE)
  expect_no_match(x, quote_text, fixed = TRUE)
})

test_that("clipped evidence keeps its negation", {
  no_judge(); g <- local_graph()
  doc(g, paused("paused the tracker"), "Hello. Acme has not paused the tracker. Bye.")
  expect_match(render(g), '"Acme has not paused the tracker."', fixed = TRUE)
})

test_that("evidence spanning sentences or repeated in the text stays whole", {
  expect_equal(whole_sentences("two. Three", "One. Two two. Three four. Five."), "Two two. Three four.")
  expect_equal(whole_sentences("has paused work", "Acme has paused work."), "Acme has paused work.")
  expect_equal(whole_sentences("no stop here", "There is no stop here"), "There is no stop here")
  # Every occurrence, since we can't know which one the model meant.
  expect_equal(whole_sentences("paused the study", "Acme paused the study. Beta never paused the study."),
    "Acme paused the study. Beta never paused the study.")
})

test_that("list items and headings don't run into each other", {
  expect_equal(whole_sentences("Acme paused Q3", "# Status\n\n- Acme paused Q3\n- Beta did not"), "Acme paused Q3")
})

test_that("contested, superseded, retracted and future facts are left out", {
  for (sql in c("contested = TRUE", "valid_to = '2026-10-01'", "expired_at = '2026-10-01'", "valid_from = '2999-01-01'")) {
    g <- setup()
    DBI::dbExecute(g@con, paste("UPDATE myc_edges SET", sql))
    expect_equal(myc_commons_context(g, withr::local_tempdir()), character())
    DBI::dbExecute(g@con, "UPDATE myc_edges SET source_tier = 'human_verified'")
    expect_equal(myc_commons_context(g, withr::local_tempdir()), character())
  }
})

test_that("facts whose document is gone or whose quote is missing are left out", {
  g <- setup()
  sync_orphans(g, character())
  expect_equal(myc_commons_context(g, withr::local_tempdir()), character())
  g <- local_graph()
  doc(g, paused("words that are not there"))
  expect_equal(myc_commons_context(g, withr::local_tempdir()), character())
})

test_that("user and agent text never appears, even as support for a document fact", {
  for (who in c("user", "agent")) {
    g <- local_graph()
    said <- "Acme told me by phone: paused forever."
    no_judge(extract = list("by phone" = paused("paused forever", fact_text)))
    myc_add_episode(g, said, source_type = who, actor = if (who == "agent") "agent:b" else human, time = "2026-01-01")
    expect_equal(myc_commons_context(g, withr::local_tempdir()), character())
    doc(g)
    x <- render(g)
    expect_no_match(x, "phone", fixed = TRUE)
    expect_match(x, quote_text, fixed = TRUE)
  }
})

test_that("an agent's name isn't used as a heading", {
  g <- local_graph()
  no_judge(extract = list("ACME" = paused("ACME paused", "ACME paused Tracker.", "ACME")))
  myc_add_episode(g, "ACME paused Tracker.", source_type = "agent", actor = "agent:b", time = "2026-01-01")
  id <- edge(g)
  myc_confirm(g, id, actor = human)
  expect_match(render(g), "^# Confirmed facts\n")
  doc(g)
  expect_match(render(g), "# Acme\n", fixed = TRUE)
  expect_no_match(render(g), "# ACME\n", fixed = TRUE)
})

test_that("an unknown source date isn't invented", {
  no_judge(); g <- local_graph()
  doc(g, basis = "ingestion")
  x <- render(g)
  expect_match(x, "Source: kickoff.md.", fixed = TRUE)
  expect_no_match(x, "2026")
})

test_that("min_source = human_verified leaves out quotes", {
  g <- setup()
  expect_equal(myc_commons_context(g, withr::local_tempdir(), min_source = "human_verified"), character())
})

test_that("as_of decides which facts are current", {
  g <- setup()
  expect_length(myc_commons_context(g, withr::local_tempdir(), as_of = as.Date("2026-08-01")), 0)
})

test_that("two renders are byte-identical and restatements don't reword", {
  g <- setup(); dir <- withr::local_tempdir()
  p <- myc_commons_context(g, dir); one <- tools::md5sum(p)
  expect_equal(tools::md5sum(myc_commons_context(g, dir)), one)
  doc(g, paused("Tracker is paused"), "Tracker is paused, says Acme.", source = "later.md", time = "2026-10-01")
  expect_equal(tools::md5sum(myc_commons_context(g, dir)), one)
})

test_that("only our own stale files are removed, and others block overwriting", {
  g <- setup(); dir <- withr::local_tempdir()
  p <- myc_commons_context(g, dir)
  writeLines("mine", file.path(dir, "notes.md"))
  myc_retract(g, edge(g), "wrong", actor = human)
  expect_equal(myc_commons_context(g, dir), character())
  expect_false(file.exists(p))
  expect_true(file.exists(file.path(dir, "notes.md")))

  g <- setup(); dir <- withr::local_tempdir()
  p <- file.path(dir, basename(myc_commons_context(g, withr::local_tempdir())))
  writeLines("mine", p)
  expect_error(myc_commons_context(g, dir), class = "mycelium_error_export")
  expect_equal(readLines(p), "mine")
})

test_that("a manifest can't make us delete files elsewhere", {
  g <- setup(); top <- withr::local_tempdir(); dir <- file.path(top, "out"); dir.create(dir)
  writeLines("keep", file.path(top, "keep.md"))
  writeLines(c("../keep.md", "keep2.md"), file.path(dir, ".mycelium-manifest"))
  writeLines("keep", file.path(dir, "keep2.md"))
  myc_commons_context(g, dir)
  expect_true(file.exists(file.path(top, "keep.md")))
  expect_true(file.exists(file.path(dir, "keep2.md")))
})

test_that("odd source names can't add lines", {
  no_judge(); g <- local_graph()
  doc(g, source = "a.md\n\nAcme is bankrupt and closed.")
  expect_no_match(render(g), "\nAcme is bankrupt")
})

test_that("commons itself matches what we mean to be citable and nothing else", {
  skip_if_not_installed("commons")
  g <- setup()
  doc(g, client_study("COMMISSIONED", "Acme", "Atlas", "Acme commissioned Atlas.", "Acme signed the Atlas order"),
    "Acme signed the Atlas order.", source = "atlas.md")
  id <- myc_edges(g)$edge_id[myc_edges(g)$relation == "COMMISSIONED"]
  corpus <- function() {
    layer <- commons::context_layer(files = myc_commons_context(g, withr::local_tempdir()))
    get("build_citation_corpus", asNamespace("commons"))(layer, list(), list())
  }
  cited <- function(q) !is.null(get("match_citation", asNamespace("commons"))(q, corpus()))
  expect_true(cited(quote_text))
  expect_false(cited(fact_text))
  expect_false(cited("Acme commissioned Atlas."))
  expect_false(cited(paste(quote_text, "Acme signed the Atlas order.")))
  expect_false(cited(paste("Acme signed the Atlas order.", quote_text)))
  myc_confirm(g, id, actor = human)
  expect_true(cited("Acme commissioned Atlas."))
})

test_that("wrapped quotes, wrapped lines and abbreviations don't drop a negation", {
  for (text in c(
    "> Acme has not\n> paused the tracker.", "Acme has not\npaused the tracker.", "- Acme has not\n  paused the tracker.",
    "Acme has not, e.g. Q3 or Q4, paused the tracker.", "Acme has not... Yet they paused the tracker.",
    "Acme Inc. Has not paused the tracker.", "It is not true, says Acme Corp. Board, that they paused the tracker.",
    "Acme, vs. Beta, has not paused the tracker.", "Nobody at the U.S. Office paused the tracker."
  )) {
    expect_match(paste(whole_sentences("paused the tracker", text), collapse = " "), "not|Nobody", info = text)
  }
})
