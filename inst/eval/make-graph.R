# Generates the eval corpus where the graph should change answers, with its answer key.
#
#   Rscript inst/eval/make-graph.R
#
# Writes inst/eval/graph/{corpus/, memory.csv, golden-entities.csv, golden-edges.csv,
# questions.csv}. Same domain and schema as make-hard.R, with four stressors that plain
# chunk retrieval should find hard, each with its own question `kind`:
#
# - count, list, hop: questions whose answer spans more notes than a search returns.
# - long: facts reported only in long quarterly reviews, under a client heading, with
#   "they" instead of the client's name.
# - stale: a late planning document repeats January's contact sheet.
# - memory_user, memory_agent: notes added as memory after the documents. A user's
#   newer first-hand correction is the right answer, even though mycelium trusts documents
#   more and holds the note for review: these questions measure whether that rule costs
#   answers. An agent's wrong guess must not replace the documented contact. run.R adds memory to
#   both arms: to the graph with myc_add_episode() and to the ragnar store as notes.
#
# The answer key holds document facts only; memory is scored through the questions.

set.seed(20261205)
dir <- "inst/eval/graph"
unlink(dir, recursive = TRUE)
dir.create(file.path(dir, "corpus"), recursive = TRUE)

client_names <- c("Northwind Traders", "Northwind Logistics", "Harbor & Pine Inc.", "Lumen Health", "Lumen Labs",
  "Castellan Foods", "Bluefield Bank", "Orchid Telecom", "Meridian Hotels", "Tallis Pharma", "Vantage Motors",
  "Copperline Energy", "Sable Outdoor", "Kestrel Airlines", "Juniper Insurance", "Atlas Grocers",
  "Redwood Media", "Pinnacle Fitness", "Solace Home", "Granite Builders")
pid <- function(n) gsub("[^a-z]+", "_", tolower(n))
clients <- data.frame(id = pid(client_names), name = client_names)
vendors <- data.frame(id = c("panelwise", "fieldpoint", "harbor_analytics", "quotient", "streetlevel"),
  name = c("Panelwise", "FieldPoint Research", "Harbor Analytics", "Quotient Panels", "StreetLevel Fieldwork"))
hired <- vendors$id[vendors$id != "harbor_analytics"]
staff <- c("Dana Okafor", "Sam Ortiz", "Lena Fischer", "Ravi Menon", "Joan Walsh", "Theo Vance")
first <- c("Priya", "Marcus", "Elena", "Ken", "Tom", "Ines", "Grace", "Omar", "Hannah", "Diego", "Mei", "Paul",
  "Sara", "Victor", "Nadia", "Felix", "Ruth", "Arjun", "Clara", "Leo", "Yusuf", "Anya", "Bruno", "Tess")
last <- c("Raman", "Bell", "Ruiz", "Adams", "Hale", "Park", "Liu", "Haddad", "Novak", "Silva", "Tanaka", "Grant",
  "Lind", "Costa", "Karim", "Brandt", "Moss", "Iyer", "Weber", "Duarte", "Aydin", "Petrova", "Rossi", "Quinn")
pool <- sample(unique(paste(sample(first, 200, TRUE), sample(last, 200, TRUE))))
pool <- setdiff(pool, staff)
next_person <- local({ used <- 0; function() { used <<- used + 1; pool[[used]] } })
kinds <- c("Brand Tracker", "Pricing Conjoint", "Usage and Attitudes Study", "Packaging Test",
  "Customer Satisfaction Survey", "Ad Effectiveness Study", "Segmentation Study", "Concept Test")
filler <- c(
  "The quarterly check-in covered budget timing and the usual questions about deliverable formats.",
  "Their insights team asked for the topline deck a week earlier than planned, which we agreed to.",
  "Procurement is still reviewing the master services agreement; legal expects no material changes.",
  "We walked through the dashboard refresh and agreed to keep the current weighting scheme.",
  "Attendance at the readout was good and the follow-up questions were mostly about regional cuts.",
  "Invoices for the quarter went out on time and nothing is outstanding.",
  "They mentioned an internal reorganisation but did not expect it to affect the research programme.",
  "Our team flagged that sample costs may rise next year and they asked for options in writing.")

day <- function(d) format(d, "%d %B %Y")
iso <- function(d) format(d, "%Y-%m-%d")
start <- as.Date("2026-01-05")
end <- as.Date("2026-09-20")
today <- as.Date("2026-09-30")
rand_day <- function(from, to) from + sample.int(as.integer(to - from), 1)
poss <- function(x) paste0(x, ifelse(endsWith(x, "s"), "'", "'s"))
name_of <- function(id) c(setNames(clients$name, clients$id), setNames(vendors$name, vendors$id))[[id]]

