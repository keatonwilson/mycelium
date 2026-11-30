#' @keywords internal
#' @import rlang
#' @importFrom S7 new_class new_generic new_property method method<- S7_dispatch
#' @importFrom tibble tibble as_tibble
#' @importFrom duckdb duckdb
#' @importFrom dbplyr sql
#' @importFrom ragnar ragnar_store_connect
"_PACKAGE"

.onLoad <- function(libname, pkgname) {
  S7::methods_register()
}
