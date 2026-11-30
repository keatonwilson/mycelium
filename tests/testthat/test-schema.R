test_that("a schema round-trips through JSON", {
  s <- test_schema()
  r <- schema_from_json(schema_to_json(s))
  expect_equal(schema_hash(r), schema_hash(s))
  expect_equal(names(r@entities), names(s@entities))
  expect_false(r@entities$Client@properties$industry@required)
  expect_equal(r@relations$PAUSED@to, "Study")
})

test_that("enums, arrays and nested objects round-trip", {
  t <- ellmer::type_object(
    "desc", name = ellmer::type_string(),
    size = ellmer::type_enum(c("s", "m"), required = FALSE),
    tags = ellmer::type_array(ellmer::type_object(k = ellmer::type_integer()))
  )
  expect_equal(type_from_list(type_to_list(t)), t)
})

test_that("invalid schemas are rejected with a classed error", {
  thing <- ellmer::type_object(name = ellmer::type_string())
  err <- "mycelium_error_schema"
  expect_error(myc_schema(list(A = thing), list(R = myc_relation("A", "B"))), class = err)
  expect_error(myc_schema(list(A = ellmer::type_object(x = ellmer::type_string())), list()), class = err)
  expect_error(myc_schema(list(thing), list()), class = err)
  expect_error(
    myc_schema(list(A = ellmer::type_object(name = ellmer::type_string(), x = ellmer::type_ignore())), list()),
    class = err
  )
})