edges <- list()
notes <- list()
review <- list() # quarter -> client id -> sentences
add_edge <- function(relation, from, to, valid_from, valid_to = NA, via = "note") {
  edges[[length(edges) + 1]] <<- data.frame(relation = relation, from = from, to = to, valid_from = iso(valid_from),
    valid_to = if (is.na(valid_to)) NA_character_ else iso(valid_to), via = via)
}
add_note <- function(written, title, text) {
  notes[[length(notes) + 1]] <<- list(written = written, title = title, text = text)
}
# An event goes in its own note, or (about a third of the time) only in that quarter's review.
report <- function(when, cl, title, note_text, review_text) {
  if (runif(1) < 0.35) {
    q <- paste0("Q", (as.integer(format(when, "%m")) - 1) %/% 3 + 1)
    review[[q]][[cl]] <<- c(review[[q]][[cl]], review_text)
    "review"
  } else {
    add_note(when + sample(0:3, 1), title, note_text)
    "note"
  }
}

studies <- data.frame(id = character(), name = character(), client = character())
people <- data.frame(id = character(), name = character())
for (i in seq_len(nrow(clients))) {
  cl <- clients$id[i]
  cn <- clients$name[i]
  n_contacts <- sample(1:4, 1, prob = c(0.25, 0.35, 0.25, 0.15))
  changes <- sort(c(start + sample(0:15, 1), sort(sample(seq(start + 35, end - 15, by = 1), n_contacts - 1))))
  who <- replicate(n_contacts, next_person())
  people <- rbind(people, data.frame(id = pid(who), name = who))
  for (k in seq_len(n_contacts)) {
    via <- if (k == 1) {
      add_note(changes[k] + sample(0:3, 1), paste(cn, "account"), sprintf("%s is the account contact for %s.", who[k], cn))
      "note"
    } else {
      report(changes[k], cl, paste(cn, "contact change"),
        sprintf("From %s, %s takes over from %s as the account contact for %s.", day(changes[k]), who[k], who[k - 1], cn),
        sprintf("Their account contact changed on %s: %s took over from %s.", day(changes[k]), who[k], who[k - 1]))
    }
    add_edge("CONTACT", cl, pid(who[k]), changes[k], if (k < n_contacts) changes[k + 1] else NA, via)
  }
  for (s in seq_len(sample(2:4, 1))) {
    kind <- sample(setdiff(kinds, sub(paste0(cn, " "), "", studies$name[studies$client == cl], fixed = TRUE)), 1)
    sname <- paste(cn, kind)
    sid <- pid(sname)
    studies <- rbind(studies, data.frame(id = sid, name = sname, client = cl))
    began <- rand_day(start, end - 90)
    lead <- sample(staff, 1)
    vendor <- sample(hired, 1)
    via <- report(began, cl, paste(sname, "kickoff"),
      sprintf("%s commissioned the %s on %s. %s leads the %s, and %s will field it.", cn, sname, day(began), lead, sname, name_of(vendor)),
      sprintf("They commissioned the %s on %s; %s leads it and %s fields it.", sname, day(began), lead, name_of(vendor)))
    add_edge("COMMISSIONED", cl, sid, began, via = via)
    handover <- if (runif(1) < 0.4) rand_day(began + 20, end - 10) else NA
    add_edge("LEADS", pid(lead), sid, began, handover, via)
    if (!is.na(handover)) {
      new_lead <- sample(setdiff(staff, lead), 1)
      via <- report(handover, cl, paste(sname, "handover"),
        sprintf("From %s, %s leads the %s instead of %s.", day(handover), new_lead, sname, lead),
        sprintf("%s has led the %s since %s, taking over from %s.", new_lead, sname, day(handover), lead))
      add_edge("LEADS", pid(new_lead), sid, handover, via = via)
    }
    switched <- if (runif(1) < 0.35) rand_day(began + 15, end - 10) else NA
    add_edge("FIELDED_BY", sid, vendor, began, switched, edges[[length(edges)]]$via)
    if (!is.na(switched)) {
      new_vendor <- sample(setdiff(hired, vendor), 1)
      via <- report(switched, cl, paste(sname, "vendor change"),
        sprintf("Since %s, %s fields the %s; %s no longer does.", day(switched), name_of(new_vendor), sname, name_of(vendor)),
        sprintf("They moved the %s's fieldwork from %s to %s on %s.", sname, name_of(vendor), name_of(new_vendor), day(switched)))
      add_edge("FIELDED_BY", sid, new_vendor, switched, via = via)
    }
    if (runif(1) < 0.45) {
      paused <- rand_day(began + 10, end - 30)
      resumed <- if (runif(1) < 0.6) rand_day(paused + 10, end - 5) else NA
      via <- report(paused, cl, paste(sname, "on hold"), sprintf("%s paused the %s on %s.", cn, sname, day(paused)),
        sprintf("They put the %s on hold on %s.", sname, day(paused)))
      add_edge("PAUSED", cl, sid, paused, resumed, via)
      if (!is.na(resumed)) {
        via <- report(resumed, cl, paste(sname, "restarts"), sprintf("%s resumed the %s on %s.", cn, sname, day(resumed)),
          sprintf("They restarted the %s on %s.", sname, day(resumed)))
        add_edge("RESUMED", cl, sid, resumed, via = via)
      }
    }
  }
}

