dead_chat <- function() {
  ellmer::chat_openai_compatible(base_url = "http://localhost:1", name = "x", model = "m", credentials = function() "k")
}

test_that("failed requests don't throw: the first carries its error, and the chat is left alone", {
  chat <- dead_chat()
  withr::local_options(ellmer_max_tries = 1)
  out <- llm_extract(chat, c("a", "b"), extraction_type(test_schema()))
  expect_s3_class(out[[1]], "error")
  expect_null(out[[2]])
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

test_that("failed prompts are retried one by one until one still fails", {
  local_mocked_bindings(parallel_chat_structured = function(...) list(NULL, list(Client = list()), NULL, NULL), .package = "ellmer")
  tries <- 0
  local_mocked_bindings(check_chat = function(chat) invisible(),
    fresh_chat = function(chat) list(chat_structured = function(...) {
      tries <<- tries + 1
      if (tries == 1) list(Client = list()) else stop("HTTP 529 Overloaded")
    }))
  r <- llm_extract(NULL, list("a", "b", "c", "d"), NULL)
  expect_equal(r[[1]], list(Client = list()))
  expect_s3_class(r[[3]], "error")
  expect_null(r[[4]])
  expect_equal(tries, 2)
})

test_that("a failed extraction reports the API's reason, not just that it failed", {
  # ellmer returns NULL for a failed request; one retry on its own surfaces the error.
  local_mocked_bindings(parallel_chat_structured = function(...) list(list(Client = list()), NULL, NULL), .package = "ellmer")
  local_mocked_bindings(check_chat = function(chat) invisible(),
    fresh_chat = function(chat) list(chat_structured = function(...) stop("HTTP 400: Reduce the number of optional parameters")))
  r <- llm_extract(NULL, list("a", "b", "c"), NULL)
  expect_s3_class(r[[2]], "error")
  expect_null(r[[3]])
  err <- expect_error(parse_extraction(r[[2]], test_schema(), "x", now_utc()), class = "mycelium_error_extract")
  expect_match(conditionMessage(err$parent), "optional parameters")
})
