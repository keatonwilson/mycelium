# Downloads Form 8-K Item 5.02 sections (officer and director changes) from SEC EDGAR
# into inst/extdata/sec-8k, for the examples.
#
#   SEC_USER_AGENT="your-app you@example.com" Rscript data-raw/sec-8k.R
#
# EDGAR public filings are free to access and reuse:
# https://www.sec.gov/about/webmaster-frequently-asked-questions
# The SEC asks automated clients to identify themselves and keep under 10 requests a second.

agent <- Sys.getenv("SEC_USER_AGENT")
if (!nzchar(agent)) stop("Set SEC_USER_AGENT to a name and contact email, as the SEC asks.")
out <- "inst/extdata/sec-8k"
unlink(out, recursive = TRUE)
dir.create(out, recursive = TRUE)

companies <- c(INTC = 50863, BA = 12927, SBUX = 829224, NKE = 320187, DIS = 1744489, TGT = 27419)
from <- as.Date("2024-01-01")
to <- as.Date("2026-06-30")
per_company <- 10

get <- function(url) {
  Sys.sleep(0.25)
  httr2::request(url) |> httr2::req_user_agent(agent) |> httr2::req_retry(max_tries = 3) |> httr2::req_perform()
}

# The text of Item 5.02, up to the next item or the signatures.
item_502 <- function(html) {
  text <- rvest::html_text2(rvest::read_html(html))
  text <- gsub(" ", " ", text)
  start <- regexpr("Item\\s*5\\.02", text, ignore.case = TRUE)
  if (start < 0) return(NA_character_)
  rest <- substr(text, start, nchar(text))
  stop_at <- regexpr("\n\\s*(Item\\s*[0-9]+\\.[0-9]+|SIGNATURES?)\\b", substr(rest, 20, nchar(rest)), ignore.case = TRUE)
  if (stop_at > 0) rest <- substr(rest, 1, stop_at + 18)
  rest <- gsub("[ \t]+", " ", rest)
  trimws(gsub("\n\\s*\n+", "\n\n", rest))
}

manifest <- list()
for (ticker in names(companies)) {
  cik <- companies[[ticker]]
  sub <- httr2::resp_body_json(get(sprintf("https://data.sec.gov/submissions/CIK%010d.json", cik)), simplifyVector = TRUE)
  r <- as.data.frame(sub$filings$recent)
  r <- r[r$form %in% c("8-K", "8-K/A") & grepl("5.02", r$items) &
    as.Date(r$filingDate) >= from & as.Date(r$filingDate) <= to, ]
  r <- utils::head(r[order(r$filingDate), ], per_company)
  for (i in seq_len(nrow(r))) {
    acc <- gsub("-", "", r$accessionNumber[i])
    url <- sprintf("https://www.sec.gov/Archives/edgar/data/%d/%s/%s", cik, acc, r$primaryDocument[i])
    text <- item_502(httr2::resp_body_string(get(url)))
    if (is.na(text)) next
    file <- sprintf("%s-%s-%s.md", r$filingDate[i], ticker, r$accessionNumber[i])
    writeLines(c(sprintf("# %s, Form %s filed %s", sub$name, r$form[i], r$filingDate[i]), "", text), file.path(out, file))
    manifest[[length(manifest) + 1]] <- data.frame(file = file, company = sub$name, ticker = ticker, cik = cik,
      form = r$form[i], filed = r$filingDate[i], report_date = r$reportDate[i], url = url)
  }
  message(ticker, ": ", nrow(r), " filings")
}
utils::write.csv(do.call(rbind, manifest), file.path(out, "manifest.csv"), row.names = FALSE)
