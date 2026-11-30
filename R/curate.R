#' Who is acting
#'
#' Every change records an actor. The default is the `mycelium.actor` option, or
#' the system user.
#'
#' @param actor `"human:<name>"` or `"agent:<name>"`.
#' @returns The actor string.
#' @export
#' @examples
#' myc_actor("human:ana")
myc_actor <- function(actor = NULL) {
  actor <- actor %||% getOption("mycelium.actor") %||% paste0("human:", Sys.info()[["user"]])
  if (!is_string(actor) || !grepl("^(human|agent):.+", actor)) {
    myc_abort("{.arg actor} must look like {.val human:name} or {.val agent:name}.", "actor")
  }
  actor
}
