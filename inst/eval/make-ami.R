# Builds the AMI meeting set: 12 transcripts from three AMI scenario series, as speaker
# turns in Markdown. Run once by hand; the output is committed.
#
#   Rscript inst/eval/make-ami.R [download_dir]
#
# The AMI Meeting Corpus (https://groups.inf.ed.ac.uk/ami/) is CC BY 4.0; see ami/NOTICE.md.
# AMI meetings have no usable calendar dates (each series happened in one day), so each
# series gets synthetic dates a week apart, which the eval reads from the file names.

`%|%` <- function(x, y) if (is.na(x) || !nzchar(x)) y else x
args <- commandArgs(trailingOnly = TRUE)
dl <- args[1] %|% file.path(tempdir(), "ami")
url <- "https://groups.inf.ed.ac.uk/ami/AMICorpusAnnotations/ami_public_manual_1.6.2.zip"
zip <- file.path(dl, basename(url))
src <- file.path(dl, "manual")
if (!dir.exists(src)) {
  dir.create(dl, recursive = TRUE, showWarnings = FALSE)
  if (!file.exists(zip)) utils::download.file(url, zip, mode = "wb")
  utils::unzip(zip, exdir = src)
}

# A team name per series keeps three teams' project managers and remotes apart.
series <- data.frame(id = c("ES2002", "ES2008", "IS1009"), team = c("Red", "Blue", "Green"),
  start = as.Date(c("2026-01-05", "2026-02-02", "2026-03-02")))
stages <- c(a = "kick-off", b = "functional design", c = "conceptual design", d = "detailed design")
roles <- c(PM = "Project Manager", ME = "Marketing Expert", ID = "Industrial Designer", UI = "User Interface Designer")

meta <- xml2::read_xml(file.path(src, "corpusResources", "meetings.xml"))
speaker_roles <- function(meeting) {
  sp <- xml2::xml_find_all(meta, sprintf("//meeting[@observation='%s']/speaker", meeting))
  stats::setNames(roles[xml2::xml_attr(sp, "role")], xml2::xml_attr(sp, "nxt_agent"))
}

# Every speaker's words in time order; a turn ends when someone else speaks.
transcript <- function(meeting, team) {
  who <- speaker_roles(meeting)
  words <- purrr::list_rbind(purrr::map(names(who), function(agent) {
    w <- xml2::xml_find_all(xml2::read_xml(file.path(src, "words", sprintf("%s.%s.words.xml", meeting, agent))), "//w")
    words <- data.frame(n = as.integer(sub(".*words", "", xml2::xml_attr(w, "id"))),
      text = xml2::xml_text(w), punc = !is.na(xml2::xml_attr(w, "punc")))
    # AMI's segments are whole utterances, so a short "okay" from someone else doesn't
    # cut a sentence in two the way ordering single words by time does.
    seg <- xml2::xml_find_all(xml2::read_xml(file.path(src, "segments", sprintf("%s.%s.segments.xml", meeting, agent))), "//segment")
    href <- xml2::xml_attr(xml2::xml_find_first(seg, "./nite:child"), "href")
    ends <- regmatches(href, gregexpr("words[0-9]+", href))
    from <- as.integer(sub("words", "", purrr::map_chr(ends, 1)))
    to <- as.integer(sub("words", "", purrr::map_chr(ends, \(e) e[length(e)])))
    data.frame(agent = agent, start = as.numeric(xml2::xml_attr(seg, "transcriber_start")),
      text = purrr::map2_chr(from, to, function(a, b) {
        x <- words[words$n >= a & words$n <= b, ]
        trimws(paste0(ifelse(x$punc, "", " "), x$text, collapse = ""))
      }))
  }))
  words <- words[grepl("[[:alnum:]]", words$text), ]
  words <- words[order(words$start), ]
  turn <- cumsum(c(TRUE, words$agent[-1] != words$agent[-nrow(words)]))
  purrr::map_chr(split(words, turn), function(t) {
    sprintf("**%s %s:** %s", team, who[[t$agent[1]]], paste(t$text, collapse = " "))
  })
}

out <- file.path("inst/eval/ami/corpus")
unlink(out, recursive = TRUE)
dir.create(out, recursive = TRUE)
for (i in seq_len(nrow(series))) {
  for (k in seq_along(stages)) {
    meeting <- paste0(series$id[i], names(stages)[k])
    date <- series$start[i] + 7 * (k - 1)
    head <- sprintf("# Team %s, meeting %d of 4: %s\n\nAMI meeting %s. Team %s is designing a new television remote control.",
      series$team[i], k, stages[[k]], meeting, series$team[i])
    writeLines(c(head, transcript(meeting, series$team[i])), file.path(out, sprintf("%s-%s.md", date, meeting)), sep = "\n\n")
  }
}
message("Wrote ", length(list.files(out)), " transcripts to ", out)
