test_that("a Date as_of covers the whole day, an episode Date starts it", {
  noon <- as.POSIXct("2026-11-30 12:00:00", tz = "UTC")
  expect_gt(as_utc(as.Date("2026-11-30"), end_of_day = TRUE), noon)
  expect_lt(as_utc(as.Date("2026-11-30")), noon)
  expect_gt(as_utc("2026-11-30", end_of_day = TRUE), noon)
})

test_that("local times convert to UTC and bad times error", {
  x <- as.POSIXct("2026-11-30 12:00:00", tz = "America/Phoenix")
  expect_equal(as_utc(x), as.POSIXct("2026-11-30 19:00:00", tz = "UTC"))
  expect_error(as_utc("not a date"), class = "mycelium_error_time")
  expect_error(as_utc(NA), class = "mycelium_error_time")
})

test_that("ids are prefixed, unique and leave the RNG alone", {
  set.seed(1); a <- runif(1)
  set.seed(1); ids <- replicate(50, new_id("ent")); b <- runif(1)
  expect_equal(a, b)
  expect_length(unique(ids), 50)
  expect_match(ids, "^ent_[0-9a-f]{16}$")
})

test_that("norm_name folds case and whitespace", {
  expect_equal(norm_name("  N&WR \n Inc. "), "n&wr inc.")
})
