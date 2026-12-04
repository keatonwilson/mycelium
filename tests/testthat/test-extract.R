test_that("grounding needs a real quote of reasonable length", {
  text <- "On 2 April, Acme\n commissioned the “Brand Tracker” study."
  expect_true(is_grounded("Acme commissioned the \"Brand Tracker\" study", text))
  expect_false(is_grounded("Acme cancelled the study", text))
  expect_false(is_grounded("Acme", text))
  expect_false(is_grounded(NULL, text))
  expect_false(is_grounded("", text))
})

test_that("the extraction type has one array per entity type and relation", {
  type <- extraction_type(test_schema())
  expect_named(type@properties, c("Client", "Study", "Person", "COMMISSIONED", "PAUSED", "CONTACT"))
  expect_true("evidence" %in% names(type@properties$PAUSED@items@properties))
})

test_that("facts that break the schema are dropped and bad dates fall back", {
  raw <- client_study("PAUSED", "Acme", "Tracker", "Acme paused Tracker.", valid_from = "sometime", valid_to = NULL)
  raw$CONTACT <- list(list(from = "Tracker", to = "Acme", fact = "Wrong way round.", evidence = "Wrong way round."))
  x <- parse_extraction(raw, test_schema(), "Acme paused Tracker.", as_utc("2026-01-01"))
  expect_equal(x$facts$relation, "PAUSED")
  expect_equal(x$facts$valid_from, as_utc("2026-01-01"))
  expect_true(is.na(x$facts$valid_to))
  expect_true(x$facts$grounded)
})

test_that("an endpoint missing from the entity list is added when its type is unambiguous", {
  raw <- list(PAUSED = list(list(from = "Acme", to = "Tracker", fact = "Acme paused Tracker.", evidence = "x")))
  x <- parse_extraction(raw, test_schema(), "", now_utc())
  expect_setequal(x$entities$name, c("Acme", "Tracker"))
  expect_equal(nrow(x$facts), 1)
})

test_that("an empty extraction is valid and a malformed one errors", {
  expect_equal(nrow(parse_extraction(list(), test_schema(), "", now_utc())$facts), 0)
  expect_error(parse_extraction(NULL, test_schema(), "", now_utc()), class = "mycelium_error_extract")
})

test_that("the extraction prompt carries the text as data and the known names", {
  p <- render_prompt("extract",
    text = "BODY {{danger}}", context = "# Head", source = "a.md", time = "2026-01-01",
    schema = "S", known = "Acme Corp (Client)"
  )
  expect_match(p, "BODY {{danger}}", fixed = TRUE)
  expect_match(p, "Acme Corp (Client)", fixed = TRUE)
})

test_that("prompts can be overridden by option", {
  dir <- withr::local_tempdir()
  writeLines("custom {{text}}", file.path(dir, "extract.md"))
  withr::local_options(mycelium.prompt_dir = dir)
  expect_match(render_prompt("extract", text = "hi"), "custom hi")
})
