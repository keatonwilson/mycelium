# One real call through ellmer, checking that what comes back is what parse_extraction()
# expects. Skipped on CRAN and without a key; costs about a cent.
test_that("a live extraction parses and grounds", {
  skip_on_cran()
  skip_if(!nzchar(Sys.getenv("ANTHROPIC_API_KEY")), "no ANTHROPIC_API_KEY")
  chat <- ellmer::chat_anthropic(model = "claude-opus-5-5", params = ellmer::params(reasoning_effort = "low"), echo = "none")
  g <- local_graph(chat = chat)
  text <- "As of 2026-03-01, Acme Corp's account contact is Jordan Rivera. Acme paused the Tracker study on 2026-04-15."
  ep <- new_episode(g, "text", text, "live", "user", "human:test", as_utc("2026-05-01"), "supplied")
  raw <- llm_extract(chat, extraction_prompt(g, ep), extraction_type(g@schema))[[1]]
  x <- parse_extraction(raw, g@schema, text, ep$episode_time)
  expect_true(all(c("Acme Corp", "Jordan Rivera") %in% x$entities$name))
  expect_setequal(x$facts$relation, c("CONTACT", "PAUSED"))
  expect_true(all(x$facts$grounded))
  expect_equal(x$facts$valid_from[x$facts$relation == "PAUSED"], as_utc("2026-04-15"))
  judged <- llm_judge(chat, "resolve-entity",
    ellmer::type_object(same = ellmer::type_boolean("TRUE only if both names are the same entity")),
    type = "Client", name = "Acme Corporation", text = text, candidate = "Acme Corp", about = "(nothing yet)")
  expect_true(isTRUE(judged$same))
})
