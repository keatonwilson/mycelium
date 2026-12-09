# Trust, review and curation

A graph that agents can write to needs rules about whose word counts.
This vignette shows how mycelium decides, what it asks a person to
check, and how to fix mistakes. The output below is from a real run on
the notes in `inst/eval/corpus`, compiled with Claude Opus 5.5; it needs
an API key, so the vignette doesn’t run it.

## Every fact says who stands behind it

There are four trust tiers, from least to most trusted: **agent**,
**user**, **document** and **human verified**. Documents enter through
[`myc_compile()`](https://keatonwilson.github.io/mycelium/reference/myc_compile.md),
people and agents add memory with
[`myc_add_episode()`](https://keatonwilson.github.io/mycelium/reference/myc_add_episode.md),
and a person’s confirmation raises a fact to human verified.

``` r

options(mycelium.actor = "human:ana")
myc_search(g, "Northwind account contact", hops = 0, top_k = 3)
#> # 3 facts
#> • Marcus Bell is the account contact for Northwind Traders. [current; document; since 2026-05-01; 3 sources; source: 2026-05-04-northwind-contact.md]
#> • Elena Ruiz is the account contact for Harbor & Pine Inc. [current; document; since 2026-01-20; 2 sources; source: 2026-01-20-harbor-pine-kickoff.md]
#> • Northwind Traders commissioned the Pricing Conjoint. [current; document; since 2026-04-13; 2 sources; source: 2026-04-13-northwind-conjoint.md]
```

## Less trusted claims never change more trusted ones

An agent remembers something that conflicts with what the documents say:

``` r

myc_add_episode(g, "Northwind told me their contact is Priya Raman again, as of today.",
  source_type = "agent", actor = "agent:assistant")
#> <mycelium> 1 episodes, 0 created, 0 merged, 1 added, 0 closed, 0 contested, 0 failed

myc_history(g, "Northwind Traders")
#> - Priya Raman is the account contact for Northwind Traders. [superseded; document; since 2026-01-12 until 2026-05-01; source: 2026-01-12-northwind-kickoff.md]
#> • Marcus Bell is the account contact for Northwind Traders. [current; document; since 2026-05-01; 3 sources; source: 2026-05-04-northwind-contact.md]
#> • Priya Raman is the account contact for Northwind Traders. [current; agent; since 2026-12-03; source: memory]
```

The document fact is untouched. The agent’s claim is recorded with its
tier, so anyone reading it, person or model, can see it came from an
agent. The rule is:

- A claim closes or replaces another only if it is at least as trusted.
- Users and documents count as equally trusted here, so between them the
  newer claim wins. A person who says “Ken Hale has taken over” replaces
  an older document’s contact; a newer document replaces an older note
  from a person.
- A less trusted claim that contradicts a more trusted one is recorded,
  and a `supersede` proposal is queued for a person. It never changes
  the trusted fact.
- Claims of equal trust and the same date that contradict each other are
  both marked contested.
- A fact that names something its source text doesn’t mention (the model
  may have written a similar known name) is recorded, but it can’t end
  another fact: it is marked contested and goes to review.
- The same applies to entity attributes: the value in use is the most
  trusted, then the newest
  ([`myc_attributes()`](https://keatonwilson.github.io/mycelium/reference/myc_attributes.md)
  lists every claim).

Here the model didn’t treat the two contacts as contradictory, because
this graph’s schema doesn’t say a client has only one contact. So no
proposal was made, and the agent’s claim simply waits for review as
unconfirmed. Declaring the relation with
`myc_relation(..., one_per = "from")` makes any second contact a
conflict, which would queue a `supersede` proposal instead.

## The review queue

``` r

myc_review_queue(g)
#> # A tibble: 8 × 4
#>   reason            summary
#> 1 weak_merge        Brand Tracker wave 1 -> Brand Tracker (embedding)
#> 2 weak_merge        NWT -> Northwind Traders (llm)
#> 3 weak_merge        H&P Shopper Journey Study -> Shopper Journey Study (embedding)
#> 4 weak_merge        H&P -> Harbor & Pine Inc. (llm)
#> 5 weak_merge        Thomas Hale -> Tom Hale (embedding)
#> 6 weak_merge        Harbor and Pine -> Harbor & Pine Inc. (embedding)
#> 7 weak_merge        Northwind -> Northwind Traders (llm)
#> 8 agent_unconfirmed Priya Raman is the account contact for Northwind Traders.
```

Each item says why it needs a person:

| Reason | Meaning |
|----|----|
| `proposal` | A change waiting for [`myc_decide()`](https://keatonwilson.github.io/mycelium/reference/myc_decide.md) |
| `contested` | A fact challenged by an equally trusted one |
| `weak_merge` | Two names joined because a model judged them the same |
| `agent_unconfirmed` | A fact only an agent has stated |
| `source_removed` | Its document left the store; the fact is kept but loses support |
| `ungrounded` | Its quote wasn’t found in the source text |
| `attribute_conflict` | A less trusted value disagrees with the one in use |
| `retracted_restated` | Something a person retracted was stated again; it stays retracted |

A note from a person, `myc_annotate(g, id, "checked")`, dismisses a
`weak_merge` or `retracted_restated` item until it happens again.

When an agent’s text names something similar to a known entity, mycelium
doesn’t merge them; it creates a separate entity and proposes the merge.
Documents are matched against names from equally trusted sources first,
so an agent can’t pull a document’s facts onto the wrong entity.

## Curating

``` r

myc_confirm(g, marcus_fact)
myc_search(g, "Northwind account contact", hops = 0, top_k = 2)
#> • Marcus Bell is the account contact for Northwind Traders. [current; human verified; since 2026-05-01; 3 sources; source: 2026-05-04-northwind-contact.md]
#> • Priya Raman is the account contact for Northwind Traders. [current; agent; since 2026-12-03; source: memory]
```

The other verbs:
[`myc_retract()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
(it was never true; it disappears from every `as_of` but stays in
[`myc_history()`](https://keatonwilson.github.io/mycelium/reference/myc_neighbors.md)),
[`myc_correct()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
(retract and replace),
[`myc_merge()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md),
[`myc_split()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md)
and
[`myc_annotate()`](https://keatonwilson.github.io/mycelium/reference/myc_confirm.md).
Retracting a fact reopens any fact it had closed, or queues it for
review if a later fact may have replaced it.

## What agents may do

Agents can annotate. Anything else they try becomes a proposal:

``` r

myc_retract(g, panelwise_fact, "The vendor changed.", actor = "agent:assistant")
#> "retract" proposed as "act_652c41806b0ec56c"; a person needs to approve it.
```

A person approves or rejects it with
[`myc_decide()`](https://keatonwilson.github.io/mycelium/reference/myc_decide.md).
[`myc_set_policy()`](https://keatonwilson.github.io/mycelium/reference/myc_policy.md)
widens what agents may apply directly, and only a person can change it.
The tools from
[`myc_register_tools()`](https://keatonwilson.github.io/mycelium/reference/myc_tools.md)
fix the agent’s identity in the tool itself, so a model can’t claim to
be a person or a document.

## Every change is logged and can be undone

``` r

act <- myc_retract(g, panelwise_fact, "Testing retraction.")
myc_undo(g, act)
myc_log(g)
#>   action  actor           state    reason
#> 1 confirm human:ana       applied  <NA>
#> 2 retract agent:assistant proposed The vendor changed.
#> 3 retract human:ana       undone   Testing retraction.
```

Undo restores the rows exactly as they were. It refuses if anything the
change touched has changed since, or if undoing it would leave a later
fact pointing at a removed entity; undo the later change first.
