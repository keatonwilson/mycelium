myc_abort <- function(message, class, ..., call = caller_env(), .envir = caller_env()) {
  cli::cli_abort(message, class = paste0("mycelium_error_", class), ..., call = call, .envir = .envir)
}

the <- new.env(parent = emptyenv())
the$id <- 0
the$force_propose <- FALSE

# Hash-based so that creating ids never advances the user's RNG.
new_id <- function(prefix) {
  the$id <- the$id + 1
  paste0(prefix, "_", substr(hash(list(Sys.time(), Sys.getpid(), tempdir(), the$id)), 1, 16))
}

now_utc <- function() as_utc(Sys.time())

as_utc <- function(x, end_of_day = FALSE, call = caller_env()) {
  date_only <- inherits(x, "Date") ||
    (is.character(x) && all(grepl("^\\d{4}-\\d{2}-\\d{2}$", x)))
  out <- tryCatch(
    if (date_only) {
      as.POSIXct(format(as.Date(x)), tz = "UTC")
    } else if (is.character(x)) {
      as.POSIXct(sub("Z$", "", sub("T", " ", x)), tz = "UTC")
    } else if (inherits(x, "POSIXt")) {
      as.POSIXct(x)
    },
    error = function(e) NULL
  )
  if (is.null(out) || anyNA(out)) {
    myc_abort("Can't interpret {.val {x}} as a date or time.", "time", call = call)
  }
  attr(out, "tzone") <- "UTC"
  if (date_only && end_of_day) out <- out + 86400 - 1e-3
  out
}

norm_name <- function(x) trimws(gsub("\\s+", " ", tolower(x)))
