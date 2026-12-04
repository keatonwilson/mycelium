# Generates the harder eval corpus from a seeded timeline, with its answer key.
#
#   Rscript inst/eval/make-hard.R
#
# Writes inst/eval/hard/{corpus/, golden-entities.csv, golden-edges.csv, questions.csv}.
# Harder than the hand-written corpus in four ways: many more notes than a search returns,
# repeated changes to the same facts, confusable names, and news that arrives late.

set.seed(20261203)
dir <- "inst/eval/hard"
unlink(dir, recursive = TRUE)
dir.create(file.path(dir, "corpus"), recursive = TRUE)

clients <- data.frame(
  id = c("northwind", "northwind_logistics", "harbor_pine", "lumen", "lumen_labs", "castellan",
    "bluefield", "orchid", "meridian", "tallis", "vantage", "copperline"),
  name = c("Northwind Traders", "Northwind Logistics", "Harbor & Pine Inc.", "Lumen Health", "Lumen Labs",
    "Castellan Foods", "Bluefield Bank", "Orchid Telecom", "Meridian Hotels", "Tallis Pharma",
    "Vantage Motors", "Copperline Energy"),
  alias = c("NWT", "", "Harbor and Pine", "Lumen Health Group", "", "Castellan", "Bluefield",
    "Orchid", "Meridian", "Tallis", "Vantage", "Copperline")
)
vendors <- data.frame(id = c("panelwise", "fieldpoint", "harbor_analytics", "quotient", "streetlevel"),
  name = c("Panelwise", "FieldPoint Research", "Harbor Analytics", "Quotient Panels", "StreetLevel Fieldwork"))
staff <- c("Dana Okafor", "Sam Ortiz", "Lena Fischer", "Ravi Menon", "Joan Walsh")
first <- c("Priya", "Marcus", "Elena", "Ken", "Tom", "Ines", "Grace", "Omar", "Hannah", "Diego", "Mei",
  "Paul", "Sara", "Victor", "Nadia", "Felix", "Ruth", "Arjun", "Clara", "Leo", "Yusuf", "Anya",
  "Bruno", "Tess", "Kofi", "Lina", "Hugo", "Maya", "Ivan", "Zoe", "Emil", "Rosa", "Theo", "Uma", "Jonah", "Kira")
last <- c("Raman", "Bell", "Ruiz", "Adams", "Hale", "Park", "Liu", "Haddad", "Novak", "Silva", "Tanaka",
  "Grant", "Lind", "Costa", "Karim", "Brandt", "Moss", "Iyer", "Weber", "Duarte", "Aydin", "Petrova",
  "Rossi", "Quinn", "Mensah", "Berg", "Laurent", "Sato", "Horvat", "Ellis", "Kruger", "Navarro", "Vance", "Rao", "Pike", "Ono")
contacts <- paste(first, last)
kinds <- c("Brand Tracker", "Pricing Conjoint", "Usage and Attitudes Study", "Packaging Test",
  "Customer Satisfaction Survey", "Ad Effectiveness Study", "Segmentation Study", "Concept Test")

day <- function(d) format(d, "%d %B %Y")
iso <- function(d) format(d, "%Y-%m-%d")
start <- as.Date("2026-01-05")
end <- as.Date("2026-09-25")
rand_day <- function(from, to) from + sample.int(as.integer(to - from), 1)

edges <- list()
notes <- list()
add_edge <- function(relation, from, to, valid_from, valid_to = NA) {
  edges[[length(edges) + 1]] <<- data.frame(relation = relation, from = from, to = to,
    valid_from = iso(valid_from), valid_to = if (is.na(valid_to)) NA_character_ else iso(valid_to))
}
# A note is written on `written`, usually a few days after the event it reports.
add_note <- function(written, title, text) {
  notes[[length(notes) + 1]] <<- list(written = written, title = title, text = text)
}
name_of <- function(id) c(setNames(clients$name, clients$id), setNames(vendors$name, vendors$id))[[id]]
call_name <- function(i) if (nzchar(clients$alias[i]) && runif(1) < 0.4) clients$alias[i] else clients$name[i]

studies <- data.frame(id = character(), name = character(), client = character())
people <- data.frame(id = character(), name = character())
pid <- function(n) gsub("[^a-z]", "_", tolower(n))
used <- 0
next_contact <- function() { used <<- used + 1; contacts[[used]] }