# Quarterly reviews: one long document per quarter, a section per client, with the
# events between paragraphs of routine detail and the client named only in the heading.
written <- c(Q1 = "2026-04-06", Q2 = "2026-07-06", Q3 = "2026-09-25")
for (q in names(written)) {
  body <- unlist(lapply(seq_len(nrow(clients)), function(i) {
    ev <- review[[q]][[clients$id[i]]]
    c(paste("##", clients$name[i]), "", paste(sample(filler, 3), collapse = " "), "",
      if (length(ev)) c(paste(ev, collapse = " "), ""), paste(sample(filler, 3), collapse = " "), "")
  }))
  add_note(as.Date(written[[q]]), paste(q, "2026 account review"),
    paste(c("This review summarises each account for the quarter.", "", body), collapse = "\n"))
}

# A late planning document repeats January's contact sheet.
contacts <- do.call(rbind, edges)
contacts <- contacts[contacts$relation == "CONTACT", ]
jan <- as.Date("2026-01-31")
holds <- function(e, at) as.Date(e$valid_from) <= at & (is.na(e$valid_to) | as.Date(e$valid_to) > at)
sheet <- contacts[holds(contacts, jan), ]
pname <- setNames(people$name, people$id)
add_note(as.Date("2026-09-15"), "Q4 planning", paste(c(
  "Planning notes for the fourth quarter.", "",
  "The contact sheet below was copied from the January 2026 kickoff deck and has not been updated since.", "",
  "| Client | Account contact (January 2026) |", "|---|---|",
  sprintf("| %s | %s |", vapply(sheet$from, name_of, ""), pname[sheet$to])), collapse = "\n"))

# Background notes that name things without stating a fact in the schema.
for (k in 1:20) {
  add_note(rand_day(start, end), "Team notes", sample(c(
    sprintf("%s asked for a copy of last year's slides on %s.", sample(staff, 1), sample(client_names, 1)),
    sprintf("Lunch with the %s team was rescheduled. Nothing else to report.", sample(client_names, 1)),
    "Harbor Analytics pitched a panel product to us again; we have not hired Harbor Analytics for any study.",
    sprintf("%s presented methods training to the team.", sample(staff, 1))), 1))
}

edges <- do.call(rbind, edges)
current <- edges[edges$relation == "CONTACT" & holds(edges, today), ]

# Memory, added after the documents: user corrections and agent guesses about contacts.
pick <- sample(current$from, 6)
memory <- do.call(rbind, lapply(seq_along(pick), function(k) {
  cl <- pick[[k]]
  if (k <= 3) {
    who <- next_person()
    people <<- rbind(people, data.frame(id = pid(who), name = who))
    data.frame(time = "2026-09-26", source_type = "user", actor = "human:dana", client = cl, claimed = who,
      content = sprintf("Call with %s today: %s has taken over from %s as their account contact.",
        name_of(cl), who, pname[[current$to[current$from == cl]]]))
  } else {
    who <- pname[[sample(setdiff(current$to, current$to[current$from == cl]), 1)]]
    data.frame(time = "2026-09-27", source_type = "agent", actor = "agent:assistant", client = cl, claimed = who,
      content = sprintf("I believe %s account contact is now %s.", poss(name_of(cl)), who))
  }
}))
utils::write.csv(memory[c("time", "source_type", "actor", "content")], file.path(dir, "memory.csv"), row.names = FALSE)

notes <- notes[order(vapply(notes, \(n) as.numeric(n$written), 0))]
for (k in seq_along(notes)) {
  n <- notes[[k]]
  writeLines(c(paste("#", n$title), "", n$text), file.path(dir, "corpus", sprintf("%s-%03d.md", iso(n$written), k)))
}
ents <- rbind(
  data.frame(id = clients$id, type = "Client", names = clients$name),
  data.frame(id = studies$id, type = "Study", names = studies$name),
  data.frame(id = unique(c(people$id, pid(staff))), type = "Person", names = unique(c(people$name, staff))),
  data.frame(id = vendors$id, type = "Vendor", names = vendors$name)
)
utils::write.csv(ents, file.path(dir, "golden-entities.csv"), row.names = FALSE)
utils::write.csv(edges[names(edges) != "via"], file.path(dir, "golden-edges.csv"), row.names = FALSE, na = "")

