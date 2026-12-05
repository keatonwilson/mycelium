myc_relation_class <- new_class("myc_relation", properties = list(
  from = S7::class_character,
  to = S7::class_character,
  description = S7::class_any,
  attributes = S7::class_any,
  one_per = S7::class_any
))

myc_schema_class <- new_class("myc_schema", properties = list(
  entities = S7::class_list,
  relations = S7::class_list
))

#' Define what the graph can contain
#'
#' A schema lists the entity types and relations the graph may hold. Extraction
#' is restricted to it, and it is stored with the graph.
#'
#' @param entities Named list of [ellmer::type_object()]. Each needs a `name` string.
#' @param relations Named list of `myc_relation()`.
#' @param from,to Entity type names the relation may start from and point to.
#' @param description What the relation means, shown to the model.
#' @param attributes Optional [ellmer::type_object()] of extra fields.
#' @param one_per `"from"` or `"to"` when the relation holds one value at a time for
#'   that end: `myc_relation("Person", "Company", one_per = "to")` says a company has one
#'   CEO at a time. A new value then closes the previous one, following the usual trust
#'   rules, without relying on the model to call them contradictory, and restating the
#'   same pair counts as the same fact. Two values starting the same day are both
#'   marked contested. `c("from", "to")` holds at both ends: a company has one CEO and a
#'   person is CEO of one company. `NULL` (the default) allows several at once.
#' @returns A schema or relation object.
#' @export
#' @examples
#' myc_schema(
#'   entities = list(
#'     Client = ellmer::type_object(name = ellmer::type_string()),
#'     Study = ellmer::type_object(name = ellmer::type_string())
#'   ),
#'   relations = list(COMMISSIONED = myc_relation("Client", "Study"))
#' )
myc_schema <- function(entities, relations = list()) {
  if (!is.list(entities) || length(entities) == 0 || !is_named(entities)) {
    myc_abort("{.arg entities} must be a non-empty named list.", "schema")
  }
  if (!is.list(relations) || (length(relations) > 0 && !is_named(relations))) {
    myc_abort("{.arg relations} must be a named list.", "schema")
  }
  purrr::iwalk(entities, function(type, nm) {
    ok <- S7::S7_inherits(type, ellmer::TypeObject) &&
      S7::S7_inherits(type@properties$name, ellmer::TypeBasic) &&
      type@properties$name@type == "string"
    if (!ok) {
      myc_abort("Entity {.val {nm}} must be a {.fn type_object} with a {.field name} string.", "schema")
    }
    type_to_list(type)
  })
  purrr::iwalk(relations, function(rel, nm) {
    if (!S7::S7_inherits(rel, myc_relation_class)) {
      myc_abort("Relation {.val {nm}} must come from {.fn myc_relation}.", "schema")
    }
    unknown <- setdiff(c(rel@from, rel@to), names(entities))
    if (length(unknown) > 0) {
      myc_abort("Relation {.val {nm}} uses unknown entity type{?s} {.val {unknown}}.", "schema")
    }
  })
  myc_schema_class(entities = entities, relations = relations)
}

#' @rdname myc_schema
#' @export
myc_relation <- function(from, to, description = NULL, attributes = NULL, one_per = NULL) {
  if (!is_character(from) || !is_character(to) || !length(from) || !length(to)) {
    myc_abort("{.arg from} and {.arg to} must be entity type names.", "schema")
  }
  if (!is.null(attributes)) type_to_list(attributes)
  if (!is.null(one_per) && !(is_character(one_per) && length(one_per) > 0 &&
    all(one_per %in% c("from", "to")) && !anyDuplicated(one_per))) {
    myc_abort("{.arg one_per} must be {.val from}, {.val to}, both, or NULL.", "schema")
  }
  # One order, so the schema hash doesn't depend on how the ends were listed.
  if (!is.null(one_per)) one_per <- intersect(c("from", "to"), one_per)
  myc_relation_class(from = from, to = to, description = description, attributes = attributes, one_per = one_per)
}

# Plain lists rather than serialized S7 objects, so the file outlives ellmer's class layout.
type_to_list <- function(type) {
  base <- list(description = type@description, required = type@required)
  if (S7::S7_inherits(type, ellmer::TypeBasic)) {
    c(list(kind = type@type), base)
  } else if (S7::S7_inherits(type, ellmer::TypeEnum)) {
    c(list(kind = "enum", values = as.list(type@values)), base)
  } else if (S7::S7_inherits(type, ellmer::TypeArray)) {
    c(list(kind = "array", items = type_to_list(type@items)), base)
  } else if (S7::S7_inherits(type, ellmer::TypeObject)) {
    c(list(kind = "object", properties = purrr::map(type@properties, type_to_list)), base)
  } else {
    myc_abort("{.cls {class(type)[1]}} can't be used in a schema.", "schema")
  }
}

type_from_list <- function(x) {
  desc <- x$description
  req <- x$required
  switch(x$kind,
    object = ellmer::type_object(
      .description = desc, !!!purrr::map(x$properties, type_from_list), .required = req
    ),
    array = ellmer::type_array(type_from_list(x$items), desc, req),
    enum = ellmer::type_enum(as.character(unlist(x$values)), desc, req),
    string = ellmer::type_string(desc, req),
    integer = ellmer::type_integer(desc, req),
    number = ellmer::type_number(desc, req),
    boolean = ellmer::type_boolean(desc, req)
  )
}

to_json <- function(x) {
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", digits = NA))
}

from_json <- function(x) jsonlite::fromJSON(x, simplifyVector = FALSE)

schema_to_json <- function(schema) {
  to_json(list(
    entities = purrr::map(schema@entities, type_to_list),
    relations = purrr::map(schema@relations, function(r) {
      rlang::list2(
        from = as.list(r@from), to = as.list(r@to), description = r@description,
        attributes = if (!is.null(r@attributes)) type_to_list(r@attributes),
        # Only written when set, so existing schemas keep their hash.
        !!!(if (!is.null(r@one_per)) list(one_per = r@one_per))
      )
    })
  ))
}

schema_from_json <- function(json) {
  x <- from_json(json)
  myc_schema(
    purrr::map(x$entities, type_from_list),
    purrr::map(x$relations, function(r) {
      myc_relation(
        as.character(unlist(r$from)), as.character(unlist(r$to)), r$description,
        if (!is.null(r$attributes)) type_from_list(r$attributes),
        if (!is.null(r$one_per)) as.character(unlist(r$one_per))
      )
    })
  )
}

schema_hash <- function(schema) hash(schema_to_json(schema))
