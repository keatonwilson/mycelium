#' @include utils.R schema.R backend.R
NULL

myc_graph_class <- new_class("myc_graph", package = "mycelium", properties = list(
  store = S7::class_any,
  con = S7::class_any,
  schema = myc_schema_class,
  chat = S7::class_any,
  backend = myc_backend
))

#' Open or create a context graph
#'
#' @param store A ragnar store. Read-only is fine unless the graph is colocated.
#' @param schema A [myc_schema()]. Required when creating a graph; afterwards it is
#'   read from the file, and passing a different one is an error.
#' @param chat An ellmer chat used for extraction. It is cloned for each call and
#'   never modified. Not needed for reading or curating.
#' @param backend Where the graph lives, see [myc_backend_duckdb()].
#' @param g A graph.
#' @returns A graph handle. `myc_close()` releases the file lock and never closes
#'   the ragnar store.
#' @export
myc_graph <- function(store, schema = NULL, chat = NULL, backend = myc_backend_duckdb()) {
  check_store(store)
  if (!is.null(schema) && !S7::S7_inherits(schema, myc_schema_class)) {
    myc_abort("{.arg schema} must come from {.fn myc_schema}.", "schema")
  }
  con <- backend_open(backend, store)
  ok <- FALSE
  on.exit(if (!ok && backend_owns(backend)) DBI::dbDisconnect(con, shutdown = TRUE))

  if (!"myc_meta" %in% DBI::dbListTables(con)) {
    if (is.null(schema)) {
      myc_abort("A new graph needs a {.arg schema}.", "schema")
    }
    create_tables(con, schema, store)
  }
  version <- meta_get(con, "schema_version")
  if (identical(as.integer(version), 1L)) {
    if (isTRUE(backend@read_only)) {
      myc_abort(c("This graph uses file format 1 and is open read-only, so it can't be upgraded to format {schema_version}.",
        i = "Open it writable once to upgrade it."), "version")
    }
    DBI::dbWithTransaction(con, {
      purrr::walk(migrate_v1, \(x) DBI::dbExecute(con, x))
      meta_set(con, "schema_version", schema_version)
    })
    version <- schema_version
  }
  if (!identical(as.integer(version), schema_version)) {
    myc_abort("This graph uses file format {version}; this mycelium reads {schema_version}.", "version")
  }
  stored <- schema_from_json(meta_get(con, "ontology"))
  if (!is.null(schema) && schema_hash(schema) != schema_hash(stored)) {
    myc_abort(c(
      "{.arg schema} differs from the one stored in this graph.",
      i = "Changing a schema after creation isn't supported yet."
    ), "schema")
  }
  if (meta_get(con, "embed_fingerprint") != embed_fingerprint(store_embed(store))) {
    myc_abort("The store's embedding function differs from the one this graph was built with.", "embed")
  }
  ok <- TRUE
  myc_graph_class(store = store, con = con, schema = stored, chat = chat, backend = backend)
}

create_tables <- function(con, schema, store, call = caller_env()) {
  tryCatch(
    DBI::dbWithTransaction(con, {
      purrr::walk(ddl, \(x) DBI::dbExecute(con, x))
      meta_set(con, "schema_version", schema_version)
      meta_set(con, "ontology", schema_to_json(schema))
      meta_set(con, "embed_fingerprint", embed_fingerprint(store_embed(store)))
      meta_set(con, "fts_dirty", TRUE)
    }),
    error = function(e) {
      if (grepl("read-only", conditionMessage(e), fixed = TRUE)) {
        myc_abort(c(
          "The ragnar store is read-only, so the graph can't be created inside it.",
          i = "Connect with {.code ragnar_store_connect(read_only = FALSE)}, or drop {.code colocate = TRUE}."
        ), "read_only", call = call)
      }
      cnd_signal(e)
    }
  )
}

#' @rdname myc_graph
#' @export
myc_close <- function(g) {
  if (backend_owns(g@backend) && DBI::dbIsValid(g@con)) {
    DBI::dbDisconnect(g@con, shutdown = TRUE)
  }
  invisible(g)
}
