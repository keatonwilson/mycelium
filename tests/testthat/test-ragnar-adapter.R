test_that("the store shape mycelium depends on is unchanged", {
  store <- local_store()
  expect_true(all(c("con", "embed", "version", "location") %in% S7::prop_names(store)))
  expect_true(all(
    c("origin", "doc_id", "chunk_id", "start", "end", "context", "text") %in%
      DBI::dbListFields(store@con, "chunks")
  ))
})

test_that("editing a document changes only the edited chunks' hashes", {
  store <- local_store()
  base <- paste0("# Acme\n\n", paste(sprintf("Paragraph %d says Acme commissioned study number %d for its team.", 1:8, 1:8), collapse = "\n\n"))
  add_doc(store, base, "a.md")
  before <- store_chunks(store)
  add_doc(store, paste0(base, "\n\nA new closing paragraph."), "a.md")
  after <- store_chunks(store)
  expect_length(intersect(before$chunk_ref, after$chunk_ref), 0)
  expect_gte(length(intersect(before$content_hash, after$content_hash)), nrow(before) - 1)
})

test_that("the same text in two documents has two hashes", {
  store <- local_store()
  add_doc(store, "Identical text.", "a.md")
  add_doc(store, "Identical text.", "b.md")
  expect_length(unique(store_chunks(store)$content_hash), 2)
})