for (i in seq_len(nrow(clients))) {
  cl <- clients$id[i]
  # Account contacts change one to three times.
  n_contacts <- sample(1:3, 1, prob = c(0.3, 0.45, 0.25))
  changes <- sort(c(start + sample(0:20, 1), sort(sample(seq(start + 40, end - 20, by = 1), n_contacts - 1))))
  who <- replicate(n_contacts, next_contact())
  people <- rbind(people, data.frame(id = pid(who), name = who))
  for (k in seq_len(n_contacts)) {
    add_edge("CONTACT", cl, pid(who[k]), changes[k], if (k < n_contacts) changes[k + 1] else NA)
    if (k == 1) {
      add_note(changes[k] + sample(0:3, 1), paste(clients$name[i], "account"),
        sprintf("%s is the account contact for %s.", who[k], clients$name[i]))
    } else {
      style <- sample(1:3, 1)
      text <- switch(style,
        sprintf("%s has left %s. Since %s, %s has been the account contact for %s.", who[k - 1], call_name(i), day(changes[k]), who[k], clients$name[i]),
        sprintf("From %s, %s takes over from %s as the account contact for %s.", day(changes[k]), who[k], who[k - 1], clients$name[i]),
        sprintf("New contact at %s: %s replaced %s on %s.", call_name(i), who[k], who[k - 1], day(changes[k])))
      # Some changes are only reported much later.
      late <- runif(1) < 0.25
      written <- if (late) min(end, changes[k] + sample(40:80, 1)) else changes[k] + sample(0:4, 1)
      add_note(written, paste(clients$name[i], if (late) "account history" else "contact change"),
        if (late) paste("For the record:", text) else text)
    }
  }
  # One to three studies per client, each with a lead and a vendor that may change,
  # and possibly a pause and a restart.
  for (s in seq_len(sample(1:3, 1))) {
    kind <- sample(setdiff(kinds, studies$name[studies$client == cl]), 1)
    sid <- paste(cl, pid(kind), sep = "_")
    sname <- paste(clients$name[i], kind)
    studies <- rbind(studies, data.frame(id = sid, name = sname, client = cl))
    began <- rand_day(start, end - 90)
    lead <- sample(staff, 1)
    vendor <- sample(vendors$id[vendors$id != "harbor_analytics"], 1)
    add_edge("COMMISSIONED", cl, sid, began)
    add_note(began + sample(0:3, 1), paste(sname, "kickoff"), sprintf(
      "%s commissioned the %s on %s. %s leads the %s, and %s will field it.",
      call_name(i), sname, day(began), lead, sname, name_of(vendor)))
    handover <- if (runif(1) < 0.4) rand_day(began + 20, end - 10) else NA
    add_edge("LEADS", pid(lead), sid, began, handover)
    if (!is.na(handover)) {
      new_lead <- sample(setdiff(staff, lead), 1)
      add_edge("LEADS", pid(new_lead), sid, handover)
      add_note(handover - sample(0:6, 1), paste(sname, "handover"), sprintf(
        "From %s, %s leads the %s instead of %s.", day(handover), new_lead, sname, lead))
    }
    switched <- if (runif(1) < 0.35) rand_day(began + 15, end - 10) else NA
    add_edge("FIELDED_BY", sid, vendor, began, switched)
    if (!is.na(switched)) {
      new_vendor <- sample(setdiff(vendors$id[vendors$id != "harbor_analytics"], vendor), 1)
      add_edge("FIELDED_BY", sid, new_vendor, switched)
      add_note(switched + sample(0:4, 1), paste(sname, "vendor change"), sprintf(
        "Since %s, %s fields the %s; %s no longer does.", day(switched), name_of(new_vendor), sname, name_of(vendor)))
    }
    if (runif(1) < 0.45) {
      paused <- rand_day(began + 10, end - 30)
      resumed <- if (runif(1) < 0.6) rand_day(paused + 10, end - 5) else NA
      add_edge("PAUSED", cl, sid, paused, resumed)
      add_note(paused + sample(0:3, 1), paste(sname, "on hold"), sprintf(
        "%s paused the %s on %s.", call_name(i), sname, day(paused)))
      if (!is.na(resumed)) {
        add_edge("RESUMED", cl, sid, resumed)
        add_note(resumed + sample(0:3, 1), paste(sname, "restarts"), sprintf(
          "%s resumed the %s on %s.", call_name(i), sname, day(resumed)))
      }
    }
  }
}
# Notes that mention names without stating any fact in the schema.
staff_ids <- pid(staff)
people <- unique(rbind(people, data.frame(id = staff_ids, name = staff)))
for (k in 1:35) {
  i <- sample(nrow(clients), 1)
  add_note(rand_day(start, end), "Team notes", sample(c(
    sprintf("%s asked for a copy of last year's slides on %s.", sample(staff, 1), call_name(i)),
    sprintf("Lunch with the %s team was rescheduled. Nothing else to report.", call_name(i)),
    sprintf("Harbor Analytics pitched a panel product to us again; we have not hired Harbor Analytics for any study."),
    sprintf("%s presented methods training to the team.", sample(staff, 1)),
    sprintf("Invoices for %s were sent on time.", call_name(i))), 1))
}

