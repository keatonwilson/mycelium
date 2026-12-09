# Example: executive changes from SEC filings

This example builds a graph of who runs six large US companies from
their own SEC filings, then asks it what changed and when. The output is
from a real run with Claude Opus 5.5 at low effort and a local Ollama
embedding model; compiling cost about \$7.

## The data

Public companies file a Form 8-K within four business days of naming or
losing a chief executive, a chief financial officer or a director, under
Item 5.02. mycelium ships 56 of these sections, filed between January
2024 and June 2026 by Intel, Boeing, Starbucks, Nike, Disney and Target,
in `inst/extdata/sec-8k`, with a manifest of source URLs. EDGAR’s public
filings are free to reuse. `data-raw/sec-8k.R` downloads them again; the
SEC asks automated clients to identify themselves, so it reads a name
and email from `SEC_USER_AGENT`.

They make a realistic test. Filings announce changes before they take
effect, interim leaders come and go, people are called “Mr. Hill” after
the first mention, and biographies mention roles at other companies.

## The schema

``` r

library(mycelium)

schema <- myc_schema(
  entities = list(
    Company = ellmer::type_object(name = ellmer::type_string("Company name, without Inc., Corp. or Co.")),
    Person = ellmer::type_object(name = ellmer::type_string("Full name, without Mr. or Ms."))
  ),
  relations = list(
    CEO_OF = myc_relation("Person", "Company", "The person is the company's chief executive officer", one_per = c("from", "to")),
    CFO_OF = myc_relation("Person", "Company", "The person is the company's chief financial officer", one_per = "to"),
    CHAIR_OF = myc_relation("Person", "Company", "The person chairs the company's board", one_per = "to"),
    DIRECTOR_OF = myc_relation("Person", "Company", "The person is a member of the company's board"),
    OFFICER_OF = myc_relation("Person", "Company", "The person holds another executive officer role at the company",
      attributes = ellmer::type_object(title = ellmer::type_string("The role, as the filing names it")))
  )
)
```

`one_per = "to"` says a company has one CEO, CFO and chair at a time. A
filing naming a new CEO often doesn’t say the old one left; with this,
the new one closes the old one anyway. `CEO_OF` holds at both ends,
because a person runs one company at a time: a new CEO post closes the
person’s old one even when the filing still calls it current. Boards
have many directors, so `DIRECTOR_OF` doesn’t use it.

## Compile

``` r

files <- list.files(system.file("extdata", "sec-8k", package = "mycelium"), "\\.md$", full.names = TRUE)
store <- ragnar::ragnar_store_create("sec.ragnar.duckdb", embed = ragnar::embed_ollama())
for (f in files) {
  doc <- ragnar::MarkdownDocument(paste(readLines(f), collapse = "\n"), origin = basename(f))
  ragnar::ragnar_store_insert(store, ragnar::markdown_chunk(doc))
}
ragnar::ragnar_store_build_index(store)

g <- myc_graph(store, schema, chat = ellmer::chat_anthropic())
# Each filing's date is the start of its file name
myc_compile(g, time = function(chunks) as.Date(substr(basename(chunks$source), 1, 10)))
g
#> <myc_graph> 164 entities, 239 facts, 173 episodes
```

`inst/examples/sec-8k.R` runs all of this.

## What changed at Starbucks

``` r

myc_history(g, "Starbucks")
#> - Laxman Narasimhan no longer serves as chief executive officer of Starbucks. [superseded; document; since 2024-08-12 until 2024-08-12; ...]
#> - Rachel Ruggeri was appointed interim chief executive officer of Starbucks. [superseded; document; since 2024-08-14 until 2024-09-09; ...]
#> • Brian Niccol was appointed chief executive officer of Starbucks. [current; document; since 2024-09-09; 2 sources; ...]
#> • Brian Niccol was appointed chairman of the board of Starbucks. [current; document; since 2024-09-09; 2 sources; ...]
#> - Rachel Ruggeri is chief financial officer of Starbucks. [superseded; document; since 2024-08-14 until 2025-03-04; ...]
#> - Cathy R. Smith was appointed executive vice president and chief financial officer of Starbucks. [superseded; document; since 2025-03-04 until 2025-03-07; ...]
#> - Val Bauduin was appointed interim chief financial officer of Starbucks effective March 7, 2025, until March 24, 2025. [superseded; ...]
```

(Shown for the CEO, CFO and chair roles, and shortened.) Ruggeri’s
interim term ends when Niccol starts, because a company has one CEO at a
time.

## What was true on a date

``` r

myc_edges(g, as_of = "2025-01-15")   # Intel's CEO, filtered
#> ! David Zinsner was appointed Interim Co-Chief Executive Officer of Intel. [contested; document; since 2024-12-01 until 2025-03-14; ...]
#> ! Michelle Johnston Holthaus was appointed Interim Co-Chief Executive Officer of Intel. [contested; document; since 2024-12-01 until 2025-03-14; ...]

myc_edges(g, as_of = "2025-06-01")
#> • Lip-Bu Tan was appointed Chief Executive Officer of Intel effective March 18, 2025. [current; document; since 2025-03-18; 2 sources; ...]
```

Intel really did have two interim co-CEOs. Two values of a one-at-a-time
relation starting on the same day are both marked contested and queued
for a person: here a person would confirm both, with
[`myc_confirm()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md).

## Ask an agent

``` r

chat <- ellmer::chat_anthropic(system_prompt = "Answer from the tools. Be brief.")
myc_register_tools(chat, g)
chat$chat("Who has led Intel since the start of 2024, and when did each change?")
#> Intel has had three leadership arrangements since the start of 2024:
#>
#> 1. Patrick Gelsinger, CEO (until December 1, 2024). He resigned as CEO and as a director that day.
#> 2. Interim co-CEOs David Zinsner and Michelle Johnston Holthaus (December 1, 2024 to March 2025). ...
#> 3. Lip-Bu Tan, CEO (from March 18, 2025). He also rejoined the board. He had left the board on August 19, 2024.
#>
#> There's one small mismatch in the records. The co-CEO roles are listed as ending on March 14, 2025,
#> which is the date of the filing that announced Tan. But Tan's start date is March 18. ...
```

The agent read the dates and their sources from the tools, and noticed a
real limitation, described below.

## How it did, and what it got wrong

Checked by hand against the filings, the current CEO is right for all
six companies: Ortberg at Boeing, Niccol at Starbucks, Elliott Hill at
Nike, Lip-Bu Tan at Intel, Fiddelke at Target and D’Amaro at Disney, and
each predecessor is closed. Michelle Johnston Holthaus’s other
appointment, as CEO of the Intel Products business, is kept apart from
Intel. What it still gets wrong:

- **A role announced ahead of time can end on the wrong day.** The
  co-CEOs end on 14 March, the date the filing announcing Tan was read,
  rather than 18 March when he took over: when the filing announced it,
  Tan’s appointment hadn’t started yet.
- **Biographies can leave old roles open.** Niccol is still listed as
  Chipotle’s CEO, dated from the filing that mentioned his past there.
- **The review queue still matters.** Nine name matches the model
  confirmed (“Zinsner” to David Zinsner, “Boeing” to The Boeing Company)
  and two proposals wait for a person in
  [`myc_review_queue()`](https://keatonwilson.github.io/mycelium/reference/myc_review_queue.md).

The first run of this example, without `one_per` and the extraction
rules for full names and business units, left two CEOs current at
Boeing, Starbucks and Nike, and kept Holthaus as Intel’s CEO; those runs
are why both exist.
