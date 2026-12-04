dead_chat <- function() {
  ellmer::chat_openai_compatible(base_url = "http://localhost:1", name = "x", model = "m", credentials = function() "k")
}

test_that("a failed request is NULL, not an error, and leaves the chat alone", {
  chat <- dead_chat()
  withr::local_options(ellmer_max_tries = 1)
  out <- llm_extract(chat, c("a", "b"), extraction_type(test_schema()))
  expect_equal(out, list(NULL, NULL))
  expect_length(chat$get_turns(), 0)
})

test_that("calls without a chat error clearly", {
  expect_error(llm_extract(NULL, "a", NULL), class = "mycelium_error_chat")
  expect_error(llm_judge(NULL, "resolve-edge", NULL), class = "mycelium_error_chat")
})

test_that("every judgement renders to exactly one prompt holding all candidates", {
  g <- local_graph()
  prompts <- list()
  local_mocked_bindings(llm_judge = function(.chat, .prompt, .type, ...) {
    prompts <<- c(prompts, list(render_prompt(.prompt, ...)))
    list(duplicates = list(), contradicts = list(), same = FALSE)
  })
  cand <- tibble::tibble(fact = c("Fact A.", "Fact B."), valid_from = now_utc())
  judge_edge(g, "Fact C.", cand)
  expect_length(prompts[[1]], 1)
  expect_match(prompts[[1]], "1. Fact A.*2. Fact B.*Fact C")
})