notes <- notes[order(vapply(notes, \(n) as.numeric(n$written), 0))]
for (k in seq_along(notes)) {
  n <- notes[[k]]
  file <- sprintf("%s-%03d.md", iso(n$written), k)
  writeLines(c(paste("#", n$title), "", n$text), file.path(dir, "corpus", file))
}
edges <- do.call(rbind, edges)
ents <- rbind(
  data.frame(id = clients$id, type = "Client", names = ifelse(nzchar(clients$alias), paste(clients$name, clients$alias, sep = "|"), clients$name)),
  data.frame(id = studies$id, type = "Study", names = studies$name),
  data.frame(id = people$id, type = "Person", names = people$name),
  data.frame(id = vendors$id, type = "Vendor", names = vendors$name)
)
utils::write.csv(ents, file.path(dir, "golden-entities.csv"), row.names = FALSE)
utils::write.csv(edges, file.path(dir, "golden-edges.csv"), row.names = FALSE, na = "")

# Questions: the current value and a past value, for facts that changed.
today <- as.Date("2026-09-30")
q <- list()
holds <- function(e, at) as.Date(e$valid_from) <= at & (is.na(e$valid_to) | as.Date(e$valid_to) > at)
nm <- setNames(c(ents$names), ents$id)
nm <- sub("\\|.*", "", nm)
for (rel in c("CONTACT", "FIELDED_BY", "LEADS")) {
  e <- edges[edges$relation == rel, ]
  key <- if (rel == "LEADS") e$to else e$from
  for (k in unique(key[duplicated(key)])) {
    x <- e[key == k, ]
    now <- x[holds(x, today), ]
    old <- x[!is.na(x$valid_to), ][1, ]
    if (is.na(old$valid_from)) next
    mid <- as.Date(old$valid_from) + as.integer(as.Date(old$valid_to) - as.Date(old$valid_from)) %/% 2
    ask <- switch(rel,
      CONTACT = c("Who is %s's account contact now?", "Who was %s's account contact on %s?"),
      FIELDED_BY = c("Which vendor fields the %s now?", "Which vendor fielded the %s on %s?"),
      LEADS = c("Who leads the %s now?", "Who led the %s on %s?"))
    subject <- nm[[k]]
    answer <- function(r) if (rel == "LEADS") nm[[r$from]] else nm[[r$to]]
    if (nrow(now) == 1) q[[length(q) + 1]] <- c(sprintf(ask[1], subject), answer(now))
    q[[length(q) + 1]] <- c(sprintf(ask[2], subject, day(mid)), answer(old))
  }
}
pz <- edges[edges$relation == "PAUSED", ]
for (k in seq_len(nrow(pz))) {
  st <- nm[[pz$to[k]]]
  q[[length(q) + 1]] <- c(sprintf("Is the %s paused now?", st),
    if (is.na(pz$valid_to[k])) sprintf("Yes, paused since %s.", day(as.Date(pz$valid_from[k])))
    else sprintf("No. It was paused on %s and resumed on %s.", day(as.Date(pz$valid_from[k])), day(as.Date(pz$valid_to[k]))))
}
q[[length(q) + 1]] <- c("Is Harbor Analytics one of our clients?", "No. Harbor Analytics is a panel company we have not hired. Harbor & Pine Inc. is a client.")
q[[length(q) + 1]] <- c("Is Northwind Logistics the same client as Northwind Traders?", "No, they are separate clients.")
q <- do.call(rbind, q)
keep <- sort(sample(nrow(q), min(40, nrow(q))))
utils::write.csv(data.frame(id = sprintf("h%02d", seq_along(keep)), input = q[keep, 1], target = q[keep, 2]),
  file.path(dir, "questions.csv"), row.names = FALSE)
cat(length(notes), "notes,", nrow(edges), "facts,", nrow(ents), "entities,", length(keep), "questions\n")