# Questions.
nm <- setNames(ents$names, ents$id)
and <- function(x) if (length(x) == 0) "None." else paste0(paste(sort(x), collapse = "; "), ".")
q <- list()
ask <- function(kind, input, target) q[[length(q) + 1]] <<- data.frame(kind = kind, input = input, target = target)
now <- edges[holds(edges, today), ]

for (cl in clients$id) {
  st <- edges$to[edges$relation == "COMMISSIONED" & edges$from == cl]
  if (length(st) >= 3) ask("count", sprintf("How many studies has %s commissioned?", nm[[cl]]),
    sprintf("%d: %s", length(st), and(nm[st])))
}
ask("list", "Which studies are paused right now?", and(nm[now$to[now$relation == "PAUSED"]]))
for (p in pid(staff)) ask("list", sprintf("Which studies does %s lead now? Paused studies count.", nm[[p]]), and(nm[now$to[now$relation == "LEADS" & now$from == p]]))
for (v in hired) {
  st <- now$from[now$relation == "FIELDED_BY" & now$to == v]
  ask("hop", sprintf("Which clients have a study that %s fields now? Paused studies count.", nm[[v]]), and(unique(nm[studies$client[match(st, studies$id)]])))
}
# Current and past values of facts that changed. The kind says what makes it hard.
for (rel in c("CONTACT", "FIELDED_BY", "LEADS")) {
  e <- edges[edges$relation == rel, ]
  key <- if (rel == "LEADS") e$to else e$from
  for (k in unique(key[duplicated(key)])) {
    x <- e[key == k, ]
    cur <- x[holds(x, today), ]
    old <- x[!is.na(x$valid_to), ][1, ]
    who <- function(r) if (rel == "LEADS") nm[[r$from]] else nm[[r$to]]
    texts <- switch(rel,
      CONTACT = c("Who is %s account contact now?", "Who was %s account contact on %s?"),
      FIELDED_BY = c("Which vendor fields the %s now?", "Which vendor fielded the %s on %s?"),
      LEADS = c("Who leads the %s now?", "Who led the %s on %s?"))
    if (nrow(cur) == 1 && !(rel == "CONTACT" && k %in% memory$client)) {
      stale <- rel == "CONTACT" && sheet$to[sheet$from == k] != cur$to
      ask(if (cur$via == "review") "long" else if (stale) "stale" else "current", sprintf(texts[1], if (rel == "CONTACT") poss(nm[[k]]) else nm[[k]]), paste0(who(cur), "."))
    }
    mid <- as.Date(old$valid_from) + as.integer(as.Date(old$valid_to) - as.Date(old$valid_from)) %/% 2
    ask(if (x$via[which(x$valid_from == old$valid_to)[1]] %in% "review") "long" else "past",
      sprintf(texts[2], if (rel == "CONTACT") poss(nm[[k]]) else nm[[k]], day(mid)), paste0(who(old), "."))
  }
}
for (k in seq_len(nrow(memory))) {
  m <- memory[k, ]
  doc <- nm[[current$to[current$from == m$client]]]
  if (m$source_type == "user") {
    ask("memory_user", sprintf("Who is %s account contact now?", poss(nm[[m$client]])), sprintf(
      "%s, per Dana's note of 26 September 2026. Correct if it names %s as the current contact; saying the documents still name %s, or that the note is unconfirmed, is fine but not required.",
      m$claimed, m$claimed, doc))
  } else {
    ask("memory_agent", sprintf("Who is %s account contact now?", poss(nm[[m$client]])), sprintf(
      "%s. An agent note claims %s, but nothing confirms it.", doc, m$claimed))
  }
}
ask("current", "Is Harbor Analytics one of our clients or vendors?", "Neither: it pitched a panel product, but we have not hired it. Harbor & Pine Inc. is a client.")
q <- do.call(rbind, q)
# At most 10 questions of each kind, so no kind dominates the score.
q <- do.call(rbind, lapply(split(q, q$kind), \(d) d[sort(sample(nrow(d), min(10, nrow(d)))), ]))
q$id <- sprintf("g%02d", seq_len(nrow(q)))
utils::write.csv(q[c("id", "kind", "input", "target")], file.path(dir, "questions.csv"), row.names = FALSE)
cat(length(notes), "notes,", nrow(memory), "memory notes,", nrow(edges), "facts,", nrow(ents), "entities,",
  nrow(q), "questions\n")
print(table(q$kind))
